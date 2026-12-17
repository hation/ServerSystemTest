# tests/test-fru.ps1
# Task 2 测试：FRU 功能自动化测试层（Web 私有 API：gettoken / secure_session / fru / setfru）
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-fru.ps1
#
# 覆盖：
#   1. Blowfish(key=megarac) 3 个参考向量
#   2. Mock 启动 + Connect-FruSession 返回 Web + Get-FruInfo/Get-FruFieldValue
#   3. Set-FruInfo 全量提交不破坏其他字段，回读为新值
#   4. 失败路径：asset_tag 空/空白、字段 33 字符、未知键
#   5. 错误密码被服务端真实拒绝
#   6. CSRF 生效；无会话访问 401；服务端注销后旧 Cookie 访问 401
#   7. /api/setfru 原始请求契约：少键/多键/超长/空 asset_tag 均 400 且不改状态
#   8. 入口脚本子进程：Show -Json 可解析；Set -Force 成功且 lib 回读确认

$ErrorActionPreference = 'Stop'
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $script:testRoot) 'scripts\H3C-Redfish-Lib.ps1')

$MockBase = Get-TestMockBase
$script:rootDir = Split-Path -Parent $script:testRoot
$script:fruScript = Join-Path $script:rootDir 'scripts\H3C-FRU.ps1'

# 以子进程运行入口脚本，返回 {ExitCode, Output}
function Invoke-FruScript {
    param([string[]]$ArgList)
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:fruScript) + $ArgList
    $out = (& powershell.exe @psArgs | Out-String)
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

# 从（可能混有 Write-Host 文本的）子进程输出中截取首个 '[' 到末个 ']' 的 JSON 数组
function Get-JsonArrayFromOutput {
    param([string]$Text)
    $start = $Text.IndexOf('[')
    $end = $Text.LastIndexOf(']')
    if ($start -lt 0 -or $end -le $start) { throw "输出中未找到 JSON 数组：$Text" }
    return ($Text.Substring($start, $end - $start + 1) | ConvertFrom-Json)
}

# 读取 Mock 请求日志（每行 "METHOD PATH STATUS"）；无日志返回 ''
function Get-MockLog {
    if ($script:MockLogFile -and (Test-Path -LiteralPath $script:MockLogFile)) {
        return (Get-Content -LiteralPath $script:MockLogFile -Raw)
    }
    return ''
}

# 直接读取 /redfish/v1/Systems/1 的 ETag 响应头（Bmc 模式）
function Get-SystemsEtag {
    $r = Invoke-CurlRaw -Method 'GET' -Path '/redfish/v1/Systems/1'
    foreach ($line in ($r.Headers -split "\r?\n")) {
        if ($line -match '(?i)^ETag:\s*(.+)$') { return $Matches[1].Trim() }
    }
    return $null
}

# ==== 1. Blowfish 参考向量（key=megarac，明文补零）====
Initialize-H3CBlowfish
Assert-Equal ([H3CBlowfish]::Encrypt('admin', 16)) 'jT+Yah6ySlTO9NOzIXxkog==' -Msg "Encrypt('admin',16) 向量"
Assert-Equal ([H3CBlowfish]::Encrypt('admin123456', 24)) 'l5RFJILfFdjSmHmrpHU3oc7007MhfGSi' -Msg "Encrypt('admin123456',24) 向量"
Assert-Equal ([H3CBlowfish]::Encrypt('ABCDEFGHIJKLMNOPQRSTUVWX', 24)) 'rTyAqhWm7+XlXol1CsniyI9GSYf1WdrP' -Msg "Encrypt('ABCDEFGHIJKLMNOPQRSTUVWX',24) 向量"

