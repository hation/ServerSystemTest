# tests/test-dhcp-discovery.ps1
# DHCP 发现脚本——参数校验 / -DryRun / -Action Cleanup / 编解码与分配 / 服务器地址选择 / 回环 DORA 的真实断言。
# 测试通过真实调用子进程（powershell -File）并断言退出码与 stdout，不做空断言。
. "$PSScriptRoot\test-helpers.ps1"

$script = Join-Path $PSScriptRoot '..\scripts\discovery\Invoke-HdmDhcpDiscovery.ps1'

# 用真实子进程执行脚本，返回其退出码（Start-Process -Wait -PassThru 在 PS 5.1 下可靠给出 ExitCode）
function Invoke-Discovery {
    param([string[]]$CliArgs)
    $all = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script) + $CliArgs
    $p = Start-Process powershell -ArgumentList $all -PassThru -Wait -NoNewWindow
    return $p.ExitCode
}

# 构造标准 DISCOVER 报文（BOOTP 头 236B + magic cookie + options：53=1、60、12；见 Spec §7.6），
# 供回环 DORA 用例使用（uint xid + chaddr）。
function New-TestDiscoverPacket {
    param([string]$Mac = '00:11:22:33:44:55', [uint32]$Xid = 0x11223344)
    $buf = New-Object byte[] 300
    $buf[0] = 1; $buf[1] = 1; $buf[2] = 6   # op=BOOTREQUEST / htype=Ethernet / hlen=6
    $buf[4] = [byte](($Xid -shr 24) -band 0xFF)
    $buf[5] = [byte](($Xid -shr 16) -band 0xFF)
    $buf[6] = [byte](($Xid -shr 8) -band 0xFF)
    $buf[7] = [byte]($Xid -band 0xFF)
    $macParts = $Mac -split '[:-]'
    for ($i = 0; $i -lt 6; $i++) { $buf[28 + $i] = [Convert]::ToByte($macParts[$i], 16) }
    $buf[236] = 0x63; $buf[237] = 0x82; $buf[238] = 0x53; $buf[239] = 0x63
    # 53=1(DISCOVER)、60="H3C"、12="HDM1"、255
    $opts = [byte[]]@(53, 1, 1, 60, 4, 0x48, 0x33, 0x43, 0x00, 12, 4, 0x48, 0x44, 0x4D, 0x31, 255)
    for ($i = 0; $i -lt $opts.Length; $i++) { $buf[240 + $i] = $opts[$i] }
    return , $buf
}

