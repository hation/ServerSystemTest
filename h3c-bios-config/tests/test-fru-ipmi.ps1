# tests/test-fru-ipmi.ps1
# IPMI FRU 通道测试（中科可控 XorcoreBMC 风格设备；mock ipmitool 多设备）
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-ipmi.ps1
#
# 覆盖：
#   1. Resolve-IpmiToolPath 显式命中 / 无候选返回 $null；Get-IpmiAddressFromBase
#   2. Test-IpmiFruValue 中文/超长/空值拒绝，63 字节边界通过
#   3. Ipmi 模式可写键为 10 个（仅 board 4 + product 6；不含 configuration_model 与 chassis 两键）
#   3a. Get-IpmiFruDeviceList 枚举 3 个设备（含纯空设备 16=PSU0），id/name/字段来自各自镜像
#   3b. Get-IpmiFruFields -FruId 按设备读取，设备 0 与 9 互不串（缺省为设备 0）
#   3c. Get-IpmiFruDeviceSize -FruId 读各设备容量；FruId 越界（非 0-255）拒绝
#   3d. Get-IpmiFruDeviceName 取设备名，未知 id 返回 System
#   3e. Backup/Restore-IpmiFruImage 按 -FruId 备份与恢复，不影响其它设备
#   3f. 备份镜像命名（SN / 非法字符清洗 / dev<id> / 设备名 / 空 SN 用 NOSN）
#   3f-1. 备份 sidecar 元数据（serialAtBackup/deviceId/deviceName/host/length/sha256/time）与身份登记
#   3f-2. 同秒重复备份不覆盖（等待后取新时间戳，无 -2 后缀）
#   3f-3. 身份登记失败只告警，不阻断备份（identityId 记空串）
#   3f-4. 占位/空白 SN 以 'NOSN' 按槽位建立/复用身份，不刷告警，serialAtBackup 记空串
#   3f-5. 占位名 System 只从文件名省略，sidecar/身份保留原始设备名
#   3g. stderr 告警不影响解析（$ErrorActionPreference=Stop）
#   3h. Repair-IpmiFruImageHeader 修复越界 multirecord 偏移
#   3i. Reset/Initialize-IpmiFruSession 清空设备列表缓存
#   3j. 设备 9 镜像级写入成功（设备 0 镜像不变、writeCount 只 +1、越界设备号仍按范围报错）
#   3k. 值未变化跳过写入（提前返回 13 键 payload，不备份不写入）
#   3l. 单设备枚举用 @() 包裹语义正确（Count=1、索引取到设备）
#   4. 镜像级写入（仅 board 区，设备 9）：字段改短后镜像长度不变、其余字段保留、镜像仍自洽
#   4b. 仅 product 区（设备 0）：board 区整段字节不变
#   4c. 两区同时改 + 字段变长（board_manufacturer → 'Inspur Technologies'）：镜像仍自洽
#   4e. failWrite=true：throw 且消息含「已自动尝试恢复」，设备镜像与写前一致
#   4f. corruptWrite=true：回读不一致 → 自动回滚，改动字段回到写前值
#   4g. 无 product 区的设备写 product_* → 报错含「product 区」与目标键，且不产生任何 fru write
#   4h. 无 board 区的设备写 board_* → 报错含「board 区」与目标键，且不产生任何 fru write
#   4i. 设备完全无区时按目标键报错（「没有 product 区，无法写入 product_name」）
#   4j. Set-FruInfo 包装层透传 -FruId（设备 9 写入成功、设备 0 镜像不变、writeCount +1）
#   7h. 入口脚本子进程：空值 -Set 'board_manufacturer=' → exit 1 且含「不能为空」
#   7i. 入口脚本子进程：-Set 'chassis_serial_number=...' → exit 1 且含「chassis」
#   7j. 入口脚本子进程：Set 成功路径（result.verify=passed、backupFile 为 IPMI 镜像、设备 9 不受影响）
#   7. 入口脚本子进程：-NoIpmi 拒绝非资产标签字段
#  7r. 入口脚本子进程：-RestoreImage 按 -DeviceId 恢复到目标设备
#  7b. 无可用 FRU 会话（BmcMalformed）+ IPMI 兜底 Show
#  7c. 无可用 FRU 会话 + -NoIpmi → 保持原报错 exit 1
#  7d. Legacy（Web 可用）+ -IpmiPreferred → 优先走 IPMI
#  7e. Legacy + -IpmiPreferred -NoIpmi → NoIpmi 优先，走 Web
#  7f. RedfishBmc（会话成功）未带 -IpmiPreferred → IPMI 兜底，mode 为 Ipmi
#  7g. RedfishStandard（华为等标准品牌）未带 -IpmiPreferred → 自动启用 IPMI
#   8. Ipmi 模式 writable 键集回归锁定（10 键，不含 configuration_model 与 chassis 两键）；
#      Get-FruWritableKeys 在 Ipmi 分支短路返回、FruAuthMode 不参与判定，故本项不构成 OEM 自动启用 IPMI 的验证
#
# 注：IPMI 写入走镜像级改写（fru read → 本地改写 → fru write → 再 fru read 逐键比对），
#     产品侧不再调用 ipmitool fru edit（mock 对 fru edit 恒返回失败）。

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

# 取 mock 某设备镜像的原始字节（设备不存在或镜像为空时返回空数组）
function Get-MockDeviceImageBytes {
    param([string]$Path, [int]$Id)
    $b64 = Get-MockDeviceImageBase64 -Path $Path -Id $Id
    if ([string]::IsNullOrWhiteSpace($b64)) { return , ([byte[]]@()) }
    return , [Convert]::FromBase64String($b64)
}

