# tests/test-connect-cache.ps1
# Task 2 测试：Connect-HDM 复用 Redfish Session Token 缓存
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-connect-cache.ps1

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'test-helpers.ps1')
. (Join-Path $PSScriptRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\H3C-Redfish-Lib.ps1')

$MockBase = Get-TestMockBase
$cache = Join-Path $env:TEMP ('h3c-connect-cache-' + [guid]::NewGuid().ToString('N') + '.json')
$key = Get-HdmSessionCacheKey -Base $MockBase -User 'admin'
$loginPattern = '^POST /redfish/v1/SessionService/Sessions '

function Put-Entry([string]$Token, [datetime]$Expires) {
    Set-HdmSessionCacheEntry $key @{
        base = $MockBase; user = 'admin'; vendor = 'Unknown'; token = (ConvertTo-HdmProtectedToken $Token)
        sessionId = '/redfish/v1/SessionService/Sessions/9'
        expiresUtc = $Expires.ToUniversalTime().ToString('o')
        updatedUtc = (Get-Date).ToUniversalTime().ToString('o')
        lastOkUtc  = (Get-Date).ToUniversalTime().ToString('o')
    } -Path $cache
}

# 1) Session 登录写缓存，第二次不发登录请求
Start-Mock -AuthMode Session401
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin -SessionCachePath $cache
    $first = (ConvertFrom-HdmProtectedToken (Get-HdmSessionCache -Path $cache).Entries[$key].token)
    Assert-Equal $first 'testtoken' -Msg '首次 Session 登录应写缓存 Token'
    # 首次连接走到 Basic 探测（根 401 → Session 登录）；记录基线，验证后续复用不再探测
    $probeBaseline = @(Get-Content -LiteralPath $script:MockLogFile -Encoding UTF8 | Where-Object { $_ -match '^GET /redfish/v1/ ' }).Count
    Assert-Equal ($probeBaseline -ge 1) $true -Msg '首次连接应做过 Basic 探测（GET /redfish/v1/）'
    Connect-HDM -Base $MockBase -User admin -Pass admin -SessionCachePath $cache
    $log = @(Get-Content -LiteralPath $script:MockLogFile -Encoding UTF8)
    Assert-Equal (@($log | Where-Object { $_ -match $loginPattern }).Count) 1 -Msg '第二次连接不应再登录'
    Assert-Equal $script:AuthMode 'Session'
    Assert-Equal $script:Token 'testtoken'

    # 1b) 子进程二次调用：验证缓存可跨进程复用（DPAPI 同一用户可解密）
    $libPath = (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\H3C-Redfish-Lib.ps1')
    $childCode = @"
`$ErrorActionPreference = 'Stop'
. '$libPath'
Connect-HDM -Base '$MockBase' -User admin -Pass admin -SessionCachePath '$cache'
[pscustomobject]@{ AuthMode = `$script:AuthMode; Token = `$script:Token } | ConvertTo-Json -Compress
"@
    $childOut = & powershell -NoProfile -ExecutionPolicy Bypass -EncodedCommand ([Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($childCode))) 2>$null
    $childResult = (@($childOut) | Where-Object { $_ -match '^\s*\{' } | Select-Object -Last 1) | ConvertFrom-Json
    Assert-Equal $childResult.AuthMode 'Session' -Msg '子进程应复用缓存会话'
    Assert-Equal $childResult.Token 'testtoken'
    $log = @(Get-Content -LiteralPath $script:MockLogFile -Encoding UTF8)
    Assert-Equal (@($log | Where-Object { $_ -match $loginPattern }).Count) 1 -Msg '子进程不应再登录'

    # 1c) 缓存命中复用不得再发 Basic 探测：复用两次后 GET /redfish/v1/ 次数应与首次登录后一致
    Assert-Equal (@($log | Where-Object { $_ -match '^GET /redfish/v1/ ' }).Count) $probeBaseline -Msg '缓存命中复用不应发送 Basic 探测（GET /redfish/v1/ 次数不应增加）'
} finally { Stop-Mock }

# 2) Token 401 → 删除并回退登录
Put-Entry 'badtoken' (Get-Date).AddHours(1)
Start-Mock -AuthMode Basic -ProtectedAuthRequired
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin -SessionCachePath $cache
    Assert-Equal $script:AuthMode 'Session' -Msg '坏 Token 应回退 Session 登录'
    $newToken = ConvertFrom-HdmProtectedToken (Get-HdmSessionCache -Path $cache).Entries[$key].token
    Assert-Equal $newToken 'testtoken' -Msg '401 后应写入新 Token'
    $log = Get-Content -LiteralPath $script:MockLogFile -Raw -Encoding UTF8
    Assert-Equal ($log -match 'GET /redfish/v1/Systems 401') $true -Msg '应先发生 Token 校验 401'
} finally { Stop-Mock }

# 3) 过期 → 直接登录，不做 Token 校验
Put-Entry 'testtoken' (Get-Date).AddMinutes(-5)
Start-Mock -AuthMode Session401
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin -SessionCachePath $cache
    $log = @(Get-Content -LiteralPath $script:MockLogFile -Encoding UTF8)
    Assert-Equal ($log[0] -match '^GET /redfish/v1/ ') $true -Msg '过期条目应直接走 Basic 探测'
    Assert-Equal (@($log | Where-Object { $_ -match $loginPattern }).Count) 1
} finally { Stop-Mock }

# 4) Basic 设备写空 token 条目
$cache2 = Join-Path $env:TEMP ('h3c-connect-cache-basic-' + [guid]::NewGuid().ToString('N') + '.json')
Start-Mock -AuthMode Basic
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin -SessionCachePath $cache2
    $e = (Get-HdmSessionCache -Path $cache2).Entries[$key]
    Assert-Equal $e.token '' -Msg 'Basic 条目 token 应为空'
    Assert-Equal $e.expiresUtc $null
} finally { Stop-Mock }

# 5) 损坏 JSON → 重建且继续
$cache3 = Join-Path $env:TEMP ('h3c-connect-cache-broken-' + [guid]::NewGuid().ToString('N') + '.json')
[IO.File]::WriteAllText($cache3, '{broken')
Start-Mock -AuthMode Basic
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin -SessionCachePath $cache3
    Assert-Equal $script:AuthMode 'Basic'
    Assert-Equal ((Get-HdmSessionCache -Path $cache3).Entries.Count) 1 -Msg '损坏后应重建条目'
} finally { Stop-Mock }

# 6) 无法解密的 Token → 视为未命中
$cache4 = Join-Path $env:TEMP ('h3c-connect-cache-badtoken-' + [guid]::NewGuid().ToString('N') + '.json')
Set-HdmSessionCacheEntry $key @{ base = $MockBase; user = 'admin'; vendor = ''; token = 'DPAPI:zzz'; sessionId = ''; expiresUtc = (Get-Date).AddHours(1).ToUniversalTime().ToString('o'); updatedUtc = (Get-Date).ToUniversalTime().ToString('o'); lastOkUtc = (Get-Date).ToUniversalTime().ToString('o') } -Path $cache4
Start-Mock -AuthMode Basic
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin -SessionCachePath $cache4
    Assert-Equal $script:AuthMode 'Basic' -Msg '坏密文应回退登录'
} finally { Stop-Mock }

# 7) -NoSessionCache 不落盘
$cache5 = Join-Path $env:TEMP ('h3c-connect-cache-off-' + [guid]::NewGuid().ToString('N') + '.json')
Start-Mock -AuthMode Basic
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin -SessionCachePath $cache5 -NoSessionCache
    Assert-Equal (Test-Path -LiteralPath $cache5) $false -Msg '-NoSessionCache 不应写文件'
} finally { Stop-Mock }

# 7b) H3C_NO_SESSION_CACHE=true（大小写不敏感）时 token 段与 web 段都不落盘（P2-2：
#     两个开关必须走同一个谓词，不能出现「token 关、web 开」）
$cacheOffEnv = Join-Path $env:TEMP ('h3c-connect-cache-env-' + [guid]::NewGuid().ToString('N') + '.json')
$env:H3C_SESSION_CACHE = $cacheOffEnv
Start-Mock -AuthMode Basic
try {
    $env:H3C_NO_SESSION_CACHE = 'true'
    Connect-HDM -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:AuthMode 'Basic' -Msg '开关关闭时连接仍应成功'
    Connect-HdmWeb -Base $MockBase -User admin -Pass admin
    Assert-Equal $script:FruAuthMode 'Web' -Msg '开关关闭时网页登录仍应成功'
    Assert-Equal (Test-Path -LiteralPath $cacheOffEnv) $false -Msg 'H3C_NO_SESSION_CACHE=true 时 token 段与 web 段都不应落盘'
} finally {
    Remove-Item Env:\H3C_NO_SESSION_CACHE -ErrorAction SilentlyContinue
    Stop-Mock
}
Remove-Item Env:\H3C_SESSION_CACHE -ErrorAction SilentlyContinue

# 8) 端口隔离：别的端口条目不影响本端口
$cache6 = Join-Path $env:TEMP ('h3c-connect-cache-port-' + [guid]::NewGuid().ToString('N') + '.json')
Set-HdmSessionCacheEntry '127.0.0.1:19081|admin' @{ base = 'http://127.0.0.1:19081'; user = 'admin'; vendor = ''; token = (ConvertTo-HdmProtectedToken 'badtoken'); sessionId = ''; expiresUtc = (Get-Date).AddHours(1).ToUniversalTime().ToString('o'); updatedUtc = (Get-Date).ToUniversalTime().ToString('o'); lastOkUtc = (Get-Date).ToUniversalTime().ToString('o') } -Path $cache6
Start-Mock -AuthMode Session401
try {
    Connect-HDM -Base $MockBase -User admin -Pass admin -SessionCachePath $cache6
    Assert-Equal $script:AuthMode 'Session'
    Assert-Equal ((Get-HdmSessionCache -Path $cache6).Entries.ContainsKey($key)) $true -Msg '应写入本端口 key'
} finally { Stop-Mock }

# 9) Base 协议头归一：裸地址补 https://，显式 http:// 保持不变（现场 -Base 10.0.0.12 报 301 的根因）
Assert-Equal (ConvertTo-HdmBaseUrl '10.0.0.12') 'https://10.0.0.12' -Msg '裸 IP 应补 https://'
Assert-Equal (ConvertTo-HdmBaseUrl '10.0.0.12/') 'https://10.0.0.12' -Msg '裸 IP 的末尾斜杠应去除'
Assert-Equal (ConvertTo-HdmBaseUrl '10.0.0.12:8443') 'https://10.0.0.12:8443' -Msg '裸 IP:端口应补 https://'
Assert-Equal (ConvertTo-HdmBaseUrl $MockBase) $MockBase -Msg '显式 http:// 不应被改写'
Assert-Equal (ConvertTo-HdmBaseUrl 'https://10.0.0.12/') 'https://10.0.0.12' -Msg '显式 https:// 只去末尾斜杠'

# 9b) Connect-HDM 对裸地址归一后再连接：不可达地址抛错前 $script:Base 必须已是 https://
$connErr = $null
try { Connect-HDM -Base '127.0.0.1:1' -User admin -Pass admin -NoSessionCache } catch { $connErr = $_.Exception.Message }
Assert-Equal ($null -ne $connErr) $true -Msg "裸地址不可达应抛错（实际：$connErr）"
Assert-Equal ([string]$script:Base) 'https://127.0.0.1:1' -Msg "Connect-HDM 应把裸地址归一为 https://（实际：$script:Base）"

# 10) 认证指纹：Basic 模式只存 SHA256(user:pass) 的十六进制小写，不得在内存里长期持有口令或 Base64(user:pass)
#     （该指纹同时被 GET memo 键与会话就绪判断使用，两处必须共用同一个函数）
$fpState = [pscustomobject]@{ Token = $script:Token; AuthMode = $script:AuthMode; BaseUser = $script:BaseUser; BasePass = $script:BasePass }
try {
    $script:Token = $null
    $script:AuthMode = 'Basic'
    $script:BaseUser = 'admin'
    $script:BasePass = 'S3cret-Pass'
    $fp1 = Get-HdmAuthFingerprint
    $fp2 = Get-HdmAuthFingerprint
    Assert-Equal ($fp1 -ceq $fp2) $true -Msg '同一 User/Pass 两次调用的认证指纹必须相同'

    $b64 = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes('admin:S3cret-Pass'))
    $script:BasePass = 'S3cret-Pass2'
    $fp3 = Get-HdmAuthFingerprint
    Assert-Equal ($fp3 -ne $fp1) $true -Msg '改密码后认证指纹必须变化'

    $fpText = [string]$fp1 + [string]$fp3
    Assert-Equal ($fpText.Contains('S3cret-Pass') -or $fpText.Contains($b64)) $false -Msg '认证指纹不得包含口令明文，也不得是 Base64(user:pass)'
} finally {
    $script:Token = $fpState.Token
    $script:AuthMode = $fpState.AuthMode
    $script:BaseUser = $fpState.BaseUser
    $script:BasePass = $fpState.BasePass
}

Remove-Item -Force $cache, $cache2, $cache3, $cache4, $cache5, $cache6 -ErrorAction SilentlyContinue
Write-Output 'PASS: test-connect-cache.ps1 全部通过'
