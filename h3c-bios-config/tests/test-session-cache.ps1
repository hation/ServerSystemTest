$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'test-helpers.ps1')
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\H3C-Redfish-Lib.ps1')

$cacheFile = Join-Path $env:TEMP ('h3c-cache-test-' + [guid]::NewGuid().ToString('N') + '.json')
$env:H3C_SESSION_CACHE = $cacheFile

function New-TestEntry([string]$Base, [string]$Token, [datetime]$LastOk) {
    @{
        base = $Base; user = 'admin'; vendor = 'H3C'
        token = (ConvertTo-HdmProtectedToken $Token); sessionId = '/redfish/v1/SessionService/Sessions/1'
        expiresUtc = (Get-Date).AddHours(1).ToUniversalTime().ToString('o')
        updatedUtc = $LastOk.ToUniversalTime().ToString('o')
        lastOkUtc  = $LastOk.ToUniversalTime().ToString('o')
    }
}

# key 规则
Assert-Equal (Get-HdmSessionCacheKey -Base 'https://10.0.0.12' -User 'admin') '10.0.0.12|admin'
Assert-Equal (Get-HdmSessionCacheKey -Base 'https://10.0.0.12:443' -User 'admin') '10.0.0.12|admin'
Assert-Equal (Get-HdmSessionCacheKey -Base 'http://10.0.0.12:80' -User 'admin') '10.0.0.12|admin'
Assert-Equal (Get-HdmSessionCacheKey -Base 'https://10.0.0.12:8443' -User 'admin') '10.0.0.12:8443|admin'
Assert-Equal (Get-HdmSessionCacheKey -Base 'HTTPS://BMC.Example.COM' -User 'admin') 'bmc.example.com|admin'
Assert-Equal (Get-HdmSessionCachePath) $cacheFile

# DPAPI 往返：密文不含明文，可解回
$p = ConvertTo-HdmProtectedToken 'testtoken'
Assert-Equal ($p -match '^DPAPI:') $true -Msg 'Token 应为 DPAPI: 前缀'
Assert-Equal ($p -match 'testtoken') $false -Msg '密文不得含明文 Token'
Assert-Equal (ConvertFrom-HdmProtectedToken $p) 'testtoken'
Assert-Equal (ConvertFrom-HdmProtectedToken 'DPAPI:not-base64!!') $null -Msg '坏密文应返回 $null'

# 读写往返
$key = Get-HdmSessionCacheKey -Base 'https://10.0.0.12' -User 'admin'
Set-HdmSessionCacheEntry $key (New-TestEntry 'https://10.0.0.12' 'tok-a' (Get-Date)) -Path $cacheFile
$c = Get-HdmSessionCache -Path $cacheFile
Assert-Equal ($c.Entries[$key].base) 'https://10.0.0.12'
Assert-Equal (ConvertFrom-HdmProtectedToken $c.Entries[$key].token) 'tok-a'
$raw = [IO.File]::ReadAllText($cacheFile)
Assert-Equal ($raw -match 'tok-a') $false -Msg '磁盘文件不得出现明文 Token'

# 上限 20：最旧被淘汰
for ($i = 0; $i -lt 21; $i++) {
    Set-HdmSessionCacheEntry ("10.0.0.{0}|admin" -f (100 + $i)) (New-TestEntry 'https://x' "t$i" (Get-Date).AddMinutes($i)) -Path $cacheFile
}
$c = Get-HdmSessionCache -Path $cacheFile
Assert-Equal $c.Entries.Count 20 -Msg '条目上限应为 20'
Assert-Equal ($c.Entries.ContainsKey('10.0.0.100|admin')) $false -Msg '最旧条目应被淘汰'

# 删除/清空
Remove-HdmSessionCacheEntry '10.0.0.101|admin' -Path $cacheFile
$c = Get-HdmSessionCache -Path $cacheFile
Assert-Equal ($c.Entries.ContainsKey('10.0.0.101|admin')) $false
Clear-HdmSessionCache -Path $cacheFile
Assert-Equal (Get-HdmSessionCache -Path $cacheFile).Entries.Count 0

# 损坏 JSON → 备份后重建
[IO.File]::WriteAllText($cacheFile, '{broken')
$c = Get-HdmSessionCache -Path $cacheFile
Assert-Equal $c.Entries.Count 0 -Msg '损坏文件应按空缓存处理'
Assert-Equal (@(Get-ChildItem -LiteralPath (Split-Path -Parent $cacheFile) -Filter ((Split-Path -Leaf $cacheFile) + '.corrupt-*') -File).Count -ge 1) $true -Msg '损坏文件应被改名备份'
Set-HdmSessionCacheEntry $key (New-TestEntry 'https://10.0.0.12' 'tok-b' (Get-Date)) -Path $cacheFile
Assert-Equal ((Get-HdmSessionCache -Path $cacheFile).Entries.Count) 1 -Msg '损坏后应可重建'

