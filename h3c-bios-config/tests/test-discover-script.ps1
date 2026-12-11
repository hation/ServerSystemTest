# tests/test-discover-script.ps1
# Task 4 测试：H3C-Discover.ps1 机器可读入口（统一契约 JSON / 退出码 / result.json）
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-discover-script.ps1

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'test-helpers.ps1')
. (Join-Path $PSScriptRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\H3C-Redfish-Lib.ps1')

$MockBase = Get-TestMockBase
$localBase = 'http://localhost:' + ([uri]$MockBase).Port

$scriptPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts\H3C-Discover.ps1'
$cache = Join-Path $env:TEMP ('h3c-disc-script-' + [guid]::NewGuid().ToString('N') + '.json')
$user = 'admin'
$pass = 'P@ssw0rd-Rev1ew-XYZ'
$sw = [Diagnostics.Stopwatch]::StartNew()

# 历史命中 → 单候选 JSON 契约（子进程继承 H3C_SESSION_CACHE / H3C_DISCOVER_NO_DEFAULTS）
# -ScanRanges 固定到 TEST-NET，避免枚举本机 /24（多网卡时目标翻倍、预扫吃满 TimeoutSec 预算导致 flaky）；
# cache 目标不受 -Subnets 影响，仍会以 source='cache' 命中。
Set-HdmSessionCacheEntry (Get-HdmSessionCacheKey -Base $MockBase -User $user) @{
    base = $MockBase; user = $user; vendor = 'H3C'; token = ''; sessionId = ''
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
    Assert-Equal $j.command 'discover'
    Assert-Equal @($j.candidates).Count 1
    Assert-Equal $j.candidates[0].base $MockBase
    Assert-Equal $j.candidates[0].user $user
    Assert-Equal $j.candidates[0].source 'cache'
    # 候选 11 个字段齐全且顺序固定
    Assert-Equal ((@($j.candidates[0].PSObject.Properties.Name)) -join ',') `
        'ip,port,brand,base,source,authRequired,scheme,user,product,serial,vendor' -Msg '候选字段应齐全且顺序固定'
    Assert-Equal $j.summary.candidates 1 -Msg 'summary.candidates 应为 1'
    # 不得输出密码（用独特口令，避免与用户名相同被弱断言放过）
    Assert-Equal ($out -notmatch [regex]::Escape($pass)) $true -Msg 'stdout 不得输出密码'
    Assert-Equal (Test-Path -LiteralPath (Join-Path $outDir 'result.json')) $true -Msg '应写 result.json'
    $resultPath = Join-Path $outDir 'result.json'
    $rawResult = Get-Content -LiteralPath $resultPath -Raw -Encoding UTF8
    Assert-Equal ($rawResult -notmatch [regex]::Escape($pass)) $true -Msg 'result.json 不得含密码'
    # result.json 必须是 UTF-8 无 BOM（GUI/工具按 UTF-8 读取，BOM 会导致解析失败）
    $bomBytes = [IO.File]::ReadAllBytes($resultPath)
    Assert-Equal (((@($bomBytes[0..2]) | ForEach-Object { $_.ToString('X2') }) -join ' ') -ne 'EF BB BF') $true -Msg 'result.json 应为 UTF-8 无 BOM'
    $rj = $rawResult | ConvertFrom-Json
    Assert-Equal $rj.command 'discover'
    Assert-Equal @($rj.candidates).Count 1 -Msg 'result.json 的 candidates 应与 stdout 一致'
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $outDir -ErrorAction SilentlyContinue
    $env:H3C_SESSION_CACHE = $oldCache; $env:H3C_DISCOVER_NO_DEFAULTS = $oldSkip
}

# 0 台 → exit 1、command=discover、candidates 为空
$cacheEmpty = Join-Path $env:TEMP ('h3c-disc-empty-' + [guid]::NewGuid().ToString('N') + '.json')
$env:H3C_SESSION_CACHE = $cacheEmpty; $env:H3C_DISCOVER_NO_DEFAULTS = '1'
try {
    $out = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -User $user -Json -ScanRanges '192.0.2.0/32' -TimeoutSec 3 -Yes | Out-String)
    Assert-Equal $LASTEXITCODE 1 -Msg "0 台应 exit 1（输出：$out）"
    $j = $out | ConvertFrom-Json
    Assert-Equal $j.command 'discover'
    Assert-Equal @($j.candidates).Count 0
    Assert-Equal $j.summary.candidates 0

    # -ScanRanges 支持逗号分隔（-File 传参下整串只是一个元素）：
    # 拆分成功 → 进入正常发现流程（0 台 → exit 1）；若未拆分会因整串非法而在参数校验处 exit 2
    foreach ($ranges in @('192.0.2.0/32,198.51.100.0/32', '192.0.2.0/32, 198.51.100.0/32')) {
        $outCsv = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -User $user -Json -ScanRanges $ranges -TimeoutSec 3 -Yes | Out-String)
        Assert-Equal $LASTEXITCODE 1 -Msg "逗号分隔网段 '$ranges' 应走正常发现流程（非参数错误 exit 2）（输出：$outCsv）"
        $jc = $outCsv | ConvertFrom-Json
        Assert-Equal @($jc.candidates).Count 0 -Msg "逗号分隔网段 '$ranges' 应扫描成功但 0 台"
    }

    # 逗号分隔里出现非法项仍应 exit 2（参数错误）
    # 新契约下入口对非法范围会写 stderr；EAP=Stop 时 2>&1 会把原生 stderr 升级为终止错误，故此处临时放宽
    $eapBad = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try {
        $outBad = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -Json -ScanRanges '192.0.2.0/32,not-a-cidr' 2>&1 | Out-String)
    } finally { $ErrorActionPreference = $eapBad }
    Assert-Equal $LASTEXITCODE 2 -Msg "逗号分隔中含非法网段应 exit 2（输出：$outBad）"
} finally {
    $env:H3C_SESSION_CACHE = $oldCache; $env:H3C_DISCOVER_NO_DEFAULTS = $oldSkip
    Remove-Item -Force $cacheEmpty -ErrorAction SilentlyContinue
}

# 多候选 → exit 0、candidates=2（GUI 据此要求用户用 -Base 明确目标）
# 两条历史 Base 不同但都指向本地 mock（127.0.0.1 与 localhost），Find-HdmCandidates 会同时命中两个目标；
# -ScanRanges 固定 TEST-NET，避免枚举本机 /24 干扰。
$cacheMulti = Join-Path $env:TEMP ('h3c-disc-multi-' + [guid]::NewGuid().ToString('N') + '.json')
foreach ($b in @($MockBase, $localBase)) {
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
    Assert-Equal $jm.command 'discover'
    Assert-Equal @($jm.candidates).Count 2 -Msg "多候选数量应为 2（实际：$(@($jm.candidates).Count)）"
    $bases = @($jm.candidates | ForEach-Object { [string]$_.base })
    Assert-Equal ($bases -contains $MockBase) $true -Msg "候选应含 127.0.0.1（实际：$($bases -join ',')）"
    Assert-Equal ($bases -contains $localBase) $true -Msg "候选应含 localhost（实际：$($bases -join ',')）"
    $rm = Get-Content -LiteralPath (Join-Path $outDirMulti 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Equal @($rm.candidates).Count 2 -Msg 'result.json 的 candidates 应与 stdout 一致'
} finally {
    Stop-Mock
    Remove-Item -Recurse -Force $outDirMulti -ErrorAction SilentlyContinue
    $env:H3C_SESSION_CACHE = $oldCache; $env:H3C_DISCOVER_NO_DEFAULTS = $oldSkip
    Remove-Item -Force $cacheMulti -ErrorAction SilentlyContinue
}

# 参数错误 → exit 2（整串非法 CIDR，无逗号；入口对非法范围会写 stderr，临时放宽 EAP 以捕获）
$eapBad = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
try {
    $out = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -ScanRanges 'not-a-cidr' -Json 2>&1 | Out-String)
} finally { $ErrorActionPreference = $eapBad }
Assert-Equal $LASTEXITCODE 2 -Msg "非法网段应 exit 2（输出：$out）"

Remove-Item -Force $cache -ErrorAction SilentlyContinue
$sw.Stop()
Write-Output ("耗时 {0:0.0}s" -f $sw.Elapsed.TotalSeconds)
Write-Output 'PASS: test-discover-script.ps1 全部通过'