# ==== 2. Web 会话 + 查询 + 修改 + 失败路径 + CSRF/会话失效 ====
Start-Mock -AuthMode Basic
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    # 品牌回归：Get-BmcVendor 只做 Redfish 正向识别，Legacy（H3C）设备无 FruInfo → Unknown；
    # H3C 品牌由 Connect-FruSession 的 Legacy 分支在网页登录后判定，模式应为 Web 或 Redfish。
    $legacyDetect = Get-BmcVendor
    Assert-Equal $legacyDetect.Vendor 'Unknown' -Msg 'Legacy 设备无 Redfish FruInfo，正向识别应为 Unknown'
    $preLog = Get-MockLog
    Assert-Equal ([bool]$preLog.Trim()) $true -Msg '品牌探测后 Mock 日志应非空'
    Assert-Equal ([bool]($preLog -match 'GET /redfish/v1/Systems/1')) $true -Msg '品牌探测日志应包含 GET /redfish/v1/Systems/1'
    $preApiFru = ([regex]::Matches($preLog, '(?m)^GET /api/fru\b')).Count
    Assert-Equal $preApiFru 0 -Msg "网页登录前不应请求 GET /api/fru（实际：$preApiFru）"
    $mode = Connect-FruSession -Base $MockBase -User admin -Pass admin
    Assert-Equal ($mode -eq 'Web' -or $mode -eq 'Redfish') $true -Msg "H3C Legacy 会话模式应为 Web 或 Redfish（实际：$mode）"
    Assert-Equal $script:BmcVendor 'H3C' -Msg 'Connect-FruSession 后 H3C 品牌应记为 H3C'

    # 错误密码必须被服务端真实拒绝（Mock 独立用 Blowfish 校验），随后用正确密码恢复会话
    # 注：会话缓存命中时 Connect-HdmWeb 会直接复用 <host|user> 的 cookie jar（不再向服务端校验口令），
    #     与 Redfish Token 缓存语义一致；此处显式 -NoSessionCache 才能验证服务端口令校验本身。
    $threw = $false
    try { Connect-HdmWeb -Base $MockBase -User admin -Pass 'wrongpass' -NoSessionCache } catch { $threw = $true }
    Assert-Equal $threw $true -Msg '错误密码应抛异常'
    $mode = Connect-FruSession -Base $MockBase -User admin -Pass admin
    Assert-Equal $mode 'Web' -Msg '错误密码后可用正确密码重新登录'

    $frus = @(Get-FruInfo)
    Assert-Equal $frus.Count 1 -Msg 'Get-FruInfo 应返回 1 台设备'
    Assert-Equal (Get-FruFieldValue -Fru $frus[0] -Path @('device', 'id')) 0 -Msg 'device.id 应为 0'
    Assert-Equal (Get-FruFieldValue -Fru $frus[0] -Path @('product', 'serial_number')) 'MOCK-SN-0' -Msg 'product.serial_number 读取'

    # Set：只改 product_serial_number 与 asset_tag，其余字段必须保持不变（全量提交）
    $fru = Get-FruInfo -DeviceId 0
    $null = Set-FruInfo -Fru $fru -Changes @{ product_serial_number = 'SUB-SN-1'; asset_tag = 'ASSET-NEW' }
    $after = Get-FruInfo -DeviceId 0
    Assert-Equal (Get-FruFieldValue -Fru $after -Path @('product', 'serial_number')) 'SUB-SN-1' -Msg '修改后 product.serial_number'
    Assert-Equal (Get-FruFieldValue -Fru $after -Path @('product', 'asset_tag')) 'ASSET-NEW' -Msg '修改后 asset_tag'
    Assert-Equal (Get-FruFieldValue -Fru $after -Path @('board', 'serial_number')) 'MOCK-BOARD-SN-0' -Msg 'board.serial_number 未被清空'
    Assert-Equal (Get-FruFieldValue -Fru $after -Path @('chassis', 'part_number')) 'MOCK-CHASSIS-PN' -Msg 'chassis.part_number 未被清空'
    Assert-Equal (Get-FruFieldValue -Fru $after -Path @('product', 'product_name')) 'MOCK-PRODUCT' -Msg 'product.product_name 未被清空'
    Assert-Equal (Get-FruFieldValue -Fru $after -Path @('product', 'part_number')) 'MOCK-PRODUCT-PN' -Msg 'product.part_number 未被清空'

    # 失败路径：asset_tag 空
    $threw = $false
    try { $null = Set-FruInfo -Fru $after -Changes @{ asset_tag = '' } } catch {
        $threw = $true
        Assert-Equal ($_.Exception.Message -match '资产标签') $true -Msg '空 asset_tag 错误消息应含"资产标签"'
    }
    Assert-Equal $threw $true -Msg '空 asset_tag 应抛错'
    # 失败路径：asset_tag 纯空白
    $threw = $false
    try { $null = Set-FruInfo -Fru $after -Changes @{ asset_tag = '   ' } } catch { $threw = $true }
    Assert-Equal $threw $true -Msg '空白 asset_tag 应抛错'
    # 失败路径：字段 33 字符
    $threw = $false
    try { $null = Set-FruInfo -Fru $after -Changes @{ asset_tag = ('A' * 33) } } catch {
        $threw = $true
        Assert-Equal ($_.Exception.Message -match '32') $true -Msg '33 字符错误消息应含 32'
    }
    Assert-Equal $threw $true -Msg '33 字符字段应抛错'
    # 失败路径：未知键
    $threw = $false
    try { $null = Set-FruInfo -Fru $after -Changes @{ not_a_valid_field = 'x' } } catch {
        $threw = $true
        Assert-Equal ($_.Exception.Message -match '未知') $true -Msg '未知键错误消息应含"未知"'
    }
    Assert-Equal $threw $true -Msg '未知键应抛错'

    # CSRF 生效：会话有效但不带 X-CSRFTOKEN → 403
    $r = Invoke-CurlWebRaw -Method 'GET' -Path '/api/fru' -NoCsrf
    Assert-Equal $r.Status 403 -Msg '缺少 CSRF 应返回 403'

    # /api/setfru 原始契约：均带有效会话 + CSRF，异常请求应 400 且不改状态
    $basePayload = New-FruPayload -Fru (Get-FruInfo -DeviceId 0)
    $keys = @($basePayload.Keys)
    Assert-Equal $keys.Count 13 -Msg 'setfru payload 应恰好 13 个键'

    # 少一个键（只发 12 个）
    $p12 = [ordered]@{}
    foreach ($k in $keys[0..11]) { $p12[$k] = $basePayload[$k] }
    $r = Invoke-CurlWebRaw -Method 'POST' -Path '/api/setfru' -Json ($p12 | ConvertTo-Json -Compress)
    Assert-Equal $r.Status 400 -Msg '仅 12 个键应返回 400'

    # 多一个键（13 个正确键 + extra_key）
    $pextra = [ordered]@{}
    foreach ($k in $keys) { $pextra[$k] = $basePayload[$k] }
    $pextra['extra_key'] = 'X'
    $r = Invoke-CurlWebRaw -Method 'POST' -Path '/api/setfru' -Json ($pextra | ConvertTo-Json -Compress)
    Assert-Equal $r.Status 400 -Msg '多一个键应返回 400'

    # 某字段 33 字符
    $p33 = [ordered]@{}
    foreach ($k in $keys) { $p33[$k] = $basePayload[$k] }
    $p33[$keys[0]] = ('A' * 33)
    $r = Invoke-CurlWebRaw -Method 'POST' -Path '/api/setfru' -Json ($p33 | ConvertTo-Json -Compress)
    Assert-Equal $r.Status 400 -Msg '字段 33 字符应返回 400'

    # asset_tag 为空
    $pempty = [ordered]@{}
    foreach ($k in $keys) { $pempty[$k] = $basePayload[$k] }
    $pempty['asset_tag_string'] = ''
    $r = Invoke-CurlWebRaw -Method 'POST' -Path '/api/setfru' -Json ($pempty | ConvertTo-Json -Compress)
    Assert-Equal $r.Status 400 -Msg 'asset_tag 为空应返回 400'

    # 失败请求不应改变 Mock 的 FRU 状态
    $afterRaw = Get-FruInfo -DeviceId 0
    Assert-Equal (Get-FruFieldValue -Fru $afterRaw -Path @('product', 'serial_number')) 'SUB-SN-1' -Msg 'setfru 失败请求后 serial 未变'
    Assert-Equal (Get-FruFieldValue -Fru $afterRaw -Path @('product', 'asset_tag')) 'ASSET-NEW' -Msg 'setfru 失败请求后 asset_tag 未变'

    # 服务端会话失效真实生效：直接 DELETE /api/session 注销，但本地保留旧 Cookie，模拟「客户端仍持有旧会话」。
    # 保留方式随 transport 而异：curl 的 cookie 在磁盘 jar 里，DELETE 后要写回备份；
    # http 的 cookie 在进程内 CookieContainer 里，DELETE 请求本身不改客户端侧，天然保留（%TEMP% 无 jar）。
    $jarPath = [string]$script:WebCookieJar
    if ($script:HttpTransport -eq 'curl') {
        Assert-Equal ([bool](Test-Path -LiteralPath $jarPath)) $true -Msg '登录后 Cookie jar 应存在'
        $jarBackup = Get-Content -LiteralPath $jarPath -Raw
    }
    $del = Invoke-CurlWebRaw -Method 'DELETE' -Path '/api/session'
    Assert-Equal $del.Status 204 -Msg 'DELETE /api/session 应返回 204'
    if ($script:HttpTransport -eq 'curl') {
        [IO.File]::WriteAllText($jarPath, $jarBackup)
    }
    $rStale = Invoke-CurlWebRaw -Method 'GET' -Path '/api/fru'
    Assert-Equal $rStale.Status 401 -Msg '服务端注销后旧 Cookie 访问 /api/fru 应返回 401'

    # 重新登录，继续验证本地清理路径
    $mode = Connect-FruSession -Base $MockBase -User admin -Pass admin
    Assert-Equal $mode 'Web' -Msg '服务端注销 401 后可重新登录'

    # 会话失效：Disconnect-HdmWeb（清空本地 Cookie jar）后再次访问 → 401
    Disconnect-HdmWeb
    $r2 = Invoke-CurlWebRaw -Method 'GET' -Path '/api/fru'
    Assert-Equal $r2.Status 401 -Msg 'Disconnect 后访问 /api/fru 应返回 401'
} finally {
    Stop-Mock
}

