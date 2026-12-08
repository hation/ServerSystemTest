# scripts/H3C-SessionCache.ps1
# HDM 登录状态（session token 缓存）管理入口（GUI 调用）：清空全部 / 按主机+用户删除条目。
# 复用 H3C-Redfish-Lib.ps1 的 Clear-HdmSessionCache / Get-HdmSessionCacheKey / Remove-HdmSessionCacheEntry。
#
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/H3C-SessionCache.ps1 `
#       -Action Clear|Remove [-Base <host>] [-User <user>] [-Json] [-OutDir <dir>]
#
# 输出（-Json，stdout）：
#   { success; action="SessionCache"; removed=<bool>; error }
#   - Clear：清空全部缓存，removed=true（缓存文件不存在也 true）；
#   - Remove：按主机+用户删除对应条目，removed=true（条目不存在也 true）；
#   - -Base 无 scheme（不含 ://）时自动补 https://（与 GUI 地址栏默认一致）。
# -OutDir：同时写 <OutDir>\result.json（UTF-8 BOM，与 stdout JSON 同构，供 GUI 解析）。
# 退出码：0 成功；1 参数错误/内部异常。
# 非交互：无 Read-Host，不会挂起；-Json 时 stdout 仅 JSON。

[CmdletBinding()]
param(
    [string]$Action,
    [string]$Base,
    [string]$User,
    [switch]$Json,
    [string]$OutDir
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
# lib 顶层 $script:Base 与脚本 param $Base 同名，dot-source 前先保存后恢复
$paramBase = $Base
. "$PSScriptRoot\H3C-Redfish-Lib.ps1"
$Base = $paramBase

# 结果 JSON：stdout（-Json 时）与 <OutDir>\result.json（UTF-8 BOM）同构
function Write-SessionCacheResult {
    param(
        [bool]$Success,
        [bool]$Removed,
        [string]$ErrorText = ''
    )
    $payload = [ordered]@{
        success = [bool]$Success
        action  = 'SessionCache'
        removed = [bool]$Removed
        error   = [string]$ErrorText
    } | ConvertTo-Json -Compress
    if ($Json) { Write-Output $payload }
    if (-not [string]::IsNullOrWhiteSpace($OutDir)) {
        if (-not (Test-Path -LiteralPath $OutDir)) {
            [void](New-Item -ItemType Directory -Path $OutDir -Force)
        }
        [IO.File]::WriteAllText((Join-Path $OutDir 'result.json'), $payload, (New-Object System.Text.UTF8Encoding($true)))
    }
}

try {
    # 1) 参数校验：脚本内校验（非法值/缺省同样走统一 exit 1 + result.json，避免绑定期错误无法落盘）
    if ($Action -notin @('Clear', 'Remove')) {
        throw ("无效的 -Action：'{0}'（可用值：Clear、Remove）" -f $Action)
    }
    if ($Action -eq 'Remove' -and ([string]::IsNullOrWhiteSpace($Base) -or [string]::IsNullOrWhiteSpace($User))) {
        throw 'Remove 需要 -Base 与 -User 参数'
    }

    # 2) 执行：Clear 清空全部；Remove 按主机+用户删条目（-Base 无 scheme 时补 https://，
    #    避免 Get-HdmSessionCacheKey 的 [Uri] 解析失败导致假成功）
    if ($Action -eq 'Clear') {
        Clear-HdmSessionCache
    } else {
        $normalizedBase = [string]$Base
        if ($normalizedBase -notmatch '://') { $normalizedBase = 'https://' + $normalizedBase }
        $key = Get-HdmSessionCacheKey -Base $normalizedBase -User $User
        Remove-HdmSessionCacheEntry -Key $key
    }

    # 3) 成功：Clear/Remove 均 removed=true（缓存文件或条目不存在同样视为成功）
    Write-SessionCacheResult -Success $true -Removed $true
    exit 0
} catch {
    # 参数/内部异常：先写 result.json（success=false）再 exit 1
    Write-SessionCacheResult -Success $false -Removed $false -ErrorText $_.Exception.Message
    exit 1
}
