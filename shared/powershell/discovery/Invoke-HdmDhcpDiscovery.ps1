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

function Read-HdmDhcpPacket {
    # 解析 BOOTP/DHCP 报文（§7.6）：BOOTP 头 236 字节 + magic cookie(236) + options(240)。
    # 返回 hashtable，键严格为 Op/Xid/Chaddr/Giaddr/MessageType/RequestedIp/ServerId/Hostname/VendorClass。
    # 纯函数：不做任何网络 I/O。
    param([byte[]]$Bytes)

    $result = @{
        Op          = 0
        Xid         = [uint32]0
        Chaddr      = ''
        Giaddr      = ''
        MessageType = 0
        RequestedIp = ''
        ServerId    = ''
        Hostname    = ''
        VendorClass = ''
    }
    if ($null -eq $Bytes -or $Bytes.Length -lt 240) { return $result }

    $result.Op = [int]$Bytes[0]
    $result.Xid = ([uint32]$Bytes[4] -shl 24) -bor ([uint32]$Bytes[5] -shl 16) -bor ([uint32]$Bytes[6] -shl 8) -bor [uint32]$Bytes[7]
    $result.Giaddr = ('{0}.{1}.{2}.{3}' -f $Bytes[24], $Bytes[25], $Bytes[26], $Bytes[27])
    $macParts = @()
    for ($i = 28; $i -lt 34; $i++) { $macParts += ('{0:X2}' -f $Bytes[$i]) }
    $result.Chaddr = ($macParts -join ':')

    $i = 240
    while ($i -lt $Bytes.Length) {
        $code = [int]$Bytes[$i]
        if ($code -eq 255) { break }
        if ($code -eq 0) { $i++; continue }
        if ($i + 1 -ge $Bytes.Length) { break }
        $len = [int]$Bytes[$i + 1]
        $valStart = $i + 2
        if ($valStart + $len -gt $Bytes.Length) { break }
        switch ($code) {
            53 { if ($len -ge 1) { $result.MessageType = [int]$Bytes[$valStart] } }
            50 { if ($len -ge 4) { $result.RequestedIp = ('{0}.{1}.{2}.{3}' -f $Bytes[$valStart], $Bytes[$valStart + 1], $Bytes[$valStart + 2], $Bytes[$valStart + 3]) } }
            54 { if ($len -ge 4) { $result.ServerId = ('{0}.{1}.{2}.{3}' -f $Bytes[$valStart], $Bytes[$valStart + 1], $Bytes[$valStart + 2], $Bytes[$valStart + 3]) } }
            12 { if ($len -ge 1) { $result.Hostname = [System.Text.Encoding]::ASCII.GetString($Bytes, $valStart, $len) } }
            60 { if ($len -ge 1) { $result.VendorClass = [System.Text.Encoding]::ASCII.GetString($Bytes, $valStart, $len) } }
        }
        $i = $valStart + $len
    }
    return $result
}

