# tests/test-fru-ipmi.ps1
# IPMI FRU 通道测试（中科可控 XorcoreBMC 风格设备；mock ipmitool 多设备）
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-ipmi.ps1
#
# 覆盖：
#   1. Resolve-IpmiToolPath 显式命中 / 无候选返回 $null；Get-IpmiAddressFromBase
#   2. Test-IpmiFruValue 中文/超长/空值拒绝，63 字节边界通过
#   3. Ipmi 模式可写键为 12 个（不含 configuration_model）
#   3a. Get-IpmiFruDeviceList 枚举 3 个设备（含纯空设备 16=PSU0），id/name/字段来自各自镜像
#   3b. Get-IpmiFruFields -FruId 按设备读取，设备 0 与 9 互不串（缺省为设备 0）
#   3c. Get-IpmiFruDeviceSize -FruId 读各设备容量；FruId 越界（非 0-255）拒绝
#   3d. Get-IpmiFruDeviceName 取设备名，未知 id 返回 System
#   3e. Backup/Restore-IpmiFruImage 按 -FruId 备份与恢复，不影响其它设备
#   3f. 备份镜像命名（SN / 非法字符清洗 / 空 SN 回退 host）
#   3g. stderr 告警不影响解析（$ErrorActionPreference=Stop）
#   3h. Repair-IpmiFruImageHeader 修复越界 multirecord 偏移
#   3i. Reset/Initialize-IpmiFruSession 清空设备列表缓存
#   3j. 非 0 设备号的字段写入被拒绝（不写设备 0、不产生 fru write）
#   3k. 值未变化跳过写入（提前返回 13 键 payload，不备份不写入）
#   3l. 单设备枚举用 @() 包裹语义正确（Count=1、索引取到设备）
#   7. 入口脚本子进程：-NoIpmi 拒绝非资产标签字段
#  7r. 入口脚本子进程：-RestoreImage 按 -DeviceId 恢复到目标设备
#  7b. 无可用 FRU 会话（BmcMalformed）+ IPMI 兜底 Show
#  7c. 无可用 FRU 会话 + -NoIpmi → 保持原报错 exit 1
#  7d. Legacy（Web 可用）+ -IpmiPreferred → 优先走 IPMI
#  7e. Legacy + -IpmiPreferred -NoIpmi → NoIpmi 优先，走 Web
#  7f. RedfishBmc（会话成功）未带 -IpmiPreferred → IPMI 兜底，mode 为 Ipmi
#  7g. RedfishStandard（华为等标准品牌）未带 -IpmiPreferred → 自动启用 IPMI
#   8. Ipmi 模式 writable 键集回归锁定（12 键，不含 configuration_model）；
#      Get-FruWritableKeys 在 Ipmi 分支短路返回、FruAuthMode 不参与判定，故本项不构成 OEM 自动启用 IPMI 的验证
#
# 注：本文件的 IPMI 写入（fru edit）已由镜像级改写替代，写入相关用例在后续任务中重建；
#     此处不覆盖 Set-FruInfo 写入路径，只覆盖设备号贯通与读/备份/恢复/枚举。

$ErrorActionPreference = 'Stop'
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'fru-fixtures.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $script:testRoot) 'scripts\H3C-Redfish-Lib.ps1')

$MockBase = Get-TestMockBase
$script:rootDir = Split-Path -Parent $script:testRoot
$script:fruScript = Join-Path $script:rootDir 'scripts\H3C-FRU.ps1'
$script:mockCmd = Join-Path $script:testRoot 'mock-ipmitool.cmd'
$script:LastThrownMessage = ''

