# scripts/H3C-Redfish-Lib.ps1
# HDM Redfish 公共库：连接与 HTTP 请求层（PowerShell 5.1 + curl.exe）
# 加载方式：被脚本 dot-source（. "$PSScriptRoot\H3C-Redfish-Lib.ps1"）
#
# 提供函数：
#   Connect-HDM [-Base <string>] -User <string> -Pass <string>（-Base 为空时自动发现 BMC）
#   Invoke-Rf -Method <string> -Path <string> [-Json <string>]
#   Get-Rf -Path <string> / Patch-Rf -Path -Json / Post-Rf -Path [-Json]
#   Get-BiosRegistry / Get-AllowedValues -Name / Test-ValueAllowed -Name -Value / Get-ReferenceAllowed -Name
#   Read-YesNo [-Prompt]
#   Get-Manifest -Path / New-BiosPlan -Manifest -Current -Settings -Allowed
#   Get-AccountList / Disable-PasswordComplexity / Ensure-Account -Username -Password [-RoleId]
#   Invoke-CurlWebRaw -Method -Path [-Json] [-Form] [-Anonymous] [-NoCsrf]（HDM Web 会话 HTTP）
#   Connect-HdmWeb -Base -User -Pass / Disconnect-HdmWeb
#   Get-BmcVendor（只读探测设备品牌）
#   Connect-FruSession -Base -User -Pass / Invoke-FruApi -Method -Path [-Json]
#   Get-FruFieldValue / Get-FruInfo [-DeviceId] / Select-FruDevice / New-FruPayload / Set-FruInfo
#   （BMC 发现）Get-HdmDiscoverySubnets / Get-HdmScanTargets / Find-HdmCandidates / Resolve-HdmEndpoint
#   （会话缓存）Get-HdmSessionCachePath / Get-HdmSessionCache / Set-HdmSessionCacheEntry / Get-HdmSessionCacheKey
#   （可选）IPMI FRU 通道随 H3C-IpmiFru.ps1 一起加载；该文件缺失时 $script:HdmIpmiAvailable=$false（仅 Redfish 可用）
#   （内部）Initialize-H3CBlowfish / Get-JsonPropertyValue / Get-TextPreview
#
# 约束：HTTP 一律 curl.exe，参数固定 -sk --http1.1 --noproxy *，
#       超时 connect 10 / max 30；响应 >=400 时 throw（含响应体）。

$script:Base = $null
$script:BaseUser = $null
$script:BasePass = $null
$script:Token = $null
$script:AuthMode = $null
$script:BiosRegistryCache = $null
$script:BiosRegistryAttempted = $null
# 统一资源解析结果（Task 5）：Connect-HDM 认证成功后由 Resolve-RfResources 写入。
$script:RfRes = $null

