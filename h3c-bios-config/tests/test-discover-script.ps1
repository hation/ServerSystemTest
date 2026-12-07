# tests/test-discover-script.ps1
# Task 4 测试：H3C-Discover.ps1 机器可读入口（JSON 契约 / 退出码 / result.json）
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-discover-script.ps1

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'test-helpers.ps1')
. (Join-Path $PSScriptRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\H3C-Redfish-Lib.ps1')

$scriptPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\H3C-Discover.ps1'
$cache = Join-Path $env:TEMP ('h3c-disc-script-' + [guid]::NewGuid().ToString('N') + '.json')
$user = 'admin'

# 历史命中 → 单候选 JSON 契约（子进程继承 H3C_SESSION_CACHE / H3C_DISCOVER_NO_DEFAULTS）
Set-HdmSessionCacheEntry (Get-HdmSessionCacheKey -Base 'http://127.0.0.1:19080' -User $user) @{
    base = 'http://127.0.0.1:19080'; user = $user; vendor = 'H3C'; token = ''; sessionId = ''
    expiresUtc = $null; updatedUtc = (Get-Date).ToUniversalTime().ToString('o'); lastOkUtc = (Get-Date).ToUniversalTime().ToString('o')
} -Path $cache
$oldCache = $env:H3C_SESSION_CACHE; $oldSkip = $env:H3C_DISCOVER_NO_DEFAULTS
$env:H3C_SESSION_CACHE = $cache; $env:H3C_DISCOVER_NO_DEFAULTS = '1'
Start-Mock -AuthMode Basic
$outDir = Join-Path $env:TEMP ('h3c-disc-out-' + [guid]::NewGuid().ToString('N'))
try {
    $psArgs = @('-NoProfile','-ExecutionPolicy','Bypass','-File',$scriptPath,'-User',$user,'-Pass','admin','-Json','-OutDir',$outDir,'-TimeoutSec','15','-Yes')
    $out = (& powershell.exe @psArgs | Out-String)
    Assert-Equal $LASTEXITCODE 0 -Msg "发现成功应 exit 0（输出：$out）"
    $j = $out | ConvertFrom-Json
    Assert-Equal $j.success $true
    Assert-Equal $j.action 'Discover'
    Assert-Equal $j.count 1
    Assert-Equal $j.candidates[0].base 'http://127.0.0.1:19080'
    Assert-Equal $j.candidates[0].user $user
    Assert-Equal $j.candidates[0].source 'cache'
    Assert-Equal $j.selected.base 'http://127.0.0.1:19080'
    Assert-Equal ($out -match 'admin:') $false -Msg '不得输出密码'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $outDir 'result.json')) $true -Msg '应写 result.json'
    $rj = Get-Content -LiteralPath (Join-Path $outDir 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $rj.count 1
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $outDir -ErrorAction SilentlyContinue
    $env:H3C_SESSION_CACHE = $oldCache; $env:H3C_DISCOVER_NO_DEFAULTS = $oldSkip
}

# 0 台 → exit 2、success=false、error 非空
$cacheEmpty = Join-Path $env:TEMP ('h3c-disc-empty-' + [guid]::NewGuid().ToString('N') + '.json')
$env:H3C_SESSION_CACHE = $cacheEmpty; $env:H3C_DISCOVER_NO_DEFAULTS = '1'
try {
    $out = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -User $user -Json -ScanRanges '192.0.2.0/32' -TimeoutSec 3 -Yes | Out-String)
    Assert-Equal $LASTEXITCODE 2 -Msg "0 台应 exit 2（输出：$out）"
    $j = $out | ConvertFrom-Json
    Assert-Equal $j.success $false
    Assert-Equal $j.count 0
    Assert-Equal ([string]::IsNullOrWhiteSpace($j.error)) $false -Msg 'error 应给排查原因'
} finally {
    $env:H3C_SESSION_CACHE = $oldCache; $env:H3C_DISCOVER_NO_DEFAULTS = $oldSkip
    Remove-Item -Force $cacheEmpty -ErrorAction SilentlyContinue
}

# 参数错误 → exit 1
$out = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -ScanRanges 'not-a-cidr' -Json 2>&1 | Out-String)
Assert-Equal $LASTEXITCODE 1 -Msg "非法网段应 exit 1（输出：$out）"

Remove-Item -Force $cache -ErrorAction SilentlyContinue
Write-Output 'PASS: test-discover-script.ps1 全部通过'
