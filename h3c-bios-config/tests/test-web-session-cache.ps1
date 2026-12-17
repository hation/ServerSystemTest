# tests/test-web-session-cache.ps1
# Task 2.3 测试：网页会话缓存（cookie jar + CSRF）加密落盘与下次连接复用
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-web-session-cache.ps1
#
# 覆盖：
#   1. 写入：Connect-HdmWeb 成功后 sessions.json 出现 web.cookieJarDpapi / web.csrfDpapi / web.expiresUtc，
#      且文件不含明文 Cookie 名/值、明文 CSRF、password
#   2. 复用：再调 Connect-HdmWeb 不再 gettoken / secure_session，只做一次 GET /api/fru 探活
#   3. 过期：expiresUtc 改成过去时间 → 重新完整登录并覆盖为新值
#   4. 损坏：cookieJarDpapi 改成随机 Base64 → 解密失败 → 回退完整登录（不抛异常、不探活）
#   5. 开关：H3C_NO_SESSION_CACHE=1/true、-NoSessionCache 时不读不写 web 段
#   6. 隔离：不同用户条目互不复用（换账号必须完整登录）
#   7. 失效判定（T2.4）：探活 401 / 200+HTML 登录页 / 200+{"ok":-1} 都判失效 → 删除 web 段 → 只完整登录一次
#   8. TTL：条目级 expiresUtc（token 段）早于 web.expiresUtc 时以早者为准 → 已过期就不复用
#   9. 脏数据：条目 user 字段与当前账号不一致 → 不复用（防串账号）
#  10. P2-5：token 段重登后仍保留原有 web 段（不因整体覆盖而丢会话）
#  13. -KeepSession：不注销服务端会话（无 DELETE /api/session），web 段保留，本地 cookie jar/CSRF 清空
#  14. 默认行为不变：不带 -KeepSession 仍正常注销，且缓存 web 段随之移除
#  15. 缓存关闭（H3C_NO_SESSION_CACHE=1）时 -KeepSession 不生效，仍正常注销
#  16. 端到端：Connect-HDM → Connect-HdmWeb → Disconnect-HdmWeb -KeepSession → 重连免网页登录
#  17. T3.3 传输内化：H3C_HTTP_TRANSPORT=http 时网页会话改用进程内 CookieContainer（%TEMP% 不产生 jar），
#      缓存条目与 curl 传输双向兼容（http 写的条目切回 curl 仍能复用）
#  18. 回归：多条 cookie 逐对还原（P1-1）、Set-Cookie 缺 Path 时补成根 /（P1-2）
#  19. 接线级回归：mock 下发不带 Path 的 Set-Cookie（-WebCookieNoPath），验证收包确实走 Add-HdmWebSetCookie

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'test-helpers.ps1')
. (Join-Path $PSScriptRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\H3C-Redfish-Lib.ps1')

$MockBase = Get-TestMockBase
$cache = Join-Path $env:TEMP ('h3c-web-cache-' + [guid]::NewGuid().ToString('N') + '.json')
$cacheOff = Join-Path $env:TEMP ('h3c-web-cache-off-' + [guid]::NewGuid().ToString('N') + '.json')
$prevSessionCacheEnv = $env:H3C_SESSION_CACHE
$env:H3C_SESSION_CACHE = $cache
Remove-Item Env:\H3C_NO_SESSION_CACHE -ErrorAction SilentlyContinue

# T3.4 起库的默认传输已切成 http；本文件主体用例（1~16）以 curl 实现的磁盘 cookie jar 为参照语义
# （「登录后活动 jar 文件存在」「-KeepSession 后 jar 已删除」这类断言只对 curl 成立），
# 所以这里显式固定 curl，不依赖默认值；http 传输的对等性由用例 17/18/19 显式切换覆盖。
$prevTransportMain = $env:H3C_HTTP_TRANSPORT
$env:H3C_HTTP_TRANSPORT = 'curl'

# P2-4：$script:HdmWebCacheDisabled 初值改为 $true（未初始化 = 不缓存）。
# 本测试直接调用 Connect-HdmWeb（不经过 Connect-HDM），所以显式模拟「Connect-HDM 已算出本次可缓存」。
$script:HdmWebCacheDisabled = $false

function Get-MockLogLines {
    return @(Get-Content -LiteralPath $script:MockLogFile -Encoding UTF8 -ErrorAction SilentlyContinue)
}

function Count-MockLog {
    param([string]$Pattern)
    return @(Get-MockLogLines | Where-Object { $_ -match $Pattern }).Count
}

function Get-WebField([string]$Key, [string]$Name, [string]$Path = $cache) {
    $c = Get-HdmSessionCache -Path $Path
    if (-not $c.Entries.ContainsKey($Key)) { return $null }
    $web = Get-JsonPropertyValue -Object $c.Entries[$Key] -Name 'web'
    if ($null -eq $web) { return $null }
    return (Get-JsonPropertyValue -Object $web -Name $Name)
}

function Set-WebField([string]$Key, [string]$Name, $Value, [string]$Path = $cache) {
    $c = Get-HdmSessionCache -Path $Path
    $entry = $c.Entries[$Key]
    $web = Get-JsonPropertyValue -Object $entry -Name 'web'
    Set-HdmJsonProperty -Object $web -Name $Name -Value $Value
    Set-HdmSessionCacheEntry $Key $entry -Path $Path
}

function Set-EntryField([string]$Key, [string]$Name, $Value, [string]$Path = $cache) {
    $c = Get-HdmSessionCache -Path $Path
    $entry = $c.Entries[$Key]
    Set-HdmJsonProperty -Object $entry -Name $Name -Value $Value
    Set-HdmSessionCacheEntry $Key $entry -Path $Path
}

function Get-EntryField([string]$Key, [string]$Name, [string]$Path = $cache) {
    $c = Get-HdmSessionCache -Path $Path
    if (-not $c.Entries.ContainsKey($Key)) { return $null }
    return (Get-JsonPropertyValue -Object $c.Entries[$Key] -Name $Name)
}

function Get-TempJarCount {
    return @(Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Filter 'h3c-web-cookies-*.txt' -ErrorAction SilentlyContinue).Count
}

$keyAdmin = Get-HdmSessionCacheKey -Base $MockBase -User 'admin'

# ===== 1) 写入 + 2) 复用（同一 mock 进程内会话仍有效）=====
Start-Mock -FruGen Legacy
try {
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:FruAuthMode 'Web' -Msg '首次网页登录应成功'
    $csrf1 = [string]$script:CsrfToken
    Assert-Equal (-not [string]::IsNullOrEmpty($csrf1)) $true -Msg '首次网页登录应拿到 CSRF'

    # 1) web 段三字段齐全
    Assert-Equal (-not [string]::IsNullOrEmpty([string](Get-WebField $keyAdmin 'cookieJarDpapi'))) $true -Msg 'sessions.json 应含 web.cookieJarDpapi'
    Assert-Equal (-not [string]::IsNullOrEmpty([string](Get-WebField $keyAdmin 'csrfDpapi'))) $true -Msg 'sessions.json 应含 web.csrfDpapi'
    $exp1 = [string](Get-WebField $keyAdmin 'expiresUtc')
    Assert-Equal (Test-HdmUtcNotExpired $exp1) $true -Msg 'web.expiresUtc 应为未来时间'
    Assert-Equal (ConvertFrom-HdmProtectedToken ([string](Get-WebField $keyAdmin 'csrfDpapi'))) $csrf1 -Msg 'web.csrfDpapi 应可解回明文 CSRF'
    $jarBytes = ConvertFrom-HdmProtectedBytes ([string](Get-WebField $keyAdmin 'cookieJarDpapi'))
    Assert-Equal ($null -ne $jarBytes -and $jarBytes.Length -gt 0) $true -Msg 'web.cookieJarDpapi 应可解回 cookie jar 字节'
    Assert-Equal (([Text.Encoding]::UTF8.GetString($jarBytes)) -match 'QSESSIONID') $true -Msg '解回的 jar 应含 mock 下发的 Cookie'
    # 明文泄露自查
    $raw = [IO.File]::ReadAllText($cache)
    Assert-Equal ($raw -match 'QSESSIONID') $false -Msg 'sessions.json 不得出现 Cookie 名（明文 Cookie jar）'
    Assert-Equal ($raw -match [regex]::Escape($csrf1)) $false -Msg 'sessions.json 不得出现明文 CSRF'
    Assert-Equal ($raw -match 'password') $false -Msg 'sessions.json 不得出现 password'

    # 2) 复用：清进程内状态后重连，只应发生一次 /api/fru 探活
    $gettokenBefore = Count-MockLog '^GET /api/gettoken '
    $secBefore = Count-MockLog '^POST /api/secure_session '
    $fruBefore = Count-MockLog '^GET /api/fru '
    Assert-Equal $gettokenBefore 1 -Msg '首次登录应请求一次 gettoken'
    Assert-Equal $secBefore 1 -Msg '首次登录应请求一次 secure_session'
    $script:CsrfToken = $null
    $script:FruAuthMode = 'None'
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal (Count-MockLog '^GET /api/gettoken ') $gettokenBefore -Msg '复用命中不应再请求 gettoken'
    Assert-Equal (Count-MockLog '^POST /api/secure_session ') $secBefore -Msg '复用命中不应再请求 secure_session'
    Assert-Equal (Count-MockLog '^GET /api/fru ') ($fruBefore + 1) -Msg '复用命中应只做一次 /api/fru 探活'
    Assert-Equal $script:FruAuthMode 'Web' -Msg '复用命中应设 FruAuthMode=Web'
    Assert-Equal (-not [string]::IsNullOrEmpty([string]$script:CsrfToken)) $true -Msg '复用命中应有 CSRF'

    # 3) 过期：expiresUtc 改成过去 → 重新完整登录并覆盖
    Set-WebField $keyAdmin 'expiresUtc' ((Get-Date).AddMinutes(-1).ToUniversalTime().ToString('o'))
    $gettokenBefore = Count-MockLog '^GET /api/gettoken '
    $fruBefore = Count-MockLog '^GET /api/fru '
    $script:CsrfToken = $null
    $script:FruAuthMode = 'None'
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal (Count-MockLog '^GET /api/gettoken ') ($gettokenBefore + 1) -Msg '过期条目应重新 gettoken'
    Assert-Equal (Count-MockLog '^GET /api/fru ') $fruBefore -Msg '过期条目不应探活'
    Assert-Equal $script:FruAuthMode 'Web'
    $exp2 = [string](Get-WebField $keyAdmin 'expiresUtc')
    Assert-Equal (Test-HdmUtcNotExpired $exp2) $true -Msg '过期后应覆盖为新的 expiresUtc'

    # 4) 损坏：cookieJarDpapi 改成随机 Base64 → 解密失败 → 回退完整登录（不抛异常、不探活）
    $junk = [Convert]::ToBase64String([byte[]](1..32))
    Set-WebField $keyAdmin 'cookieJarDpapi' $junk
    Set-WebField $keyAdmin 'expiresUtc' ((Get-Date).AddMinutes(10).ToUniversalTime().ToString('o'))
    $gettokenBefore = Count-MockLog '^GET /api/gettoken '
    $fruBefore = Count-MockLog '^GET /api/fru '
    $script:CsrfToken = $null
    $script:FruAuthMode = 'None'
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal (Count-MockLog '^GET /api/gettoken ') ($gettokenBefore + 1) -Msg '坏密文应回退完整登录'
    Assert-Equal (Count-MockLog '^GET /api/fru ') $fruBefore -Msg '坏密文在探活前就应失败'
    Assert-Equal $script:FruAuthMode 'Web' -Msg '坏密文回退后登录仍应成功'
    $jarFixed = ConvertFrom-HdmProtectedBytes ([string](Get-WebField $keyAdmin 'cookieJarDpapi'))
    Assert-Equal ($null -ne $jarFixed -and $jarFixed.Length -gt 0) $true -Msg '坏密文应被新值覆盖'
} finally { Stop-Mock }

# ===== 5) 开关：H3C_NO_SESSION_CACHE / -NoSessionCache 时不读不写 =====
$env:H3C_SESSION_CACHE = $cacheOff
Start-Mock -FruGen Legacy
try {
    $env:H3C_NO_SESSION_CACHE = '1'
    $script:FruAuthMode = 'None'
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:FruAuthMode 'Web' -Msg '缓存关闭时登录仍应成功'
    Assert-Equal (Test-Path -LiteralPath $cacheOff) $false -Msg 'H3C_NO_SESSION_CACHE=1 时不应写 sessions.json'

    $env:H3C_NO_SESSION_CACHE = 'TRUE'
    $gettokenBefore = Count-MockLog '^GET /api/gettoken '
    $script:FruAuthMode = 'None'
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal (Count-MockLog '^GET /api/gettoken ') ($gettokenBefore + 1) -Msg 'H3C_NO_SESSION_CACHE=TRUE 时不应复用'
    Assert-Equal (Test-Path -LiteralPath $cacheOff) $false -Msg 'H3C_NO_SESSION_CACHE=TRUE 时不应写 sessions.json'

    Remove-Item Env:\H3C_NO_SESSION_CACHE -ErrorAction SilentlyContinue
    $gettokenBefore = Count-MockLog '^GET /api/gettoken '
    $script:FruAuthMode = 'None'
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin -NoSessionCache
    Assert-Equal (Count-MockLog '^GET /api/gettoken ') ($gettokenBefore + 1) -Msg '-NoSessionCache 时不应复用'
    Assert-Equal (Test-Path -LiteralPath $cacheOff) $false -Msg '-NoSessionCache 时不应写 sessions.json'

    # 开关恢复后应正常写盘（证明上面"不写"是开关生效，而不是功能没生效）
    $script:FruAuthMode = 'None'
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    $keyOff = Get-HdmSessionCacheKey -Base $MockBase -User 'admin'
    Assert-Equal (-not [string]::IsNullOrEmpty([string](Get-WebField $keyOff 'cookieJarDpapi' $cacheOff))) $true -Msg '开关恢复后应写入 web 段'
} finally { Stop-Mock }

# ===== 6) 隔离：换账号必须完整登录，不复用别人的条目 =====
$env:H3C_SESSION_CACHE = $cache
Start-Mock -User ops -Pass ops
try {
    $keyOps = Get-HdmSessionCacheKey -Base $MockBase -User 'ops'
    Assert-Equal ($keyAdmin -ne $keyOps) $true -Msg '不同用户的缓存 key 应不同'
    $adminWeb = Get-WebField $keyAdmin 'cookieJarDpapi'
    Assert-Equal (-not [string]::IsNullOrEmpty([string]$adminWeb)) $true -Msg '换账号前 admin 的 web 段应存在'
    $gettokenBefore = Count-MockLog '^GET /api/gettoken '
    $fruBefore = Count-MockLog '^GET /api/fru '
    $script:CsrfToken = $null
    $script:FruAuthMode = 'None'
    Connect-HdmWeb -Base $MockBase -User ops -Pass ops
    Assert-Equal (Count-MockLog '^GET /api/gettoken ') ($gettokenBefore + 1) -Msg '换账号必须完整登录'
    Assert-Equal (Count-MockLog '^GET /api/fru ') $fruBefore -Msg '换账号不应复用 admin 的 cookie jar（无探活）'
    Assert-Equal $script:FruAuthMode 'Web' -Msg '换账号登录仍应成功'
    Assert-Equal (-not [string]::IsNullOrEmpty([string](Get-WebField $keyOps 'cookieJarDpapi'))) $true -Msg 'ops 应写入自己的 web 段'
    Assert-Equal ([string](Get-WebField $keyAdmin 'cookieJarDpapi')) $adminWeb -Msg 'ops 登录不应删除/覆盖 admin 的 web 段'
} finally { Stop-Mock }

# ===== 7) 失效判定 - 探活 401：删除 web 段 + 只完整登录一次 =====
$cacheP = Join-Path $env:TEMP ('h3c-web-cache-401-' + [guid]::NewGuid().ToString('N') + '.json')
$env:H3C_SESSION_CACHE = $cacheP
Start-Mock -FruGen Legacy -FruProbeMode 401
try {
    $script:CsrfToken = $null
    $script:FruAuthMode = 'None'
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:FruAuthMode 'Web' -Msg '探活 401 场景：首次完整登录应成功'
    Assert-Equal (-not [string]::IsNullOrEmpty([string](Get-WebField $keyAdmin 'cookieJarDpapi' $cacheP))) $true -Msg '探活 401 场景：首次登录应写入 web 段'

    $gettoken0 = Count-MockLog '^GET /api/gettoken '
    $fru0 = Count-MockLog '^GET /api/fru '
    $reuse = Invoke-HdmWebSessionReuse -Key $keyAdmin -CachePath $cacheP -Base $MockBase -User admin
    Assert-Equal $reuse $false -Msg '探活返回 401 应判会话失效'
    Assert-Equal ([string](Get-WebField $keyAdmin 'cookieJarDpapi' $cacheP)) '' -Msg '探活 401 后 web 段应被删除'

    $script:CsrfToken = $null
    $script:FruAuthMode = 'None'
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal (Count-MockLog '^GET /api/gettoken ') ($gettoken0 + 1) -Msg '失效后只允许重登一次（gettoken 只 +1）'
    Assert-Equal (Count-MockLog '^GET /api/fru ') ($fru0 + 1) -Msg '失效后应恰好探活一次，不得反复重试'
    Assert-Equal $script:FruAuthMode 'Web' -Msg '失效回退后登录应成功'
    Assert-Equal (-not [string]::IsNullOrEmpty([string](Get-WebField $keyAdmin 'cookieJarDpapi' $cacheP))) $true -Msg '重登后应写入新的 web 段'
} finally { Stop-Mock }

# ===== 8) 失效判定 - 探活 200 + HTML 登录页：删除 web 段、无残留临时 jar =====
$cacheH = Join-Path $env:TEMP ('h3c-web-cache-html-' + [guid]::NewGuid().ToString('N') + '.json')
$env:H3C_SESSION_CACHE = $cacheH
Start-Mock -FruGen Legacy -FruProbeMode LoginHtml
try {
    $script:CsrfToken = $null
    $script:FruAuthMode = 'None'
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal (-not [string]::IsNullOrEmpty([string](Get-WebField $keyAdmin 'cookieJarDpapi' $cacheH))) $true -Msg '登录页场景：首次登录应写入 web 段'

    $jarCountBefore = Get-TempJarCount
    # 进入复用前的活动 jar（curl 传输下 Connect-HdmWeb 刚创建的那个）；判失效后它必须被删掉。
    $activeJarBefore = [string]$script:WebCookieJar
    Assert-Equal (Test-Path -LiteralPath $activeJarBefore) $true -Msg '登录页场景：复用前应存在活动 cookie jar（curl 传输）'
    $reuse = Invoke-HdmWebSessionReuse -Key $keyAdmin -CachePath $cacheH -Base $MockBase -User admin
    Assert-Equal $reuse $false -Msg '探活 200 + HTML 登录页应判会话失效'
    # 守两条清理语义（P2 复审）：
    #   ① 不新增：本次为复用写的临时 jar 不得残留；
    #   ② 旧 jar 必须被删除：进入复用前那个（被 $tempJar 覆盖、已失去引用的）活动 jar 也要清掉，
    #      否则会把上一份明文会话 cookie 留在 %TEMP%。一次复用 = 先写 1 个临时 jar、再删 2 个 jar，
    #      净计数必须精确 -1；只断言「不增加」会漏掉孤儿 jar 的回归。
    Assert-Equal (Get-TempJarCount) ($jarCountBefore - 1) -Msg '判失效后 jar 计数应精确 -1（临时 jar 未残留 + 旧活动 jar 已删除）'
    Assert-Equal (Test-Path -LiteralPath $activeJarBefore) $false -Msg '判失效后旧的活动 cookie jar 文件必须已被删除（不得留明文会话残留）'
    Assert-Equal ([string]$script:WebCookieJar) '' -Msg '判失效后脚本态 cookie jar 必须已清空'
    Assert-Equal ([string](Get-WebField $keyAdmin 'cookieJarDpapi' $cacheH)) '' -Msg '登录页判失效后 web 段应被删除'

    $gettokenBefore = Count-MockLog '^GET /api/gettoken '
    $script:CsrfToken = $null
    $script:FruAuthMode = 'None'
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal (Count-MockLog '^GET /api/gettoken ') ($gettokenBefore + 1) -Msg '登录页判失效后应重新完整登录一次'
    Assert-Equal $script:FruAuthMode 'Web' -Msg '登录页场景回退登录应成功'
} finally { Stop-Mock }

# ===== 9) 失效判定 - 探活 200 + {"ok":-1}：判失效（P2-1）=====
$cacheN = Join-Path $env:TEMP ('h3c-web-cache-okneg-' + [guid]::NewGuid().ToString('N') + '.json')
$env:H3C_SESSION_CACHE = $cacheN
Start-Mock -FruGen Legacy -FruProbeMode OkNegative
try {
    $script:CsrfToken = $null
    $script:FruAuthMode = 'None'
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal (-not [string]::IsNullOrEmpty([string](Get-WebField $keyAdmin 'cookieJarDpapi' $cacheN))) $true -Msg 'ok:-1 场景：首次登录应写入 web 段'

    $reuse = Invoke-HdmWebSessionReuse -Key $keyAdmin -CachePath $cacheN -Base $MockBase -User admin
    Assert-Equal $reuse $false -Msg '探活 200 且响应体 {"ok":-1} 应判会话失效'
    Assert-Equal ([string](Get-WebField $keyAdmin 'cookieJarDpapi' $cacheN)) '' -Msg 'ok:-1 判失效后 web 段应被删除'

    $gettokenBefore = Count-MockLog '^GET /api/gettoken '
    $script:CsrfToken = $null
    $script:FruAuthMode = 'None'
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal (Count-MockLog '^GET /api/gettoken ') ($gettokenBefore + 1) -Msg 'ok:-1 判失效后应重新完整登录一次'
} finally { Stop-Mock }

# ===== 10) TTL：条目级 expiresUtc 早于 web.expiresUtc 时以早者为准 =====
$cacheE = Join-Path $env:TEMP ('h3c-web-cache-ttl-' + [guid]::NewGuid().ToString('N') + '.json')
$env:H3C_SESSION_CACHE = $cacheE
Start-Mock -FruGen Legacy
try {
    $script:CsrfToken = $null
    $script:FruAuthMode = 'None'
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal (-not [string]::IsNullOrEmpty([string](Get-WebField $keyAdmin 'cookieJarDpapi' $cacheE))) $true -Msg 'TTL 场景：首次登录应写入 web 段'
    # 只把条目级（token 段）expiresUtc 改成过去，web.expiresUtc 仍是未来
    Set-EntryField $keyAdmin 'expiresUtc' ((Get-Date).AddMinutes(-1).ToUniversalTime().ToString('o')) $cacheE
    Assert-Equal (Test-HdmUtcNotExpired ([string](Get-WebField $keyAdmin 'expiresUtc' $cacheE))) $true -Msg 'TTL 场景：web.expiresUtc 应仍未过期'

    $gettokenBefore = Count-MockLog '^GET /api/gettoken '
    $fruBefore = Count-MockLog '^GET /api/fru '
    $script:CsrfToken = $null
    $script:FruAuthMode = 'None'
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal (Count-MockLog '^GET /api/gettoken ') ($gettokenBefore + 1) -Msg '条目级 expiresUtc 已过期时不应复用 web 段（TTL 取早者）'
    Assert-Equal (Count-MockLog '^GET /api/fru ') $fruBefore -Msg '条目级过期应在探活之前就判失效'
} finally { Stop-Mock }

# ===== 11) 脏数据隔离：条目 user 字段被改 → 不复用（防串账号）=====
$cacheD = Join-Path $env:TEMP ('h3c-web-cache-dirty-' + [guid]::NewGuid().ToString('N') + '.json')
$env:H3C_SESSION_CACHE = $cacheD
Start-Mock -FruGen Legacy
try {
    $script:CsrfToken = $null
    $script:FruAuthMode = 'None'
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal (-not [string]::IsNullOrEmpty([string](Get-WebField $keyAdmin 'cookieJarDpapi' $cacheD))) $true -Msg '脏数据场景：首次登录应写入 web 段'
    Set-EntryField $keyAdmin 'user' 'ops' $cacheD

    $gettokenBefore = Count-MockLog '^GET /api/gettoken '
    $fruBefore = Count-MockLog '^GET /api/fru '
    $script:CsrfToken = $null
    $script:FruAuthMode = 'None'
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal (Count-MockLog '^GET /api/gettoken ') ($gettokenBefore + 1) -Msg '条目 user 与当前账号不一致时不得复用'
    Assert-Equal (Count-MockLog '^GET /api/fru ') $fruBefore -Msg '脏数据应在探活前就被拒'
    Assert-Equal ([string](Get-EntryField $keyAdmin 'user' $cacheD)) 'admin' -Msg '脏数据条目应被删除并按当前账号重写'
} finally { Stop-Mock }

# ===== 12) P2-5：token 段重登后必须保留原有 web 段 =====
$cacheT = Join-Path $env:TEMP ('h3c-web-cache-keepweb-' + [guid]::NewGuid().ToString('N') + '.json')
$env:H3C_SESSION_CACHE = $cacheT
# ProtectedAuthRequired：根服务开放（200）但受保护资源必须 X-Auth-Token=testtoken，
# 伪造的 stale-token 读 /redfish/v1/Systems 必然 401 → 触发 Connect-HDM 重登
Start-Mock -ProtectedAuthRequired -FruGen Legacy
try {
    $script:CsrfToken = $null
    $script:FruAuthMode = 'None'
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    $jarBefore = [string](Get-WebField $keyAdmin 'cookieJarDpapi' $cacheT)
    Assert-Equal (-not [string]::IsNullOrEmpty($jarBefore)) $true -Msg 'P2-5：先建立 web 段'
    # 造一个必然失效的 token 段 → 触发 Connect-HDM 重登（重新 POST Sessions 拿 testtoken）
    Set-EntryField $keyAdmin 'token' (ConvertTo-HdmProtectedToken 'stale-token') $cacheT
    Set-EntryField $keyAdmin 'expiresUtc' ((Get-Date).AddHours(1).ToUniversalTime().ToString('o')) $cacheT
    $script:Token = $null
    $script:AuthMode = $null
    Connect-HDM -Base $MockBase -User admin -Pass admin -SessionCachePath $cacheT
    $tokenAfter = [string](ConvertFrom-HdmProtectedToken ([string](Get-EntryField $keyAdmin 'token' $cacheT)))
    Assert-Equal ($tokenAfter -ne 'stale-token') $true -Msg 'P2-5：失效 token 应触发重登（token 必须换新）'
    Assert-Equal $tokenAfter 'testtoken' -Msg 'P2-5：重登后应写入新 token'
    Assert-Equal ([string](Get-WebField $keyAdmin 'cookieJarDpapi' $cacheT)) $jarBefore -Msg 'P2-5：token 重登不得抹掉同一条目的 web 段'
} finally { Stop-Mock }

# ===== 13) -KeepSession：不注销服务端会话，缓存 web 段保留，本地状态清空 =====
$cacheKeep = Join-Path $env:TEMP ('h3c-web-cache-keep-' + [guid]::NewGuid().ToString('N') + '.json')
$env:H3C_SESSION_CACHE = $cacheKeep
# 用例 12 的 Connect-HDM 留下过 $script:HdmWebCachePath，这里直接调 Connect-HdmWeb，必须先复位
# $script:HdmWebCacheDisabled 同理：Connect-HDM 会按上次连接结论写它，本用例不能依赖用例 12 的遗留状态
$script:HdmWebCachePath = $null
$script:HdmWebCacheDisabled = $false
Start-Mock -FruGen Legacy
try {
    $script:CsrfToken = $null
    $script:FruAuthMode = 'None'
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:FruAuthMode 'Web' -Msg '-KeepSession 场景：首次网页登录应成功'
    $jarKeep = [string]$script:WebCookieJar
    Assert-Equal (-not [string]::IsNullOrEmpty($jarKeep)) $true -Msg '-KeepSession 场景：登录后应有活动 cookie jar'
    Assert-Equal (Test-Path -LiteralPath $jarKeep) $true -Msg '-KeepSession 场景：登录后 %TEMP% cookie jar 应存在'
    Assert-Equal (-not [string]::IsNullOrEmpty([string](Get-WebField $keyAdmin 'csrfDpapi' $cacheKeep))) $true -Msg '-KeepSession 场景：登录后应写入 web 段'

    $delBefore = Count-MockLog '^DELETE /api/session '
    $disconnectThrew = $false
    try { Disconnect-HdmWeb -KeepSession } catch { $disconnectThrew = $true }
    Assert-Equal $disconnectThrew $false -Msg '-KeepSession 场景：Disconnect-HdmWeb -KeepSession 不应抛异常'
    Assert-Equal (Count-MockLog '^DELETE /api/session ') $delBefore -Msg '-KeepSession 时不得注销服务端会话（日志不应出现 DELETE /api/session）'
    Assert-Equal (-not [string]::IsNullOrEmpty([string](Get-WebField $keyAdmin 'cookieJarDpapi' $cacheKeep))) $true -Msg '-KeepSession 后缓存条目 web.cookieJarDpapi 应仍在'
    Assert-Equal (-not [string]::IsNullOrEmpty([string](Get-WebField $keyAdmin 'csrfDpapi' $cacheKeep))) $true -Msg '-KeepSession 后缓存条目 web.csrfDpapi 应仍在'
    Assert-Equal ([string]$script:WebCookieJar) '' -Msg '-KeepSession 后脚本态 cookie jar 必须清空'
    Assert-Equal ([string]$script:CsrfToken) '' -Msg '-KeepSession 后脚本态 CSRF 必须清空'
    Assert-Equal (Test-Path -LiteralPath $jarKeep) $false -Msg '-KeepSession 后 %TEMP% 明文 cookie jar 应已删除'
} finally { Stop-Mock }

# ===== 14) 默认行为不变：不带 -KeepSession 仍正常注销，缓存 web 段随之移除 =====
$cacheNoKeep = Join-Path $env:TEMP ('h3c-web-cache-nokeep-' + [guid]::NewGuid().ToString('N') + '.json')
$env:H3C_SESSION_CACHE = $cacheNoKeep
$script:HdmWebCachePath = $null
$script:HdmWebCacheDisabled = $false
Start-Mock -FruGen Legacy
try {
    $script:CsrfToken = $null
    $script:FruAuthMode = 'None'
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal (-not [string]::IsNullOrEmpty([string](Get-WebField $keyAdmin 'cookieJarDpapi' $cacheNoKeep))) $true -Msg '默认注销场景：登录后应写入 web 段'

    $delBefore = Count-MockLog '^DELETE /api/session '
    Disconnect-HdmWeb
    Assert-Equal (Count-MockLog '^DELETE /api/session ') ($delBefore + 1) -Msg '不带 -KeepSession 时必须注销服务端会话（日志应出现 DELETE /api/session）'
    # 只断言「Get-HdmSessionEntryWeb 为 $null」会恒真：条目整体不存在时它也返回 $null。
    # 本用例只登录过网页会话（条目里没 token 段），删掉 web 段后是空壳条目 → 必须被整条移除，
    # 因此用 Entries.ContainsKey 再确认一次「没有任何遗留空壳」。
    Assert-Equal ($null -eq (Get-HdmSessionEntryWeb -Key $keyAdmin -CachePath $cacheNoKeep)) $true -Msg '注销后缓存条目的 web 段应被移除'
    Assert-Equal ((Get-HdmSessionCache -Path $cacheNoKeep).Entries.ContainsKey($keyAdmin)) $false -Msg '注销后应整条移除空壳条目（避免只剩空壳却让 web 断言恒真）'
} finally { Stop-Mock }

# ===== 15) 缓存关闭（H3C_NO_SESSION_CACHE=1）时 -KeepSession 不保留 =====
$cacheKeepOff = Join-Path $env:TEMP ('h3c-web-cache-keepoff-' + [guid]::NewGuid().ToString('N') + '.json')
$env:H3C_SESSION_CACHE = $cacheKeepOff
$script:HdmWebCachePath = $null
$script:HdmWebCacheDisabled = $false
Start-Mock -FruGen Legacy
try {
    $env:H3C_NO_SESSION_CACHE = '1'
    $script:CsrfToken = $null
    $script:FruAuthMode = 'None'
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:FruAuthMode 'Web' -Msg '缓存关闭场景：网页登录仍应成功'
    Assert-Equal (Test-Path -LiteralPath $cacheKeepOff) $false -Msg '缓存关闭场景：不应写 sessions.json'

    $delBefore = Count-MockLog '^DELETE /api/session '
    Disconnect-HdmWeb -KeepSession
    Assert-Equal (Count-MockLog '^DELETE /api/session ') ($delBefore + 1) -Msg '缓存关闭时 -KeepSession 仍必须注销（无缓存条目可供复用）'
} finally {
    Stop-Mock
    Remove-Item Env:\H3C_NO_SESSION_CACHE -ErrorAction SilentlyContinue
}

# ===== 16) 端到端：写操作后 -KeepSession → 重连免网页登录 =====
$cacheReuse = Join-Path $env:TEMP ('h3c-web-cache-reuse-' + [guid]::NewGuid().ToString('N') + '.json')
$env:H3C_SESSION_CACHE = $cacheReuse
Start-Mock -FruGen Legacy
try {
    $script:CsrfToken = $null
    $script:FruAuthMode = 'None'
    Connect-HDM -Base $MockBase -User admin -Pass admin -SessionCachePath $cacheReuse
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:FruAuthMode 'Web' -Msg '端到端场景：首次网页登录应成功'
    $gettoken1 = Count-MockLog '^GET /api/gettoken '
    $sec1 = Count-MockLog '^POST /api/secure_session '
    Assert-Equal $gettoken1 1 -Msg '端到端场景：首次连接应请求一次 gettoken'
    Assert-Equal $sec1 1 -Msg '端到端场景：首次连接应请求一次 secure_session'

    # 模拟写操作结束：保留网页会话
    $delBefore = Count-MockLog '^DELETE /api/session '
    Disconnect-HdmWeb -KeepSession
    Assert-Equal (Count-MockLog '^DELETE /api/session ') $delBefore -Msg '端到端场景：写操作后不应注销网页会话'

    # 第二次连接：应当命中缓存，不再做网页登录
    $script:CsrfToken = $null
    $script:FruAuthMode = 'None'
    Connect-HDM -Base $MockBase -User admin -Pass admin -SessionCachePath $cacheReuse
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal (Count-MockLog '^GET /api/gettoken ') $gettoken1 -Msg '端到端场景：第二次连接不应再请求 gettoken（复用命中）'
    Assert-Equal (Count-MockLog '^POST /api/secure_session ') $sec1 -Msg '端到端场景：第二次连接不应再请求 secure_session（复用命中）'
    Assert-Equal $script:FruAuthMode 'Web' -Msg '端到端场景：复用命中后应设 FruAuthMode=Web'
    Assert-Equal (-not [string]::IsNullOrEmpty([string]$script:CsrfToken)) $true -Msg '端到端场景：复用命中后应有 CSRF'
} finally { Stop-Mock }

# ===== 17) T3.3 传输内化：http 传输改用进程内 CookieContainer（%TEMP% 不再产生 jar）=====
# 覆盖：http 完整登录（无 jar 文件）、CookieContainer+CSRF 调私有 API、会话复用、
#       真正登出（DELETE /api/session + 之后 401）、http 写出的缓存条目被 curl 复用（Netscape 文本双向兼容）。
$cacheHttp = Join-Path $env:TEMP ('h3c-web-cache-http-' + [guid]::NewGuid().ToString('N') + '.json')
$prevTransport = $env:H3C_HTTP_TRANSPORT
$script:HdmWebCachePath = $null
$script:HdmWebCacheDisabled = $false
try {
    $env:H3C_SESSION_CACHE = $cacheHttp
    # 17.1 / 17.2 / 17.3 / 17.4 在同一个 mock 进程内连续做「登录 → 调 API → 复用 → 登出」
    $env:H3C_HTTP_TRANSPORT = 'http'
    Start-Mock -FruGen Legacy
    try {
        $script:CsrfToken = $null
        $script:FruAuthMode = 'None'
        Clear-HdmWebCookies
        $jarBefore = Get-TempJarCount
        Connect-HdmWeb -Base $MockBase -User admin -Pass admin
        Assert-Equal $script:FruAuthMode 'Web' -Msg 'T3.3：http 传输网页登录应成功'
        Assert-Equal (-not [string]::IsNullOrEmpty([string]$script:CsrfToken)) $true -Msg 'T3.3：http 传输登录后应拿到 CSRF'
        Assert-Equal ([string]$script:WebCookieJar) '' -Msg 'T3.3：http 传输不得设置磁盘 cookie jar 路径'
        Assert-Equal (Get-TempJarCount) $jarBefore -Msg 'T3.3：http 传输不得在 %TEMP% 产生 h3c-web-cookies-*.txt'
        Assert-Equal (Count-MockLog '^GET /api/gettoken ') 1 -Msg 'T3.3：http 登录应请求一次 gettoken'
        Assert-Equal (Count-MockLog '^POST /api/secure_session ') 1 -Msg 'T3.3：http 登录应请求一次 secure_session'
        Assert-Equal (-not [string]::IsNullOrEmpty([string](Get-WebField $keyAdmin 'cookieJarDpapi' $cacheHttp))) $true -Msg 'T3.3：http 登录也应写入 web 段（Netscape 文本）'
        # 17.1 补强（守 P1-2）：缓存里的 Netscape 文本必须真的含服务端下发的 Cookie 名，
        # 否则说明收包时 Path 被收窄，序列化出来是空文本
        $jarHttp = ConvertFrom-HdmProtectedBytes ([string](Get-WebField $keyAdmin 'cookieJarDpapi' $cacheHttp))
        Assert-Equal ($null -ne $jarHttp) $true -Msg 'T3.3：http 登录写入的 cookieJarDpapi 应可解密'
        Assert-Equal (([Text.Encoding]::UTF8.GetString($jarHttp)) -match 'QSESSIONID') $true -Msg 'T3.3：http 登录缓存的 cookie 文本应含 QSESSIONID'

        # 17.2 CookieContainer + CSRF 打在私有 API 上（mock：无 cookie→401，CSRF 缺失/不匹配→403）
        $fruRes = Invoke-CurlWebRaw -Method GET -Path '/api/fru'
        Assert-Equal ([int]$fruRes.Status) 200 -Msg 'T3.3：http 传输下带 CookieContainer+CSRF 调 /api/fru 应 200'
        Assert-Equal (([string]$fruRes.Body).TrimStart().StartsWith('[')) $true -Msg 'T3.3：/api/fru 应返回 FRU 数组'

        # 17.3 会话复用：-KeepSession 后重连不再 gettoken（走 sessions.json web 段 + 容器恢复）
        Disconnect-HdmWeb -KeepSession
        Assert-Equal ($null -eq $script:WebCookieContainer) $true -Msg 'T3.3：-KeepSession 后进程内 CookieContainer 应清空'
        $gettoken0 = Count-MockLog '^GET /api/gettoken '
        $script:CsrfToken = $null
        $script:FruAuthMode = 'None'
        Connect-HdmWeb -Base $MockBase -User admin -Pass admin
        Assert-Equal (Count-MockLog '^GET /api/gettoken ') $gettoken0 -Msg 'T3.3：http 传输应能复用缓存的网页会话（gettoken 不增加）'
        Assert-Equal $script:FruAuthMode 'Web' -Msg 'T3.3：http 复用命中后应设 FruAuthMode=Web'
        Assert-Equal (-not [string]::IsNullOrEmpty([string]$script:CsrfToken)) $true -Msg 'T3.3：http 复用命中后应有 CSRF'
        Assert-Equal (Get-TempJarCount) $jarBefore -Msg 'T3.3：复用过程也不得产生磁盘 jar'

        # 17.4 真正登出：DELETE /api/session，之后私有 API 401
        # 判别点补强（守 P1-2 的连带影响）：登出前会话必须判为活跃，否则 Disconnect 会跳过 DELETE，
        # 「登出后 401」就变成恒真（本来就没 cookie）
        Assert-Equal (Test-HdmWebSessionActive) $true -Msg 'T3.3：登出前会话应判为活跃（容器内有 cookie）'
        $delBefore = Count-MockLog '^DELETE /api/session '
        Disconnect-HdmWeb
        Assert-Equal (Count-MockLog '^DELETE /api/session ') ($delBefore + 1) -Msg 'T3.3：不带 -KeepSession 应注销服务端会话'
        Assert-Equal (Test-HdmWebSessionActive) $false -Msg 'T3.3：登出后会话应判为不活跃'
        $afterRes = Invoke-CurlWebRaw -Method GET -Path '/api/fru'
        Assert-Equal ([int]$afterRes.Status) 401 -Msg 'T3.3：登出后容器已清空，/api/fru 应 401'
    } finally { Stop-Mock }

    # 17.5 跨 transport：http 写出的缓存条目切回 curl 后必须能复用（Netscape 文本双向兼容）
    $script:CsrfToken = $null
    $script:FruAuthMode = 'None'
    $script:HdmWebCachePath = $null
    $script:HdmWebCacheDisabled = $false
    Start-Mock -FruGen Legacy
    try {
        Connect-HdmWeb -Base $MockBase -User admin -Pass admin
        Assert-Equal (-not [string]::IsNullOrEmpty([string](Get-WebField $keyAdmin 'cookieJarDpapi' $cacheHttp))) $true -Msg 'T3.3 跨传输：http 登录应写入 web 段'
        $env:H3C_HTTP_TRANSPORT = 'curl'
        $jarBefore2 = Get-TempJarCount
        $gettoken1 = Count-MockLog '^GET /api/gettoken '
        $script:CsrfToken = $null
        $script:FruAuthMode = 'None'
        Connect-HdmWeb -Base $MockBase -User admin -Pass admin
        Assert-Equal (Count-MockLog '^GET /api/gettoken ') $gettoken1 -Msg 'T3.3 跨传输：http 写入的 web 段应能被 curl 复用（gettoken 不增加）'
        Assert-Equal $script:FruAuthMode 'Web' -Msg 'T3.3 跨传输：curl 复用后应设 FruAuthMode=Web'
        Assert-Equal (-not [string]::IsNullOrEmpty([string]$script:WebCookieJar)) $true -Msg 'T3.3 跨传输：curl 复用应落到临时磁盘 jar'
        $fruCurl = Invoke-CurlWebRaw -Method GET -Path '/api/fru'
        Assert-Equal ([int]$fruCurl.Status) 200 -Msg 'T3.3 跨传输：curl 复用后 /api/fru 应 200'
        Disconnect-HdmWeb
        Assert-Equal (Get-TempJarCount) $jarBefore2 -Msg 'T3.3 跨传输：curl 会话结束后不应残留临时 jar'
    } finally { Stop-Mock }
} finally {
    if ($null -eq $prevTransport) {
        Remove-Item Env:\H3C_HTTP_TRANSPORT -ErrorAction SilentlyContinue
    } else {
        $env:H3C_HTTP_TRANSPORT = $prevTransport
    }
    Clear-HdmWebCookies
    $script:HdmWebCachePath = $null
    $script:HdmWebCacheDisabled = $false
    Remove-Item -Force $cacheHttp -ErrorAction SilentlyContinue
}

# ===== 18) 回归守 P1-1 / P1-2（不依赖 mock 服务器，纯进程内 CookieContainer 语义）=====
# 18.1 守 P1-1：SetCookies(Uri, string) 只把第一对 name=value 当 cookie，多行文本必须逐对灌入，
#      其中 #HttpOnly_ 前缀的行也要还原
# 18.2 守 P1-2：Set-Cookie 缺 Path 属性时 .NET 会记成完整请求路径（/api/secure_session），
#      导致 /api/fru 取不到 cookie → 必须补成根 /（与 curl 一致）
$prevTransport18 = $env:H3C_HTTP_TRANSPORT
try {
    $env:H3C_HTTP_TRANSPORT = 'http'
    $null = Get-HdmHttpTransport
    $script:Base = $MockBase
    Clear-HdmWebCookies

    $host18 = ([uri]$MockBase).Host
    $multiText = "# Netscape HTTP Cookie File`r`n" +
        ("{0}`tFALSE`t/`tFALSE`t0`tQSESSIONID`tabc123`r`n" -f $host18) +
        ("#HttpOnly_{0}`tFALSE`t/`tFALSE`t0`tQSESSIONID2`tdef456`r`n" -f $host18)
    Assert-Equal (Set-HdmWebCookieText -Text $multiText) $true -Msg 'P1-1：两行 cookie 文本应能还原成功'
    $hdr18 = [string]$script:WebCookieContainer.GetCookieHeader([uri]$script:Base)
    Assert-Equal ($hdr18 -match 'QSESSIONID=abc123') $true -Msg 'P1-1：还原后应保留第一条 cookie'
    Assert-Equal ($hdr18 -match 'QSESSIONID2=def456') $true -Msg 'P1-1：还原后应保留第二条 cookie（逐对 SetCookies）'
    Assert-Equal (Test-HdmWebSessionActive) $true -Msg 'P1-1：多 cookie 还原后会话应判为活跃'
    $cookies18 = @((ConvertTo-HdmCookieText) -split "`r`n" | Where-Object { $_ -and -not $_.StartsWith('#') })
    Assert-Equal ($cookies18.Count -ge 2) $true -Msg 'P1-1：序列化回来应至少 2 行 cookie'

    Clear-HdmWebCookies
    Add-HdmWebSetCookie -Url ($script:Base + '/api/secure_session') -Values @('MOCK_SID=abc123; HttpOnly')
    $hdrFru18 = [string]$script:WebCookieContainer.GetCookieHeader([uri]($script:Base + '/api/fru'))
    Assert-Equal ($hdrFru18 -match 'MOCK_SID=abc123') $true -Msg 'P1-2：缺 Path 的 Set-Cookie 应对 /api/fru 可见（已补 Path=/）'
    Assert-Equal (Test-HdmWebSessionActive) $true -Msg 'P1-2：缺 Path 的 Set-Cookie 也应让会话判为活跃'
} finally {
    if ($null -eq $prevTransport18) {
        Remove-Item Env:\H3C_HTTP_TRANSPORT -ErrorAction SilentlyContinue
    } else {
        $env:H3C_HTTP_TRANSPORT = $prevTransport18
    }
    Clear-HdmWebCookies
}

# ===== 19) 接线级回归：mock 下发不带 Path 的 Set-Cookie（-WebCookieNoPath）=====
# 守 P1-2 的接线：Invoke-HttpWebRaw 收包必须走 Add-HdmWebSetCookie。若回退成直接
# $container.SetCookies([uri]$url, $v)，cookie 会被记成完整请求路径（/api/secure_session），
# 下面针对 /api/fru 的 cookie 头/探活/私有 API 都会失败。
$prevTransport19 = $env:H3C_HTTP_TRANSPORT
$prevCacheEnv19 = $env:H3C_SESSION_CACHE
$cacheNoPath = Join-Path $env:TEMP ('h3c-web-cache-nopath-' + [guid]::NewGuid().ToString('N') + '.json')
Start-Mock -FruGen Legacy -WebCookieNoPath
try {
    $env:H3C_HTTP_TRANSPORT = 'http'
    $null = Get-HdmHttpTransport
    $env:H3C_SESSION_CACHE = $cacheNoPath
    $script:HdmWebCachePath = $null
    $script:HdmWebCacheDisabled = $false
    $script:FruAuthMode = 'None'
    $script:CsrfToken = $null
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:FruAuthMode 'Web' -Msg '无 Path 的 Set-Cookie：登录仍应成功'
    $hdrNoPath = [string]$script:WebCookieContainer.GetCookieHeader([uri]($MockBase + '/api/fru'))
    Assert-Equal ($hdrNoPath -match 'QSESSIONID') $true -Msg '无 Path 的 Set-Cookie 应对 /api/fru 可见（收包走 Add-HdmWebSetCookie 补 Path=/）'
    Assert-Equal (Test-HdmWebSessionActive) $true -Msg '无 Path 的 Set-Cookie 也应让会话判为活跃'
    $fruNoPath = Invoke-CurlWebRaw -Method GET -Path '/api/fru'
    Assert-Equal ([int]$fruNoPath.Status) 200 -Msg '无 Path 的 Set-Cookie：私有 API 应 200'
} finally {
    Stop-Mock
    Clear-HdmWebCookies
    $script:HdmWebCachePath = $null
    $script:HdmWebCacheDisabled = $false
    if ($null -eq $prevCacheEnv19) {
        Remove-Item Env:\H3C_SESSION_CACHE -ErrorAction SilentlyContinue
    } else {
        $env:H3C_SESSION_CACHE = $prevCacheEnv19
    }
    if ($null -eq $prevTransport19) {
        Remove-Item Env:\H3C_HTTP_TRANSPORT -ErrorAction SilentlyContinue
    } else {
        $env:H3C_HTTP_TRANSPORT = $prevTransport19
    }
    Remove-Item -Force $cacheNoPath -ErrorAction SilentlyContinue
}

Remove-Item -Force $cache, $cacheOff, $cacheP, $cacheH, $cacheN, $cacheE, $cacheD, $cacheT -ErrorAction SilentlyContinue
Remove-Item -Force $cacheKeep, $cacheNoKeep, $cacheKeepOff, $cacheReuse -ErrorAction SilentlyContinue
Remove-Item Env:\H3C_NO_SESSION_CACHE -ErrorAction SilentlyContinue
# 复原本文件开头覆盖的 H3C_SESSION_CACHE（test-helpers.ps1 可能已设置成自己的临时缓存）
if ($null -eq $prevSessionCacheEnv) {
    Remove-Item Env:\H3C_SESSION_CACHE -ErrorAction SilentlyContinue
} else {
    $env:H3C_SESSION_CACHE = $prevSessionCacheEnv
}
# 复原开头为文件主体显式固定的 transport（用例 17/18/19 已各自复原自己改的那一段）
if ($null -eq $prevTransportMain) {
    Remove-Item Env:\H3C_HTTP_TRANSPORT -ErrorAction SilentlyContinue
} else {
    $env:H3C_HTTP_TRANSPORT = $prevTransportMain
}
Write-Output 'PASS: test-web-session-cache.ps1 全部通过'