function New-HdmDhcpReply {
    # 构造 BOOTP/DHCP 应答（§7.6）：op=2，复制请求 xid/chaddr，广播，选项顺序 53/54/51/58/59/1[/3][/6]/255。
    # 总长补足 300 字节；返回 [byte[]]。
    param(
        [hashtable]$Request = @{},
        [string]$Yiaddr = '',
        [int]$MessageType = 2,
        [string]$ServerIp = '',
        [int]$PrefixLength = 24,
        [string]$Gateway = '',
        [string]$DnsServer = ''
    )

    $opt = New-Object System.Collections.Generic.List[byte]
    # 53 消息类型
    $opt.Add([byte]53); $opt.Add([byte]1); $opt.Add([byte]$MessageType)
    # 54 服务器标识
    if (-not [string]::IsNullOrWhiteSpace($ServerIp)) {
        $sip = [System.Net.IPAddress]::Parse($ServerIp).GetAddressBytes()
        $opt.Add([byte]54); $opt.Add([byte]4)
        foreach ($b in $sip) { $opt.Add([byte]$b) }
    }
    # 51 租期 600s
    $opt.Add([byte]51); $opt.Add([byte]4); foreach ($b in ([byte[]](0, 0, 2, 88))) { $opt.Add([byte]$b) }
    # 58 T1=300
    $opt.Add([byte]58); $opt.Add([byte]4); foreach ($b in ([byte[]](0, 0, 1, 44))) { $opt.Add([byte]$b) }
    # 59 T2=525
    $opt.Add([byte]59); $opt.Add([byte]4); foreach ($b in ([byte[]](0, 0, 2, 13))) { $opt.Add([byte]$b) }
    # 1 子网掩码（按前缀逐位构造，避免 PS5.1 下 [uint32]0xFFFFFFFF 的 int32 解析问题）
    $maskBytes = [byte[]]@(0, 0, 0, 0)
    for ($bit = 0; $bit -lt $PrefixLength -and $bit -lt 32; $bit++) {
        $byteIndex = [int][math]::Floor($bit / 8)
        $maskBytes[$byteIndex] = [byte]($maskBytes[$byteIndex] -bor (1 -shl (7 - ($bit % 8))))
    }
    $opt.Add([byte]1); $opt.Add([byte]4)
    foreach ($b in $maskBytes) { $opt.Add([byte]$b) }
    # 3 网关
    if (-not [string]::IsNullOrWhiteSpace($Gateway)) {
        $gw = [System.Net.IPAddress]::Parse($Gateway).GetAddressBytes()
        $opt.Add([byte]3); $opt.Add([byte]4)
        foreach ($b in $gw) { $opt.Add([byte]$b) }
    }
    # 6 DNS
    if (-not [string]::IsNullOrWhiteSpace($DnsServer)) {
        $dns = [System.Net.IPAddress]::Parse($DnsServer).GetAddressBytes()
        $opt.Add([byte]6); $opt.Add([byte]4)
        foreach ($b in $dns) { $opt.Add([byte]$b) }
    }
    # 255 结束
    $opt.Add([byte]255)

    $total = [Math]::Max(300, 240 + $opt.Count)
    $buf = New-Object byte[] $total

    $buf[0] = 2                      # op = BOOTREPLY
    $buf[1] = 1                      # htype = Ethernet
    $buf[2] = 6                      # hlen = 6
    # hops(3)=0；secs(8-9)=0
    $buf[10] = 0x80; $buf[11] = 0x00 # flags = 广播

    # xid 复制
    if ($null -ne $Request -and $Request.ContainsKey('Xid')) {
        $xid = [uint32]$Request['Xid']
        $buf[4] = [byte](($xid -shr 24) -band 0xFF)
        $buf[5] = [byte](($xid -shr 16) -band 0xFF)
        $buf[6] = [byte](($xid -shr 8) -band 0xFF)
        $buf[7] = [byte]($xid -band 0xFF)
    }
    # yiaddr
    if (-not [string]::IsNullOrWhiteSpace($Yiaddr)) {
        $yi = [System.Net.IPAddress]::Parse($Yiaddr).GetAddressBytes()
        for ($k = 0; $k -lt 4; $k++) { $buf[16 + $k] = $yi[$k] }
    }
    # siaddr = ServerIp
    if (-not [string]::IsNullOrWhiteSpace($ServerIp)) {
        $si = [System.Net.IPAddress]::Parse($ServerIp).GetAddressBytes()
        for ($k = 0; $k -lt 4; $k++) { $buf[20 + $k] = $si[$k] }
    }
    # chaddr 复制（字节 28-33）
    if ($null -ne $Request -and -not [string]::IsNullOrWhiteSpace([string]$Request['Chaddr'])) {
        $macHex = ([string]$Request['Chaddr']) -split '[:-]'
        if ($macHex.Count -eq 6) {
            for ($k = 0; $k -lt 6; $k++) { $buf[28 + $k] = [Convert]::ToByte($macHex[$k], 16) }
        }
    }
    # magic cookie
    $buf[236] = 0x63; $buf[237] = 0x82; $buf[238] = 0x53; $buf[239] = 0x63
    # options
    for ($k = 0; $k -lt $opt.Count; $k++) { $buf[240 + $k] = $opt[$k] }

    return , $buf
}