# ==== 3. 入口脚本子进程：Show -Json / Set -Force ====
Start-Mock -AuthMode Basic
try {
    $show = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-Json')
    Assert-Equal $show.ExitCode 0 -Msg "Show -Json 子进程退出码（输出：$($show.Output)）"
    $arr = @(Get-JsonArrayFromOutput -Text $show.Output)
    Assert-Equal ($arr.Count -ge 1) $true -Msg 'Show -Json 应输出非空 JSON 数组'
    Assert-Equal (Get-FruFieldValue -Fru $arr[0] -Path @('product', 'serial_number')) 'MOCK-SN-0' -Msg 'Show -Json 首设备序列号'

    $set = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Set', '-DeviceId', '0', '-Set', 'product_serial_number=SUB-SN-1', '-Force')
    Assert-Equal $set.ExitCode 0 -Msg "Set -Force 子进程退出码（输出：$($set.Output)）"

    # lib 回读确认已改
    Connect-HDM -Base $MockBase -User admin -Pass admin
    $mode = Connect-FruSession -Base $MockBase -User admin -Pass admin
    Assert-Equal $mode 'Web'
    $fru = Get-FruInfo -DeviceId 0
    Assert-Equal (Get-FruFieldValue -Fru $fru -Path @('product', 'serial_number')) 'SUB-SN-1' -Msg '子进程 Set 后 lib 回读应为 SUB-SN-1'
    Disconnect-HdmWeb
} finally {
    Stop-Mock
}

