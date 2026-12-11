# tests/test-hdm-discovery.ps1
# HdmDiscovery 组件契约测试：通过假探针 wrappers 在子进程中验证退出码与 JSON。
. "$PSScriptRoot/Bat-TestHelpers.ps1"

$root = Split-Path -Parent $PSScriptRoot
$component = Join-Path $root 'components/HdmDiscovery/Invoke-HdmDiscovery.ps1'
$tmp = Join-Path $env:TEMP ('hdm-discovery-test-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null

$wrapper = Join-Path $tmp 'run.ps1'
$cachePath = Join-Path $tmp 'cache.json'
@'
# 不用 param(...)：-Extra 后可能出现 -Brands 等组件参数名，
# 会被 param 块当作 wrapper 自身的参数而绑定失败；直接解析 $args 透传更稳。
$Component = ''
$Cache = ''
$Extra = @()
$i = 0
while ($i -lt $args.Count) {
    switch ([string]$args[$i]) {
        '-Component' { $Component = [string]$args[$i + 1]; $i += 2 }
        '-Cache'     { $Cache = [string]$args[$i + 1]; $i += 2 }
        '-Extra'     {
            if ($i + 1 -le $args.Count - 1) { $Extra = @($args[($i + 1)..($args.Count - 1)]) }
            $i = $args.Count
        }
        default      { $i++ }
    }
}
$probe = {
    param($t)
    switch ([string]$t.Ip) {
        '10.9.9.9'  { [pscustomobject]@{ Vendor = 'H3C';  AuthRequired = $false } }
        '10.9.9.10' { [pscustomobject]@{ Vendor = 'Dell'; AuthRequired = $true } }
        default     { $null }
    }
}
& $Component -Ranges @('10.9.9.9', '10.9.9.10', '10.9.9.11') -Ports @(443) -TimeoutSec 5 `
    -User 'admin' -PassEnv '' -SessionCachePath $Cache `
    -ProbeScript $probe -Json @Extra
exit $LASTEXITCODE
'@ | Set-Content -LiteralPath $wrapper -Encoding UTF8

function Invoke-Child {
    param([string[]]$Arguments)
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $wrapper @Arguments 2>&1 | Out-String
    return [pscustomobject]@{ Code = $LASTEXITCODE; Output = $out }
}

try {
    $run = Invoke-Child -Arguments @('-Component', $component, '-Cache', $cachePath)
    Assert-Equal $run.Code 0 $run.Output
    Assert-True ($run.Output.IndexOf('{') -ge 0) ('输出应包含 JSON：' + $run.Output)
    $json = $run.Output.Substring($run.Output.IndexOf('{'))
    $result = $json | ConvertFrom-Json
    Assert-Equal @($result.candidates).Count 2 '应发现 2 个候选'
    Assert-Equal @($result.scanned).Count 3 '应记录 3 个扫描目标'
    Assert-Equal $result.summary.targets 3 'summary.targets'
    Assert-Equal $result.summary.hosts 3 'summary.hosts'
    Assert-Equal $result.summary.open 2 'summary.open'
    Assert-Equal $result.summary.candidates 2 'summary.candidates'
    # 候选超集 11 个字段齐全且顺序固定（统一契约）
    Assert-Equal ((@($result.candidates[0].PSObject.Properties.Name)) -join ',') `
        'ip,port,brand,base,source,authRequired,scheme,user,product,serial,vendor' '候选字段应齐全且顺序固定'
    # scanned 四枚举：open（已发现的 10.9.9.9）/ closed（10.9.9.11）/ filtered（品牌过滤后 10.9.9.10）
    Assert-Equal (@($result.scanned | Where-Object { $_.ip -eq '10.9.9.9' })[0].state) 'open'
    Assert-Equal (@($result.scanned | Where-Object { $_.ip -eq '10.9.9.11' })[0].state) 'closed'

    $filtered = Invoke-Child -Arguments @('-Component', $component, '-Cache', $cachePath, '-Extra', '-Brands', 'h3c')
    Assert-True ($filtered.Output.IndexOf('{') -ge 0) ('过滤输出应包含 JSON：' + $filtered.Output)
    $fr = ($filtered.Output.Substring($filtered.Output.IndexOf('{'))) | ConvertFrom-Json
    Assert-Equal @($fr.candidates).Count 1 '品牌过滤应只留 H3C'
    Assert-Equal (@($fr.scanned | Where-Object { $_.ip -eq '10.9.9.10' })[0].state) 'filtered'
} finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
