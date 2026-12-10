# tests/test-discover-cli.ps1
# CLI discover 桥接测试：mock 分支输出 scanned/summary，真实分支桥接组件，非法范围退出码 2。
. "$PSScriptRoot/Bat-TestHelpers.ps1"

$root = Split-Path -Parent $PSScriptRoot
$cli = Join-Path $root 'Batch-OSDeploy.ps1'

function Invoke-Cli {
    param([string[]]$Arguments)
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $cli @Arguments 2>&1 | Out-String
    return [pscustomobject]@{ Code = $LASTEXITCODE; Output = $out }
}

$mock = Invoke-Cli -Arguments @('discover', '-Mock', '-User', 'admin', '-Json')
Assert-Equal $mock.Code 0 $mock.Output
$mockJson = $mock.Output.Substring($mock.Output.IndexOf('{')) | ConvertFrom-Json
Assert-Equal @($mockJson.candidates).Count 2 'mock 候选数'
Assert-Equal @($mockJson.scanned).Count 2 'mock 扫描明细数'
Assert-Equal $mockJson.summary.candidates 2 'mock summary'

$real = Invoke-Cli -Arguments @('discover', '-User', 'admin', '-Subnets', '127.0.0.1/32', '-Ports', '1', '-TimeoutSec', '3', '-Json')
Assert-Equal $real.Code 1 $real.Output
$realJson = $real.Output.Substring($real.Output.IndexOf('{')) | ConvertFrom-Json
Assert-Equal $realJson.command 'discover' 'command 字段'
Assert-Equal @($realJson.scanned).Count 1 '应记录 1 个扫描目标'
Assert-Equal $realJson.summary.targets 1 'summary.targets'

$env:AOTO_GUI_SECRET = 'S3cret-不该出现'
$bad = Invoke-Cli -Arguments @('discover', '-User', 'admin', '-Subnets', '10.0.0.0/16', '-Json')
Assert-Equal $bad.Code 2 '非法范围应退出 2'
Assert-True ($bad.Output -notmatch 'S3cret-不该出现') '错误输出不得包含口令'