function Get-HdmDhcpReservationMap {
    # 解析固定分配表：MAC（大写冒号）→ IP。
    # 来源：-FilePath（JSON：数组 [{"mac":..,"ip":..}] 或对象 {"MAC":"IP"}）先解析，
    # 再由 -Inline（"MAC=IP"，`-`/`:` 分隔均可）覆盖。
    param(
        [string[]]$Inline = @(),
        [string]$FilePath = ''
    )

    $map = @{}

    if (-not [string]::IsNullOrWhiteSpace($FilePath) -and (Test-Path -LiteralPath $FilePath -PathType Leaf)) {
        $raw = Get-Content -LiteralPath $FilePath -Raw -Encoding UTF8
        if (-not [string]::IsNullOrWhiteSpace($raw)) {
            try {
                $data = $raw | ConvertFrom-Json
                if ($data -is [System.Array]) {
                    foreach ($item in $data) {
                        $m = [string]$item.mac
                        $ip = [string]$item.ip
                        if ((Test-HdmMac $m) -and (Test-HdmIPv4 $ip)) {
                            $map[(ConvertTo-HdmMacCanonical $m)] = $ip
                        }
                    }
                }
                else {
                    foreach ($prop in $data.PSObject.Properties) {
                        $m = $prop.Name
                        $ip = [string]$prop.Value
                        if ((Test-HdmMac $m) -and (Test-HdmIPv4 $ip)) {
                            $map[(ConvertTo-HdmMacCanonical $m)] = $ip
                        }
                    }
                }
            }
            catch { }
        }
    }

    foreach ($entry in $Inline) {
        if ([string]::IsNullOrWhiteSpace($entry)) { continue }
        $parts = $entry -split '=', 2
        if ($parts.Count -ne 2) { continue }
        $m = $parts[0].Trim()
        $ip = $parts[1].Trim()
        if ((Test-HdmMac $m) -and (Test-HdmIPv4 $ip)) {
            $map[(ConvertTo-HdmMacCanonical $m)] = $ip
        }
    }

    return $map
}

function Get-HdmDhcpLeaseIp {
    # 分配策略（§7.6）：保留命中 → 会话内同 MAC 复用 → 池顺序跳过已占用/服务器地址 → 无可用返回 ''。
    param(
        [hashtable]$Map = @{},
        [string[]]$PoolSequence = @(),
        [string]$Mac = '',
        [hashtable]$SessionLeases = @{},
        [string[]]$Occupied = @(),
        [string]$ServerIp = ''
    )

    $canon = $Mac
    if (Test-HdmMac $Mac) { $canon = ConvertTo-HdmMacCanonical $Mac }

    if ($null -ne $Map -and $Map.ContainsKey($canon)) {
        $ip = [string]$Map[$canon]
        if (-not [string]::IsNullOrWhiteSpace($ip)) { return $ip }
    }

    if ($null -ne $SessionLeases -and $SessionLeases.ContainsKey($canon)) {
        $ip = [string]$SessionLeases[$canon]
        if (-not [string]::IsNullOrWhiteSpace($ip)) { return $ip }
    }

    foreach ($cand in $PoolSequence) {
        if ([string]::IsNullOrWhiteSpace($cand)) { continue }
        if ($Occupied -contains $cand) { continue }
        if (-not [string]::IsNullOrWhiteSpace($ServerIp) -and $cand -eq $ServerIp) { continue }
        return $cand
    }

    return ''
}

function ConvertFrom-HdmIPv4UInt32 {
    # 纯函数：[uint32] → 点分十进制 IPv4 字符串。
    param([uint32]$Value)
    return '{0}.{1}.{2}.{3}' -f [int](($Value -shr 24) -band 0xFF), [int](($Value -shr 16) -band 0xFF), [int](($Value -shr 8) -band 0xFF), [int]($Value -band 0xFF)
}

