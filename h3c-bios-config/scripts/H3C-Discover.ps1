# scripts/H3C-Discover.ps1
# 机器可读的 BMC 自动发现入口（GUI 调用）：只做参数解析与 JSON/退出码契约，扫描逻辑复用 H3C-Redfish-Lib.ps1。
#
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/H3C-Discover.ps1 `
#       [-User <string>] [-Pass <string>] [-Json] [-OutDir <string>] `
#       [-TimeoutSec <int=15>] [-ScanRanges <cidr[]>] [-Yes]
#   -ScanRanges 可用逗号分隔多个 CIDR（如 '192.168.1.0/24,10.0.0.0/24'）；
#   省略时由 lib 枚举本机网段。
#
# 输出（-Json，stdout）：
#   { success; action="Discover"; count; candidates[]; selected; error }
#   - 候选字段固定为：base、ip、port、scheme、user、vendor、product、serial、authRequired、source（绝不含密码）；
#   - selected 仅 count -eq 1 时非空，结构与候选相同；
#   - error 只在未发现（或内部异常）时给出排查提示。
# -OutDir：同时写 <OutDir>\result.json（UTF-8 with BOM，内容与 stdout JSON 同构，供 GUI 解析）。
# 退出码：0 至少 1 个候选；2 未发现；1 参数/内部错误。
# 非交互：不做任何 Read-Host，不会挂起；-Yes 仅为与既有入口脚本的参数风格保持一致。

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
. "$PSScriptRoot\H3C-Redfish-Lib.ps1"

# 候选 → 契约字段（顺序固定；user 用入参填充，不含任何密码）
function ConvertTo-DiscoverCandidate {
    param($Candidate, [string]$UserName)
    return [ordered]@{
        base         = [string]$Candidate.Base
        ip           = [string]$Candidate.Ip
        port         = [int]$Candidate.Port
        scheme       = [string]$Candidate.Scheme
        user         = $UserName
        vendor       = [string]$Candidate.Vendor
        product      = [string]$Candidate.Product
        serial       = [string]$Candidate.Serial
        authRequired = [bool]$Candidate.AuthRequired
        source       = [string]$Candidate.Source
    }
}

# 结果落盘：-OutDir 时写 <OutDir>\result.json（UTF-8 BOM，与 stdout JSON 同构）
function Write-DiscoverResultFile {
    param([string]$Dir, [string]$Payload)
    if ([string]::IsNullOrWhiteSpace($Dir)) { return }
    if (-not (Test-Path -LiteralPath $Dir)) {
        [void](New-Item -ItemType Directory -Path $Dir -Force)
    }
    $file = Join-Path $Dir 'result.json'
    [IO.File]::WriteAllText($file, $Payload, (New-Object System.Text.UTF8Encoding($true)))
}

