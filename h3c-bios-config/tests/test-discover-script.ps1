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
$pass = 'P@ssw0rd-Rev1ew-XYZ'
$sw = [Diagnostics.Stopwatch]::StartNew()

# 历史命中 → 单候选 JSON 契约（子进程继承 H3C_SESSION_CACHE / H3C_DISCOVER_NO_DEFAULTS）
# -ScanRanges 固定到 TEST-NET，避免枚举本机 /24（多网卡时目标翻倍、预扫吃满 TimeoutSec 预算导致 flaky）；
# cache 目标不受 -Subnets 影响，仍会以 source='cache' 命中。
Set-HdmSessionCacheEntry (Get-HdmSessionCacheKey -Base 'http://127.0.0.1:19080' -User $user) @{
    base = 'http://127.0.0.1:19080'; user = $user; vendor = 'H3C'; token = ''; sessionId = ''
    expiresUtc = $null; updatedUtc = (Get-Date).ToUniversalTime().ToString('o'); lastOkUtc = (Get-Date).ToUniversalTime().ToString('o')
} -Path $cache
$oldCache = $env:H3C_SESSION_CACHE; $oldSkip = $env:H3C_DISCOVER_NO_DEFAULTS
$env:H3C_SESSION_CACHE = $cache; $env:H3C_DISCOVER_NO_DEFAULTS = '1'
Start-Mock -AuthMode Basic
$outDir = Join-Path $env:TEMP ('h3c-disc-out-' + [guid]::NewGuid().ToString('N'))
try {
    $psArgs = @('-NoProfile','-ExecutionPolicy','Bypass','-File',$scriptPath,'-User',$user,'-Pass',$pass,
                '-Json','-OutDir',$outDir,'-TimeoutSec','15','-ScanRanges','192.0.2.0/32','-Yes')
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
    # 候选 10 个字段齐全且顺序固定
    Assert-Equal ((@($j.candidates[0].PSObject.Properties.Name)) -join ',') `
        'base,ip,port,scheme,user,vendor,product,serial,authRequired,source' -Msg '候选字段应齐全且顺序固定'
    # 有候选时 error 为空
    Assert-Equal ([string]::IsNullOrWhiteSpace([string]$j.error)) $true -Msg '有候选时 error 应为空'
    # 不得输出密码（用独特口令，避免与用户名相同被弱断言放过）
    Assert-Equal ($out -notmatch [regex]::Escape($pass)) $true -Msg 'stdout 不得输出密码'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $outDir 'result.json')) $true -Msg '应写 result.json'
    $resultPath = Join-Path $outDir 'result.json'
    $rawResult = Get-Content -LiteralPath $resultPath -Raw -Encoding UTF8
    Assert-Equal ($rawResult -notmatch [regex]::Escape($pass)) $true -Msg 'result.json 不得含密码'
    # result.json 必须是 UTF-8 with BOM（GUI 解析依赖）
    $bomBytes = [IO.File]::ReadAllBytes($resultPath)
    Assert-Equal ((@($bomBytes[0..2]) | ForEach-Object { $_.ToString('X2') }) -join ' ') 'EF BB BF' -Msg 'result.json 应为 UTF-8 BOM'
    $rj = $rawResult | ConvertFrom-Json
    Assert-Equal $rj.count 1
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $outDir -ErrorAction SilentlyContinue
    $env:H3C_SESSION_CACHE = $oldCache; $env:H3C_DISCOVER_NO_DEFAULTS = $oldSkip
}

# 0 台 → exit 2、success=false、selected 为空、error 非空
$cacheEmpty = Join-Path $env:TEMP ('h3c-disc-empty-' + [guid]::NewGuid().ToString('N') + '.json')
$env:H3C_SESSION_CACHE = $cacheEmpty; $env:H3C_DISCOVER_NO_DEFAULTS = '1'
try {
    $out = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -User $user -Json -ScanRanges '192.0.2.0/32' -TimeoutSec 3 -Yes | Out-String)
    Assert-Equal $LASTEXITCODE 2 -Msg "0 台应 exit 2（输出：$out）"
    $j = $out | ConvertFrom-Json
    Assert-Equal $j.success $false
    Assert-Equal $j.count 0
    Assert-Equal ($null -eq $j.selected) $true -Msg 'count=0 时 selected 应为空'
    Assert-Equal ([string]::IsNullOrWhiteSpace($j.error)) $false -Msg 'error 应给排查原因'

    # -ScanRanges 支持逗号分隔（-File 传参下整串只是一个元素）：
    # 拆分成功 → 进入正常发现流程（0 台 → exit 2）；若未拆分会因整串非法而在参数校验处 exit 1
    foreach ($ranges in @('192.0.2.0/32,198.51.100.0/32', '192.0.2.0/32, 198.51.100.0/32')) {
        $outCsv = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -User $user -Json -ScanRanges $ranges -TimeoutSec 3 -Yes | Out-String)
        Assert-Equal $LASTEXITCODE 2 -Msg "逗号分隔网段 '$ranges' 应走正常发现流程（非参数错误 exit 1）（输出：$outCsv）"
        $jc = $outCsv | ConvertFrom-Json
        Assert-Equal $jc.success $false
        Assert-Equal $jc.count 0 -Msg "逗号分隔网段 '$ranges' 应扫描成功但 0 台"
    }

    # 逗号分隔里出现非法项仍应 exit 1
    $outBad = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -Json -ScanRanges '192.0.2.0/32,not-a-cidr' 2>&1 | Out-String)
    Assert-Equal $LASTEXITCODE 1 -Msg "逗号分隔中含非法网段应 exit 1（输出：$outBad）"
} finally {
    $env:H3C_SESSION_CACHE = $oldCache; $env:H3C_DISCOVER_NO_DEFAULTS = $oldSkip
    Remove-Item -Force $cacheEmpty -ErrorAction SilentlyContinue
}

# 多候选 → exit 0、count=2、selected 为空（GUI 据此要求用户用 -Base 明确目标）
# 两条历史 Base 不同但都指向本地 mock（127.0.0.1 与 localhost），Find-HdmCandidates 会同时命中两个目标；
# -ScanRanges 固定 TEST-NET，避免枚举本机 /24 干扰。
$cacheMulti = Join-Path $env:TEMP ('h3c-disc-multi-' + [guid]::NewGuid().ToString('N') + '.json')
foreach ($b in @('http://127.0.0.1:19080', 'http://localhost:19080')) {
    Set-HdmSessionCacheEntry (Get-HdmSessionCacheKey -Base $b -User $user) @{
        base = $b; user = $user; vendor = 'H3C'; token = ''; sessionId = ''
        expiresUtc = $null; updatedUtc = (Get-Date).ToUniversalTime().ToString('o'); lastOkUtc = (Get-Date).ToUniversalTime().ToString('o')
    } -Path $cacheMulti
}
$env:H3C_SESSION_CACHE = $cacheMulti; $env:H3C_DISCOVER_NO_DEFAULTS = '1'
$outDirMulti = Join-Path $env:TEMP ('h3c-disc-multi-out-' + [guid]::NewGuid().ToString('N'))
try {
    Start-Mock -AuthMode Basic
    $outMulti = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -User $user -Json `
        -ScanRanges '192.0.2.0/32' -TimeoutSec 10 -Yes -OutDir $outDirMulti | Out-String)
    Assert-Equal $LASTEXITCODE 0 -Msg "多候选应 exit 0（输出：$outMulti）"
    $jm = $outMulti | ConvertFrom-Json
    Assert-Equal $jm.count 2 -Msg "多候选数量应为 2（实际：$($jm.count)）"
    Assert-Equal ($null -eq $jm.selected) $true -Msg '多候选时 selected 应为空'
    $bases = @($jm.candidates | ForEach-Object { [string]$_.base })
    Assert-Equal ($bases -contains 'http://127.0.0.1:19080') $true -Msg "候选应含 127.0.0.1（实际：$($bases -join ',')）"
    Assert-Equal ($bases -contains 'http://localhost:19080') $true -Msg "候选应含 localhost（实际：$($bases -join ',')）"
    $rm = Get-Content -LiteralPath (Join-Path $outDirMulti 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal $rm.count 2 -Msg 'result.json 的 count 应与 stdout 一致'
    Assert-Equal ($null -eq $rm.selected) $true -Msg 'result.json 的 selected 应为空'
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $outDirMulti -ErrorAction SilentlyContinue
    $env:H3C_SESSION_CACHE = $oldCache; $env:H3C_DISCOVER_NO_DEFAULTS = $oldSkip
    Remove-Item -Force $cacheMulti -ErrorAction SilentlyContinue
}

# 参数错误 → exit 1（整串非法 CIDR，无逗号）
$out = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -ScanRanges 'not-a-cidr' -Json 2>&1 | Out-String)
Assert-Equal $LASTEXITCODE 1 -Msg "非法网段应 exit 1（输出：$out）"

Remove-Item -Force $cache -ErrorAction SilentlyContinue
$sw.Stop()
Write-Output ("耗时 {0:0.0}s" -f $sw.Elapsed.TotalSeconds)
Write-Output 'PASS: test-discover-script.ps1 全部通过'
