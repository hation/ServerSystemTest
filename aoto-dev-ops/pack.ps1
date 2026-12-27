# pack.ps1
# 打包 aoto-dev-ops 发布物：dist/h3c-batch-osdeploy.zip 与 dist/h3c-batch-osdeploy-v<version>.zip。
# 只打包运行所需文件；排除 tests/、docs/superpowers/、.superpowers/、dist/、outputs/ 与任何凭据文件。
[CmdletBinding()]
param(
    [string]$OutputDir = ''
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = Join-Path $root 'dist'
}

$versionFile = Join-Path $root 'VERSION'
if (-not (Test-Path -LiteralPath $versionFile -PathType Leaf)) {
    throw "缺少 VERSION 文件：$versionFile"
}
$version = ((Get-Content -LiteralPath $versionFile -Raw) -replace '\s', '')
if ($version -notmatch '^\d+\.\d+\.\d+$') {
    throw "VERSION 格式非法：$version"
}

# ---- 共享层前置：先物化 shared/ 到各工具本地路径，再校验无漂移（失败即中止打包）----
$gitRoot = Split-Path -Parent $root
$syncScript = Join-Path $gitRoot 'build\Sync-Shared.ps1'
$syncTest   = Join-Path $gitRoot 'build\Test-SharedSync.ps1'
foreach ($s in @($syncScript, $syncTest)) {
    if (-not (Test-Path -LiteralPath $s -PathType Leaf)) { throw "缺少共享层脚本：$s" }
}
Write-Host '==> Sync-Shared（物化 shared/ 到各工具本地路径）...'
& powershell -NoProfile -ExecutionPolicy Bypass -File $syncScript
if ($LASTEXITCODE -ne 0) { throw ("Sync-Shared 失败，退出码 {0}" -f $LASTEXITCODE) }
Write-Host '==> Test-SharedSync（漂移校验）...'
& powershell -NoProfile -ExecutionPolicy Bypass -File $syncTest
if ($LASTEXITCODE -ne 0) { throw ("Test-SharedSync 检测到 shared 漂移，退出码 {0}" -f $LASTEXITCODE) }

# vendor 运行库根（其内容由 build/Sync-Shared.ps1 物化，禁止手改）
$vendorRoot = Join-Path $root 'vendor'

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Copy-IntoStaging {
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Destination,
        [string]$Filter = '*'
    )
    if (-not (Test-Path -LiteralPath $Source -PathType Container)) { return }
    Get-ChildItem -LiteralPath $Source -Recurse -File -Filter $Filter | ForEach-Object {
        $relative = $_.FullName.Substring($Source.Length).TrimStart('\', '/')
        $target = Join-Path $Destination $relative
        $targetDir = Split-Path -Parent $target
        if (-not (Test-Path -LiteralPath $targetDir -PathType Container)) {
            New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
        }
        Copy-Item -LiteralPath $_.FullName -Destination $target -Force
    }
}