function Get-HdmDhcpNextFreeAddress {
    # 纯函数：在子网 [网络地址+1 .. StartIp] 内向下逐地址查找首个「空闲候选」。
    # 候选须跳过：网络地址、广播地址、地址池内地址（PoolStart..PoolEnd）、Occupied 列表中的地址。
    # 返回候选 IP 字符串；用尽（无可用）返回 ''。StartIp 无效或超出子网广播地址时按边界收敛。
    param(
        [string]$StartIp = '',
        [string]$PoolStart = '',
        [string]$PoolEnd = '',
        [int]$PrefixLength = 24,
        [string[]]$Occupied = @()
    )

    if (-not (Test-HdmIPv4 $StartIp)) { return '' }
    if (-not (Test-HdmIPv4 $PoolStart) -or -not (Test-HdmIPv4 $PoolEnd)) { return '' }
    if ($PrefixLength -lt 1 -or $PrefixLength -gt 32) { return '' }

    $maskU = [uint32]((4294967295L -shl (32 - $PrefixLength)) -band 4294967295L)
    $startU = [uint32](ConvertTo-HdmIPv4UInt32 $PoolStart)
    $endU = [uint32](ConvertTo-HdmIPv4UInt32 $PoolEnd)
    $netU = [uint32]($startU -band $maskU)
    $wildcard = [uint32]([long]4294967295L -bxor [long]$maskU)
    $broadcastU = [uint32]($netU -bor $wildcard)

    $cand = [uint32](ConvertTo-HdmIPv4UInt32 $StartIp)
    if ($cand -gt $broadcastU) { $cand = $broadcastU }

    while ($cand -gt $netU) {
        if ($cand -ne $broadcastU) {
            $candIp = ConvertFrom-HdmIPv4UInt32 $cand
            if (-not ($cand -ge $startU -and $cand -le $endU) -and -not ($Occupied -contains $candIp)) {
                return $candIp
            }
        }
        $cand = [uint32]($cand - 1)
    }

    return ''
}

function Select-HdmDhcpServerAddress {
    # 选定服务器地址（§7.3 3a/3b/3c），纯函数。
    # 3a：既有地址中「同网段且池外」的 → 直接复用（AddedIp=$false）。
    # 3b：否则从广播地址之下一地址起、向下扫完整段（跳过网络/广播/池内/Occupied）取首个空闲
    #     → AddedIp=$true。
    # 3c：整段用尽仍无 → ServerIp=''、AddedIp=$false。
    # -Explicit 显式指定（合法 IPv4）时直接采用，不再加 IP。
    param(
        [string[]]$ExistingIps = @(),
        [string]$PoolStart = '',
        [string]$PoolEnd = '',
        [int]$PrefixLength = 24,
        [string[]]$Occupied = @(),
        [string]$Explicit = ''
    )

    $result = @{ ServerIp = ''; AddedIp = $false }

    if (-not [string]::IsNullOrWhiteSpace($Explicit) -and (Test-HdmIPv4 $Explicit)) {
        $result.ServerIp = $Explicit
        return $result
    }

    if (-not (Test-HdmIPv4 $PoolStart) -or -not (Test-HdmIPv4 $PoolEnd)) { return $result }

    $maskU = [uint32]((4294967295L -shl (32 - $PrefixLength)) -band 4294967295L)
    $startU = [uint32](ConvertTo-HdmIPv4UInt32 $PoolStart)
    $endU = [uint32](ConvertTo-HdmIPv4UInt32 $PoolEnd)
    $netU = [uint32]($startU -band $maskU)

    # 3a：既有地址同网段且池外
    foreach ($ip in @($ExistingIps)) {
        if (-not (Test-HdmIPv4 $ip)) { continue }
        $u = [uint32](ConvertTo-HdmIPv4UInt32 $ip)
        if ([uint32]($u -band $maskU) -ne $netU) { continue }
        if ($u -ge $startU -and $u -le $endU) { continue }
        $result.ServerIp = $ip
        return $result
    }

    # 3b：从广播地址之下一地址起向下扫整段（由 helper 判定空闲候选）
    $wildcard = [uint32]([long]4294967295L -bxor [long]$maskU)
    $broadcastU = [uint32]($netU -bor $wildcard)
    $startIp = ConvertFrom-HdmIPv4UInt32 ([uint32]($broadcastU - 1))

    $free = Get-HdmDhcpNextFreeAddress -StartIp $startIp -PoolStart $PoolStart -PoolEnd $PoolEnd -PrefixLength $PrefixLength -Occupied $Occupied
    if (-not [string]::IsNullOrEmpty($free)) {
        $result.ServerIp = $free
        $result.AddedIp = $true
    }

    return $result
}

