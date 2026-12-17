<#
.SYNOPSIS
    本机临时 DHCP 给 BMC 配址并发现——唯一契约实现（canonical）。
.DESCRIPTION
    骨架阶段（Task 3）实现：CLI 参数校验、-DryRun 计划输出、-Action Cleanup 幂等清理、
    dhcp-state.json 与 result.json 契约输出。
    监听 / BOOTP-DHCP 编解码 / 地址分配 / 探测由后续任务补全；当前非 DryRun / 非 Cleanup 分支
    仅输出最小契约占位并以退出码 1（0 候选）收尾。

    物化：本文件经 build/Sync-Shared.ps1 拷贝到
      h3c-bios-config/scripts/discovery/ 与 aoto-dev-ops/components/HdmDiscovery/。
      请勿直接手改物化副本。
.NOTES
    退出码：0=有候选 / DryRun 成功 / Cleanup 成功；1=正常结束 0 候选（含未实现占位）；2=参数或环境错误。
#>
[CmdletBinding()]
param(
    [string]$Action = 'Discover',
    [string]$StatePath = '',
    [int]$InterfaceIndex = 0,
    [string]$InterfaceAlias = '',
    [string]$ServerIp = '',
    [string]$PoolStart = '10.0.0.10',
    [string]$PoolEnd = '10.0.0.250',
    [int]$PrefixLength = 24,
    [string]$Gateway = '',
    [string]$DnsServer = '',
    [int]$TimeoutSec = 60,
    [int]$ListenPort = 67,
    [switch]$KeepListening,
    [string]$StopFile = '',
    [string[]]$ClientKeywords = @(),
    [string[]]$Reservations = @(),
    [string]$ReservationsFile = '',
    [string]$User = '',
    [string]$PassEnv = 'AOTO_GUI_SECRET',
    [string]$SessionCachePath = '',
    [string]$LibDir = '',
    [switch]$Json,
    [string]$OutDir = '',
    [switch]$SkipNetworkChange,
    [switch]$DryRun
)

# ============================================================
# 函数定义
# ============================================================

function Test-HdmAbsolutePath {
    # 仅接受全限定路径：盘符根（C:\ 或 C:/）或 UNC（\\host\share）。
    # 拒绝相对路径与盘符相对路径（C:foo）。
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    if (-not [System.IO.Path]::IsPathRooted($Path)) { return $false }
    if ($Path -match '^[A-Za-z]:[\\/]') { return $true }
    if ($Path -match '^\\\\') { return $true }
    return $false
}

function Test-HdmIPv4 {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return $false }
    $ip = $null
    if (-not [System.Net.IPAddress]::TryParse($Text, [ref]$ip)) { return $false }
    return ($ip.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork)
}

function ConvertTo-HdmIPv4UInt32 {
    param([string]$Text)
    $ip = [System.Net.IPAddress]::Parse($Text)
    $bytes = $ip.GetAddressBytes()
    return ([uint32]$bytes[0] -shl 24) -bor ([uint32]$bytes[1] -shl 16) -bor ([uint32]$bytes[2] -shl 8) -bor [uint32]$bytes[3]
}

function Test-HdmMac {
    # MAC 大小写不敏感，分隔符 : 或 - 均可（§15.2）。
    param([string]$Text)
    return ($Text -match '^[0-9A-Fa-f]{2}([:-][0-9A-Fa-f]{2}){5}$')
}

function ConvertTo-HdmMacCanonical {
    # 归一化为大写、冒号分隔（供保留表内部使用）。
    param([string]$Text)
    return ($Text -replace '-', ':').ToUpperInvariant()
}