# 三设备夹具：0=Builtin（192B，chassis/board/product 三区）、9=RISERA（256B，仅 board 区）、
# 16=PSU0（256B，仅 8 字节头、无任何区，用于验证「纯空设备」仍能被枚举）。
# boardSerial 刻意取不同值，便于断言各设备「互不串」。
$script:imgBuiltin = New-FruImageBytes `
    -Board @{ 0 = 'Inspur'; 1 = 'Builtin'; 2 = 'SN-BUILTIN'; 3 = 'PN-BUILTIN' } `
    -Product @{ 0 = 'Inspur'; 1 = 'Builtin'; 2 = 'PPN-BUILTIN'; 3 = 'V1'; 4 = 'PSN-BUILTIN'; 5 = 'TAG-BUILTIN' } `
    -Chassis @{ 0 = 'CPN-BUILTIN'; 1 = 'CSN-BUILTIN' } -Length 192
$script:imgRisera = New-FruImageBytes `
    -Board @{ 0 = 'Inspur'; 1 = 'RI'; 2 = 'SN-RISERA'; 3 = 'GZRI-03405-102' } `
    -Product $null -Length 256
$script:imgPsu0 = New-FruImageBytes -Board $null -Product $null -Chassis $null -Length 256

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
    $json = $State | ConvertTo-Json -Depth 8
    [IO.File]::WriteAllText($Path, $json, (New-Object System.Text.UTF8Encoding($false)))
}

# 用 Task 1 夹具生成 mock 状态文件（0=Builtin、9=RISERA、16=PSU0），由测试自己落盘到 $env:MOCK_IPMI_STATE
function New-TestIpmiState {
    param([string]$Path)
    $json = New-MockIpmiStateJson -Devices @(
        @{ Id = 0; Name = 'Builtin'; Image = $script:imgBuiltin },
        @{ Id = 9; Name = 'RISERA'; Image = $script:imgRisera },
        @{ Id = 16; Name = 'PSU0'; Image = $script:imgPsu0 }
    )
    [IO.File]::WriteAllText($Path, $json, (New-Object System.Text.UTF8Encoding($false)))
}

# 直接改写 mock 状态里某设备的镜像（模拟设备侧内容变化，用于验证恢复）
function Set-MockDeviceImage {
    param([string]$Path, [int]$Id, [byte[]]$Image)
    $s = Read-MockIpmiState -Path $Path
    foreach ($d in @($s.devices)) {
        if ([int]$d.id -eq $Id) { $d.image = [Convert]::ToBase64String($Image) }
    }
    Write-MockIpmiState -Path $Path -State $s
}

function Get-MockDeviceImageBase64 {
    param([string]$Path, [int]$Id)
    foreach ($d in @((Read-MockIpmiState -Path $Path).devices)) {
        if ([int]$d.id -eq $Id) { return [string]$d.image }
    }
    return ''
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

# ==== 3. Mock Redfish + Mock ipmitool 多设备会话 ====
$tempDir = New-TempDir
$backupDir = Join-Path $tempDir 'backups'
Start-Mock -FruGen Bmc
try {
    $statePath = Join-Path $tempDir 'ipmi-state.json'
    $env:MOCK_IPMI_STATE = $statePath
    New-TestIpmiState -Path $statePath

    Connect-HDM -Base $MockBase -User admin -Pass admin
    $mode = Connect-FruSession -Base $MockBase -User admin -Pass admin
    Assert-Equal $mode 'RedfishBmc' -Msg 'Xorcore Mock 应为 RedfishBmc 模式'
    Initialize-IpmiFruSession -Tool $script:mockCmd -Address '127.0.0.1' -Port 623 -User admin -Pass admin -BackupDir $backupDir
    Assert-Equal $script:FruWriteMode 'Ipmi' -Msg '初始化后 FruWriteMode 应为 Ipmi'

    Write-Output '=== 3. IPMI 可写键 ==='
    $writable = @(Get-FruWritableKeys)
    Assert-Equal $writable.Count 12 -Msg 'IPMI 模式可写键应为 12 个'
    Assert-Equal (@($writable | Where-Object { $_ -eq 'configuration_model' }).Count) 0 -Msg '可写键不应含 configuration_model'

    Write-Output '=== 3a. Get-IpmiFruDeviceList 多设备枚举 ==='
    # 常规输出契约：函数输出 0..n 个对象，调用方统一用 @() 包裹
    $devices = @(Get-IpmiFruDeviceList)
    Assert-Equal $devices.Count 3 -Msg "应枚举到 3 个 FRU 设备（实际：$($devices.Count)）"
    Assert-Equal ([int]$devices[0].id) 0 -Msg '第 1 个设备 id 应为 0'
    Assert-Equal $devices[0].name 'Builtin' -Msg '第 1 个设备名应为 Builtin'
    Assert-Equal $devices[0].boardSerial 'SN-BUILTIN' -Msg '设备 0 boardSerial 应来自其镜像'
    Assert-Equal $devices[0].productName 'Builtin' -Msg '设备 0 productName 应来自其镜像'
    Assert-Equal ([int]$devices[1].id) 9 -Msg '第 2 个设备 id 应为 9'
    Assert-Equal $devices[1].name 'RISERA' -Msg '第 2 个设备名应为 RISERA'
    Assert-Equal $devices[1].boardSerial 'SN-RISERA' -Msg '设备 9 boardSerial 应来自其镜像'
    Assert-Equal $devices[1].boardProduct 'RI' -Msg '设备 9 boardProduct 应来自其镜像'
    Assert-Equal $devices[1].productName '' -Msg '设备 9 无 product 区，productName 应为空'
    Assert-Equal ([int]$devices[2].id) 16 -Msg '第 3 个设备 id 应为 16'
    Assert-Equal $devices[2].name 'PSU0' -Msg '第 3 个设备名应为 PSU0'
    Assert-Equal ($devices[2].boardMfg + $devices[2].boardProduct + $devices[2].boardSerial + $devices[2].productMfg + $devices[2].productName + $devices[2].productSerial) '' -Msg '纯空设备（无任何区）六个字段应全为空串'

    Write-Output '=== 3b. Get-IpmiFruFields 按 -FruId 读取（互不串）==='
    $fields9 = Get-IpmiFruFields -FruId 9
    Assert-Equal $fields9['board_serial_number'] 'SN-RISERA' -Msg '设备 9 board_serial_number'
    Assert-Equal $fields9['board_manufacturer'] 'Inspur' -Msg '设备 9 board_manufacturer'
    Assert-Equal $fields9['board_part_number'] 'GZRI-03405-102' -Msg '设备 9 board_part_number'
    Assert-Equal $fields9['product_name'] '' -Msg '设备 9 无 product 区，product_name 应为空'
    $fields0 = Get-IpmiFruFields -FruId 0
    Assert-Equal $fields0['board_serial_number'] 'SN-BUILTIN' -Msg '设备 0 board_serial_number'
    Assert-Equal $fields0['product_name'] 'Builtin' -Msg '设备 0 product_name'
    Assert-Equal $fields0['chassis_part_number'] 'CPN-BUILTIN' -Msg '设备 0 chassis_part_number'
    Assert-Equal (@($fields0.Keys).Count) 12 -Msg '字段契约应为 12 键'
    $fields9Again = Get-IpmiFruFields -FruId 9
    Assert-Equal $fields9Again['board_serial_number'] 'SN-RISERA' -Msg '再次读设备 9 不应被设备 0 串扰'
    $fieldsDefault = Get-IpmiFruFields
    Assert-Equal $fieldsDefault['board_serial_number'] 'SN-BUILTIN' -Msg '缺省 FruId 应读设备 0'

    Write-Output '=== 3c. Get-IpmiFruDeviceSize 按 -FruId ==='
    Assert-Equal (Get-IpmiFruDeviceSize -FruId 0) 192 -Msg '设备 0 容量应为其镜像长度'
    Assert-Equal (Get-IpmiFruDeviceSize -FruId 9) 256 -Msg '设备 9 容量应为其镜像长度'
    Assert-Equal (Get-IpmiFruDeviceSize) 192 -Msg '缺省 FruId 容量应读设备 0'
    Assert-Throws { Get-IpmiFruDeviceSize -FruId 300 } 'FruId 超出 0-255 应 throw'
    Assert-Equal ([bool]($script:LastThrownMessage -match '0-255|范围')) $true -Msg ('越界消息应说明 0-255 范围，实际：' + $script:LastThrownMessage)
    Assert-Throws { Get-IpmiFruFields -FruId 256 } 'FruId 256 应 throw'

    Write-Output '=== 3d. Get-IpmiFruDeviceName ==='
    Assert-Equal (Get-IpmiFruDeviceName -FruId 9) 'RISERA' -Msg '设备 9 名称应为 RISERA'
    Assert-Equal (Get-IpmiFruDeviceName -FruId 0) 'Builtin' -Msg '设备 0 名称应为 Builtin'
    Assert-Equal (Get-IpmiFruDeviceName) 'Builtin' -Msg '缺省 FruId 应取设备 0 名称'
    Assert-Equal (Get-IpmiFruDeviceName -FruId 15) 'System' -Msg '未知设备号应返回 System'

    Write-Output '=== 3e. Backup/Restore 按 -FruId ==='
    $backup9 = Backup-IpmiFruImage -BackupDir $backupDir -FruId 9 -DeviceName 'RISERA'
    Assert-Equal (Get-Item -LiteralPath $backup9).Length 256 -Msg '设备 9 备份镜像长度应为 256 字节'
    Assert-Equal ((Get-Item -LiteralPath $backup9).Length) (Get-IpmiFruDeviceSize -FruId 9) -Msg '备份镜像长度应与设备 9 容量一致'
    $dev0ImageBefore = Get-MockDeviceImageBase64 -Path $statePath -Id 0
    $mutated9 = New-FruImageBytes -Board @{ 0 = 'Inspur'; 1 = 'RI'; 2 = 'SN-MUTATED'; 3 = 'GZRI-03405-102' } -Product $null -Length 256
    Set-MockDeviceImage -Path $statePath -Id 9 -Image $mutated9
    $mutatedFields = Get-IpmiFruFields -FruId 9
    Assert-Equal $mutatedFields['board_serial_number'] 'SN-MUTATED' -Msg '注入后设备 9 应为 SN-MUTATED'
    Restore-IpmiFruImage -ImagePath $backup9 -FruId 9
    $restoredFields = Get-IpmiFruFields -FruId 9
    Assert-Equal $restoredFields['board_serial_number'] 'SN-RISERA' -Msg '恢复后设备 9 字段应回到备份时值'
    Assert-Equal (Get-MockDeviceImageBase64 -Path $statePath -Id 0) $dev0ImageBefore -Msg '恢复设备 9 不应改动设备 0 镜像'
    $dev0Fields = Get-IpmiFruFields -FruId 0
    Assert-Equal $dev0Fields['board_serial_number'] 'SN-BUILTIN' -Msg '恢复设备 9 后设备 0 字段不变'

    Write-Output '=== 3f. 备份镜像命名（SN / 清洗 / 回退 host）==='
    $script:IpmiSn = 'MOCK-BMC-SN'
    $backup0 = Backup-IpmiFruImage -BackupDir $backupDir -FruId 0
    Assert-Equal (Get-Item -LiteralPath $backup0).Length 192 -Msg '设备 0 备份镜像长度应为 192 字节'
    $imgName = [IO.Path]::GetFileName([string]$backup0)
    Assert-Equal ($imgName -match '^FRU-MOCK-BMC-SN-\d{14}\.bin$') $true -Msg "备份镜像应按 SN 命名（实际：$imgName）"
    $script:IpmiSn = 'SN:AB /1'
    $imgName2 = [IO.Path]::GetFileName([string](Backup-IpmiFruImage -BackupDir $backupDir -FruId 0))
    Assert-Equal ($imgName2 -match '^FRU-SN-AB--1-\d{14}\.bin$') $true -Msg "SN 非法字符应清洗为 -（实际：$imgName2）"
    $script:IpmiSn = ''
    $imgName3 = [IO.Path]::GetFileName([string](Backup-IpmiFruImage -BackupDir $backupDir -FruId 0))
    Assert-Equal ($imgName3 -match '^FRU-127\.0\.0\.1-\d{14}\.bin$') $true -Msg "SN 为空应回退 host 命名（实际：$imgName3）"
    $script:IpmiSn = '   '
    $imgName4 = [IO.Path]::GetFileName([string](Backup-IpmiFruImage -BackupDir $backupDir -FruId 0))
    Assert-Equal ($imgName4 -match '^FRU-127\.0\.0\.1-\d{14}\.bin$') $true -Msg "SN 全空白应回退 host 命名（实际：$imgName4）"
    $script:IpmiSn = $null

    Write-Output '=== 3g. stderr 告警不影响解析（$ErrorActionPreference=Stop）==='
    $savedPreference = $ErrorActionPreference
    $env:MOCK_IPMI_STDERR = '1'
    try {
        $ErrorActionPreference = 'Stop'
        $fieldsWithWarn = Get-IpmiFruFields -FruId 0
        Assert-Equal $fieldsWithWarn['product_name'] 'Builtin' -Msg 'stderr 告警时仍应成功解析字段'
        Assert-Equal $fieldsWithWarn['board_serial_number'] 'SN-BUILTIN' -Msg 'stderr 告警时 board_serial_number 应正确'
    } finally {
        $env:MOCK_IPMI_STDERR = $null
        $ErrorActionPreference = $savedPreference
    }

    Write-Output '=== 3h. FRU 头部越界偏移修复 ==='
    $brokenImg = Join-Path $tempDir 'broken-header.bin'
    $bytes = New-Object byte[] 256
    for ($i = 0; $i -lt $bytes.Length; $i++) { $bytes[$i] = 0xFF }
    $bytes[0] = 0x01; $bytes[1] = 0x00; $bytes[2] = 0x01; $bytes[3] = 0x04; $bytes[4] = 0x0B; $bytes[5] = 0xD8; $bytes[6] = 0x00; $bytes[7] = 0x17
    [IO.File]::WriteAllBytes($brokenImg, $bytes)
    $fixedImg = Repair-IpmiFruImageHeader -ImagePath $brokenImg
    Assert-Equal ([bool]($null -ne $fixedImg)) $true -Msg '越界 multirecord 偏移（1728 > 256）应触发修复'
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

    Write-Output '=== 3i. 会话重置清空设备列表缓存 ==='
    $null = Get-IpmiFruDeviceName -FruId 9
    Assert-Equal ([bool]($null -ne $script:IpmiDeviceListCache)) $true -Msg '读取设备名后应填充设备列表缓存'
    Reset-IpmiFruSession
    Assert-Equal ($null -eq $script:IpmiDeviceListCache) $true -Msg 'Reset-IpmiFruSession 应清空设备列表缓存'
    $script:IpmiDeviceListCache = @()
    Initialize-IpmiFruSession -Tool $script:mockCmd -Address '127.0.0.1' -Port 623 -User admin -Pass admin -BackupDir $backupDir
    Assert-Equal ($null -eq $script:IpmiDeviceListCache) $true -Msg 'Initialize-IpmiFruSession 应清空设备列表缓存'

    Write-Output '=== 3j. 非 0 设备号的字段写入被拒绝 ==='
    $dev0B64 = Get-MockDeviceImageBase64 -Path $statePath -Id 0
    $dev9B64 = Get-MockDeviceImageBase64 -Path $statePath -Id 9
    $writesBefore = [int](Read-MockIpmiState -Path $statePath).writeCount
    Assert-Throws { Set-FruInfoIpmi -Fru $null -Changes @{ product_name = 'SHOULD-NOT-WRITE' } -FruId 9 } '非 0 设备号写入应 throw'
    Assert-Equal ([bool]($script:LastThrownMessage -match '拒绝')) $true -Msg ('错误消息应说明拒绝，实际：' + $script:LastThrownMessage)
    Assert-Equal (Get-MockDeviceImageBase64 -Path $statePath -Id 0) $dev0B64 -Msg '设备 0 镜像不应被改动'
    Assert-Equal (Get-MockDeviceImageBase64 -Path $statePath -Id 9) $dev9B64 -Msg '设备 9 镜像不应被改动'
    Assert-Equal ([int](Read-MockIpmiState -Path $statePath).writeCount) $writesBefore -Msg '拒绝时不应发生任何 fru write'
    Assert-Throws { Set-FruInfoIpmi -Fru $null -Changes @{ product_name = 'SHOULD-NOT-WRITE' } -FruId 999 } '越界 FruId 写入应 throw'
    Assert-Equal ([bool]($script:LastThrownMessage -match '0-255|范围')) $true -Msg ('越界应优先报范围错误而非「后续任务实现」，实际：' + $script:LastThrownMessage)

    Write-Output '=== 3k. 值未变化跳过写入（提前返回 13 键 payload）==='
    $writesBefore2 = [int](Read-MockIpmiState -Path $statePath).writeCount
    $backupsBefore = @(Get-ChildItem -LiteralPath $backupDir -Filter '*.bin' -ErrorAction SilentlyContinue).Count
    $samePayload = Set-FruInfoIpmi -Fru $null -Changes @{ product_name = 'Builtin' }
    Assert-Equal $samePayload.Count 13 -Msg "未变化时返回 payload 应为 13 个 API 键（实际：$($samePayload.Count)）"
    Assert-Equal ([string]$samePayload[$script:FruFields['product_name'].Api]) 'Builtin' -Msg 'payload 应带当前 product_name'
    Assert-Equal ([int](Read-MockIpmiState -Path $statePath).writeCount) $writesBefore2 -Msg '值未变化时不应写入'
    Assert-Equal (@(Get-ChildItem -LiteralPath $backupDir -Filter '*.bin' -ErrorAction SilentlyContinue).Count) $backupsBefore -Msg '值未变化时不应产生新备份'

    Write-Output '=== 3l. 单设备枚举用 @() 包裹语义正确 ==='
    $soloJson = New-MockIpmiStateJson -Devices @(@{ Id = 9; Name = 'RISERA'; Image = $script:imgRisera })
    [IO.File]::WriteAllText($statePath, $soloJson, (New-Object System.Text.UTF8Encoding($false)))
    Assert-Equal (@(Get-IpmiFruDeviceList).Count) 1 -Msg '单设备枚举用 @() 包裹后应为 1 项'
    Assert-Equal (@(Get-IpmiFruDeviceList)[0].name) 'RISERA' -Msg '单设备枚举名称应为 RISERA'
    New-TestIpmiState -Path $statePath
} finally {
    $env:MOCK_IPMI_STATE = $null
    Stop-Mock
    Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
}

# ==== 7. 入口脚本子进程：-NoIpmi 拒绝非资产标签字段 ====
Write-Output '=== 7. 入口脚本子进程：-NoIpmi 拒绝非资产标签字段 ==='
$tempDir2 = New-TempDir
$statePath2 = Join-Path $tempDir2 'ipmi-state.json'
Start-Mock -FruGen Bmc
$env:MOCK_IPMI_STATE = $statePath2
New-TestIpmiState -Path $statePath2
try {
    $r2 = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Set', '-DeviceId', '0',
                             '-Set', 'product_name=IPMI-NAME', '-NoIpmi', '-Force')
    Assert-Equal ([bool]($r2.ExitCode -ne 0)) $true -Msg ('-NoIpmi 修改 product_name 应失败，输出：' + $r2.Output)
    Assert-Equal ([bool]($r2.Output -match 'IPMI|ipmitool')) $true -Msg ('失败输出应提示 IPMI/ipmitool，实际：' + $r2.Output)
} finally {
    $env:MOCK_IPMI_STATE = $null
    Stop-Mock
    Remove-Item -LiteralPath $tempDir2 -Recurse -Force -ErrorAction SilentlyContinue
}

# ==== 7r. -RestoreImage 按 -DeviceId 恢复到目标设备 ====
Write-Output '=== 7r. 入口脚本子进程：-RestoreImage 按 -DeviceId 恢复 ==='
$tempDir7r = New-TempDir
$statePath7r = Join-Path $tempDir7r 'ipmi-state.json'
$outDir7r = Join-Path $env:TEMP ('fru-ipmi-restore-' + [guid]::NewGuid().ToString('N'))
Start-Mock -FruGen Bmc
$env:MOCK_IPMI_STATE = $statePath7r
New-TestIpmiState -Path $statePath7r
try {
    $mutated9 = New-FruImageBytes -Board @{ 0 = 'Inspur'; 1 = 'RI'; 2 = 'SN-MUTATED'; 3 = 'GZRI-03405-102' } -Product $null -Length 256
    Set-MockDeviceImage -Path $statePath7r -Id 9 -Image $mutated9
    $dev0B64 = Get-MockDeviceImageBase64 -Path $statePath7r -Id 0
    $restoreImg = Join-Path $tempDir7r 'risera-restore.bin'
    [IO.File]::WriteAllBytes($restoreImg, $script:imgRisera)
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-DeviceId', '9',
                            '-RestoreImage', $restoreImg, '-IpmiTool', $script:mockCmd, '-Yes', '-OutDir', $outDir7r)
    Assert-Equal $r.ExitCode 0 -Msg ("-RestoreImage 恢复到设备 9 应成功（输出：$($r.Output)）")
    Assert-Equal (Get-MockDeviceImageBase64 -Path $statePath7r -Id 9) ([Convert]::ToBase64String($script:imgRisera)) -Msg '设备 9 镜像应被恢复为给定镜像'
    Assert-Equal (Get-MockDeviceImageBase64 -Path $statePath7r -Id 0) $dev0B64 -Msg '恢复设备 9 不应改动设备 0 镜像'
    $result = Get-Content -LiteralPath (Join-Path $outDir7r 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.action 'Restore' -Msg "result.action 应为 Restore（实际：$($result.action)）"
    Assert-Equal $result.success $true -Msg '恢复成功 result.success 应为 true'
    Assert-Equal ([int]$result.deviceId) 9 -Msg "result.deviceId 应为 9（实际：$($result.deviceId)）"
} finally {
    $env:MOCK_IPMI_STATE = $null
    Stop-Mock
    Remove-Item -Recurse -Force $outDir7r -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $tempDir7r -ErrorAction SilentlyContinue
}

# ==== 7b. 无可用 FRU 会话（BmcMalformed）+ IPMI 兜底 ====
Write-Output '=== 7b. BmcMalformed + IPMI 兜底 Show ==='
$tempDir7b = New-TempDir
$statePath7b = Join-Path $tempDir7b 'ipmi-state.json'
Start-Mock -FruGen BmcMalformed
$env:MOCK_IPMI_STATE = $statePath7b
New-TestIpmiState -Path $statePath7b
$outDir7b = Join-Path $env:TEMP ('fru-ipmi-fb-show-' + [guid]::NewGuid().ToString('N'))
try {
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-DeviceId', '0',
                            '-IpmiTool', $script:mockCmd, '-Yes', '-OutDir', $outDir7b)
    Assert-Equal $r.ExitCode 0 -Msg "BmcMalformed Show 应兜底成功（输出：$($r.Output)）"
    $result = Get-Content -LiteralPath (Join-Path $outDir7b 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.success $true -Msg '兜底 Show result.success'
    Assert-Equal (@($result.writable).Count) 12 -Msg "兜底 Show writable 应为 12 键（实际：$( @($result.writable).Count )）"
    Assert-Equal (@($result.fields).Count) 12 -Msg "兜底 Show fields 应为 12 项（实际：$( @($result.fields).Count )）"
    Assert-Equal $result.mode 'Ipmi' -Msg "兜底 Show result.mode 应为 Ipmi（实际：$($result.mode)）"
} finally {
    Stop-Mock
    $env:MOCK_IPMI_STATE = $null
    Remove-Item -Recurse -Force $outDir7b -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $tempDir7b -ErrorAction SilentlyContinue
}

# ==== 7c. 无可用 FRU 会话 + 无 IPMI（-NoIpmi）→ 保持原报错 exit 1 ====
Write-Output '=== 7c. BmcMalformed + -NoIpmi → 原报错 ==='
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
Write-Output '=== 7d. Legacy + -IpmiPreferred → IPMI ==='
$tempDir7d = New-TempDir
$statePath7d = Join-Path $tempDir7d 'ipmi-state.json'
$outDir7d = Join-Path $env:TEMP ('fru-ipmi-pref-show-' + [guid]::NewGuid().ToString('N'))
Start-Mock -AuthMode Basic   # Legacy /api/fru，Web 可用
$env:MOCK_IPMI_STATE = $statePath7d
New-TestIpmiState -Path $statePath7d
try {
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-DeviceId', '0',
                            '-IpmiPreferred', '-IpmiTool', $script:mockCmd, '-Yes', '-OutDir', $outDir7d)
    Assert-Equal $r.ExitCode 0 -Msg "IpmiPreferred Show 应成功（输出：$($r.Output)）"
    $result = Get-Content -LiteralPath (Join-Path $outDir7d 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.mode 'Ipmi' -Msg "IpmiPreferred Show result.mode 应为 Ipmi（实际：$($result.mode)）"
    Assert-Equal (@($result.writable).Count) 12 -Msg "IpmiPreferred Show writable 应为 12 键（实际：$( @($result.writable).Count )）"
    Assert-Equal (@($result.fields).Count) 12 -Msg "IpmiPreferred Show fields 应为 12 项（实际：$( @($result.fields).Count )）"
} finally {
    Stop-Mock
    $env:MOCK_IPMI_STATE = $null
    Remove-Item -Recurse -Force $outDir7d -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $tempDir7d -ErrorAction SilentlyContinue
}

# ==== 7e. Legacy + -IpmiPreferred -NoIpmi → NoIpmi 优先，走 Web ====
Write-Output '=== 7e. Legacy + -IpmiPreferred -NoIpmi → Web ==='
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
Write-Output '=== 7f. RedfishBmc 未带 -IpmiPreferred → IPMI 兜底 ==='
$tempDir7f = New-TempDir
$statePath7f = Join-Path $tempDir7f 'ipmi-state.json'
$outDir7f = Join-Path $env:TEMP ('fru-ipmi-bmc-fb-' + [guid]::NewGuid().ToString('N'))
Start-Mock -FruGen Bmc
$env:MOCK_IPMI_STATE = $statePath7f
New-TestIpmiState -Path $statePath7f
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
Write-Output '=== 7g. RedfishStandard 未带 -IpmiPreferred → 自动 IPMI ==='
$tempDir7g = New-TempDir
$statePath7g = Join-Path $tempDir7g 'ipmi-state.json'
$outDir7g = Join-Path $env:TEMP ('fru-ipmi-std-' + [guid]::NewGuid().ToString('N'))
Start-Mock -AuthMode Basic -Brand Huawei
$env:MOCK_IPMI_STATE = $statePath7g
New-TestIpmiState -Path $statePath7g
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