# ==== 3b. 入口脚本 Show（Web 模式 + 启用网页会话缓存）：退出时不得注销服务端会话，且清掉本次 cookie jar ====
# P1 修复的端到端覆盖：H3C-FRU.ps1 的 finally 是 Disconnect-HdmWeb -KeepSession，
# 缓存里有 web 段时必须跳过 DELETE /api/session，但 %TEMP% 里的明文 jar 仍需删除。
# 本用例显式清空 H3C_NO_SESSION_CACHE（否则缓存关闭，-KeepSession 会正常注销），并给独立缓存文件。
$cacheShow = Join-Path $env:TEMP ('h3c-fru-show-cache-' + [guid]::NewGuid().ToString('N') + '.json')
$envSessionCacheBefore = $env:H3C_SESSION_CACHE
$envNoSessionCacheBefore = $env:H3C_NO_SESSION_CACHE
$env:H3C_SESSION_CACHE = $cacheShow
Remove-Item Env:\H3C_NO_SESSION_CACHE -ErrorAction SilentlyContinue
$jarPattern = Join-Path ([IO.Path]::GetTempPath()) 'h3c-web-cookies-*.txt'
$jarsBefore = @(Get-ChildItem -Path $jarPattern -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName)
Start-Mock -AuthMode Basic
try {
    $delBefore = ([regex]::Matches((Get-MockLog), '(?m)^DELETE /api/session ')).Count
    $showCached = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-Json')
    Assert-Equal $showCached.ExitCode 0 -Msg "3b：Show -Json（启用网页会话缓存）子进程退出码（输出：$($showCached.Output)）"
    $delAfter = ([regex]::Matches((Get-MockLog), '(?m)^DELETE /api/session ')).Count
    Assert-Equal $delAfter $delBefore -Msg "3b：启用网页会话缓存时 Show 退出不得注销服务端会话（新增 DELETE /api/session：$($delAfter - $delBefore) 条）"

    $jarsAfter = @(Get-ChildItem -Path $jarPattern -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName)
    $leftJars = @($jarsAfter | Where-Object { $jarsBefore -notcontains $_ })
    Assert-Equal $leftJars.Count 0 -Msg ("3b：本次运行的 %TEMP% cookie jar 应已删除（残留：{0}）" -f ($leftJars -join '; '))
    Assert-Equal (Test-Path -LiteralPath $cacheShow) $true -Msg '3b：网页会话缓存 web 段应已落盘（-KeepSession 跳过注销的前提）'
} finally {
    Stop-Mock
    Remove-Item -Force $cacheShow -ErrorAction SilentlyContinue
    if ($null -ne $envSessionCacheBefore) { $env:H3C_SESSION_CACHE = $envSessionCacheBefore } else { Remove-Item Env:\H3C_SESSION_CACHE -ErrorAction SilentlyContinue }
    if ($null -ne $envNoSessionCacheBefore) { $env:H3C_NO_SESSION_CACHE = $envNoSessionCacheBefore } else { Remove-Item Env:\H3C_NO_SESSION_CACHE -ErrorAction SilentlyContinue }
}