# ==== 网页会话（cookie jar + CSRF）存储层（T2.3）====
# DPAPI 字节往返：cookie jar 内容原样解回，密文不含明文 Cookie / CSRF
$jarBytes = [Text.Encoding]::UTF8.GetBytes("# Netscape HTTP Cookie File`n127.0.0.1`tFALSE`t/`tFALSE`t0`tQSESSIONID`tplaincookievalue`n")
$jarProtected = ConvertTo-HdmProtectedBytes $jarBytes
Assert-Equal ($jarProtected -match '^DPAPI:') $true -Msg 'cookie jar 密文应为 DPAPI: 前缀'
Assert-Equal ($jarProtected -match 'plaincookievalue') $false -Msg 'cookie jar 密文不得含明文 Cookie'
$jarBack = ConvertFrom-HdmProtectedBytes $jarProtected
Assert-Equal ([Text.Encoding]::UTF8.GetString($jarBack)) ([Text.Encoding]::UTF8.GetString($jarBytes)) -Msg 'cookie jar 应可解回原始字节'
Assert-Equal (ConvertFrom-HdmProtectedBytes 'DPAPI:not-base64!!') $null -Msg '坏字节密文应返回 $null'
Assert-Equal (ConvertFrom-HdmProtectedBytes 'AAAAAAAAAAAAAAAA') $null -Msg '随机 Base64 应解密失败并返回 $null'
Assert-Equal (ConvertTo-HdmProtectedBytes $null) '' -Msg '空字节应返回空串'

# 过期判定：缺失/无法解析按已过期
Assert-Equal (Test-HdmUtcNotExpired ((Get-Date).AddMinutes(5).ToUniversalTime().ToString('o'))) $true
Assert-Equal (Test-HdmUtcNotExpired ((Get-Date).AddMinutes(-5).ToUniversalTime().ToString('o'))) $false
Assert-Equal (Test-HdmUtcNotExpired '') $false -Msg '缺失时间应视为已过期'
Assert-Equal (Test-HdmUtcNotExpired 'not-a-time') $false -Msg '无法解析应视为已过期'

