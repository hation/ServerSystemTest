# tests/test-http-layer.ps1
# Task 1 测试：公共库 HTTP 层 + Mock 服务器
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-http-layer.ps1
# 全部用例按 transport 参数化：curl（curl.exe，T3.4 起降为显式回退项）与 http（进程内 .NET HttpClient，
# T3.4 起的默认实现）各跑一遍，
# 同一套断言必须对两种实现给出同样的结果（对等性）。
# 可选用例：设置 H3C_TEST_SLOW=1 才跑 30s 超时用例（否则跳过，避免每次 run-all 多花 60s+）。

$ErrorActionPreference = 'Stop'
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $script:testRoot) 'scripts\H3C-Redfish-Lib.ps1')

# 测试隔离：本文件只验证 HTTP 层与认证模式判定，关闭会话缓存，
# 避免同进程早先用例写入的有效 Token 被后续用例（如“错误密码必须失败”）复用而失去确定性。
$env:H3C_NO_SESSION_CACHE = '1'

# timing 埋点用例需要确定性的日志：强制开启，并指向本进程独立的临时文件，
# 避免与 %LOCALAPPDATA% 里的历史日志混在一起（计数会不可控）。
$env:H3C_TIMING = '1'
if ([string]::IsNullOrWhiteSpace($env:H3C_TIMING_LOG)) {
    $env:H3C_TIMING_LOG = Join-Path $env:TEMP ('h3c-timing-test-' + [guid]::NewGuid().ToString('N') + '.log')
}

# 脚本级：用例函数内可见（函数作用域取不到脚本的普通局部变量）
$script:MockBase = Get-TestMockBase
# 跨 transport 对等性断言用：记录每种 transport 观察到的值（本文件先跑 curl 再跑 http）
$script:EtagsSeenByTransport = @{}
$script:ConnectFailByTransport = @{}

# ==== 进程内 GET 去重（memo）用例的计数 helper ====
# Mock 日志契约：每个请求一行 "METHOD PATH STATUS"（见 Mock-Redfish-Server.ps1）
function Get-MockLogLineCount {
    param([string]$Line)
    if ([string]::IsNullOrWhiteSpace($script:MockLogFile)) { throw 'MockLogFile 未初始化' }
    if (-not (Test-Path -LiteralPath $script:MockLogFile)) { return 0 }
    return @(Get-Content -LiteralPath $script:MockLogFile -Encoding UTF8 | Where-Object { $_ -eq $Line }).Count
}

# timing.log 契约：yyyy-MM-dd HH:mm:ss.fff|<step>|<耗时>ms[|<k>=<v> ...]，step 固定在第 2 段
function Get-TimingStepCount {
    param([string]$Path, [string]$Step)
    if (-not (Test-Path -LiteralPath $Path)) { return 0 }
    return @(Get-Content -LiteralPath $Path -Encoding UTF8 | Where-Object {
        $seg = @($_ -split '\|')
        ($seg.Count -ge 2 -and $seg[1] -eq $Step)
    }).Count
}

# 取某个 step 的最后一行埋点（用于断言 extra 字段）
function Get-TimingStepLine {
    param([string]$Path, [string]$Step)
    if (-not (Test-Path -LiteralPath $Path)) { return '' }
    $lines = @(Get-Content -LiteralPath $Path -Encoding UTF8 | Where-Object {
        $seg = @($_ -split '\|')
        ($seg.Count -ge 2 -and $seg[1] -eq $Step)
    })
    if ($lines.Count -eq 0) { return '' }
    return [string]$lines[$lines.Count - 1]
}

# 响应头文本归一化：
#   curl 分支返回的 Headers 实际是「长度为 1 的 string[]」（Invoke-CurlRawLegacy 内 $headers 与参数 $Headers 同名，
#   把 string 赋给 [string[]] 变量会被自动包成单元素数组），http 分支返回 string。
#   两者内容同为一段 curl -D 口径的文本块，所以断言前统一归一化成 string，
#   保证同一套断言对两种实现给出同样的 bool（否则 -match 作用在数组上会返回匹配到的元素而不是 $true/$false）。
function Get-HeadersText {
    param($Headers)
    return [string](@($Headers) -join "`r`n")
}

# ==== 自签证书放行用例的 TLS mock ====
# Mock 的 HttpListener 只能监听 http，无法覆盖 curl -k 语义；这里用同一脚本的 -TlsOnly 模式
# （TcpListener + SslStream + 自签证书）起一个只回固定 JSON 的最小服务，顺序服务 -TlsRequestCount 个请求后退出。
function New-TestFreePort {
    $l = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
    $l.Start()
    try { return ([System.Net.IPEndPoint]$l.LocalEndpoint).Port } finally { $l.Stop() }
}