# ==== 4. Bmc（中科可控 XorcoreBMC）品牌识别 + Show + 只读字段 ====
Start-Mock -AuthMode Basic -FruGen Bmc
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    $vendor = Get-BmcVendor
    Assert-Equal $vendor.Vendor 'Xorcore' -Msg 'Bmc 机型应识别为 Xorcore'
    Assert-Equal $vendor.FruInfoPath '/redfish/v1/Systems/1/FruInfo' -Msg 'FruInfoPath 应指向 Systems/1/FruInfo'

    $mode = Connect-FruSession -Base $MockBase -User admin -Pass admin
    Assert-Equal $mode 'RedfishBmc' -Msg 'Connect-FruSession 应返回 RedfishBmc'

    # Redfish 优先：命中 Redfish 品牌后不得再请求 /api/fru（中科可控设备无私有 Web FRU 路由）
    # 先保证日志有效，再断言 /api/fru 命中为 0，避免日志为空导致空过
    $logAfterSession = Get-MockLog
    Assert-Equal ([bool]$logAfterSession.Trim()) $true -Msg 'Xorcore 会话建立后 Mock 日志应非空'
    Assert-Equal ([bool]($logAfterSession -match 'GET /redfish/v1/Systems/1')) $true -Msg "Xorcore 日志应包含 GET /redfish/v1/Systems/1（实际：$logAfterSession）"
    $apiFruHits = ([regex]::Matches($logAfterSession, '(?m)^GET /api/fru\b')).Count
    Assert-Equal $apiFruHits 0 -Msg "Xorcore 会话建立后不应请求 GET /api/fru（实际：$apiFruHits）"

    $frus = @(Get-FruInfo)
    Assert-Equal $frus.Count 1 -Msg 'Bmc Get-FruInfo 应返回 1 台设备'
    Assert-Equal (Get-FruFieldValue -Fru $frus[0] -Path @('chassis', 'part_number')) 'MOCK-BMC-CHASSIS-PN' -Msg 'Bmc chassis.part_number'
    Assert-Equal (Get-FruFieldValue -Fru $frus[0] -Path @('chassis', 'serial_number')) 'MOCK-BMC-CHASSIS-SN' -Msg 'Bmc chassis.serial_number'
    Assert-Equal (Get-FruFieldValue -Fru $frus[0] -Path @('board', 'manufacturer')) 'Sugon' -Msg 'Bmc board.manufacturer'
    Assert-Equal (Get-FruFieldValue -Fru $frus[0] -Path @('board', 'product_name')) 'MOCK-BMC-BOARD' -Msg 'Bmc board.product_name'
    Assert-Equal (Get-FruFieldValue -Fru $frus[0] -Path @('board', 'serial_number')) 'MOCK-BMC-BOARD-SN' -Msg 'Bmc board.serial_number'
    Assert-Equal (Get-FruFieldValue -Fru $frus[0] -Path @('board', 'part_number')) 'MOCK-BMC-BOARD-PN' -Msg 'Bmc board.part_number'
    Assert-Equal (Get-FruFieldValue -Fru $frus[0] -Path @('product', 'manufacturer')) 'Sugon' -Msg 'Bmc product.manufacturer'
    Assert-Equal (Get-FruFieldValue -Fru $frus[0] -Path @('product', 'product_name')) 'MOCK-BMC-PRODUCT' -Msg 'Bmc product.product_name'
    Assert-Equal (Get-FruFieldValue -Fru $frus[0] -Path @('product', 'part_number')) 'MOCK-BMC-PRODUCT-PN' -Msg 'Bmc product.part_number'
    Assert-Equal (Get-FruFieldValue -Fru $frus[0] -Path @('product', 'product_version')) 'V2.0' -Msg 'Bmc product.product_version'
    Assert-Equal (Get-FruFieldValue -Fru $frus[0] -Path @('product', 'serial_number')) 'MOCK-BMC-SN' -Msg 'Bmc product.serial_number'
    Assert-Equal (Get-FruFieldValue -Fru $frus[0] -Path @('product', 'asset_tag')) 'N/A' -Msg 'Bmc product.asset_tag 初始值'
    Assert-Equal (Get-FruFieldValue -Fru $frus[0] -Path @('product', 'configuration_model')) '' -Msg 'Bmc product.configuration_model'

    $writable = @(Get-FruWritableKeys)
    Assert-Equal $writable @('asset_tag') -Msg 'Bmc 仅 asset_tag 可写'
} finally {
    Stop-Mock
}

