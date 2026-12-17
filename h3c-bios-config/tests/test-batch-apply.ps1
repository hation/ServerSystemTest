# tests/test-batch-apply.ps1
# 批量编排脚本 Invoke-HdmBatchApply.ps1——stub 单机脚本驱动的参数校验 / 成败判定 / BIOS 护栏 / 无 BOM 断言。
# 无 BMC：把同一 stub 复制为 H3C-FRU.ps1 / H3C-Bios-Snapshot.ps1 / H3C-Config.ps1 三份，经 -ScriptsDir 驱动编排逻辑。
. "$PSScriptRoot\test-helpers.ps1"

$script = Join-Path $PSScriptRoot '..\scripts\batch\Invoke-HdmBatchApply.ps1'
$tmp = Join-Path $env:TEMP ('hdm-batch-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null

# stub 单机脚本：读 -OutDir 写子结果 JSON、追加计数文件（用于「不启动子进程」断言），
# 退出码由 $env:HDM_STUB_FAIL（命中调用参数行子串）决定（命中 → exit 1）。
$stubBody = @'
param([Parameter(ValueFromRemainingArguments=$true)]$Rest)
$out = $null
for ($i = 0; $i -lt $Rest.Count; $i++) {
    if ($Rest[$i] -eq '-OutDir') { $out = [string]$Rest[$i + 1] }
}
if ($out) {
    New-Item -ItemType Directory -Force $out | Out-Null
    Set-Content -LiteralPath (Join-Path $out 'result.json') -Value '{"success":true}' -Encoding UTF8
    Add-Content -LiteralPath (Join-Path (Split-Path -Parent $out) 'counter.txt') -Value 'x' -Encoding UTF8
}
if ($env:HDM_STUB_FAIL -and (($Rest -join ' ') -like ('*' + $env:HDM_STUB_FAIL + '*'))) { exit 1 }
exit 0
'@
foreach ($n in @('H3C-FRU.ps1', 'H3C-Bios-Snapshot.ps1', 'H3C-Config.ps1')) {
    Set-Content -LiteralPath (Join-Path $tmp $n) -Value $stubBody -Encoding UTF8
}

$hosts = Join-Path $tmp 'hosts.json'
Set-Content -LiteralPath $hosts -Value '["10.0.0.12","10.0.0.13"]' -Encoding UTF8

# 以子进程（Start-Process 命令行）执行编排脚本，返回退出码与合并输出（stdout+stderr）
function Invoke-Batch {
    param([string[]]$CliArgs)
    $outFile = Join-Path $env:TEMP ('batchout-' + [guid]::NewGuid().ToString('N') + '.txt')
    $errFile = Join-Path $env:TEMP ('batcherr-' + [guid]::NewGuid().ToString('N') + '.txt')
    $all = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script) + $CliArgs
    $p = Start-Process powershell -ArgumentList $all -PassThru -Wait -NoNewWindow `
        -RedirectStandardOutput $outFile -RedirectStandardError $errFile
    $merged = ''
    if (Test-Path -LiteralPath $outFile) { $merged += [System.IO.File]::ReadAllText($outFile, [System.Text.Encoding]::UTF8) }
    if (Test-Path -LiteralPath $errFile) { $merged += [System.IO.File]::ReadAllText($errFile, [System.Text.Encoding]::UTF8) }
    Remove-Item -LiteralPath $outFile, $errFile -ErrorAction SilentlyContinue
    return [pscustomobject]@{ Code = $p.ExitCode; Out = $merged }
}

$resultPath = Join-Path $tmp 'result.json'
$progressPath = Join-Path $tmp 'progress.json'
$counterPath = Join-Path $tmp 'counter.txt'

function Read-Result { Get-Content -LiteralPath $resultPath -Raw -Encoding UTF8 | ConvertFrom-Json }

try {
    # ---- 1) 全成功（fru）----
    $env:HDM_STUB_FAIL = ''
    $r = Invoke-Batch -CliArgs @('-Kind', 'fru', '-FruSet', 'ProductName=X', '-Hosts', $hosts, '-User', 'admin', '-Pass', 'pw', '-OutDir', $tmp, '-ScriptsDir', $tmp, '-Json')
    Assert-Equal $r.Code 0 '全成功退出码 0'
    $res = Read-Result
    Assert-Equal $res.ok 2 '全成功 ok=2'
    Assert-Equal $res.failed 0 '全成功 failed=0'
    Assert-Equal $res.command 'fru-set' 'command=fru-set'
    Assert-Equal (Test-Path -LiteralPath $progressPath) $true 'progress.json 存在'
    $prog = Get-Content -LiteralPath $progressPath -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $prog.total 2 'progress.total=2'

    # ---- 5) result.json 无 BOM（首 3 字节不得为 239,187,191）----
    Assert-Equal (((Get-Content -LiteralPath $resultPath -Encoding Byte -TotalCount 3) -join ',') -ne '239,187,191') $true 'result.json 无 BOM'

    # ---- 2) 失败一台（HDM_STUB_FAIL 命中 10.0.0.13 的调用行）----
    $env:HDM_STUB_FAIL = '10.0.0.13'
    $r = Invoke-Batch -CliArgs @('-Kind', 'fru', '-FruSet', 'ProductName=X', '-Hosts', $hosts, '-User', 'admin', '-Pass', 'pw', '-OutDir', $tmp, '-ScriptsDir', $tmp, '-Json')
    Assert-Equal $r.Code 1 '失败一台退出码 1'
    $res = Read-Result
    Assert-Equal $res.ok 1 '失败一台 ok=1'
    Assert-Equal $res.failed 1 '失败一台 failed=1'
    Assert-Equal $res.results[1].ok $false '失败一台 results[1].ok=false'
    Assert-Equal $res.results[1].reason 'exit 1' '失败一台 results[1].reason=exit 1'
    $env:HDM_STUB_FAIL = ''

    # ---- 3) 缺参：不传 -Hosts → exit 2 且输出含 Hosts ----
    $r = Invoke-Batch -CliArgs @('-Kind', 'fru', '-FruSet', 'ProductName=X', '-User', 'admin', '-Pass', 'pw', '-OutDir', $tmp, '-ScriptsDir', $tmp)
    Assert-Equal $r.Code 2 '缺 -Hosts 退出码 2'
    Assert-Equal ($r.Out -like '*Hosts*') $true '缺 -Hosts 输出含 Hosts'

    # ---- 4) BIOS 护栏：config 含非空 network 数组 → exit 2 且不启动任何子进程 ----
    $cfg = Join-Path $tmp 'bios-with-network.json'
    Set-Content -LiteralPath $cfg -Value '{"network":[{"interface":"eth1"}],"bios":{"x":1}}' -Encoding UTF8
    if (Test-Path -LiteralPath $counterPath) { Remove-Item -LiteralPath $counterPath -Force }
    $r = Invoke-Batch -CliArgs @('-Kind', 'bios', '-ConfigPath', $cfg, '-Hosts', $hosts, '-User', 'admin', '-Pass', 'pw', '-OutDir', $tmp, '-ScriptsDir', $tmp)
    Assert-Equal $r.Code 2 'BIOS 护栏退出码 2'
    Assert-Equal ($r.Out -like '*network*') $true 'BIOS 护栏输出含 network'
    Assert-Equal (Test-Path -LiteralPath $counterPath) $false 'BIOS 护栏未启动任何子进程'
}
finally {
    Remove-Item Env:HDM_STUB_FAIL -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}

Write-Output 'test-batch-apply: OK'
