# tests/test-fru-ipmi.ps1
# IPMI FRU 写入通道测试（中科可控 XorcoreBMC 风格设备）
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-ipmi.ps1
#
# 覆盖：
#   1. Resolve-IpmiToolPath 显式命中 / 无候选返回 $null
#   2. Test-IpmiFruValue 中文/超长/空值拒绝，63 字节边界通过
#   3. Xorcore 设备启用 IPMI 会话，可写键为 12 个（不含 configuration_model）
#   4. IPMI 按字段写入 + 回读 + 1152 字节整块备份 + Mock 状态变化
#   5. 注入字段故障时自动恢复镜像
#   6. Restore-IpmiFruImage 恢复备份镜像
#   7. 入口脚本子进程：-IpmiTool 写入成功；-NoIpmi 拒绝非资产标签字段
#  7f. RedfishBmc 会话成功但未带 -IpmiPreferred → IPMI 兜底，result.mode 为 Ipmi
#  7g. RedfishStandard（华为等标准品牌）未带 -IpmiPreferred → 自动启用 IPMI，result.mode 为 Ipmi
#   8. Ipmi 模式 writable 键集回归锁定（12 键，不含 configuration_model）；
#      Get-FruWritableKeys 在 Ipmi 分支短路返回、FruAuthMode 不参与判定，故本项不构成 OEM 自动启用 IPMI 的验证

$ErrorActionPreference = 'Stop'
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $script:testRoot) 'scripts\H3C-Redfish-Lib.ps1')

$MockBase = Get-TestMockBase
$script:rootDir = Split-Path -Parent $script:testRoot
$script:fruScript = Join-Path $script:rootDir 'scripts\H3C-FRU.ps1'
$script:mockCmd = Join-Path $script:testRoot 'mock-ipmitool.cmd'
$script:LastThrownMessage = ''