function New-ZipFromDirectory {
    # 自建条目：.NET Framework 的 CreateFromDirectory 在 Windows 上写入反斜杠路径，
    # 这里统一改为正斜杠，保证 zip 内路径为 templates/...、scripts/... 的通用形式。
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Destination
    )
    if (Test-Path -LiteralPath $Destination -PathType Leaf) {
        Remove-Item -LiteralPath $Destination -Force
    }
    $baseDir = $Source.TrimEnd('\', '/')
    $files = @(Get-ChildItem -LiteralPath $Source -Recurse -File)
    $stream = [System.IO.File]::Open($Destination, [System.IO.FileMode]::Create)
    try {
        $archive = New-Object System.IO.Compression.ZipArchive($stream, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            foreach ($file in $files) {
                $relative = $file.FullName.Substring($baseDir.Length).TrimStart('\', '/').Replace('\', '/')
                $entry = $archive.CreateEntry($relative, [System.IO.Compression.CompressionLevel]::Optimal)
                $entryStream = $entry.Open()
                try {
                    $input = [System.IO.File]::OpenRead($file.FullName)
                    try { $input.CopyTo($entryStream) } finally { $input.Dispose() }
                } finally {
                    $entryStream.Dispose()
                }
            }
        } finally {
            $archive.Dispose()
        }
    } finally {
        $stream.Dispose()
    }
}

if (-not (Test-Path -LiteralPath $OutputDir -PathType Container)) {
    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
}

$staging = Join-Path ([System.IO.Path]::GetTempPath()) ('bat-pack-' + [guid]::NewGuid().ToString('N'))
try {
    New-Item -ItemType Directory -Path $staging -Force | Out-Null

    # 根目录运行文件
    foreach ($name in @('Batch-OSDeploy.ps1', 'VERSION', 'README.md')) {
        $file = Join-Path $root $name
        if (Test-Path -LiteralPath $file -PathType Leaf) {
            Copy-Item -LiteralPath $file -Destination (Join-Path $staging $name) -Force
        }
    }

    # 操作手册（只带 docs/operation-manual.md，排除 docs/superpowers/）
    $manual = Join-Path $root 'docs/operation-manual.md'
    if (Test-Path -LiteralPath $manual -PathType Leaf) {
        $docsDest = Join-Path $staging 'docs'
        New-Item -ItemType Directory -Path $docsDest -Force | Out-Null
        Copy-Item -LiteralPath $manual -Destination (Join-Path $docsDest 'operation-manual.md') -Force
    }

    # 运行脚本
    Copy-IntoStaging -Source (Join-Path $root 'scripts') -Destination (Join-Path $staging 'scripts') -Filter '*.ps1'

    # 配置样例（只带 *.sample.*，避免真实凭据入包）
    $configSource = Join-Path $root 'config'
    if (Test-Path -LiteralPath $configSource -PathType Container) {
        foreach ($file in @(Get-ChildItem -LiteralPath $configSource -File | Where-Object { $_.Name -like '*.sample.*' })) {
            $configDest = Join-Path $staging 'config'
            if (-not (Test-Path -LiteralPath $configDest -PathType Container)) {
                New-Item -ItemType Directory -Path $configDest -Force | Out-Null
            }
            Copy-Item -LiteralPath $file.FullName -Destination (Join-Path $configDest $file.Name) -Force
        }
    }

    # 应答文件模板
    Copy-IntoStaging -Source (Join-Path $root 'templates') -Destination (Join-Path $staging 'templates')

    # vendor 运行库（Redfish + Brand 以及后续新增的 *.ps1 一并打包）
    if (Test-Path -LiteralPath $vendorRoot -PathType Container) {
        $vendorDir = Join-Path $staging 'vendor'
        foreach ($vendorFile in @(Get-ChildItem -LiteralPath $vendorRoot -File -Filter '*.ps1')) {
            if (-not (Test-Path -LiteralPath $vendorDir -PathType Container)) {
                New-Item -ItemType Directory -Path $vendorDir -Force | Out-Null
            }
            Copy-Item -LiteralPath $vendorFile.FullName -Destination (Join-Path $vendorDir $vendorFile.Name) -Force
        }
    }

    # 品牌 profile（vendor/brands/ 下除 _template.* 外的全部文件）
    $brandSource = Join-Path $vendorRoot 'brands'
    if (Test-Path -LiteralPath $brandSource -PathType Container) {
        $brandDest = Join-Path $staging 'vendor/brands'
        New-Item -ItemType Directory -Path $brandDest -Force | Out-Null
        Get-ChildItem -LiteralPath $brandSource -File | Where-Object { $_.Name -notlike '_template.*' } |
            ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $brandDest $_.Name) -Force }
    }

    # 通用 HDM 发现组件（CLI discover 依赖其入口）
    $componentSource = Join-Path $root 'components/HdmDiscovery'
    if (Test-Path -LiteralPath $componentSource -PathType Container) {
        Copy-IntoStaging -Source $componentSource -Destination (Join-Path $staging 'components/HdmDiscovery')
    }

    # 打包前必需条目校验
    foreach ($required in @('vendor/H3C-Redfish-Lib.ps1', 'vendor/H3C-Brand-Lib.ps1', 'vendor/brands/h3c.brand.json', 'vendor/brands/_default.brand.json', 'components/HdmDiscovery/Invoke-HdmDiscovery.ps1', 'templates/kylin-v10sp3-desktop.template', 'templates/kylin-v10sp3-minimal.template', 'templates/windows-server2022.template')) {
        if (-not (Test-Path -LiteralPath (Join-Path $staging $required) -PathType Leaf)) {
            throw "发布包缺少必需文件：$required"
        }
    }

    $zipNames = @(
        'h3c-batch-osdeploy.zip',
        ("h3c-batch-osdeploy-v{0}.zip" -f $version)
    )
    foreach ($zipName in $zipNames) {
        $zipPath = Join-Path $OutputDir $zipName
        New-ZipFromDirectory -Source $staging -Destination $zipPath
        Write-Output $zipPath
    }
} finally {
    if (Test-Path -LiteralPath $staging) {
        Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
    }
}