function Start-TlsMock {
    param([int]$RequestCount = 2)
    # 自签证书放 CurrentUser\My（不需要管理员），用例结束由 Stop-TlsMock 删除
    $cert = New-SelfSignedCertificate -DnsName '127.0.0.1' -CertStoreLocation 'Cert:\CurrentUser\My' -KeyExportPolicy Exportable -ErrorAction Stop
    $port = New-TestFreePort
    $outFile = Join-Path $env:TEMP ('h3c-tls-mock-' + [guid]::NewGuid().ToString('N') + '.log')
    $errFile = $outFile + '.err'
    $mockPs1 = Join-Path $script:testRoot 'Mock-Redfish-Server.ps1'
    try {
        $proc = Start-Process -FilePath 'powershell.exe' -PassThru -WindowStyle Hidden `
            -RedirectStandardOutput $outFile -RedirectStandardError $errFile `
            -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $mockPs1, '-TlsOnly', '-TlsPort', "$port",
                            '-TlsCertThumbprint', $cert.Thumbprint, '-TlsRequestCount', "$RequestCount")
    } catch {
        # 证书已建好但进程没起来：必须在这里删掉，否则 CurrentUser\My 会持续堆积残留自签证书
        Remove-Item ("Cert:\CurrentUser\My\" + $cert.Thumbprint) -Force -ErrorAction SilentlyContinue
        throw
    }
    # 就绪判定：stdout 出现 "TLS MOCK READY"，或进程提前退出（视为失败）
    $deadline = (Get-Date).AddSeconds(20)
    $ready = $false
    while ((Get-Date) -lt $deadline) {
        if (Test-Path -LiteralPath $outFile) {
            $txt = Get-Content -LiteralPath $outFile -Raw -ErrorAction SilentlyContinue
            if ($txt -match 'TLS MOCK READY') { $ready = $true; break }
        }
        if ($proc.HasExited) { break }
        Start-Sleep -Milliseconds 100
    }
    if (-not $ready) {
        $errText = ''
        if (Test-Path -LiteralPath $errFile) { $errText = Get-Content -LiteralPath $errFile -Raw -ErrorAction SilentlyContinue }
        try { if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue } } catch { }
        Remove-Item ("Cert:\CurrentUser\My\" + $cert.Thumbprint) -Force -ErrorAction SilentlyContinue
        throw ('TLS mock 未就绪：' + $errText)
    }
    return [pscustomobject]@{ Process = $proc; Port = $port; Thumbprint = $cert.Thumbprint; OutFile = $outFile; ErrFile = $errFile }
}