function Add-HdmDhcpTempIp {
    # 添加临时 IP（New-NetIPAddress），返回「实际加入的 IP」；失败返回 ''。
    # 首选 $ServerIp；被系统拒绝（如地址冲突）时用 helper 换下一个空闲候选（跳过池内/Occupied），
    # 最多尝试 5 次。候选由 helper 保证不落在地址池内、不在 Occupied 中。
    param(
        [int]$InterfaceIndex = 0,
        [string]$ServerIp = '',
        [int]$PrefixLength = 24,
        [string]$PoolStart = '',
        [string]$PoolEnd = '',
        [string[]]$Occupied = @()
    )

    if ($InterfaceIndex -lt 1 -or -not (Test-HdmIPv4 $ServerIp)) { return '' }

    $candidate = $ServerIp
    $tries = 0
    while ($tries -lt 5 -and -not [string]::IsNullOrEmpty($candidate)) {
        $tries++
        try {
            New-NetIPAddress -InterfaceIndex $InterfaceIndex -IPAddress $candidate -PrefixLength $PrefixLength -ErrorAction Stop | Out-Null
            return $candidate
        } catch {
            $nextStart = ConvertFrom-HdmIPv4UInt32 ([uint32](([uint32](ConvertTo-HdmIPv4UInt32 $candidate)) - 1))
            $candidate = Get-HdmDhcpNextFreeAddress -StartIp $nextStart -PoolStart $PoolStart -PoolEnd $PoolEnd -PrefixLength $PrefixLength -Occupied $Occupied
        }
    }

    return ''
}

function Remove-HdmDhcpTempIp {
    # 幂等删除临时 IP：不存在 = 成功（跳过）；存在则 -ErrorAction Stop 删除，真实失败向上抛出。
    param([string]$ServerIp)

    if ([string]::IsNullOrWhiteSpace($ServerIp) -or -not (Test-HdmIPv4 $ServerIp)) { return }

    $existing = Get-NetIPAddress -IPAddress $ServerIp -ErrorAction SilentlyContinue
    if ($null -ne $existing) {
        Remove-NetIPAddress -IPAddress $ServerIp -Confirm:$false -ErrorAction Stop
    }
}

function Test-HdmDhcpFirewallEnabled {
    # 是否存在已启用的防火墙配置文件（§7.3 步骤 7）。
    try {
        $on = @(Get-NetFirewallProfile -Enabled True -ErrorAction Stop)
        return ($on.Count -gt 0)
    } catch {
        return $false
    }
}