$tmp = Join-Path $env:TEMP ('hdmdhcp-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null

try {
    # 参数校验失败统一 exit 2
    Assert-Equal (Invoke-Discovery -CliArgs @('-InterfaceIndex', '1', '-PoolStart', '10.0.0.250', '-PoolEnd', '10.0.0.10', '-Json')) 2 '池起>止'
    Assert-Equal (Invoke-Discovery -CliArgs @('-InterfaceIndex', '1', '-PrefixLength', '40', '-Json')) 2 '前缀越界'
    Assert-Equal (Invoke-Discovery -CliArgs @('-InterfaceIndex', '1', '-OutDir', 'relative', '-Json')) 2 'OutDir 相对'
    Assert-Equal (Invoke-Discovery -CliArgs @('-Action', 'Cleanup', '-Json')) 2 'Cleanup 缺 StatePath'
    Assert-Equal (Invoke-Discovery -CliArgs @('-Action', 'Cleanup', '-StatePath', 'x.json', '-Json')) 2 'Cleanup 相对路径'

    # Cleanup 幂等：state 指向不存在的 IP/规则名时仍应成功 exit 0
    $stateFile = Join-Path $tmp 'dhcp-state.json'
    $stateJson = '{"interfaceIndex":1,"addedIp":"203.0.113.254","firewallRule":"H3C-DHCP-Discovery-999999"}'
    [System.IO.File]::WriteAllText($stateFile, $stateJson, (New-Object System.Text.UTF8Encoding($false)))
    Assert-Equal (Invoke-Discovery -CliArgs @('-Action', 'Cleanup', '-StatePath', $stateFile, '-Json')) 0 'Cleanup 幂等（不存在的 IP/规则）'

    # 真实删除失败 → exit 2（用存在但不可删除的回环地址 127.0.0.1 触发真实失败）
    $lo = Get-NetIPAddress -IPAddress '127.0.0.1' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $lo) {
        $failState = Join-Path $tmp 'dhcp-state-fail.json'
        $failJson = '{"interfaceIndex":' + $lo.InterfaceIndex + ',"addedIp":"127.0.0.1","firewallRule":""}'
        [System.IO.File]::WriteAllText($failState, $failJson, (New-Object System.Text.UTF8Encoding($false)))
        Assert-Equal (Invoke-Discovery -CliArgs @('-Action', 'Cleanup', '-StatePath', $failState, '-Json')) 2 'Cleanup 真实删除失败 → exit 2'
        Assert-Equal (Test-Path -LiteralPath $failState) $true 'Cleanup 失败时 state 保留'
    } else {
        Write-Output 'WARN: 未探测到 127.0.0.1，跳过「真实删除失败」用例'
    }

    # DryRun 合法 → exit 0 且 stdout 含 mode=dhcp 计划
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $script -InterfaceIndex 1 -PoolStart 10.0.0.10 -PoolEnd 10.0.0.250 -PrefixLength 24 -DryRun -Json
    Assert-Equal $LASTEXITCODE 0 'DryRun 退出码'
    Assert-Equal (($out | Out-String) -match '"mode"\s*:\s*"dhcp"') $true 'DryRun 含 mode=dhcp'

    # ---- Task 4：DHCP 报文编解码与地址分配（纯函数，dot-source 加载）----
    # lib-only 守卫：只加载函数、不执行主流程。
    $env:HDM_DHCP_LIB_ONLY = '1'; . $script; Remove-Item Env:HDM_DHCP_LIB_ONLY
    # 前置断言：Task 4 纯函数必须已随 lib-only 加载（否则后续用例会因 PS5.1 try/finally 语义被静默跳过）。
    foreach ($fn in @('Read-HdmDhcpPacket', 'New-HdmDhcpReply', 'Get-HdmDhcpReservationMap', 'Get-HdmDhcpLeaseIp', 'Expand-HdmCsvList')) {
        Assert-Equal ([bool](Get-Command $fn -ErrorAction SilentlyContinue)) $true ("lib-only 未加载函数: {0}" -f $fn)
    }

    # 固定 DISCOVER 样本（标准 BOOTP 头 236B + magic cookie(236) + options + 0xFF；见 Spec §7.6）
    # 布局：op/htype/hlen/hops(0-3) xid(4-7) secs/flags(8-11) ciaddr(12-15)
    #       yiaddr(16-19) siaddr(20-23) giaddr(24-27) chaddr(28-43) sname(44-107) file(108-235)
    $discover = [byte[]]@(
        1, 1, 6, 0, 0x11, 0x22, 0x33, 0x44, 0, 0, 0, 0, 0, 0, 0, 0,   # op/htype/hlen/hops + xid + secs/flags + ciaddr
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,                            # yiaddr + siaddr + giaddr
        0x7C, 0x6A, 0xD7, 0xE3, 0x6C, 0xA4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,   # chaddr(16)
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,                # sname(64)+file(128) = 192 字节
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0x63, 0x82, 0x53, 0x63,                                        # magic cookie
        53, 1, 1, 60, 4, 0x48, 0x33, 0x43, 0x00, 12, 4, 0x48, 0x44, 0x4D, 0x31, 50, 4, 10, 0, 0, 12, 54, 4, 10, 0, 0, 254, 255)
    $p = Read-HdmDhcpPacket $discover
    Assert-Equal $p.MessageType 1 'DISCOVER 53'
    Assert-Equal $p.Chaddr '7C:6A:D7:E3:6C:A4' 'chaddr'
    Assert-Equal $p.Hostname 'HDM1' 'option12'
    Assert-Equal $p.RequestedIp '10.0.0.12' 'option50'

    # 构造 OFFER → 校验字节
    $offer = New-HdmDhcpReply -Request $p -Yiaddr '10.0.0.12' -MessageType 2 -ServerIp '10.0.0.254' -PrefixLength 24
    Assert-Equal ($offer.Length -ge 300) $true '长度>=300'
    Assert-Equal (($offer[236] -eq 0x63) -and ($offer[237] -eq 0x82)) $true 'magic cookie'
    # 加固：校验 option 1 子网掩码 = 255.255.255.0（防止掩码构造回归）
    Assert-Equal (($offer -join ',') -match '(^|,)1,4,255,255,255,0(,|$)') $true '子网掩码 255.255.255.0'
    $rt = Read-HdmDhcpPacket $offer
    Assert-Equal $rt.MessageType 2 'OFFER 53'
    Assert-Equal $rt.Chaddr '7C:6A:D7:E3:6C:A4' 'OFFER chaddr 回填'

    # 分配：保留优先 / 同 MAC 复用 / 占用跳过 / 池耗尽
    $pool = @('10.0.0.10', '10.0.0.11', '10.0.0.12')
    $map = @{ '7C:6A:D7:E3:6C:A4' = '10.0.0.11' }
    Assert-Equal (Get-HdmDhcpLeaseIp -Map $map -PoolSequence $pool -Mac '7C:6A:D7:E3:6C:A4' -SessionLeases @{} -Occupied @() -ServerIp '10.0.0.254') '10.0.0.11' '保留命中'
    Assert-Equal (Get-HdmDhcpLeaseIp -Map @{} -PoolSequence $pool -Mac 'AA:AA:AA:AA:AA:01' -SessionLeases @{} -Occupied @('10.0.0.10') -ServerIp '10.0.0.254') '10.0.0.11' '占用跳过'
    Assert-Equal (Get-HdmDhcpLeaseIp -Map @{} -PoolSequence $pool -Mac 'AA:AA:AA:AA:AA:01' -SessionLeases @{ 'AA:AA:AA:AA:AA:01' = '10.0.0.12' } -Occupied @() -ServerIp '10.0.0.254') '10.0.0.12' '同 MAC 复用'
    Assert-Equal (Get-HdmDhcpLeaseIp -Map @{} -PoolSequence @('10.0.0.10') -Mac 'BB:BB:BB:BB:BB:02' -SessionLeases @{} -Occupied @('10.0.0.10') -ServerIp '10.0.0.254') '' '池耗尽返回空'

    # ---- Task 7 契约：-ReservationsFile 同时支持对象包裹 { "reservations": [...] } 与裸数组 ----
    # (a) GUI 存储的对象包裹格式：校验通过且生效保留条数=1
    $resWrapFile = Join-Path $tmp 'dhcp-reservations-wrap.json'
    $resWrapJson = '{"reservations":[{"mac":"7C:6A:D7:E3:6C:A4","ip":"10.0.0.11"}]}'
    [System.IO.File]::WriteAllText($resWrapFile, $resWrapJson, (New-Object System.Text.UTF8Encoding($false)))
    Assert-Equal (Test-HdmDhcpParams -Action Discover -InterfaceIndex 1 -PoolStart '10.0.0.10' -PoolEnd '10.0.0.250' -PrefixLength 24 -ReservationsFile $resWrapFile) $true '对象包裹 -ReservationsFile 校验通过'
    Assert-Equal $script:HdmDhcpReservationCount 1 '对象包裹生效保留条数=1'

    # (b) 对象包裹内的非法 MAC → 校验失败（Write-Error 走 error 流，此处静默）
    $resBadFile = Join-Path $tmp 'dhcp-reservations-bad.json'
    $resBadJson = '{"reservations":[{"mac":"ZZ:ZZ:ZZ:ZZ:ZZ:ZZ","ip":"10.0.0.11"}]}'
    [System.IO.File]::WriteAllText($resBadFile, $resBadJson, (New-Object System.Text.UTF8Encoding($false)))
    Assert-Equal (Test-HdmDhcpParams -Action Discover -InterfaceIndex 1 -PoolStart '10.0.0.10' -PoolEnd '10.0.0.250' -PrefixLength 24 -ReservationsFile $resBadFile 2>$null) $false '对象包裹非法 MAC → 校验失败'

    # ---- Task 7 Fix-2：多值参数「单 token 逗号分隔」契约 ----
    # 展开纯函数：拆分 / Trim / 去空；空输入返回空数组（不是 $null）
    Assert-Equal ((Expand-HdmCsvList -Values @('a,b', ' c ', '')) -join ',') 'a,b,c' 'Expand-HdmCsvList 拆分/Trim/去空'
    Assert-Equal ((Expand-HdmCsvList -Values @()) -join ',') '' 'Expand-HdmCsvList 空输入返回空数组'
    # -Reservations 单 token 内含逗号 → 展开为 2 条生效保留
    Assert-Equal (Test-HdmDhcpParams -Action Discover -InterfaceIndex 1 -PoolStart '10.0.0.10' -PoolEnd '10.0.0.250' -PrefixLength 24 -Reservations @('7C:6A:D7:E3:6C:A4=10.0.0.11,AA:BB:CC:DD:EE:01=10.0.0.12')) $true '单 token 逗号 -Reservations 校验通过'
    Assert-Equal $script:HdmDhcpReservationCount 2 '单 token 逗号 -Reservations 生效条数=2'
    # 保留表读取：对象包裹（-FilePath）命中 1 条；-Inline 单 token 逗号命中 2 条
    $resMapWrapFile = Join-Path $tmp 'dhcp-resmap-wrap.json'
    $resMapWrapJson = '{"reservations":[{"mac":"7C:6A:D7:E3:6C:A4","ip":"10.0.0.11"}]}'
    [System.IO.File]::WriteAllText($resMapWrapFile, $resMapWrapJson, (New-Object System.Text.UTF8Encoding($false)))
    Assert-Equal (Get-HdmDhcpReservationMap -FilePath $resMapWrapFile).Count 1 'ReservationMap 对象包裹命中 1 条'
    Assert-Equal (Get-HdmDhcpReservationMap -Inline @('7C:6A:D7:E3:6C:A4=10.0.0.11,AA:BB:CC:DD:EE:01=10.0.0.12')).Count 2 'ReservationMap -Inline 单 token 逗号命中 2 条'

    # ---- Task 5：服务器地址选择（§7.3 3a/3b/3c，纯函数）----
    $env:HDM_DHCP_LIB_ONLY = '1'; . $script; Remove-Item Env:HDM_DHCP_LIB_ONLY
    # 前置断言：Task 5 函数必须已随 lib-only 加载（否则后续用例会因 PS5.1 try/finally 语义被静默跳过）。
    foreach ($fn in @('Select-HdmDhcpServerAddress', 'Get-HdmDhcpNextFreeAddress', 'Add-HdmDhcpTempIp', 'Remove-HdmDhcpTempIp',
            'Test-HdmDhcpFirewallEnabled', 'Add-HdmDhcpFirewall', 'Remove-HdmDhcpFirewall', 'Clear-HdmDhcpResidualState')) {
        Assert-Equal ([bool](Get-Command $fn -ErrorAction SilentlyContinue)) $true ("lib-only 未加载函数: {0}" -f $fn)
    }
    # 3a：已有同网段且池外 → 直接用，不加 IP
    $s = Select-HdmDhcpServerAddress -ExistingIps @('10.0.0.5', '192.168.9.9') -PoolStart '10.0.0.10' -PoolEnd '10.0.0.250' -PrefixLength 24 -Occupied @() -Explicit ''
    Assert-Equal $s.ServerIp '10.0.0.5' '3a 复用池外地址'
    Assert-Equal $s.AddedIp $false '3a 不加 IP'
    # 3b：池内地址不可用 → 从 .254 向下挑
    $s2 = Select-HdmDhcpServerAddress -ExistingIps @('10.0.0.12') -PoolStart '10.0.0.10' -PoolEnd '10.0.0.250' -PrefixLength 24 -Occupied @('10.0.0.254') -Explicit ''
    Assert-Equal $s2.ServerIp '10.0.0.253' '3b 向下顺延'
    Assert-Equal $s2.AddedIp $true '3b 需加 IP'
    # 3b 扫整段：连续占用/池内跨过 5 个以上，仍应继续向下找到低位空闲地址（.9），不再受“最多 5 次”限制
    $s4 = Select-HdmDhcpServerAddress -ExistingIps @() -PoolStart '10.0.0.10' -PoolEnd '10.0.0.250' -PrefixLength 24 -Occupied @('10.0.0.254', '10.0.0.253', '10.0.0.252', '10.0.0.251') -Explicit ''
    Assert-Equal $s4.ServerIp '10.0.0.9' '3b 扫整段落到低位空闲地址'
    Assert-Equal $s4.AddedIp $true '3b 扫整段需加 IP'
    # 3c：整段无可用（池占满段内除网络/广播外的全部地址）→ ServerIp 为空
    $s3 = Select-HdmDhcpServerAddress -ExistingIps @() -PoolStart '10.0.0.1' -PoolEnd '10.0.0.254' -PrefixLength 24 -Occupied @() -Explicit ''
    Assert-Equal $s3.ServerIp '' '3c 整段无可用'
    Assert-Equal $s3.AddedIp $false '3c 不加 IP'

    # Get-HdmDhcpNextFreeAddress 纯函数单测（不依赖管理员权限）
    Assert-Equal (Get-HdmDhcpNextFreeAddress -StartIp '10.0.0.254' -PoolStart '10.0.0.10' -PoolEnd '10.0.0.250' -PrefixLength 24 -Occupied @()) '10.0.0.254' 'helper 首选空闲'
    Assert-Equal (Get-HdmDhcpNextFreeAddress -StartIp '10.0.0.254' -PoolStart '10.0.0.10' -PoolEnd '10.0.0.250' -PrefixLength 24 -Occupied @('10.0.0.254')) '10.0.0.253' 'helper 跳过 Occupied'
    Assert-Equal (Get-HdmDhcpNextFreeAddress -StartIp '10.0.0.11' -PoolStart '10.0.0.10' -PoolEnd '10.0.0.250' -PrefixLength 24 -Occupied @()) '10.0.0.9' 'helper 整段向下跳过池内落到低位'
    Assert-Equal (Get-HdmDhcpNextFreeAddress -StartIp '10.0.0.255' -PoolStart '10.0.0.1' -PoolEnd '10.0.0.1' -PrefixLength 24 -Occupied @()) '10.0.0.254' 'helper 跳过广播地址'
    Assert-Equal (Get-HdmDhcpNextFreeAddress -StartIp '10.0.0.254' -PoolStart '10.0.0.1' -PoolEnd '10.0.0.254' -PrefixLength 24 -Occupied @()) '' 'helper 用尽返回空'
    Assert-Equal (Get-HdmDhcpNextFreeAddress -StartIp '10.0.0.0' -PoolStart '10.0.0.10' -PoolEnd '10.0.0.250' -PrefixLength 24 -Occupied @()) '' 'helper 起点为网络地址返回空'

    # Add-HdmDhcpTempIp：无效输入直接返回空（不触发网络命令，无需管理员）
    Assert-Equal (Add-HdmDhcpTempIp -InterfaceIndex 0 -ServerIp '10.0.0.5') '' 'Add 无效接口返回空'
    Assert-Equal (Add-HdmDhcpTempIp -InterfaceIndex 1 -ServerIp 'not-an-ip') '' 'Add 无效 IP 返回空'

    # 子进程：Cleanup 幂等（无 interfaceIndex，state 指向不存在的 IP/规则名）→ exit 0
    $idemState = Join-Path $tmp 'dhcp-state-idem.json'
    $idemJson = '{"serverIp":"203.0.113.77","addedIp":"203.0.113.77","firewallRule":"H3C-DHCP-Discovery-888888","pid":999999}'
    [System.IO.File]::WriteAllText($idemState, $idemJson, (New-Object System.Text.UTF8Encoding($false)))
    Assert-Equal (Invoke-Discovery -CliArgs @('-Action', 'Cleanup', '-StatePath', $idemState, '-Json')) 0 'Cleanup 幂等（无 interfaceIndex + 不存在 IP/规则）'

    # ---- Task 6：回环 DORA + 进度 + 停止（-SkipNetworkChange，不做真实网络变更）----
    $out = Join-Path $env:TEMP ('hdmdhcp-out-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $out -Force | Out-Null
    $proc = Start-Process powershell -PassThru -NoNewWindow -ArgumentList @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script,
        '-InterfaceIndex', '1', '-ServerIp', '10.0.0.254', '-PoolStart', '10.0.0.10', '-PoolEnd', '10.0.0.250',
        '-ClientKeywords', 'H3C,HPE',
        '-ListenPort', '1067', '-SkipNetworkChange', '-TimeoutSec', '30', '-Json', '-OutDir', $out)
    $progressPath = Join-Path $out 'progress.json'
    # 等待监听就绪（progress.json 落盘）
    $deadline = (Get-Date).AddSeconds(25)
    while (-not (Test-Path -LiteralPath $progressPath) -and (Get-Date) -lt $deadline -and -not $proc.HasExited) {
        Start-Sleep -Milliseconds 200
    }
    Assert-Equal (Test-Path -LiteralPath $progressPath) $true 'progress.json 存在'
    $progress = Get-Content -LiteralPath $progressPath -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $progress.phase 'listen' 'progress.phase=listen'

    $cli = New-Object System.Net.Sockets.UdpClient
    $cli.EnableBroadcast = $true
    $cli.Client.ReceiveTimeout = 5000
    $offerInfo = $null
    for ($attempt = 0; $attempt -lt 3 -and $null -eq $offerInfo; $attempt++) {
        $discover = New-TestDiscoverPacket -Mac '00:11:22:33:44:55'
        [void]$cli.Send($discover, $discover.Length, '127.0.0.1', 1067)
        $ep = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)
        try {
            $offer = $cli.Receive([ref]$ep)
            $offerInfo = Read-HdmDhcpPacket $offer
            if ($offerInfo.MessageType -ne 2) { $offerInfo = $null }
        } catch {
            $offerInfo = $null
        }
    }
    Assert-Equal $offerInfo.MessageType 2 '收到 OFFER'

    # 停止：写 stop.flag → 脚本优雅退出并还原
    Set-Content -Path (Join-Path $out 'stop.flag') -Value 'stop'
    $proc.WaitForExit(15000) | Out-Null
    $result = Get-Content -LiteralPath (Join-Path $out 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $result.mode 'dhcp' 'result mode'
    Assert-Equal $result.network.restored $true 'restored=true'
    $cli.Close()
    Remove-Item -Recurse -Force $out -ErrorAction SilentlyContinue
}
finally {
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}

Write-Output 'test-dhcp-discovery: OK'