function Get-HdmDhcpPlan {
    # 组装 -DryRun 的计划对象（契约 §7.7 形状，network 为其子集；plan 为 DryRun 附加的计划明细）。
    param(
        [int]$InterfaceIndex,
        [string]$InterfaceAlias,
        [string]$ServerIp,
        [string]$PoolStart,
        [string]$PoolEnd,
        [int]$PrefixLength,
        [string]$Gateway,
        [string]$DnsServer,
        [int]$ListenPort,
        [int]$TimeoutSec,
        [int]$ReservationsCount,
        [bool]$SkipNetworkChange
    )

    $willAddIp = $true
    if (-not [string]::IsNullOrWhiteSpace($ServerIp)) { $willAddIp = $false }
    if ($SkipNetworkChange) { $willAddIp = $false }
    $willAddRule = -not $SkipNetworkChange

    return [ordered]@{
        command = 'discover'
        mode    = 'dhcp'
        dryRun  = $true
        ranges  = @()
        candidates = @()
        scanned = @()
        leases  = @()
        network = [ordered]@{
            interfaceIndex = $InterfaceIndex
            interfaceAlias = $InterfaceAlias
            serverIp       = $ServerIp
            prefixLength   = $PrefixLength
            poolStart      = $PoolStart
            poolEnd        = $PoolEnd
            addedIp        = $willAddIp
            firewallRule   = $willAddRule
            restored       = $false
            reservations   = $ReservationsCount
        }
        plan = [ordered]@{
            gateway          = $Gateway
            dnsServer        = $DnsServer
            listenPort       = $ListenPort
            timeoutSec       = $TimeoutSec
            skipNetworkChange = [bool]$SkipNetworkChange
            steps = @(
                '校验并选定服务器地址（池外）',
                '写入 dhcp-state.json',
                '如需，添加临时 IP',
                '如需，添加临时防火墙入站规则（UDP）',
                '绑定并监听 DHCP 端口，接收 BMC 请求',
                '还原临时网络配置',
                '对租约地址探测 BMC 并输出 result.json'
            )
        }
        summary = [ordered]@{
            hosts = 0; targets = 0; open = 0; candidates = 0
            elapsedSec = 0.0; leases = 0; ignoredRelayed = 0
        }
    }
}

function Get-HdmDhcpPlaceholderResult {
    # 未实现监听/探测时的最小契约占位（0 候选），供非 DryRun / 非 Cleanup 分支使用。
    param(
        [int]$InterfaceIndex,
        [string]$InterfaceAlias,
        [string]$ServerIp,
        [string]$PoolStart,
        [string]$PoolEnd,
        [int]$PrefixLength
    )
    return [ordered]@{
        command = 'discover'
        mode    = 'dhcp'
        ranges  = @()
        candidates = @()
        scanned = @()
        leases  = @()
        network = [ordered]@{
            interfaceIndex = $InterfaceIndex
            interfaceAlias = $InterfaceAlias
            serverIp       = $ServerIp
            prefixLength   = $PrefixLength
            poolStart      = $PoolStart
            poolEnd        = $PoolEnd
            addedIp        = $false
            firewallRule   = $false
            restored       = $true
            reservations   = 0
        }
        summary = [ordered]@{
            hosts = 0; targets = 0; open = 0; candidates = 0
            elapsedSec = 0.0; leases = 0; ignoredRelayed = 0
        }
    }
}

function Write-HdmDhcpResult {
    # 序列化结果契约：写入 <OutDir>\result.json（UTF-8 无 BOM），并在 -Json 时输出到 stdout。
    param(
        $Result,
        [string]$OutDir = '',
        [switch]$Json
    )
    $jsonText = $Result | ConvertTo-Json -Depth 8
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
    if ($Json) { Write-Output $jsonText }
}