try {
    # 1) 参数校验：-ScanRanges 支持逗号分隔的 CIDR 列表（-File 传参下整串只是一个元素），
    #    按逗号拆分 + 去空白后逐个校验；非法直接走 exit 1（不进入扫描）
    $subnets = @()
    if ($null -ne $ScanRanges) {
        foreach ($item in @($ScanRanges)) {
            foreach ($piece in ([string]$item).Split(',')) {
                $cidrText = $piece.Trim()
                if ([string]::IsNullOrWhiteSpace($cidrText)) { continue }
                if ($null -eq (ConvertFrom-HdmCidr $cidrText)) {
                    throw ("参数 -ScanRanges 非法：'{0}'（应为 IPv4 CIDR，如 192.168.1.0/24，多个用逗号分隔）" -f $cidrText)
                }
                $subnets += $cidrText
            }
        }
        if ($subnets.Count -eq 0) {
            throw "参数 -ScanRanges 为空（只含空白或逗号）；省略该参数表示扫描本机网段"
        }
    }
    # 未传 -ScanRanges → $null（由 lib 枚举本机网段）
    $scanSubnets = if ($subnets.Count -gt 0) { $subnets } else { $null }

    # 2) 扫描候选 + 扫描明细（历史 → 邻近 → 常用默认 → 指定/本机网段），全程非交互
    $scan = Find-HdmScan -Subnets $scanSubnets -TimeoutSec $TimeoutSec -User $User -Pass $Pass
    $found = @($scan.Candidates)

    # 3) 映射为冻结契约字段
    $candidates = New-Object System.Collections.ArrayList
    foreach ($c in $found) {
        [void]$candidates.Add((ConvertTo-DiscoverCandidate -Candidate $c -UserName $User))
    }
    $candidateArray = $candidates.ToArray()

    # 每个 IP 取一条最佳扫描状态：优先 found，其次 443，再其次首个（供 GUI 展示全部扫描过的 IP）
    $byIp = [ordered]@{}
    foreach ($d in @($scan.ScanDetails)) {
        $ip = [string]$d.Ip
        if ([string]::IsNullOrWhiteSpace($ip)) { continue }
        $cur = $null
        if ($byIp.Contains($ip)) { $cur = $byIp[$ip] }
        $replace = $false
        if ($null -eq $cur) { $replace = $true }
        elseif ($d.Found -and -not $cur.Found) { $replace = $true }
        elseif (([bool]$d.Found -eq [bool]$cur.Found) -and [int]$d.Port -eq 443 -and [int]$cur.Port -ne 443) { $replace = $true }
        if ($replace) { $byIp[$ip] = $d }
    }
    $scanned = New-Object System.Collections.ArrayList
    foreach ($ip in $byIp.Keys) {
        $d = $byIp[$ip]
        [void]$scanned.Add([ordered]@{
            ip           = [string]$d.Ip
            port         = [int]$d.Port
            status       = [string]$d.Status
            found        = [bool]$d.Found
            authRequired = [bool]$d.AuthRequired
            vendor       = [string]$d.Vendor
            product      = [string]$d.Product
            serial       = [string]$d.Serial
            source       = [string]$d.Source
        })
    }

    $selected = $null
    if ($candidateArray.Count -eq 1) { $selected = $candidateArray[0] }
    $errorText = $null
    if ($candidateArray.Count -eq 0) {
        $errorText = '未发现 BMC：请确认已直连管理口/同网段，或改用 -Base 显式指定；已尝试历史地址、常用地址与本机网段。'
    }

    $result = [ordered]@{
        success    = ($candidateArray.Count -gt 0)
        action     = 'Discover'
        count      = $candidateArray.Count
        candidates = $candidateArray
        scanned    = @($scanned.ToArray())
        selected   = $selected
        error      = $errorText
    }
    $payload = $result | ConvertTo-Json -Depth 6
    Write-DiscoverResultFile -Dir $OutDir -Payload $payload

    if ($Json) {
        Write-Output $payload
    } else {
        Write-Output ("BMC 发现完成：共 {0} 台候选" -f $candidateArray.Count)
        foreach ($c in $candidateArray) {
            Write-Output ("  - {0}（厂商 {1}，型号 {2}，来源 {3}，需鉴权 {4}）" -f $c.base, $c.vendor, $c.product, $c.source, $c.authRequired)
        }
        if ($null -ne $selected) { Write-Output ("唯一候选：{0}" -f $selected.base) }
        if ($null -ne $errorText) { Write-Output $errorText }
    }

    # 4) 退出码：有候选 0；未发现 2（error 已带排查提示）
    if ($candidateArray.Count -eq 0) { exit 2 }
    exit 0
} catch {
    # 参数/内部异常统一走 exit 1；错误信息不含任何凭据
    $result = [ordered]@{
        success    = $false
        action     = 'Discover'
        count      = 0
        candidates = @()
        selected   = $null
        error      = $_.Exception.Message
    }
    $payload = $result | ConvertTo-Json -Depth 6
    try { Write-DiscoverResultFile -Dir $OutDir -Payload $payload } catch { }
    if ($Json) {
        Write-Output $payload
    } else {
        Write-Output ("BMC 发现失败：{0}" -f $_.Exception.Message)
    }
    exit 1
}
