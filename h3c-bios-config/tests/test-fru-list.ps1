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
