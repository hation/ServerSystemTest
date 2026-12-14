# tests/test-fru-list.ps1
# Task 5：-Action List / result.deviceName / Get-FruInfo 放开设备号
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru-list.ps1
#
# 覆盖（brief Step 1 五组）：
#   1. IPMI 路径（mock 两设备 0=Builtin FRU Device、9=RISERA）：-Action List -Json -OutDir →
#      result.action='List'、devices 2 项、devices[1].name / boardSerial 来自设备 9
#   2. -OutDir 生成 fru-devices-<ts>.json，内容与 result.devices 一致
#   3. -Action Show -Json（设备 0）：result.deviceName='Builtin FRU Device'；
#      非 List 时 result.devices 为空数组（不是 null、也不缺字段）
#   4. -DeviceId 9 -Action Show（Ruling-1 子进程断言）：result.deviceId=9、deviceName='RISERA'、
#      fields.board_serial_number 来自设备 9
#   5. 非 IPMI 网页 mock（Legacy）：-Action List 返回 1 个设备，id/name 来自 /api/fru
#   6. CLI 端到端 Set：-Action Set -DeviceId 9 → 设备 9 被写、设备 0 镜像不变、result 带 deviceId/deviceName
#   7. -DeviceId 越界（300）→ 直接报「DeviceId 超出范围」，不连设备
#   8. 单设备（只留设备 9）时 fru-devices-<ts>.json 仍为 JSON 数组
#   9. -Action List -Json 的 stdout 是对象 {success,action,vendor,mode,devices}（spec §5.5）
#  10. RedfishBmc+Ipmi 保留 Redfish 的 configuration_model（注入 mock FruInfo 非空值做行为断言）

$ErrorActionPreference = 'Stop'
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'fru-fixtures.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')

$MockBase = Get-TestMockBase
$script:rootDir = Split-Path -Parent $script:testRoot
$script:fruScript = Join-Path $script:rootDir 'scripts\H3C-FRU.ps1'
$script:mockCmd = Join-Path $script:testRoot 'mock-ipmitool.cmd'

