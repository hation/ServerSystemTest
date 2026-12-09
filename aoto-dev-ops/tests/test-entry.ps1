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

Write-Output 'test-entry: PASS'
