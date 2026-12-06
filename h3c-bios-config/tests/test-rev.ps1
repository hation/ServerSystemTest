# tests/test-rev.ps1
# 还原脚本 H3C-Step-Rev.ps1（Die → Socket 三件套还原）测试，走 Mock
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-rev.ps1
#
# 注意：脚本以子进程方式运行（powershell -File），-Base/-User/-Pass 显式传参避免交互挂起；
#       断言基于 Mock LogFile / StateFile / CSV。

$ErrorActionPreference = 'Stop'
Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $script:testRoot) 'scripts\H3C-Redfish-Lib.ps1')

$script:rootDir = Split-Path -Parent $script:testRoot
$script:revScript = Join-Path $script:rootDir 'scripts\H3C-Step-Rev.ps1'
$MockBase = 'http://127.0.0.1:19080'

function Invoke-Rev {
    param([string[]]$ArgList)
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:revScript) + $ArgList
    $out = (& powershell.exe @psArgs | Out-String)
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

# ==== 1. Die 已生效 → 还原 3 项（Socket/Auto/Auto）并默认重启 ====
$statePath = Join-Path $env:TEMP ('rev-die-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $statePath
$db = Get-Content $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
$db.bios.Attributes.Memoryinterleaving = 'Die'
$db.bios.Attributes.Channelinterleavinghash = 'Disabled'
$db.bios.Attributes.Memoryinterleavingsize = '2 KB'
$db.settings.Attributes.Memoryinterleaving = 'Die'
$db.settings.Attributes.Channelinterleavinghash = 'Disabled'
$db.settings.Attributes.Memoryinterleavingsize = '2 KB'
$db | ConvertTo-Json -Depth 20 | Set-Content -Path $statePath -Encoding UTF8
Start-Mock -AuthMode Basic -StateFile $statePath
try {
    $tmpCsv = Join-Path $env:TEMP ('rev-die-' + [guid]::NewGuid().ToString('N') + '.csv')
    $r = Invoke-Rev @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-OutCsv', $tmpCsv)
    Assert-Equal $r.ExitCode 0 -Msg '还原应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count 3 -Msg '应 3 次还原 PATCH'
    Assert-Equal ($log -contains 'POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset 204') $true -Msg '默认应重启'
    $db2 = Get-Content $script:MockStateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $db2.settings.Attributes.Memoryinterleaving 'Socket' -Msg 'Memoryinterleaving 应还原为 Socket'
    Assert-Equal $db2.settings.Attributes.Channelinterleavinghash 'Auto' -Msg 'Channelinterleavinghash 应还原为 Auto'
    Assert-Equal $db2.settings.Attributes.Memoryinterleavingsize 'Auto' -Msg 'Memoryinterleavingsize 应还原为 Auto'
    $csv = Import-Csv -LiteralPath $tmpCsv
    Assert-Equal @($csv | Where-Object { $_.结果 -eq '成功' }).Count 3 -Msg 'CSV 应含 3 个成功行'
    Assert-Equal @($csv | Where-Object { $_.服务器SN -eq '210235A566526BN0006V' }).Count 3 -Msg 'CSV 每行应含服务器SN'
    Remove-Item -LiteralPath $tmpCsv -Force -ErrorAction SilentlyContinue
} finally {
    Stop-Mock
}

# ==== 2. 已还原（当前已是 Socket/Auto/Auto）→ 零 PATCH、无重启 ====
$statePath2 = Join-Path $env:TEMP ('rev-ok-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $statePath2
$db = Get-Content $statePath2 -Raw -Encoding UTF8 | ConvertFrom-Json
$db.bios.Attributes.Memoryinterleaving = 'Socket'
$db.bios.Attributes.Channelinterleavinghash = 'Auto'
$db.bios.Attributes.Memoryinterleavingsize = 'Auto'
$db | ConvertTo-Json -Depth 20 | Set-Content -Path $statePath2 -Encoding UTF8
Start-Mock -AuthMode Basic -StateFile $statePath2
try {
    $r = Invoke-Rev @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin')
    Assert-Equal $r.ExitCode 0 -Msg '已还原场景应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal @($log | Where-Object { $_ -like 'PATCH*' -or $_ -like 'POST*' }).Count 0 -Msg '已还原不应有 PATCH/POST'
} finally {
    Stop-Mock
}

# ==== 3. -NoReboot：还原但不重启 ====
$statePath3 = Join-Path $env:TEMP ('rev-noreboot-' + [guid]::NewGuid().ToString('N') + '.json')
Set-MockDb -Path $statePath3
$db = Get-Content $statePath3 -Raw -Encoding UTF8 | ConvertFrom-Json
$db.bios.Attributes.Memoryinterleaving = 'Die'
$db.bios.Attributes.Channelinterleavinghash = 'Disabled'
$db.bios.Attributes.Memoryinterleavingsize = '2 KB'
$db.settings.Attributes.Memoryinterleaving = 'Die'
$db.settings.Attributes.Channelinterleavinghash = 'Disabled'
$db.settings.Attributes.Memoryinterleavingsize = '2 KB'
$db | ConvertTo-Json -Depth 20 | Set-Content -Path $statePath3 -Encoding UTF8
Start-Mock -AuthMode Basic -StateFile $statePath3
try {
    $r = Invoke-Rev @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-NoReboot')
    Assert-Equal $r.ExitCode 0 -Msg '-NoReboot 应正常退出(0)'
    $log = Get-Content $script:MockLogFile -Encoding UTF8
    Assert-Equal @($log | Where-Object { $_ -eq 'PATCH /redfish/v1/Systems/1/Bios/Settings 200' }).Count 3 -Msg '仍应 3 次还原 PATCH'
    Assert-Equal ($log -contains 'POST /redfish/v1/Systems/1/Actions/ComputerSystem.Reset 204') $false -Msg '-NoReboot 不应重启'
} finally {
    Stop-Mock
}

Write-Output 'PASS: test-rev.ps1 全部通过'