# 写入 web 段：与 token 同条目，旧条目无 web 字段仍可读（向后兼容）
Clear-HdmSessionCache -Path $cacheFile
Set-HdmSessionCacheEntry $key (New-TestEntry 'https://10.0.0.12' 'tok-c' (Get-Date)) -Path $cacheFile
$legacy = (Get-HdmSessionCache -Path $cacheFile).Entries[$key]
Assert-Equal ($null -eq (Get-JsonPropertyValue -Object $legacy -Name 'web')) $true -Msg '旧条目应无 web 字段且可读'
$jarFile = Join-Path $env:TEMP ('h3c-cache-test-jar-' + [guid]::NewGuid().ToString('N') + '.txt')
[IO.File]::WriteAllBytes($jarFile, $jarBytes)
try {
    $csrfPlain = 'csrfplaintokenvalue'
    Assert-Equal (Set-HdmWebSessionCache -Key $key -CachePath $cacheFile -CookieJarPath $jarFile -CsrfToken $csrfPlain -Base 'https://10.0.0.12' -User 'admin') $true -Msg '写 web 段应成功'
    $e = (Get-HdmSessionCache -Path $cacheFile).Entries[$key]
    Assert-Equal (ConvertFrom-HdmProtectedToken $e.token) 'tok-c' -Msg '写 web 段不应破坏 token 字段'
    $web = Get-JsonPropertyValue -Object $e -Name 'web'
    Assert-Equal (-not [string]::IsNullOrEmpty([string](Get-JsonPropertyValue -Object $web -Name 'cookieJarDpapi'))) $true -Msg 'web.cookieJarDpapi 应存在'
    Assert-Equal (-not [string]::IsNullOrEmpty([string](Get-JsonPropertyValue -Object $web -Name 'csrfDpapi'))) $true -Msg 'web.csrfDpapi 应存在'
    $expText = [string](Get-JsonPropertyValue -Object $web -Name 'expiresUtc')
    Assert-Equal (Test-HdmUtcNotExpired $expText) $true -Msg 'web.expiresUtc 应为未来时间'
    Assert-Equal (ConvertFrom-HdmProtectedToken ([string](Get-JsonPropertyValue -Object $web -Name 'csrfDpapi'))) $csrfPlain -Msg 'CSRF 应可解回'
    # 明文泄露自查：文件里不得出现明文 Cookie / CSRF / password 字段
    $rawWeb = [IO.File]::ReadAllText($cacheFile)
    Assert-Equal ($rawWeb -match 'plaincookievalue') $false -Msg 'sessions.json 不得出现明文 Cookie'
    Assert-Equal ($rawWeb -match $csrfPlain) $false -Msg 'sessions.json 不得出现明文 CSRF'
    Assert-Equal ($rawWeb -match 'password') $false -Msg 'sessions.json 不得出现 password'

    # 删除 web 段：保留 token 段
    Remove-HdmWebSessionCache -Key $key -CachePath $cacheFile
    $e2 = (Get-HdmSessionCache -Path $cacheFile).Entries[$key]
    Assert-Equal ($null -eq (Get-JsonPropertyValue -Object $e2 -Name 'web')) $true -Msg 'web 段应被删除'
    Assert-Equal (ConvertFrom-HdmProtectedToken $e2.token) 'tok-c' -Msg '删除 web 段后 token 应保留'
    # 重复删除不应抛异常
    Remove-HdmWebSessionCache -Key $key -CachePath $cacheFile

    # 条目不存在时也允许新建（网页登录不依赖 Token 条目）
    $newKey = Get-HdmSessionCacheKey -Base 'https://10.0.0.99' -User 'admin'
    Assert-Equal (Set-HdmWebSessionCache -Key $newKey -CachePath $cacheFile -CookieJarPath $jarFile -CsrfToken $csrfPlain -Base 'https://10.0.0.99' -User 'admin') $true
    Assert-Equal ($null -ne (Get-JsonPropertyValue -Object (Get-HdmSessionCache -Path $cacheFile).Entries[$newKey] -Name 'web')) $true -Msg '条目不存在时应新建条目并写入 web 段'

    # 空壳自愈（T2.4）：纯网页会话条目没有 token，删掉 web 段后就是空壳 → 整条移除，不占 LRU 名额
    Remove-HdmWebSessionCache -Key $newKey -CachePath $cacheFile
    Assert-Equal ((Get-HdmSessionCache -Path $cacheFile).Entries.ContainsKey($newKey)) $false -Msg '删 web 段后既无 token 也无 web 的空壳条目应整条移除'

    # jar 文件缺失 → 不写（返回 $false，不抛）
    Assert-Equal (Set-HdmWebSessionCache -Key $key -CachePath $cacheFile -CookieJarPath (Join-Path $env:TEMP 'no-such-jar.txt') -CsrfToken $csrfPlain) $false -Msg 'jar 缺失应返回 $false'
    # 空 CSRF → 不写
    Assert-Equal (Set-HdmWebSessionCache -Key $key -CachePath $cacheFile -CookieJarPath $jarFile -CsrfToken '') $false -Msg '空 CSRF 应返回 $false'
} finally {
    Remove-Item -Force $jarFile -ErrorAction SilentlyContinue
}

# 复用的纯逻辑分支：无 web 段 / 过期 / 损坏 时都返回 $false 且不抛异常（探活不会发生）
Remove-Item Env:\H3C_NO_SESSION_CACHE -ErrorAction SilentlyContinue
Clear-HdmSessionCache -Path $cacheFile
Assert-Equal (Invoke-HdmWebSessionReuse -Key $key -CachePath $cacheFile) $false -Msg '无 web 段应返回 $false'
Set-HdmSessionCacheEntry $key (New-TestEntry 'https://10.0.0.12' 'tok-d' (Get-Date)) -Path $cacheFile
$badEntry = (Get-HdmSessionCache -Path $cacheFile).Entries[$key]
Set-HdmJsonProperty -Object $badEntry -Name 'web' -Value @{ cookieJarDpapi = 'DPAPI:broken'; csrfDpapi = 'DPAPI:broken'; expiresUtc = (Get-Date).AddMinutes(10).ToUniversalTime().ToString('o') }
Set-HdmSessionCacheEntry $key $badEntry -Path $cacheFile
Assert-Equal (Invoke-HdmWebSessionReuse -Key $key -CachePath $cacheFile) $false -Msg '坏密文应返回 $false'
$e3 = (Get-HdmSessionCache -Path $cacheFile).Entries[$key]
Assert-Equal ($null -eq (Get-JsonPropertyValue -Object $e3 -Name 'web')) $true -Msg '复用失败应删除 web 段'
Assert-Equal (ConvertFrom-HdmProtectedToken $e3.token) 'tok-d' -Msg '复用失败不应影响 token 段'

