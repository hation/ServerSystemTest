# shared/powershell/discovery/Invoke-HdmDiscovery.ps1
# HDM/BMC 统一发现入口（唯一契约实现）：加载 Redfish 库 → 规范化扫描范围 → 调用 Find-HdmScan → 输出稳定 JSON 契约。
# 口令只从环境变量读取（默认 AOTO_GUI_SECRET），不接受命令行明文口令。
# 物化到各工具本地路径后即可被薄包装/ GUI 复用；契约见同目录 HdmDiscovery.contract.md。

[CmdletBinding()]
param(
    [string[]]$Ranges = @(),
    [int[]]$Ports = @(443, 80),
    [int]$TimeoutSec = 0,
    [string]$User = '',
    [string]$PassEnv = 'AOTO_GUI_SECRET',
    [string[]]$Brands = @(),
    [string]$SessionCachePath = '',
    [switch]$Json,
    [scriptblock]$ProbeScript,
    [string]$LibDir = '',
    [string]$OutDir = ''
)

$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

# 加载 vendor 库（其末尾会 dot-source H3C-Brand-Lib.ps1，品牌目录正好指向库同级 brands）。
# 未显式指定 -LibDir 时取 <入口目录>\..\..\vendor；物化后各工具 vendor 相对位置不变，因此入口可零参定位。
if ([string]::IsNullOrWhiteSpace($LibDir)) {
    $LibDir = Join-Path $PSScriptRoot '..\..\vendor'
}
$libPath = Join-Path $LibDir 'H3C-Redfish-Lib.ps1'
if (-not (Test-Path -LiteralPath $libPath -PathType Leaf)) {
    Write-Error ("未找到 Redfish 库：{0}" -f $libPath)
    exit 2
}
. $libPath

# 范围规范化：按逗号/分号/空白拆分；裸 IPv4 补 /32；非法/超限立即 exit 2（不回退本机网段）。
function Resolve-HdmDiscoveryRanges {
    param([string[]]$Raw)

    $result = New-Object System.Collections.ArrayList
    $seen = @{}
    foreach ($item in @($Raw)) {
        if ($null -eq $item) { continue }
        foreach ($part in @(([string]$item) -split '[,;\s]+')) {
            $token = $part.Trim()
            if ([string]::IsNullOrWhiteSpace($token)) { continue }

            $cidrText = $token
            if ($token -notmatch '/' -and (Test-HdmIPv4 $token)) {
                $cidrText = "$token/32"
            }
            $cidr = ConvertFrom-HdmCidr $cidrText
            if ($null -eq $cidr) {
                Write-Error ("非法扫描范围：{0}" -f $token)
                exit 2
            }
            $normalized = "$($cidr.Address)/$($cidr.Prefix)"
            $range = Get-HdmCidrHostRange -Address $cidr.Address -Prefix $cidr.Prefix
            if ($range.Count -gt 1024) {
                Write-Error ("扫描网段过大：{0} 含 {1} 个地址（单段上限 1024）。请缩小到 /22 或更小，例如 /24、/28、/32。" -f $normalized, $range.Count)
                exit 2
            }
            if ($seen.ContainsKey($normalized)) { continue }
            $seen[$normalized] = $true
            [void]$result.Add($normalized)
        }
    }
    return $result.ToArray()
}

$normalizedRanges = @(Resolve-HdmDiscoveryRanges -Raw $Ranges)
$hasExplicitRanges = ($normalizedRanges.Count -gt 0)

# 超时：显式 -TimeoutSec>0 优先；否则显式范围用 90 秒，自动网段沿用库默认 15 秒。
$effectiveTimeout = 15
if ($TimeoutSec -gt 0) {
    $effectiveTimeout = $TimeoutSec
} elseif ($hasExplicitRanges) {
    $effectiveTimeout = 90
}

# 口令：仅从环境变量读取；缺失/为空 = 端口探测模式（不认证、不报错）。
$pass = if ($PassEnv -and (Test-Path "env:$PassEnv")) { [string](Get-Item "env:$PassEnv").Value } else { '' }

# 会话缓存：未显式指定时用一次性临时路径并禁用缓存读写，避免跨工具污染。
if ([string]::IsNullOrWhiteSpace($SessionCachePath)) {
    $SessionCachePath = Join-Path $env:TEMP ("aoto-hdm-discovery-nocache-{0}.json" -f $PID)
    $env:H3C_NO_SESSION_CACHE = '1'
}

# 调用扫描：显式范围时传 -Subnets 并清空常用地址；未传范围时保持库默认本机网段行为。
$scanArgs = @{
    Ports            = $Ports
    TimeoutSec       = $effectiveTimeout
    User             = $User
    Pass             = $pass
    SessionCachePath = $SessionCachePath
}
if ($hasExplicitRanges) {
    $scanArgs['Subnets'] = $normalizedRanges
    $scanArgs['CommonTargets'] = @()
}
if ($null -ne $ProbeScript) { $scanArgs['ProbeScript'] = $ProbeScript }

$scan = Find-HdmScan @scanArgs
if ($null -eq $scan) {
    $scan = [pscustomobject]@{ Candidates = @(); ScanDetails = @() }
}
$allCandidates = @($scan.Candidates | Where-Object { $null -ne $_ })
$scanDetails = @($scan.ScanDetails | Where-Object { $null -ne $_ })

# 候选索引：按 ip:port，供 scanned 行补齐品牌/识别被品牌过滤的候选。
$candidateIndex = @{}
foreach ($c in $allCandidates) {
    $key = ("{0}:{1}" -f $c.Ip, $c.Port).ToLowerInvariant()
    if (-not $candidateIndex.ContainsKey($key)) { $candidateIndex[$key] = $c }
}