# 两设备夹具：0=Builtin FRU Device（192B，chassis/board/product 三区）、9=RISERA（256B，仅 board 区）。
# 设备 9 无 product 区，用于确认设备号确实生效（不是恒读设备 0）。
$script:imgBuiltin = New-FruImageBytes `
    -Board @{ 0 = 'Inspur'; 1 = 'Builtin'; 2 = 'SN-BUILTIN'; 3 = 'PN-BUILTIN' } `
    -Product @{ 0 = 'Inspur'; 1 = 'Builtin'; 2 = 'PPN-BUILTIN'; 3 = 'V1'; 4 = 'PSN-BUILTIN'; 5 = 'TAG-BUILTIN' } `
    -Chassis @{ 0 = 'CPN-BUILTIN'; 1 = 'CSN-BUILTIN' } -Length 192
$script:imgRisera = New-FruImageBytes `
    -Board @{ 0 = 'Inspur'; 1 = 'RI'; 2 = 'SN-RISERA'; 3 = 'GZRI-03405-102' } `
    -Product $null -Length 256

$script:DeviceKeys = @('id', 'name', 'boardMfg', 'boardProduct', 'boardSerial', 'productMfg', 'productName', 'productSerial')

function New-TempDir {
    $d = Join-Path $env:TEMP ('fru-list-test-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $d | Out-Null
    return $d
}

function Invoke-FruScript {
    param([string[]]$ArgList)
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:fruScript) + $ArgList
    $out = (& powershell.exe @psArgs | Out-String)
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

# 读 result.json（缺失即失败；返回解析对象，另带 Raw 文本供"字段是否存在"断言）
function Read-Result {
    param([string]$OutDir)
    $path = Join-Path $OutDir 'result.json'
    Assert-Equal (Test-Path -LiteralPath $path -PathType Leaf) $true -Msg ("应生成 result.json（目录：{0}）" -f $OutDir)
    $raw = [IO.File]::ReadAllText($path, [Text.Encoding]::UTF8)
    $obj = $raw | ConvertFrom-Json
    return [pscustomobject]@{ Body = $obj; Raw = $raw }
}

# 从 result.fields 取某键的值（取不到返回 $null）
function Get-ResultFieldValue {
    param($Result, [string]$Key)
    foreach ($f in @($Result.fields)) {
        if ($null -eq $f) { continue }
        if ([string]$f.key -ceq $Key) { return [string]$f.value }
    }
    return $null
}

# 从 mock 状态文件取某设备的镜像（base64 / ASCII 文本），用于断言设备侧到底写了哪台设备
function Get-StateDeviceImageB64 {
    param([string]$Path, [int]$Id)
    $s = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8) | ConvertFrom-Json
    foreach ($d in @($s.devices)) {
        if ($null -ne $d -and [int]$d.id -eq $Id) { return [string]$d.image }
    }
    return ''
}

function Get-StateDeviceImageText {
    param([string]$Path, [int]$Id)
    $b64 = Get-StateDeviceImageB64 -Path $Path -Id $Id
    if ([string]::IsNullOrWhiteSpace($b64)) { return '' }
    return [Text.Encoding]::ASCII.GetString([Convert]::FromBase64String($b64))
}

function Assert-ThrowsMessage {
    param($Result, [string]$Pattern, [string]$Msg)
    Assert-Equal ([bool]($Result.ExitCode -ne 0)) $true -Msg ("{0}（应非 0 退出，实际 exit={1}；输出：{2}）" -f $Msg, $Result.ExitCode, $Result.Output)
    Assert-Equal ([bool]($Result.Output -match $Pattern)) $true -Msg ("{0}（输出应匹配 {1}，实际：{2}）" -f $Msg, $Pattern, $Result.Output)
}

# ==== 0. -DeviceId 越界在连设备前被拒绝（-1 是缺省语义，不得报错）====
Write-Output '=== 0. -DeviceId 越界校验 ==='
$outDirBad = Join-Path $env:TEMP ('fru-list-badid-' + [guid]::NewGuid().ToString('N'))
try {
    # 目标不可达也无所谓：校验发生在 Connect-HDM 之前
    $r = Invoke-FruScript @('-Base', 'https://127.0.0.1:1', '-User', 'admin', '-Pass', 'admin', '-Action', 'Show',
                            '-DeviceId', '300', '-Yes', '-OutDir', $outDirBad)
    Assert-ThrowsMessage -Result $r -Pattern 'DeviceId 超出范围' -Msg '-DeviceId 300 应报范围错误'
    Assert-Equal ([bool]($r.Output -match '未找到设备')) $false -Msg ("-DeviceId 300 不应出现「未找到设备」的矛盾消息（输出：$($r.Output)）")
    $res = Read-Result -OutDir $outDirBad
    Assert-Equal $res.Body.success $false -Msg '越界 DeviceId 的 result.success 应为 false'
} finally {
    Remove-Item -Recurse -Force $outDirBad -ErrorAction SilentlyContinue
}

# ==== 1./2. IPMI 路径：-Action List -Json -OutDir ====
Write-Output '=== 1/2. IPMI 路径 -Action List ==='
$tempDir1 = New-TempDir
$statePath1 = Join-Path $tempDir1 'ipmi-state.json'
$outDirList = Join-Path $env:TEMP ('fru-list-out-' + [guid]::NewGuid().ToString('N'))
Start-Mock -FruGen Bmc
$env:MOCK_IPMI_STATE = $statePath1
[IO.File]::WriteAllText($statePath1, (New-MockIpmiStateJson -Devices @(
    @{ Id = 0; Name = 'Builtin FRU Device'; Image = $script:imgBuiltin },
    @{ Id = 9; Name = 'RISERA'; Image = $script:imgRisera }
)), (New-Object System.Text.UTF8Encoding($false)))
try {
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'List', '-Json',
                            '-IpmiTool', $script:mockCmd, '-Yes', '-OutDir', $outDirList)
    Assert-Equal $r.ExitCode 0 -Msg ("-Action List 应成功（输出：$($r.Output)）")

    $res = Read-Result -OutDir $outDirList
    Assert-Equal $res.Body.success $true -Msg 'List result.success 应为 true'
    Assert-Equal $res.Body.action 'List' -Msg ("List result.action 应为 List（实际：$($res.Body.action)）")
    Assert-Equal $res.Body.mode 'Ipmi' -Msg ("List result.mode 应为 Ipmi（实际：$($res.Body.mode)）")
    $devices = @($res.Body.devices)
    Assert-Equal $devices.Count 2 -Msg ("List devices 应为 2 项（实际：$($devices.Count)）")
    Assert-Equal ([int]$devices[0].id) 0 -Msg 'devices[0].id 应为 0'
    Assert-Equal ([string]$devices[0].name) 'Builtin FRU Device' -Msg ("devices[0].name 应来自设备 0（实际：$($devices[0].name)）")
    Assert-Equal ([int]$devices[1].id) 9 -Msg 'devices[1].id 应为 9'
    Assert-Equal ([string]$devices[1].name) 'RISERA' -Msg ("devices[1].name 应为 RISERA（实际：$($devices[1].name)）")
    Assert-Equal ([string]$devices[1].boardSerial) 'SN-RISERA' -Msg ("devices[1].boardSerial 应来自设备 9 镜像（实际：$($devices[1].boardSerial)）")
    Assert-Equal ([string]$devices[1].boardProduct) 'RI' -Msg 'devices[1].boardProduct 应来自设备 9 镜像'
    Assert-Equal ([string]$devices[1].productName) '' -Msg '设备 9 无 product 区，devices[1].productName 应为空串'
    # 8 个契约键必须齐全（缺字段时 GUI DeviceListParser 会拿不到列）
    foreach ($key in $script:DeviceKeys) {
        Assert-Equal ([bool]($devices[1].PSObject.Properties.Name -contains $key)) $true -Msg ("devices[1] 缺少契约键 {0}" -f $key)
    }

    # ==== 9. -Json stdout 为对象 {success,action,vendor,mode,devices}（spec §5.5）====
    $stdoutObj = $null
    try { $stdoutObj = ($r.Output.Trim() | ConvertFrom-Json) } catch { $stdoutObj = $null }
    Assert-Equal ($null -ne $stdoutObj) $true -Msg ("-Action List -Json 的 stdout 应可解析为 JSON（实际：$($r.Output)）")
    Assert-Equal $stdoutObj.success $true -Msg 'List stdout.success 应为 true'
    Assert-Equal ([string]$stdoutObj.action) 'List' -Msg ("List stdout.action 应为 List（实际：$($stdoutObj.action)）")
    Assert-Equal ([string]$stdoutObj.mode) 'Ipmi' -Msg ("List stdout.mode 应为 Ipmi（实际：$($stdoutObj.mode)）")
    Assert-Equal (@($stdoutObj.devices).Count) 2 -Msg ("List stdout.devices 应为 2 项（实际：$((@($stdoutObj.devices)).Count)）")
    Assert-Equal ([string](@($stdoutObj.devices)[1].name)) 'RISERA' -Msg 'List stdout.devices[1].name 应为 RISERA'
    Assert-Equal ([bool]($stdoutObj.PSObject.Properties.Name -contains 'vendor')) $true -Msg 'List stdout 应含 vendor 字段'

    # ==== 2. fru-devices-<ts>.json 内容与 result.devices 一致 ====
    $devFiles = @(Get-ChildItem -LiteralPath $outDirList -Filter 'fru-devices-*.json' -File)
    Assert-Equal $devFiles.Count 1 -Msg ("-OutDir 应生成 1 个 fru-devices-<ts>.json（实际：$($devFiles.Count)）")
    $rawDevJson = [IO.File]::ReadAllText($devFiles[0].FullName, [Text.Encoding]::UTF8)
    Assert-Equal ([bool]($rawDevJson.TrimStart().StartsWith('['))) $true -Msg ("fru-devices-<ts>.json 应为设备数组（实际：$rawDevJson）")
    # PS 5.1 的 ConvertFrom-Json 会把顶层数组整体输出为单个对象，用管道展开成逐项
    $fileDevices = @(($rawDevJson | ConvertFrom-Json) | ForEach-Object { $_ })
    Assert-Equal $fileDevices.Count $devices.Count -Msg "fru-devices-<ts>.json 设备数应与 result.devices 一致（实际：$($fileDevices.Count) vs $($devices.Count)）"
    for ($i = 0; $i -lt $devices.Count; $i++) {
        foreach ($key in $script:DeviceKeys) {
            $left = [string]$fileDevices[$i].$key
            $right = [string]$devices[$i].$key
            Assert-Equal $left $right -Msg ("fru-devices-<ts>.json 第 {0} 项 {1} 应与 result.devices 一致" -f $i, $key)
        }
    }
} finally {
    $env:MOCK_IPMI_STATE = $null
    Stop-Mock
    Remove-Item -Recurse -Force $outDirList -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tempDir1 -Recurse -Force -ErrorAction SilentlyContinue
}

# ==== 2c. RedfishBmc + Ipmi 分支必须保留 Redfish 的 configuration_model ====
# configuration_model 只存在于 Redfish FruInfo（EEPROM 无此字段）：注入非空值后，Ipmi 模式下若仍能读出
# 该值，说明合并是以 Redfish 文档为基底、只让 IPMI 覆盖那 12 个映射字段。
Write-Output '=== 2c. RedfishBmc+Ipmi 保留 configuration_model ==='
$tempDir2c = New-TempDir
$stateFile2c = Join-Path $tempDir2c 'mock-state.json'
$statePath2c = Join-Path $tempDir2c 'ipmi-state.json'
$outDir2cIpmi = Join-Path $env:TEMP ('fru-list-cfg-ipmi-' + [guid]::NewGuid().ToString('N'))
$outDir2cWeb = Join-Path $env:TEMP ('fru-list-cfg-web-' + [guid]::NewGuid().ToString('N'))
Set-MockDb -Path $stateFile2c
$mockDb = [IO.File]::ReadAllText($stateFile2c, [Text.Encoding]::UTF8) | ConvertFrom-Json
$mockDb.fru_bmc.Product.ConfigrationModel = 'MOCK-CFG-XYZ'
[IO.File]::WriteAllText($stateFile2c, ($mockDb | ConvertTo-Json -Depth 20), (New-Object System.Text.UTF8Encoding($false)))
[IO.File]::WriteAllText($statePath2c, (New-MockIpmiStateJson -Devices @(
    @{ Id = 0; Name = 'Builtin FRU Device'; Image = $script:imgBuiltin },
    @{ Id = 9; Name = 'RISERA'; Image = $script:imgRisera }
)), (New-Object System.Text.UTF8Encoding($false)))
Start-Mock -FruGen Bmc -StateFile $stateFile2c
try {
    # 2c-1：Ipmi 模式读设备 9 —— 12 个映射字段来自 EEPROM，configuration_model 必须来自 Redfish
    $env:MOCK_IPMI_STATE = $statePath2c
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-DeviceId', '9',
                            '-IpmiTool', $script:mockCmd, '-Yes', '-OutDir', $outDir2cIpmi)
    Assert-Equal $r.ExitCode 0 -Msg ("Ipmi 模式 Show -DeviceId 9 应成功（输出：$($r.Output)）")
    $res = Read-Result -OutDir $outDir2cIpmi
    Assert-Equal ([string]$res.Body.mode) 'Ipmi' -Msg ("该场景 result.mode 应为 Ipmi（实际：$($res.Body.mode)）")
    Assert-Equal (@($res.Body.fields).Count) 13 -Msg ("Ipmi 模式该分支应保留 13 键契约（实际：$((@($res.Body.fields)).Count)）")
    Assert-Equal (Get-ResultFieldValue -Result $res.Body -Key 'configuration_model') 'MOCK-CFG-XYZ' -Msg ("configuration_model 应来自 Redfish FruInfo（实际：$(Get-ResultFieldValue -Result $res.Body -Key 'configuration_model')）")
    Assert-Equal ([int]$res.Body.deviceId) 9 -Msg 'Ipmi 模式 result.deviceId 应为 9'
    Assert-Equal ([string]$res.Body.deviceName) 'RISERA' -Msg ("Ipmi 模式 result.deviceName 应为 RISERA（实际：$($res.Body.deviceName)）")
    Assert-Equal (Get-ResultFieldValue -Result $res.Body -Key 'board_serial_number') 'SN-RISERA' -Msg 'Ipmi 模式 12 个映射字段仍应来自设备 9 的 EEPROM'
    $env:MOCK_IPMI_STATE = $null

    # 2c-2：同一 mock 数据源下 -NoIpmi（纯 Redfish）该值不变（证明非 Ipmi 路径未被改动）
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show',
                            '-NoIpmi', '-Yes', '-OutDir', $outDir2cWeb)
    Assert-Equal $r.ExitCode 0 -Msg ("-NoIpmi Show 应成功（输出：$($r.Output)）")
    $res = Read-Result -OutDir $outDir2cWeb
    Assert-Equal (@($res.Body.fields).Count) 13 -Msg ("-NoIpmi 应仍为 13 键（实际：$((@($res.Body.fields)).Count)）")
    Assert-Equal (Get-ResultFieldValue -Result $res.Body -Key 'configuration_model') 'MOCK-CFG-XYZ' -Msg "-NoIpmi 时 configuration_model 应保持 MOCK-CFG-XYZ"
} finally {
    $env:MOCK_IPMI_STATE = $null
    Stop-Mock
    Remove-Item -Recurse -Force $outDir2cIpmi -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $outDir2cWeb -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tempDir2c -Recurse -Force -ErrorAction SilentlyContinue
}

# ==== 8. 单设备（只留设备 9）时 fru-devices-<ts>.json 仍为 JSON 数组 ====
Write-Output '=== 8. 单设备 List：fru-devices 文件仍为数组 ==='
$tempDir8 = New-TempDir
$statePath8 = Join-Path $tempDir8 'ipmi-state.json'
$outDirSolo = Join-Path $env:TEMP ('fru-list-solo-' + [guid]::NewGuid().ToString('N'))
Start-Mock -FruGen Bmc
$env:MOCK_IPMI_STATE = $statePath8
[IO.File]::WriteAllText($statePath8, (New-MockIpmiStateJson -Devices @(
    @{ Id = 9; Name = 'RISERA'; Image = $script:imgRisera }
)), (New-Object System.Text.UTF8Encoding($false)))
try {
    # 只留设备 9 时设备 0 不存在：IPMI 会话初始化会按 -DeviceId 校验设备存在性，
    # 因此这里带 -DeviceId 9（List 本身不选中设备，仅借用它通过通道初始化）。
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'List', '-DeviceId', '9', '-Json',
                            '-IpmiTool', $script:mockCmd, '-Yes', '-OutDir', $outDirSolo)
    Assert-Equal $r.ExitCode 0 -Msg ("单设备 -Action List 应成功（输出：$($r.Output)）")
    $res = Read-Result -OutDir $outDirSolo
    $devices = @($res.Body.devices)
    Assert-Equal $devices.Count 1 -Msg ("单设备 List devices 应为 1 项（实际：$($devices.Count)）")
    Assert-Equal ([int]$devices[0].id) 9 -Msg '单设备 List devices[0].id 应为 9'
    $devFiles = @(Get-ChildItem -LiteralPath $outDirSolo -Filter 'fru-devices-*.json' -File)
    Assert-Equal $devFiles.Count 1 -Msg '单设备也应生成 1 个 fru-devices-<ts>.json'
    $rawSolo = [IO.File]::ReadAllText($devFiles[0].FullName, [Text.Encoding]::UTF8)
    # PS 5.1 的 ConvertTo-Json -InputObject @(单元素) 仍是数组；这里锁定该形状不退化成对象
    Assert-Equal ([bool]($rawSolo.TrimStart().StartsWith('['))) $true -Msg ("单设备时 fru-devices 文件仍应为数组（实际：$rawSolo）")
    $soloItems = @(($rawSolo | ConvertFrom-Json) | ForEach-Object { $_ })
    Assert-Equal $soloItems.Count 1 -Msg ("单设备 fru-devices 文件应含 1 项（实际：$($soloItems.Count)）")
    Assert-Equal ([string]$soloItems[0].name) 'RISERA' -Msg '单设备 fru-devices 文件 name 应为 RISERA'
} finally {
    $env:MOCK_IPMI_STATE = $null
    Stop-Mock
    Remove-Item -Recurse -Force $outDirSolo -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tempDir8 -Recurse -Force -ErrorAction SilentlyContinue
}

# ==== 6. CLI 端到端 Set：-Action Set -DeviceId 9 必须写设备 9（不得串到设备 0）====
Write-Output '=== 6. CLI Set -DeviceId 9 ==='
$tempDir6 = New-TempDir
$statePath6 = Join-Path $tempDir6 'ipmi-state.json'
$outDirSet9 = Join-Path $env:TEMP ('fru-list-set9-' + [guid]::NewGuid().ToString('N'))
Start-Mock -FruGen Bmc
$env:MOCK_IPMI_STATE = $statePath6
[IO.File]::WriteAllText($statePath6, (New-MockIpmiStateJson -Devices @(
    @{ Id = 0; Name = 'Builtin FRU Device'; Image = $script:imgBuiltin },
    @{ Id = 9; Name = 'RISERA'; Image = $script:imgRisera }
)), (New-Object System.Text.UTF8Encoding($false)))
try {
    $dev0B64Before = Get-StateDeviceImageB64 -Path $statePath6 -Id 0
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Set', '-DeviceId', '9',
                            '-Set', 'board_product_name=SET-DEV9', '-IpmiTool', $script:mockCmd, '-Yes', '-Json', '-OutDir', $outDirSet9)
    Assert-Equal $r.ExitCode 0 -Msg ("-Action Set -DeviceId 9 应成功（输出：$($r.Output)）")
    $res = Read-Result -OutDir $outDirSet9
    Assert-Equal $res.Body.action 'Set' -Msg ("Set result.action 应为 Set（实际：$($res.Body.action)）")
    Assert-Equal $res.Body.success $true -Msg 'Set result.success 应为 true'
    Assert-Equal $res.Body.verify 'passed' -Msg ("Set result.verify 应为 passed（实际：$($res.Body.verify)）")
    Assert-Equal ([int]$res.Body.deviceId) 9 -Msg ("Set result.deviceId 应为 9（实际：$($res.Body.deviceId)）")
    Assert-Equal ([string]$res.Body.deviceName) 'RISERA' -Msg ("Set result.deviceName 应为 RISERA（实际：$($res.Body.deviceName)）")
    $text9 = Get-StateDeviceImageText -Path $statePath6 -Id 9
    Assert-Equal ([bool]($text9 -match 'SET-DEV9')) $true -Msg '设备 9 镜像应含写入值 SET-DEV9'
    $text0 = Get-StateDeviceImageText -Path $statePath6 -Id 0
    Assert-Equal ([bool]($text0 -match 'SET-DEV9')) $false -Msg '设备 0 镜像不应含 SET-DEV9（设备号必须透传）'
    Assert-Equal (Get-StateDeviceImageB64 -Path $statePath6 -Id 0) $dev0B64Before -Msg '写设备 9 不应改动设备 0 镜像'
} finally {
    $env:MOCK_IPMI_STATE = $null
    Stop-Mock
    Remove-Item -Recurse -Force $outDirSet9 -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tempDir6 -Recurse -Force -ErrorAction SilentlyContinue
}

# ==== 3. Show -Json：result.deviceName='Builtin FRU Device'；非 List 时 devices 为空数组 ====
Write-Output '=== 3. Show -Json：result.deviceName（设备 0）==='
$tempDir3 = New-TempDir
$statePath3 = Join-Path $tempDir3 'ipmi-state.json'
$outDirShow = Join-Path $env:TEMP ('fru-list-show-' + [guid]::NewGuid().ToString('N'))
Start-Mock -FruGen Bmc
$env:MOCK_IPMI_STATE = $statePath3
[IO.File]::WriteAllText($statePath3, (New-MockIpmiStateJson -Devices @(
    @{ Id = 0; Name = 'Builtin FRU Device'; Image = $script:imgBuiltin },
    @{ Id = 9; Name = 'RISERA'; Image = $script:imgRisera }
)), (New-Object System.Text.UTF8Encoding($false)))
try {
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-Json',
                            '-IpmiTool', $script:mockCmd, '-Yes', '-OutDir', $outDirShow)
    Assert-Equal $r.ExitCode 0 -Msg ("Show -Json 应成功（输出：$($r.Output)）")
    $res = Read-Result -OutDir $outDirShow
    Assert-Equal $res.Body.action 'Show' -Msg 'Show result.action'
    Assert-Equal ([string]$res.Body.deviceName) 'Builtin FRU Device' -Msg ("Show result.deviceName 应为设备 0 名称（实际：$($res.Body.deviceName)）")
    # 非 List：devices 必须是空数组（不是 null、也不缺字段）
    Assert-Equal ([bool]($res.Raw -match '"devices"\s*:\s*\[\s*\]')) $true -Msg ("非 List 的 result.json 应含空数组 devices（实际：$($res.Raw)）")
    Assert-Equal ($null -ne $res.Body.devices) $true -Msg 'Show result.devices 不应为 null'
    Assert-Equal (@($res.Body.devices).Count) 0 -Msg 'Show result.devices 应为空数组'
} finally {
    $env:MOCK_IPMI_STATE = $null
    Stop-Mock
    Remove-Item -Recurse -Force $outDirShow -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tempDir3 -Recurse -Force -ErrorAction SilentlyContinue
}

# ==== 4. -DeviceId 9 -Action Show：设备号放开（Ruling-1 子进程断言）====
Write-Output '=== 4. -DeviceId 9 -Action Show ==='
$tempDir4 = New-TempDir
$statePath4 = Join-Path $tempDir4 'ipmi-state.json'
$outDirDev9 = Join-Path $env:TEMP ('fru-list-dev9-' + [guid]::NewGuid().ToString('N'))
Start-Mock -FruGen Bmc
$env:MOCK_IPMI_STATE = $statePath4
[IO.File]::WriteAllText($statePath4, (New-MockIpmiStateJson -Devices @(
    @{ Id = 0; Name = 'Builtin FRU Device'; Image = $script:imgBuiltin },
    @{ Id = 9; Name = 'RISERA'; Image = $script:imgRisera }
)), (New-Object System.Text.UTF8Encoding($false)))
try {
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-DeviceId', '9',
                            '-IpmiTool', $script:mockCmd, '-Yes', '-OutDir', $outDirDev9)
    Assert-Equal $r.ExitCode 0 -Msg ("-DeviceId 9 Show 应成功（输出：$($r.Output)）")
    $res = Read-Result -OutDir $outDirDev9
    Assert-Equal ([int]$res.Body.deviceId) 9 -Msg ("result.deviceId 应为 9（实际：$($res.Body.deviceId)）")
    Assert-Equal ([string]$res.Body.deviceName) 'RISERA' -Msg ("result.deviceName 应为 RISERA（实际：$($res.Body.deviceName)）")
    Assert-Equal (Get-ResultFieldValue -Result $res.Body -Key 'board_serial_number') 'SN-RISERA' -Msg ("fields.board_serial_number 应来自设备 9（实际：$(Get-ResultFieldValue -Result $res.Body -Key 'board_serial_number')）")
    Assert-Equal (Get-ResultFieldValue -Result $res.Body -Key 'board_part_number') 'GZRI-03405-102' -Msg 'fields.board_part_number 应来自设备 9'
    Assert-Equal (Get-ResultFieldValue -Result $res.Body -Key 'product_name') '' -Msg '设备 9 无 product 区，product_name 应为空'
} finally {
    $env:MOCK_IPMI_STATE = $null
    Stop-Mock
    Remove-Item -Recurse -Force $outDirDev9 -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tempDir4 -Recurse -Force -ErrorAction SilentlyContinue
}

# ==== 5. 非 IPMI 网页 mock（Legacy）：-Action List 走 /api/fru ====
Write-Output '=== 5. Legacy（Web） -Action List ==='
$outDirLegacy = Join-Path $env:TEMP ('fru-list-legacy-' + [guid]::NewGuid().ToString('N'))
Start-Mock -AuthMode Basic
try {
    $r = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'List', '-Json',
                            '-NoIpmi', '-Yes', '-OutDir', $outDirLegacy)
    Assert-Equal $r.ExitCode 0 -Msg ("Legacy -Action List 应成功（输出：$($r.Output)）")
    $res = Read-Result -OutDir $outDirLegacy
    Assert-Equal $res.Body.action 'List' -Msg 'Legacy List result.action'
    Assert-Equal $res.Body.mode 'Web' -Msg ("Legacy List result.mode 应为 Web（实际：$($res.Body.mode)）")
    $devices = @($res.Body.devices)
    Assert-Equal $devices.Count 1 -Msg ("Legacy List 应返回 1 个设备（实际：$($devices.Count)）")
    Assert-Equal ([int]$devices[0].id) 0 -Msg 'Legacy List devices[0].id 应来自 /api/fru'
    Assert-Equal ([string]$devices[0].name) 'System Board' -Msg ("Legacy List devices[0].name 应来自 /api/fru（实际：$($devices[0].name)）")
    Assert-Equal ([string]$devices[0].boardSerial) 'MOCK-BOARD-SN-0' -Msg 'Legacy List devices[0].boardSerial 应来自 /api/fru board.serial_number'
    Assert-Equal ([string]$devices[0].productSerial) 'MOCK-SN-0' -Msg 'Legacy List devices[0].productSerial 应来自 /api/fru product.serial_number'
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $outDirLegacy -ErrorAction SilentlyContinue
}

Write-Output 'ALL TESTS PASSED: test-fru-list.ps1'
exit 0
