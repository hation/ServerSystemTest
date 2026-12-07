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

Remove-Item -Force $cacheFile -ErrorAction SilentlyContinue
Write-Output 'PASS: test-session-cache.ps1 全部通过'