function New-TempDir {
    $d = Join-Path $env:TEMP ('fru-ipmi-test-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $d | Out-Null
    return $d
}

function Assert-Throws {
    param([scriptblock]$Block, [string]$Msg = '')
    $threw = $false
    $script:LastThrownMessage = ''
    try { & $Block } catch { $threw = $true; $script:LastThrownMessage = $_.Exception.Message }
    Assert-Equal $threw $true -Msg $Msg
}

function Read-MockIpmiState {
    param([string]$Path)
    return ([IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8) | ConvertFrom-Json)
}

function Write-MockIpmiState {
    param([string]$Path, $State)
    $json = $State | ConvertTo-Json -Depth 6
    [IO.File]::WriteAllText($Path, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Set-MockFailField {
    param([string]$Path, [string]$Coord)
    $s = Read-MockIpmiState -Path $Path
    $s | Add-Member -NotePropertyName 'failField' -NotePropertyValue $Coord -Force
    Write-MockIpmiState -Path $Path -State $s
}

function Invoke-FruScript {
    param([string[]]$ArgList)
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:fruScript) + $ArgList
    $out = (& powershell.exe @psArgs | Out-String)
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

# ==== 1. Resolve-IpmiToolPath ====
Write-Output '=== 1. Resolve-IpmiToolPath ==='
$resolved = Resolve-IpmiToolPath -Explicit $script:mockCmd
Assert-Equal ([bool]($resolved -and (Test-Path -LiteralPath $resolved -PathType Leaf))) $true -Msg '显式 mock.cmd 应命中'

$oldToolEnv = $env:H3C_IPMITOOL
$oldPathEnv = $env:PATH
$oldHome = $HOME
$fakeHome = New-TempDir
try {
    $env:H3C_IPMITOOL = ''
    $env:PATH = Join-Path $env:SystemRoot 'System32'
    Set-Variable -Name HOME -Value $fakeHome -Force -Scope Global
    $missing = Join-Path $env:TEMP ('no-such-ipmitool-' + [guid]::NewGuid().ToString('N') + '.exe')
    $nullTool = Resolve-IpmiToolPath -Explicit $missing
    Assert-Equal ($null -eq $nullTool) $true -Msg '无任何候选时应返回 $null'
} finally {
    $env:H3C_IPMITOOL = $oldToolEnv
    $env:PATH = $oldPathEnv
    Set-Variable -Name HOME -Value $oldHome -Force -Scope Global
    Remove-Item -LiteralPath $fakeHome -Recurse -Force -ErrorAction SilentlyContinue
}

# ==== 1b. Get-IpmiAddressFromBase ====
Write-Output '=== 1b. Get-IpmiAddressFromBase ==='
Assert-Equal (Get-IpmiAddressFromBase -Base 'https://10.0.0.12:443/') '10.0.0.12' -Msg '带协议/端口/尾斜杠应去端口与路径'
Assert-Equal (Get-IpmiAddressFromBase -Base 'https://10.0.0.12') '10.0.0.12' -Msg '仅协议前缀应得到纯 IP'
Assert-Equal (Get-IpmiAddressFromBase -Base 'http://bmc.local:8080') 'bmc.local' -Msg '主机名带端口应去端口'

# ==== 2. 值校验 ====
Write-Output '=== 2. Test-IpmiFruValue ==='
Assert-Throws { Test-IpmiFruValue -Key 'product_name' -Value '中文名称' } '中文应 throw'
Assert-Equal ([bool]($script:LastThrownMessage -match 'product_name' -and $script:LastThrownMessage -match '中文')) $true -Msg ('错误消息应含字段键与中文提示，实际：' + $script:LastThrownMessage)
Assert-Throws { Test-IpmiFruValue -Key 'product_name' -Value ('A' * 64) } '64 个 ASCII 应 throw'
Assert-Equal ([bool]($script:LastThrownMessage -match '63')) $true -Msg '长度错误应说明 63 字节上限'
Assert-Throws { Test-IpmiFruValue -Key 'product_name' -Value '' } '空值应 throw'
Assert-Throws { Test-IpmiFruValue -Key 'product_name' -Value '   ' } '全空白应 throw'
Assert-Equal (Test-IpmiFruValue -Key 'product_name' -Value ('A' * 63)) $true -Msg '63 字节边界应通过'

# ==== 3-6. Mock Redfish + Mock ipmitool 会话 ====
$tempDir = New-TempDir
$backupDir = Join-Path $tempDir 'backups'
Start-Mock -FruGen Bmc
try {
    $statePath = Join-Path $tempDir 'ipmi-state.json'
    $env:MOCK_IPMI_STATE = $statePath

    Connect-HDM -Base $MockBase -User admin -Pass admin
    $mode = Connect-FruSession -Base $MockBase -User admin -Pass admin
    Assert-Equal $mode 'RedfishBmc' -Msg 'Xorcore Mock 应为 RedfishBmc 模式'
    Initialize-IpmiFruSession -Tool $script:mockCmd -Address '127.0.0.1' -Port 623 -User admin -Pass admin -BackupDir $backupDir
    Assert-Equal $script:FruWriteMode 'Ipmi' -Msg '初始化后 FruWriteMode 应为 Ipmi'

    # ==== 4f. 备份镜像按 SN 命名（非法字符清洗 / 空回退 host）====
    $script:IpmiSn = 'MOCK-BMC-SN'
    $null = Set-FruInfo -Fru (Get-FruInfo -DeviceId 0) -Changes @{ product_name = 'SN-NAME' }
    $imgName = [IO.Path]::GetFileName([string]$script:IpmiLastBackup)
    Assert-Equal ($imgName -match '^FRU-MOCK-BMC-SN-\d{14}\.bin$') $true -Msg "备份镜像应按 SN 命名（实际：$imgName）"
    $script:IpmiSn = 'SN:AB /1'
    $null = Set-FruInfo -Fru (Get-FruInfo -DeviceId 0) -Changes @{ product_name = 'SN-SANITIZE' }
    $imgName2 = [IO.Path]::GetFileName([string]$script:IpmiLastBackup)
    Assert-Equal ($imgName2 -match '^FRU-SN-AB--1-\d{14}\.bin$') $true -Msg "SN 非法字符应清洗为 -（实际：$imgName2）"
    $script:IpmiSn = ''
    $null = Set-FruInfo -Fru (Get-FruInfo -DeviceId 0) -Changes @{ product_name = 'SN-FALLBACK' }
    $imgName3 = [IO.Path]::GetFileName([string]$script:IpmiLastBackup)
    Assert-Equal ($imgName3 -match '^FRU-127\.0\.0\.1-\d{14}\.bin$') $true -Msg "SN 为空应回退 host 命名（实际：$imgName3）"
    $script:IpmiSn = '   '
    $null = Set-FruInfo -Fru (Get-FruInfo -DeviceId 0) -Changes @{ product_name = 'SN-BLANK' }
    $imgName4 = [IO.Path]::GetFileName([string]$script:IpmiLastBackup)
    Assert-Equal ($imgName4 -match '^FRU-127\.0\.0\.1-\d{14}\.bin$') $true -Msg "SN 全空白应回退 host 命名（实际：$imgName4）"
    $script:IpmiSn = $null

    Write-Output '=== 3. IPMI 可写键 ==='
    $writable = @(Get-FruWritableKeys)
    Assert-Equal $writable.Count 12 -Msg 'IPMI 模式可写键应为 12 个'
    Assert-Equal (@($writable | Where-Object { $_ -eq 'configuration_model' }).Count) 0 -Msg '可写键不应含 configuration_model'

    Write-Output '=== 4. IPMI 按字段写入 + 备份 + 回读 ==='
    $fru = Get-FruInfo -DeviceId 0
    $payload = Set-FruInfo -Fru $fru -Changes @{ product_name = '2U Rack Server Test'; product_version = 'V9.9' }
    Assert-Equal $payload.Count 13 -Msg '返回 payload 应为 13 个 API 键'
    $fru2 = Get-FruInfo -DeviceId 0
    Assert-Equal $fru2.product.product_name '2U Rack Server Test' -Msg 'Get-FruInfo 回读 product_name 应为新值'
    Assert-Equal $fru2.product.product_version 'V9.9' -Msg 'Get-FruInfo 回读 product_version 应为新值'
    Assert-Equal ([bool]($script:IpmiLastBackup -and (Test-Path -LiteralPath $script:IpmiLastBackup -PathType Leaf))) $true -Msg '应生成整块备份镜像'
    Assert-Equal ((Get-Item -LiteralPath $script:IpmiLastBackup).Length) 1152 -Msg '备份镜像应为 1152 字节'
    $state = Read-MockIpmiState -Path $statePath
    Assert-Equal $state.fields.product_name '2U Rack Server Test' -Msg 'Mock 状态 product_name 应已变化'
    Assert-Equal $state.fields.product_version 'V9.9' -Msg 'Mock 状态 product_version 应已变化'

    Write-Output '=== 4b. stderr 告警不影响解析（$ErrorActionPreference=Stop）==='
    $savedPreference = $ErrorActionPreference
    $env:MOCK_IPMI_STDERR = '1'
    try {
        $ErrorActionPreference = 'Stop'
        $fieldsWithWarn = Get-IpmiFruFields
        Assert-Equal $fieldsWithWarn['product_name'] '2U Rack Server Test' -Msg 'stderr 告警时仍应成功解析字段'
        Assert-Equal $fieldsWithWarn['product_version'] 'V9.9' -Msg 'stderr 告警时 product_version 应正确'
    } finally {
        $env:MOCK_IPMI_STDERR = $null
        $ErrorActionPreference = $savedPreference
    }

    Write-Output '=== 4c. 值未变化跳过写入 ==='
    $stateBeforeSame = Read-MockIpmiState -Path $statePath
    $editBefore = [int]$stateBeforeSame.editCount
    $backupsBefore = @(Get-ChildItem -LiteralPath $backupDir -Filter '*.bin' -ErrorAction SilentlyContinue).Count
    $null = Set-FruInfo -Fru (Get-FruInfo -DeviceId 0) -Changes @{ product_name = '2U Rack Server Test'; product_version = 'V9.9' }
    $stateAfterSame = Read-MockIpmiState -Path $statePath
    $backupsAfter = @(Get-ChildItem -LiteralPath $backupDir -Filter '*.bin' -ErrorAction SilentlyContinue).Count
    Assert-Equal ([int]$stateAfterSame.editCount) $editBefore -Msg '值未变化时不应触发 fru edit'
    Assert-Equal $backupsAfter $backupsBefore -Msg '值未变化时不应产生新备份'

    Write-Output '=== 4d. resize 退出码 1 但已写入成功应回读确认 ==='
    $env:MOCK_IPMI_RESIZE_EXIT = '1'
    try {
        $null = Set-FruInfo -Fru (Get-FruInfo -DeviceId 0) -Changes @{ product_name = 'RESIZED-NAME' }
        Assert-Equal (Read-MockIpmiState -Path $statePath).fields.product_name 'RESIZED-NAME' -Msg 'resize（退出码 1）场景应视为写入成功'
    } finally {
        $env:MOCK_IPMI_RESIZE_EXIT = $null
    }

    Write-Output '=== 4e. FRU 头部越界偏移修复 ==='
    $brokenImg = Join-Path $tempDir 'broken-header.bin'
    $bytes = New-Object byte[] 1152
    for ($i = 0; $i -lt $bytes.Length; $i++) { $bytes[$i] = 0xFF }
    $bytes[0] = 0x01; $bytes[1] = 0x00; $bytes[2] = 0x01; $bytes[3] = 0x04; $bytes[4] = 0x0B; $bytes[5] = 0xD8; $bytes[6] = 0x00; $bytes[7] = 0x17
    [IO.File]::WriteAllBytes($brokenImg, $bytes)
    $fixedImg = Repair-IpmiFruImageHeader -ImagePath $brokenImg
    Assert-Equal ([bool]($null -ne $fixedImg)) $true -Msg '越界 multirecord 偏移（1728 > 1152）应触发修复'
    if ($fixedImg) {
        $fb = [IO.File]::ReadAllBytes($fixedImg)
        Assert-Equal ([int]$fb[5]) 0 -Msg '越界偏移应被清零'
        Assert-Equal ([int]$fb[7]) 0xEF -Msg '头部校验和应重算为 EF'
        Remove-Item -LiteralPath $fixedImg -Force -ErrorAction SilentlyContinue
    }
    $validImg = Join-Path $tempDir 'valid-header.bin'
    $vb = [byte[]]$bytes.Clone()
    $vb[5] = 0x00; $vb[7] = 0xEF
    [IO.File]::WriteAllBytes($validImg, $vb)
    Assert-Equal ([bool]($null -eq (Repair-IpmiFruImageHeader -ImagePath $validImg))) $true -Msg '头部正常时不应返回修复镜像'

    Write-Output '=== 5. 字段故障自动恢复 ==='
    $beforeName = [string](Read-MockIpmiState -Path $statePath).fields.product_name
    $beforePart = [string](Read-MockIpmiState -Path $statePath).fields.product_part_number
    Set-MockFailField -Path $statePath -Coord 'p2'
    Assert-Throws {
        Set-FruInfo -Fru (Get-FruInfo -DeviceId 0) -Changes @{ product_name = 'SHOULD-ROLLBACK'; product_part_number = 'BAD-PART' }
    } '注入 p2 故障应 throw'
    Assert-Equal ([bool]($script:LastThrownMessage -match '恢复')) $true -Msg ('错误消息应说明自动恢复，实际：' + $script:LastThrownMessage)
    $afterFail = Read-MockIpmiState -Path $statePath
    Assert-Equal $afterFail.fields.product_name $beforeName -Msg '失败后 product_name 应回滚到修改前'
    Assert-Equal $afterFail.fields.product_part_number $beforePart -Msg '失败后 product_part_number 应回滚到修改前'
    Set-MockFailField -Path $statePath -Coord ''

    Write-Output '=== 6. Restore-IpmiFruImage ==='
    Set-IpmiFruField -Key 'product_version' -Value 'V-BACKUP'
    $image = Backup-IpmiFruImage -BackupDir $backupDir
    Assert-Equal ((Get-Item -LiteralPath $image).Length) 1152 -Msg '手工备份镜像应为 1152 字节'
    Set-IpmiFruField -Key 'product_version' -Value 'V-CHANGED'
    $changedFields = Get-IpmiFruFields
    Assert-Equal $changedFields['product_version'] 'V-CHANGED' -Msg '恢复前字段应为 V-CHANGED'
    Restore-IpmiFruImage -ImagePath $image
    $restoredFields = Get-IpmiFruFields
    Assert-Equal $restoredFields['product_version'] 'V-BACKUP' -Msg '恢复后字段应回到备份时值'
} finally {
    $env:MOCK_IPMI_STATE = $null
    Stop-Mock
    Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
}

# ==== 7. 入口脚本子进程 ====
Write-Output '=== 7. 入口脚本子进程 ==='
$tempDir2 = New-TempDir
$backupDir2 = Join-Path $tempDir2 'backups'
Start-Mock -FruGen Bmc
try {
    $statePath2 = Join-Path $tempDir2 'ipmi-state.json'
    $env:MOCK_IPMI_STATE = $statePath2
    $commonArgs = @(
        '-Base', $MockBase, '-User', 'admin', '-Pass', 'admin',
        '-Action', 'Set', '-DeviceId', '0',
        '-Set', 'product_name=IPMI-NAME',
        '-BackupDir', $backupDir2, '-Force'
    )
    $r1 = Invoke-FruScript ($commonArgs + @('-IpmiTool', $script:mockCmd))
    Assert-Equal $r1.ExitCode 0 -Msg ('-IpmiTool 写入应成功，输出：' + $r1.Output)
    Assert-Equal (Read-MockIpmiState -Path $statePath2).fields.product_name 'IPMI-NAME' -Msg '子进程写入后 Mock 状态应变化'

    $r2 = Invoke-FruScript ($commonArgs + @('-NoIpmi'))
    Assert-Equal ([bool]($r2.ExitCode -ne 0)) $true -Msg ('-NoIpmi 修改 product_name 应失败，输出：' + $r2.Output)
    Assert-Equal ([bool]($r2.Output -match 'IPMI|ipmitool')) $true -Msg ('失败输出应提示 IPMI/ipmitool，实际：' + $r2.Output)
} finally {
    $env:MOCK_IPMI_STATE = $null
    Stop-Mock
    Remove-Item -LiteralPath $tempDir2 -Recurse -Force -ErrorAction SilentlyContinue
}

# ==== 7b. 无可用 FRU 会话（BmcMalformed）+ IPMI 兜底 ====
$tempDir7b = New-TempDir
$backupDir7b = Join-Path $tempDir7b 'backups'
$statePath7b = Join-Path $tempDir7b 'ipmi-state.json'
Start-Mock -FruGen BmcMalformed
$env:MOCK_IPMI_STATE = $statePath7b
$outDir7b = Join-Path $env:TEMP ('fru-ipmi-fb-show-' + [guid]::NewGuid().ToString('N'))
$outDir7bSet = Join-Path $env:TEMP ('fru-ipmi-fb-set-' + [guid]::NewGuid().ToString('N'))
try {
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-DeviceId', '0',
                            '-IpmiTool', $script:mockCmd, '-Yes', '-OutDir', $outDir7b)
    Assert-Equal $r.ExitCode 0 -Msg "BmcMalformed Show 应兜底成功（输出：$($r.Output)）"
    $result = Get-Content -LiteralPath (Join-Path $outDir7b 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.success $true -Msg '兜底 Show result.success'
    Assert-Equal (@($result.writable).Count) 12 -Msg "兜底 Show writable 应为 12 键（实际：$( @($result.writable).Count )）"
    Assert-Equal (@($result.fields).Count) 12 -Msg "兜底 Show fields 应为 12 项（实际：$( @($result.fields).Count )）"
    Assert-Equal $result.mode 'Ipmi' -Msg "兜底 Show result.mode 应为 Ipmi（实际：$($result.mode)）"
    $r2 = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Set', '-DeviceId', '0',
                             '-Set', 'product_name=IPMI-ONLY', '-Force', '-Yes', '-OutDir', $outDir7bSet,
                             '-IpmiTool', $script:mockCmd)
    Assert-Equal $r2.ExitCode 0 -Msg "BmcMalformed Set 应兜底写成功（输出：$($r2.Output)）"
    $state7b = Read-MockIpmiState -Path $statePath7b
    Assert-Equal $state7b.fields.product_name 'IPMI-ONLY' -Msg '兜底 Set 后 mock 状态 product_name 应已变化'
} finally {
    Stop-Mock
    $env:MOCK_IPMI_STATE = $null
    Remove-Item -Recurse -Force $outDir7b, $outDir7bSet -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $tempDir7b -ErrorAction SilentlyContinue
}

# ==== 7c. 无可用 FRU 会话 + 无 IPMI（-NoIpmi）→ 保持原报错 exit 1 ====
$tempDir7c = New-TempDir
$outDir7c = Join-Path $env:TEMP ('fru-ipmi-fb-nono-' + [guid]::NewGuid().ToString('N'))
Start-Mock -FruGen BmcMalformed
try {
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-DeviceId', '0',
                            '-NoIpmi', '-Yes', '-OutDir', $outDir7c)
    Assert-Equal $r.ExitCode 1 -Msg "BmcMalformed + -NoIpmi 应保持报错 exit 1（输出：$($r.Output)）"
    Assert-Equal ($r.Output -match '网页登录失败|FRU') $true -Msg "BmcMalformed + -NoIpmi 输出应含原 FRU 会话错误（输出：$($r.Output)）"
    $result = Get-Content -LiteralPath (Join-Path $outDir7c 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.success $false -Msg '-NoIpmi 兜底失败 result.success 应为 false'
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $outDir7c -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $tempDir7c -ErrorAction SilentlyContinue
}

# ==== 7d. Legacy（Web 可用）+ -IpmiPreferred → 优先走 IPMI ====
$tempDir7d = New-TempDir
$statePath7d = Join-Path $tempDir7d 'ipmi-state.json'
$outDir7d = Join-Path $env:TEMP ('fru-ipmi-pref-show-' + [guid]::NewGuid().ToString('N'))
$outDir7dSet = Join-Path $env:TEMP ('fru-ipmi-pref-set-' + [guid]::NewGuid().ToString('N'))
Start-Mock -AuthMode Basic   # Legacy /api/fru，Web 可用
$env:MOCK_IPMI_STATE = $statePath7d
try {
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-DeviceId', '0',
                            '-IpmiPreferred', '-IpmiTool', $script:mockCmd, '-Yes', '-OutDir', $outDir7d)
    Assert-Equal $r.ExitCode 0 -Msg "IpmiPreferred Show 应成功（输出：$($r.Output)）"
    $result = Get-Content -LiteralPath (Join-Path $outDir7d 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.mode 'Ipmi' -Msg "IpmiPreferred Show result.mode 应为 Ipmi（实际：$($result.mode)）"
    Assert-Equal (@($result.writable).Count) 12 -Msg "IpmiPreferred Show writable 应为 12 键（实际：$( @($result.writable).Count )）"
    Assert-Equal (@($result.fields).Count) 12 -Msg "IpmiPreferred Show fields 应为 12 项（实际：$( @($result.fields).Count )）"
    $r2 = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Set', '-DeviceId', '0',
                             '-Set', 'product_name=PREF-IPMI', '-Force', '-Yes', '-OutDir', $outDir7dSet,
                             '-IpmiPreferred', '-IpmiTool', $script:mockCmd)
    Assert-Equal $r2.ExitCode 0 -Msg "IpmiPreferred Set 应成功（输出：$($r2.Output)）"
    $state7d = Read-MockIpmiState -Path $statePath7d
    Assert-Equal $state7d.fields.product_name 'PREF-IPMI' -Msg 'IpmiPreferred Set 后 mock 状态 product_name 应已变化'
} finally {
    Stop-Mock
    $env:MOCK_IPMI_STATE = $null
    Remove-Item -Recurse -Force $outDir7d, $outDir7dSet -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $tempDir7d -ErrorAction SilentlyContinue
}

# ==== 7e. Legacy + -IpmiPreferred -NoIpmi → NoIpmi 优先，走 Web ====
$tempDir7e = New-TempDir
$outDir7e = Join-Path $env:TEMP ('fru-ipmi-pref-nono-' + [guid]::NewGuid().ToString('N'))
Start-Mock -AuthMode Basic
try {
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-DeviceId', '0',
                            '-IpmiPreferred', '-NoIpmi', '-Yes', '-OutDir', $outDir7e)
    Assert-Equal $r.ExitCode 0 -Msg "IpmiPreferred + -NoIpmi Show 应成功（输出：$($r.Output)）"
    $result = Get-Content -LiteralPath (Join-Path $outDir7e 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.mode 'Web' -Msg "IpmiPreferred + -NoIpmi result.mode 应为 Web（实际：$($result.mode)）"
    Assert-Equal (@($result.writable).Count) 13 -Msg "IpmiPreferred + -NoIpmi writable 应为 13 键（实际：$( @($result.writable).Count )）"
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $outDir7e -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $tempDir7e -ErrorAction SilentlyContinue
}

# ==== 7f. RedfishBmc（会话成功）+ 不带 -IpmiPreferred → IPMI 兜底，mode 为 Ipmi ====
$tempDir7f = New-TempDir
$statePath7f = Join-Path $tempDir7f 'ipmi-state.json'
$outDir7f = Join-Path $env:TEMP ('fru-ipmi-bmc-fb-' + [guid]::NewGuid().ToString('N'))
Start-Mock -FruGen Bmc
$env:MOCK_IPMI_STATE = $statePath7f
try {
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-DeviceId', '0',
                            '-IpmiTool', $script:mockCmd, '-Yes', '-OutDir', $outDir7f)
    Assert-Equal $r.ExitCode 0 -Msg "RedfishBmc 未带 -IpmiPreferred 应成功（输出：$($r.Output)）"
    $result = Get-Content -LiteralPath (Join-Path $outDir7f 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.mode 'Ipmi' -Msg "RedfishBmc 未带 -IpmiPreferred 时 result.mode 应为 Ipmi（实际：$($result.mode)）"
    Assert-Equal (@($result.writable).Count) 12 -Msg "RedfishBmc 未带 -IpmiPreferred writable 应为 12 键（实际：$( @($result.writable).Count )）"
} finally {
    Stop-Mock
    $env:MOCK_IPMI_STATE = $null
    Remove-Item -Recurse -Force $outDir7f -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $tempDir7f -ErrorAction SilentlyContinue
}

# ==== 7g. RedfishStandard（华为等标准品牌）+ 不带 -IpmiPreferred → 自动启用 IPMI，mode 为 Ipmi ====
$tempDir7g = New-TempDir
$statePath7g = Join-Path $tempDir7g 'ipmi-state.json'
$outDir7g = Join-Path $env:TEMP ('fru-ipmi-std-' + [guid]::NewGuid().ToString('N'))
Start-Mock -AuthMode Basic -Brand Huawei
$env:MOCK_IPMI_STATE = $statePath7g
try {
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-DeviceId', '0',
                            '-IpmiTool', $script:mockCmd, '-Yes', '-OutDir', $outDir7g)
    Assert-Equal $r.ExitCode 0 -Msg "RedfishStandard 未带 -IpmiPreferred 应成功（输出：$($r.Output)）"
    $result = Get-Content -LiteralPath (Join-Path $outDir7g 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.mode 'Ipmi' -Msg "RedfishStandard 未带 -IpmiPreferred 时 result.mode 应为 Ipmi（实际：$($result.mode)）"
    Assert-Equal (@($result.writable).Count) 12 -Msg "RedfishStandard 自动 IPMI writable 应为 12 键（实际：$( @($result.writable).Count )）"
} finally {
    Stop-Mock
    $env:MOCK_IPMI_STATE = $null
    Remove-Item -Recurse -Force $outDir7g -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $tempDir7g -ErrorAction SilentlyContinue
}

# ==== 8. Ipmi 模式 writable 键集回归锁定（12 键，不含 configuration_model）====
# 注意：Get-FruWritableKeys 在 FruWriteMode='Ipmi' 时短路返回（scripts/H3C-Redfish-Lib.ps1），
#       FruAuthMode 在该分支不参与判定，因此本用例不构成 OEM 自动启用 IPMI
#       （scripts/H3C-FRU.ps1 的 $assetOnlyFru）的端到端验证；端到端覆盖见 7g 项。
Write-Output '=== 8. Ipmi 模式 writable 键集回归锁定 ==='
$savedWriteMode = $script:FruWriteMode
$savedAuthMode = $script:FruAuthMode
try {
    $script:FruWriteMode = 'Ipmi'
    $script:FruAuthMode = 'RedfishOem'
    $keys = @(Get-FruWritableKeys)
    Assert-Equal $keys.Count 12 -Msg "RedfishOem + Ipmi writable 应为 12 键（实际：$($keys.Count)）"
    Assert-Equal ($keys -contains 'configuration_model') $false -Msg 'Ipmi 通道 writable 不应含 configuration_model'
} finally {
    $script:FruWriteMode = $savedWriteMode
    $script:FruAuthMode = $savedAuthMode
}

Write-Output 'ALL TESTS PASSED: test-fru-ipmi.ps1'
exit 0