# 取镜像中某区（按头部偏移字节 index 定位：2=chassis、3=board、4=product）的原始字节 base64，
# 用于断言「该区整段字节未发生变化」
function ConvertTo-Base64Range {
    param([byte[]]$Bytes, [int]$OffsetByte)
    if ($null -eq $Bytes -or $Bytes.Length -lt 8) { return '' }
    $off = [int]$Bytes[$OffsetByte] * 8
    if ($off -le 0 -or ($off + 1) -ge $Bytes.Length) { return '' }
    $len = [int]$Bytes[$off + 1] * 8
    if ($len -le 0 -or ($off + $len) -gt $Bytes.Length) { return '' }
    return [Convert]::ToBase64String([byte[]]$Bytes[$off..($off + $len - 1)])
}

# 逐字节比较两个镜像，返回不同字节的下标数组（长度不同时追加 -1 标记）
function Compare-FruImageBytes {
    param([byte[]]$Left, [byte[]]$Right)
    $diffs = New-Object System.Collections.Generic.List[int]
    $n = [Math]::Min($Left.Length, $Right.Length)
    for ($i = 0; $i -lt $n; $i++) {
        if ([int]$Left[$i] -ne [int]$Right[$i]) { [void]$diffs.Add($i) }
    }
    if ($Left.Length -ne $Right.Length) { [void]$diffs.Add(-1) }
    return , $diffs.ToArray()
}