# 内部：执行一次 curl，返回 { Status; Body; Headers }，不 throw。
# Status = -1 表示连接失败（Body 为 curl 错误信息）。
function Invoke-CurlRaw {
    param(
        [Parameter(Mandatory = $true)][string]$Method,
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$Json = '',
        [string]$BasicCred = '',
        [string[]]$Headers = @()
    )
    $url = $script:Base + $Path
    $tmpBody = [IO.Path]::GetTempFileName()
    $tmpHdr = [IO.Path]::GetTempFileName()
    $tmpErr = [IO.Path]::GetTempFileName()
    $tmpIn = $null
    $tmpReqHdr = $null
    try {
        $curlArgs = @('-sk', '--http1.1', '--noproxy', '*',
                      '--connect-timeout', '10', '--max-time', '30',
                      '-X', $Method, '-o', $tmpBody, '-D', $tmpHdr, '-w', '%{http_code}',
                      '--stderr', $tmpErr)
        if ($Json) {
            # JSON 写临时文件用 --data-binary @file 传入，规避 PS5.1 原生参数引号问题
            $tmpIn = [IO.Path]::GetTempFileName()
            [IO.File]::WriteAllText($tmpIn, $Json, (New-Object System.Text.UTF8Encoding($false)))
            $curlArgs += @('-H', 'Content-Type: application/json', '--data-binary', "@$tmpIn")
        }
        if ($Headers -and @($Headers).Count -gt 0) {
            # 额外请求头同样写入临时文件，用 curl 的 --header @file 传入：
            # PS5.1 把原生参数交给 curl.exe 时会吞掉内嵌双引号（如 If-Match: W/"..." → W/...），导致 412。
            $tmpReqHdr = [IO.Path]::GetTempFileName()
            [IO.File]::WriteAllText($tmpReqHdr, ((@($Headers) -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
            $curlArgs += @('--header', "@$tmpReqHdr")
        }
        if ($script:Token) {
            $curlArgs += @('-H', "X-Auth-Token: $script:Token")
        } elseif ($BasicCred) {
            $curlArgs += @('-H', "Authorization: Basic $BasicCred")
        } elseif ($script:AuthMode -eq 'Basic' -and $script:BaseUser) {
            $b64 = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("$($script:BaseUser):$($script:BasePass)"))
            $curlArgs += @('-H', "Authorization: Basic $b64")
        }
        $curlArgs += $url
        $statusText = (& curl.exe @curlArgs) 2>$null
        if ($LASTEXITCODE -ne 0) {
            $errMsg = if (Test-Path $tmpErr) { [IO.File]::ReadAllText($tmpErr) } else { "curl 退出码 $LASTEXITCODE" }
            return [pscustomobject]@{ Status = -1; Body = $errMsg.Trim(); Headers = '' }
        }
        $status = [int](([string]($statusText -join '')).Trim())
        $body = if (Test-Path $tmpBody) { [IO.File]::ReadAllText($tmpBody, [Text.Encoding]::UTF8) } else { '' }
        $headers = if (Test-Path $tmpHdr) { [IO.File]::ReadAllText($tmpHdr, [Text.Encoding]::UTF8) } else { '' }
        return [pscustomobject]@{ Status = $status; Body = $body; Headers = $headers }
    } finally {
        Remove-Item -Force $tmpBody, $tmpHdr, $tmpErr -ErrorAction SilentlyContinue
        if ($tmpIn) { Remove-Item -Force $tmpIn -ErrorAction SilentlyContinue }
        if ($tmpReqHdr) { Remove-Item -Force $tmpReqHdr -ErrorAction SilentlyContinue }
    }
}

# ===== 会话缓存存储层 =====
# 缓存文件结构：{ "version": 1, "entries": { "<host[:port]>|<user>": { ... } } }
# Token 使用 Windows DPAPI（CurrentUser 作用域）加密，磁盘不落明文；
# 条目上限 20，按 lastOkUtc 升序淘汰最旧；写文件采用同目录临时文件 + Move-Item -Force 原子替换。

# 解析缓存文件路径：显式 -Path > 环境变量 H3C_SESSION_CACHE > %LOCALAPPDATA%\h3c-bios-config\sessions.json
function Get-HdmSessionCachePath {
    param([string]$Path = '')
    if (-not [string]::IsNullOrWhiteSpace($Path)) {
        return [IO.Path]::GetFullPath($Path)
    }
    if (-not [string]::IsNullOrWhiteSpace($env:H3C_SESSION_CACHE)) {
        return [IO.Path]::GetFullPath($env:H3C_SESSION_CACHE)
    }
    if (-not [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
        return [IO.Path]::Combine($env:LOCALAPPDATA, 'h3c-bios-config', 'sessions.json')
    }
    return [IO.Path]::Combine($env:TEMP, 'h3c-bios-config-sessions.json')
}

# 读取缓存：文件缺失/内容损坏都按空表处理；损坏文件改名为 <文件名>.corrupt-<yyyyMMddHHmmss> 后重建。
function Get-HdmSessionCache {
    param([string]$Path = '')
    $file = Get-HdmSessionCachePath -Path $Path
    $empty = { [pscustomobject]@{ Version = 1; Entries = @{} } }
    if (-not (Test-Path -LiteralPath $file)) { return (& $empty) }

    $content = $null
    try {
        $content = [IO.File]::ReadAllText($file, [Text.Encoding]::UTF8)
    } catch {
        return (& $empty)
    }
    if ([string]::IsNullOrWhiteSpace($content)) { return (& $empty) }

    $raw = $null
    try {
        $raw = $content | ConvertFrom-Json
    } catch {
        $raw = $null
    }
    $entriesNode = $null
    if ($null -ne $raw -and $raw -is [System.Management.Automation.PSCustomObject]) {
        $prop = $raw.PSObject.Properties['Entries']
        if ($null -ne $prop) { $entriesNode = $prop.Value }
    }
    if ($null -eq $entriesNode -or $entriesNode -isnot [System.Management.Automation.PSCustomObject]) {
        # 解析失败：改名备份，不中断业务
        try {
            $stamp = (Get-Date).ToString('yyyyMMddHHmmss')
            Move-Item -LiteralPath $file -Destination ($file + '.corrupt-' + $stamp) -Force -ErrorAction Stop
        } catch { }
        return (& $empty)
    }

    $entries = @{}
    foreach ($p in $entriesNode.PSObject.Properties) {
        $entries[$p.Name] = $p.Value
    }
    return [pscustomobject]@{ Version = 1; Entries = $entries }
}

# 写入/覆盖一条缓存条目并落盘；超过 20 条时按 lastOkUtc 升序删除最旧。
function Set-HdmSessionCacheEntry {
    param(
        [Parameter(Mandatory = $true)][string]$Key,
        [Parameter(Mandatory = $true)]$Entry,
        [string]$Path = ''
    )
    $file = Get-HdmSessionCachePath -Path $Path
    $cache = Get-HdmSessionCache -Path $file
    $cache.Entries[$Key] = $Entry

    $maxEntries = 20
    if ($cache.Entries.Count -gt $maxEntries) {
        $orderedKeys = @($cache.Entries.Keys | Sort-Object { [string]$cache.Entries[$_].lastOkUtc })
        $removeCount = $cache.Entries.Count - $maxEntries
        for ($i = 0; $i -lt $removeCount; $i++) {
            $cache.Entries.Remove($orderedKeys[$i])
        }
    }

    $dir = [IO.Path]::GetDirectoryName($file)
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
    $payload = [pscustomobject]@{ version = 1; entries = $cache.Entries } | ConvertTo-Json -Depth 6
    $tmp = [IO.Path]::GetTempFileName()
    if ([IO.Path]::GetDirectoryName($tmp) -ne $dir) {
        Remove-Item -Force $tmp -ErrorAction SilentlyContinue
        $tmp = Join-Path $dir ('.sessions.' + [guid]::NewGuid().ToString('N') + '.tmp')
    }
    [IO.File]::WriteAllText($tmp, $payload, (New-Object System.Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $file -Force
}

# 删除一条缓存条目；文件或条目不存在时直接返回。
function Remove-HdmSessionCacheEntry {
    param(
        [Parameter(Mandatory = $true)][string]$Key,
        [string]$Path = ''
    )
    $file = Get-HdmSessionCachePath -Path $Path
    if (-not (Test-Path -LiteralPath $file)) { return }
    $cache = Get-HdmSessionCache -Path $file
    if (-not $cache.Entries.ContainsKey($Key)) { return }
    $cache.Entries.Remove($Key)

    $payload = [pscustomobject]@{ version = 1; entries = $cache.Entries } | ConvertTo-Json -Depth 6
    $tmp = [IO.Path]::GetTempFileName()
    if ([IO.Path]::GetDirectoryName($tmp) -ne [IO.Path]::GetDirectoryName($file)) {
        Remove-Item -Force $tmp -ErrorAction SilentlyContinue
        $tmp = Join-Path ([IO.Path]::GetDirectoryName($file)) ('.sessions.' + [guid]::NewGuid().ToString('N') + '.tmp')
    }
    [IO.File]::WriteAllText($tmp, $payload, (New-Object System.Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $file -Force
}

# 清空缓存（保留一个空缓存文件）；文件不存在时直接返回。
function Clear-HdmSessionCache {
    param([string]$Path = '')
    $file = Get-HdmSessionCachePath -Path $Path
    if (-not (Test-Path -LiteralPath $file)) { return }

    $payload = [pscustomobject]@{ version = 1; entries = @{} } | ConvertTo-Json -Depth 6
    $tmp = [IO.Path]::GetTempFileName()
    if ([IO.Path]::GetDirectoryName($tmp) -ne [IO.Path]::GetDirectoryName($file)) {
        Remove-Item -Force $tmp -ErrorAction SilentlyContinue
        $tmp = Join-Path ([IO.Path]::GetDirectoryName($file)) ('.sessions.' + [guid]::NewGuid().ToString('N') + '.tmp')
    }
    [IO.File]::WriteAllText($tmp, $payload, (New-Object System.Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $file -Force
}

# 缓存 key：host[:port]|user；host 小写，https=443 / http=80 时省略端口。
function Get-HdmSessionCacheKey {
    param(
        [Parameter(Mandatory = $true)][string]$Base,
        [Parameter(Mandatory = $true)][string]$User
    )
    $uri = [Uri]$Base
    $hostName = $uri.Host.ToLowerInvariant()
    $port = $uri.Port
    if (($uri.Scheme -eq 'https' -and $port -eq 443) -or ($uri.Scheme -eq 'http' -and $port -eq 80)) {
        return "$hostName|$User"
    }
    return "$hostName`:$port|$User"
}

# Token → DPAPI 密文（'DPAPI:<base64>'）；空 Token 返回空串。
function ConvertTo-HdmProtectedToken {
    param([string]$Token)
    if ([string]::IsNullOrEmpty($Token)) { return '' }
    if (-not ('System.Security.Cryptography.ProtectedData' -as [type])) {
        Add-Type -AssemblyName System.Security
    }
    $bytes = [Text.Encoding]::UTF8.GetBytes($Token)
    $protected = [Security.Cryptography.ProtectedData]::Protect($bytes, $null, [Security.Cryptography.DataProtectionScope]::CurrentUser)
    return 'DPAPI:' + [Convert]::ToBase64String($protected)
}

# DPAPI 密文 → 明文；前缀不符或解密失败返回 $null（不抛异常）。
function ConvertFrom-HdmProtectedToken {
    param([string]$Protected)
    if ([string]::IsNullOrEmpty($Protected)) { return $null }
    if (-not $Protected.StartsWith('DPAPI:')) { return $null }
    try {
        if (-not ('System.Security.Cryptography.ProtectedData' -as [type])) {
            Add-Type -AssemblyName System.Security
        }
        $bytes = [Convert]::FromBase64String($Protected.Substring(6))
        $plain = [Security.Cryptography.ProtectedData]::Unprotect($bytes, $null, [Security.Cryptography.DataProtectionScope]::CurrentUser)
        return [Text.Encoding]::UTF8.GetString($plain)
    } catch {
        return $null
    }
}

# 判断缓存条目是否仍未过期；expiresUtc 缺失或无法解析按“已过期”处理。
function Test-HdmSessionEntryNotExpired {
    param($Entry)
    if ($null -eq $Entry) { return $false }
    $raw = [string]$Entry.expiresUtc
    if ([string]::IsNullOrWhiteSpace($raw)) { return $false }
    try {
        $expires = [DateTimeOffset]::Parse($raw, [Globalization.CultureInfo]::InvariantCulture)
        return ($expires.ToUniversalTime() -gt [DateTimeOffset]::UtcNow)
    } catch {
        return $false
    }
}

# 会话资源路径归一化：绝对 URL 取 PathAndQuery（供与 $Base 拼接），相对路径原样返回。
function ConvertTo-HdmSessionPath {
    param([string]$SessionRef)
    if ([string]::IsNullOrWhiteSpace($SessionRef)) { return '' }
    $value = $SessionRef.Trim()
    $uri = $null
    if ([Uri]::TryCreate($value, [UriKind]::Absolute, [ref]$uri)) { return $uri.PathAndQuery }
    return $value
}

# 写缓存前清理被替换的旧会话：旧条目 Token 可解密、未过期且 sessionId 变化时 DELETE 旧会话（失败忽略）。
function Remove-HdmReplacedSession {
    param([string]$CachePath, [string]$Key, [string]$NewSessionId)
    try {
        $oldCache = Get-HdmSessionCache -Path $CachePath
        if (-not $oldCache.Entries.ContainsKey($Key)) { return }
        $oldEntry = $oldCache.Entries[$Key]
        $oldSessionPath = ConvertTo-HdmSessionPath ([string]$oldEntry.sessionId)
        $newSessionPath = ConvertTo-HdmSessionPath $NewSessionId
        $oldTokenText = [string]$oldEntry.token
        if ([string]::IsNullOrEmpty($oldSessionPath) -or [string]::IsNullOrEmpty($oldTokenText)) { return }
        if ($oldSessionPath -eq $newSessionPath) { return }
        if (-not (Test-HdmSessionEntryNotExpired $oldEntry)) { return }
        $oldToken = ConvertFrom-HdmProtectedToken $oldTokenText
        if ([string]::IsNullOrEmpty($oldToken)) { return }
        $savedToken = $script:Token
        try {
            $script:Token = $oldToken
            Invoke-CurlRaw -Method 'DELETE' -Path $oldSessionPath | Out-Null
        } finally {
            $script:Token = $savedToken
        }
    } catch { }
}

# ===== BMC 自动发现（Task 3）=====
# 候选来源与顺序：会话历史（cache）→ 历史地址邻近（neighbor）→ 常用默认地址（common）→ 本机网段（subnet），
# 按 Ip:Port 去重保留首次出现；端口只探测 443/80（可用 -Ports 覆盖）。
# 端口探测用 .NET Socket.BeginConnect + WaitHandle 实现并发（单连接 300ms 超时，每批 32 个），
# 总预算 TimeoutSec（默认 15 秒）到点即返回当前已找到的结果；Redfish 校验一律走 curl.exe。

# 常用默认地址：汇总各品牌 profile 的 defaultBmcIps（去重、保持 profile 文件顺序）。
# 未提供扫描区间时优先探测这些地址；无 profile 时回退 H3C 常见 192.168.1.2。
# 环境变量 H3C_DISCOVER_NO_DEFAULTS=1 时置空（测试/CI 用）。
function Get-HdmDefaultCommonTargets {
    if ($env:H3C_DISCOVER_NO_DEFAULTS -eq '1') { return @() }
    $list = New-Object System.Collections.ArrayList
    foreach ($entry in @(Get-RfBrandProfileEntries)) {
        foreach ($ip in @(Get-JsonPropertyValue -Object $entry.Profile -Name 'defaultBmcIps')) {
            $text = ([string]$ip).Trim()
            if ([string]::IsNullOrWhiteSpace($text)) { continue }
            if (-not (Test-HdmIPv4 $text)) { continue }
            if ($list -notcontains $text) { [void]$list.Add($text) }
        }
    }
    if ($list.Count -eq 0) { return @('192.168.1.2') }
    return $list.ToArray()
}

# （内部）解析 lastOkUtc：缺失或无法解析按最早时间处理（排序时排最后）。
function ConvertTo-HdmLastOkDate {
    param([string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return [DateTimeOffset]::MinValue }
    try {
        return [DateTimeOffset]::Parse($Value, [Globalization.CultureInfo]::InvariantCulture)
    } catch {
        return [DateTimeOffset]::MinValue
    }
}

# （内部）IPv4 字面量校验。
function Test-HdmIPv4 {
    param([string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return $false }
    $ip = $null
    if (-not [IPAddress]::TryParse($Value, [ref]$ip)) { return $false }
    return ($ip.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork)
}

# （内部）解析 CIDR 文本：返回 { Address; Prefix }，非 IPv4 或前缀非法返回 $null。
function ConvertFrom-HdmCidr {
    param([string]$Cidr)
    if ([string]::IsNullOrWhiteSpace($Cidr)) { return $null }
    $text = $Cidr.Trim()
    $slash = $text.IndexOf('/')
    if ($slash -lt 1 -or $slash -ge $text.Length - 1) { return $null }
    $ipText = $text.Substring(0, $slash)
    $prefixText = $text.Substring($slash + 1)
    if (-not (Test-HdmIPv4 $ipText)) { return $null }
    $prefix = 0
    if (-not [int]::TryParse($prefixText, [ref]$prefix)) { return $null }
    if ($prefix -lt 0 -or $prefix -gt 32) { return $null }
    return [pscustomobject]@{ Address = ([IPAddress]::Parse($ipText)).ToString(); Prefix = $prefix }
}

# 计算 CIDR 的可用主机范围（int64）：/31 取 2 个地址，/32 取 1 个，/30 及更小排除网络号/广播。
function Get-HdmCidrHostRange {
    param([string]$Address, [int]$Prefix)
    $ipBytes = ([IPAddress]::Parse($Address)).GetAddressBytes()
    $mask = @(0, 0, 0, 0)
    for ($i = 0; $i -lt 4; $i++) {
        $bits = [Math]::Max(0, [Math]::Min(8, $Prefix - ($i * 8)))
        $mask[$i] = [byte]((255 -shl (8 - $bits)) -band 255)
    }
    $net = @(0, 0, 0, 0)
    $bc = @(0, 0, 0, 0)
    for ($i = 0; $i -lt 4; $i++) {
        $net[$i] = [byte]($ipBytes[$i] -band $mask[$i])
        $bc[$i] = [byte]($net[$i] -bor (255 - $mask[$i]))
    }
    $netInt = ([int64]$net[0] * 16777216) + ([int64]$net[1] * 65536) + ([int64]$net[2] * 256) + [int64]$net[3]
    $bcInt = ([int64]$bc[0] * 16777216) + ([int64]$bc[1] * 65536) + ([int64]$bc[2] * 256) + [int64]$bc[3]
    $start = $netInt
    $end = $bcInt
    if ($Prefix -le 30) { $start = $netInt + 1; $end = $bcInt - 1 }
    return [pscustomobject]@{ Start = $start; End = $end; Count = ($end - $start + 1) }
}

# 解析待扫描网段：显式传入 CIDR 时只保留 IPv4/前缀并原样（规范化）返回；
# 未传入时枚举本机 IPv4 地址，排除 Loopback / APIPA / 非 Preferred / 虚拟网卡，按 /24 去重输出，
# 无默认网关的接口（直连 BMC 的典型特征）排在前面。
function Get-HdmDiscoverySubnets {
    param([string[]]$Subnets)

    if ($null -ne $Subnets -and @($Subnets).Count -gt 0) {
        $result = New-Object System.Collections.ArrayList
        $seen = @{}
        foreach ($s in @($Subnets)) {
            $cidr = ConvertFrom-HdmCidr ([string]$s)
            if ($null -eq $cidr) { continue }
            $item = "$($cidr.Address)/$($cidr.Prefix)"
            if ($seen.ContainsKey($item)) { continue }
            $seen[$item] = $true
            [void]$result.Add($item)
        }
        return $result.ToArray()
    }

    # 网卡默认网关：用于把"无网关"（直连 BMC）的网段排在前面
    $gatewayByIndex = @{}
    try {
        foreach ($cfg in @(Get-NetIPConfiguration -ErrorAction Stop)) {
            $hasGateway = $false
            $prop = $cfg.PSObject.Properties['IPv4DefaultGateway']
            if ($null -ne $prop -and $null -ne $prop.Value) { $hasGateway = $true }
            $gatewayByIndex[[int]$cfg.InterfaceIndex] = $hasGateway
        }
    } catch { }

    # 网卡描述：用于排除虚拟网卡（IPv6 隧道/虚拟交换机等）
    $descByIndex = @{}
    try {
        foreach ($adapter in @(Get-NetAdapter -ErrorAction Stop)) {
            $descByIndex[[int]$adapter.ifIndex] = [string]$adapter.InterfaceDescription
        }
    } catch { }

    $preferred = New-Object System.Collections.ArrayList
    $fallback = New-Object System.Collections.ArrayList
    $seenSubnets = @{}
    $addresses = @()
    try { $addresses = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop) } catch { $addresses = @() }
    foreach ($a in $addresses) {
        $ipText = [string]$a.IPAddress
        if ([string]::IsNullOrWhiteSpace($ipText)) { continue }
        $state = [string]$a.AddressState
        if (-not [string]::IsNullOrWhiteSpace($state) -and $state -ne 'Preferred') { continue }
        if ($ipText.StartsWith('127.')) { continue }       # Loopback
        if ($ipText.StartsWith('169.254.')) { continue }   # APIPA
        $index = 0
        if ($a.PSObject.Properties.Name -contains 'InterfaceIndex') { $index = [int]$a.InterfaceIndex }
        $desc = ''
        if ($descByIndex.ContainsKey($index)) { $desc = [string]$descByIndex[$index] }
        if ($desc -match '(?i)Hyper-V|VMware|VirtualBox|WSL|Bluetooth|Loopback') { continue }
        if ([string]$a.InterfaceAlias -match '(?i)Loopback') { continue }
        $octets = $ipText.Split('.')
        if ($octets.Count -ne 4) { continue }
        $cidrText = "$($octets[0]).$($octets[1]).$($octets[2]).0/24"
        if ($seenSubnets.ContainsKey($cidrText)) { continue }
        $seenSubnets[$cidrText] = $true
        $hasGateway = $true
        if ($gatewayByIndex.ContainsKey($index)) { $hasGateway = [bool]$gatewayByIndex[$index] }
        if ($hasGateway) { [void]$fallback.Add($cidrText) } else { [void]$preferred.Add($cidrText) }
    }
    $all = @($preferred.ToArray()) + @($fallback.ToArray())
    return $all
}

# （内部）构造扫描目标：{ Ip; Port; Base; Scheme; Source }；443 用 https，其余用 http。
function New-HdmScanTarget {
    param([string]$Ip, [int]$Port, [string]$Source)
    $scheme = if ($Port -eq 443) { 'https' } else { 'http' }
    $base = if ($scheme -eq 'https' -and $Port -eq 443) { "$scheme`://$Ip" }
            elseif ($scheme -eq 'http' -and $Port -eq 80) { "$scheme`://$Ip" }
            else { "$scheme`://$Ip`:$Port" }
    return [pscustomobject]@{ Ip = $Ip; Port = $Port; Base = $base; Scheme = $scheme; Source = $Source }
}

# （内部）按 Ip:Port 去重并追加目标（保留首次出现，cache 优先）。
function Add-HdmScanTargetDeduped {
    param($List, $Seen, $Item)
    if ($null -eq $Item) { return }
    $key = ("{0}:{1}" -f $Item.Ip, $Item.Port).ToLowerInvariant()
    if ($Seen.ContainsKey($key)) { return }
    $Seen[$key] = $true
    [void]$List.Add($Item)
}

# （内部）取缓存历史目标：按 lastOkUtc 倒序，最多 Max 条（Source=cache）。
# 历史里的主机名也保留为目标（交给后续探测解析），不因不是 IPv4 字面量而丢弃。
function Get-HdmHistoryTargets {
    param([string]$SessionCachePath, [int]$Max = 3)
    $result = New-Object System.Collections.ArrayList
    try {
        $cache = Get-HdmSessionCache -Path $SessionCachePath
        $entries = @($cache.Entries.Values | Where-Object { $null -ne $_ })
        if ($entries.Count -eq 0) { return $result.ToArray() }
        $sorted = @($entries | Sort-Object -Property @{ Expression = { ConvertTo-HdmLastOkDate ([string]$_.lastOkUtc) } } -Descending)
        foreach ($e in $sorted) {
            if ($result.Count -ge $Max) { break }
            $uri = $null
            if (-not [Uri]::TryCreate([string]$e.base, [UriKind]::Absolute, [ref]$uri)) { continue }
            if ([string]::IsNullOrWhiteSpace($uri.Host)) { continue }
            [void]$result.Add([pscustomobject]@{
                Ip = $uri.Host; Port = $uri.Port; Scheme = $uri.Scheme
                Base = $uri.GetLeftPart([UriPartial]::Authority); Source = 'cache'
            })
        }
    } catch { }
    return $result.ToArray()
}

# 生成待扫描目标列表：cache（lastOkUtc 倒序）→ neighbor（最近历史 IP ±8，端口 443/80）
# → common（常用默认地址）→ subnet（每个 CIDR 的可用地址），按 Ip:Port 去重保留首次出现。
# -PriorityOnly：只生成前三组（不枚举本机网段），供优先探测快速路径使用。
function Get-HdmScanTargets {
    param(
        [string[]]$Subnets,
        [string]$SessionCachePath,
        [string[]]$CommonTargets,
        [int[]]$Ports = @(443, 80),
        [switch]$PriorityOnly
    )
    $portList = @()
    foreach ($p in @($Ports)) {
        $parsedPort = 0
        if ([int]::TryParse([string]$p, [ref]$parsedPort) -and $parsedPort -gt 0 -and $parsedPort -le 65535) {
            if ($portList -notcontains $parsedPort) { $portList += $parsedPort }
        }
    }
    if ($portList.Count -eq 0) { $portList = @(443, 80) }

    $targets = New-Object System.Collections.ArrayList
    $seen = @{}

    # 1) 会话历史（按 lastOkUtc 倒序）
    $history = @(Get-HdmHistoryTargets -SessionCachePath $SessionCachePath -Max 20)
    foreach ($h in $history) { Add-HdmScanTargetDeduped $targets $seen $h }

    # 2) 最近历史地址邻近：同 /24 的 ip-8..ip+8（排除自身）；历史是主机名时跳过邻近推导
    if ($history.Count -gt 0 -and (Test-HdmIPv4 ([string]$history[0].Ip))) {
        $parts = ([string]$history[0].Ip).Split('.')
        if ($parts.Count -eq 4) {
            $prefix3 = "$($parts[0]).$($parts[1]).$($parts[2])"
            $own = 0
            [void][int]::TryParse($parts[3], [ref]$own)
            for ($delta = -8; $delta -le 8; $delta++) {
                if ($delta -eq 0) { continue }
                $last = $own + $delta
                if ($last -lt 1 -or $last -gt 254) { continue }
                $ip = "$prefix3.$last"
                foreach ($port in $portList) {
                    Add-HdmScanTargetDeduped $targets $seen (New-HdmScanTarget -Ip $ip -Port $port -Source 'neighbor')
                }
            }
        }
    }

    # 3) 常用默认地址（未传 -CommonTargets 时用全局默认）
    $commonList = @()
    if ($PSBoundParameters.ContainsKey('CommonTargets')) { $commonList = @($CommonTargets) }
    else { $commonList = @(Get-HdmDefaultCommonTargets) }
    foreach ($c in $commonList) {
        if ([string]::IsNullOrWhiteSpace([string]$c)) { continue }
        $text = ([string]$c).Trim()
        $ip = $text
        $explicitPort = 0
        if ($text -match '^[A-Za-z][A-Za-z0-9+.\-]*://') {
            $uri = $null
            if (-not [Uri]::TryCreate($text, [UriKind]::Absolute, [ref]$uri)) { continue }
            $ip = $uri.Host
            $explicitPort = $uri.Port
        }
        if (-not (Test-HdmIPv4 $ip)) { continue }
        if ($explicitPort -gt 0) {
            Add-HdmScanTargetDeduped $targets $seen (New-HdmScanTarget -Ip $ip -Port $explicitPort -Source 'common')
        } else {
            foreach ($port in $portList) {
                Add-HdmScanTargetDeduped $targets $seen (New-HdmScanTarget -Ip $ip -Port $port -Source 'common')
            }
        }
    }

    # 4) 本机网段：按 CIDR 前缀计算可用地址（/31 取 2 个、/32 取 1 个；更小前缀排除网络号/广播）。
    #    单段上限 1024 个地址，避免 /16 等大网段生成海量探测目标；-PriorityOnly 时跳过本步。
    if (-not $PriorityOnly) {
        foreach ($cidrText in @(Get-HdmDiscoverySubnets -Subnets $Subnets)) {
            $cidr = ConvertFrom-HdmCidr $cidrText
            if ($null -eq $cidr) { continue }
            $range = Get-HdmCidrHostRange -Address $cidr.Address -Prefix $cidr.Prefix
            if ($range.Count -gt 1024) {
                throw ("扫描网段过大：{0} 含 {1} 个地址（单段上限 1024）。请缩小到 /22 或更小，例如 /24、/28、/32。" -f $cidrText, $range.Count)
            }
            for ($hostInt = $range.Start; $hostInt -le $range.End; $hostInt++) {
                $o1 = [int]([Math]::Floor($hostInt / 16777216) % 256)
                $o2 = [int]([Math]::Floor($hostInt / 65536) % 256)
                $o3 = [int]([Math]::Floor($hostInt / 256) % 256)
                $o4 = [int]($hostInt % 256)
                $ip = "$o1.$o2.$o3.$o4"
                foreach ($port in $portList) {
                    Add-HdmScanTargetDeduped $targets $seen (New-HdmScanTarget -Ip $ip -Port $port -Source 'subnet')
                }
            }
        }
    }
    return $targets.ToArray()
}

# TCP 端口探测并发上限：.NET Framework 单次 WaitHandle.WaitAny 最多 64 个句柄，留余量取 32。
$script:HdmTcpScanBatch = 32

# （内部）批量 TCP 端口探测：BeginConnect + WaitHandle，整批 300ms 超时，
# 每批最多 $script:HdmTcpScanBatch 个连接并发（避开 WaitAny 的 64 句柄上限），
# 到 Deadline 立即返回已探测结果。
function Get-HdmOpenTarget {
    param($Targets, [datetime]$Deadline)
    $open = New-Object System.Collections.ArrayList
    $list = @($Targets)
    $batchSize = [int]$script:HdmTcpScanBatch
    if ($batchSize -le 0 -or $batchSize -gt 64) { $batchSize = 32 }
    $timeoutMs = 300
    $index = 0
    while ($index -lt $list.Count) {
        if ((Get-Date) -gt $Deadline) { break }
        $pending = New-Object System.Collections.ArrayList
        while ($pending.Count -lt $batchSize -and $index -lt $list.Count) {
            $t = $list[$index]
            $index++
            $client = New-Object System.Net.Sockets.TcpClient
            $entry = [pscustomobject]@{ Client = $client; Target = $t; Iar = $null }
            try {
                $entry.Iar = $client.BeginConnect([string]$t.Ip, [int]$t.Port, $null, $null)
            } catch {
                $client.Close()
                continue
            }
            [void]$pending.Add($entry)
        }
        $batchDeadline = (Get-Date).AddMilliseconds($timeoutMs)
        while ($pending.Count -gt 0) {
            $remaining = [int][Math]::Ceiling(($batchDeadline - (Get-Date)).TotalMilliseconds)
            if ($remaining -le 0) { break }
            $handles = @()
            foreach ($e in $pending) { $handles += $e.Iar.AsyncWaitHandle }
            $which = [System.Threading.WaitHandle]::WaitAny($handles, $remaining)
            # WaitAny 超时返回 258（不是 -1）；越界同样视为本批等待结束
            if ($which -lt 0 -or $which -ge $pending.Count) { break }
            $done = $pending[$which]
            try {
                $done.Client.EndConnect($done.Iar)
                [void]$open.Add($done.Target)
            } catch { }
            $done.Client.Close()
            $pending.RemoveAt($which)
        }
        # 整批 300ms 到期：先把已就绪（句柄已信号）的连接收集完，再关闭仍未完成的连接
        foreach ($e in @($pending)) {
            $connected = $false
            try {
                if ($e.Iar.AsyncWaitHandle.WaitOne(0)) {
                    $e.Client.EndConnect($e.Iar)
                    $connected = $true
                }
            } catch { $connected = $false }
            if ($connected) { [void]$open.Add($e.Target) }
            $e.Client.Close()
        }
    }
    return $open.ToArray()
}

# （内部）发现阶段的一次 curl 请求（短超时）；返回 { Status; Body }，Status=-1 表示连接失败。
function Invoke-HdmDiscoverRequest {
    param([string]$Url, [string]$BasicCred = '')
    $tmpBody = [IO.Path]::GetTempFileName()
    try {
        $curlArgs = @('-sk', '--http1.1', '--noproxy', '*',
                      '--connect-timeout', '2', '--max-time', '3',
                      '-o', $tmpBody, '-w', '%{http_code}')
        if ($BasicCred) { $curlArgs += @('-H', "Authorization: Basic $BasicCred") }
        $curlArgs += $Url
        $statusText = (& curl.exe @curlArgs) 2>$null
        if ($LASTEXITCODE -ne 0) { return [pscustomobject]@{ Status = -1; Body = '' } }
        $status = 0
        [void][int]::TryParse(([string]($statusText -join '')).Trim(), [ref]$status)
        $body = if (Test-Path $tmpBody) { [IO.File]::ReadAllText($tmpBody, [Text.Encoding]::UTF8) } else { '' }
        return [pscustomobject]@{ Status = $status; Body = $body }
    } finally {
        Remove-Item -Force $tmpBody -ErrorAction SilentlyContinue
    }
}

# （内部）JSON 文本解析：空串或非法 JSON 返回 $null（不抛）。
function ConvertFrom-HdmJsonText {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return $null }
    try { return ($Text | ConvertFrom-Json) } catch { return $null }
}

# （内部）响应体是否为 Redfish 错误结构（error / @Message.ExtendedInfo）。
function Test-HdmRedfishErrorBody {
    param($Doc)
    if ($null -eq $Doc) { return $false }
    if ($Doc -isnot [System.Management.Automation.PSCustomObject]) { return $false }
    if ($null -ne $Doc.PSObject.Properties['error']) { return $true }
    if ($null -ne $Doc.PSObject.Properties['@Message.ExtendedInfo']) { return $true }
    return $false
}

# （内部）品牌归一（8 个统一名称）：H3C/XorcoreBMC/Dell/HPE/Huawei/Lenovo/Inspur/Unknown。
function ConvertTo-HdmVendorName {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return 'Unknown' }
    if ($Text -match '(?i)Xorcore|Sugon|中科可控') { return 'XorcoreBMC' }
    if ($Text -match '(?i)Dell|戴尔') { return 'Dell' }
    if ($Text -match '(?i)HPE|Hewlett|(?i)\bHP\b|惠普') { return 'HPE' }
    if ($Text -match '(?i)Huawei|华为') { return 'Huawei' }
    if ($Text -match '(?i)Lenovo|联想') { return 'Lenovo' }
    if ($Text -match '(?i)Inspur|浪潮') { return 'Inspur' }
    if ($Text -match '(?i)H3C|新华三') { return 'H3C' }
    return 'Unknown'
}

# （内部）Redfish 根资源校验：认定是 BMC 时返回 { Vendor; Product; Serial; AuthRequired }，否则 $null。
# 发现阶段不以"登录成功"为认定条件：匿名 401/403 后带 Basic 重试仍 401/403 也作为候选（AuthRequired=$true），
# 由后续 Connect-HDM 登录并原样抛出认证失败。
function Get-HdmRedfishIdentity {
    param($Target, [string]$User, [string]$Pass, [datetime]$Deadline = [datetime]::MaxValue)
    $base = ([string]$Target.Base).TrimEnd('/')
    $url = $base + '/redfish/v1/'
    $cred = ''
    if (-not [string]::IsNullOrWhiteSpace($User)) {
        $cred = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("$User`:$Pass"))
    }

    # 总预算硬截断：每次请求前检查 Deadline，超预算即放弃该候选（返回已得结果由调用方处理）
    if ((Get-Date) -gt $Deadline) { return $null }
    $resp = Invoke-HdmDiscoverRequest -Url $url
    if ($resp.Status -eq -1) { return $null }

    $authRequired = $false
    $doc = $null
    if ($resp.Status -eq 200) {
        $doc = ConvertFrom-HdmJsonText $resp.Body
        if ($null -eq $doc) { return $null }
    } elseif ($resp.Status -eq 401 -or $resp.Status -eq 403) {
        # 根资源就已要求鉴权：带 Basic 重试一次；超预算则跳过重试，
        # 但仍按“已确认需鉴权”返回候选（只有明确连不上时才返回 $null）
        $authRequired = $true
        if ($cred -and (Get-Date) -le $Deadline) {
            $retry = Invoke-HdmDiscoverRequest -Url $url -BasicCred $cred
            if ($retry.Status -eq 200) {
                $doc = ConvertFrom-HdmJsonText $retry.Body
                if ($null -eq $doc) { return $null }
                $authRequired = $false
            } elseif ($retry.Status -ne 401 -and $retry.Status -ne 403) {
                return $null
            }
        }
    } else {
        # 其他状态码：响应体是 Redfish 错误结构时同样列为候选（需鉴权）
        $doc = ConvertFrom-HdmJsonText $resp.Body
        if (-not (Test-HdmRedfishErrorBody $doc)) { return $null }
        $authRequired = $true
        $doc = $null
    }

    $hasRedfishVersion = $false
    $vendorText = ''
    if ($null -ne $doc) {
        $versionProp = $doc.PSObject.Properties['RedfishVersion']
        if ($null -ne $versionProp -and -not [string]::IsNullOrWhiteSpace([string]$versionProp.Value)) { $hasRedfishVersion = $true }
        foreach ($name in @('Vendor', 'Manufacturer', 'Product', 'Model')) {
            $prop = $doc.PSObject.Properties[$name]
            if ($null -ne $prop -and $null -ne $prop.Value) { $vendorText += ' ' + [string]$prop.Value }
        }
    }

    $vendor = ConvertTo-HdmVendorName $vendorText
    $product = ''
    $serial = ''
    $sysDoc = $null
    $mgrDoc = $null

    # 根资源 200 且无需鉴权：先读 /redfish/v1/Systems 集合取首成员，再读该成员补全 Product/Serial。
    # 不再假设 /Systems/1（Dell 为 System.Embedded.1、浪潮为 System1）；集合 404 时回退 /Systems/1。
    # 受保护资源返回 401/403 → 说明该设备仍需鉴权（如 HDM 根服务开放但资源受保护），标记 AuthRequired。
    if (-not $authRequired -and $null -ne $doc -and (Get-Date) -le $Deadline) {
        $memberPath = '/redfish/v1/Systems/1'
        $collResp = Invoke-HdmDiscoverRequest -Url ($base + '/redfish/v1/Systems') -BasicCred $cred
        if ($collResp.Status -eq 401 -or $collResp.Status -eq 403) {
            $authRequired = $true
        } elseif ($collResp.Status -eq 200) {
            $collDoc = ConvertFrom-HdmJsonText $collResp.Body
            if ($null -ne $collDoc) {
                $membersProp = $collDoc.PSObject.Properties['Members']
                if ($null -ne $membersProp -and $null -ne $membersProp.Value) {
                    $memberArr = @($membersProp.Value)
                    if ($memberArr.Count -gt 0 -and $null -ne $memberArr[0]) {
                        $oidProp = $memberArr[0].PSObject.Properties['@odata.id']
                        if ($null -ne $oidProp -and -not [string]::IsNullOrWhiteSpace([string]$oidProp.Value)) {
                            $memberPath = [string]$oidProp.Value
                        }
                    }
                }
            }
        }
        if (-not $authRequired) {
            $sysResp = Invoke-HdmDiscoverRequest -Url ($base + $memberPath) -BasicCred $cred
            if ($sysResp.Status -eq 401 -or $sysResp.Status -eq 403) {
                $authRequired = $true
            } elseif ($sysResp.Status -eq 200) {
                $sysDoc = ConvertFrom-HdmJsonText $sysResp.Body
                if ($null -ne $sysDoc) {
                    $p = $sysDoc.PSObject.Properties['Product']
                    if ($null -ne $p -and $null -ne $p.Value) { $product = [string]$p.Value }
                    $p = $sysDoc.PSObject.Properties['SerialNumber']
                    if ($null -ne $p -and $null -ne $p.Value) { $serial = [string]$p.Value }
                }
            }
        }
    }

    # Managers 首成员：Oem 键常出现在 Manager 文档（如 iLO/iDRAC/XCC），与 Root/System 一起参与品牌识别。
    if (-not $authRequired -and $null -ne $doc -and (Get-Date) -le $Deadline) {
        $mgrPath = '/redfish/v1/Managers/1'
        $mgrCollResp = Invoke-HdmDiscoverRequest -Url ($base + '/redfish/v1/Managers') -BasicCred $cred
        if ($mgrCollResp.Status -eq 401 -or $mgrCollResp.Status -eq 403) {
            $authRequired = $true
        } elseif ($mgrCollResp.Status -eq 200) {
            $mgrCollDoc = ConvertFrom-HdmJsonText $mgrCollResp.Body
            if ($null -ne $mgrCollDoc) {
                $membersProp = $mgrCollDoc.PSObject.Properties['Members']
                if ($null -ne $membersProp -and $null -ne $membersProp.Value) {
                    $memberArr = @($membersProp.Value)
                    if ($memberArr.Count -gt 0 -and $null -ne $memberArr[0]) {
                        $oidProp = $memberArr[0].PSObject.Properties['@odata.id']
                        if ($null -ne $oidProp -and -not [string]::IsNullOrWhiteSpace([string]$oidProp.Value)) {
                            $mgrPath = [string]$oidProp.Value
                        }
                    }
                }
            }
        }
        if (-not $authRequired) {
            $mgrResp = Invoke-HdmDiscoverRequest -Url ($base + $mgrPath) -BasicCred $cred
            if ($mgrResp.Status -eq 401 -or $mgrResp.Status -eq 403) {
                $authRequired = $true
            } elseif ($mgrResp.Status -eq 200) {
                $mgrDoc = ConvertFrom-HdmJsonText $mgrResp.Body
            }
        }
    }

    # 品牌识别：Root + System + Manager 三份文档一起交给 Resolve-RfBrand（OEM 键 → 厂商/型号正则 → System Id）。
    if ($null -ne $doc) {
        $resolvedBrand = Resolve-RfBrand -RootDoc $doc -SystemDoc $sysDoc -ManagerDoc $mgrDoc
        if (-not [string]::IsNullOrWhiteSpace([string]$resolvedBrand)) { $vendor = [string]$resolvedBrand }
        # 认定条件：根资源带 RedfishVersion（任意 Redfish 服务）或已识别出已知品牌；
        # 两者都没有（如普通 JSON 服务）不列为 BMC 候选。
        if (-not $hasRedfishVersion -and $vendor -eq 'Unknown') { return $null }
    }

    return [pscustomobject]@{ Vendor = $vendor; Product = $product; Serial = $serial; AuthRequired = $authRequired }
}

# （内部）候选对象归一：ProbeScript 返回项缺字段时用目标值兜底。
function ConvertTo-HdmCandidate {
    param($ProbeResult, $Target)
    $base = [string]$ProbeResult.Base
    if ([string]::IsNullOrWhiteSpace($base)) { $base = [string]$Target.Base }
    $ip = [string]$ProbeResult.Ip
    if ([string]::IsNullOrWhiteSpace($ip)) { $ip = [string]$Target.Ip }
    $port = [int]$Target.Port
    if ($null -ne $ProbeResult.Port) { $port = [int]$ProbeResult.Port }
    $scheme = [string]$ProbeResult.Scheme
    if ([string]::IsNullOrWhiteSpace($scheme)) { $scheme = [string]$Target.Scheme }
    $vendor = [string]$ProbeResult.Vendor
    if ([string]::IsNullOrWhiteSpace($vendor)) { $vendor = 'Unknown' }
    $source = [string]$ProbeResult.Source
    if ([string]::IsNullOrWhiteSpace($source)) { $source = [string]$Target.Source }
    return [pscustomobject]@{
        Base         = $base
        Ip           = $ip
        Port         = $port
        Scheme       = $scheme
        Vendor       = $vendor
        Product      = [string]$ProbeResult.Product
        Serial       = [string]$ProbeResult.Serial
        AuthRequired = [bool]$ProbeResult.AuthRequired
        Source       = $source
    }
}

# （内部）真实探测结果转候选对象。
function New-HdmCandidateFromIdentity {
    param($Target, $Identity)
    return [pscustomobject]@{
        Base         = [string]$Target.Base
        Ip           = [string]$Target.Ip
        Port         = [int]$Target.Port
        Scheme       = [string]$Target.Scheme
        Vendor       = [string]$Identity.Vendor
        Product      = [string]$Identity.Product
        Serial       = [string]$Identity.Serial
        AuthRequired = [bool]$Identity.AuthRequired
        Source       = [string]$Target.Source
    }
}

# （内部）对一组目标执行探测并返回候选：ProbeScript 注入时逐个调用，否则 IPv4 字面量先并发 TCP 预扫再 Redfish 校验。
# 到 Deadline 立即停止（不抛错，0 台由调用方处理）。可选 $ScanDetails 记录每个目标的扫描状态。
function Find-HdmCandidatesInGroup {
    param(
        [object[]]$Targets,
        [datetime]$Deadline,
        [string]$User,
        [string]$Pass,
        [scriptblock]$ProbeScript,
        [System.Collections.ArrayList]$ScanDetails
    )
    $candidates = New-Object System.Collections.ArrayList
    $list = @($Targets)
    if ($list.Count -eq 0) { return $candidates.ToArray() }

    $addDetail = {
        param($Target, [string]$Status, [bool]$Found, $Identity)
        if ($null -eq $ScanDetails) { return }
        $vendor = ''
        $product = ''
        $serial = ''
        $auth = $false
        if ($null -ne $Identity) {
            if ($null -ne $Identity.Vendor) { $vendor = [string]$Identity.Vendor }
            if ($null -ne $Identity.Product) { $product = [string]$Identity.Product }
            if ($null -ne $Identity.Serial) { $serial = [string]$Identity.Serial }
            if ($null -ne $Identity.AuthRequired) { $auth = [bool]$Identity.AuthRequired }
        }
        [void]$ScanDetails.Add([pscustomobject]@{
            Ip = [string]$Target.Ip; Port = [int]$Target.Port; Source = [string]$Target.Source
            Status = $Status; Found = $Found; AuthRequired = $auth
            Vendor = $vendor; Product = $product; Serial = $serial
        })
    }

    # 注入探针（测试/外部复用）：逐个目标调用，返回非空即候选
    if ($null -ne $ProbeScript) {
        foreach ($t in $list) {
            if ((Get-Date) -gt $Deadline) { & $addDetail $t '未扫描（超时）' $false $null; continue }
            $probeResult = $null
            try { $probeResult = & $ProbeScript $t } catch { $probeResult = $null }
            if ($null -eq $probeResult) { & $addDetail $t '未响应' $false $null; continue }
            $cand = ConvertTo-HdmCandidate -ProbeResult $probeResult -Target $t
            $status = if ($cand.AuthRequired) { '需登录' } else { '已发现' }
            & $addDetail $t $status $true $probeResult
            [void]$candidates.Add($cand)
        }
        return $candidates.ToArray()
    }

    # 真实探测：IPv4 字面量目标先并发 TCP 预扫；历史里的主机名不做预扫
    # （BeginConnect 会对主机名做无超时的同步 DNS 解析，可能长时间卡住），直接交给 curl 探测
    # （curl 自带 --connect-timeout 2 --max-time 3）。随后按目标原顺序做 Redfish 校验。
    $ipv4Targets = @($list | Where-Object { Test-HdmIPv4 ([string]$_.Ip) })
    $openKeys = @{}
    if ($ipv4Targets.Count -gt 0) {
        foreach ($t in @(Get-HdmOpenTarget -Targets $ipv4Targets -Deadline $Deadline)) {
            $openKeys[("{0}:{1}" -f $t.Ip, $t.Port).ToLowerInvariant()] = $true
        }
    }
    foreach ($t in $list) {
        if ((Get-Date) -gt $Deadline) { & $addDetail $t '未扫描（超时）' $false $null; continue }
        $isIPv4 = Test-HdmIPv4 ([string]$t.Ip)
        if ($isIPv4) {
            $key = ("{0}:{1}" -f $t.Ip, $t.Port).ToLowerInvariant()
            if (-not $openKeys.ContainsKey($key)) { & $addDetail $t '未响应' $false $null; continue }
        }
        $identity = Get-HdmRedfishIdentity -Target $t -User $User -Pass $Pass -Deadline $Deadline
        if ($null -eq $identity) { & $addDetail $t '端口开放，非 BMC 或认证失败' $false $null; continue }
        $cand = New-HdmCandidateFromIdentity -Target $t -Identity $identity
        $status = if ($cand.AuthRequired) { '需登录' } else { '已发现' }
        & $addDetail $t $status $true $identity
        [void]$candidates.Add($cand)
    }
    return $candidates.ToArray()
}

# 扫描候选 BMC：生成目标 → 端口探测/Redfish 校验（或注入 ProbeScript）→ 返回候选对象列表。
# 总耗时超过 TimeoutSec 立即返回当前结果（不抛错，0 台由调用方处理）。
function Find-HdmCandidates {
    param(
        [string[]]$Subnets,
        [string]$SessionCachePath,
        [string[]]$CommonTargets,
        [int[]]$Ports = @(443, 80),
        [int]$TimeoutSec = 15,
        [string]$User,
        [string]$Pass,
        [scriptblock]$ProbeScript
    )
    $budget = 15
    $parsedBudget = 0
    if ([int]::TryParse([string]$TimeoutSec, [ref]$parsedBudget) -and $parsedBudget -gt 0) { $budget = $parsedBudget }
    $deadline = (Get-Date).AddSeconds($budget)

    $targetArgs = @{ Subnets = $Subnets; Ports = $Ports }
    if ($PSBoundParameters.ContainsKey('SessionCachePath')) { $targetArgs['SessionCachePath'] = $SessionCachePath }
    if ($PSBoundParameters.ContainsKey('CommonTargets')) { $targetArgs['CommonTargets'] = $CommonTargets }

    $groupArgs = @{ Deadline = $deadline; User = $User; Pass = $Pass }
    if ($null -ne $ProbeScript) { $groupArgs['ProbeScript'] = $ProbeScript }

    # 1) priority 组（cache / neighbor / common，数量小、命中率高）先扫：一旦命中即直接返回。
    #    这里用 -PriorityOnly 跳过本机网段枚举（首次调用 Get-NetIPAddress 等约 5 秒），
    #    否则光是生成网段目标就会吃掉默认 15 秒预算，导致 0 台。
    $priorityCandidates = @(Find-HdmCandidatesInGroup -Targets @(Get-HdmScanTargets @targetArgs -PriorityOnly) @groupArgs)
    if ($priorityCandidates.Count -gt 0) { return $priorityCandidates }

    # 2) priority 0 台才枚举并扫描 subnet 组（复用同一个绝对 Deadline，仍受 TimeoutSec 总预算约束）
    $subnetTargets = @(Get-HdmScanTargets @targetArgs | Where-Object { [string]$_.Source -eq 'subnet' })
    return @(Find-HdmCandidatesInGroup -Targets $subnetTargets @groupArgs)
}

# 扫描并返回候选 + 每个目标的扫描状态（供 GUI 展示“扫过但失败”的 IP）。
# 与 Find-HdmCandidates 的差异：显式传入 -Subnets 时，即使 priority 命中也会继续扫描网段，保证状态完整。
function Find-HdmScan {
    param(
        [string[]]$Subnets,
        [string]$SessionCachePath,
        [string[]]$CommonTargets,
        [int[]]$Ports = @(443, 80),
        [int]$TimeoutSec = 15,
        [string]$User,
        [string]$Pass,
        [scriptblock]$ProbeScript
    )
    $budget = 15
    $parsedBudget = 0
    if ([int]::TryParse([string]$TimeoutSec, [ref]$parsedBudget) -and $parsedBudget -gt 0) { $budget = $parsedBudget }
    $deadline = (Get-Date).AddSeconds($budget)

    $targetArgs = @{ Subnets = $Subnets; Ports = $Ports }
    if ($PSBoundParameters.ContainsKey('SessionCachePath')) { $targetArgs['SessionCachePath'] = $SessionCachePath }
    if ($PSBoundParameters.ContainsKey('CommonTargets')) { $targetArgs['CommonTargets'] = $CommonTargets }

    $details = New-Object System.Collections.ArrayList
    $groupArgs = @{ Deadline = $deadline; User = $User; Pass = $Pass; ScanDetails = $details }
    if ($null -ne $ProbeScript) { $groupArgs['ProbeScript'] = $ProbeScript }

    $priorityCandidates = @(Find-HdmCandidatesInGroup -Targets @(Get-HdmScanTargets @targetArgs -PriorityOnly) @groupArgs)
    $explicitSubnets = ($null -ne $Subnets -and @($Subnets).Count -gt 0)
    $allCandidates = New-Object System.Collections.ArrayList
    foreach ($c in $priorityCandidates) { [void]$allCandidates.Add($c) }

    if (-not ($priorityCandidates.Count -gt 0 -and -not $explicitSubnets)) {
        $subnetTargets = @(Get-HdmScanTargets @targetArgs | Where-Object { [string]$_.Source -eq 'subnet' })
        foreach ($c in @(Find-HdmCandidatesInGroup -Targets $subnetTargets @groupArgs)) { [void]$allCandidates.Add($c) }
    }

    $seen = @{}
    $uniqueCandidates = New-Object System.Collections.ArrayList
    foreach ($c in $allCandidates) {
        $k = ("{0}:{1}" -f $c.Ip, $c.Port).ToLowerInvariant()
        if ($seen.ContainsKey($k)) { continue }
        $seen[$k] = $true
        [void]$uniqueCandidates.Add($c)
    }

    $detailSeen = @{}
    $uniqueDetails = New-Object System.Collections.ArrayList
    foreach ($d in $details) {
        $k = ("{0}:{1}" -f $d.Ip, $d.Port).ToLowerInvariant()
        if ($detailSeen.ContainsKey($k)) { continue }
        $detailSeen[$k] = $true
        [void]$uniqueDetails.Add($d)
    }

    return [pscustomobject]@{
        Candidates = $uniqueCandidates.ToArray()
        ScanDetails = $uniqueDetails.ToArray()
    }
}

# （内部）把本次命中的地址写入会话缓存历史（保留已有 Token，仅供下次发现优先命中）。
function Save-HdmDiscoveryHit {
    param($Candidate, [string]$User, [string]$SessionCachePath)
    try {
        if ($env:H3C_NO_SESSION_CACHE -eq '1') { return }
        $base = [string]$Candidate.Base
        if ([string]::IsNullOrWhiteSpace($base)) { return }
        $userName = [string]$User
        $key = Get-HdmSessionCacheKey -Base $base -User $userName
        $file = Get-HdmSessionCachePath -Path $SessionCachePath
        $cache = Get-HdmSessionCache -Path $file
        $token = ''
        $sessionId = ''
        $expiresUtc = $null
        if ($cache.Entries.ContainsKey($key)) {
            $existing = $cache.Entries[$key]
            $token = [string]$existing.token
            $sessionId = [string]$existing.sessionId
            if ($null -ne $existing.expiresUtc) { $expiresUtc = [string]$existing.expiresUtc }
        }
        $nowUtc = (Get-Date).ToUniversalTime().ToString('o')
        Set-HdmSessionCacheEntry $key @{
            base = $base; user = $userName; vendor = [string]$Candidate.Vendor
            token = $token; sessionId = $sessionId; expiresUtc = $expiresUtc
            updatedUtc = $nowUtc; lastOkUtc = $nowUtc
        } -Path $file
    } catch { }
}

# 发现入口：先探测历史地址（最多 3 条，命中即返回），未命中再全量扫描。
# 0 台 throw（含扫描网段与排查提示，禁止静默回退 10.0.0.10）；
# 多台且非交互 throw 并列出全部候选；多台交互时 Read-Host 选择；单台直接返回。
function Resolve-HdmEndpoint {
    param(
        [string]$User,
        [string]$Pass,
        [switch]$NonInteractive,
        [string[]]$Subnets,
        [int]$TimeoutSec = 15,
        [string]$SessionCachePath,
        [string[]]$CommonTargets,
        [scriptblock]$ProbeScript
    )
    $budget = 15
    $parsedBudget = 0
    if ([int]::TryParse([string]$TimeoutSec, [ref]$parsedBudget) -and $parsedBudget -gt 0) { $budget = $parsedBudget }
    $deadline = (Get-Date).AddSeconds($budget)

    # 1) 历史地址：lastOkUtc 倒序，最多 3 条，命中即返回
    $history = @(Get-HdmHistoryTargets -SessionCachePath $SessionCachePath -Max 3)
    foreach ($h in $history) {
        if ((Get-Date) -gt $deadline) { break }
        $candidate = $null
        if ($null -ne $ProbeScript) {
            $probeResult = $null
            try { $probeResult = & $ProbeScript $h } catch { $probeResult = $null }
            if ($null -ne $probeResult) { $candidate = ConvertTo-HdmCandidate -ProbeResult $probeResult -Target $h }
        } else {
            $identity = Get-HdmRedfishIdentity -Target $h -User $User -Pass $Pass -Deadline $deadline
            if ($null -ne $identity) { $candidate = New-HdmCandidateFromIdentity -Target $h -Identity $identity }
        }
        if ($null -ne $candidate) {
            Save-HdmDiscoveryHit -Candidate $candidate -User $User -SessionCachePath $SessionCachePath
            return $candidate
        }
    }

    # 2) 全量扫描
    $remainingSec = [int][Math]::Ceiling(($deadline - (Get-Date)).TotalSeconds)
    if ($remainingSec -lt 1) { $remainingSec = 1 }
    $findArgs = @{ Subnets = $Subnets; TimeoutSec = $remainingSec; User = $User; Pass = $Pass }
    if ($PSBoundParameters.ContainsKey('SessionCachePath')) { $findArgs['SessionCachePath'] = $SessionCachePath }
    if ($PSBoundParameters.ContainsKey('CommonTargets')) { $findArgs['CommonTargets'] = $CommonTargets }
    if ($null -ne $ProbeScript) { $findArgs['ProbeScript'] = $ProbeScript }
    $cands = @(Find-HdmCandidates @findArgs)

    if ($cands.Count -eq 0) {
        $scannedSubnets = @(Get-HdmDiscoverySubnets -Subnets $Subnets)
        $scannedText = if ($scannedSubnets.Count -gt 0) { $scannedSubnets -join '、' } else { '（无可用本机网段）' }
        throw ("未发现 BMC。已扫描网段：{0}（端口 443/80，超时 {1} 秒）。排查建议：确认网线与交换机已连通、BMC 与本机在同一网段、BMC 已启用 Redfish/HTTPS、防火墙放行 443/80；也可用 -Base 显式指定 BMC 地址。" -f $scannedText, $budget)
    }

    if ($cands.Count -gt 1) {
        $isInteractive = -not ($NonInteractive -or $env:H3C_NONINTERACTIVE -eq '1' -or [Console]::IsInputRedirected)
        $lines = @()
        for ($i = 0; $i -lt $cands.Count; $i++) {
            $line = ("  {0}) {1}（{2}）" -f ($i + 1), $cands[$i].Ip, $cands[$i].Vendor)
            # 能取到的型号/SN 一并展示，便于现场区分多台设备
            if (-not [string]::IsNullOrWhiteSpace([string]$cands[$i].Product)) { $line += (" 型号：{0}" -f $cands[$i].Product) }
            if (-not [string]::IsNullOrWhiteSpace([string]$cands[$i].Serial)) { $line += (" SN：{0}" -f $cands[$i].Serial) }
            $lines += $line
        }
        if (-not $isInteractive) {
            throw ("发现 {0} 台 BMC，非交互模式无法选择。请用 -Base 显式指定目标：`n{1}" -f $cands.Count, ($lines -join "`n"))
        }
        Write-Host '发现多台 BMC，请选择目标：'
        foreach ($line in $lines) { Write-Host $line }
        $choice = 0
        while ($true) {
            $answer = Read-Host ("请输入序号 1-{0}" -f $cands.Count)
            if ([int]::TryParse([string]$answer, [ref]$choice) -and $choice -ge 1 -and $choice -le $cands.Count) { break }
            Write-Host '输入无效，请重试'
        }
        $selected = $cands[$choice - 1]
        Save-HdmDiscoveryHit -Candidate $selected -User $User -SessionCachePath $SessionCachePath
        return $selected
    }

    Save-HdmDiscoveryHit -Candidate $cands[0] -User $User -SessionCachePath $SessionCachePath
    return $cands[0]
}

# Base 协议头归一：裸地址（10.0.0.12、10.0.0.12:8443、bmc.local）补 https://；
# 显式带协议头（http://、https:// 等）原样保留（测试/明文场景）；最后统一去掉末尾 '/'。
# H3C HDM 与中科可控默认都是 https，裸地址交给 curl 会走 http 被 301 跳到 https 而失败。
function ConvertTo-HdmBaseUrl {
    param([string]$Base)
    if ([string]::IsNullOrWhiteSpace($Base)) { return '' }
    $value = $Base.Trim()
    if ($value -notmatch '^[A-Za-z][A-Za-z0-9+.\-]*://') { $value = 'https://' + $value }
    return $value.TrimEnd('/')
}

# （内部）认证成功后解析统一资源路径写入 $script:RfRes；解析失败不阻断登录/使用。
function Complete-HdmConnection {
    try { $null = Resolve-RfResources } catch { }
}

# 连接 HDM：优先复用缓存的 Session Token；未命中/失效则 Basic 探测 /redfish/v1/ → 200 即 Basic；
# 401 / Basic 被拒 → Session 登录。
# 设置 $script:Base / $script:Token / $script:AuthMode；失败 throw。
# 缓存读写全部容错：任何缓存异常按“未命中/跳过写入”处理，不阻断登录。
# -Quiet：抑制本函数内的自动发现提示（供 -Json 等纯机器可读输出场景使用，避免提示混入 stdout）。
function Connect-HDM {
    param(
        [string]$Base = '',
        [Parameter(Mandatory = $true)][string]$User,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Pass,
        [switch]$NoSessionCache,
        [switch]$NonInteractive,
        [string]$SessionCachePath,
        [string[]]$Subnets,
        [scriptblock]$ProbeScript,
        [switch]$Quiet
    )
    # 未显式传 -Base：自动发现 BMC（显式传入时不做任何扫描/探测）
    if ([string]::IsNullOrWhiteSpace($Base)) {
        $endpoint = Resolve-HdmEndpoint -User $User -Pass $Pass -NonInteractive:$NonInteractive `
            -Subnets $Subnets -SessionCachePath $SessionCachePath -ProbeScript $ProbeScript
        $Base = $endpoint.Base
        if (-not $Quiet) { Write-Host ("已自动发现 BMC：{0}（{1}）" -f $endpoint.Ip, $endpoint.Vendor) }
    }
    # 裸地址补 https://（$script:Base 与缓存 key 都用归一后的值）
    $script:Base = ConvertTo-HdmBaseUrl $Base
    $script:BaseUser = $User
    $script:BasePass = $Pass
    $script:Token = $null
    $script:AuthMode = $null
    $script:BiosRegistryCache = $null
    $script:BiosRegistryAttempted = $null
    $script:RfRes = $null
    # 同进程切换设备时清理上一台设备的品牌/FRU 会话残留
    $script:BmcVendor = $null
    $script:BmcVendorDetail = $null
    $script:FruInfoPath = $null
    $script:FruAuthMode = $null
    Reset-IpmiFruSession

    # 会话缓存开关：-NoSessionCache 或 H3C_NO_SESSION_CACHE=1 完全关闭缓存
    $useCache = (-not $NoSessionCache) -and ($env:H3C_NO_SESSION_CACHE -ne '1')
    $cachePath = $null
    $cacheKey = $null
    if ($useCache) {
        try {
            $cachePath = Get-HdmSessionCachePath -Path $SessionCachePath
            $cacheKey = Get-HdmSessionCacheKey -Base $script:Base -User $User
        } catch {
            $useCache = $false
        }
    }

    # 缓存复用（优先于 Basic 探测）：先按 key 取 Token 验证会话，命中则免登录。
    #   200 → 复用会话并更新 lastOkUtc；401/403 → 删除条目；其他状态 → 保留条目并回退探测。
    #   任何缓存异常（损坏/权限/DPAPI 失败）一律视为未命中，不阻断后续流程。
    if ($useCache) {
        try {
            $entry = $null
            $cacheObj = Get-HdmSessionCache -Path $cachePath
            if ($cacheObj.Entries.ContainsKey($cacheKey)) { $entry = $cacheObj.Entries[$cacheKey] }
            $cachedToken = if ($null -ne $entry) { [string]$entry.token } else { '' }
            if (-not [string]::IsNullOrEmpty($cachedToken) -and (Test-HdmSessionEntryNotExpired $entry)) {
                $plainToken = ConvertFrom-HdmProtectedToken $cachedToken
                if (-not [string]::IsNullOrEmpty($plainToken)) {
                    $script:Token = $plainToken
                    $script:AuthMode = 'Session'
                    # 会话有效性校验用品牌无关集合端点；集合被禁（404）时回退传统成员端点。
                    $check = Invoke-CurlRaw -Method 'GET' -Path '/redfish/v1/Systems'
                    if ($check.Status -eq 404) {
                        $check = Invoke-CurlRaw -Method 'GET' -Path '/redfish/v1/Systems/1'
                    }
                    if ($check.Status -eq 200) {
                        try {
                            $nowUtc = (Get-Date).ToUniversalTime().ToString('o')
                            $entry.lastOkUtc = $nowUtc
                            $entry.updatedUtc = $nowUtc
                            Set-HdmSessionCacheEntry $cacheKey $entry -Path $cachePath
                        } catch { }
                        Complete-HdmConnection
                        return
                    }
                    if ($check.Status -eq 401 -or $check.Status -eq 403) {
                        try { Remove-HdmSessionCacheEntry $cacheKey -Path $cachePath } catch { }
                    }
                    $script:Token = $null
                    $script:AuthMode = $null
                }
            }
        } catch {
            $script:Token = $null
            $script:AuthMode = $null
        }
    }

    $cred = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("${User}:${Pass}"))
    $probe = Invoke-CurlRaw -Method 'GET' -Path '/redfish/v1/' -BasicCred $cred
    if ($probe.Status -eq -1) {
        throw "HDM 连接失败：$($probe.Body)"
    }
    # 根资源 200 只说明服务可达——部分 HDM（含现场这台）根服务不做鉴权，错误密码也返回 200；
    # 必须再用 Basic 读一个受保护资源验证凭据：
    #   200 → Basic 认证成立；401 → 凭据被拒（密码错误/账号锁定/需 Session），转 Session 登录；
    #   其余状态 → 视为 Basic 不可用，同样转 Session 登录（登录失败时给出明确错误）。
    if ($probe.Status -eq 200) {
        # 品牌无关探测：GET /redfish/v1/Systems（标准集合，所有品牌 200/401/403）；
        # 集合被禁（404）的设备回退 /redfish/v1/Systems/1，保持对旧固件的兼容。
        $verify = Invoke-CurlRaw -Method 'GET' -Path '/redfish/v1/Systems' -BasicCred $cred
        if ($verify.Status -eq 404) {
            $verify = Invoke-CurlRaw -Method 'GET' -Path '/redfish/v1/Systems/1' -BasicCred $cred
        }
        if ($verify.Status -eq 200) {
            $script:AuthMode = 'Basic'
            if ($useCache) {
                # Basic 设备写空 Token 条目：下次连接不再尝试 Token 复用
                try {
                    Remove-HdmReplacedSession -CachePath $cachePath -Key $cacheKey -NewSessionId ''
                    $nowUtc = (Get-Date).ToUniversalTime().ToString('o')
                    $vendor = if ($script:BmcVendor) { [string]$script:BmcVendor } else { 'Unknown' }
                    Set-HdmSessionCacheEntry $cacheKey @{
                        base = $script:Base; user = $User; vendor = $vendor
                        token = ''; sessionId = ''; expiresUtc = $null
                        updatedUtc = $nowUtc; lastOkUtc = $nowUtc
                    } -Path $cachePath
                } catch { }
            }
            Complete-HdmConnection
            return
        }
    } elseif ($probe.Status -ne 401) {
        throw "HDM 连接失败：GET /redfish/v1/ 返回 HTTP $($probe.Status)"
    }

    # probe 401（根要求鉴权）或 Basic 验证失败（根开放但资源拒绝 Basic）→ Session 登录
    $loginJson = @{ UserName = $User; Password = $Pass } | ConvertTo-Json -Compress
    $login = Invoke-CurlRaw -Method 'POST' -Path '/redfish/v1/SessionService/Sessions' -Json $loginJson -BasicCred $cred
    if ($login.Status -eq 201) {
        $token = $null
        foreach ($line in ($login.Headers -split "\r?\n")) {
            if ($line -match '(?i)^X-Auth-Token:\s*(.+)$') { $token = $Matches[1].Trim(); break }
        }
        if ($token) {
            $script:Token = $token
            $script:AuthMode = 'Session'
            if ($useCache) {
                try {
                    # 会话资源路径取登录响应 Location 头；绝对 URL 归一化为 PathAndQuery
                    $newSessionId = ''
                    foreach ($line in ($login.Headers -split "\r?\n")) {
                        if ($line -match '(?i)^Location:\s*(.+)$') { $newSessionId = $Matches[1].Trim(); break }
                    }
                    $newSessionId = ConvertTo-HdmSessionPath $newSessionId
                    # SessionTimeout（缺失/读取失败用 1800 秒）；expiresUtc = now + timeout - 60
                    $timeoutSeconds = 1800
                    try {
                        $ss = Invoke-CurlRaw -Method 'GET' -Path '/redfish/v1/SessionService'
                        if ($ss.Status -eq 200 -and -not [string]::IsNullOrWhiteSpace($ss.Body)) {
                            $ssObj = $ss.Body | ConvertFrom-Json
                            $parsed = 0
                            if ($null -ne $ssObj.SessionTimeout -and [int]::TryParse([string]$ssObj.SessionTimeout, [ref]$parsed) -and $parsed -gt 60) {
                                $timeoutSeconds = $parsed
                            }
                        }
                    } catch { }
                    $nowUtc = (Get-Date).ToUniversalTime()
                    $expiresUtc = $nowUtc.AddSeconds($timeoutSeconds - 60).ToString('o')

                    # 替换旧条目时先 DELETE 旧会话（失败忽略）
                    Remove-HdmReplacedSession -CachePath $cachePath -Key $cacheKey -NewSessionId $newSessionId

                    $vendor = if ($script:BmcVendor) { [string]$script:BmcVendor } else { 'Unknown' }
                    Set-HdmSessionCacheEntry $cacheKey @{
                        base = $script:Base; user = $User; vendor = $vendor
                        token = (ConvertTo-HdmProtectedToken $token); sessionId = $newSessionId
                        expiresUtc = $expiresUtc
                        updatedUtc = $nowUtc.ToString('o'); lastOkUtc = $nowUtc.ToString('o')
                    } -Path $cachePath
                } catch { }
            }
            Complete-HdmConnection
            return
        }
        throw "HDM 登录失败：Session 响应缺少 X-Auth-Token（HTTP 201）"
    }
    if ($login.Status -eq 401 -or $login.Status -eq 403) {
        throw "认证失败：账号或密码错误，或账号被锁定/禁用（HTTP $($login.Status)）。请在 HDM Web 确认账号密码；多次输错可能触发锁定，需在 HDM Web 解锁后重试。"
    }
    if ($login.Status -eq -1) {
        throw "HDM 登录失败：无法连接 $($script:Base)（$($login.Body)）"
    }
    throw "HDM 登录失败：Basic 探测/验证未通过，Session 登录 HTTP $($login.Status)。响应：$($login.Body)"
}

# 通用请求：返回解析后对象或 $null；>=400 时 throw（含响应体）。
# -Headers：可选附加请求头（如 If-Match），经 Invoke-CurlRaw 的临时头文件下发（PS5.1 -H 会吞内嵌双引号）。
function Invoke-Rf {
    param(
        [Parameter(Mandatory = $true)][string]$Method,
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$Json = '',
        [string[]]$Headers = @()
    )
    $resp = Invoke-CurlRaw -Method $Method -Path $Path -Json $Json -Headers $Headers
    if ($resp.Status -eq -1) {
        throw "无法连接 $($script:Base)$Path：$($resp.Body)"
    }
    if ($resp.Status -ge 400) {
        throw "Redfish 请求失败：$Method $Path -> HTTP $($resp.Status)。响应：$($resp.Body)"
    }
    if ($resp.Status -eq 204) { return $null }
    if ($resp.Body) {
        try { return ($resp.Body | ConvertFrom-Json) } catch { return $resp.Body }
    }
    return $null
}

function Get-Rf {
    param([Parameter(Mandatory = $true)][string]$Path)
    Invoke-Rf -Method 'GET' -Path $Path
}

function Patch-Rf {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Json,
        [string[]]$Headers = @()
    )
    Invoke-Rf -Method 'PATCH' -Path $Path -Json $Json -Headers $Headers
}

function Post-Rf {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$Json = ''
    )
    Invoke-Rf -Method 'POST' -Path $Path -Json $Json
}

# 读取资源当前 ETag（弱校验值原样返回，含 W/ 与双引号，如 W/"1797052706"）。
# 用于需 If-Match 的条件写：真机缺 If-Match 返回 412，且每次成功 PATCH 后 ETag 变化，写前须重读。
# 连接失败/无 ETag 头 → 返回 ''（不 throw），由调用方决定是否跳过 If-Match。
function Get-RfEtag {
    param([Parameter(Mandatory = $true)][string]$Path)
    $resp = Invoke-CurlRaw -Method 'GET' -Path $Path
    if ($resp.Status -eq -1 -or [string]::IsNullOrWhiteSpace([string]$resp.Headers)) { return '' }
    $m = [regex]::Match([string]$resp.Headers, '(?im)^ETag:\s*(.+?)\s*$')
    if ($m.Success) { return $m.Groups[1].Value.Trim() }
    return ''
}

# BIOS 属性注册表动态发现（Task 5 起委托 Resolve-BiosRegistry，见 H3C-Brand-Lib.ps1）。
# H3C 保留既有请求顺序与降级策略（现场反馈"网络请求慢"+ 盲发 400）：
#   1) 已知可用 id BiosAttributeRegistryH65.5.97 优先（R4930 G5 实测可达），再试
#      Bios.AttributeRegistry（权威，换型号/BIOS 版本兜底）；
#   2) 每个候选：GET /Registries/{id}（直接返回注册表或 MessageRegistryFile 壳）→ 壳则跟随
#      Location 取本体；再 GET /Registries/{id}.json（真机注册表本体 URI）；
#   3) 以上都未命中才枚举 /Registries 集合成员（最多 3 个）。其他品牌按 profile 候选链
#      （含 RegistryStore / schemas 变体，仅在 profile 声明时探测）。
# 判定注册表支持数组与对象两种 Attributes 结构。全部失败 → 返回 $null（绝不 throw），由调用方回退
# 内置参考表。成功后缓存本次会话；失败也标记本会话不再重试。支持传 -BiosDoc 复用已读到的 Bios 文档。

# 判定响应对象是否为有效 BIOS 注册表并返回本体（支持直接本体 / MessageRegistryFile 壳跟随
# Location[].Uri|ArchiveUri|PublicationUri；Attributes 支持数组格式（AttributeName）与对象格式（属性名））。
# 品牌无关：只要求 RegistryEntries.Attributes 非空。无效返回 $null。
function Resolve-RegistryDoc {
    param($Doc, [int]$Depth = 0)
    if ($null -eq $Doc -or $Depth -gt 3) { return $null }
    if ($Doc -is [string]) { return $null }
    $entries = Get-JsonPropertyValue -Object $Doc -Name 'RegistryEntries'
    if ($null -eq $entries) {
        $locations = @(Get-JsonPropertyValue -Object $Doc -Name 'Location')
        foreach ($loc in $locations) {
            if ($null -eq $loc) { continue }
            foreach ($name in @('Uri', 'ArchiveUri', 'PublicationUri')) {
                $uri = Get-JsonPropertyValue -Object $loc -Name $name
                if ($null -eq $uri -or [string]::IsNullOrWhiteSpace([string]$uri)) { continue }
                $target = $null
                try { $target = Get-Rf -Path ([string]$uri) } catch { $target = $null }
                if ($null -eq $target) { continue }
                $checked = Resolve-RegistryDoc -Doc $target -Depth ($Depth + 1)
                if ($null -ne $checked) { return $checked }
            }
        }
        return $null
    }
    $attrs = Get-JsonPropertyValue -Object $entries -Name 'Attributes'
    if ($null -eq $attrs) { return $null }
    $nonEmpty = $false
    if ($attrs -is [System.Array]) {
        if (@($attrs).Count -gt 0) { $nonEmpty = $true }
    } elseif ($null -ne $attrs.PSObject -and @($attrs.PSObject.Properties).Count -gt 0) {
        $nonEmpty = $true
    }
    if ($nonEmpty) { return $Doc }
    return $null
}

# 对候选 id 尝试取注册表本体：GET /Registries/{id}（直接或壳跟随）→ GET /Registries/{id}.json。
# 命中返回注册表本体；未命中返回 $null。
function Get-RegistryForId {
    param([string]$Id)
    $reg = $null
    try { $reg = Resolve-RegistryDoc (Get-Rf -Path ("/redfish/v1/Registries/{0}" -f $Id)) } catch { $reg = $null }
    if ($null -ne $reg) { return $reg }
    try { $reg = Resolve-RegistryDoc (Get-Rf -Path ("/redfish/v1/Registries/{0}.json" -f $Id)) } catch { $reg = $null }
    return $reg
}

function Get-BiosRegistry {
    param([AllowNull()]$BiosDoc = $null)
    if ($null -ne $script:BiosRegistryCache) { return $script:BiosRegistryCache }
    # 已尝试过且未命中 → 本次会话不再重试（避免对慢 HDM 反复探测），回退内置参考表
    if ($script:BiosRegistryAttempted) { return $null }
    $script:BiosRegistryAttempted = $true
    try {
        # 委托统一解析器：H3C 保留“已知 id → AttributeRegistry → 枚举最多 3 个成员”的请求顺序；
        # 其他品牌按 profile 候选链（§5.2）。命中后由 Resolve-BiosRegistry 写入缓存。
        return (Resolve-BiosRegistry -Resources $script:RfRes -BiosDoc $BiosDoc)
    } catch {
        # 任何意外失败都不 throw
        return $null
    }
}

# 返回 BIOS 属性允许值：注册表命中返回该属性 Value.ValueName 列表；未知/注册表缺失返回 @()。
# Attributes 兼容数组格式（真机：AttributeName+Value）与对象格式（mock：属性名=Value 列表）。
function Get-AllowedValues {
    param([Parameter(Mandatory = $true)][string]$Name)
    $reg = Get-BiosRegistry
    if ($null -eq $reg -or $null -eq $reg.RegistryEntries -or $null -eq $reg.RegistryEntries.Attributes) {
        return @()
    }
    $attrs = $reg.RegistryEntries.Attributes
    if ($attrs -is [System.Array]) {
        # 真机格式：数组，元素含 AttributeName + Value（[{ValueName}]）
        $item = @($attrs | Where-Object { $null -ne $_.AttributeName -and $_.AttributeName -eq $Name } | Select-Object -First 1)
        if ($item.Count -eq 0 -or $null -eq $item[0].Value) { return @() }
        return @($item[0].Value | ForEach-Object { $_.ValueName } | Where-Object { $null -ne $_ })
    }
    # mock 格式：对象，属性名=字段名，值为 [{ValueName}] 列表
    $prop = $attrs.PSObject.Properties | Where-Object { $_.Name -eq $Name } | Select-Object -First 1
    if ($null -eq $prop) { return @() }
    return @($prop.Value | ForEach-Object { $_.ValueName } | Where-Object { $null -ne $_ })
}

# 内置参考表（H3C 文档核实值）：注册表发现失败时回退用。未知属性返回 @()。
function Get-ReferenceAllowed {
    param([Parameter(Mandatory = $true)][string]$Name)
    if ($Name -like 'BootOrder[1-4]') {
        return @('Hard Disk', 'Network', 'CD/DVD', 'Other Device', 'Disabled')
    }
    if ($Name -like 'XHCI*') {
        return @('Auto', 'Enabled', 'Disabled')
    }
    switch ($Name) {
        'CorePerformanceBoost'   { return @('Auto', 'Disabled') }
        'Memoryinterleaving'     { return @('Auto', 'Socket', 'Die', 'Channel', 'None') }
        'Channelinterleavinghash' { return @('Auto', 'Enabled', 'Disabled') }
        'Memoryinterleavingsize' { return @('Auto', '256 Bytes', '512 Bytes', '1 KB', '2 KB') }
        'DeterminismSlider'      { return @('Auto', 'Power', 'Performance') }
        'TerminalType'           { return @('AUTO', 'VT100', 'ANSI', 'VT-UTF8') }
        'IOMMU'                  { return @('Auto', 'Enabled', 'Disabled') }
        'RDSEEDandRDRANDControl' { return @('Auto', 'Enabled', 'Disabled') }
        default                  { return @() }
    }
}

# 改前校验：值在允许值内（大小写不敏感）→ $true。
# 允许值来源：注册表优先；注册表缺失或属性不在注册表中 → 回退内置参考表；两者皆无 → $false。
function Test-ValueAllowed {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Value
    )
    $allowed = Get-AllowedValues -Name $Name
    if (@($allowed).Count -eq 0) {
        $allowed = Get-ReferenceAllowed -Name $Name
    }
    return (@($allowed) -contains $Value)
}

# 布尔确认：优先读 $env:H3C_AUTO_YES（Y/N），否则 Read-Host 交互输入。
function Read-YesNo {
    param([string]$Prompt = '确认？(Y/N)')
    $auto = $env:H3C_AUTO_YES
    if ($auto) {
        $auto = $auto.Trim()
        if ($auto -eq 'Y') { return $true }
        if ($auto -eq 'N') { return $false }
    }
    $answer = Read-Host -Prompt $Prompt
    return ($answer -match '^(?i:Y|YES)$')
}

# 加载共享清单 bios-targets.json（单一事实源）。
# 返回 manifest 对象 {bios, accounts, account_policy, bmc_network}；
# 文件不存在 / JSON 解析失败 / 缺必需字段 → throw（带清晰消息）。
function Get-Manifest {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "清单文件不存在：$Path"
    }
    $json = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    $manifest = $null
    try {
        $manifest = $json | ConvertFrom-Json
    } catch {
        throw "清单 JSON 解析失败：$Path（$($_.Exception.Message)）"
    }
    if ($null -eq $manifest) {
        throw "清单内容为空：$Path"
    }
    foreach ($k in @('bios', 'accounts', 'account_policy', 'bmc_network')) {
        if ($null -eq $manifest.$k) {
            throw "清单 $Path 缺少必需字段 '$k'"
        }
    }
    $bios = @($manifest.bios)
    for ($i = 0; $i -lt $bios.Count; $i++) {
        foreach ($f in @('field', 'target', 'mode')) {
            if ($null -eq $bios[$i].$f) {
                throw "清单 $Path bios[$i] 缺少必需字段 '$f'"
            }
        }
        if ($null -ne $bios[$i].prereq) {
            foreach ($f in @('field', 'target')) {
                if ($null -eq $bios[$i].prereq.$f) {
                    throw "清单 $Path bios[$i].prereq 缺少必需字段 '$f'"
                }
            }
        }
    }
    $accs = @($manifest.accounts)
    for ($i = 0; $i -lt $accs.Count; $i++) {
        foreach ($f in @('username', 'mode')) {
            if ($null -eq $accs[$i].$f) {
                throw "清单 $Path accounts[$i] 缺少必需字段 '$f'"
            }
        }
    }
    return $manifest
}

# 生成变更计划：PSCustomObject[]，每行 {Key,Field,Current,Target,Action,Note,Mode}。
# 判定规则（顺序）：
#   1. 当前值取 $Current.$field（字段不存在时看 $Settings）；
#   2. 字段在 Current 中不存在 → skip-unsupported（若 Settings 中该字段=目标值则 skip-satisfied）；
#   3. prereq：前置字段真实存在且允许值含目标值、且尚未满足 → 先插入一行前置项（Key=prereq-<field>，Action=change）；
#   4. target 合法性：允许值非空且不含 target → 用 fallback（否则 skip-invalid）；允许值空 → 按目标提交（Note 标注）；
#   5. 当前值 = 目标值（大小写不敏感，对比原始 target）→ skip-satisfied；Settings 待生效值=目标值 → skip-satisfied；
#   6. 其余 → change。
# 每行带 Mode（=manifest 的 mode）；mode=confirm 的行在 Note 标注"默认不写入（-IncludeConfirm 时写入）"。
function New-BiosPlan {
    param(
        [Parameter(Mandatory = $true)]$Manifest,
        [Parameter(Mandatory = $true)][AllowNull()]$Current,
        [Parameter(Mandatory = $true)][AllowNull()]$Settings,
        [Parameter(Mandatory = $true)][AllowNull()][hashtable]$Allowed
    )
    $rows = @()
    foreach ($item in @($Manifest.bios)) {
        $field = [string]$item.field
        $mode = if ($null -ne $item.mode) { [string]$item.mode } else { 'change' }
        $itemStatus = [string]$item.status
        $origTarget = [string]$item.target
        $target = $origTarget
        $hasInCurrent = ($null -ne $Current -and $Current.PSObject.Properties.Name -contains $field)
        $hasInSettings = ($null -ne $Settings -and $Settings.PSObject.Properties.Name -contains $field)
        $curVal = $null
        if ($hasInCurrent) { $curVal = $Current.$field }
        elseif ($hasInSettings) { $curVal = $Settings.$field }

        $allowedKnown = ($null -ne $Allowed -and $Allowed.ContainsKey($field) -and @($Allowed[$field]).Count -gt 0)
        $allowedList = @()
        if ($allowedKnown) { $allowedList = @($Allowed[$field]) }

        $noteParts = @()

        # rule 2：字段不在 Current → skip-unsupported
        if (-not $hasInCurrent) {
            if ($hasInSettings -and ($Settings.$field -ieq $origTarget)) {
                $rows += [pscustomobject]@{
                    Key = $item.key; Field = $field; Current = $curVal; Target = $origTarget
                    Action = 'skip-satisfied'; Note = "当前 Attributes 无该字段，待生效值已满足（$($Settings.$field) = $origTarget）"; Mode = $mode
                    Status = $itemStatus
                }
            } else {
                $rows += [pscustomobject]@{
                    Key = $item.key; Field = $field; Current = $curVal; Target = $origTarget
                    Action = 'skip-unsupported'; Note = "字段 $field 不存在于当前 Attributes，无法判定"; Mode = $mode
                    Status = $itemStatus
                }
            }
            continue
        }

        # rule 3：prereq（仅当前置字段真实存在且允许值含目标值时才生效）
        if ($null -ne $item.prereq) {
            $pf = [string]$item.prereq.field
            $pt = [string]$item.prereq.target
            $pfInCurrent = $Current.PSObject.Properties.Name -contains $pf
            $pfInSettings = ($null -ne $Settings -and $Settings.PSObject.Properties.Name -contains $pf)
            $pfAllowedKnown = ($null -ne $Allowed -and $Allowed.ContainsKey($pf) -and @($Allowed[$pf]).Count -gt 0)
            $pfTargetAllowed = ($pfAllowedKnown -and (@($Allowed[$pf]) -contains $pt))
            $pfCur = $null
            if ($pfInCurrent) { $pfCur = $Current.$pf }
            elseif ($pfInSettings) { $pfCur = $Settings.$pf }
            $pfSatisfied = ($null -ne $pfCur -and $pfCur -ieq $pt) -or ($pfInSettings -and $Settings.$pf -ieq $pt)
            if (($pfInCurrent -or $pfInSettings -or $pfAllowedKnown) -and $pfTargetAllowed -and -not $pfSatisfied) {
                $rows += [pscustomobject]@{
                    Key = "prereq-$pf"; Field = $pf; Current = $pfCur; Target = $pt
                    Action = 'change'; Note = "前置项：$pf 需先置为 $pt"; Mode = $mode
                    Status = $itemStatus
                }
            }
        }

        # rule 4：target 合法性与 fallback
        if ($allowedKnown -and -not ($allowedList -contains $target)) {
            if ($null -ne $item.fallback -and ([string]$item.fallback).Length -gt 0) {
                $target = [string]$item.fallback
                $noteParts += "目标值 $origTarget 不在允许值内，已用 fallback $target"
                if ($item.fallbackNote) { $noteParts += [string]$item.fallbackNote }
            } else {
                $rows += [pscustomobject]@{
                    Key = $item.key; Field = $field; Current = $curVal; Target = $origTarget
                    Action = 'skip-invalid'
                    Note = "目标值 $origTarget 不合法（不在允许值内：$($allowedList -join ' | ')）；无 fallback，跳过，建议调整清单目标值或配置 fallback"
                    Mode = $mode
                    Status = $itemStatus
                }
                continue
            }
        } elseif (-not $allowedKnown) {
            $noteParts += '允许值未知，按目标提交'
        }

        # rule 5：当前值 = 原始目标 → skip-satisfied；Settings 待生效值 = 目标值 → 不重复提交
        if ($null -ne $curVal -and $curVal -ieq $origTarget) {
            $rows += [pscustomobject]@{
                Key = $item.key; Field = $field; Current = $curVal; Target = $origTarget
                Action = 'skip-satisfied'; Note = "当前值已满足（$curVal = $origTarget）"; Mode = $mode
                Status = $itemStatus
            }
            continue
        }
        if ($hasInSettings -and ($Settings.$field -ieq $origTarget)) {
            $rows += [pscustomobject]@{
                Key = $item.key; Field = $field; Current = $curVal; Target = $origTarget
                Action = 'skip-satisfied'; Note = "待生效值已为目标值（$($Settings.$field) = $origTarget），等待重启生效"; Mode = $mode
                Status = $itemStatus
            }
            continue
        }

        # rule 6：change
        $rows += [pscustomobject]@{
            Key = $item.key; Field = $field; Current = $curVal; Target = $target
            Action = 'change'; Note = ($noteParts -join '；'); Mode = $mode
            Status = $itemStatus
        }
    }
    # confirm 标注：confirm 项默认不写入，仅 -IncludeConfirm 时写入（Task 4 据此决定）
    foreach ($r in $rows) {
        if ($r.Mode -eq 'confirm') {
            if ($r.Status -eq 'needs-confirm') {
                # needs-confirm 行无条件不写（Apply 即便 -IncludeConfirm 也跳过）
                $suffix = '品牌映射待确认，不写入'
            } else {
                $suffix = 'confirm 项默认不写入（-IncludeConfirm 时写入）'
                if ($r.Action -eq 'change') { $suffix = 'mode=confirm：' + $suffix }
            }
            if ($r.Note) { $r.Note = $r.Note + '；' + $suffix } else { $r.Note = $suffix }
        }
    }
    return @($rows)
}

# 只读核对判定（设计 4.8）：返回 通过 | 已提交待重启 | 不符合 | 查询失败。
# 规则：Current 为 $null 或空字符串（字段不存在/资源不可读）→ 查询失败；
#       Current -ieq Target → 通过；Pending -ieq Target → 已提交待重启；否则 不符合。
# 注：PS5.1 中 [AllowNull()][string] 绑定 $null 会转为空串，故 $null 与空串一并判定为缺失。
# 需确认 / 不适用 由调用方按业务上下文判定，不在此函数内。
function Get-Verdict {
    param(
        [AllowNull()][string]$Current,
        [AllowNull()][string]$Pending,
        [Parameter(Mandatory = $true)][string]$Target
    )
    if ($null -eq $Current -or ([string]$Current).Length -eq 0) { return '查询失败' }
    if ($Current -ieq $Target) { return '通过' }
    if ($null -ne $Pending -and ([string]$Pending).Length -gt 0 -and $Pending -ieq $Target) { return '已提交待重启' }
    return '不符合'
}

# 账号/密码策略品牌钩子上下文：仅暴露 $Ctx 约定字段，钩子不得读写 $script:Base 等核心全局变量。
function New-RfAccountHookContext {
    param([string]$Brand)
    $caps = @{}
    if ($null -ne $script:RfRes -and $null -ne $script:RfRes.Capabilities) { $caps = $script:RfRes.Capabilities }
    return [pscustomobject]@{
        Brand        = $Brand
        Resources    = $script:RfRes
        Capabilities = $caps
        Base         = $script:Base
        User         = $script:BaseUser
        Pass         = $script:BasePass
        Get          = { param($p) Get-Rf -Path $p }
        Patch        = { param($p, $j) Patch-Rf -Path $p -Json $j }
        Post         = { param($p, $j) Post-Rf -Path $p -Json $j }
        Sleep        = { param($s) Start-Sleep -Seconds $s }
    }
}

# 取当前 $script:RfRes 的品牌名（未连接/未解析时返回空串）。
function Get-RfCurrentBrandName {
    if ($null -ne $script:RfRes) {
        $b = Get-JsonPropertyValue -Object $script:RfRes -Name 'Brand'
        if ($null -ne $b) { return [string]$b }
    }
    return ''
}

# 账号列表：读 $script:RfRes.Accounts 解析出的集合（Dell 在 Manager 下，其他品牌在根），
# 逐个 GET 成员取 {Id,UserName,RoleId,Enabled}。未连接/未解析时回退根集合，保持旧行为。
function Get-AccountList {
    $accountsPath = ''
    if ($null -ne $script:RfRes) {
        $v = Get-JsonPropertyValue -Object $script:RfRes -Name 'Accounts'
        if ($null -ne $v) { $accountsPath = [string]$v }
    }
    if ([string]::IsNullOrWhiteSpace($accountsPath)) { $accountsPath = '/redfish/v1/AccountService/Accounts' }
    $coll = Get-Rf $accountsPath
    if ($null -eq $coll) { return @() }
    $result = @()
    foreach ($m in @($coll.Members)) {
        $oid = $m.'@odata.id'
        if (-not $oid) { continue }
        $acc = Get-Rf ([string]$oid)
        $result += [pscustomobject]@{
            Id       = $acc.Id
            UserName = $acc.UserName
            RoleId   = $acc.RoleId
            Enabled  = $acc.Enabled
        }
    }
    return $result
}

# 标准品牌（非 H3C）密码策略关闭：RfRes.PasswordPolicy → AccountService OEM/内嵌 → profile SetPasswordPolicy 钩子。
# 全部不可用时写入手动步骤到 $script:LastComplexityManualSteps（调用方提示，不阻断账号创建）。
function Invoke-RfStandardPasswordComplexityDisable {
    param([string]$Brand)
    $script:LastComplexityError = ''
    $script:LastComplexityManualSteps = ''
    # 仅复杂度语义字段：通用 Enabled / PasswordPolicyEnabled 可能关闭整个密码策略，禁止作为标准品牌候选。
    $fieldCandidates = @('PasswordComplexityCheck', 'RequireComplexity', 'ComplexityEnabled',
                         'EnableComplexity', 'PasswordComplexityEnabled', 'PasswordStrengthCheck',
                         'PasswordComplexityCheckEnabled')
    $manual = '密码复杂度校验无法通过 API 关闭，请通过 BMC Web 界面手动关闭（账号/安全 → 密码策略 → 复杂度校验）；账号创建仍会继续'

    # 1) 统一资源解析出的 PasswordPolicy 端点优先
    $ppPath = ''
    if ($null -ne $script:RfRes) {
        $v = Get-JsonPropertyValue -Object $script:RfRes -Name 'PasswordPolicy'
        if ($null -ne $v) { $ppPath = [string]$v }
    }
    if (-not [string]::IsNullOrWhiteSpace($ppPath)) {
        $pp = $null
        try { $pp = Get-Rf $ppPath } catch { $pp = $null }
        if ($null -ne $pp) {
            foreach ($f in $fieldCandidates) {
                if (($pp.PSObject.Properties.Name -contains $f) -and ($pp.$f -is [bool])) {
                    try {
                        $null = Patch-Rf -Path $ppPath -Json (@{ $f = $false } | ConvertTo-Json -Compress)
                        # 写后读回：仅当确认已为 false 才算成功；否则记录原因并继续后续候选。
                        $back = $null
                        try { $back = Get-Rf $ppPath } catch { $back = $null }
                        $present = ($null -ne $back -and ($back.PSObject.Properties.Name -contains $f))
                        if ($present -and $back.$f -eq $false) { return $true }
                        if (-not $present) { $script:LastComplexityError = "PATCH $ppPath 返回成功，但读回未返回 $f，无法确认已关闭" }
                        else { $script:LastComplexityError = "PATCH $ppPath 返回成功但读回 $f 仍为 $($back.$f)" }
                    } catch {
                        $script:LastComplexityError = $_.Exception.Message
                    }
                }
            }
        }
    }

    # 2) AccountService 内嵌 PasswordPolicy / OEM 复杂度字段
    $asPath = ''
    if ($null -ne $script:RfRes) {
        $v = Get-JsonPropertyValue -Object $script:RfRes -Name 'AccountService'
        if ($null -ne $v) { $asPath = [string]$v }
    }
    if (-not [string]::IsNullOrWhiteSpace($asPath)) {
        $as = $null
        try { $as = Get-Rf $asPath } catch { $as = $null }
        if ($null -ne $as) {
            if ($null -ne $as.PasswordPolicy) {
                $embeddedPath = $asPath.TrimEnd('/') + '/PasswordPolicy'
                if ($null -ne $as.PasswordPolicy.'@odata.id') { $embeddedPath = [string]$as.PasswordPolicy.'@odata.id' }
                foreach ($f in $fieldCandidates) {
                    if (($as.PasswordPolicy.PSObject.Properties.Name -contains $f) -and ($as.PasswordPolicy.$f -is [bool])) {
                        try {
                            $null = Patch-Rf -Path $embeddedPath -Json (@{ $f = $false } | ConvertTo-Json -Compress)
                            $back = $null
                            try { $back = Get-Rf $embeddedPath } catch { $back = $null }
                            $present = ($null -ne $back -and ($back.PSObject.Properties.Name -contains $f))
                            if ($present -and $back.$f -eq $false) { return $true }
                            if (-not $present) { $script:LastComplexityError = "PATCH $embeddedPath 返回成功，但读回未返回 $f，无法确认已关闭" }
                            else { $script:LastComplexityError = "PATCH $embeddedPath 返回成功但读回 $f 仍为 $($back.$f)" }
                        } catch {
                            $script:LastComplexityError = $_.Exception.Message
                        }
                    }
                }
            }
            if ($null -ne $as.Oem) {
                $oemFields = @('PasswordComplexityCheck', 'ComplexityEnabled', 'EnableComplexity',
                               'PasswordComplexityEnabled', 'PasswordComplexityCheckEnabled')
                foreach ($pn in $as.Oem.PSObject.Properties) {
                    $node = $pn.Value
                    if ($null -eq $node) { continue }
                    foreach ($f in $oemFields) {
                        if (($node.PSObject.Properties.Name -contains $f) -and ($node.$f -is [bool])) {
                            try {
                                $body = @{ Oem = @{ $pn.Name = @{ $f = $false } } } | ConvertTo-Json -Compress -Depth 6
                                $null = Patch-Rf -Path $asPath -Json $body
                                $back = $null
                                try { $back = Get-Rf $asPath } catch { $back = $null }
                                $backNode = $null
                                if ($null -ne $back -and $null -ne $back.Oem) { $backNode = $back.Oem.$($pn.Name) }
                                $present = ($null -ne $backNode -and ($backNode.PSObject.Properties.Name -contains $f))
                                if ($present -and $backNode.$f -eq $false) { return $true }
                                if (-not $present) { $script:LastComplexityError = "PATCH $asPath 返回成功，但读回 Oem.$($pn.Name).$f 缺失，无法确认已关闭" }
                                else { $script:LastComplexityError = "PATCH $asPath 返回成功但读回 Oem.$($pn.Name).$f 仍为 $($backNode.$f)" }
                            } catch {
                                $script:LastComplexityError = $_.Exception.Message
                            }
                        }
                    }
                }
            }
        }
    }

    # 4) XorcoreBMC 专用补充候选（来源：2026-12-14 xorcore-account-write D2；与子系统 B 的通用兜底候选合并时需去重）
    #    4a AccountService 顶层复杂度布尔（安全子集：仅 $fieldCandidates，不含 Enabled/PasswordPolicyEnabled）
    #    4b Oem.<节点>.PassWordRule.<字段>（OpenBMC 常见嵌套位置）
    if ($Brand -eq 'XorcoreBMC' -and -not [string]::IsNullOrWhiteSpace($asPath)) {
        $asX = $null
        try { $asX = Get-Rf $asPath } catch { $asX = $null }
        if ($null -ne $asX) {
            foreach ($f in $fieldCandidates) {
                if (($asX.PSObject.Properties.Name -contains $f) -and ($asX.$f -is [bool])) {
                    try {
                        $null = Patch-Rf -Path $asPath -Json (@{ $f = $false } | ConvertTo-Json -Compress)
                        $back = $null
                        try { $back = Get-Rf $asPath } catch { $back = $null }
                        $present = ($null -ne $back -and ($back.PSObject.Properties.Name -contains $f))
                        if ($present -and $back.$f -eq $false) { return $true }
                        if (-not $present) { $script:LastComplexityError = "PATCH $asPath 返回成功，但读回未返回 $f，无法确认已关闭" }
                        else { $script:LastComplexityError = "PATCH $asPath 返回成功但读回 $f 仍为 $($back.$f)" }
                    } catch { $script:LastComplexityError = $_.Exception.Message }
                }
            }
            if ($null -ne $asX.Oem) {
                foreach ($pn in $asX.Oem.PSObject.Properties) {
                    $node = $pn.Value
                    if ($null -eq $node) { continue }
                    if (-not ($node.PSObject.Properties.Name -contains 'PassWordRule')) { continue }
                    $rule = $node.PassWordRule
                    if ($null -eq $rule) { continue }
                    foreach ($f in $fieldCandidates) {
                        if (($rule.PSObject.Properties.Name -contains $f) -and ($rule.$f -is [bool])) {
                            try {
                                $body = @{ Oem = @{ $pn.Name = @{ PassWordRule = @{ $f = $false } } } } | ConvertTo-Json -Compress -Depth 6
                                $null = Patch-Rf -Path $asPath -Json $body
                                $back = $null
                                try { $back = Get-Rf $asPath } catch { $back = $null }
                                $backRule = $null
                                if ($null -ne $back -and $null -ne $back.Oem -and $null -ne $back.Oem.$($pn.Name) -and
                                    ($back.Oem.$($pn.Name).PSObject.Properties.Name -contains 'PassWordRule')) {
                                    $backRule = $back.Oem.$($pn.Name).PassWordRule
                                }
                                $present = ($null -ne $backRule -and ($backRule.PSObject.Properties.Name -contains $f))
                                if ($present -and $backRule.$f -eq $false) { return $true }
                                if (-not $present) { $script:LastComplexityError = "PATCH $asPath 返回成功，但读回 Oem.$($pn.Name).PassWordRule.$f 缺失，无法确认已关闭" }
                                else { $script:LastComplexityError = "PATCH $asPath 返回成功但读回 Oem.$($pn.Name).PassWordRule.$f 仍为 $($backRule.$f)" }
                            } catch { $script:LastComplexityError = $_.Exception.Message }
                        }
                    }
                }
            }
        }
    }

    # 3) 品牌钩子（HPE iLO / Dell iDRAC 等无法通过标准路径关闭时返回手动步骤）
    $ctx = New-RfAccountHookContext -Brand $Brand
    $hookResult = Invoke-RfBrandHook -Name 'SetPasswordPolicy' -Arguments @{ Brand = $Brand; Ctx = $ctx; Enabled = $false } -Default $null
    if ($null -ne $hookResult) {
        if ($hookResult -is [pscustomobject] -and $hookResult.Success -eq $true) { return $true }
        $hookMsg = ''
        if ($hookResult -is [pscustomobject]) {
            foreach ($w in @($hookResult.Warnings)) {
                if (-not [string]::IsNullOrWhiteSpace([string]$w)) { $hookMsg = [string]$w; break }
            }
            if ([string]::IsNullOrWhiteSpace($hookMsg) -and -not [string]::IsNullOrWhiteSpace([string]$hookResult.Error)) {
                $hookMsg = [string]$hookResult.Error
            }
        }
        if (-not [string]::IsNullOrWhiteSpace($hookMsg)) { $manual = $hookMsg }
    }

    # 手动步骤单独存放；$script:LastComplexityError 只保留真实 API 错误，避免拼成“API 返回：<手动步骤>”
    $script:LastComplexityManualSteps = $manual
    return $false
}

# 关闭密码复杂度校验：H3C（及品牌未知）走既有候选顺序（行为与消息不变）；
# 标准品牌先走 RfRes.PasswordPolicy，其次 AccountService OEM，再其次 profile 钩子；
# XorcoreBMC 走标准路径 + 品牌专用补充候选（来源：2026-12-14 xorcore-account-write D2）。
# 候选顺序（H3C）：
#   0. 6W104 文档标准路径：PATCH /redfish/v1/AccountService，
#      body {"Oem":{"Public":{"PassWordRule":{"PasswordComplexityCheckEnabled":false}}}}；
#      仅当响应中确实存在 Oem.Public.PassWordRule 子对象时才发 PATCH（不存在则跳过，不盲发）；
#      PATCH 成功后再 GET 读回 Oem.Public.PassWordRule.PasswordComplexityCheckEnabled 校验（读回 false 才算成功，
#      true 或字段缺失均记录原因并继续后续候选），PassWordRule 内其它已知布尔复杂度字段亦沿用同一嵌套结构依次尝试；
#   1. 旧探测：AccountService 响应顶层 / Oem 扩展的一层字段（1a~1d）；
#   2. 独立 PasswordPolicy 资源。
# 找到可写字段且（可验证时）读回为 false 即返回 $true；全部候选不可用返回 $false。
# 失败原因记录在 $script:LastComplexityError（供调用方现场定位）；探测与写入全程 try/catch，绝不 throw。
function Disable-PasswordComplexity {
    $script:LastComplexityError = ''
    $script:LastComplexityManualSteps = ''

    $brandName = Get-RfCurrentBrandName
    $isLegacyPath = ($brandName -eq 'H3C' -or [string]::IsNullOrWhiteSpace($brandName))
    if (-not $isLegacyPath) {
        return (Invoke-RfStandardPasswordComplexityDisable -Brand $brandName)
    }

    $fieldCandidates = @('Enabled', 'RequireComplexity', 'PasswordComplexityCheck',
                         'ComplexityEnabled', 'EnableComplexity', 'PasswordComplexityEnabled',
                         'PasswordStrengthCheck', 'PasswordPolicyEnabled')

    # 读取 AccountService 响应（候选 0/1 共用；失败则不尝试这两个候选）
    $as = $null
    try { $as = Get-Rf '/redfish/v1/AccountService' } catch { $as = $null }

    # 候选 0：6W104 标准路径 Oem.Public.PassWordRule（文档 2.9 节）。
    # 仅当响应中确实存在该子对象（属性名大小写不敏感，兼容 PassWordRule/PasswordRule）时才发 PATCH；
    # 节点不存在则完全跳过本候选，避免对旧设备/未暴露该路径的设备盲发 PATCH。
    if ($null -ne $as) {
        $rulePropName = $null
        if ($null -ne $as.Oem -and $null -ne $as.Oem.Public) {
            foreach ($pn in $as.Oem.Public.PSObject.Properties.Name) {
                if ($pn -eq 'PassWordRule') { $rulePropName = $pn; break }
            }
        }
        if ($null -ne $rulePropName) {
            $pwRule = $as.Oem.Public.$rulePropName
            # PasswordComplexityCheckEnabled 优先；PassWordRule 内其它已知布尔字段也按嵌套结构尝试
            $ruleFields = @('PasswordComplexityCheckEnabled')
            if ($null -ne $pwRule) {
                foreach ($f in $fieldCandidates) {
                    if (($ruleFields -notcontains $f) -and ($pwRule.PSObject.Properties.Name -contains $f) -and ($pwRule.$f -is [bool])) {
                        $ruleFields += $f
                    }
                }
            }
            foreach ($f in $ruleFields) {
                try {
                    $body = @{ Oem = @{ Public = @{ PassWordRule = @{ $f = $false } } } } | ConvertTo-Json -Compress -Depth 10
                    $null = Patch-Rf -Path '/redfish/v1/AccountService' -Json $body
                    # 读回校验：false → 成功；true 或字段缺失（$null）→ 记录原因并继续后续候选
                    $as2 = $null
                    try { $as2 = Get-Rf '/redfish/v1/AccountService' } catch { $as2 = $null }
                    $rule2 = $null
                    if ($null -ne $as2 -and $null -ne $as2.Oem -and $null -ne $as2.Oem.Public) {
                        foreach ($pn2 in $as2.Oem.Public.PSObject.Properties.Name) {
                            if ($pn2 -eq 'PassWordRule') { $rule2 = $as2.Oem.Public.$pn2; break }
                        }
                    }
                    $fieldPresent = $false
                    $readBack = $null
                    if ($null -ne $rule2 -and ($rule2.PSObject.Properties.Name -contains $f)) {
                        $fieldPresent = $true
                        $readBack = $rule2.$f
                    }
                    if ($fieldPresent -and $readBack -eq $false) { return $true }
                    if (-not $fieldPresent) {
                        $script:LastComplexityError = "PATCH /AccountService 返回成功，但读回未返回 $f，无法确认已关闭"
                    } else {
                        $script:LastComplexityError = "PATCH /AccountService 返回成功但读回 $f 仍为 true"
                    }
                } catch {
                    $script:LastComplexityError = $_.Exception.Message
                }
            }
        }
    }

    # 候选 1：AccountService 响应内的复杂度字段（旧探测）
    if ($null -ne $as) {
        # 1a. Oem 扩展（Public / H3C / 其他），含 PasswordComplexityCheck / ComplexityEnabled / 内嵌 PasswordPolicy
        if ($null -ne $as.Oem) {
            foreach ($oemNode in @('Public', 'H3C', 'H3c', 'Oem')) {
                $node = $as.Oem.$oemNode
                if ($null -ne $node) {
                    foreach ($f in @('PasswordComplexityCheck', 'ComplexityEnabled', 'EnableComplexity', 'PasswordComplexityEnabled', 'PasswordPolicy')) {
                        if ($node.PSObject.Properties.Name -contains $f) {
                            try {
                                $body = @{ Oem = @{ $oemNode = @{ $f = $false } } }
                                $null = Patch-Rf -Path '/redfish/v1/AccountService' -Json ($body | ConvertTo-Json -Compress -Depth 6)
                                return $true
                            } catch {
                                # PATCH 被拒 → 该候选不可用，继续下一候选
                                $script:LastComplexityError = $_.Exception.Message
                            }
                        }
                    }
                }
            }
        }
        # 1b. 顶层字段（布尔型复杂度开关）
        foreach ($f in $fieldCandidates) {
            if ($as.PSObject.Properties.Name -contains $f -and ($as.$f -is [bool])) {
                try {
                    $null = Patch-Rf -Path '/redfish/v1/AccountService' -Json (@{ $f = $false } | ConvertTo-Json -Compress)
                    return $true
                } catch {
                    # PATCH 被拒 → 该候选不可用，继续下一候选
                    $script:LastComplexityError = $_.Exception.Message
                }
            }
        }
        # 1c. 内嵌 PasswordPolicy 对象
        if ($null -ne $as.PasswordPolicy) {
            $pp = $as.PasswordPolicy
            $ppPath = if ($pp.'@odata.id') { [string]$pp.'@odata.id' } else { '/redfish/v1/AccountService/PasswordPolicy' }
            foreach ($f in $fieldCandidates) {
                if ($pp.PSObject.Properties.Name -contains $f -and ($pp.$f -is [bool])) {
                    try {
                        $null = Patch-Rf -Path $ppPath -Json (@{ $f = $false } | ConvertTo-Json -Compress)
                        return $true
                    } catch {
                        # PATCH 被拒 → 该候选不可用，继续下一候选字段
                        $script:LastComplexityError = $_.Exception.Message
                    }
                }
            }
        }
        # 1d. 嵌套 PATCH：{PasswordPolicy:{Enabled:false}}（部分实现只认嵌套结构）
        if ($as.PSObject.Properties.Name -contains 'PasswordPolicy') {
            try {
                $null = Patch-Rf -Path '/redfish/v1/AccountService' -Json '{"PasswordPolicy":{"Enabled":false}}'
                return $true
            } catch {
                # PATCH 被拒 → 该候选不可用，继续下一候选
                $script:LastComplexityError = $_.Exception.Message
            }
        }
    }
    # 候选 2：独立 PasswordPolicy 资源
    $pp = $null
    try { $pp = Get-Rf '/redfish/v1/AccountService/PasswordPolicy' } catch { $pp = $null }
    if ($null -ne $pp) {
        foreach ($f in $fieldCandidates) {
            if ($pp.PSObject.Properties.Name -contains $f -and ($pp.$f -is [bool])) {
                try {
                    $null = Patch-Rf -Path '/redfish/v1/AccountService/PasswordPolicy' -Json (@{ $f = $false } | ConvertTo-Json -Compress)
                    return $true
                } catch {
                    # PATCH 被拒 → 该候选不可用，继续下一候选字段
                    $script:LastComplexityError = $_.Exception.Message
                }
            }
        }
    }
    return $false
}

# 从本地密码文件读取账号密码（默认工具根目录 passwords.json，可用 -PasswordFile 指定其他路径）。
# 文件格式：{"admin":"...","taobao":"..."}。文件缺失/账号不存在/解析失败 → 返回 $null（调用方回退交互输入）。
function Get-LocalPassword {
    param(
        [Parameter(Mandatory = $true)][string]$Username,
        [string]$PasswordFile
    )
    if (-not $PasswordFile) {
        # 本库位于 scripts/ 下，默认密码文件在工具根目录（上级目录）
        $cand = Join-Path (Split-Path -Parent $PSScriptRoot) 'passwords.json'
        if (Test-Path -LiteralPath $cand -PathType Leaf) { $PasswordFile = $cand }
        else { return $null }
    }
    if (-not (Test-Path -LiteralPath $PasswordFile -PathType Leaf)) { return $null }
    try {
        $json = Get-Content -LiteralPath $PasswordFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($null -ne $json -and $null -ne $json.$Username) { return [string]$json.$Username }
    } catch { }
    return $null
}

# 读取 BMC 密码策略最小长度；优先 $script:RfRes.PasswordPolicy，其次 AccountService 内嵌 PasswordPolicy，
# 最后回退旧固定端点。读取失败/字段缺失回退 8。用于改密前校验，避免盲发被 400。
function Get-PasswordMinLength {
    $min = 8
    $paths = New-Object System.Collections.ArrayList
    if ($null -ne $script:RfRes) {
        $v = Get-JsonPropertyValue -Object $script:RfRes -Name 'PasswordPolicy'
        if ($null -ne $v -and -not [string]::IsNullOrWhiteSpace([string]$v)) { [void]$paths.Add([string]$v) }
        $v = Get-JsonPropertyValue -Object $script:RfRes -Name 'AccountService'
        if ($null -ne $v -and -not [string]::IsNullOrWhiteSpace([string]$v)) { [void]$paths.Add([string]$v) }
    }
    [void]$paths.Add('/redfish/v1/AccountService/PasswordPolicy')
    [void]$paths.Add('/redfish/v1/AccountService')
    $seen = @{}
    foreach ($path in $paths) {
        $key = ([string]$path).ToLowerInvariant()
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = $true
        try {
            $doc = Get-Rf $path
            if ($null -eq $doc) { continue }
            if ($null -ne $doc.MinPasswordLength) { return [int]$doc.MinPasswordLength }
            if ($null -ne $doc.PasswordPolicy -and $null -ne $doc.PasswordPolicy.MinPasswordLength) {
                return [int]$doc.PasswordPolicy.MinPasswordLength
            }
        } catch { }
    }
    return $min
}

# 确保账号存在且密码正确：已存在 → PATCH 重置密码（'reset'）；不存在 → 按品牌 accountsCreate 策略创建（'created'）。
# accountsCreate 语义：
#   post             → 标准 POST 创建（HPE 标准 POST 400 时经 NewAccountBody 钩子带 Oem.Hp.LoginName 重试一次）
#   patch-empty-slot → 找集合中的空槽（UserName 为空 / Enabled=false）PATCH 占用（Dell）
#   manual/unsupported → 不创建，写 $script:LastAccountManualSteps 并返回 'manual'，由调用方打印手动步骤且不中断
# 账号集合取 $script:RfRes.Accounts；角色先取 profile capabilities.accountRole，再交 GetRoleId 钩子覆盖。
# 可选 -RoleId：非空时覆盖钩子解析结果（重置/创建均优先用它）；为空保持原行为
# （已存在账号保留当前角色，新建用 profile/Administrator）。
# 注意：真机 HDM 的账号 PATCH 重置密码也**必须带 RoleId**（否则 400 PropertyMissing，现场实测），
# POST 创建必须带 Locked（布尔）字段（否则 400 PropertyValueTypeError）；Enabled 一并带上。
function Ensure-Account {
    param(
        [Parameter(Mandatory = $true)][string]$Username,
        [Parameter(Mandatory = $true)][string]$Password,
        [string]$RoleId = ''
    )
    $script:LastAccountManualSteps = ''
    # PowerShell 变量名大小写不敏感：$RoleId 与下方 $roleId 是同一个变量，先保存传入值再计算默认角色
    $requestedRole = [string]$RoleId

    $accountsPath = ''
    if ($null -ne $script:RfRes) {
        $v = Get-JsonPropertyValue -Object $script:RfRes -Name 'Accounts'
        if ($null -ne $v) { $accountsPath = [string]$v }
    }
    if ([string]::IsNullOrWhiteSpace($accountsPath)) { $accountsPath = '/redfish/v1/AccountService/Accounts' }

    $brandName = Get-RfCurrentBrandName
    $caps = $null
    if ($null -ne $script:RfRes) { $caps = Get-JsonPropertyValue -Object $script:RfRes -Name 'Capabilities' }

    # 创建策略：未连接/未解析时保持旧 POST 行为；已解析按 profile 声明，未声明按 unsupported。
    $createMode = 'post'
    if ($null -ne $script:RfRes) {
        $createMode = 'unsupported'
        if ($null -ne $caps) {
            $v = Get-JsonPropertyValue -Object $caps -Name 'accountsCreate'
            if ($null -ne $v -and -not [string]::IsNullOrWhiteSpace([string]$v)) { $createMode = ([string]$v).Trim().ToLowerInvariant() }
        }
    }

    # 初始角色：profile capabilities.accountRole → 默认 Administrator；再交 GetRoleId 钩子覆盖。
    $roleBase = 'Administrator'
    if (-not [string]::IsNullOrWhiteSpace($brandName)) {
        $profileCaps = Get-JsonPropertyValue -Object (Get-RfBrandProfile -Brand $brandName) -Name 'capabilities'
        $profileRole = Get-JsonPropertyValue -Object $profileCaps -Name 'accountRole'
        if ($null -ne $profileRole -and -not [string]::IsNullOrWhiteSpace([string]$profileRole)) { $roleBase = [string]$profileRole }
    }
    $defaultRole = { param($Ctx, [string]$Role) if ([string]::IsNullOrWhiteSpace($Role)) { return 'Administrator' } return $Role }
    $roleId = (Invoke-RfBrandHook -Name 'GetRoleId' -Arguments @{
        Brand = $brandName
        Ctx   = (New-RfAccountHookContext -Brand $brandName)
        Role  = $roleBase
    } -Default $defaultRole)
    if (-not ($roleId -is [string]) -or [string]::IsNullOrWhiteSpace($roleId)) { $roleId = $roleBase }
    # 显式传入角色优先于钩子解析结果
    if (-not [string]::IsNullOrWhiteSpace($requestedRole)) { $roleId = $requestedRole }

    $existing = @(Get-AccountList | Where-Object { $_.UserName -eq $Username })
    if ($existing.Count -gt 0) {
        $acc = $existing[0]
        # 重置角色顺序：传入角色 > 账号原角色 > 默认
        $resetRole = [string]$roleId
        if ([string]::IsNullOrWhiteSpace($requestedRole) -and $acc.RoleId) { $resetRole = [string]$acc.RoleId }
        $null = Patch-Rf -Path ($accountsPath.TrimEnd('/') + '/' + $acc.Id) -Json (@{ Password = $Password; RoleId = $resetRole } | ConvertTo-Json -Compress)
        return 'reset'
    }

    if ($createMode -eq 'manual' -or $createMode -eq 'unsupported') {
        if ($createMode -eq 'manual') {
            $script:LastAccountManualSteps = ("当前品牌（{0}）仅支持修改已存在账号；请通过 BMC Web 手动创建用户 {1}（角色 {2}），密码按策略设置" -f $brandName, $Username, $roleId)
        } else {
            $script:LastAccountManualSteps = ("当前品牌（{0}）未声明账号创建能力；请通过 BMC Web 手动创建用户 {1}（角色 {2}），密码按策略设置" -f $brandName, $Username, $roleId)
        }
        return 'manual'
    }

    if ($createMode -eq 'patch-empty-slot') {
        $all = @(Get-AccountList)
        $slot = @($all | Where-Object { [string]::IsNullOrEmpty([string]$_.UserName) }) | Select-Object -First 1
        if ($null -eq $slot) {
            $slot = @($all | Where-Object { $_.Enabled -eq $false }) | Select-Object -First 1
        }
        if ($null -eq $slot) {
            $script:LastAccountManualSteps = ("未找到空账号槽；请通过 BMC Web 手动创建用户 {0}（角色 {1}），密码按策略设置" -f $Username, $roleId)
            return 'manual'
        }
        $slotBody = @{
            UserName = $Username
            Password = $Password
            RoleId   = [string]$roleId
            Enabled  = $true
        } | ConvertTo-Json -Compress
        $null = Patch-Rf -Path ($accountsPath.TrimEnd('/') + '/' + $slot.Id) -Json $slotBody
        return 'created'
    }

    # post：标准创建；HPE Gen9 等标准 POST 400 时由品牌钩子提供 OEM 创建体重试一次。
    $body = @{ UserName = $Username; Password = $Password; RoleId = [string]$roleId; Locked = $false; Enabled = $true } | ConvertTo-Json -Compress
    try {
        $null = Post-Rf -Path $accountsPath -Json $body
    } catch {
        $firstError = $_.Exception.Message
        if ($firstError -match '\b400\b') {
            $ctx = New-RfAccountHookContext -Brand $brandName
            $oemBody = Invoke-RfBrandHook -Name 'NewAccountBody' -Arguments @{
                Brand    = $brandName
                Ctx      = $ctx
                Username = $Username
                Password = $Password
                RoleId   = [string]$roleId
                Error    = $firstError
            } -Default $null
            if ($oemBody -is [System.Collections.IDictionary]) {
                $null = Post-Rf -Path $accountsPath -Json ($oemBody | ConvertTo-Json -Compress -Depth 6)
                return 'created'
            }
        }
        throw
    }
    return 'created'
}

# ===== FRU / HDM Web 会话支持（新增）=====
# H3C HDM 的 FRU 修改不是 Redfish，而是 HDM Web 私有 API（/api/fru、/api/setfru），
# 需要网页会话：GET /api/gettoken → Blowfish(key=megarac) 加密凭据 → POST /api/secure_session，
# 之后请求带 Cookie + X-CSRFTOKEN；若网页登录不可用，则回退用已建立的 Redfish 凭据访问 /api/fru。

$script:WebCookieJar = $null
$script:CsrfToken = $null
$script:FruAuthMode = $null   # 'Web' | 'Redfish'（/api/fru）| 'RedfishBmc'（Redfish FruInfo）
$script:BmcVendor = $null           # 'H3C' | 'Xorcore' | 'Unknown'（按能力指纹识别）
$script:BmcVendorDetail = ''        # 品牌识别证据（可读字符串）
$script:FruInfoPath = $null         # Xorcore 的 FruInfo 资源路径（如 /redfish/v1/Systems/1/FruInfo）
$script:WebLoginError = $null

# 懒加载 Blowfish 实现（标准 Blowfish ECB，key=megarac，明文 0x00 补齐到指定长度）。
# 已与设备前端 JS 逐字节核对，参考向量见任务说明。
function Initialize-H3CBlowfish {
    if ('H3CBlowfish' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Text;
public static class H3CBlowfish {
    static readonly uint[] P;
    static readonly uint[][] S;
    static H3CBlowfish() {
        string phex = "243f6a8885a308d313198a2e03707344a4093822299f31d0082efa98ec4e6c89452821e638d01377be5466cf34e90c6cc0ac29b7c97c50dd3f84d5b5b54709179216d5d98979fb1b";
        string shex = "d1310ba698dfb5ac2ffd72dbd01adfb7b8e1afed6a267e96ba7c9045f12c7f9924a19947b3916cf70801f2e2858efc16636920d871574e69a458fea3f4933d7e0d95748f728eb658718bcd5882154aee7b54a41dc25a59b59c30d5392af26013c5d1b023286085f0ca417918b8db38ef8e79dcb0603a180e6c9e0e8bb01e8a3ed71577c1bd314b2778af2fda55605c60e65525f3aa55ab945748986263e8144055ca396a2aab10b6b4cc5c341141e8cea15486af7c72e993b3ee1411636fbc2a2ba9c55d741831f6ce5c3e169b87931eafd6ba336c24cf5c7a325381289586773b8f48986b4bb9afc4bfe81b6628219361d809ccfb21a991487cac605dec8032ef845d5de98575b1dc262302eb651b8823893e81d396acc50f6d6ff383f442392e0b4482a484200469c8f04a9e1f9b5e21c66842f6e96c9a670c9c61abd388f06a51a0d2d8542f68960fa728ab5133a36eef0b6c137a3be4ba3bf0507efb2a98a1f1651d39af017666ca593e82430e888cee8619456f9fb47d84a5c33b8b5ebee06f75d885c12073401a449f56c16aa64ed3aa62363f77061bfedf72429b023d37d0d724d00a1248db0fead349f1c09b075372c980991b7b25d479d8f6e8def7e3fe501ab6794c3b976ce0bd04c006bac1a94fb6409f60c45e5c9ec2196a246368fb6faf3e6c53b51339b2eb3b52ec6f6dfc511f9b30952ccc814544af5ebd09bee3d004de334afd660f2807192e4bb3c0cba85745c8740fd20b5f39b9d3fbdb5579c0bd1a60320ad6a100c6402c7279679f25fefb1fa3cc8ea5e9f8db3222f83c7516dffd616b152f501ec8ad0552ab323db5fafd23876053317b483e00df829e5c57bbca6f8ca01a87562edf1769dbd542a8f6287effc3ac6732c68c4f5573695b27b0bbca58c8e1ffa35db8f011a010fa3d98fd2183b84afcb56c2dd1d35b9a53e479b6f84565d28e49bc4bfb9790e1ddf2daa4cb7e3362fb1341cee4c6e8ef20cada36774c01d07e9efe2bf11fb495dbda4dae909198eaad8e716b93d5a0d08ed1d0afc725e08e3c5b2f8e7594b78ff6e2fbf2122b648888b812900df01c4fad5ea0688fc31cd1cff191b3a8c1ad2f2f2218be0e1777ea752dfe8b021fa1e5a0cc0fb56f74e818acf3d6ce89e299b4a84fe0fd13e0b77cc43b81d2ada8d9165fa2668095770593cc7314211a1477e6ad206577b5fa86c75442f5fb9d35cfebcdaf0c7b3e89a0d6411bd3ae1e7e4900250e2d2071b35e226800bb57b8e0af2464369bf009b91e5563911d59dfa6aa78c14389d95a537f207d5ba202e5b9c5832603766295cfa911c819684e734a41b3472dca7b14a94a1b5100529a532915d60f573fbc9bc6e42b60a47681e6740008ba6fb5571be91ff296ec6b2a0dd915b6636521e7b9f9b6ff34052ec585566453b02d5da99f8fa108ba47996e85076a4b7a70e9b5b32944db75092ec4192623ad6ea6b049a7df7d9cee60b88fedb266ecaa8c71699a17ff5664526cc2b19ee1193602a575094c29a0591340e4183a3e3f54989a5b429d656b8fe4d699f73fd6a1d29c07efe830f54d2d38e6f0255dc14cdd20868470eb266382e9c6021ecc5e09686b3f3ebaefc93c9718146b6a70a1687f358452a0e286b79c5305aa5007373e07841c7fdeae5c8e7d44ec5716f2b8b03ada37f0500c0df01c1f040200b3ffae0cf51a3cb574b225837a58dc0921bdd19113f97ca92ff69432477322f547013ae5e58137c2dadcc8b576349af3dda7a94461460fd0030eecc8c73ea4751e41e238cd993bea0e2f3280bba1183eb3314e548b384f6db9086f420d03f60a04bf2cb8129024977c795679b072bcaf89afde9a771fd9930810b38bae12dccf3f2e5512721f2e6b7124501adde69f84cd877a5847187408da17bc9f9abce94b7d8cec7aec3adb851dfa63094366c464c3d2ef1c18473215d908dd433b3724c2ba1612a14d432a65c45150940002133ae4dd71dff89e10314e5581ac77d65f11199b043556f1d7a3c76b3c11183b5924a509f28fe6ed97f1fbfa9ebabf2c1e153c6e86e34570eae96fb1860e5e0a5a3e2ab3771fe71c4e3d06fa2965dcb999e71d0f803e89d65266c8252e4cc9789c10b36ac6150eba94e2ea78a5fc3c531e0a2df4f2f74ea7361d2b3d1939260f19c279605223a708f71312b6ebadfe6eeac31f66e3bc4595a67bc883b17f37d1018cff28c332ddefbe6c5aa56558218568ab9802eecea50fdb2f953b2aef7dad5b6e2f841521b62829076170ecdd4775619f151013cca830eb61bd960334fe1eaa0363cfb5735c904c70a239d59e9e0bcbaade14eecc86bc60622ca79cab5cabb2f3846e648b1eaf19bdf0caa02369b9655abb5040685a323c2ab4b3319ee9d5c021b8f79b540b19875fa09995f7997e623d7da8f837889a97e32d7711ed935f166812810e358829c7e61fd696dedfa17858ba9957f584a51b2272639b83c3ff1ac24696cdb30aeb532e30548fd948e46dbc312858ebf2ef34c6ffeafe28ed61ee7c3c735d4a14d9e864b7e342105d14203e13e045eee2b6a3aaabeadb6c4f15facb4fd0c742f442ef6abbb5654f3b1d41cd2105d81e799e86854dc7e44b476a3d816250cf62a1f25b8d2646fc8883a0c1c7b6a37f1524c369cb749247848a0b5692b285095bbf00ad19489d1462b17423820e0058428d2a0c55f5ea1dadf43e233f70613372f0928d937e41d65fecf16c223bdb7cde3759cbee74604085f2a7ce77326ea607808419f8509ee8efd85561d99735a969a7aac50c06c25a04abfc800bcadc9e447a2ec3453484fdd567050e1e9ec9db73dbd3105588cd675fda79e3674340c5c43465713e38d83d28f89ef16dff20153e21e78fb03d4ae6e39f2bdb83adf7e93d5a68948140f7f64c261c94692934411520f77602d4f7bcf46b2ed4a20068d40824713320f46a43b7d4b7500061af1e39f62e9724454614214f74bf8b88404d95fc1d96b591af70f4ddd366a02f45bfbc09ec03bd97857fac6dd031cb850496eb27b355fd3941da2547e6abca0a9a28507825530429f40a2c86dae9b66dfb68dc1462d7486900680ec0a427a18dee4f3ffea2e887ad8cb58ce0067af4d6b6aace1e7cd3375fecce78a399406b2a4220fe9e35d9f385b9ee39d7ab3b124e8b1dc9faf74b6d185626a36631eae397b23a6efa74dd5b43326841e7f7ca7820fbfb0af54ed8feb397454056acba48952755533a3a20838d87fe6ba9b7d096954b55a867bca1159a58cca9296399e1db33a62a4a563f3125f95ef47e1c9029317cfdf8e80204272f7080bb155c05282ce395c11548e4c66d2248c1133fc70f86dc07f9c9ee41041f0f404779a45d886e17325f51ebd59bc0d1f2bcc18f41113564257b7834602a9c60dff8e8a31f636c1b0e12b4c202e1329eaf664fd1cad181156b2395e0333e92e13b240b62eebeb92285b2a20ee6ba0d99de720c8c2da2f728d012784595b794fd647d0862e7ccf5f05449a36f877d48fac39dfd27f33e8d1e0a476341992eff743a6f6eabf4f8fd37a812dc60a1ebddf8991be14cdb6e6b0dc67b55106d672c372765d43bdcd0e804f1290dc7cc00ffa3b5390f92690fed0b667b9ffbcedb7d9ca091cf0bd9155ea3bb132f88515bad247b9479bf763bd6eb37392eb3cc1159798026e297f42e312d6842ada7c66a2b3b12754ccc782ef11c6a124237b79251e706a1bbe64bfb63501a6b101811caedfa3d25bdd8e2e1c3c9444216590a121386d90cec6ed5abea2a64af674eda86a85fbebfe98864e4c3fe9dbc8057f0f7c08660787bf86003604dd1fd8346f6381fb07745ae04d736fccc83426b33f01eab71b08041873c005e5f77a057bebde8ae2455464299bf582e614e58f48ff2ddfda2f474ef388789bdc25366f9c3c8b38e74b475f25546fcd9b97aeb26618b1ddf84846a0e79915f95e2466e598e20b457708cd55591c902de4cb90bace1bb8205d011a862487574a99eb77f19b6e0a9dc09662d09a1c4324633e85a1f0209f0be8c4a99a0251d6efe101ab93d1d0ba5a4dfa186f20f2868f169dcb7da83573906fea1e2ce9b4fcd7f5250115e01a70683faa002b5c40de6d0279af88c27773f8641c3604c0661a806b5f0177a28c0f586e0006058aa30dc7d6211e69ed72338ea6353c2dd94c2c21634bbcbee5690bcb6deebfc7da1ce591d766f05e4094b7c018839720a3d7c927c2486e3725f724d9db91ac15bb4d39eb8fced54557808fca5b5d83d7cd34dad0fc41e50ef5eb161e6f8a28514d96c51133c6fd5c7e756e14ec4362abfceddc6c837d79a323492638212670efa8e406000e03a39ce37d3faf5cfabc277375ac52d1b5cb0679e4fa33742d382274099bc9bbed5118e9dbf0f7315d62d1c7ec700c47bb78c1b6b21a19045b26eb1be6a366eb45748ab2fbc946e79c6a376d26549c2c8530ff8ee468dde7dd5730a1d4cd04dc62939bbdba9ba4650ac9526e8be5ee304a1fad5f06a2d519a63ef8ce29a86ee22c089c2b843242ef6a51e03aa9cf2d0a483c061ba9be96a4d8fe51550ba645bd62826a2f9a73a3ae14ba99586ef5562e9c72fefd3f752f7da3f046f6977fa0a5980e4a91587b086019b09e6ad3b3ee593e990fd5a9e34d7972cf0b7d9022b8b5196d5ac3a017da67dd1cf3ed67c7d2d281f9f25cfadf2b89b5ad6b4725a88f54ce029ac71e019a5e647b0acfded93fa9be8d3c48d283b57ccf8d5662979132e28785f0191ed756055f7960e44e3d35e8c15056dd488f46dba03a161250564f0bdc3eb9e153c9057a297271aeca93a072a1b3f6d9b1e6321f5f59c66fb26dcf3197533d928b155fdf5035634828aba3cbb28517711c20ad9f8abcc5167ccad925f4de817513830dc8e379d58629320f991ea7a90c2fb3e7bce5121ce64774fbe32a8b6e37ec3293d4648de53696413e680a2ae0810dd6db22469852dfd09072166b39a460a6445c0dd586cdecf1c20c8ae5bbef7dd1b588d40ccd2017f6bb4e3bbdda26a7e3a59ff453e350a44bcb4cdd572eacea8fa6484bb8d6612aebf3c6f47d29be463542f5d9eaec2771bf64e6370740e0d8de75b1357f8721671af537d5d4040cb084eb4e2cc34d2466a0115af84e1b0042895983a1d06b89fb4ce6ea0486f3f3b823520ab82011a1d4b277227f8611560b1e7933fdcbb3a792b344525bda08839e151ce794b2f32c9b7a01fbac9e01cc87ebcc7d1f6cf0111c3a1e8aac71a908749d44fbd9ad0dadecbd50ada380339c32ac69136678df9317ce0b12b4ff79e59b743f5bb3af2d519ff27d9459cbf97222c15e6fc2a0f91fc719b941525fae59361ceb69cebc2a8645912baa8d1b6c1075ee3056a0c10d25065cb03a442e0ec6e0e1698db3b4c98a0be3278e9649f1f9532e0d392dfd3a0342b8971f21e1b0a74414ba3348cc5be7120c37632d8df359f8d9b992f2ee60b6f470fe3f11de54cda541edad891ce6279cfcd3e7e6f1618b166fd2c1d05848fd2c5f6fb2299f523f357a632762393a8353156cccd02acf081625a75ebb56e16369788d273ccde96629281b949d04c50901b71c65614e6c6c7bd327a140a45e1d006c3f27b9ac9aa53fd62a80f00bb25bfe235bdd2f671126905b2040222b6cbcf7ccd769c2b53113ec01640e3d338abbd602547adf0ba38209cf746ce7677afa1c52075606085cbfe4e8ae88dd87aaaf9b04cf9aa7e1948c25c02fb8a8c01c36ae4d6ebe1f990d4f869a65cdea03f09252dc208e69fb74e6132ce77e25b578fdfe33ac372e6";
        P = new uint[18];
        for (int i = 0; i < 18; i++) P[i] = Convert.ToUInt32(phex.Substring(i * 8, 8), 16);
        S = new uint[4][];
        for (int b = 0; b < 4; b++) {
            S[b] = new uint[256];
            for (int i = 0; i < 256; i++) S[b][i] = Convert.ToUInt32(shex.Substring((b * 256 + i) * 8, 8), 16);
        }
    }
    public static string Encrypt(string input, int length) {
        uint[] p = (uint[])P.Clone();
        uint[][] s = new uint[4][];
        for (int i = 0; i < 4; i++) s[i] = (uint[])S[i].Clone();
        byte[] key = ToBytes("megarac");
        int j = 0;
        for (int i = 0; i < 18; i++) {
            uint v = 0;
            for (int k = 0; k < 4; k++) { v = (v << 8) | key[j]; j = (j + 1) % key.Length; }
            p[i] ^= v;
        }
        uint l = 0, r = 0;
        for (int i = 0; i < 18; i += 2) { Enc(ref l, ref r, p, s); p[i] = l; p[i + 1] = r; }
        for (int b = 0; b < 4; b++) for (int i = 0; i < 256; i += 2) { Enc(ref l, ref r, p, s); s[b][i] = l; s[b][i + 1] = r; }
        byte[] data = new byte[length];
        byte[] src = ToBytes(input);
        Array.Copy(src, data, Math.Min(src.Length, length));
        for (int off = 0; off < length; off += 8) {
            uint ll = ((uint)data[off] << 24) | ((uint)data[off + 1] << 16) | ((uint)data[off + 2] << 8) | data[off + 3];
            uint rr = ((uint)data[off + 4] << 24) | ((uint)data[off + 5] << 16) | ((uint)data[off + 6] << 8) | data[off + 7];
            Enc(ref ll, ref rr, p, s);
            data[off] = (byte)(ll >> 24); data[off + 1] = (byte)(ll >> 16); data[off + 2] = (byte)(ll >> 8); data[off + 3] = (byte)ll;
            data[off + 4] = (byte)(rr >> 24); data[off + 5] = (byte)(rr >> 16); data[off + 6] = (byte)(rr >> 8); data[off + 7] = (byte)rr;
        }
        return Convert.ToBase64String(data);
    }
    static byte[] ToBytes(string s) {
        byte[] b = new byte[s.Length];
        for (int i = 0; i < s.Length; i++) b[i] = (byte)(s[i] & 0xFF);
        return b;
    }
    static void Enc(ref uint l, ref uint r, uint[] p, uint[][] s) {
        for (int i = 0; i < 16; i++) { l ^= p[i]; r ^= Fs(l, s); uint t = l; l = r; r = t; }
        uint tt = l; l = r; r = tt;
        r ^= p[16]; l ^= p[17];
    }
    static uint Fs(uint x, uint[][] s) {
        return unchecked(((s[0][(x >> 24) & 0xff] + s[1][(x >> 16) & 0xff]) ^ s[2][(x >> 8) & 0xff]) + s[3][x & 0xff]);
    }
}
'@
}

# JSON 对象属性大小写不敏感取值（兼容 PSCustomObject 与字典）。
function Get-JsonPropertyValue {
    param(
        [AllowNull()]$Object,
        [Parameter(Mandatory = $true)][string]$Name
    )
    if ($null -eq $Object) { return $null }
    if ($Object -is [System.Collections.IDictionary]) {
        foreach ($k in $Object.Keys) { if ([string]$k -ieq $Name) { return $Object[$k] } }
        return $null
    }
    foreach ($p in $Object.PSObject.Properties) { if ($p.Name -ieq $Name) { return $p.Value } }
    return $null
}

# 文本预览（用于错误消息截断）。
function Get-TextPreview {
    param(
        [AllowNull()]$Text,
        [int]$Length = 200
    )
    if ($null -eq $Text) { return '' }
    $t = ([string]$Text).Trim()
    if ($t.Length -le $Length) { return $t }
    return $t.Substring(0, $Length)
}

# Web 会话版 curl：共享 Cookie jar，可带 CSRF 头；-Form 用 --data-urlencode，-Json 用临时文件。
# 返回 { Status; Body; Headers }，不 throw；Status=-1 表示 curl 失败。
function Invoke-CurlWebRaw {
    param(
        [Parameter(Mandatory = $true)][string]$Method,
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$Json = '',
        [string[]]$Form = @(),
        [switch]$Anonymous,
        [switch]$NoCsrf
    )
    $url = $script:Base + $Path
    $tmpBody = [IO.Path]::GetTempFileName()
    $tmpHdr = [IO.Path]::GetTempFileName()
    $tmpErr = [IO.Path]::GetTempFileName()
    $tmpIn = $null
    try {
        $curlArgs = @('-sk', '--http1.1', '--noproxy', '*',
                      '--connect-timeout', '10', '--max-time', '30',
                      '-X', $Method, '-o', $tmpBody, '-D', $tmpHdr, '-w', '%{http_code}',
                      '--stderr', $tmpErr)
        if ($script:WebCookieJar) {
            $curlArgs += @('-b', $script:WebCookieJar, '-c', $script:WebCookieJar)
        }
        if ($Form -and @($Form).Count -gt 0) {
            # 表单写临时文件后用 --data-binary 提交，避免凭据出现在 curl 进程命令行
            $pairs = @()
            foreach ($f in @($Form)) {
                $text = [string]$f
                $eq = $text.IndexOf('=')
                if ($eq -lt 0) {
                    $pairs += [uri]::EscapeDataString($text)
                } else {
                    $pairs += ([uri]::EscapeDataString($text.Substring(0, $eq)) + '=' + [uri]::EscapeDataString($text.Substring($eq + 1)))
                }
            }
            $tmpIn = [IO.Path]::GetTempFileName()
            [IO.File]::WriteAllText($tmpIn, ($pairs -join '&'), (New-Object System.Text.UTF8Encoding($false)))
            $curlArgs += @('-H', 'Content-Type: application/x-www-form-urlencoded', '--data-binary', "@$tmpIn")
        }
        if ($Json) {
            $tmpIn = [IO.Path]::GetTempFileName()
            [IO.File]::WriteAllText($tmpIn, $Json, (New-Object System.Text.UTF8Encoding($false)))
            $curlArgs += @('-H', 'Content-Type: application/json', '--data-binary', "@$tmpIn")
        }
        if (-not $Anonymous -and -not $NoCsrf -and $script:CsrfToken) {
            $curlArgs += @('-H', "X-CSRFTOKEN: $($script:CsrfToken)")
        }
        $curlArgs += $url
        $statusText = (& curl.exe @curlArgs) 2>$null
        if ($LASTEXITCODE -ne 0) {
            $errMsg = if (Test-Path $tmpErr) { [IO.File]::ReadAllText($tmpErr) } else { "curl 退出码 $LASTEXITCODE" }
            return [pscustomobject]@{ Status = -1; Body = $errMsg.Trim(); Headers = '' }
        }
        $status = [int](([string]($statusText -join '')).Trim())
        $body = if (Test-Path $tmpBody) { [IO.File]::ReadAllText($tmpBody, [Text.Encoding]::UTF8) } else { '' }
        $headers = if (Test-Path $tmpHdr) { [IO.File]::ReadAllText($tmpHdr, [Text.Encoding]::UTF8) } else { '' }
        return [pscustomobject]@{ Status = $status; Body = $body; Headers = $headers }
    } finally {
        Remove-Item -Force $tmpBody, $tmpHdr, $tmpErr -ErrorAction SilentlyContinue
        if ($tmpIn) { Remove-Item -Force $tmpIn -ErrorAction SilentlyContinue }
    }
}

# HDM 网页会话登录：gettoken → Blowfish 加密 → secure_session。成功设置 CSRF 与 FruAuthMode='Web'。
function Connect-HdmWeb {
    param(
        [string]$Base,
        [string]$User,
        [string]$Pass
    )
    # 裸地址同样补 https://（否则 Connect-HDM 归一后的 $script:Base 会被这里覆盖回裸地址）
    if ($Base) { $script:Base = ConvertTo-HdmBaseUrl $Base }
    if ($User) { $script:BaseUser = $User } else { $User = $script:BaseUser }
    if ($Pass) { $script:BasePass = $Pass } else { $Pass = $script:BasePass }
    if (-not $script:Base) { throw 'HDM 网页登录失败：未设置 HDM 地址（Base）' }
    if (-not $User) { throw 'HDM 网页登录失败：未设置用户名（User）' }
    if (-not $Pass) { throw 'HDM 网页登录失败：未设置密码（Pass）' }

    $script:CsrfToken = $null
    if ($script:WebCookieJar -and (Test-Path -LiteralPath $script:WebCookieJar)) {
        Remove-Item -Force $script:WebCookieJar -ErrorAction SilentlyContinue
    }
    $script:WebCookieJar = Join-Path ([IO.Path]::GetTempPath()) ("h3c-web-cookies-{0}.txt" -f ([guid]::NewGuid().ToString('N')))

    # 1) 取 authcode
    $tok = Invoke-CurlWebRaw -Method 'GET' -Path '/api/gettoken' -Anonymous -NoCsrf
    if ($tok.Status -eq -1) {
        throw "HDM 网页登录失败：无法连接 $($script:Base)（$(Get-TextPreview $tok.Body)）"
    }
    $authcode = $null
    try {
        $tj = $tok.Body | ConvertFrom-Json
        $authcode = Get-JsonPropertyValue -Object $tj -Name 'authcode'
    } catch { $authcode = $null }
    if (-not $authcode) {
        throw "HDM 网页登录失败：获取 authcode 失败（HTTP $($tok.Status)）：$(Get-TextPreview $tok.Body 200)"
    }
    $authcode = [string]$authcode

    # 2) 长度校验（Blowfish 明文按 16/24/24 补零，超长不静默截断）
    if ($User.Length -gt 16) { throw "HDM 网页登录失败：用户名长度 $($User.Length) 超过 16 字符限制" }
    if ($Pass.Length -gt 24) { throw "HDM 网页登录失败：密码长度 $($Pass.Length) 超过 24 字符限制" }
    if ($authcode.Length -gt 24) { throw "HDM 网页登录失败：authcode 长度 $($authcode.Length) 超过 24 字符限制" }

    # 3) Blowfish 加密并登录
    Initialize-H3CBlowfish
    $encUser = [H3CBlowfish]::Encrypt($User, 16)
    $encPass = [H3CBlowfish]::Encrypt($Pass, 24)
    $encCode = [H3CBlowfish]::Encrypt($authcode, 24)
    $form = @("username=$encUser", "password=$encPass", "authcode=$encCode")
    $resp = Invoke-CurlWebRaw -Method 'POST' -Path '/api/secure_session' -Form $form -Anonymous -NoCsrf

    # 4) 结果：ok=0（int）且 CSRFToken 非空为成功
    $okVal = $null; $csrf = $null
    if ($resp.Status -ne -1 -and $resp.Body) {
        try {
            $rj = $resp.Body | ConvertFrom-Json
            $okVal = Get-JsonPropertyValue -Object $rj -Name 'ok'
            $csrf = Get-JsonPropertyValue -Object $rj -Name 'CSRFToken'
        } catch { }
    }
    $okInt = $null
    if ($null -ne $okVal) { try { $okInt = [int]$okVal } catch { $okInt = $null } }
    if ($null -ne $okInt -and $okInt -eq 0 -and $csrf) {
        $script:CsrfToken = [string]$csrf
        $script:FruAuthMode = 'Web'
        return
    }

    # 失败：清理 Cookie jar 并抛错（响应体前 200 字符，保留 MAX_NUM_SESSIONS_ALREADY_IN_USE 等原始信息）
    if ($script:WebCookieJar -and (Test-Path -LiteralPath $script:WebCookieJar)) {
        Remove-Item -Force $script:WebCookieJar -ErrorAction SilentlyContinue
    }
    $script:WebCookieJar = $null
    if ($resp.Status -eq -1) {
        throw "HDM 网页登录失败：无法连接 $($script:Base)（$(Get-TextPreview $resp.Body)）"
    }
    $okShow = if ($null -eq $okVal) { '<无>' } else { [string]$okVal }
    throw "HDM 网页登录失败：HTTP $($resp.Status)，ok=$okShow。响应：$(Get-TextPreview $resp.Body 200)"
}

# 注销 Web 会话并清理本地状态。
function Disconnect-HdmWeb {
    if ($script:FruAuthMode -eq 'Web' -and $script:WebCookieJar) {
        try { $null = Invoke-CurlWebRaw -Method 'DELETE' -Path '/api/session' } catch { }
    }
    if ($script:WebCookieJar -and (Test-Path -LiteralPath $script:WebCookieJar)) {
        Remove-Item -Force $script:WebCookieJar -ErrorAction SilentlyContinue
    }
    $script:CsrfToken = $null
    $script:WebCookieJar = $null
    $script:FruAuthMode = $null
}

# 判断 FRU 子节点（Product / MainBoard）是否为对象且至少有一个非空字符串字段。
function Test-FruNodeHasString {
    param(
        [AllowNull()]$Node,
        [Parameter(Mandatory = $true)][string[]]$Names
    )
    if ($null -eq $Node -or $Node -is [string]) { return $false }
    foreach ($n in $Names) {
        $v = Get-JsonPropertyValue -Object $Node -Name $n
        if ($v -is [string] -and -not [string]::IsNullOrWhiteSpace($v)) { return $true }
    }
    return $false
}

# 只读探测设备品牌（Redfish 正向识别），绝不 throw（异常回退 Unknown）。
# 判定顺序：
#   1) GET /redfish/v1/Systems/1：200 且 JSON 可解析时取 Oem.BMC.Fru.@odata.id，
#      以 /redfish/ 开头（大小写不敏感）即作为候选 FruInfo 路径；
#   2) 无论 Systems/1 是否 200/可解析，都继续探测 FruInfo：有候选路径用候选路径，
#      否则用 /redfish/v1/Systems/1/FruInfo；候选路径返回 404 时回退探测默认路径；
#   3) 仅当 FruInfo 返回 200、JSON 可解析、Product 与 MainBoard 均为对象且各自至少有一个
#      非空字符串字段（Product：SerialNumber/PrettyName/PartNumber/AssetTag；
#      MainBoard：SerialNumber/PrettyName/PartNumber）时，才判定 Xorcore，
#      并把 $script:FruInfoPath 设为实际读取成功的路径；
#   4) 其余情况一律 Unknown。
# 注意：本函数不再探测 /api/fru（H3C 私有路由由 Connect-FruSession 的 Legacy 分支在网页登录后判定），
#       避免在网页登录前产生失败认证；也不再探测 OpenBMC 注册表。
# 调用时机为 Connect-HDM 之后，此时可用 Token / Basic 凭据。
function Get-BmcVendor {
    # 统一资源解析已识别出标准 Redfish 品牌（HPE/Dell/Huawei/Lenovo/Inspur）时直接返回品牌，
    # 交由 Connect-FruSession 走标准/OEM FRU 模式；H3C（Legacy Web）与 XorcoreBMC（FruInfo）
    # 仍走下方原有探测，行为保持不变。
    $resolvedBrand = ''
    if ($null -ne $script:RfRes) {
        $rb = Get-JsonPropertyValue -Object $script:RfRes -Name 'Brand'
        if ($null -ne $rb) { $resolvedBrand = [string]$rb }
    }
    if (Test-FruStandardBrand -Brand $resolvedBrand) {
        $detail = "Redfish 标准品牌：$resolvedBrand"
        $script:BmcVendor = $resolvedBrand
        $script:BmcVendorDetail = $detail
        $script:FruInfoPath = $null
        return [pscustomobject]@{ Vendor = $resolvedBrand; Detail = $detail; FruInfoPath = $null }
    }

    $vendor = 'Unknown'
    $detail = ''
    $fruInfoPath = $null
    try {
        # 1) Systems/1 仅用于取候选 FruInfo 指针，不决定成败
        $candidate = $null
        $sys = Invoke-CurlRaw -Method 'GET' -Path '/redfish/v1/Systems/1'
        $sysSt = if ($sys.Status -eq -1) { '连接失败' } else { "HTTP $($sys.Status)" }
        if ($sys.Status -eq 200) {
            $sysObj = $null
            try { $sysObj = $sys.Body | ConvertFrom-Json } catch { $sysObj = $null }
            if ($null -ne $sysObj -and -not ($sysObj -is [string])) {
                $oid = Get-JsonPropertyValue -Object (Get-JsonPropertyValue -Object (Get-JsonPropertyValue -Object $sysObj -Name 'Oem') -Name 'BMC') -Name 'Fru'
                $oid = Get-JsonPropertyValue -Object $oid -Name '@odata.id'
                if ($oid -and ([string]$oid -match '^/redfish/')) { $candidate = [string]$oid }
            }
        }

        # 2) 无论 Systems/1 结果如何，都探测 FruInfo（候选路径优先）
        $probePath = if ($candidate) { $candidate } else { '/redfish/v1/Systems/1/FruInfo' }
        $fi = Invoke-CurlRaw -Method 'GET' -Path $probePath
        $fallbackNote = ''
        # 候选路径 404 时回退探测默认路径（部分固件 Oem.BMC.Fru 指针失效但默认资源仍可用）
        if ($candidate -and $fi.Status -eq 404) {
            $probePath = '/redfish/v1/Systems/1/FruInfo'
            $fi = Invoke-CurlRaw -Method 'GET' -Path $probePath
            $fallbackNote = "（候选 $candidate 返回 404，已回退默认路径）"
        }
        $fiSt = if ($fi.Status -eq -1) { '连接失败' } else { "HTTP $($fi.Status)" }
        $fiObj = $null
        if ($fi.Status -eq 200) {
            try { $fiObj = $fi.Body | ConvertFrom-Json } catch { $fiObj = $null }
        }
        if ($null -ne $fiObj -and -not ($fiObj -is [string])) {
            $prod = Get-JsonPropertyValue -Object $fiObj -Name 'Product'
            $board = Get-JsonPropertyValue -Object $fiObj -Name 'MainBoard'
            $hasProd = Test-FruNodeHasString -Node $prod -Names @('SerialNumber', 'PrettyName', 'PartNumber', 'AssetTag')
            $hasBoard = Test-FruNodeHasString -Node $board -Names @('SerialNumber', 'PrettyName', 'PartNumber')
            if ($hasProd -and $hasBoard) {
                $vendor = 'Xorcore'
                $fruInfoPath = $probePath
                $detail = "Redfish: $probePath 含可用的 Product 与 MainBoard$fallbackNote"
            } else {
                $detail = "Redfish: $probePath 结构不完整（Product/MainBoard 缺少非空字符串字段）$fallbackNote"
            }
        } else {
            $ptr = if ($candidate) { "Oem.BMC.Fru -> $candidate" } else { 'Systems/1 无 Oem.BMC.Fru' }
            $detail = "Redfish: Systems/1 -> $sysSt（$ptr）；FruInfo $probePath -> $fiSt$fallbackNote"
        }
    } catch {
        $vendor = 'Unknown'
        $fruInfoPath = $null
        $detail = "品牌探测异常：$($_.Exception.Message)"
    }
    $script:BmcVendor = $vendor
    $script:BmcVendorDetail = $detail
    $script:FruInfoPath = $fruInfoPath
    return [pscustomobject]@{ Vendor = $vendor; Detail = $detail; FruInfoPath = $fruInfoPath }
}

# 旧版 FRU 会话建立逻辑（v1.2.0 原样）：网页登录 → Redfish 凭据 GET /api/fru → 可选 FruInfo 回退。
# -AllowFruInfoFallback $true 时，/api/fru 为 404 会再探测 FruInfo，成功则返回 RedfishBmc。
# Connect-FruSession 对 H3C / Unknown 统一传入 $true（v1.2.0 旧行为）。
function Connect-FruSessionLegacy {
    param(
        [string]$Base,
        [string]$User,
        [string]$Pass,
        [bool]$AllowFruInfoFallback = $true
    )
    try {
        Connect-HdmWeb -Base $Base -User $User -Pass $Pass
        return 'Web'
    } catch {
        $script:WebLoginError = $_.Exception.Message
        # 登录失败可能已创建 Cookie jar（gettoken 后失败），这里统一清理，避免残留
        if ($script:WebCookieJar -and (Test-Path -LiteralPath $script:WebCookieJar)) {
            Remove-Item -Force $script:WebCookieJar -ErrorAction SilentlyContinue
        }
        $script:WebCookieJar = $null
        $script:CsrfToken = $null
    }
    if ($script:Base -and $script:BaseUser) {
        $resp = Invoke-CurlRaw -Method 'GET' -Path '/api/fru'
        if ($resp.Status -eq 200) {
            $script:FruAuthMode = 'Redfish'
            return 'Redfish'
        }
        if ($resp.Status -eq 404) {
            if (-not $AllowFruInfoFallback) {
                throw "网页登录失败：$($script:WebLoginError)；该设备不支持 /api/fru（HTTP 404）"
            }
            # 新版 BMC（如中科可控 OpenBMC 风格设备）没有 /api/fru，改探测 Redfish FruInfo 资源。
            # 仅当 FruInfo 结构可用（Product 与 MainBoard 均为对象且各含非空字符串字段）时才认定为
            # RedfishBmc，避免把结构残缺的响应误标为中科可控。
            $probe = Invoke-CurlRaw -Method 'GET' -Path '/redfish/v1/Systems/1/FruInfo'
            if ($probe.Status -eq 200) {
                $probeObj = $null
                try { $probeObj = $probe.Body | ConvertFrom-Json } catch { $probeObj = $null }
                if ($null -ne $probeObj -and -not ($probeObj -is [string])) {
                    $prod = Get-JsonPropertyValue -Object $probeObj -Name 'Product'
                    $board = Get-JsonPropertyValue -Object $probeObj -Name 'MainBoard'
                    $hasProd = Test-FruNodeHasString -Node $prod -Names @('SerialNumber', 'PrettyName', 'PartNumber', 'AssetTag')
                    $hasBoard = Test-FruNodeHasString -Node $board -Names @('SerialNumber', 'PrettyName', 'PartNumber')
                    if ($hasProd -and $hasBoard) {
                        $script:FruAuthMode = 'RedfishBmc'
                        return 'RedfishBmc'
                    }
                }
                throw "网页登录失败：$($script:WebLoginError)；该设备不支持 /api/fru（HTTP 404），且 FruInfo 资源结构不可用（Product/MainBoard 缺少有效字段）"
            }
            $pst = if ($probe.Status -eq -1) { '连接失败' } else { "HTTP $($probe.Status)" }
            throw "网页登录失败：$($script:WebLoginError)；该设备不支持 /api/fru（HTTP 404），也不支持 Redfish FRU 资源（$pst）"
        }
        $st = if ($resp.Status -eq -1) { '连接失败' } else { "HTTP $($resp.Status)" }
        throw "网页登录失败：$($script:WebLoginError)；Redfish 访问 /api/fru 返回 $st"
    }
    throw "网页登录失败：$($script:WebLoginError)"
}

# 建立 FRU 会话：先由 Redfish 正向识别品牌，再按品牌选择策略。
#   判定顺序：
#     1) Get-BmcVendor 命中 Xorcore（FruInfo 结构已校验可用）→ 直接 Redfish FRU 模式（RedfishBmc）；
#     2) 其余（H3C / Unknown）→ 旧版 Legacy 逻辑（网页登录优先，失败后用 Redfish 凭据访问 /api/fru，
#        并允许 FruInfo 回退）；返回 'Web' / 'Redfish' 时品牌记为 H3C，
#        返回 'RedfishBmc'（/api/fru 404 但 FruInfo 200）时品牌记为 Xorcore 并记录 FruInfoPath。
# 这样 H3C 的登录方式、错误消息与 /api/fru 404 行为与改造前一致，且网页登录前不再请求 /api/fru。
# 返回 'Web' | 'Redfish' | 'RedfishBmc'。
function Connect-FruSession {
    param(
        [string]$Base,
        [string]$User,
        [string]$Pass
    )
    $detect = Get-BmcVendor
    if (Test-FruStandardBrand -Brand $detect.Vendor) {
        $mode = Get-FruStandardAuthMode -Brand $detect.Vendor
        $script:FruAuthMode = $mode
        $script:BmcVendor = $detect.Vendor
        $script:BmcVendorDetail = $detect.Detail
        return $mode
    }
    if ($detect.Vendor -eq 'Xorcore') {
        $script:FruAuthMode = 'RedfishBmc'
        return 'RedfishBmc'
    }
    $mode = Connect-FruSessionLegacy -Base $Base -User $User -Pass $Pass -AllowFruInfoFallback $true
    switch ($mode) {
        'Web' {
            $script:BmcVendor = 'H3C'
            $script:BmcVendorDetail = 'H3C HDM：网页会话登录成功'
        }
        'Redfish' {
            $script:BmcVendor = 'H3C'
            $script:BmcVendorDetail = 'H3C HDM：网页登录不可用，使用 Redfish 凭据访问 /api/fru'
        }
        'RedfishBmc' {
            $script:BmcVendor = 'Xorcore'
            $script:FruInfoPath = '/redfish/v1/Systems/1/FruInfo'
            $script:BmcVendorDetail = 'Redfish：/api/fru 不可用（404），回退 FruInfo 资源'
        }
    }
    return $mode
}

# FRU 请求统一入口：非 Web 模式（Redfish/RedfishBmc）走 Invoke-CurlRaw（带 token/Basic），否则走 Web 会话（带 CSRF）。
# Status=-1 / >=400 抛错；有 body 时尝试 JSON 解析，失败返回原始字符串；空 body 返回 $null。
function Invoke-FruApi {
    param(
        [Parameter(Mandatory = $true)][string]$Method,
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$Json = ''
    )
    if ($script:FruAuthMode -ne 'Web') {
        $resp = Invoke-CurlRaw -Method $Method -Path $Path -Json $Json
    } else {
        $resp = Invoke-CurlWebRaw -Method $Method -Path $Path -Json $Json
    }
    if ($resp.Status -eq -1) {
        throw "HDM 请求失败：$(Get-TextPreview $resp.Body 300)"
    }
    if ($resp.Status -ge 400) {
        throw "HDM 请求失败：$Method $Path -> HTTP $($resp.Status)：$(Get-TextPreview $resp.Body 300)"
    }
    if ($resp.Body) {
        try { return ($resp.Body | ConvertFrom-Json) } catch { return $resp.Body }
    }
    return $null
}

# FRU 字段映射：友好键 → { Label(中文名); Path(JSON 路径); Api(setfru 键) }
$script:FruFields = [ordered]@{
    'chassis_part_number'   = @{ Label = '机箱部件号';   Path = @('chassis', 'part_number');           Api = 'c_part_number_string' }
    'chassis_serial_number' = @{ Label = '机箱序列号';   Path = @('chassis', 'serial_number');         Api = 'c_serial_number_string' }
    'board_manufacturer'    = @{ Label = '主板制造商';   Path = @('board', 'manufacturer');            Api = 'b_manufacturer_string' }
    'board_product_name'    = @{ Label = '主板产品名称'; Path = @('board', 'product_name');            Api = 'b_product_name_string' }
    'board_serial_number'   = @{ Label = '主板序列号';   Path = @('board', 'serial_number');           Api = 'b_serial_number_string' }
    'board_part_number'     = @{ Label = '主板部件号';   Path = @('board', 'part_number');             Api = 'b_part_number_string' }
    'product_manufacturer'  = @{ Label = '产品制造商';   Path = @('product', 'manufacturer');          Api = 'manufacturer_string' }
    'product_name'          = @{ Label = '产品名称';     Path = @('product', 'product_name');          Api = 'product_name_string' }
    'product_part_number'   = @{ Label = '产品部件号';   Path = @('product', 'part_number');           Api = 'part_number_string' }
    'product_version'       = @{ Label = '产品版本';     Path = @('product', 'product_version');       Api = 'product_version_string' }
    'product_serial_number' = @{ Label = '产品序列号';   Path = @('product', 'serial_number');         Api = 'serial_number_string' }
    'asset_tag'             = @{ Label = '资产标签';     Path = @('product', 'asset_tag');             Api = 'asset_tag_string' }
    'configuration_model'   = @{ Label = '配置型号';     Path = @('product', 'configuration_model');   Api = 'configuration_model_string' }
}

# 可写字段：IPMI 12 字段；Redfish FRU（新版 BMC）/标准/OEM 品牌仅资产标签可写；其余（H3C Web）全部字段可写。
function Get-FruWritableKeys {
    if ($script:FruWriteMode -eq 'Ipmi') {
        return @($script:FruFields.Keys | Where-Object { $_ -ne 'configuration_model' })
    }
    if ($script:FruAuthMode -eq 'RedfishBmc') { return @('asset_tag') }
    if ($script:FruAuthMode -eq 'RedfishStandard' -or $script:FruAuthMode -eq 'RedfishOem') { return @('asset_tag') }
    return @($script:FruFields.Keys)
}

# 按路径安全取 FRU 字段值（大小写不敏感）；缺失返回 $null。
function Get-FruFieldValue {
    param(
        [AllowNull()]$Fru,
        [Parameter(Mandatory = $true)][string[]]$Path
    )
    $cur = $Fru
    foreach ($seg in @($Path)) {
        if ($null -eq $cur) { return $null }
        if ($cur -is [System.Collections.IDictionary]) {
            $found = $false
            foreach ($k in $cur.Keys) {
                if ([string]$k -ieq $seg) { $cur = $cur[$k]; $found = $true; break }
            }
            if (-not $found) { return $null }
        } else {
            $prop = $cur.PSObject.Properties | Where-Object { $_.Name -ieq $seg } | Select-Object -First 1
            if ($null -eq $prop) { return $null }
            $cur = $prop.Value
        }
    }
    return $cur
}

# 标准 Redfish FRU 品牌：由 profile 数据判定（不维护品牌名清单）：
#   有 fru 映射（fru.mapFile 可加载）、非 Web FRU（fruFromWeb）、非 FruInfo 资源（resources.fruInfo）。
# 新品牌只要提供 <brand>.fru.json 即自动走标准映射，无需改本函数。
function Test-FruStandardBrand {
    param([string]$Brand)
    if ([string]::IsNullOrWhiteSpace($Brand)) { return $false }
    $profile = Get-RfBrandProfile -Brand $Brand
    if ($null -eq $profile) { return $false }
    $caps = Get-JsonPropertyValue -Object $profile -Name 'capabilities'
    if ($null -ne $caps) {
        $fruSource = [string](Get-JsonPropertyValue -Object $caps -Name 'fruSource')
        if ($fruSource -ieq 'fruinfo' -or $fruSource -ieq 'web') { return $false }
        $fruFromWeb = Get-JsonPropertyValue -Object $caps -Name 'fruFromWeb'
        if ($null -ne $fruFromWeb -and [bool]$fruFromWeb) { return $false }
    }
    $resCfg = Get-JsonPropertyValue -Object $profile -Name 'resources'
    if ($null -ne $resCfg) {
        $fruInfo = Get-JsonPropertyValue -Object $resCfg -Name 'fruInfo'
        if ($null -ne $fruInfo -and -not [string]::IsNullOrWhiteSpace([string]$fruInfo)) { return $false }
    }
    return ($null -ne (Get-FruMapDoc -Profile $profile))
}

# 读取品牌 fru 映射文件（scripts/bios-profiles/<brand>.fru.json）；缺失/解析失败返回 $null。
function Get-FruMapDoc {
    param($Profile)
    if ($null -eq $Profile) { return $null }
    $fruCfg = Get-JsonPropertyValue -Object $Profile -Name 'fru'
    $mapFile = [string](Get-JsonPropertyValue -Object $fruCfg -Name 'mapFile')
    if ([string]::IsNullOrWhiteSpace($mapFile)) { return $null }
    if ([string]::IsNullOrWhiteSpace($script:RfBrandLibDir)) { return $null }
    $dir = Join-Path $script:RfBrandLibDir 'bios-profiles'
    $base = $mapFile
    if ($base -match '(?i)\.fru\.json$') { $base = $base.Substring(0, $base.Length - '.fru.json'.Length) }
    else { $base = [IO.Path]::GetFileNameWithoutExtension($mapFile) }
    $path = Resolve-RfBrandFilePath -Directory $dir -Name $base -Extension '.fru.json'
    if ($null -eq $path) { return $null }
    return (Read-RfBrandProfileFile -Path $path)
}

# 标准模式结果值：fru.json mode=oem → RedfishOem，其余 → RedfishStandard。
function Get-FruStandardAuthMode {
    param([string]$Brand)
    $profile = Get-RfBrandProfile -Brand $Brand
    $map = Get-FruMapDoc -Profile $profile
    $mode = [string](Get-JsonPropertyValue -Object $map -Name 'mode')
    if ($mode -ieq 'oem') { return 'RedfishOem' }
    return 'RedfishStandard'
}

# 按 fru.json read 路径（"{system}.X" / "{chassis}.X" / "{manager}.X"）取首个非空字符串值；全缺失返回 ''。
function Get-FruMapValue {
    param($ReadMap, [string]$Key, [hashtable]$Docs)
    foreach ($candidate in @(Get-JsonPropertyValue -Object $ReadMap -Name $Key)) {
        if ([string]::IsNullOrWhiteSpace([string]$candidate)) { continue }
        $segs = ([string]$candidate).Split('.')
        if ($segs.Count -eq 0) { continue }
        $rootKey = $segs[0].Trim()
        if (-not $Docs.ContainsKey($rootKey)) { continue }
        $cur = $Docs[$rootKey]
        if ($null -eq $cur) { continue }
        for ($i = 1; $i -lt $segs.Count; $i++) {
            $seg = $segs[$i]
            if ([string]::IsNullOrWhiteSpace($seg)) { continue }
            $cur = Get-JsonPropertyValue -Object $cur -Name $seg
            if ($null -eq $cur) { break }
        }
        if ($null -eq $cur) { continue }
        if ($cur -is [string] -or $cur -is [ValueType]) {
            $s = [string]$cur
            if (-not [string]::IsNullOrWhiteSpace($s)) { return $s }
        }
    }
    return ''
}

# 标准 Redfish FRU 读取：GET ComputerSystem 与 Chassis，按品牌 fru.json 的 read 路径映射为
# 与 Get-RedfishFru / /api/fru 归一后一致的嵌套结构（snake_case 键）。缺失字段留空（界面显示 N/A）。
function Get-StandardFru {
    param($Profile)

    # read 映射缺失时的通用兜底（与设计 §8.2 相同顺序）
    $defaultRead = [ordered]@{
        product_manufacturer    = @('{system}.Manufacturer')
        product_name            = @('{system}.Model', '{system}.Product')
        product_part_number     = @('{system}.PartNumber')
        product_serial_number   = @('{system}.SerialNumber', '{chassis}.SerialNumber')
        product_version         = @('{system}.BiosVersion')
        asset_tag               = @('{system}.AssetTag', '{chassis}.AssetTag')
        chassis_part_number     = @('{chassis}.PartNumber')
        chassis_serial_number   = @('{chassis}.SerialNumber')
        board_manufacturer      = @('{chassis}.Manufacturer')
        board_product_name      = @('{chassis}.Model')
        board_serial_number     = @('{chassis}.SerialNumber')
        board_part_number       = @('{chassis}.PartNumber')
        configuration_model     = @('{system}.SKU')
    }
    $readMap = $null
    $mapDoc = Get-FruMapDoc -Profile $Profile
    if ($null -ne $mapDoc) { $readMap = Get-JsonPropertyValue -Object $mapDoc -Name 'read' }
    if ($null -eq $readMap) { $readMap = $defaultRead }

    $systemPath = '/redfish/v1/Systems/1'
    $chassisCollection = '/redfish/v1/Chassis'
    $chassisId = '1'
    $managerPath = ''
    if ($null -ne $script:RfRes) {
        $v = Get-JsonPropertyValue -Object $script:RfRes -Name 'System'
        if ($null -ne $v -and -not [string]::IsNullOrWhiteSpace([string]$v)) { $systemPath = [string]$v }
        $v = Get-JsonPropertyValue -Object $script:RfRes -Name 'ChassisId'
        if ($null -ne $v -and -not [string]::IsNullOrWhiteSpace([string]$v)) { $chassisId = [string]$v }
        $v = Get-JsonPropertyValue -Object $script:RfRes -Name 'ManagementInterface'
        if ($null -ne $v -and -not [string]::IsNullOrWhiteSpace([string]$v)) {
            $managerPath = [string]$v
            if ($managerPath -match '^(.*?)/EthernetInterfaces/') { $managerPath = $Matches[1] }
        }
    }
    $resCfg = Get-JsonPropertyValue -Object $Profile -Name 'resources'
    $chassisCfg = Get-JsonPropertyValue -Object $resCfg -Name 'chassis'
    $cColl = [string](Get-JsonPropertyValue -Object $chassisCfg -Name 'collection')
    if (-not [string]::IsNullOrWhiteSpace($cColl)) { $chassisCollection = $cColl }

    $docs = @{
        '{system}'  = (Get-RfDocSafe -Path $systemPath)
        '{chassis}' = (Get-RfDocSafe -Path ($chassisCollection.TrimEnd('/') + '/' + $chassisId))
        '{manager}' = $null
    }
    if (-not [string]::IsNullOrWhiteSpace($managerPath)) { $docs['{manager}'] = Get-RfDocSafe -Path $managerPath }

    $out = [ordered]@{
        device  = [ordered]@{ id = 0; name = 'System' }
        chassis = [ordered]@{ part_number = ''; serial_number = '' }
        board   = [ordered]@{ manufacturer = ''; product_name = ''; serial_number = ''; part_number = '' }
        product = [ordered]@{
            manufacturer        = ''
            product_name        = ''
            part_number         = ''
            product_version     = ''
            serial_number       = ''
            asset_tag           = ''
            configuration_model = ''
        }
    }
    foreach ($key in $script:FruFields.Keys) {
        $val = Get-FruMapValue -ReadMap $readMap -Key $key -Docs $docs
        $path = $script:FruFields[$key].Path
        $out[$path[0]][$path[1]] = [string]$val
    }
    return $out
}

# 品牌 FRU 分派：H3C → /api/fru；XorcoreBMC → FruInfo；其他标准品牌 → Get-StandardFru。
function Get-BrandFru {
    param([string]$Brand, $Context)
    $normalized = ConvertTo-RfBrandName -Name $Brand
    if ([string]::IsNullOrWhiteSpace($normalized)) { $normalized = [string]$Brand }

    if ($normalized -eq 'XorcoreBMC') { return (Get-RedfishFru) }
    if ($normalized -eq 'H3C') {
        $data = Invoke-FruApi -Method 'GET' -Path '/api/fru'
        if ($data -is [string]) { throw ("HDM 返回的 FRU 数据不是 JSON：{0}" -f (Get-TextPreview $data 200)) }
        $arr = @($data | Where-Object { $null -ne $_ })
        if ($arr.Count -eq 0) { throw 'HDM 未返回 FRU 信息' }
        return $arr[0]
    }

    $profile = $null
    if ($Context -is [System.Collections.IDictionary]) {
        if ($Context.Contains('Profile')) { $profile = $Context['Profile'] }
    } elseif ($null -ne $Context) {
        $profile = Get-JsonPropertyValue -Object $Context -Name 'Profile'
    }
    if ($null -eq $profile) { $profile = Get-RfBrandProfile -Brand $normalized }
    return (Get-StandardFru -Profile $profile)
}

# 读取 Redfish FRU（新版 BMC：GET <FruInfoPath>），
# 映射为与 /api/fru 单设备一致的结构，供 Get-FruFieldValue / New-FruPayload 复用。
# 路径优先取品牌探测结果 $script:FruInfoPath；为空则从 Systems/1 的 Oem.BMC.Fru.@odata.id 解析；
# 仍为空则回退 '/redfish/v1/Systems/1/FruInfo'。
function Get-RedfishFru {
    $path = $script:FruInfoPath
    if (-not $path) {
        try {
            $sys = Invoke-CurlRaw -Method 'GET' -Path '/redfish/v1/Systems/1'
            if ($sys.Status -eq 200 -and $sys.Body) {
                $sysObj = $sys.Body | ConvertFrom-Json
                $oid = Get-JsonPropertyValue -Object (Get-JsonPropertyValue -Object (Get-JsonPropertyValue -Object $sysObj -Name 'Oem') -Name 'BMC') -Name 'Fru'
                $oid = Get-JsonPropertyValue -Object $oid -Name '@odata.id'
                if ($oid -and ([string]$oid -match '^/redfish/')) { $path = [string]$oid }
            }
        } catch { $path = $null }
    }
    if (-not $path) { $path = '/redfish/v1/Systems/1/FruInfo' }
    $script:FruInfoPath = $path
    $resp = Invoke-CurlRaw -Method 'GET' -Path $path
    if ($resp.Status -eq -1) {
        throw "无法连接 $($script:Base)$path：$(Get-TextPreview $resp.Body 300)"
    }
    if ($resp.Status -ge 400) {
        throw "Redfish 请求失败：GET $path -> HTTP $($resp.Status)：$(Get-TextPreview $resp.Body 300)"
    }
    $data = $null
    try { $data = $resp.Body | ConvertFrom-Json } catch { $data = $null }
    if ($null -eq $data -or $data -is [string]) {
        throw "Redfish FRU 响应不是 JSON 对象：$(Get-TextPreview $resp.Body 200)"
    }
    $chassis = Get-JsonPropertyValue -Object $data -Name 'Chassis'
    $board = Get-JsonPropertyValue -Object $data -Name 'MainBoard'
    $product = Get-JsonPropertyValue -Object $data -Name 'Product'
    if ($null -eq $product) {
        throw 'Redfish FRU 响应缺少 Product 节点，无法解析'
    }
    # 设备固件拼写为 ConfigrationModel，个别固件为 ConfigurationModel，两种都兼容
    $cfg = Get-JsonPropertyValue -Object $product -Name 'ConfigrationModel'
    if ($null -eq $cfg) { $cfg = Get-JsonPropertyValue -Object $product -Name 'ConfigurationModel' }
    return [ordered]@{
        device  = [ordered]@{ id = 0; name = 'System' }
        chassis = [ordered]@{
            part_number   = [string](Get-JsonPropertyValue -Object $chassis -Name 'PartNumber')
            serial_number = [string](Get-JsonPropertyValue -Object $chassis -Name 'SerialNumber')
        }
        board   = [ordered]@{
            manufacturer  = [string](Get-JsonPropertyValue -Object $board -Name 'Manufacturer')
            product_name  = [string](Get-JsonPropertyValue -Object $board -Name 'PrettyName')
            serial_number = [string](Get-JsonPropertyValue -Object $board -Name 'SerialNumber')
            part_number   = [string](Get-JsonPropertyValue -Object $board -Name 'PartNumber')
        }
        product = [ordered]@{
            manufacturer        = [string](Get-JsonPropertyValue -Object $product -Name 'Manufacturer')
            product_name        = [string](Get-JsonPropertyValue -Object $product -Name 'PrettyName')
            part_number         = [string](Get-JsonPropertyValue -Object $product -Name 'PartNumber')
            product_version     = [string](Get-JsonPropertyValue -Object $product -Name 'Version')
            serial_number       = [string](Get-JsonPropertyValue -Object $product -Name 'SerialNumber')
            asset_tag           = [string](Get-JsonPropertyValue -Object $product -Name 'AssetTag')
            configuration_model = [string]$cfg
        }
    }
}

# 查询 FRU：返回 /api/fru 的完整数组；-DeviceId >=0 时返回匹配 device.id 的单个对象。
function Get-FruInfo {
    param([int]$DeviceId = -1)
    # 纯 IPMI 会话（FRU 会话失败后的 IPMI 兜底）：无 Redfish 数据源，从 EEPROM 读 12 字段
    if ($script:FruWriteMode -eq 'Ipmi' -and $script:FruAuthMode -ne 'RedfishBmc') {
        $one = Merge-IpmiFruValues -Fru $null
        if ($DeviceId -ge 0 -and $DeviceId -ne 0) { throw "未找到设备 ID 为 $DeviceId 的 FRU" }
        return $one
    }
    if ($script:FruAuthMode -eq 'RedfishBmc') {
        if ($DeviceId -ge 0 -and $DeviceId -ne 0) { throw "未找到设备 ID 为 $DeviceId 的 FRU" }
        $one = Get-RedfishFru
        # IPMI 写入模式下展示 EEPROM 实际值（Redfish 只读字段可能与 EEPROM 不一致）
        if ($script:FruWriteMode -eq 'Ipmi') { $one = Merge-IpmiFruValues -Fru $one }
        if ($DeviceId -ge 0) { return $one }
        return $one
    }
    # 标准/OEM Redfish 品牌：从 ComputerSystem + Chassis 标准字段映射 13 个友好键
    if ($script:FruAuthMode -eq 'RedfishStandard' -or $script:FruAuthMode -eq 'RedfishOem') {
        if ($DeviceId -ge 0 -and $DeviceId -ne 0) { throw "未找到设备 ID 为 $DeviceId 的 FRU" }
        $brand = ''
        if ($null -ne $script:RfRes) {
            $b = Get-JsonPropertyValue -Object $script:RfRes -Name 'Brand'
            if ($null -ne $b) { $brand = [string]$b }
        }
        $profile = Get-RfBrandProfile -Brand $brand
        return (Get-BrandFru -Brand $brand -Context @{ Profile = $profile })
    }
    $data = Invoke-FruApi -Method 'GET' -Path '/api/fru'
    if ($data -is [string]) { throw ("HDM 返回的 FRU 数据不是 JSON：{0}" -f (Get-TextPreview $data 200)) }
    # 注意：@($null) 会得到一个含 $null 的数组，必须过滤空元素再判断
    $arr = @($data | Where-Object { $null -ne $_ })
    if ($arr.Count -eq 0) { throw 'HDM 未返回 FRU 信息' }
    if ($DeviceId -ge 0) {
        foreach ($f in $arr) {
            $id = Get-FruFieldValue -Fru $f -Path @('device', 'id')
            if ($null -ne $id -and [string]$id -eq [string]$DeviceId) { return $f }
        }
        throw "未找到设备 ID 为 $DeviceId 的 FRU"
    }
    # 返回数组本身：调用方用 @() 收集时才不会变成"单元素数组（元素是整个数组）"
    return $arr
}

# 从 FRU 数组选择设备：DeviceId<0 取第一个，否则按 device.id 匹配。
function Select-FruDevice {
    param(
        [AllowNull()]$Frus,
        [int]$DeviceId = -1
    )
    $list = @($Frus | Where-Object { $null -ne $_ })
    if ($list.Count -eq 0) { throw 'HDM 未返回 FRU 信息' }
    if ($DeviceId -lt 0) {
        if ($list.Count -gt 1) {
            throw ("检测到 {0} 个 FRU 设备，请用 -DeviceId 指定要修改的设备（先执行 Show 查看设备 id）" -f $list.Count)
        }
        return $list[0]
    }
    foreach ($f in $list) {
        $id = Get-FruFieldValue -Fru $f -Path @('device', 'id')
        if ($null -ne $id -and [string]$id -eq [string]$DeviceId) { return $f }
    }
    throw "未找到设备 ID 为 $DeviceId 的 FRU"
}

# 由当前 FRU 生成 setfru payload：始终包含 13 个 API 键，默认 '' 再用当前值填充（$null→''）。
function New-FruPayload {
    param([AllowNull()]$Fru)
    $payload = [ordered]@{}
    foreach ($key in $script:FruFields.Keys) {
        $payload[$script:FruFields[$key].Api] = ''
    }
    foreach ($key in $script:FruFields.Keys) {
        $val = Get-FruFieldValue -Fru $Fru -Path $script:FruFields[$key].Path
        if ($null -eq $val) { $val = '' } else { $val = [string]$val }
        $payload[$script:FruFields[$key].Api] = $val
    }
    return $payload
}

# 标准/OEM Redfish FRU 写入：仅 asset_tag 可写，其他字段在发出 PATCH 前直接拒绝。
# PATCH ComputerSystem（$script:RfRes.System）：GET 响应有 ETag 时带 If-Match，无 ETag 时不带；
# 首次 412 自动重取 ETag 重试一次（与 RedfishBmc 行为一致，但不强制要求 ETag）。
function Set-FruInfoStandard {
    param(
        [Parameter(Mandatory = $true)][AllowNull()]$Fru,
        [Parameter(Mandatory = $true)][hashtable]$Changes
    )
    if ($null -eq $Changes -or $Changes.Count -eq 0) { throw '未指定修改内容' }
    $val = $null
    foreach ($rawKey in $Changes.Keys) {
        $key = $null
        foreach ($k in $script:FruFields.Keys) { if ($k -ieq [string]$rawKey) { $key = $k; break } }
        if (-not $key) {
            throw ("未知的 FRU 字段：{0}。可用字段：{1}" -f $rawKey, ($script:FruFields.Keys -join ', '))
        }
        # 关键约束：非资产标签字段必须在任何 PATCH 之前拒绝，绝不静默跳过或整块覆盖
        if ($key -ne 'asset_tag') {
            throw ("该品牌 Redfish 仅资产标签可写，其他字段请启用 IPMI；字段 {0} 为只读" -f $key)
        }
        $val = [string]$Changes[$rawKey]
    }
    if ([string]::IsNullOrWhiteSpace($val)) { throw '资产标签（asset_tag）不能为空' }

    $sysPath = '/redfish/v1/Systems/1'
    if ($null -ne $script:RfRes) {
        $p = Get-JsonPropertyValue -Object $script:RfRes -Name 'System'
        if ($null -ne $p -and -not [string]::IsNullOrWhiteSpace([string]$p)) { $sysPath = [string]$p }
    }
    $json = @{ AssetTag = $val } | ConvertTo-Json -Compress

    $patch = $null
    for ($attempt = 1; $attempt -le 2; $attempt++) {
        $getResp = Invoke-CurlRaw -Method 'GET' -Path $sysPath
        if ($getResp.Status -eq -1) {
            throw "读取资源版本失败：$(Get-TextPreview $getResp.Body 300)"
        }
        if ($getResp.Status -ge 400) {
            throw ("读取资源版本失败：GET {0} -> HTTP {1}：{2}" -f $sysPath, $getResp.Status, (Get-TextPreview $getResp.Body 300))
        }
        $etag = $null
        foreach ($line in ($getResp.Headers -split "\r?\n")) {
            if ($line -match '(?i)^ETag:\s*(.+)$') { $etag = $Matches[1].Trim(); break }
        }
        $headers = @()
        if (-not [string]::IsNullOrWhiteSpace($etag)) { $headers = @("If-Match: $etag") }
        $patch = Invoke-CurlRaw -Method 'PATCH' -Path $sysPath -Json $json -Headers $headers
        if ($patch.Status -eq 412 -and $attempt -lt 2) { continue }
        break
    }
    if ($null -eq $patch) { throw '未能读取资源版本或写入资产标签（重试后仍未发出 PATCH 请求）' }
    if ($patch.Status -eq -1) { throw "写入资产标签失败：$(Get-TextPreview $patch.Body 300)" }
    if ($patch.Status -ge 400) {
        throw ("写入资产标签失败：PATCH {0} -> HTTP {1}：{2}；该字段不可写或写入被拒绝时，请改用 IPMI（-IpmiTool / H3C_IPMITOOL）" -f $sysPath, $patch.Status, (Get-TextPreview $patch.Body 300))
    }
    return [ordered]@{ asset_tag_string = $val }
}

# Redfish FRU 模式写入：该设备仅开放资产标签（AssetTag）。
# 写前必须重新 GET /redfish/v1/Systems/1 取 ETag（每次 PATCH 成功后 ETag 都会变化），
# 再 PATCH /redfish/v1/Systems/1 并带 If-Match。If-Match 通过头文件方式传入，
# 规避 PS5.1 把原生参数交给 curl.exe 时吞掉内嵌双引号（W/"..." → W/...）的问题。
function Set-FruInfoRedfish {
    param(
        [Parameter(Mandatory = $true)][AllowNull()]$Fru,
        [Parameter(Mandatory = $true)][hashtable]$Changes
    )
    if ($null -eq $Changes -or $Changes.Count -eq 0) { throw '未指定修改内容' }
    $val = $null
    foreach ($rawKey in $Changes.Keys) {
        $key = $null
        foreach ($k in $script:FruFields.Keys) { if ($k -ieq [string]$rawKey) { $key = $k; break } }
        if (-not $key) {
            throw ("未知的 FRU 字段：{0}。可用字段：{1}" -f $rawKey, ($script:FruFields.Keys -join ', '))
        }
        if ($key -ne 'asset_tag') {
            throw ("该设备为 Redfish FRU 模式，仅支持修改资产标签（asset_tag）；字段 {0} 为只读" -f $key)
        }
        $val = [string]$Changes[$rawKey]
    }
    if ([string]::IsNullOrWhiteSpace($val)) { throw '资产标签（asset_tag）不能为空' }
    $bytes = [Text.Encoding]::UTF8.GetByteCount($val)
    if ($bytes -gt 32) {
        throw ("资产标签（asset_tag）长度 {0} 字节，超过 32 字节限制（一个汉字按 3 字节计）" -f $bytes)
    }
    $json = @{ AssetTag = $val } | ConvertTo-Json -Compress
    # 写前重新取 ETag；若首次 PATCH 返回 412（ETag 已被其他请求刷新），自动重取 ETag 重试一次。
    $patch = $null
    for ($attempt = 1; $attempt -le 2; $attempt++) {
        $getResp = Invoke-CurlRaw -Method 'GET' -Path '/redfish/v1/Systems/1'
        if ($getResp.Status -eq -1) {
            throw "读取资源版本失败：$(Get-TextPreview $getResp.Body 300)"
        }
        if ($getResp.Status -ge 400) {
            throw ("读取资源版本失败：GET /redfish/v1/Systems/1 -> HTTP {0}：{1}" -f $getResp.Status, (Get-TextPreview $getResp.Body 300))
        }
        $etag = $null
        foreach ($line in ($getResp.Headers -split "\r?\n")) {
            if ($line -match '(?i)^ETag:\s*(.+)$') { $etag = $Matches[1].Trim(); break }
        }
        if (-not $etag) { throw 'Redfish 响应缺少 ETag，无法安全修改资产标签' }
        $patch = Invoke-CurlRaw -Method 'PATCH' -Path '/redfish/v1/Systems/1' -Json $json -Headers @("If-Match: $etag")
        if ($patch.Status -eq 412) {
            if ($attempt -lt 2) { continue }
            throw '资源版本已变化（HTTP 412），请重试'
        }
        break
    }
    if ($null -eq $patch) { throw '未能读取资源版本或写入资产标签（重试后仍未发出 PATCH 请求）' }
    if ($patch.Status -eq -1) { throw "写入资产标签失败：$(Get-TextPreview $patch.Body 300)" }
    if ($patch.Status -ge 400) {
        throw ("写入资产标签失败：PATCH /redfish/v1/Systems/1 -> HTTP {0}：{1}" -f $patch.Status, (Get-TextPreview $patch.Body 300))
    }
    return [ordered]@{ asset_tag_string = $val }
}

# 修改 FRU：Changes 键为友好键，合并进完整 payload 后 POST /api/setfru，返回 payload（有序字典）。
function Set-FruInfo {
    param(
        [Parameter(Mandatory = $true)][AllowNull()]$Fru,
        [Parameter(Mandatory = $true)][hashtable]$Changes
    )
    if ($script:FruWriteMode -eq 'Ipmi') { return Set-FruInfoIpmi -Fru $Fru -Changes $Changes }
    if ($script:FruAuthMode -eq 'RedfishBmc') { return Set-FruInfoRedfish -Fru $Fru -Changes $Changes }
    if ($script:FruAuthMode -eq 'RedfishStandard' -or $script:FruAuthMode -eq 'RedfishOem') { return Set-FruInfoStandard -Fru $Fru -Changes $Changes }
    $payload = New-FruPayload -Fru $Fru
    foreach ($rawKey in $Changes.Keys) {
        $key = $null
        foreach ($k in $script:FruFields.Keys) { if ($k -ieq [string]$rawKey) { $key = $k; break } }
        if (-not $key) {
            throw ("未知的 FRU 字段：{0}。可用字段：{1}" -f $rawKey, ($script:FruFields.Keys -join ', '))
        }
        $val = [string]$Changes[$rawKey]
        $payload[$script:FruFields[$key].Api] = $val
    }
    # 全量提交：所有字段（含未修改的现有值）都必须满足设备端 32 字符限制
    foreach ($k in $script:FruFields.Keys) {
        $api = $script:FruFields[$k].Api
        $v = [string]$payload[$api]
        if ($v.Length -gt 32) {
            throw ("字段 {0}（{1}）长度 {2} 超过 32 字符限制" -f $script:FruFields[$k].Label, $k, $v.Length)
        }
    }
    if ([string]::IsNullOrWhiteSpace([string]$payload['asset_tag_string'])) {
        throw '资产标签（asset_tag）不能为空'
    }
    $json = $payload | ConvertTo-Json -Compress -Depth 5
    $resp = Invoke-FruApi -Method 'POST' -Path '/api/setfru' -Json $json
    $okInt = $null
    if ($null -ne $resp -and -not ($resp -is [string])) {
        $ok = Get-JsonPropertyValue -Object $resp -Name 'ok'
        if ($null -ne $ok) { try { $okInt = [int]$ok } catch { $okInt = $null } }
    }
    if ($null -ne $okInt -and $okInt -ne 0) { throw ("HDM 拒绝写入 FRU（ok={0}）" -f $okInt) }
    return $payload
}

# IPMI FRU 写入通道（中科可控 Xorcore / OpenBMC 风格设备）为可选组件。必须最后加载：其函数依赖本文件的 $script:FruFields 等。
# 精简部署/仅 Redfish 的副本可能没有该文件：缺失时跳过加载并降级为只读，
# 保证本库与各入口脚本仍能正常启动；$script:HdmIpmiAvailable 标记 IPMI 是否可用。
$script:HdmIpmiAvailable = $false
$script:HdmIpmiMissingMessage = '未找到 H3C-IpmiFru.ps1，IPMI 功能不可用；请使用完整发布包'
$ipmiModulePath = Join-Path $PSScriptRoot 'H3C-IpmiFru.ps1'
if (Test-Path -LiteralPath $ipmiModulePath -PathType Leaf) {
    . $ipmiModulePath
    $script:HdmIpmiAvailable = $true
} else {
    # 缺失时的降级实现：Connect-HDM 每次连接都会调用 Reset-IpmiFruSession，因此必须有空实现；
    # 真正执行 IPMI 动作的入口一律抛中文错误，不静默失败。
    $script:FruWriteMode = $null
    function Reset-IpmiFruSession {
        $script:FruWriteMode = $null
    }
    function Get-IpmiAddressFromBase {
        param([string]$Base)
        return $null
    }
    function Resolve-IpmiToolPath {
        param([string]$Explicit)
        # 返回哨兵值而非空：让调用方继续走到 Initialize-IpmiFruSession 并看到“模块缺失”的中文错误，
        # 而不是误报“未找到 ipmitool”。哨兵不会被真正当成 ipmitool 执行（Initialize 先抛错）。
        return '__H3C_IPMI_MODULE_MISSING__'
    }
    function Initialize-IpmiFruSession {
        param([string]$Tool, [string]$Address, [int]$Port = 623, [string]$User, [string]$Pass, [string]$BackupDir)
        throw $script:HdmIpmiMissingMessage
    }
}

# 品牌适配层（品牌 profile / 识别 / 钩子）：放在核心库末尾加载，
# 使所有既有 dot-source 本库的入口脚本与测试自动获得品牌相关函数。
. "$PSScriptRoot\H3C-Brand-Lib.ps1"
