# Batch-OSDeploy.ps1
# 单入口：只做参数解析与分发，函数体放在 scripts/。
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Command,
    [Parameter(ValueFromRemainingArguments = $true)]$Rest
)

$root = Split-Path -Parent $PSCommandPath
$common = Join-Path $root 'scripts/Bat-Common.ps1'
if (-not (Test-Path -LiteralPath $common -PathType Leaf)) {
    [Console]::Error.WriteLine("缺少脚本库：$common")
    exit 1
}
. $common
Import-BatCommon -Root $root

$validCommands = @('help', 'discover', 'prepare', 'install', 'status', 'retry', 'cleanup', 'bmc-account')
if ($validCommands -notcontains $Command) {
    Write-BatLog "未知命令：$Command（Unknown command: $Command）" 'ERROR'
    Write-BatLog '可用命令：help/discover/prepare/install/status/retry/cleanup/bmc-account' 'ERROR'
    exit 2
}

switch ($Command) {
    'help' { Show-BatHelp; exit 0 }
    default { Write-BatLog "命令 $Command 尚未实现" 'ERROR'; exit 2 }
}
