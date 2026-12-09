# tests/test-entry.ps1
# 入口分发与公共库的基础契约测试。
. "$PSScriptRoot/Bat-TestHelpers.ps1"
. "$PSScriptRoot/../scripts/Bat-Common.ps1"

$root = Split-Path -Parent $PSScriptRoot
$entry = Join-Path $root 'Batch-OSDeploy.ps1'

$out = & powershell -NoProfile -ExecutionPolicy Bypass -File $entry -Command help 2>&1 | Out-String
Assert-True ($out -match 'discover') 'help 应列出 discover'
Assert-True ($out -match 'install') 'help 应列出 install'
Assert-True ($out -match 'prepare') 'help 应列出 prepare'
Assert-True ($out -match 'bmc-account') 'help 应列出 bmc-account'

$bad = & powershell -NoProfile -ExecutionPolicy Bypass -File $entry -Command nope 2>&1 | Out-String
Assert-True ($bad -match '未知命令|Unknown') '未知命令应报错'

Assert-True ((Get-BatVersion) -match '^\d+\.\d+\.\d+$') 'VERSION 必须是 x.y.z'

# 缺公共库必须 fail-fast：把入口复制到无 scripts/ 的临时目录运行 help，退出码必须非 0
$tmp = Join-Path $env:TEMP ('bat-entry-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
try {
    $loneEntry = Join-Path $tmp 'Batch-OSDeploy.ps1'
    Copy-Item -LiteralPath $entry -Destination $loneEntry
    $noLib = & powershell -NoProfile -ExecutionPolicy Bypass -File $loneEntry -Command help 2>&1 | Out-String
    Assert-True ($LASTEXITCODE -ne 0) '缺公共库时 -Command help 必须非 0 退出'
    Assert-True ($noLib -match '缺少脚本库') '缺公共库应输出明确错误'
} finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Output 'test-entry: PASS'
