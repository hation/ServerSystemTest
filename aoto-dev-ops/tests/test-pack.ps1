# tests/test-pack.ps1
# 发布包契约测试：pack.ps1 产物结构、vendor 双库完整性与可加载性。
. "$PSScriptRoot/Bat-TestHelpers.ps1"

$root = Split-Path -Parent $PSScriptRoot
$pack = Join-Path $root 'pack.ps1'
$version = ((Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw) -replace '\s', '')

function Invoke-ChildProcess {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [string[]]$Arguments = @()
    )
    $text = & $FilePath @Arguments 2>&1 | Out-String
    return [pscustomobject]@{ Code = $LASTEXITCODE; Output = $text }
}

$tmp = Join-Path $env:TEMP ('bat-pack-test-' + [guid]::NewGuid().ToString('N'))
$outDir = Join-Path $tmp 'dist'
$extractDir = Join-Path $tmp 'extract'
New-Item -ItemType Directory -Path $tmp -Force | Out-Null

try {
    # 1) 打包成功
    $packRun = Invoke-ChildProcess -FilePath 'powershell' -Arguments @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $pack, '-OutputDir', $outDir)
    Assert-Equal $packRun.Code 0 ("pack.ps1 应 exit 0；输出：" + $packRun.Output.Trim())

    # 2) 两个 zip 均存在
    $zipPlain = Join-Path $outDir 'h3c-batch-osdeploy.zip'
    $zipVersion = Join-Path $outDir ('h3c-batch-osdeploy-v{0}.zip' -f $version)
    Assert-True (Test-Path -LiteralPath $zipPlain -PathType Leaf) '应生成 h3c-batch-osdeploy.zip'
    Assert-True (Test-Path -LiteralPath $zipVersion -PathType Leaf) '应生成带版本号的 zip'

    # 3) 解压并检查包内容
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::ExtractToDirectory($zipVersion, $extractDir)

    $zip = [System.IO.Compression.ZipFile]::OpenRead($zipVersion)
    try {
        $entries = @($zip.Entries | ForEach-Object { $_.FullName })
    } finally {
        $zip.Dispose()
    }

    foreach ($required in @(
            'Batch-OSDeploy.ps1',
            'VERSION',
            'README.md',
            'docs/operation-manual.md',
            'vendor/H3C-Redfish-Lib.ps1',
            'vendor/H3C-Brand-Lib.ps1',
            'vendor/brands/h3c.brand.json',
            'vendor/brands/_default.brand.json')) {
        Assert-True (@($entries | Where-Object { $_ -eq $required }).Count -eq 1) ("包内应包含 " + $required)
    }
    Assert-True (@($entries | Where-Object { $_ -match '^vendor/brands/.+\.brand\.json$' }).Count -ge 8) '包内应包含品牌 profile'
    Assert-True (@($entries | Where-Object { $_ -match '_template\.' }).Count -eq 0) '包内不得包含 _template 文件'
    Assert-True (@($entries | Where-Object { $_ -match '^scripts/.+\.ps1$' }).Count -gt 0) '包内应包含 scripts/ 脚本'
    Assert-True (@($entries | Where-Object { $_ -match '^templates/.+' }).Count -gt 0) '包内应包含 templates/'
    Assert-True (@($entries | Where-Object { $_ -match '^tests/' }).Count -eq 0) '包内不得包含 tests/'
    Assert-True (@($entries | Where-Object { $_ -match '^docs/superpowers/' }).Count -eq 0) '包内不得包含 docs/superpowers/'
    Assert-True (@($entries | Where-Object { $_ -match '^outputs/' }).Count -eq 0) '包内不得包含 outputs/'
    Assert-True (@($entries | Where-Object { $_ -match '(?i)credential' }).Count -eq 0) '包内不得包含凭据文件'
    Assert-True (@($entries | Where-Object { $_ -eq 'config/deploy.json' }).Count -eq 0) '包内不得包含真实 deploy.json'

    # 4) 解压后的 vendor 可独立加载：Redfish 库会 dot-source Brand 库
    $probe = Join-Path $tmp 'probe-vendor.ps1'
    @'
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\extract\vendor\H3C-Redfish-Lib.ps1"
if (-not (Get-Command Find-HdmScan -ErrorAction SilentlyContinue)) { throw 'vendor 加载后未定义 Find-HdmScan' }
if (-not (Get-Command Find-HdmCandidates -ErrorAction SilentlyContinue)) { throw 'vendor 加载后未定义 Find-HdmCandidates' }
Write-Output 'PROBE-OK'
exit 0
'@ | Set-Content -LiteralPath $probe -Encoding UTF8
    $probeRun = Invoke-ChildProcess -FilePath 'powershell' -Arguments @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $probe)
    Assert-Equal $probeRun.Code 0 ("解压后的 vendor 应可加载；输出：" + $probeRun.Output.Trim())

    Write-Output 'test-pack: PASS'
} finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