function Stop-TlsMock {
    param($Tls)
    if ($null -eq $Tls) { return }
    try { if (-not $Tls.Process.HasExited) { Stop-Process -Id $Tls.Process.Id -Force -ErrorAction SilentlyContinue } } catch { }
    Remove-Item ("Cert:\CurrentUser\My\" + $Tls.Thumbprint) -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $Tls.OutFile, $Tls.ErrFile -Force -ErrorAction SilentlyContinue
}

# ==== 全部 HTTP 层用例（对当前 H3C_HTTP_TRANSPORT 生效的实现跑一遍）====
function Invoke-HttpLayerCases {

    # 每个 transport 从干净状态开始：memo 清空、Base 复位
    Clear-HttpGetMemo
    $script:Base = $script:MockBase

    # ==== 1. Basic 连接 + 通用请求 ====
    Start-Mock -AuthMode Basic
    try {
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        Assert-Equal $script:AuthMode 'Basic'
        $bios = Get-Rf '/redfish/v1/Systems/1/Bios'
        Assert-Equal $bios.Attributes.IOMMU 'Disabled'
        Assert-Equal $bios.Attributes.'XHCI2enable(MCM1/Die0)' 'Auto'
        $settings = Get-Rf '/redfish/v1/Systems/1/Bios/Settings'
        Assert-Equal $settings.Attributes.IOMMU 'Disabled'
        # 日志契约：每个请求一行 METHOD PATH STATUS
        $log = Get-Content $script:MockLogFile -Encoding UTF8
        Assert-Equal ($log -contains 'GET /redfish/v1/ 200') $true -Msg '日志应包含服务根请求行'
        Assert-Equal ($log -contains 'GET /redfish/v1/Systems/1/Bios 200') $true -Msg '日志应包含 Bios 请求行'
    } finally {
        Stop-Mock
    }

    # ==== 2. Read-YesNo：env 优先 ====
    $env:H3C_AUTO_YES = 'Y'
    Assert-Equal (Read-YesNo) $true -Msg 'H3C_AUTO_YES=Y 应返回 $true'
    $env:H3C_AUTO_YES = 'N'
    Assert-Equal (Read-YesNo) $false -Msg 'H3C_AUTO_YES=N 应返回 $false'
    Remove-Item Env:H3C_AUTO_YES -ErrorAction SilentlyContinue

    # ==== 3. Session 流：Basic 探测 401 → Session 登录取 token ====
    Start-Mock -AuthMode Session401
    try {
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        Assert-Equal $script:AuthMode 'Session'
        Assert-Equal $script:Token 'testtoken'
        $bios = Get-Rf '/redfish/v1/Systems/1/Bios'
        Assert-Equal $bios.Attributes.IOMMU 'Disabled'
    } finally {
        Stop-Mock
    }

    # ==== 4. PATCH：400 分支 + 合法合并 + 持久化 ====
    Start-Mock -AuthMode Basic
    try {
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        # 非法值（CorePerformanceBoost=Enabled 不在 Auto|Disabled）→ throw 且消息含 PropertyValueNotInList
        $threw = $false
        try {
            Patch-Rf -Path '/redfish/v1/Systems/1/Bios/Settings' -Json '{"Attributes":{"CorePerformanceBoost":"Enabled"}}'
        } catch {
            $threw = $true
            Assert-Equal ($_.Exception.Message -match 'PropertyValueNotInList') $true -Msg '400 错误消息应含 PropertyValueNotInList'
        }
        Assert-Equal $threw $true -Msg '非法值应抛异常'
        # 合法值 → 合并并回读
        $r = Patch-Rf -Path '/redfish/v1/Systems/1/Bios/Settings' -Json '{"Attributes":{"IOMMU":"Enabled"}}'
        Assert-Equal $r.Attributes.IOMMU 'Enabled'
        $settings = Get-Rf '/redfish/v1/Systems/1/Bios/Settings'
        Assert-Equal $settings.Attributes.IOMMU 'Enabled'
        $statePath = $script:MockStateFile
    } finally {
        Stop-Mock
    }
    # 写操作后 StateFile 已持久化
    $db = Get-Content $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $db.settings.Attributes.IOMMU 'Enabled' -Msg '写操作后 StateFile 应持久化'
    # 复用同一 StateFile 重启 Mock，待生效值应保持
    Start-Mock -AuthMode Basic -StateFile $statePath
    try {
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        $settings = Get-Rf '/redfish/v1/Systems/1/Bios/Settings'
        Assert-Equal $settings.Attributes.IOMMU 'Enabled' -Msg '重启后待生效值应保持'
    } finally {
        Stop-Mock
    }

    # ==== 5. Mock 契约冒烟 ====
    Start-Mock -AuthMode Basic
    try {
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        # Reset → 204
        $r = Post-Rf -Path '/redfish/v1/Systems/1/Actions/ComputerSystem.Reset' -Json '{"ResetType":"ForceRestart"}'
        Assert-Equal ($null -eq $r) $true -Msg 'Reset 应返回 204'
        # 注册表（真机结构：{id} 为 MessageRegistryFile 壳，本体在 {id}.json；Attributes 为数组格式）
        $reg = Get-Rf '/redfish/v1/Registries/BiosAttributeRegistryH65.5.97.json'
        Assert-Equal $reg.Id 'BiosAttributeRegistryH65.5.97' -Msg '.json 注册表本体应可读'
        $iommu = @($reg.RegistryEntries.Attributes | Where-Object { $_.AttributeName -eq 'IOMMU' })[0]
        Assert-Equal $iommu.Value[0].ValueName 'Disabled' -Msg '注册表数组格式应能取 IOMMU 允许值'
        $reg2 = Get-Rf '/redfish/v1/Registries/BiosAttributeRegistryH65.5.97/'
        Assert-Equal $reg2.Id 'BiosAttributeRegistryH65.5.97'
        $coll = Get-Rf '/redfish/v1/Registries'
        Assert-Equal $coll.Members[0].'@odata.id' '/redfish/v1/Registries/BiosAttributeRegistryH65.5.97'
        # AccountService
        $as = Get-Rf '/redfish/v1/AccountService'
        Assert-Equal $as.Id 'AccountService'
        $acc = Get-Rf '/redfish/v1/AccountService/Accounts'
        Assert-Equal $acc.'Members@odata.count' 1
        Assert-Equal $acc.Members[0].'@odata.id' '/redfish/v1/AccountService/Accounts/1'
        $pp = Get-Rf '/redfish/v1/AccountService/PasswordPolicy'
        Assert-Equal $pp.Id 'PasswordPolicy'
        # eth1：GET + PATCH 回读（切换 DHCP 只带 AddressOrigin，真机 IPMI 语义）
        $eth1 = Get-Rf '/redfish/v1/Managers/1/EthernetInterfaces/eth1'
        Assert-Equal $eth1.MACAddress '7C:6A:D7:E3:6C:A4'
        Assert-Equal $eth1.IPv4Addresses[0].AddressOrigin 'Static'
        $r = Patch-Rf -Path '/redfish/v1/Managers/1/EthernetInterfaces/eth1' -Json '{"IPv4Addresses":[{"AddressOrigin":"DHCP"}]}'
        Assert-Equal $r.IPv4Addresses[0].AddressOrigin 'DHCP'
        Assert-Equal $r.IPv4Addresses[0].Address '192.168.1.2' -Msg '最小 body 应保留地址字段原值'
        $eth1b = Get-Rf '/redfish/v1/Managers/1/EthernetInterfaces/eth1'
        Assert-Equal $eth1b.IPv4Addresses[0].AddressOrigin 'DHCP'
    } finally {
        Stop-Mock
    }

    # ==== 6. 开关：-NoRegistry / -NoComplexity → 404，BIOS PATCH 不受影响 ====
    Start-Mock -AuthMode Basic -NoRegistry -NoComplexity
    try {
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        $threw = $false
        try { Get-Rf '/redfish/v1/Registries/BiosAttributeRegistryH65.5.97' } catch { $threw = $true }
        Assert-Equal $threw $true -Msg '-NoRegistry 时注册表应 404'
        $threw = $false
        try { Get-Rf '/redfish/v1/AccountService/PasswordPolicy' } catch { $threw = $true }
        Assert-Equal $threw $true -Msg '-NoComplexity 时 PasswordPolicy 应 404'
        # allowed 校验独立于开关，合法 PATCH 仍应成功
        $r = Patch-Rf -Path '/redfish/v1/Systems/1/Bios/Settings' -Json '{"Attributes":{"IOMMU":"Enabled"}}'
        Assert-Equal $r.Attributes.IOMMU 'Enabled'
    } finally {
        Stop-Mock
    }

    # ==== 7. ProtectedAuthRequired：根服务开放(200 不鉴权)但受保护资源拒绝 Basic（真机现场场景）====
    #     密码错误 → Connect-HDM 必须快速失败并提示认证失败，不得再误报"已连接 Basic"
    Start-Mock -AuthMode Basic -ProtectedAuthRequired
    try {
        $threw = $false
        try { Connect-HDM -Base $script:MockBase -User admin -Pass wrong } catch {
            $threw = $true
            Assert-Equal ($_.Exception.Message -match '认证失败') $true -Msg '错误密码应提示认证失败（不得误报已连接）'
        }
        Assert-Equal $threw $true -Msg '错误密码应抛认证失败异常'
        # 密码正确但 Basic 被资源拒绝 → 自动转 Session 登录，后续请求带 token 正常
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        Assert-Equal $script:AuthMode 'Session' -Msg 'Basic 被拒时应自动转 Session'
        Assert-Equal $script:Token 'testtoken'
        $bios = Get-Rf '/redfish/v1/Systems/1/Bios'
        Assert-Equal $bios.Attributes.IOMMU 'Disabled' -Msg 'Session 认证下受保护资源应可读'
    } finally {
        Stop-Mock
    }

    # ==== 8. Basic 模式正常路径回归：受保护资源验证通过 → 仍为 Basic ====
    Start-Mock -AuthMode Basic
    try {
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        Assert-Equal $script:AuthMode 'Basic' -Msg '受保护资源验证 200 时仍应保持 Basic'
    } finally {
        Stop-Mock
    }

    # ==== 9. Xorcore：If-Match 条件写（ETag 保留双引号，经临时头文件下发）====
    Start-Mock -AuthMode Basic -Brand Xorcore -RequireIfMatch
    try {
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        $etag = Get-RfEtag -Path '/redfish/v1/Systems/1/Bios/Settings'
        Assert-Equal ([string]::IsNullOrWhiteSpace($etag)) $false -Msg '应能读取 Bios/Settings 的 ETag'
        Assert-Equal ($etag -match '^W/".+"$') $true -Msg ('ETag 应保留 W/"..." 形式（实际：' + $etag + '）')
        # 携带 If-Match → 写入成功
        $r = Patch-Rf -Path '/redfish/v1/Systems/1/Bios/Settings' -Json '{"Attributes":{"IOMMU":"Enabled"}}' -Headers @("If-Match: $etag")
        Assert-Equal $r.Attributes.IOMMU 'Enabled' -Msg '带 If-Match 的写入应成功'
        # 不携带 If-Match → 412（证明 Mock 的条件写确实生效）
        $threw = $false
        try {
            Patch-Rf -Path '/redfish/v1/Systems/1/Bios/Settings' -Json '{"Attributes":{"IOMMU":"Disabled"}}'
        } catch {
            $threw = $true
            Assert-Equal ($_.Exception.Message -match 'HTTP 412') $true -Msg '缺少 If-Match 应返回 412'
        }
        Assert-Equal $threw $true -Msg '缺少 If-Match 的写入应被拒绝'
        # 每次成功写入后 ETag 变化，下一次写前必须重读
        $etag2 = Get-RfEtag -Path '/redfish/v1/Systems/1/Bios/Settings'
        Assert-Equal ($etag2 -eq $etag) $false -Msg ('写入后 ETag 应变化（旧 {0}，新 {1}）' -f $etag, $etag2)
    } finally {
        Stop-Mock
    }

    # ==== 10. GET memo：同进程内重复 GET 同一资源只发一次请求 ====
    Start-Mock -AuthMode Basic
    try {
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        $line = 'GET /redfish/v1/Managers/1/NetworkProtocol 200'
        $memoStep = 'memo:GET /redfish/v1/Managers/1/NetworkProtocol'
        Clear-HttpGetMemo
        $b0 = Get-MockLogLineCount $line
        $null = Get-Rf '/redfish/v1/Managers/1/NetworkProtocol'
        $b1 = Get-MockLogLineCount $line
        Assert-Equal ($b1 - $b0) 1 -Msg 'memo 为空时每个 GET 恰好发一次请求'
        # 第二次：命中 memo，不得产生新请求，但要留一条 memo: 埋点（PROBE 里不能把省掉的请求算成真实往返）
        $m0 = Get-TimingStepCount $env:H3C_TIMING_LOG $memoStep
        $null = Get-Rf '/redfish/v1/Managers/1/NetworkProtocol'
        $b2 = Get-MockLogLineCount $line
        $m1 = Get-TimingStepCount $env:H3C_TIMING_LOG $memoStep
        Assert-Equal $b2 $b1 -Msg 'memo 命中时不应再发请求'
        Assert-Equal ($m1 - $m0) 1 -Msg 'memo 命中应写一条 memo:<Method> <Path> 埋点'
        $memoLine = Get-TimingStepLine $env:H3C_TIMING_LOG $memoStep
        Assert-Equal ($memoLine -match 'status=200') $true -Msg ('memo 埋点应带 status=200（实际：' + $memoLine + '）')
    } finally {
        Stop-Mock
    }

    # ==== 11. -NoMemo：绕过 memo 强制重发（写后重读等场景）====
    Start-Mock -AuthMode Basic
    try {
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        $line = 'GET /redfish/v1/Managers/1/NetworkProtocol 200'
        $null = Get-Rf '/redfish/v1/Managers/1/NetworkProtocol'
        $b0 = Get-MockLogLineCount $line
        $null = Get-Rf '/redfish/v1/Managers/1/NetworkProtocol' -NoMemo
        $b1 = Get-MockLogLineCount $line
        Assert-Equal ($b1 - $b0) 1 -Msg '-NoMemo 应绕过 memo 强制重发'
    } finally {
        Stop-Mock
    }

    # ==== 12. 写后清缓存：PATCH 成功后回读必须拿到新值 ====
    Start-Mock -AuthMode Basic
    try {
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        $line = 'GET /redfish/v1/Systems/1/Bios/Settings 200'
        $s1 = Get-Rf '/redfish/v1/Systems/1/Bios/Settings'
        Assert-Equal $s1.Attributes.IOMMU 'Disabled'
        $b0 = Get-MockLogLineCount $line
        $null = Patch-Rf -Path '/redfish/v1/Systems/1/Bios/Settings' -Json '{"Attributes":{"IOMMU":"Enabled"}}'
        $s2 = Get-Rf '/redfish/v1/Systems/1/Bios/Settings'
        $b1 = Get-MockLogLineCount $line
        Assert-Equal $s2.Attributes.IOMMU 'Enabled' -Msg '写后回读必须拿到新值（memo 已整体失效）'
        Assert-Equal ($b1 - $b0) 1 -Msg '写后回读应重新发一次请求（不吃写前缓存）'
    } finally {
        Stop-Mock
    }

    # ==== 13. 错误不缓存：404 每次都要真实打一次，不能把失败缓存成结果 ====
    Start-Mock -AuthMode Basic -NoRegistry
    try {
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        $line = 'GET /redfish/v1/Registries/BiosAttributeRegistryH65.5.97 404'
        $b0 = Get-MockLogLineCount $line
        for ($i = 0; $i -lt 2; $i++) {
            $threw = $false
            try { Get-Rf '/redfish/v1/Registries/BiosAttributeRegistryH65.5.97' } catch { $threw = $true }
            Assert-Equal $threw $true -Msg '404 资源每次都必须 throw'
        }
        $b1 = Get-MockLogLineCount $line
        Assert-Equal ($b1 - $b0) 2 -Msg '404 不应进入 memo（两次调用应产生两次真实请求）'
    } finally {
        Stop-Mock
    }

    # ==== 14. 成功请求埋点：http:<Method> <Path> + status=<code> ====
    Start-Mock -AuthMode Basic
    try {
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        $step = 'http:GET /redfish/v1/Managers/1/NetworkProtocol'
        $b0 = Get-TimingStepCount $env:H3C_TIMING_LOG $step
        $null = Get-Rf '/redfish/v1/Managers/1/NetworkProtocol' -NoMemo
        $b1 = Get-TimingStepCount $env:H3C_TIMING_LOG $step
        Assert-Equal ($b1 - $b0) 1 -Msg '成功请求应写一条 http:<Method> <Path> 埋点'
        $lineText = Get-TimingStepLine $env:H3C_TIMING_LOG $step
        Assert-Equal ($lineText -match 'status=200') $true -Msg ('埋点应带 status=200（实际：' + $lineText + '）')
        Assert-Equal (@($lineText -split '\|').Count -ge 3) $true -Msg ('埋点行应至少 3 段（实际：' + $lineText + '）')
    } finally {
        Stop-Mock
    }

    # ==== 15. 失败请求埋点 + 失败语义：Status=-1 / Body 可读 / Headers 空 ====
    Start-Mock -AuthMode Basic
    try {
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        $step = 'http:GET /redfish/v1/'
        $b0 = Get-TimingStepCount $env:H3C_TIMING_LOG $step
        $oldBase = $script:Base
        try {
            # 127.0.0.1:1 无监听：连接立即失败
            $script:Base = 'http://127.0.0.1:1'
            $raw = Invoke-CurlRaw -Method GET -Path '/redfish/v1/' -NoMemo
        } finally {
            $script:Base = $oldBase
            Clear-HttpGetMemo
        }
        Assert-Equal $raw.Status -1 -Msg '连接失败应返回 Status=-1（不 throw）'
        # 已知差异（不改历史行为）：curl 分支固定带 -s（silent），连接失败时 curl 自己不输出
        # "curl: (7) ..." 文本，所以 -1 分支读到的 stderr 文件为空 → Body 合法为空字符串；
        # 进程内实现没有这层抑制，会给出可读错误文本。两者都不得 throw、Headers 都必须为空。
        $null = Get-HdmHttpTransport
        if ($script:HttpTransport -eq 'curl') {
            Assert-Equal ([string]$raw.Body) '' -Msg 'curl -s 下连接失败的 Body 为空（历史行为）'
        } else {
            Assert-Equal ([string]::IsNullOrWhiteSpace([string]$raw.Body)) $false -Msg '连接失败应返回可读错误文本'
        }
        Assert-Equal ([string]::IsNullOrWhiteSpace([string]$raw.Headers)) $true -Msg '连接失败时 Headers 应为空'
        $b1 = Get-TimingStepCount $env:H3C_TIMING_LOG $step
        Assert-Equal ($b1 - $b0) 1 -Msg '失败请求也必须写 http:<Method> <Path> 埋点'
        $lineText = Get-TimingStepLine $env:H3C_TIMING_LOG $step
        Assert-Equal ($lineText -match 'status=-1') $true -Msg ('失败埋点应带 status=-1（实际：' + $lineText + '）')
    } finally {
        Stop-Mock
    }

    # ==== 16. 重定向不跟随：3xx 原样返回（curl 无 -L，HttpClient AllowAutoRedirect=false）====
    Start-Mock -AuthMode Basic
    try {
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        $rootLine = 'GET /redfish/v1/ 200'
        $rootBefore = Get-MockLogLineCount $rootLine
        $r = Invoke-CurlRaw -Method GET -Path '/redfish/v1/_mock/redirect' -NoMemo
        Assert-Equal $r.Status 302 -Msg '3xx 应原样返回，不得跟随'
        Assert-Equal (Get-MockLogLineCount 'GET /redfish/v1/_mock/redirect 302') 1 -Msg '重定向请求本身应只发一次'
        Assert-Equal (Get-MockLogLineCount $rootLine) $rootBefore -Msg '不得跟随 Location 产生对 /redfish/v1/ 的二次请求'
        $hdr302 = Get-HeadersText $r.Headers
        Assert-Equal ([regex]::Match($hdr302, '(?im)^Location:\s*(.+?)\s*$').Success) $true -Msg ('响应头文本应含 Location 行（实际：' + $hdr302 + '）')
    } finally {
        Stop-Mock
    }

    # ==== 17. 连接失败对等：两种 transport 都必须 Status=-1 / Body 非空 / Headers 空 ====
    $oldBase = $script:Base
    try {
        $script:Base = 'http://127.0.0.1:1'
        $raw = Invoke-CurlRaw -Method GET -Path '/redfish/v1/' -NoMemo
    } finally {
        $script:Base = $oldBase
        Clear-HttpGetMemo
    }
    Assert-Equal $raw.Status -1 -Msg '连接失败应返回 Status=-1'
    $null = Get-HdmHttpTransport
    $curTransport = $script:HttpTransport
    if ($curTransport -eq 'curl') {
        Assert-Equal ([string]$raw.Body) '' -Msg 'curl -s 下连接失败的 Body 为空（历史行为）'
    } else {
        Assert-Equal ([string]::IsNullOrWhiteSpace([string]$raw.Body)) $false -Msg '连接失败应返回可读错误文本'
    }
    Assert-Equal ([string]::IsNullOrWhiteSpace([string]$raw.Headers)) $true -Msg '连接失败时 Headers 应为空'
    if ($script:ConnectFailByTransport.ContainsKey($curTransport)) {
        Assert-Equal $raw.Status $script:ConnectFailByTransport[$curTransport] -Msg '同一失败场景下两种 transport 的 Status 应一致'
    } else {
        $script:ConnectFailByTransport[$curTransport] = $raw.Status
    }

    # ==== 18. 响应头文本契约：首行状态行 + ETag 原样引号 + 跨 transport 字面值一致 ====
    Start-Mock -AuthMode Basic -Brand Xorcore -RequireIfMatch
    try {
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        $r = Invoke-CurlRaw -Method GET -Path '/redfish/v1/Systems/1/Bios/Settings' -NoMemo
        Assert-Equal $r.Status 200
        $hdrText = Get-HeadersText $r.Headers
        Assert-Equal ([regex]::Match($hdrText, '(?im)^HTTP/1\.\d+\s+200').Success) $true -Msg ('响应头文本首行应是状态行（实际：' + $hdrText + '）')
        $m = [regex]::Match($hdrText, '(?im)^ETag:\s*(.+?)\s*$')
        Assert-Equal $m.Success $true -Msg ('响应头文本应含 ETag 行（实际：' + $hdrText + '）')
        $etagInHdr = [string]$m.Groups[1].Value
        Assert-Equal ($etagInHdr -match '^W/".+"$') $true -Msg ('ETag 必须保留 W/"..." 原始引号（实际：' + $etagInHdr + '）')
        # 库内既有写法（Get-RfEtag）应解析出同一个值
        Assert-Equal (Get-RfEtag -Path '/redfish/v1/Systems/1/Bios/Settings') $etagInHdr -Msg 'Get-RfEtag 与头文本中的 ETag 应一致'
        # 跨 transport：同一资源（Mock 未写入时 ETag 从 W/"1" 起）字面值必须完全一致
        $null = Get-HdmHttpTransport
        $curTransport = $script:HttpTransport
        if ($script:EtagsSeenByTransport.ContainsKey($curTransport)) {
            Assert-Equal $etagInHdr $script:EtagsSeenByTransport[$curTransport] -Msg '同一资源 ETag 在两种 transport 下字面值应一致'
        } else {
            $script:EtagsSeenByTransport[$curTransport] = $etagInHdr
        }
    } finally {
        Stop-Mock
    }

    # ==== 19. 超时：整体 30s 上限（默认跳过；H3C_TEST_SLOW=1 才跑，单次约 30s x 2 transport）====
    if ([string]$env:H3C_TEST_SLOW -ne '1') {
        Write-Output '  SKIP: 超时用例（需要 ~30s，设 H3C_TEST_SLOW=1 才跑）'
    } else {
        Start-Mock -AuthMode Basic
        try {
            Connect-HDM -Base $script:MockBase -User admin -Pass admin
            $sw = [Diagnostics.Stopwatch]::StartNew()
            # Mock 睡 35s，超过 curl --max-time 30 / HttpClient.Timeout=30s，两边都必须按超时失败
            $r = Invoke-CurlRaw -Method GET -Path '/redfish/v1/_mock/slow?sec=35' -NoMemo
            $sw.Stop()
            $sec = $sw.Elapsed.TotalSeconds
            Assert-Equal $r.Status -1 -Msg ('超时应返回 Status=-1（实际耗时 {0:N1}s）' -f $sec)
            Assert-Equal ($sec -ge 25) $true -Msg ('超时不得早于 25s（实际 {0:N1}s）' -f $sec)
            Assert-Equal ($sec -le 60) $true -Msg ('超时不得晚于 60s（实际 {0:N1}s）' -f $sec)
            # 与连接失败同理：curl 固定 -s（silent），超时的 "curl: (28) ..." 文本不会输出 → Body 合法为空；
            # 进程内实现给出可读的超时说明。两者都必须 Status=-1 且不 throw。
            $null = Get-HdmHttpTransport
            if ($script:HttpTransport -eq 'curl') {
                Assert-Equal ([string]$r.Body) '' -Msg 'curl -s 下超时的 Body 为空（历史行为）'
            } else {
                Assert-Equal ($r.Body -match '(?i)timed out|timeout|超时|OperationCanceled|TaskCanceled') $true -Msg ('Body 应是超时说明（实际：' + $r.Body + '）')
            }
            Write-Output ('  超时用例耗时 {0:N1}s（transport={1}）' -f $sec, $script:HttpTransport)
        } finally {
            Stop-Mock
        }
    }

    # ==== 20. 自签证书放行：https + 自签证书应像 curl -k 一样成功 ====
    $tls = $null
    $oldBase = $script:Base
    try {
        # RequestCount 必须等于本用例真正发出的请求数：下面只发 1 次 GET，写 2 会让 mock 等第 2 个请求直到 Stop
        $tls = Start-TlsMock -RequestCount 1
        $script:Base = ('https://127.0.0.1:' + $tls.Port)
        Clear-HttpGetMemo
        $r = Invoke-CurlRaw -Method GET -Path '/redfish/v1/Systems/1/Bios' -NoMemo
        Assert-Equal $r.Status 200 -Msg ('自签证书应放行（curl -k 语义）；实际：' + [string]$r.Body)
        Assert-Equal ($r.Body -match '"TlsMock"\s*:\s*"ok"') $true -Msg ('https 响应体应可读（实际：' + [string]$r.Body + '）')
    } finally {
        $script:Base = $oldBase
        Clear-HttpGetMemo
        Stop-TlsMock $tls
    }

    # ==== 21. memo 命中不写 http: 埋点：同一 GET 两次只留一条真实往返 ====
    # 本用例换一个专属的临时 timing 日志，绝对计数才不受前面用例与另一种 transport 的历史行影响。
    Start-Mock -AuthMode Basic
    $savedTimingLog = $env:H3C_TIMING_LOG
    $env:H3C_TIMING_LOG = Join-Path $env:TEMP ('h3c-timing-memo-' + [guid]::NewGuid().ToString('N') + '.log')
    try {
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        $path = '/redfish/v1/Managers/1/NetworkProtocol'
        $httpStep = 'http:GET ' + $path
        $memoStep = 'memo:GET ' + $path
        Clear-HttpGetMemo
        $null = Get-Rf $path
        $null = Get-Rf $path
        Assert-Equal (Get-TimingStepCount $env:H3C_TIMING_LOG $httpStep) 1 -Msg 'memo 命中不得再写 http: 埋点（否则一次 GET 会被计成两次真实往返）'
        Assert-Equal (Get-TimingStepCount $env:H3C_TIMING_LOG $memoStep) 1 -Msg '第二次 GET 应命中 memo 并留下恰好一条 memo: 埋点'
    } finally {
        Remove-Item -LiteralPath $env:H3C_TIMING_LOG -Force -ErrorAction SilentlyContinue
        $env:H3C_TIMING_LOG = $savedTimingLog
        Stop-Mock
    }

    # ==== 22. -NoMemo 不写回 memo：绕过的那一次不得被紧随其后的普通 GET 复用 ====
    Start-Mock -AuthMode Basic
    try {
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        # /Managers/1/EthernetInterfaces（集合）本文件其他用例都不请求，配合 Clear-HttpGetMemo 保证起点干净
        $path = '/redfish/v1/Managers/1/EthernetInterfaces'
        $line = 'GET ' + $path + ' 200'
        $httpStep = 'http:GET ' + $path
        Clear-HttpGetMemo
        $b0 = Get-MockLogLineCount $line
        $t0 = Get-TimingStepCount $env:H3C_TIMING_LOG $httpStep
        $raw = Invoke-CurlRaw -Method GET -Path $path -NoMemo
        Assert-Equal $raw.Status 200 -Msg '-NoMemo 的请求本身应成功（用例前提）'
        Assert-Equal ((Get-MockLogLineCount $line) - $b0) 1 -Msg '-NoMemo 应真实发一次请求'
        Assert-Equal ((Get-TimingStepCount $env:H3C_TIMING_LOG $httpStep) - $t0) 1 -Msg '-NoMemo 的请求应写一条 http: 埋点'
        # 关键区分点：若 -NoMemo 错误地写回了 memo，下面这次普通 GET 会直接命中、mock 不会新增请求
        $null = Get-Rf $path
        Assert-Equal ((Get-MockLogLineCount $line) - $b0) 2 -Msg '-NoMemo 不得写回 memo（否则随后的普通 GET 会吃缓存、mock 不新增请求）'
        Assert-Equal ((Get-TimingStepCount $env:H3C_TIMING_LOG $httpStep) - $t0) 2 -Msg '-NoMemo 不写回 memo 时该 path 应有两条 http: 埋点（-NoMemo 一次 + 普通 GET 一次）'
    } finally {
        Stop-Mock
    }

    # ==== 23. 失败的非 GET 不清 memo：400 只影响本次写入，不得把读缓存一起清掉 ====
    Start-Mock -AuthMode Basic
    try {
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        $path = '/redfish/v1/Managers/1/NetworkProtocol'
        $line = 'GET ' + $path + ' 200'
        Clear-HttpGetMemo
        $null = Get-Rf $path
        $n0 = Get-MockLogLineCount $line
        Assert-Equal ($n0 -ge 1) $true -Msg '预热 GET 应先产生一次真实请求（用例前提）'
        $threw = $false
        try {
            # 非法属性值 → 400，Patch-Rf 抛异常（与用例 4 同一构造）
            $null = Patch-Rf -Path '/redfish/v1/Systems/1/Bios/Settings' -Json '{"Attributes":{"CorePerformanceBoost":"Enabled"}}'
        } catch { $threw = $true }
        Assert-Equal $threw $true -Msg '非法属性值应 400 并 throw（用例前提）'
        $null = Get-Rf $path
        Assert-Equal (Get-MockLogLineCount $line) $n0 -Msg '失败的非 GET 不得清 memo（预热 path 应仍命中缓存、mock 无新增请求）'
    } finally {
        Stop-Mock
    }

    # ==== 24. 连接失败（Status=-1）不清 memo ====
    # 不能用 Stop-Mock 制造连接失败：Stop-Mock 自身会 Clear-HttpGetMemo（重启 mock 视为新设备），断言就不成立。
    # 沿用用例 15/17 的做法——把 Base 指向无监听端口，只让这一次 PATCH 连不上，Base 复位后仍命中同一 memo 键。
    Start-Mock -AuthMode Basic
    $oldBase = $script:Base
    try {
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        $path = '/redfish/v1/Managers/1/NetworkProtocol'
        $line = 'GET ' + $path + ' 200'
        Clear-HttpGetMemo
        $before = Get-Rf $path
        $n0 = Get-MockLogLineCount $line
        $script:Base = 'http://127.0.0.1:1'
        $failRaw = Invoke-CurlRaw -Method PATCH -Path '/redfish/v1/Systems/1/Bios/Settings' -Json '{"Attributes":{"IOMMU":"Enabled"}}'
        Assert-Equal $failRaw.Status -1 -Msg '连接失败应返回 Status=-1（这是「不清 memo」分支的前提）'
        $script:Base = $oldBase
        $after = Get-Rf $path
        Assert-Equal (($after | ConvertTo-Json -Depth 10 -Compress) -eq ($before | ConvertTo-Json -Depth 10 -Compress)) $true -Msg 'Status=-1 的失败写不得清 memo（预热 path 应返回原 body）'
        Assert-Equal (Get-MockLogLineCount $line) $n0 -Msg 'Status=-1 的失败写不得清 memo（预热 path 应命中缓存、mock 无新增请求）'
    } finally {
        $script:Base = $oldBase
        Stop-Mock
    }

    # ==== 25. 换认证指纹不复用 memo：memo 键含认证指纹，换身份必须重发 ====
    Start-Mock -AuthMode Basic
    $oldToken = $script:Token
    try {
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        $path = '/redfish/v1/Managers/1/NetworkProtocol'
        $line = 'GET ' + $path + ' 200'
        Clear-HttpGetMemo
        # Basic 模式下 Mock 不校验 token，这里只用 token 改变认证指纹（t:<token>）
        $script:Token = 'memo-token-a'
        $null = Get-Rf $path
        $n1 = Get-MockLogLineCount $line
        Assert-Equal ($n1 -ge 1) $true -Msg '指纹 A 的首次 GET 应真实发请求（用例前提）'
        $script:Token = 'memo-token-b'
        $null = Get-Rf $path
        $n2 = Get-MockLogLineCount $line
        Assert-Equal ($n2 - $n1) 1 -Msg '换认证指纹后不得复用上一身份的 memo（应重新发一次请求）'
        $script:Token = 'memo-token-a'
        $null = Get-Rf $path
        Assert-Equal (Get-MockLogLineCount $line) $n2 -Msg '换回原指纹应命中旧条目（不得再发请求）'
    } finally {
        $script:Token = $oldToken
        Stop-Mock
    }

    # ==== 26. memo 命中返回副本：调用方改返回值不得污染缓存 ====
    Start-Mock -AuthMode Basic
    try {
        Connect-HDM -Base $script:MockBase -User admin -Pass admin
        $path = '/redfish/v1/Managers/1/NetworkProtocol'
        $line = 'GET ' + $path + ' 200'
        Clear-HttpGetMemo
        $r1 = Invoke-CurlRaw -Method GET -Path $path
        Assert-Equal $r1.Status 200 -Msg '预热 GET 应 200（用例前提）'
        $r2 = Invoke-CurlRaw -Method GET -Path $path
        Assert-Equal $r2.Status 200 -Msg '第二次 GET 应命中 memo 并返回 200'
        $n0 = Get-MockLogLineCount $line
        $r2.Status = 999
        $r3 = Invoke-CurlRaw -Method GET -Path $path
        Assert-Equal $r3.Status 200 -Msg 'memo 命中必须返回副本（改上次返回值不得污染缓存）'
        Assert-Equal (Get-MockLogLineCount $line) $n0 -Msg '改返回值后第三次 GET 仍应命中 memo（mock 无新增请求）'
    } finally {
        Stop-Mock
    }
}

# ==== 同一套断言跑两种实现（curl.exe / 进程内 HttpClient）====
$transports = @('curl', 'http')
foreach ($t in $transports) {
    Write-Output ('==== transport={0} ====' -f $t)
    $env:H3C_HTTP_TRANSPORT = $t
    Invoke-HttpLayerCases
}
Remove-Item Env:H3C_HTTP_TRANSPORT -ErrorAction SilentlyContinue

# ==== T3.4：传输层默认值与取值映射（默认 http；curl 保留为「一行环境变量可回退」）====
# 守的是发布默认值本身：一旦有人把默认值改回 curl，这里立刻红，不用等实机延迟回归才暴露。
$prevTransportEnv = $env:H3C_HTTP_TRANSPORT
try {
    Remove-Item Env:H3C_HTTP_TRANSPORT -ErrorAction SilentlyContinue
    Assert-Equal (Get-HdmHttpTransport) 'http' -Msg '未设置 H3C_HTTP_TRANSPORT 时必须默认 http'
    Assert-Equal $script:HttpTransport 'http' -Msg '默认 http 必须同时写进 $script:HttpTransport（分发层读它）'
    foreach ($c in @(
        @{ V = 'curl'; Want = 'curl'; Msg = '显式 curl 应回退 curl.exe 实现' },
        @{ V = 'curl.exe'; Want = 'curl'; Msg = 'curl.exe 写法应等价 curl' },
        @{ V = 'http'; Want = 'http'; Msg = '显式 http 应是 http' },
        @{ V = ' HTTPCLIENT '; Want = 'http'; Msg = 'httpclient（含空白/大小写）应等价 http' },
        @{ V = 'foo'; Want = 'curl'; Msg = '无法识别的取值必须兜底 curl（安全兜底）' }
    )) {
        $env:H3C_HTTP_TRANSPORT = [string]$c.V
        Assert-Equal (Get-HdmHttpTransport) ([string]$c.Want) -Msg ([string]$c.Msg + '；取值：' + [string]$c.V)
    }

    # timing：取值变化时写一条 step=transport、extra impl=<值> 的埋点；同一进程内同一取值只写一次
    $timingLog = $env:H3C_TIMING_LOG
    Remove-Item Env:H3C_HTTP_TRANSPORT -ErrorAction SilentlyContinue
    $script:HttpTransportLogged = ''
    $transportLines0 = Get-TimingStepCount $timingLog 'transport'
    $null = Get-HdmHttpTransport
    $null = Get-HdmHttpTransport
    Assert-Equal (Get-TimingStepCount $timingLog 'transport') ($transportLines0 + 1) -Msg '同一进程内同一 transport 只应写一条埋点（重复调用不重复写）'
    $transportLine = Get-TimingStepLine $timingLog 'transport'
    Assert-Equal ($transportLine -match 'impl=http') $true -Msg ('transport 埋点 extra 应含 impl=http；实际：' + $transportLine)
    $env:H3C_HTTP_TRANSPORT = 'curl'
    $null = Get-HdmHttpTransport
    Assert-Equal (Get-TimingStepCount $timingLog 'transport') ($transportLines0 + 2) -Msg 'transport 取值变化（http→curl）应再写一条埋点'
    $transportLine = Get-TimingStepLine $timingLog 'transport'
    Assert-Equal ($transportLine -match 'impl=curl') $true -Msg ('切换后的 transport 埋点 extra 应含 impl=curl；实际：' + $transportLine)
} finally {
    if ($null -eq $prevTransportEnv) {
        Remove-Item Env:H3C_HTTP_TRANSPORT -ErrorAction SilentlyContinue
    } else {
        $env:H3C_HTTP_TRANSPORT = $prevTransportEnv
    }
}

Write-Output 'PASS: test-http-layer.ps1 全部通过'