# 切换 mock 的故障注入开关（failWrite / corruptWrite）
function Set-MockFlag {
    param([string]$Path, [string]$Name, [bool]$Value)
    $s = Read-MockIpmiState -Path $Path
    if ($Name -eq 'failWrite') { $s.failWrite = $Value } else { $s.corruptWrite = $Value }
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
    Assert-Equal $writable.Count 10 -Msg "IPMI 模式可写键应为 10 个（实际：$($writable.Count)）"
    Assert-Equal (@($writable | Where-Object { $_ -eq 'configuration_model' }).Count) 0 -Msg '可写键不应含 configuration_model'
    Assert-Equal (@($writable | Where-Object { $_ -eq 'chassis_part_number' }).Count) 0 -Msg 'chassis 区只读，可写键不应含 chassis_part_number'
    Assert-Equal (@($writable | Where-Object { $_ -eq 'chassis_serial_number' }).Count) 0 -Msg 'chassis 区只读，可写键不应含 chassis_serial_number'
    Assert-Equal (@($writable | Where-Object { $_ -like 'board_*' }).Count) 4 -Msg 'board 区 4 个字段应全部可写'
    Assert-Equal (@($writable | Where-Object { $_ -like 'product_*' -or $_ -eq 'asset_tag' }).Count) 6 -Msg 'product 区 6 个字段应全部可写'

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

    Write-Output '=== 3f. 备份镜像命名（SN / 清洗 / dev<id> / 设备名 / NOSN）==='
    $script:IpmiSn = 'MOCK-BMC-SN'
    $backup0 = Backup-IpmiFruImage -BackupDir $backupDir -FruId 0
    Assert-Equal (Get-Item -LiteralPath $backup0).Length 192 -Msg '设备 0 备份镜像长度应为 192 字节'
    $imgName = [IO.Path]::GetFileName([string]$backup0)
    Assert-Equal ($imgName -match '^FRU-MOCK-BMC-SN-dev0-Builtin-\d{14}\.bin$') $true -Msg "备份镜像应含 SN、设备号与设备名（实际：$imgName）"
    $script:IpmiSn = 'SN:AB /1'
    $imgName2 = [IO.Path]::GetFileName([string](Backup-IpmiFruImage -BackupDir $backupDir -FruId 0))
    Assert-Equal ($imgName2 -match '^FRU-SN-AB--1-dev0-Builtin-\d{14}\.bin$') $true -Msg "SN 非法字符应清洗为 -（实际：$imgName2）"
    $script:IpmiSn = ''
    $imgName3 = [IO.Path]::GetFileName([string](Backup-IpmiFruImage -BackupDir $backupDir -FruId 0))
    Assert-Equal ($imgName3 -match '^FRU-NOSN-dev0-Builtin-\d{14}\.bin$') $true -Msg "SN 为空应用 NOSN 段（实际：$imgName3）"
    $script:IpmiSn = '   '
    $imgName4 = [IO.Path]::GetFileName([string](Backup-IpmiFruImage -BackupDir $backupDir -FruId 0))
    Assert-Equal ($imgName4 -match '^FRU-NOSN-dev0-Builtin-\d{14}\.bin$') $true -Msg "SN 全空白应用 NOSN 段（实际：$imgName4）"

    Write-Output '=== 3f-1. 备份 sidecar 元数据与身份登记（设备 9）==='
    $script:IpmiSn = 'SN-RISERA'
    $backup9b = [string](Backup-IpmiFruImage -BackupDir $backupDir -FruId 9 -DeviceName 'RISERA')
    $name9b = [IO.Path]::GetFileName($backup9b)
    Assert-Equal ($name9b -match '^FRU-SN-RISERA-dev9-RISERA-\d{14}\.bin$') $true -Msg "设备 9 备份命名应含 dev9 与设备名（实际：$name9b）"
    $sidecar9 = $backup9b + '.json'
    Assert-Equal (Test-Path -LiteralPath $sidecar9 -PathType Leaf) $true -Msg '备份镜像旁应写同名 .json sidecar'
    $meta9 = Get-Content -LiteralPath $sidecar9 -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal ([string]$meta9.serialAtBackup) 'SN-RISERA' -Msg 'sidecar serialAtBackup 应为备份时 SN'
    Assert-Equal ([int]$meta9.deviceId) 9 -Msg 'sidecar deviceId 应为设备号'
    Assert-Equal ([string]$meta9.deviceName) 'RISERA' -Msg 'sidecar deviceName 应为设备名'
    Assert-Equal ([string]$meta9.host) '127.0.0.1' -Msg "sidecar host 应为 IPMI 地址（实际：$($meta9.host)）"
    Assert-Equal ([int]$meta9.length) 256 -Msg 'sidecar length 应为镜像长度'
    Assert-Equal ([string]$meta9.sha256) ((Get-FileHash -LiteralPath $backup9b -Algorithm SHA256).Hash) -Msg 'sidecar sha256 应与镜像实际哈希一致'
    Assert-Equal ([bool]($meta9.time -match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}$')) $true -Msg "sidecar time 应为 yyyy-MM-ddTHH:mm:ss（实际：$($meta9.time)）"
    Assert-Equal ([bool](-not [string]::IsNullOrWhiteSpace([string]$meta9.identityId))) $true -Msg 'sidecar identityId 应非空（真实 SN 应登记身份）'
    $reg9 = Get-Content -LiteralPath (Join-Path $backupDir 'fru-identity.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $regDevIds = @($reg9.devices | ForEach-Object { [string]$_.identityId })
    Assert-Equal ($regDevIds -contains [string]$meta9.identityId) $true -Msg 'sidecar identityId 应能在同目录 fru-identity.json 的 devices 找到'
    $regDev9 = @($reg9.devices | Where-Object { [string]$_.identityId -eq [string]$meta9.identityId })
    Assert-Equal $regDev9.Count 1 -Msg '注册表应按 identityId 找到设备身份'
    Assert-Equal ([string]$regDev9[0].lastHost) '127.0.0.1' -Msg "注册表 lastHost 应为归一化主机（去端口，Ruling-36，实际：$($regDev9[0].lastHost)）"
    $regBk = @($reg9.backups | Where-Object { [string]$_.file -eq $name9b })
    Assert-Equal $regBk.Count 1 -Msg '备份应登记到 fru-identity.json 的 backups[]'
    Assert-Equal ([string]$regBk[0].identityId) ([string]$meta9.identityId) -Msg 'backups[] identityId 应与 sidecar 一致'
    Assert-Equal ([string]$regBk[0].serialAtBackup) 'SN-RISERA' -Msg 'backups[] serialAtBackup 应与 sidecar 一致'
    Assert-Equal ([int]$regBk[0].deviceId) 9 -Msg 'backups[] deviceId 应为设备号'
    Assert-Equal ([string]$regBk[0].deviceName) 'RISERA' -Msg 'backups[] deviceName 应为设备名'
    Assert-Equal ([string]$regBk[0].host) '127.0.0.1' -Msg 'backups[] host 应为 IPMI 地址'

    Write-Output '=== 3f-2. 同秒重复备份不覆盖（等待后取新时间戳，无 -2 后缀）==='
    $script:IpmiSn = 'SN-DUP'
    $dup1 = [string](Backup-IpmiFruImage -BackupDir $backupDir -FruId 0)
    $dup2 = [string](Backup-IpmiFruImage -BackupDir $backupDir -FruId 0)
    Assert-Equal ([bool]($dup1 -ne $dup2)) $true -Msg "两次备份应落到不同文件（实际：$dup1 / $dup2）"
    Assert-Equal (Test-Path -LiteralPath $dup1 -PathType Leaf) $true -Msg '第一份备份应存在'
    Assert-Equal (Test-Path -LiteralPath $dup2 -PathType Leaf) $true -Msg '第二份备份应存在（绝不覆盖第一份）'
    $dupName1 = [IO.Path]::GetFileName($dup1)
    $dupName2 = [IO.Path]::GetFileName($dup2)
    Assert-Equal ($dupName1 -match '^FRU-SN-DUP-dev0-Builtin-\d{14}\.bin$') $true -Msg "第一份应为 14 位时间戳、无 -2 后缀（实际：$dupName1）"
    Assert-Equal ($dupName2 -match '^FRU-SN-DUP-dev0-Builtin-\d{14}\.bin$') $true -Msg "第二份应为 14 位时间戳、无 -2 后缀（实际：$dupName2）"
    Assert-Equal ([bool]($dupName1 -ne $dupName2)) $true -Msg '同秒冲突应通过新时间戳区分（文件名不同）'
    Assert-Equal ((Get-FileHash -LiteralPath $dup1 -Algorithm SHA256).Hash) ((Get-FileHash -LiteralPath $dup2 -Algorithm SHA256).Hash) -Msg '两份备份内容 sha256 应相同'

    Write-Output '=== 3f-3. 身份登记失败不阻断备份（同 SN 冲突仅告警）==='
    $script:IpmiSn = 'SN-CONFLICT'
    $null = Register-FruIdentityDevice -BackupDir $backupDir -Serial 'SN-CONFLICT' -DeviceId 15 -DeviceName 'BMC'
    $mixed = @(Backup-IpmiFruImage -BackupDir $backupDir -FruId 9 -DeviceName 'RISERA' 3>&1)
    $conflictPath = [string](@($mixed | Where-Object { $_ -is [string] })[0])
    Assert-Equal ([bool](-not [string]::IsNullOrWhiteSpace($conflictPath))) $true -Msg '身份登记失败时备份仍应返回路径'
    Assert-Equal (Test-Path -LiteralPath $conflictPath -PathType Leaf) $true -Msg '身份登记失败时备份文件仍应落盘'
    Assert-Equal ([string]$script:IpmiLastBackup) $conflictPath -Msg '镜像落盘后 $script:IpmiLastBackup 应指向本次备份'
    $warnText = (@($mixed | Where-Object { $_ -is [System.Management.Automation.WarningRecord] }) | ForEach-Object { [string]$_.Message }) -join ' '
    Assert-Equal ([bool]($warnText -match '身份登记失败')) $true -Msg ("应输出中文告警说明身份登记失败（实际：$warnText）")
    $metaConflict = Get-Content -LiteralPath ($conflictPath + '.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal ([string]$metaConflict.identityId) '' -Msg '身份登记失败时 sidecar identityId 应为空串'
    Assert-Equal ([string]$metaConflict.serialAtBackup) 'SN-CONFLICT' -Msg '身份登记失败时 sidecar 仍应记录备份时 SN'

    Write-Output '=== 3f-4. 占位/空白 SN 按槽位建立身份（不刷告警）==='
    $script:IpmiSn = ''
    $regPath = Join-Path $backupDir 'fru-identity.json'
    $devCountBefore = @((Get-Content -LiteralPath $regPath -Raw -Encoding UTF8 | ConvertFrom-Json).devices).Count
    $ph1 = @(Backup-IpmiFruImage -BackupDir $backupDir -FruId 16 -DeviceName 'PSU0' 3>&1)
    $ph2 = @(Backup-IpmiFruImage -BackupDir $backupDir -FruId 16 -DeviceName 'PSU0' 3>&1)
    $phPath1 = [string](@($ph1 | Where-Object { $_ -is [string] })[0])
    $phPath2 = [string](@($ph2 | Where-Object { $_ -is [string] })[0])
    $phWarn = @(@($ph1) + @($ph2) | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
    Assert-Equal $phWarn.Count 0 -Msg ("占位/空白 SN 备份不应输出身份登记告警（实际：$((@($phWarn | ForEach-Object { $_.Message })) -join ' / ')）")
    $metaPh1 = Get-Content -LiteralPath ($phPath1 + '.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $metaPh2 = Get-Content -LiteralPath ($phPath2 + '.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal ([bool](-not [string]::IsNullOrWhiteSpace([string]$metaPh1.identityId))) $true -Msg '占位/空白 SN 备份也应登记身份（identityId 非空）'
    Assert-Equal ([string]$metaPh2.identityId) ([string]$metaPh1.identityId) -Msg '同槽位两次备份应复用同一身份'
    Assert-Equal ([string]$metaPh1.serialAtBackup) '' -Msg '占位/空白 SN 的 serialAtBackup 应为空串'
    Assert-Equal ([string]$metaPh2.serialAtBackup) '' -Msg '占位/空白 SN 的 serialAtBackup 应为空串（第二份）'
    $regPh = Get-Content -LiteralPath $regPath -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal (@($regPh.devices).Count) ($devCountBefore + 1) -Msg '同一槽位两次占位 SN 备份应只新增 1 个身份'
    $phDev = @($regPh.devices | Where-Object { [string]$_.identityId -eq [string]$metaPh1.identityId })
    Assert-Equal $phDev.Count 1 -Msg '注册表应能按 identityId 找到该槽位身份'
    Assert-Equal ([int]$phDev[0].deviceId) 16 -Msg '槽位身份 deviceId 应为 16'
    Assert-Equal (@($phDev[0].serials).Count) 0 -Msg '占位 SN 不应写入 serials（不作身份键）'
    Assert-Equal ([string]$phDev[0].lastHost) '127.0.0.1' -Msg "槽位身份 lastHost 应为归一化主机（无端口，实际：$($phDev[0].lastHost)）"

    Write-Output '=== 3f-5. 设备名 System 只从文件名省略（sidecar 保留原始名）==='
    $script:IpmiSn = 'SN-SYS'
    $sysPath = [string](Backup-IpmiFruImage -BackupDir $backupDir -FruId 16 -DeviceName 'System')
    $sysName = [IO.Path]::GetFileName($sysPath)
    Assert-Equal ($sysName -match '^FRU-SN-SYS-dev16-\d{14}\.bin$') $true -Msg "占位名 System 应从文件名省略（实际：$sysName）"
    $sysMeta = Get-Content -LiteralPath ($sysPath + '.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal ([string]$sysMeta.deviceName) 'System' -Msg 'sidecar/身份应保留原始设备名 System'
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

    Write-Output '=== 3j. 设备 9 镜像级写入（不写设备 0）==='
    $dev0B64 = Get-MockDeviceImageBase64 -Path $statePath -Id 0
    $writesBefore = [int](Read-MockIpmiState -Path $statePath).writeCount
    $payload9 = Set-FruInfoIpmi -Fru $null -Changes @{ board_product_name = 'RI-NEW' } -FruId 9
    Assert-Equal $payload9.Count 13 -Msg "写入后返回 payload 应为 13 个 API 键（实际：$($payload9.Count)）"
    Assert-Equal ([string]$payload9[$script:FruFields['board_product_name'].Api]) 'RI-NEW' -Msg 'payload 应带写入后的 board_product_name'
    $written9 = Get-IpmiFruFields -FruId 9
    Assert-Equal $written9['board_product_name'] 'RI-NEW' -Msg '设备 9 board_product_name 应已写入'
    Assert-Equal $written9['board_serial_number'] 'SN-RISERA' -Msg '设备 9 其他 board 字段应保留'
    $written0 = Get-IpmiFruFields -FruId 0
    Assert-Equal $written0['board_product_name'] 'Builtin' -Msg '设备 0 board_product_name 不应被写设备 9 串扰'
    Assert-Equal (Get-MockDeviceImageBase64 -Path $statePath -Id 0) $dev0B64 -Msg '写设备 9 不应改动设备 0 镜像'
    Assert-Equal ([int](Read-MockIpmiState -Path $statePath).writeCount) ($writesBefore + 1) -Msg '写设备 9 应只发生 1 次 fru write（无额外回滚）'
    Assert-Throws { Set-FruInfoIpmi -Fru $null -Changes @{ board_manufacturer = 'SHOULD-NOT-WRITE' } -FruId 999 } '越界 FruId 写入应 throw'
    Assert-Equal ([bool]($script:LastThrownMessage -match '0-255|范围')) $true -Msg ('越界应报范围错误，实际：' + $script:LastThrownMessage)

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

    Write-Output '=== 4. 镜像级写入：仅 board 区（设备 9）==='
    New-TestIpmiState -Path $statePath
    $dev0B64 = Get-MockDeviceImageBase64 -Path $statePath -Id 0
    $len9Before = (Get-MockDeviceImageBytes -Path $statePath -Id 9).Length
    $writesBefore4 = [int](Read-MockIpmiState -Path $statePath).writeCount
    $null = Set-FruInfoIpmi -Fru $null -Changes @{ board_manufacturer = 'N/A'; board_product_name = 'N/A' } -FruId 9
    $f9 = Get-IpmiFruFields -FruId 9
    Assert-Equal $f9['board_manufacturer'] 'N/A' -Msg 'board_manufacturer 应改为 N/A'
    Assert-Equal $f9['board_product_name'] 'N/A' -Msg 'board_product_name 应改为 N/A'
    Assert-Equal $f9['board_serial_number'] 'SN-RISERA' -Msg 'board_serial_number 原值应保留'
    Assert-Equal $f9['board_part_number'] 'GZRI-03405-102' -Msg 'board_part_number 原值应保留'
    $img9After = Get-MockDeviceImageBytes -Path $statePath -Id 9
    Assert-Equal $img9After.Length $len9Before -Msg "改短字段后镜像长度应不变（实际：$($img9After.Length)）"
    Assert-Equal (Assert-IpmiFruImageIntegrity -Bytes $img9After) $true -Msg '写入后镜像（头部/区校验和/偏移）应自洽'
    Assert-Equal (Get-MockDeviceImageBase64 -Path $statePath -Id 0) $dev0B64 -Msg '写设备 9 不应改动设备 0 镜像'
    Assert-Equal ([int](Read-MockIpmiState -Path $statePath).writeCount) ($writesBefore4 + 1) -Msg '成功写入应只发生 1 次 fru write'

    Write-Output '=== 4b. 仅 product 区（设备 0）：board 区字节不变 ==='
    New-TestIpmiState -Path $statePath
    $img0Before = Get-MockDeviceImageBytes -Path $statePath -Id 0
    $boardBefore = ConvertTo-Base64Range -Bytes $img0Before -OffsetByte 3
    $payloadP = Set-FruInfoIpmi -Fru $null -Changes @{ product_name = 'PRODUCT-NAME-LONG' } -FruId 0
    $f0b = Get-IpmiFruFields -FruId 0
    Assert-Equal $f0b['product_name'] 'PRODUCT-NAME-LONG' -Msg 'product_name 应已写入'
    Assert-Equal $f0b['board_manufacturer'] 'Inspur' -Msg 'board_manufacturer 应保持原值'
    Assert-Equal $f0b['board_serial_number'] 'SN-BUILTIN' -Msg 'board_serial_number 应保持原值'
    Assert-Equal $f0b['chassis_part_number'] 'CPN-BUILTIN' -Msg 'chassis_part_number 应保持原值'
    Assert-Equal ([string]$payloadP[$script:FruFields['product_name'].Api]) 'PRODUCT-NAME-LONG' -Msg 'payload 应带写入后的 product_name'
    $img0After = Get-MockDeviceImageBytes -Path $statePath -Id 0
    Assert-Equal $img0After.Length $img0Before.Length -Msg '仅改 product 时镜像长度应不变'
    Assert-Equal (ConvertTo-Base64Range -Bytes $img0After -OffsetByte 3) $boardBefore -Msg '仅改 product 时 board 区整段字节应完全不变'

    Write-Output '=== 4c. 两区同时改 + 字段变长（设备 0）==='
    New-TestIpmiState -Path $statePath
    $null = Set-FruInfoIpmi -Fru $null -Changes @{ board_manufacturer = 'Inspur Technologies'; product_part_number = 'PPN-NEW' } -FruId 0
    $f0c = Get-IpmiFruFields -FruId 0
    Assert-Equal $f0c['board_manufacturer'] 'Inspur Technologies' -Msg 'board_manufacturer 变长写入应成功'
    Assert-Equal $f0c['product_part_number'] 'PPN-NEW' -Msg 'product_part_number 应已写入'
    Assert-Equal $f0c['board_product_name'] 'Builtin' -Msg 'board_product_name 应保持原值'
    Assert-Equal $f0c['product_serial_number'] 'PSN-BUILTIN' -Msg 'product_serial_number 应保持原值'
    $img4c = Get-MockDeviceImageBytes -Path $statePath -Id 0
    Assert-Equal $img4c.Length 192 -Msg "字段变长后镜像长度应仍为设备容量 192（实际：$($img4c.Length)）"
    Assert-Equal (Assert-IpmiFruImageIntegrity -Bytes $img4c) $true -Msg '字段变长后镜像应自洽'

    Write-Output '=== 4e. failWrite：写入失败自动恢复 ==='
    New-TestIpmiState -Path $statePath
    Set-MockFlag -Path $statePath -Name 'failWrite' -Value $true
    $img9BeforeFail = Get-MockDeviceImageBase64 -Path $statePath -Id 9
    Assert-Throws { Set-FruInfoIpmi -Fru $null -Changes @{ board_manufacturer = 'FAILWRITE' } -FruId 9 } 'failWrite 时写入应 throw'
    Assert-Equal ([bool]($script:LastThrownMessage -match '已自动尝试恢复')) $true -Msg ('错误消息应含「已自动尝试恢复」，实际：' + $script:LastThrownMessage)
    Assert-Equal (Get-MockDeviceImageBase64 -Path $statePath -Id 9) $img9BeforeFail -Msg '写入失败后设备 9 镜像应与写前一致'
    $f9Fail = Get-IpmiFruFields -FruId 9
    Assert-Equal $f9Fail['board_manufacturer'] 'Inspur' -Msg '写入失败后设备 9 board_manufacturer 应与写前一致'
    Set-MockFlag -Path $statePath -Name 'failWrite' -Value $false

    Write-Output '=== 4f. corruptWrite：回读不一致自动回滚 ==='
    New-TestIpmiState -Path $statePath
    Set-MockFlag -Path $statePath -Name 'corruptWrite' -Value $true
    $writesBefore6 = [int](Read-MockIpmiState -Path $statePath).writeCount
    $img0BeforeCorrupt = Get-MockDeviceImageBytes -Path $statePath -Id 0
    Assert-Throws { Set-FruInfoIpmi -Fru $null -Changes @{ product_name = 'CORRUPT-ME' } -FruId 0 } 'corruptWrite 时回读校验应 throw'
    Assert-Equal ([bool]($script:LastThrownMessage -match '回读校验失败')) $true -Msg ('错误消息应含「回读校验失败」，实际：' + $script:LastThrownMessage)
    Assert-Equal ([bool]($script:LastThrownMessage -match '已自动尝试恢复')) $true -Msg ('错误消息应含「已自动尝试恢复」，实际：' + $script:LastThrownMessage)
    $f0f = Get-IpmiFruFields -FruId 0
    Assert-Equal $f0f['product_name'] 'Builtin' -Msg "回滚后 product_name 应回到写前值（实际：$($f0f['product_name'])）"
    # 回滚写落地的镜像应与写前镜像逐字节一致；唯一豁免是 mock 的 corruptWrite 注入：
    # 它对**每一次** fru write（含回滚写）都把 board 区首字段首字节改成 0x58（'X'），这是 mock 局限而非产品逻辑。
    $img0AfterCorrupt = Get-MockDeviceImageBytes -Path $statePath -Id 0
    $byteDiffs = @(Compare-FruImageBytes -Left $img0BeforeCorrupt -Right $img0AfterCorrupt)
    $corruptIdx = ([int]$img0BeforeCorrupt[3] * 8) + 7
    Assert-Equal $byteDiffs.Count 1 -Msg ("回滚后镜像与写前应只差 mock 注入的 1 个字节（实际差异索引：$($byteDiffs -join ','))")
    Assert-Equal $byteDiffs[0] $corruptIdx -Msg "差异字节应为 board 区首字段首字节（索引 $corruptIdx，实际 $($byteDiffs[0])）"
    Assert-Equal ([int]$img0AfterCorrupt[$corruptIdx]) 0x58 -Msg '该差异字节应为 mock 注入的 0x58（X）'
    Assert-Equal ([int](Read-MockIpmiState -Path $statePath).writeCount) ($writesBefore6 + 2) -Msg '应发生 2 次 fru write（改写 + 回滚）'
    Set-MockFlag -Path $statePath -Name 'corruptWrite' -Value $false

    Write-Output '=== 4g. 无 product 区的设备写 product_* ==='
    New-TestIpmiState -Path $statePath
    $img9Before = Get-MockDeviceImageBase64 -Path $statePath -Id 9
    $writesBeforeG = [int](Read-MockIpmiState -Path $statePath).writeCount
    Assert-Throws { Set-FruInfoIpmi -Fru $null -Changes @{ product_name = 'NO-PRODUCT-AREA' } -FruId 9 } '无 product 区写入应 throw'
    Assert-Equal ([bool]($script:LastThrownMessage -match 'product 区')) $true -Msg ('错误消息应含「product 区」，实际：' + $script:LastThrownMessage)
    Assert-Equal ([bool]($script:LastThrownMessage -match 'product_name')) $true -Msg ('错误消息应点明目标键 product_name，实际：' + $script:LastThrownMessage)
    Assert-Equal ([bool]($script:LastThrownMessage -match '未写入设备')) $true -Msg ('本地校验失败应说明未写入设备、无需恢复，实际：' + $script:LastThrownMessage)
    Assert-Equal (Get-MockDeviceImageBase64 -Path $statePath -Id 9) $img9Before -Msg '无 product 区时设备镜像不应变化'
    Assert-Equal ([int](Read-MockIpmiState -Path $statePath).writeCount) $writesBeforeG -Msg '本地改写失败不应触发任何 fru write（含回滚写）'

    Write-Output '=== 4h. 无 board 区的设备写 board_* ==='
    $productOnly = New-FruImageBytes -Board $null -Chassis $null `
        -Product @{ 0 = 'P-MFG'; 1 = 'P-NAME'; 2 = 'P-PN'; 3 = 'V1'; 4 = 'P-SN'; 5 = 'P-TAG' } -Length 256
    Set-MockDeviceImage -Path $statePath -Id 16 -Image $productOnly
    $writesBeforeH = [int](Read-MockIpmiState -Path $statePath).writeCount
    Assert-Throws { Set-FruInfoIpmi -Fru $null -Changes @{ board_manufacturer = 'NO-BOARD-AREA' } -FruId 16 } '无 board 区写入应 throw'
    Assert-Equal ([bool]($script:LastThrownMessage -match 'board 区')) $true -Msg ('错误消息应含「board 区」，实际：' + $script:LastThrownMessage)
    Assert-Equal ([bool]($script:LastThrownMessage -match 'board_manufacturer')) $true -Msg ('错误消息应点明目标键 board_manufacturer，实际：' + $script:LastThrownMessage)
    Assert-Equal ([int](Read-MockIpmiState -Path $statePath).writeCount) $writesBeforeH -Msg '本地改写失败不应触发任何 fru write（含回滚写）'

    Write-Output '=== 4i. 设备完全无区时按目标键报错 ==='
    # 设备 16 镜像已换成仅 product 区；再换成「只有 8 字节头、无任何区」验证聚合分支前先按键报错
    $emptyImage = New-FruImageBytes -Board $null -Product $null -Chassis $null -Length 256
    Set-MockDeviceImage -Path $statePath -Id 16 -Image $emptyImage
    Assert-Throws { Set-FruInfoIpmi -Fru $null -Changes @{ product_name = 'NO-AREA-KEY' } -FruId 16 } '无任何区时写 product_* 应 throw'
    Assert-Equal ([bool]($script:LastThrownMessage -match '没有 product 区.*product_name')) $true -Msg ('错误消息应点明「没有 product 区，无法写入 product_name」，实际：' + $script:LastThrownMessage)
    Assert-Throws { Set-FruInfoIpmi -Fru $null -Changes @{ board_manufacturer = 'NO-AREA-KEY' } -FruId 16 } '无任何区时写 board_* 应 throw'
    Assert-Equal ([bool]($script:LastThrownMessage -match '没有 board 区.*board_manufacturer')) $true -Msg ('错误消息应点明「没有 board 区，无法写入 board_manufacturer」，实际：' + $script:LastThrownMessage)

    Write-Output '=== 4j. Set-FruInfo 包装层透传 -FruId（不得写设备 0）==='
    New-TestIpmiState -Path $statePath
    $dev0B64 = Get-MockDeviceImageBase64 -Path $statePath -Id 0
    $writesBeforeJ = [int](Read-MockIpmiState -Path $statePath).writeCount
    $dev0 = Get-FruInfo -DeviceId 0
    $payloadJ = Set-FruInfo -Fru $dev0 -Changes @{ board_product_name = 'VIA-WRAPPER' } -FruId 9
    Assert-Equal $payloadJ.Count 13 -Msg "Set-FruInfo 应返回 13 键 payload（实际：$($payloadJ.Count)）"
    Assert-Equal ([string]$payloadJ[$script:FruFields['board_product_name'].Api]) 'VIA-WRAPPER' -Msg 'payload 应带写入后的 board_product_name'
    $f9J = Get-IpmiFruFields -FruId 9
    Assert-Equal $f9J['board_product_name'] 'VIA-WRAPPER' -Msg '设备 9 应被写入（Set-FruInfo 透传 -FruId）'
    Assert-Equal $f9J['board_manufacturer'] 'Inspur' -Msg '设备 9 其它 board 字段应保留'
    $f0J = Get-IpmiFruFields -FruId 0
    Assert-Equal $f0J['board_product_name'] 'Builtin' -Msg '设备 0 board_product_name 不得被串扰（设备号透传最致命风险）'
    Assert-Equal (Get-MockDeviceImageBase64 -Path $statePath -Id 0) $dev0B64 -Msg '写设备 9 不应改动设备 0 镜像'
    Assert-Equal ([int](Read-MockIpmiState -Path $statePath).writeCount) ($writesBeforeJ + 1) -Msg 'Set-FruInfo 写设备 9 应只发生 1 次 fru write'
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

# ==== 7h. 入口脚本子进程：空值写入被拒绝 ====
Write-Output '=== 7h. 入口脚本子进程：空值 -Set 被拒绝 ==='
$tempDir7h = New-TempDir
$statePath7h = Join-Path $tempDir7h 'ipmi-state.json'
$outDir7h = Join-Path $env:TEMP ('fru-ipmi-empty-' + [guid]::NewGuid().ToString('N'))
Start-Mock -FruGen Bmc
$env:MOCK_IPMI_STATE = $statePath7h
New-TestIpmiState -Path $statePath7h
try {
    $dev0B64 = Get-MockDeviceImageBase64 -Path $statePath7h -Id 0
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Set', '-DeviceId', '0',
                            '-Set', 'board_manufacturer=', '-IpmiTool', $script:mockCmd, '-Yes', '-OutDir', $outDir7h)
    Assert-Equal $r.ExitCode 1 -Msg ("空值写入应 exit 1（输出：$($r.Output)）")
    Assert-Equal ([bool]($r.Output -match '不能为空')) $true -Msg ("输出应含「不能为空」（输出：$($r.Output)）")
    Assert-Equal (Get-MockDeviceImageBase64 -Path $statePath7h -Id 0) $dev0B64 -Msg '空值被拒绝时设备 0 镜像不应变化'
} finally {
    $env:MOCK_IPMI_STATE = $null
    Stop-Mock
    Remove-Item -Recurse -Force $outDir7h -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tempDir7h -Recurse -Force -ErrorAction SilentlyContinue
}

# ==== 7i. 入口脚本子进程：chassis 区字段只读 ====
Write-Output '=== 7i. 入口脚本子进程：chassis 区字段写入被拒绝 ==='
$tempDir7i = New-TempDir
$statePath7i = Join-Path $tempDir7i 'ipmi-state.json'
$outDir7i = Join-Path $env:TEMP ('fru-ipmi-chassis-' + [guid]::NewGuid().ToString('N'))
Start-Mock -FruGen Bmc
$env:MOCK_IPMI_STATE = $statePath7i
New-TestIpmiState -Path $statePath7i
try {
    $dev0B64 = Get-MockDeviceImageBase64 -Path $statePath7i -Id 0
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Set', '-DeviceId', '0',
                            '-Set', 'chassis_serial_number=X', '-IpmiTool', $script:mockCmd, '-Yes', '-OutDir', $outDir7i)
    Assert-Equal $r.ExitCode 1 -Msg ("chassis 字段写入应 exit 1（输出：$($r.Output)）")
    Assert-Equal ([bool]($r.Output -match 'chassis')) $true -Msg ("输出应含「chassis」（输出：$($r.Output)）")
    Assert-Equal (Get-MockDeviceImageBase64 -Path $statePath7i -Id 0) $dev0B64 -Msg 'chassis 字段被拒绝时设备 0 镜像不应变化'
} finally {
    $env:MOCK_IPMI_STATE = $null
    Stop-Mock
    Remove-Item -Recurse -Force $outDir7i -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tempDir7i -Recurse -Force -ErrorAction SilentlyContinue
}

# ==== 7j. 入口脚本子进程：Set 成功路径（覆盖 Set 分支设备号/设备名透传）====
Write-Output '=== 7j. 入口脚本子进程：Set 成功路径 ==='
$tempDir7j = New-TempDir
$statePath7j = Join-Path $tempDir7j 'ipmi-state.json'
$outDir7j = Join-Path $env:TEMP ('fru-ipmi-set-ok-' + [guid]::NewGuid().ToString('N'))
Start-Mock -FruGen Bmc
$env:MOCK_IPMI_STATE = $statePath7j
New-TestIpmiState -Path $statePath7j
try {
    $dev9B64 = Get-MockDeviceImageBase64 -Path $statePath7j -Id 9
    $backupDir7j = Join-Path $tempDir7j 'backups'
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Set', '-DeviceId', '0',
                            '-Set', 'board_product_name=CLI-WRITE', '-IpmiTool', $script:mockCmd, '-BackupDir', $backupDir7j,
                            '-Yes', '-OutDir', $outDir7j)
    Assert-Equal $r.ExitCode 0 -Msg ("Set 成功路径应 exit 0（输出：$($r.Output)）")
    $f0 = Get-IpmiFruFields -FruId 0
    Assert-Equal $f0['board_product_name'] 'CLI-WRITE' -Msg '设备 0 board_product_name 应被 CLI 写入'
    Assert-Equal $f0['board_manufacturer'] 'Inspur' -Msg '设备 0 其它 board 字段应保留'
    Assert-Equal (Get-MockDeviceImageBase64 -Path $statePath7j -Id 9) $dev9B64 -Msg 'CLI 写设备 0 不应改动设备 9 镜像'
    $result = Get-Content -LiteralPath (Join-Path $outDir7j 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.success $true -Msg 'Set 成功 result.success 应为 true'
    Assert-Equal $result.verify 'passed' -Msg "Set 成功 result.verify 应为 passed（实际：$($result.verify)）"
    Assert-Equal ([int]$result.deviceId) 0 -Msg "result.deviceId 应为 0（实际：$($result.deviceId)）"
    Assert-Equal ([bool](-not [string]::IsNullOrWhiteSpace([string]$result.backupFile))) $true -Msg 'result.backupFile 应为 IPMI 整块备份镜像'
    Assert-Equal (Test-Path -LiteralPath ([string]$result.backupFile) -PathType Leaf) $true -Msg 'result.backupFile 指向的备份镜像应存在'
} finally {
    $env:MOCK_IPMI_STATE = $null
    Stop-Mock
    Remove-Item -Recurse -Force $outDir7j -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tempDir7j -Recurse -Force -ErrorAction SilentlyContinue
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
    $backupDir7r = Join-Path $tempDir7r 'backups'
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-DeviceId', '9',
                            '-RestoreImage', $restoreImg, '-IpmiTool', $script:mockCmd, '-BackupDir', $backupDir7r,
                            '-Yes', '-OutDir', $outDir7r)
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
    Assert-Equal (@($result.writable).Count) 10 -Msg "兜底 Show writable 应为 10 键（实际：$( @($result.writable).Count )）"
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
    Assert-Equal (@($result.writable).Count) 10 -Msg "IpmiPreferred Show writable 应为 10 键（实际：$( @($result.writable).Count )）"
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
    Assert-Equal (@($result.writable).Count) 10 -Msg "RedfishBmc 未带 -IpmiPreferred writable 应为 10 键（实际：$( @($result.writable).Count )）"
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
    Assert-Equal (@($result.writable).Count) 10 -Msg "RedfishStandard 自动 IPMI writable 应为 10 键（实际：$( @($result.writable).Count )）"
} finally {
    Stop-Mock
    $env:MOCK_IPMI_STATE = $null
    Remove-Item -Recurse -Force $outDir7g -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $tempDir7g -ErrorAction SilentlyContinue
}

# ==== 8. Ipmi 模式 writable 键集回归锁定（10 键，不含 configuration_model 与 chassis 两键）====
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
    Assert-Equal $keys.Count 10 -Msg "RedfishOem + Ipmi writable 应为 10 键（实际：$($keys.Count)）"
    Assert-Equal ($keys -contains 'configuration_model') $false -Msg 'Ipmi 通道 writable 不应含 configuration_model'
    Assert-Equal ($keys -contains 'chassis_part_number') $false -Msg 'Ipmi 通道 writable 不应含 chassis_part_number'
    Assert-Equal ($keys -contains 'chassis_serial_number') $false -Msg 'Ipmi 通道 writable 不应含 chassis_serial_number'
    Assert-Equal (@($keys | Where-Object { $_ -like 'board_*' }).Count) 4 -Msg 'Ipmi 通道 writable 应含 board 区 4 键'
    Assert-Equal (@($keys | Where-Object { $_ -like 'product_*' -or $_ -eq 'asset_tag' }).Count) 6 -Msg 'Ipmi 通道 writable 应含 product 区 6 键'
} finally {
    $script:FruWriteMode = $savedWriteMode
    $script:FruAuthMode = $savedAuthMode
}

Write-Output 'ALL TESTS PASSED: test-fru-ipmi.ps1'
exit 0