function Write-HdmDhcpState {
    # 状态文件（dhcp-state.json）落盘：UTF-8 无 BOM。
    param([string]$StatePath, $State)
    $jsonText = $State | ConvertTo-Json -Depth 6
    $dir = Split-Path -Parent $StatePath
    if (-not [string]::IsNullOrWhiteSpace($dir) -and -not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    [System.IO.File]::WriteAllText($StatePath, $jsonText, (New-Object System.Text.UTF8Encoding($false)))
}

function Read-HdmDhcpState {
    # 读取状态文件；不存在或为空返回 $null。
    param([string]$StatePath)
    if ([string]::IsNullOrWhiteSpace($StatePath)) { return $null }
    if (-not (Test-Path -LiteralPath $StatePath -PathType Leaf)) { return $null }
    $raw = Get-Content -LiteralPath $StatePath -Raw -Encoding UTF8
    if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
    try { return ($raw | ConvertFrom-Json) } catch { return $null }
}

function Remove-HdmDhcpState {
    param([string]$StatePath)
    if ([string]::IsNullOrWhiteSpace($StatePath)) { return }
    if (Test-Path -LiteralPath $StatePath -PathType Leaf) {
        Remove-Item -LiteralPath $StatePath -Force -ErrorAction SilentlyContinue
    }
}

function Invoke-HdmDhcpCleanup {
    # 幂等清理：读 state → 删临时防火墙规则 → 删临时 IP → 删 state 文件。
    # 目标（IP/规则）不存在时也视为成功（不报错）。
    param([string]$StatePath)

    $state = Read-HdmDhcpState -StatePath $StatePath
    if ($null -eq $state) {
        Remove-HdmDhcpState -StatePath $StatePath
        return
    }

    $ruleName = [string]$state.firewallRule
    if (-not [string]::IsNullOrWhiteSpace($ruleName)) {
        # 先探测存在性：不存在则跳过（幂等）；存在才删，删除用 -ErrorAction Stop，真实失败将向上抛出。
        $existingRule = Get-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue
        if ($null -ne $existingRule) {
            Remove-NetFirewallRule -DisplayName $ruleName -ErrorAction Stop
        }
    }

    $addedIp = [string]$state.addedIp
    $ifIndex = 0
    try { $ifIndex = [int]$state.interfaceIndex } catch { $ifIndex = 0 }
    if (-not [string]::IsNullOrWhiteSpace($addedIp)) {
        # 先探测存在性：不存在则跳过（幂等）；ifIndex 有效时按接口过滤，否则按 IP 全局探测。
        if ($ifIndex -gt 0) {
            $existingIp = Get-NetIPAddress -IPAddress $addedIp -InterfaceIndex $ifIndex -ErrorAction SilentlyContinue
        }
        else {
            $existingIp = Get-NetIPAddress -IPAddress $addedIp -ErrorAction SilentlyContinue
        }
        if ($null -ne $existingIp) {
            if ($ifIndex -gt 0) {
                Remove-NetIPAddress -IPAddress $addedIp -InterfaceIndex $ifIndex -Confirm:$false -ErrorAction Stop
            }
            else {
                Remove-NetIPAddress -IPAddress $addedIp -Confirm:$false -ErrorAction Stop
            }
        }
    }

    Remove-HdmDhcpState -StatePath $StatePath
    return
}

function Test-HdmDhcpParams {
    # 参数校验：返回 $true/$false，失败时 Write-Error 说明原因。
    # 校验通过后，脚本级变量 $script:HdmDhcpReservationCount 记录「生效的保留条数」。
    param(
        [string]$Action,
        [string]$StatePath,
        [int]$InterfaceIndex,
        [string]$ServerIp,
        [string]$PoolStart,
        [string]$PoolEnd,
        [int]$PrefixLength,
        [string]$OutDir,
        [string]$StopFile,
        [string]$LibDir,
        [string]$ReservationsFile,
        [string[]]$Reservations
    )

    $script:HdmDhcpReservationCount = 0

    # ---- Action ----
    if ($Action -ne 'Discover' -and $Action -ne 'Cleanup') {
        Write-Error ("非法 -Action：{0}（只支持 Discover / Cleanup）" -f $Action)
        return $false
    }

    # ---- Cleanup：只要求绝对路径的 StatePath ----
    if ($Action -eq 'Cleanup') {
        if ([string]::IsNullOrWhiteSpace($StatePath)) {
            Write-Error 'Cleanup 需要 -StatePath（dhcp-state.json 的绝对路径）'
            return $false
        }
        if (-not (Test-HdmAbsolutePath $StatePath)) {
            Write-Error ("-StatePath 必须是绝对路径：{0}" -f $StatePath)
            return $false
        }
        return $true
    }

    # ---- Discover ----
    if ($InterfaceIndex -lt 1) {
        Write-Error ("-InterfaceIndex 必填且需 >= 1（当前 {0}）" -f $InterfaceIndex)
        return $false
    }

    foreach ($pair in @(
            @{ N = '-OutDir'; V = $OutDir },
            @{ N = '-StopFile'; V = $StopFile },
            @{ N = '-LibDir'; V = $LibDir },
            @{ N = '-ReservationsFile'; V = $ReservationsFile })) {
        if (-not [string]::IsNullOrWhiteSpace($pair.V) -and -not (Test-HdmAbsolutePath $pair.V)) {
            Write-Error ("{0} 必须是绝对路径：{1}" -f $pair.N, $pair.V)
            return $false
        }
    }

    if ($PrefixLength -lt 1 -or $PrefixLength -gt 30) {
        Write-Error ("-PrefixLength 需在 1..30（当前 {0}）" -f $PrefixLength)
        return $false
    }

    if (-not (Test-HdmIPv4 $PoolStart)) { Write-Error ("-PoolStart 非法 IPv4：{0}" -f $PoolStart); return $false }
    if (-not (Test-HdmIPv4 $PoolEnd)) { Write-Error ("-PoolEnd 非法 IPv4：{0}" -f $PoolEnd); return $false }
    $startU = ConvertTo-HdmIPv4UInt32 $PoolStart
    $endU = ConvertTo-HdmIPv4UInt32 $PoolEnd
    if ($startU -gt $endU) {
        Write-Error ("-PoolStart 不能大于 -PoolEnd（{0} > {1}）" -f $PoolStart, $PoolEnd)
        return $false
    }
    $poolCount = [int]($endU - $startU) + 1
    if ($poolCount -gt 253) {
        Write-Error ("地址池过大：含 {0} 个地址（上限 253）" -f $poolCount)
        return $false
    }

    if (-not [string]::IsNullOrWhiteSpace($ServerIp)) {
        if (-not (Test-HdmIPv4 $ServerIp)) { Write-Error ("-ServerIp 非法 IPv4：{0}" -f $ServerIp); return $false }
        $serverU = ConvertTo-HdmIPv4UInt32 $ServerIp
        if ($serverU -ge $startU -and $serverU -le $endU) {
            Write-Error ("-ServerIp {0} 不能落在地址池内（{1}–{2}）" -f $ServerIp, $PoolStart, $PoolEnd)
            return $false
        }
    }

    # ---- 保留表：-Reservations（优先）与 -ReservationsFile 合并 ----
    $entries = New-Object System.Collections.ArrayList
    $seenMac = @{}
    foreach ($item in @($Reservations)) {
        if ([string]::IsNullOrWhiteSpace($item)) { continue }
        $parts = ([string]$item) -split '=', 2
        if ($parts.Count -ne 2) { Write-Error ("非法保留项（应为 MAC=IP）：{0}" -f $item); return $false }
        $mac = $parts[0].Trim()
        $rip = $parts[1].Trim()
        if (-not (Test-HdmMac $mac)) { Write-Error ("非法保留 MAC：{0}" -f $mac); return $false }
        if (-not (Test-HdmIPv4 $rip)) { Write-Error ("非法保留 IP：{0}" -f $rip); return $false }
        $macC = ConvertTo-HdmMacCanonical $mac
        $seenMac[$macC] = $true
        [void]$entries.Add([pscustomobject]@{ Mac = $macC; Ip = $rip })
    }
    if (-not [string]::IsNullOrWhiteSpace($ReservationsFile) -and (Test-Path -LiteralPath $ReservationsFile -PathType Leaf)) {
        $raw = Get-Content -LiteralPath $ReservationsFile -Raw -Encoding UTF8
        $parsed = $null
        try { $parsed = $raw | ConvertFrom-Json } catch {
            Write-Error ("-ReservationsFile 解析失败：{0}" -f $_.Exception.Message)
            return $false
        }
        foreach ($e in @($parsed)) {
            if ($null -eq $e) { continue }
            $mac = ([string]$e.mac).Trim()
            $rip = ([string]$e.ip).Trim()
            if ([string]::IsNullOrWhiteSpace($mac) -or [string]::IsNullOrWhiteSpace($rip)) { continue }
            $macC = ConvertTo-HdmMacCanonical $mac
            if ($seenMac.ContainsKey($macC)) { continue }
            if (-not (Test-HdmMac $mac)) { Write-Error ("非法保留 MAC（文件）：{0}" -f $mac); return $false }
            if (-not (Test-HdmIPv4 $rip)) { Write-Error ("非法保留 IP（文件）：{0}" -f $rip); return $false }
            $seenMac[$macC] = $true
            [void]$entries.Add([pscustomobject]@{ Mac = $macC; Ip = $rip })
        }
    }

    # 保留 IP：在池网段内、不与 ServerIp 冲突、表内不重复
    $maskU = [uint32]((4294967295L -shl (32 - $PrefixLength)) -band 4294967295L)
    $netU = [uint32]([uint32]$startU -band [uint32]$maskU)
    $seenIp = @{}
    foreach ($e in $entries) {
        if (-not [string]::IsNullOrWhiteSpace($ServerIp) -and $e.Ip -eq $ServerIp) {
            Write-Error ("保留 IP {0} 与 -ServerIp 冲突" -f $e.Ip)
            return $false
        }
        $eU = [uint32](ConvertTo-HdmIPv4UInt32 $e.Ip)
        if ([uint32]($eU -band [uint32]$maskU) -ne $netU) {
            Write-Error ("保留 IP {0} 不在池网段 {1}/{2} 内" -f $e.Ip, $PoolStart, $PrefixLength)
            return $false
        }
        if ($seenIp.ContainsKey($e.Ip)) {
            Write-Error ("保留 IP 重复：{0}" -f $e.Ip)
            return $false
        }
        $seenIp[$e.Ip] = $true
    }

    $script:HdmDhcpReservationCount = $entries.Count
    return $true
}

# ============================================================
# lib-only 守卫：单测 dot-source 时只加载函数，不执行主流程
# ============================================================
if ($env:HDM_DHCP_LIB_ONLY -eq '1') { return }

# ============================================================
# 主流程
# ============================================================

$paramsOk = $false
try {
    $paramsOk = Test-HdmDhcpParams -Action $Action -StatePath $StatePath -InterfaceIndex $InterfaceIndex `
        -ServerIp $ServerIp -PoolStart $PoolStart -PoolEnd $PoolEnd -PrefixLength $PrefixLength `
        -OutDir $OutDir -StopFile $StopFile -LibDir $LibDir `
        -ReservationsFile $ReservationsFile -Reservations $Reservations
} catch {
    Write-Error ("参数校验异常：{0}" -f $_.Exception.Message)
    $paramsOk = $false
}
if (-not $paramsOk) {
    exit 2
}

if ($Action -eq 'Cleanup') {
    try {
        Invoke-HdmDhcpCleanup -StatePath $StatePath
        exit 0
    } catch {
        Write-Error ("清理失败：{0}" -f $_.Exception.Message)
        exit 2
    }
}

if ($DryRun) {
    $plan = Get-HdmDhcpPlan -InterfaceIndex $InterfaceIndex -InterfaceAlias $InterfaceAlias -ServerIp $ServerIp `
        -PoolStart $PoolStart -PoolEnd $PoolEnd -PrefixLength $PrefixLength `
        -Gateway $Gateway -DnsServer $DnsServer -ListenPort $ListenPort -TimeoutSec $TimeoutSec `
        -ReservationsCount $script:HdmDhcpReservationCount -SkipNetworkChange $SkipNetworkChange.IsPresent
    Write-HdmDhcpResult -Result $plan -OutDir $OutDir -Json:$Json
    if (-not $Json) {
        $serverText = if ([string]::IsNullOrWhiteSpace($ServerIp)) { '（自动选择）' } else { $ServerIp }
        Write-Output ("DryRun：接口 {0}，服务器地址 {1}，池 {2}–{3}/{4}，模式 dhcp（未执行任何网络变更）" -f `
                $InterfaceIndex, $serverText, $PoolStart, $PoolEnd, $PrefixLength)
    }
    exit 0
}

# 占位：监听 / 编解码 / 探测由后续任务补全，当前输出最小契约（0 候选）后 exit 1
$placeholder = Get-HdmDhcpPlaceholderResult -InterfaceIndex $InterfaceIndex -InterfaceAlias $InterfaceAlias `
    -ServerIp $ServerIp -PoolStart $PoolStart -PoolEnd $PoolEnd -PrefixLength $PrefixLength
Write-HdmDhcpResult -Result $placeholder -OutDir $OutDir -Json:$Json
if (-not $Json) {
    Write-Output 'DHCP 监听/探测尚未实现（骨架）：0 候选。'
}
exit 1
