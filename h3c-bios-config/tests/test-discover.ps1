# tests/test-discover.ps1
# Task 3 测试：BMC 自动发现（候选排序 / 去重 / 端口探测 / Resolve 结果处理）
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-discover.ps1

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'test-helpers.ps1')
. (Join-Path $PSScriptRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\H3C-Redfish-Lib.ps1')

$MockBase = Get-TestMockBase
$MockPort = ([uri]$MockBase).Port

$cache = Join-Path $env:TEMP ('h3c-disc-cache-' + [guid]::NewGuid().ToString('N') + '.json')
function Put([string]$Base, [datetime]$When) {
    Set-HdmSessionCacheEntry (Get-HdmSessionCacheKey -Base $Base -User 'admin') @{
        base = $Base; user = 'admin'; vendor = 'H3C'; token = ''; sessionId = ''
        expiresUtc = $null
        updatedUtc = $When.ToUniversalTime().ToString('o'); lastOkUtc = $When.ToUniversalTime().ToString('o')
    } -Path $cache
}
Put 'https://10.9.9.12' (Get-Date)
Put 'https://10.8.8.30' (Get-Date).AddMinutes(-5)

# 1) 目标排序：cache（新→旧）→ neighbor → common → subnet，且去重
$targets = @(Get-HdmScanTargets -Subnets @('10.9.9.0/24') -SessionCachePath $cache -CommonTargets @('192.168.1.2'))
Assert-Equal $targets[0].Ip '10.9.9.12' -Msg '最新历史应排第一'
Assert-Equal $targets[0].Source 'cache'
Assert-Equal $targets[1].Ip '10.8.8.30' -Msg '次新历史应排第二'
Assert-Equal (@($targets | Where-Object { $_.Source -eq 'neighbor' -and $_.Ip -eq '10.9.9.4' -and $_.Port -eq 443 }).Count) 1 -Msg '应含最近命中地址 -8'
Assert-Equal (@($targets | Where-Object { $_.Source -eq 'neighbor' -and $_.Ip -eq '10.9.9.20' -and $_.Port -eq 443 }).Count) 1 -Msg '应含最近命中地址 +8'
Assert-Equal (@($targets | Where-Object { $_.Source -eq 'neighbor' -and $_.Ip -eq '10.9.9.4' -and $_.Port -eq 80 }).Count) 1 -Msg 'neighbor 也应覆盖 80 端口'
Assert-Equal (@($targets | Where-Object { $_.Source -eq 'common' -and $_.Ip -eq '192.168.1.2' -and $_.Port -eq 443 }).Count) 1
# /24 共 254 个可用地址；去重保留首次出现（cache 优先），故 subnet 来源剩 254 - 1（10.9.9.12 已在 cache）- 16（±8 邻近）= 237
Assert-Equal (@($targets | Where-Object { $_.Source -eq 'subnet' -and $_.Port -eq 443 }).Count) 237 -Msg '去重后 /24 应剩 237 个 443 subnet 候选'
Assert-Equal (@($targets | Where-Object { $_.Ip -eq '10.9.9.12' -and $_.Port -eq 443 }).Count) 1 -Msg '同 IP:Port 去重后只保留一次（cache 优先）'

# 1b) H3C_DISCOVER_NO_DEFAULTS=1 时常用默认地址为空
$env:H3C_DISCOVER_NO_DEFAULTS = '1'
try {
    $noDefaults = @(Get-HdmScanTargets -Subnets @('10.9.9.0/24') -SessionCachePath $cache)
    Assert-Equal (@($noDefaults | Where-Object { $_.Source -eq 'common' }).Count) 0 -Msg 'NO_DEFAULTS=1 时不应生成 common 候选'
} finally { Remove-Item Env:H3C_DISCOVER_NO_DEFAULTS -ErrorAction SilentlyContinue }

# 2) 注入 ProbeScript：只返回指定地址，候选字段完整，且凭据错误不影响候选
#    priority 组（cache/neighbor/common）一旦命中即提前返回，ProbeScript 只应被 priority 组调用
$seen = New-Object System.Collections.ArrayList
$probe = {
    param($t)
    [void]$seen.Add([pscustomobject]@{ Ip = $t.Ip; Port = $t.Port; Source = [string]$t.Source })
    if ($t.Ip -eq '10.9.9.12' -and $t.Port -eq 443) {
        return [pscustomobject]@{ Base = $t.Base; Ip = $t.Ip; Port = $t.Port; Scheme = $t.Scheme; Vendor = 'XorcoreBMC'; Product = '2U Rack Server'; Serial = '9800200308400719'; AuthRequired = $true; Source = $t.Source }
    }
    return $null
}
$targets2 = @(Get-HdmScanTargets -Subnets @('10.9.9.0/24') -SessionCachePath $cache -CommonTargets @())
$priorityCount = @($targets2 | Where-Object { $_.Source -ne 'subnet' }).Count
$cands = @(Find-HdmCandidates -Subnets @('10.9.9.0/24') -SessionCachePath $cache -CommonTargets @() -ProbeScript $probe -TimeoutSec 10)
Assert-Equal $cands.Count 1
Assert-Equal $cands[0].Base 'https://10.9.9.12'
Assert-Equal $cands[0].Vendor 'XorcoreBMC'
Assert-Equal $cands[0].AuthRequired $true -Msg '鉴权失败仍应作为候选返回'
Assert-Equal $seen.Count $priorityCount -Msg "priority 组命中后应提前返回，ProbeScript 只应被 priority 组调用（实际调用 $($seen.Count) 次，priority 目标 $priorityCount 个）"
Assert-Equal (@($seen | Where-Object { $_.Source -eq 'subnet' }).Count) 0 -Msg 'priority 组命中后不应再扫 subnet 组'

# 2b) priority 组 0 台时才继续扫 subnet 组（探针只命中网段内 10.9.9.100:443）
$seenSub = New-Object System.Collections.ArrayList
$probeSubnet = {
    param($t)
    [void]$seenSub.Add([pscustomobject]@{ Ip = $t.Ip; Port = $t.Port; Source = [string]$t.Source })
    if ($t.Ip -eq '10.9.9.100' -and $t.Port -eq 443) {
        return [pscustomobject]@{ Base = $t.Base; Ip = $t.Ip; Port = $t.Port; Scheme = $t.Scheme; Vendor = 'H3C'; Product = ''; Serial = ''; AuthRequired = $false; Source = $t.Source }
    }
    return $null
}
$candsSub = @(Find-HdmCandidates -Subnets @('10.9.9.0/24') -SessionCachePath $cache -CommonTargets @() -ProbeScript $probeSubnet -TimeoutSec 10)
Assert-Equal $candsSub.Count 1
Assert-Equal $candsSub[0].Ip '10.9.9.100'
Assert-Equal $candsSub[0].Source 'subnet'
Assert-Equal (@($seenSub | Where-Object { $_.Source -eq 'subnet' }).Count -gt 0) $true -Msg 'priority 组 0 台时应继续扫 subnet 组'

# 3) Resolve：单台返回；0 台抛错；多台非交互抛错并列出候选
$one = Resolve-HdmEndpoint -User admin -Pass admin -Subnets @('10.9.9.0/24') -SessionCachePath $cache -CommonTargets @() -ProbeScript $probe
Assert-Equal $one.Base 'https://10.9.9.12'
Assert-Equal $one.Vendor 'XorcoreBMC'

# 3b) Resolve 命中后写回历史条目：token 为空，lastOkUtc 接近当前时间
$cache3 = Join-Path $env:TEMP ('h3c-disc-c3-' + [guid]::NewGuid().ToString('N') + '.json')
Resolve-HdmEndpoint -User admin -Pass admin -Subnets @('10.9.9.0/24') -SessionCachePath $cache3 -CommonTargets @() -ProbeScript $probe | Out-Null
$written = (Get-HdmSessionCache -Path $cache3).Entries[(Get-HdmSessionCacheKey -Base 'https://10.9.9.12' -User 'admin')]
Assert-Equal ($null -ne $written) $true -Msg 'Resolve 命中后应写回历史条目'
Assert-Equal ([string]$written.token) '' -Msg '写回的历史条目 token 应为空'
$writtenAge = ([DateTimeOffset]::UtcNow - [DateTimeOffset]::Parse([string]$written.lastOkUtc)).TotalSeconds
Assert-Equal ($writtenAge -lt 120) $true -Msg "写回的 lastOkUtc 应接近当前时间（实际差 $writtenAge 秒）"

$none = { param($t) return $null }
$err0 = $null
try { Resolve-HdmEndpoint -User admin -Pass admin -Subnets @('10.9.9.0/24') -SessionCachePath $cache -CommonTargets @() -ProbeScript $none | Out-Null } catch { $err0 = $_.Exception.Message }
Assert-Equal ($err0 -match '未发现 BMC') $true -Msg "0 台应抛未发现（实际：$err0）"

$two = {
    param($t)
    if ($t.Ip -eq '10.9.9.13' -or $t.Ip -eq '10.9.9.14') {
        return [pscustomobject]@{ Base = $t.Base; Ip = $t.Ip; Port = $t.Port; Scheme = $t.Scheme; Vendor = 'H3C'; Product = ''; Serial = ''; AuthRequired = $false; Source = $t.Source }
    }
}
$err2 = $null
try { Resolve-HdmEndpoint -User admin -Pass admin -NonInteractive -Subnets @('10.9.9.0/24') -SessionCachePath $cache -CommonTargets @() -ProbeScript $two | Out-Null } catch { $err2 = $_.Exception.Message }
Assert-Equal ($err2 -match '10\.9\.9\.13' -and $err2 -match '10\.9\.9\.14') $true -Msg "多台非交互应列出候选（实际：$err2）"

# 4) 真实扫描路径：本地 mock（需 Mock 根资源带 RedfishVersion）
Start-Mock -AuthMode Basic
try {
    $real = @(Find-HdmCandidates -Subnets @('127.0.0.1/32') -CommonTargets @() -Ports @($MockPort) -TimeoutSec 10)
    Assert-Equal $real.Count 1 -Msg "真实扫描应发现本地 mock（实际：$($real.Count)）"
    Assert-Equal $real[0].Port $MockPort
    Assert-Equal $real[0].Scheme 'http'
    Assert-Equal $real[0].Source 'subnet'

    # 4b) WaitHandle 上限回归：≥65 个目标必须分批探测（.NET 单次 WaitAny 上限 64）
    $many = @()
    for ($i = 0; $i -lt 66; $i++) {
        $many += [pscustomobject]@{ Ip = '127.0.0.1'; Port = $MockPort; Base = $MockBase; Scheme = 'http'; Source = 'subnet' }
    }
    $opened = @(Get-HdmOpenTarget -Targets $many -Deadline (Get-Date).AddSeconds(10))
    Assert-Equal $opened.Count 66 -Msg "66 个目标应全部探测成功（实际：$($opened.Count)）"
} finally { Stop-Mock }

# 5) 0 台（TEST-NET-1，不可路由）
$empty = @(Find-HdmCandidates -Subnets @('192.0.2.0/32') -CommonTargets @() -Ports @(80) -TimeoutSec 3)
Assert-Equal $empty.Count 0

# 5b) 真实鉴权路径：根资源开放但受保护资源需鉴权 + 凭据错误 → 仍为候选，AuthRequired=$true
Start-Mock -AuthMode Basic -ProtectedAuthRequired
try {
    $guarded = @(Find-HdmCandidates -Subnets @('127.0.0.1/32') -CommonTargets @() -Ports @($MockPort) -TimeoutSec 10 -User admin -Pass wrongpw)
    Assert-Equal $guarded.Count 1 -Msg "凭据错误不等于没设备（实际：$($guarded.Count)）"
    Assert-Equal $guarded[0].AuthRequired $true -Msg '受保护资源需鉴权时应标记 AuthRequired'
    Assert-Equal (-not [string]::IsNullOrWhiteSpace([string]$guarded[0].Vendor)) $true -Msg 'Vendor 不应为空'
} finally { Stop-Mock }

# 5c) 裸 401（根资源直接要求鉴权）→ Basic 重试仍 401，仍为候选且 AuthRequired=$true
Start-Mock -AuthMode Session401
try {
    $bare = @(Find-HdmCandidates -Subnets @('127.0.0.1/32') -CommonTargets @() -Ports @($MockPort) -TimeoutSec 10 -User admin -Pass admin)
    Assert-Equal $bare.Count 1 -Msg "根资源 401 也应作为候选（实际：$($bare.Count)）"
    Assert-Equal $bare[0].AuthRequired $true -Msg '根资源 401 + Basic 重试仍 401 应标记 AuthRequired'
    Assert-Equal $bare[0].Port $MockPort
} finally { Stop-Mock }

# 5d) 历史里的主机名（非 IPv4 字面量）不参与 TCP 预扫，由 curl 直接探测命中
$cache5 = Join-Path $env:TEMP ('h3c-disc-c5-' + [guid]::NewGuid().ToString('N') + '.json')
Set-HdmSessionCacheEntry (Get-HdmSessionCacheKey -Base "http://localhost:$MockPort" -User 'admin') @{
    base = "http://localhost:$MockPort"; user = 'admin'; vendor = 'H3C'; token = ''; sessionId = ''
    expiresUtc = $null
    updatedUtc = (Get-Date).ToUniversalTime().ToString('o'); lastOkUtc = (Get-Date).ToUniversalTime().ToString('o')
} -Path $cache5
Start-Mock -AuthMode Basic
try {
    $byHost = @(Find-HdmCandidates -Subnets @('192.0.2.0/32') -SessionCachePath $cache5 -CommonTargets @() -Ports @($MockPort) -TimeoutSec 10)
    Assert-Equal (@($byHost | Where-Object { $_.Ip -eq 'localhost' -and $_.Port -eq $MockPort -and $_.Source -eq 'cache' }).Count) 1 -Msg '历史主机名应由 curl 直接探测命中'
} finally { Stop-Mock }
Remove-Item -Force $cache5 -ErrorAction SilentlyContinue

# 6) 显式 -Base 的 Connect-HDM 不触发发现（发现函数被替换后仍可连接）
$cache2 = Join-Path $env:TEMP ('h3c-disc-c2-' + [guid]::NewGuid().ToString('N') + '.json')
Start-Mock -AuthMode Basic
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin -SessionCachePath $cache2 -NoSessionCache
    Assert-Equal $script:AuthMode 'Basic'
} finally { Stop-Mock }

Remove-Item -Force $cache, $cache2, $cache3 -ErrorAction SilentlyContinue
Write-Output 'PASS: test-discover.ps1 全部通过'