# 品牌过滤：仅 -Brands 非空时启用，大小写不敏感包含匹配；被过滤候选的 scanned 行标记 filtered。
$filteredKeys = @{}
$keptCandidates = $allCandidates
if (@($Brands).Count -gt 0) {
    $kept = New-Object System.Collections.ArrayList
    foreach ($c in $allCandidates) {
        $matched = $false
        foreach ($b in @($Brands)) {
            if ([string]::IsNullOrWhiteSpace($b)) { continue }
            if ([string]$c.Vendor -like "*$b*") { $matched = $true; break }
        }
        if ($matched) {
            [void]$kept.Add($c)
        } else {
            $key = ("{0}:{1}" -f $c.Ip, $c.Port).ToLowerInvariant()
            $filteredKeys[$key] = $true
        }
    }
    $keptCandidates = @($kept.ToArray())
}

# scanned 映射：每个 ip:port 一行，state 枚举 open/closed/filtered/error。
$scanned = New-Object System.Collections.ArrayList
foreach ($d in $scanDetails) {
    $key = ("{0}:{1}" -f $d.Ip, $d.Port).ToLowerInvariant()
    $candidate = $null
    if ($candidateIndex.ContainsKey($key)) { $candidate = $candidateIndex[$key] }

    $state = 'error'
    $reason = ''
    $brand = ''
    if ($d.Found) {
        $state = 'open'
        $brand = [string]$d.Vendor
    } else {
        switch ([string]$d.Status) {
            '未响应' { $state = 'closed'; $reason = '未响应' }
            '未扫描（超时）' { $state = 'error'; $reason = [string]$d.Status }
            '端口开放，非 BMC 或认证失败' { $state = 'open'; $reason = [string]$d.Status }
            default { $state = 'error'; $reason = [string]$d.Status }
        }
        if ($null -ne $candidate) { $brand = [string]$candidate.Vendor }
    }
    if ($filteredKeys.ContainsKey($key)) {
        $state = 'filtered'
        $reason = '品牌不匹配'
        if ($null -ne $candidate) { $brand = [string]$candidate.Vendor }
    }

    [void]$scanned.Add([pscustomobject]@{
        target = ("{0}:{1}" -f $d.Ip, $d.Port)
        ip     = [string]$d.Ip
        port   = [int]$d.Port
        state  = $state
        brand  = $brand
        reason = $reason
    })
}
$scannedArr = @($scanned.ToArray())

# summary：hosts 为去重 IP 数（无 scanned 时用候选 IP 数），targets 为 ip:port 探测数。
$hosts = 0
if ($scannedArr.Count -gt 0) {
    $hosts = @($scannedArr | ForEach-Object { [string]$_.ip } | Sort-Object -Unique).Count
} elseif (@($keptCandidates).Count -gt 0) {
    $hosts = @($keptCandidates | ForEach-Object { [string]$_.Ip } | Sort-Object -Unique).Count
}
$targets = $scannedArr.Count
$openCount = @($scannedArr | Where-Object { $_.state -eq 'open' }).Count
$candidateCount = @($keptCandidates).Count
$elapsedSec = [Math]::Round($stopwatch.Elapsed.TotalSeconds, 1)

# 候选字段取超集：基准字段 ip/port/brand/base/source/authRequired + scheme/user/product/serial/vendor。
$result = [ordered]@{
    command    = 'discover'
    ranges     = @($normalizedRanges)
    candidates = @($keptCandidates | ForEach-Object {
        [pscustomobject]@{
            ip           = [string]$_.Ip
            port         = [int]$_.Port
            brand        = [string]$_.Vendor
            base         = [string]$_.Base
            source       = [string]$_.Source
            authRequired = [bool]$_.AuthRequired
            scheme       = [string]$_.Scheme
            user         = [string]$User
            product      = [string]$_.Product
            serial       = [string]$_.Serial
            vendor       = [string]$_.Vendor
        }
    })
    scanned    = @($scannedArr)
    summary    = [ordered]@{
        hosts      = $hosts
        targets    = $targets
        open       = $openCount
        candidates = $candidateCount
        elapsedSec = $elapsedSec
    }
}

# JSON 文本：-Json 输出与 -OutDir 落盘共用同一份（同构）。
$jsonText = $null
if ($Json -or -not [string]::IsNullOrWhiteSpace($OutDir)) {
    $jsonText = $result | ConvertTo-Json -Depth 6
}

# -OutDir：非空时把与 stdout 同构的 JSON 以 UTF-8 无 BOM 写入 <OutDir>\result.json（供 GUI 解析）。
if (-not [string]::IsNullOrWhiteSpace($OutDir)) {
    try {
        if (-not (Test-Path -LiteralPath $OutDir)) {
            New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
        }
        $resultPath = Join-Path $OutDir 'result.json'
        [System.IO.File]::WriteAllText($resultPath, $jsonText, (New-Object System.Text.UTF8Encoding($false)))
    } catch {
        Write-Error ("无法写入结果文件：{0}" -f $_.Exception.Message)
        exit 2
    }
}

if ($Json) {
    Write-Output $jsonText
} else {
    if ($candidateCount -gt 0) {
        Write-Output '发现候选：'
        foreach ($c in @($keptCandidates)) {
            $authText = if ($c.AuthRequired) { '需登录' } else { '免登录' }
            Write-Output ("  {0}:{1}  {2}  {3}  {4}" -f $c.Ip, $c.Port, $c.Vendor, $c.Source, $authText)
        }
    } else {
        Write-Output '未发现 BMC 候选。'
    }
    Write-Output ("扫描目标 {0} 个（{1} 个 IP），端口开放 {2} 个，耗时 {3} 秒。" -f $targets, $hosts, $openCount, $elapsedSec)
}

if ($candidateCount -gt 0) { exit 0 }
exit 1
