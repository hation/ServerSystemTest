# tests/test-discover-vendors.ps1
# Task 12 测试：自动发现品牌化（各品牌 Mock → Discover 返回统一 vendor，输出字段不变）。
# 运行：powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-discover-vendors.ps1
#
# 覆盖：H3C / XorcoreBMC / Dell / HPE / Huawei / Lenovo / Inspur / Unknown 八种品牌，
# 通过历史缓存命中本地 Mock，H3C-Discover.ps1 输出的 vendor 与品牌一致，候选 11 个字段顺序不变。

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$script:testRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $script:testRoot 'test-helpers.ps1')
. (Join-Path $script:testRoot 'Mock-Redfish-Server.ps1')
. (Join-Path (Split-Path -Parent $script:testRoot) 'scripts\H3C-Redfish-Lib.ps1')

$script:rootDir = Split-Path -Parent $script:testRoot
$script:discoverScript = Join-Path $script:rootDir 'scripts\H3C-Discover.ps1'
$MockBase = Get-TestMockBase
$user = 'admin'
$pass = 'P@ssw0rd-Disc-Vendor-XYZ'

$cache = Join-Path $env:TEMP ('mb-discover-vendors-' + [guid]::NewGuid().ToString('N') + '.json')
$oldCache = $env:H3C_SESSION_CACHE
$oldSkip = $env:H3C_DISCOVER_NO_DEFAULTS
$env:H3C_SESSION_CACHE = $cache
$env:H3C_DISCOVER_NO_DEFAULTS = '1'

function Invoke-DiscoverJson {
    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script:discoverScript,
                '-User', $user, '-Pass', $pass, '-Json', '-TimeoutSec', '10',
                '-ScanRanges', '192.0.2.0/32', '-Yes')
    $out = (& powershell.exe @psArgs | Out-String)
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
}

$cases = @(
    @{ Name = 'H3C';         Brand = '';        FruGen = 'Legacy'; Expect = 'H3C' },
    @{ Name = 'XorcoreBMC';  Brand = '';        FruGen = 'Bmc';    Expect = 'XorcoreBMC' },
    @{ Name = 'HPE';         Brand = 'HPE';     FruGen = 'Legacy'; Expect = 'HPE' },
    @{ Name = 'Dell';        Brand = 'Dell';    FruGen = 'Legacy'; Expect = 'Dell' },
    @{ Name = 'Huawei';      Brand = 'Huawei';  FruGen = 'Legacy'; Expect = 'Huawei' },
    @{ Name = 'Lenovo';      Brand = 'Lenovo';  FruGen = 'Legacy'; Expect = 'Lenovo' },
    @{ Name = 'Inspur';      Brand = 'Inspur';  FruGen = 'Legacy'; Expect = 'Inspur' },
    @{ Name = 'Unknown';     Brand = 'Unknown'; FruGen = 'Legacy'; Expect = 'Unknown' }
)

try {
    foreach ($c in $cases) {
        Set-HdmSessionCacheEntry (Get-HdmSessionCacheKey -Base $MockBase -User $user) @{
            base = $MockBase; user = $user; vendor = 'H3C'; token = ''; sessionId = ''
            expiresUtc = $null
            updatedUtc = (Get-Date).ToUniversalTime().ToString('o')
            lastOkUtc = (Get-Date).ToUniversalTime().ToString('o')
        } -Path $cache

        if ([string]::IsNullOrWhiteSpace($c.Brand)) {
            if ($c.FruGen -eq 'Bmc') { Start-Mock -AuthMode Basic -FruGen 'Bmc' }
            else { Start-Mock -AuthMode Basic }
        } else {
            Start-Mock -AuthMode Basic -Brand $c.Brand
        }
        try {
            $r = Invoke-DiscoverJson
            Assert-Equal $r.ExitCode 0 ("{0} Discover 应 exit 0（输出：{1}）" -f $c.Name, $r.Output)
            $j = $r.Output | ConvertFrom-Json
            Assert-Equal @($j.candidates).Count 1 ("{0} 应发现 1 台候选（实际：{1}）" -f $c.Name, @($j.candidates).Count)
            Assert-Equal ([string]$j.candidates[0].base) $MockBase ("{0} 候选 base 应为 Mock" -f $c.Name)
            Assert-Equal ([string]$j.candidates[0].vendor) $c.Expect ("{0} 候选 vendor 应为 {1}（实际：{2}）" -f $c.Name, $c.Expect, $j.candidates[0].vendor)
            $fields = (@($j.candidates[0].PSObject.Properties.Name)) -join ','
            Assert-Equal $fields 'ip,port,brand,base,source,authRequired,scheme,user,product,serial,vendor' ("{0} 候选字段应齐全且顺序固定" -f $c.Name)
            Assert-Equal ($r.Output -notmatch [regex]::Escape($pass)) $true ("{0} stdout 不得输出密码" -f $c.Name)
        } finally {
            Stop-Mock
        }
    }
} finally {
    Stop-Mock
    $env:H3C_SESSION_CACHE = $oldCache
    $env:H3C_DISCOVER_NO_DEFAULTS = $oldSkip
    Remove-Item -Force $cache -ErrorAction SilentlyContinue
}

Write-Output 'PASS: test-discover-vendors.ps1 全部通过'
exit 0