# ==== 4b. BmcNoOem（无 Oem.BMC.Fru 指针，FruInfo 结构仍可用）====
Start-Mock -AuthMode Basic -FruGen BmcNoOem
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    $vendor = Get-BmcVendor
    Assert-Equal $vendor.Vendor 'Xorcore' -Msg 'BmcNoOem 应通过 FruInfo 结构识别为 Xorcore'
    Assert-Equal $vendor.FruInfoPath '/redfish/v1/Systems/1/FruInfo' -Msg 'BmcNoOem FruInfoPath 应回退到 Systems/1/FruInfo'

    $mode = Connect-FruSession -Base $MockBase -User admin -Pass admin
    Assert-Equal $mode 'RedfishBmc' -Msg 'BmcNoOem Connect-FruSession 应返回 RedfishBmc'

    $logAfterSession = Get-MockLog
    Assert-Equal ([bool]$logAfterSession.Trim()) $true -Msg 'BmcNoOem 会话建立后 Mock 日志应非空'
    Assert-Equal ([bool]($logAfterSession -match 'GET /redfish/v1/Systems/1')) $true -Msg "BmcNoOem 日志应包含 GET /redfish/v1/Systems/1（实际：$logAfterSession）"
    $apiFruHits = ([regex]::Matches($logAfterSession, '(?m)^GET /api/fru\b')).Count
    Assert-Equal $apiFruHits 0 -Msg "BmcNoOem 会话建立后不应请求 GET /api/fru（实际：$apiFruHits）"

    # Show 能读出 13 字段
    $show = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-Json')
    Assert-Equal $show.ExitCode 0 -Msg "BmcNoOem Show -Json 子进程退出码（输出：$($show.Output)）"
    $arr = @(Get-JsonArrayFromOutput -Text $show.Output)
    Assert-Equal $arr.Count 1 -Msg 'BmcNoOem Show -Json 应输出 1 台设备'
    $present = 0
    foreach ($key in $script:FruFields.Keys) {
        if ($null -ne (Get-FruFieldValue -Fru $arr[0] -Path $script:FruFields[$key].Path)) { $present++ }
    }
    Assert-Equal $present 13 -Msg "BmcNoOem Show 应读出 13 字段（实际：$present）"

    # 写 asset_tag 成功且 ETag 递增
    $fru = Get-FruInfo -DeviceId 0
    $etagBefore = Get-SystemsEtag
    $null = Set-FruInfo -Fru $fru -Changes @{ asset_tag = 'NOOEM-ASSET-1' }
    $after = Get-FruInfo -DeviceId 0
    Assert-Equal (Get-FruFieldValue -Fru $after -Path @('product', 'asset_tag')) 'NOOEM-ASSET-1' -Msg 'BmcNoOem 写 asset_tag 后回读'
    $etagAfter = Get-SystemsEtag
    Assert-Equal ($etagAfter -ne $etagBefore) $true -Msg "BmcNoOem PATCH 成功后 ETag 应递增（前：$etagBefore，后：$etagAfter）"
} finally {
    Stop-Mock
}

