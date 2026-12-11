# scripts/H3C-Discover.ps1
# 机器可读的 BMC 自动发现入口（GUI 调用）——兼容薄包装。
# 只做参数兼容映射与退出码透传；发现逻辑已下沉到共享统一入口
# scripts/discovery/Invoke-HdmDiscovery.ps1（契约见 scripts/discovery/HdmDiscovery.contract.md）。
#
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/H3C-Discover.ps1 `
#       [-User <string>] [-Pass <string>] [-Json] [-OutDir <string>] `
#       [-TimeoutSec <int=15>] [-ScanRanges <cidr[]>] [-Yes]
#   -ScanRanges 可用逗号分隔多个 CIDR（如 '192.168.1.0/24,10.0.0.0/24'）；省略时由统一入口枚举本机网段。
#
# 参数兼容映射：
#   -ScanRanges          → 统一入口 -Ranges
#   -User / -TimeoutSec  → 统一入口同名参数透传
#   -OutDir              → 统一入口 -OutDir（由入口写 <OutDir>\result.json，UTF-8 无 BOM）
#   -Pass                → 调用前临时写入环境变量 AOTO_GUI_SECRET、调用后在 finally 还原/清除（绝不向共享层传明文口令）
#   -Yes                 → 仅保留以兼容既有调用风格，无副作用
#
# 输出：-Json 时 stdout 为统一契约 JSON；否则为人读文本。
#   契约字段：command、ranges、candidates[]（ip/port/brand/base/source/authRequired/scheme/user/product/serial/vendor）、
#   scanned[]（target/ip/port/state/brand/reason）、summary（hosts/targets/open/candidates/elapsedSec）——绝不含口令。
#
# 退出码（与统一入口一致）：0 = 有候选；1 = 零候选；2 = 参数错误或库/入口缺失。
# 非交互：不做任何 Read-Host，不会挂起。

[CmdletBinding()]
param(
    [string]$User = 'admin',
    [string]$Pass,
    [switch]$Json,
    [string]$OutDir,
    [int]$TimeoutSec = 15,
    [string[]]$ScanRanges,
    [switch]$Yes
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8

# 定位共享统一入口（与其它 h3c 脚本一致：以 $PSScriptRoot 相对定位）。
$entry = Join-Path $PSScriptRoot 'discovery\Invoke-HdmDiscovery.ps1'
if (-not (Test-Path -LiteralPath $entry -PathType Leaf)) {
    # 此处在 try 之外、$ErrorActionPreference 仍为 Stop，故显式 -ErrorAction Continue 以保证 exit 2 可达（否则 Write-Error 终止，退出码会变成 1）。
    Write-Error ("未找到统一发现入口：{0}（请先运行 Sync-Shared.ps1 物化 scripts/discovery/）" -f $entry) -ErrorAction Continue
    exit 2
}

# 参数兼容映射：仅组装显式提供项；未提供 -ScanRanges 时交给入口按本机网段默认行为处理。
$entryArgs = @{
    User       = $User
    TimeoutSec = $TimeoutSec
    # h3c 的 Redfish 库与 brands/ 物化在 scripts/（即本脚本同级 $PSScriptRoot），
    # 与入口默认的 <入口目录>\..\..\vendor 不一致，故显式指定 -LibDir。
    LibDir     = $PSScriptRoot
}
if ($null -ne $ScanRanges) { $entryArgs['Ranges'] = @($ScanRanges) }
if ($Json) { $entryArgs['Json'] = $true }
if (-not [string]::IsNullOrWhiteSpace($OutDir)) { $entryArgs['OutDir'] = $OutDir }
# -Yes 仅为兼容保留，无副作用，不向入口传递。

# h3c 工具依赖会话缓存里的「历史」BMC；统一入口默认（-SessionCachePath 为空）会禁用缓存，
# 故此处解析出 h3c 库的默认/环境变量缓存路径并显式传给入口，保持既有发现语义。
$libPath = Join-Path $PSScriptRoot 'H3C-Redfish-Lib.ps1'
if (Test-Path -LiteralPath $libPath -PathType Leaf) {
    . $libPath
    $entryArgs['SessionCachePath'] = Get-HdmSessionCachePath
}

# 口令经环境变量临时传递：仅在显式提供 -Pass 时注入，调用后在 finally 还原/清除；不向共享层传明文口令。
$hadSecret = $null -ne (Get-Item 'env:AOTO_GUI_SECRET' -ErrorAction SilentlyContinue)
$prevSecret = if ($hadSecret) { [string]$env:AOTO_GUI_SECRET } else { $null }
$injectSecret = $PSBoundParameters.ContainsKey('Pass')
if ($injectSecret) { $env:AOTO_GUI_SECRET = [string]$Pass }

$prevEap = $ErrorActionPreference
$code = 2
try {
    # 统一入口依赖 "Write-Error + exit N" 的非终止语义（默认 Continue）；此处不得用 Stop，否则其 exit 2 分支无法到达。
    $ErrorActionPreference = 'Continue'
    & $entry @entryArgs
    $code = $LASTEXITCODE
    if ($null -eq $code) { $code = 2 }
} finally {
    $ErrorActionPreference = $prevEap
    if ($injectSecret) {
        if ($hadSecret) { $env:AOTO_GUI_SECRET = $prevSecret }
        else { Remove-Item 'env:AOTO_GUI_SECRET' -ErrorAction SilentlyContinue }
    }
}
exit $code