function Add-HdmDhcpFirewall {
    # 添加临时入站规则（UDP 67，绑定当前 powershell.exe，Profile=Any），返回规则名。
    # 注：参数不能命名为 $Pid（与 PS 只读自动变量 $PID 冲突），故用 $ProcessId。
    param([int]$ProcessId)

    $ruleName = 'H3C-DHCP-Discovery-{0}' -f $ProcessId
    $program = Join-Path $PSHOME 'powershell.exe'
    New-NetFirewallRule -DisplayName $ruleName -Direction Inbound -Protocol UDP -LocalPort 67 `
        -Program $program -Profile Any -Action Allow -ErrorAction Stop | Out-Null
    return $ruleName
}

function Remove-HdmDhcpFirewall {
    # 幂等删除防火墙规则：不存在 = 成功（跳过）；存在则 -ErrorAction Stop 删除，真实失败向上抛出。
    param([string]$RuleName)

    if ([string]::IsNullOrWhiteSpace($RuleName)) { return }

    $existing = Get-NetFirewallRule -DisplayName $RuleName -ErrorAction SilentlyContinue
    if ($null -ne $existing) {
        Remove-NetFirewallRule -DisplayName $RuleName -ErrorAction Stop
    }
}

function Clear-HdmDhcpResidualState {
    # 启动时清理残留（§7.4）：扫 %TEMP%\hdm-dhcp-discovery\*.json，记录进程已不存在则按记录还原；
    # 清理失败只告警、不阻断。进程仍在（记录 pid 存在）则跳过，不动活动会话。
    $tempDir = Join-Path $env:TEMP 'hdm-dhcp-discovery'
    if (-not (Test-Path -LiteralPath $tempDir -PathType Container)) { return }

    $files = @(Get-ChildItem -LiteralPath $tempDir -Filter '*.json' -File -ErrorAction SilentlyContinue)
    foreach ($f in $files) {
        $state = $null
        try {
            $raw = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8
            if (-not [string]::IsNullOrWhiteSpace($raw)) { $state = $raw | ConvertFrom-Json }
        } catch {
            $state = $null
        }

        if ($null -eq $state) {
            Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue
            continue
        }

        $statePid = 0
        try { $statePid = [int]$state.pid } catch { $statePid = 0 }
        if ($statePid -gt 0 -and $null -ne (Get-Process -Id $statePid -ErrorAction SilentlyContinue)) {
            continue
        }

        try {
            Remove-HdmDhcpFirewall -RuleName ([string]$state.firewallRule)
            Remove-HdmDhcpTempIp -ServerIp ([string]$state.addedIp)
            Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue
        } catch {
            Write-Warning ("清理残留 DHCP 临时配置失败（{0}）：{1}" -f $f.Name, $_.Exception.Message)
        }
    }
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
    # 状态文件落盘：写入 <StatePath>（UTF-8 无 BOM），并复制一份到
    # %TEMP%\hdm-dhcp-discovery\<pid>.json 作为异常残留自清理入口（§7.4）。
    param([string]$StatePath, $State)
    $jsonText = $State | ConvertTo-Json -Depth 6
    $dir = Split-Path -Parent $StatePath
    if (-not [string]::IsNullOrWhiteSpace($dir) -and -not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    [System.IO.File]::WriteAllText($StatePath, $jsonText, (New-Object System.Text.UTF8Encoding($false)))

    try {
        $tempDir = Join-Path $env:TEMP 'hdm-dhcp-discovery'
        if (-not (Test-Path -LiteralPath $tempDir -PathType Container)) {
            New-Item -ItemType Directory -Path $tempDir -Force | Out-Null
        }
        $tempPath = Join-Path $tempDir ('{0}.json' -f $PID)
        [System.IO.File]::WriteAllText($tempPath, $jsonText, (New-Object System.Text.UTF8Encoding($false)))
    } catch {
        Write-Warning ("写残留状态副本失败：{0}" -f $_.Exception.Message)
    }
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
    # 幂等清理：读 state → 删临时防火墙规则 → 删临时 IP → 删 state 文件（与 %TEMP% 副本）。
    # 目标（IP/规则）不存在时也视为成功（不报错）；真实删除失败向上抛出（主流程 exit 2，state 保留）。
    param([string]$StatePath)

    $state = Read-HdmDhcpState -StatePath $StatePath
    if ($null -eq $state) {
        Remove-HdmDhcpState -StatePath $StatePath
        return
    }

    Remove-HdmDhcpFirewall -RuleName ([string]$state.firewallRule)
    Remove-HdmDhcpTempIp -ServerIp ([string]$state.addedIp)

    Remove-HdmDhcpState -StatePath $StatePath

    # 同步删除 %TEMP% 残留副本
    $statePid = 0
    try { $statePid = [int]$state.pid } catch { $statePid = 0 }
    if ($statePid -gt 0) {
        $tempFile = Join-Path (Join-Path $env:TEMP 'hdm-dhcp-discovery') ('{0}.json' -f $statePid)
        if (Test-Path -LiteralPath $tempFile -PathType Leaf) {
            Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue
        }
    }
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