# ==== 5. Bmc 写资产标签（ETag 变化）+ 只读字段拒绝 + 空值拒绝 ====
Start-Mock -AuthMode Basic -FruGen Bmc
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    $null = Connect-FruSession -Base $MockBase -User admin -Pass admin
    $etagBefore = Get-SystemsEtag
    Assert-Equal ([bool]($etagBefore -match '^W/"\d+"$')) $true -Msg ('Systems/1 应带 W/"<版本>" ETag（实际：' + $etagBefore + '）')

    $fru = Get-FruInfo -DeviceId 0
    # 用当前 13 字段构造 payload，再仅改 asset_tag，避免其它字段校验失败
    $payload = New-FruPayload -Fru $fru
    $payload['asset_tag_string'] = 'NEW-ASSET-01'
    $null = Set-FruInfo -Fru $fru -Changes @{ asset_tag = $payload['asset_tag_string'] }

    $after = Get-FruInfo -DeviceId 0
    Assert-Equal (Get-FruFieldValue -Fru $after -Path @('product', 'asset_tag')) 'NEW-ASSET-01' -Msg 'Bmc 写资产标签后回读'
    $etagAfter = Get-SystemsEtag
    Assert-Equal ($etagAfter -ne $etagBefore) $true -Msg 'Bmc PATCH 成功后 ETag 应变化'

    # 只读字段拒绝：不应向服务端发出 PATCH
    $patchCountBefore = ([regex]::Matches((Get-MockLog), 'PATCH /redfish/v1/Systems/1')).Count
    $threw = $false
    try { $null = Set-FruInfo -Fru $after -Changes @{ product_manufacturer = 'HACK' } } catch {
        $threw = $true
        Assert-Equal ($_.Exception.Message -match '仅支持修改资产标签|只读') $true -Msg '只读字段错误消息应说明仅资产标签可写'
    }
    Assert-Equal $threw $true -Msg 'Bmc 修改只读字段应抛错'
    $patchCountAfter = ([regex]::Matches((Get-MockLog), 'PATCH /redfish/v1/Systems/1')).Count
    Assert-Equal $patchCountAfter $patchCountBefore -Msg '只读字段拒绝时不应发出 PATCH'

    # 空资产标签拒绝
    $threw = $false
    try { $null = Set-FruInfo -Fru $after -Changes @{ asset_tag = '' } } catch {
        $threw = $true
        Assert-Equal ($_.Exception.Message -match '资产标签') $true -Msg '空 asset_tag 错误消息应含"资产标签"'
    }
    Assert-Equal $threw $true -Msg 'Bmc 空 asset_tag 应抛错'
} finally {
    Stop-Mock
}

# ==== 6. Bmc 32 字节限制（34 ASCII / 12 汉字拒绝，32 ASCII 成功） ====
Start-Mock -AuthMode Basic -FruGen Bmc
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    $null = Connect-FruSession -Base $MockBase -User admin -Pass admin
    $fru = Get-FruInfo -DeviceId 0

    $threw = $false
    try { $null = Set-FruInfo -Fru $fru -Changes @{ asset_tag = ('A' * 34) } } catch {
        $threw = $true
        Assert-Equal ($_.Exception.Message -match '32') $true -Msg '34 ASCII 错误消息应含 32'
    }
    Assert-Equal $threw $true -Msg '34 ASCII 应抛错'

    $threw = $false
    try { $null = Set-FruInfo -Fru $fru -Changes @{ asset_tag = ('汉' * 12) } } catch {
        $threw = $true
        Assert-Equal ($_.Exception.Message -match '32') $true -Msg '12 汉字错误消息应含 32'
    }
    Assert-Equal $threw $true -Msg '12 汉字（36 字节）应抛错'

    $boundary = ('A' * 32)
    $null = Set-FruInfo -Fru $fru -Changes @{ asset_tag = $boundary }
    $after = Get-FruInfo -DeviceId 0
    Assert-Equal (Get-FruFieldValue -Fru $after -Path @('product', 'asset_tag')) $boundary -Msg '32 ASCII 边界值应写入成功'
} finally {
    Stop-Mock
}

# ==== 7. Bmc 412 自动重试：首次合法 PATCH 故意 412，客户端重试一次后成功 ====
Start-Mock -AuthMode Basic -FruGen Bmc -FailFirstFruPatch412
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    $null = Connect-FruSession -Base $MockBase -User admin -Pass admin
    $fru = Get-FruInfo -DeviceId 0
    $null = Set-FruInfo -Fru $fru -Changes @{ asset_tag = 'RETRY-OK' }
    $after = Get-FruInfo -DeviceId 0
    Assert-Equal (Get-FruFieldValue -Fru $after -Path @('product', 'asset_tag')) 'RETRY-OK' -Msg '412 后自动重试应最终写入成功'
    $log = Get-MockLog
    $patchCount = ([regex]::Matches($log, 'PATCH /redfish/v1/Systems/1')).Count
    Assert-Equal $patchCount 2 -Msg "首次 412 后应重试一次（实际 PATCH 次数：$patchCount）"
} finally {
    Stop-Mock
}