# ==== 判据边界（T2.4 复审修复）====
# 失效判据：正例
Assert-Equal (Test-HdmAuthResponseInvalid -Status 401 -Body '') $true -Msg '401 应判失效'
Assert-Equal (Test-HdmAuthResponseInvalid -Status 403 -Body '') $true -Msg '403 应判失效'
Assert-Equal (Test-HdmAuthResponseInvalid -Status 302 -Body '') $true -Msg '3xx 重定向应判失效'
Assert-Equal (Test-HdmAuthResponseInvalid -Status 200 -Body '{"ok":-1}') $true -Msg '200+{"ok":-1} 应判失效'
Assert-Equal (Test-HdmAuthResponseInvalid -Status 200 -Body '{"ok":-2}') $true -Msg '200+{"ok":-2} 应判失效'
Assert-Equal (Test-HdmAuthResponseInvalid -Status 200 -Body '<!DOCTYPE html><html>') $true -Msg '200+HTML 登录页应判失效'
Assert-Equal (Test-HdmAuthResponseInvalid -Status 200 -Body '  <?xml version="1.0"?><error>session invalid</error>') $true -Msg '200+XML 错误页（去前导空白后仍以 <?xml 开头）应判失效（login-html）'
Assert-Equal (Test-HdmAuthResponseInvalid -Status 200 -Body '<!-- login required --><html><body>login</body></html>') $true -Msg '200+注释开头的 HTML 登录页（去前导空白后仍以 <!-- 开头）应判失效（login-html）'
Assert-Equal (Test-HdmAuthResponseInvalid -Status 200 -Body '{"ok":"-1"}') $true -Msg '200+{"ok":"-1"}（字符串）应判失效'
Assert-Equal (Test-HdmAuthResponseInvalid -Status 200 -Body '') $true -Msg '200+空 body 应判失效（empty-body）'
Assert-Equal (Test-HdmAuthResponseInvalid -Status 200 -Body '   ') $true -Msg '200+纯空白 body 应判失效（empty-body）'
# 失效判据：反例（非会话失效信号 / 曾误判的正常业务响应）
Assert-Equal (Test-HdmAuthResponseInvalid -Status 404 -Body '') $false -Msg '404 不应判失效'
Assert-Equal (Test-HdmAuthResponseInvalid -Status 500 -Body '') $false -Msg '500 不应判失效'
Assert-Equal (Test-HdmAuthResponseInvalid -Status -1 -Body '') $false -Msg '连接失败 -1 不应判失效'
Assert-Equal (Test-HdmAuthResponseInvalid -Status 200 -Body '{"ok":0,"x":1}') $false -Msg '200+{"ok":0} 不应判失效'
Assert-Equal (Test-HdmAuthResponseInvalid -Status 200 -Body '{"ok":0,"data":[{"ok":-1}]}') $false -Msg '嵌套 ok 负值不应判失效（只判根对象）'
Assert-Equal (Test-HdmAuthResponseInvalid -Status 200 -Body '{"a":"<body>"}') $false -Msg '业务 JSON 里的 "<body>" 字符串不应判失效'

# 目标匹配：与 key 同源归一（默认端口/scheme 写法差异不得误判脏数据）
$matchEntry = [pscustomobject]@{ base = 'https://10.0.0.12'; user = 'admin' }
Assert-Equal (Test-HdmSessionEntryMatchesTarget -Entry $matchEntry -Base 'https://10.0.0.12' -User 'admin') $true -Msg '同 base 应匹配'
Assert-Equal (Test-HdmSessionEntryMatchesTarget -Entry $matchEntry -Base 'https://10.0.0.12:443' -User 'admin') $true -Msg '默认端口写法应匹配（P1）'
Assert-Equal (Test-HdmSessionEntryMatchesTarget -Entry $matchEntry -Base '10.0.0.12' -User 'admin') $true -Msg '裸地址应匹配（默认补 https）'
Assert-Equal (Test-HdmSessionEntryMatchesTarget -Entry $matchEntry -Base 'https://10.0.0.12:8443' -User 'admin') $false -Msg '非默认端口不应匹配'
Assert-Equal (Test-HdmSessionEntryMatchesTarget -Entry $matchEntry -Base 'https://10.0.0.12' -User 'Admin') $false -Msg 'user 大小写敏感'
Assert-Equal (Test-HdmSessionEntryMatchesTarget -Entry ([pscustomobject]@{ base = 'https://10.0.0.12'; user = '' }) -Base 'https://10.0.0.12' -User 'admin') $false -Msg '条目 user 为空应拒绝（脏数据）'

Remove-Item -Force $cacheFile -ErrorAction SilentlyContinue
Write-Output 'PASS: test-session-cache.ps1 全部通过'