# ==== 8. Bmc 入口脚本：Show -Json / Show 文本 ====
Start-Mock -AuthMode Basic -FruGen Bmc
try {
    $show = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show', '-Json')
    Assert-Equal $show.ExitCode 0 -Msg "Bmc Show -Json 子进程退出码（输出：$($show.Output)）"
    $arr = @(Get-JsonArrayFromOutput -Text $show.Output)
    Assert-Equal $arr.Count 1 -Msg 'Bmc Show -Json 应输出 1 台设备'
    Assert-Equal (Get-FruFieldValue -Fru $arr[0] -Path @('chassis', 'part_number')) 'MOCK-BMC-CHASSIS-PN' -Msg 'Bmc JSON chassis.part_number'
    Assert-Equal (Get-FruFieldValue -Fru $arr[0] -Path @('board', 'serial_number')) 'MOCK-BMC-BOARD-SN' -Msg 'Bmc JSON board.serial_number'
    Assert-Equal (Get-FruFieldValue -Fru $arr[0] -Path @('product', 'product_version')) 'V2.0' -Msg 'Bmc JSON product.product_version'
    Assert-Equal (Get-FruFieldValue -Fru $arr[0] -Path @('product', 'asset_tag')) 'N/A' -Msg 'Bmc JSON product.asset_tag'

    $showText = Invoke-FruScript @('-Base', $MockBase, '-User', 'admin', '-Pass', 'admin', '-Action', 'Show')
    Assert-Equal $showText.ExitCode 0 -Msg "Bmc Show 文本子进程退出码（输出：$($showText.Output)）"
    $lines = @($showText.Output -split "\r?\n" | Where-Object { $_.Trim().Length -gt 0 })
    Assert-Equal (@($lines).Count -ge 1) $true -Msg 'Bmc Show 文本应非空'
    Assert-Equal ($lines[0] -match 'XorcoreBMC') $true -Msg "Bmc Show 文本首行应含 XorcoreBMC（实际：$($lines[0])）"
} finally {
    Stop-Mock
}

# ==== 9. Unknown：两种 FRU 接口均不可用 ====
Start-Mock -AuthMode Basic -FruGen Unknown
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    $vendor = Get-BmcVendor
    Assert-Equal $vendor.Vendor 'Unknown' -Msg 'Unknown 机型品牌判定'

    $threw = $false
    $msg = ''
    try { $null = Connect-FruSession -Base $MockBase -User admin -Pass admin } catch { $threw = $true; $msg = $_.Exception.Message }
    Assert-Equal $threw $true -Msg 'Unknown 机型 Connect-FruSession 应抛错'
    Assert-Equal ($msg -match '该设备不支持 /api/fru') $true -Msg "Unknown 错误信息应说明 /api/fru 不可用（实际：$msg）"
} finally {
    Stop-Mock
}

# ==== 9b. FruInfo 返回 200 但结构残缺：品牌判 Unknown，Connect-FruSession 抛错说明结构不可用 ====
Start-Mock -AuthMode Basic -FruGen BmcMalformed
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin
    $vendor = Get-BmcVendor
    Assert-Equal $vendor.Vendor 'Unknown' -Msg 'FruInfo 结构残缺时品牌应为 Unknown'
    Assert-Equal $vendor.FruInfoPath $null -Msg 'FruInfo 结构残缺时不应设置 FruInfoPath'

    $script:FruAuthMode = $null
    $threw = $false
    $msg = ''
    try { $null = Connect-FruSession -Base $MockBase -User admin -Pass admin } catch { $threw = $true; $msg = $_.Exception.Message }
    Assert-Equal $threw $true -Msg 'FruInfo 结构残缺时 Connect-FruSession 应抛错'
    Assert-Equal ($msg -match 'FruInfo 资源结构不可用') $true -Msg "错误消息应说明 FruInfo 结构不可用（实际：$msg）"
    Assert-Equal ($script:FruAuthMode -ne 'RedfishBmc') $true -Msg 'FruInfo 结构残缺时不得置为 RedfishBmc'
} finally {
    Stop-Mock
    $script:FruAuthMode = $null
}

Write-Output 'PASS: test-fru.ps1 全部通过'
