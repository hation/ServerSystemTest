# pack-gui.ps1
# Build and package the Aoto DevOps GUI (self-contained win-x64) together with
# the CLI runtime files.
# Outputs: dist/aoto-dev-ops-gui.zip and dist/aoto-dev-ops-gui-v<version>.zip
# ASCII only. Reruns are deterministic: stale archives are removed first and
# the temp work directory is always cleaned up.
[CmdletBinding()]
param(
    [string]$OutputDir = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$guiRoot = $PSScriptRoot
$root = Split-Path -Parent $guiRoot
if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = Join-Path $root 'dist'
}

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Copy-TreeFiles {
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Destination,
        [string]$Filter = '*'
    )

    if (-not (Test-Path -LiteralPath $Source -PathType Container)) {
        throw "Missing source directory: $Source"
    }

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
    # Build entries manually so zip paths always use forward slashes and the
    # entry list stays identical between the two generated archives.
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

function Get-ZipEntryList {
    param([Parameter(Mandatory = $true)][string]$Path)

    $archive = [System.IO.Compression.ZipFile]::OpenRead($Path)
    try {
        @($archive.Entries | ForEach-Object { $_.FullName.Replace('\', '/') } | Sort-Object)
    } finally {
        $archive.Dispose()
    }
}

try {
    $versionFile = Join-Path $root 'VERSION'
    if (-not (Test-Path -LiteralPath $versionFile -PathType Leaf)) {
        throw "Missing VERSION file: $versionFile"
    }

    $version = ((Get-Content -LiteralPath $versionFile -Raw) -replace '\s', '')
    if ($version -notmatch '^\d+\.\d+\.\d+$') {
        throw "Invalid VERSION value: $version"
    }

    # Materialize shared/ -> tool-local paths and verify no drift before packaging.
    $gitRoot = Split-Path -Parent $root
    $syncScript = Join-Path $gitRoot 'build\Sync-Shared.ps1'
    $syncTest   = Join-Path $gitRoot 'build\Test-SharedSync.ps1'
    foreach ($s in @($syncScript, $syncTest)) {
        if (-not (Test-Path -LiteralPath $s -PathType Leaf)) { throw "Missing shared script: $s" }
    }
    & powershell -NoProfile -ExecutionPolicy Bypass -File $syncScript
    if ($LASTEXITCODE -ne 0) { throw "Sync-Shared failed with exit code $LASTEXITCODE" }
    & powershell -NoProfile -ExecutionPolicy Bypass -File $syncTest
    if ($LASTEXITCODE -ne 0) { throw "Test-SharedSync detected shared drift, exit code $LASTEXITCODE" }

    $csproj = Join-Path $guiRoot 'src/AotoDevOpsGui/AotoDevOpsGui.csproj'
    if (-not (Test-Path -LiteralPath $csproj -PathType Leaf)) {
        throw "Missing project file: $csproj"
    }

    if (-not (Test-Path -LiteralPath $OutputDir -PathType Container)) {
        New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
    }

    # Remove stale GUI archives so repeated runs produce the same output set.
    Get-ChildItem -LiteralPath $OutputDir -File -Filter 'aoto-dev-ops-gui*.zip' -ErrorAction SilentlyContinue |
        ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force }

    $workDir = Join-Path ([System.IO.Path]::GetTempPath()) ('aoto-gui-pack-' + [guid]::NewGuid().ToString('N'))
    $publishDir = Join-Path $workDir 'publish'
    $packageDir = Join-Path $workDir 'package'

    try {
        New-Item -ItemType Directory -Path $publishDir -Force | Out-Null
        New-Item -ItemType Directory -Path $packageDir -Force | Out-Null

        $publishArgs = @(
            'publish', $csproj,
            '-c', 'Release',
            '-r', 'win-x64',
            '--self-contained', 'true',
            '-o', $publishDir,
            '--nologo'
        )
        & dotnet @publishArgs
        if ($LASTEXITCODE -ne 0) {
            throw "dotnet publish failed with exit code $LASTEXITCODE"
        }

        # Published app (single-file exe; copy any extra runtime file as well).
        $publishFiles = @(Get-ChildItem -LiteralPath $publishDir -Recurse -File |
            Where-Object { $_.Extension -ne '.pdb' -and $_.Extension -ne '.xml' })
        if ($publishFiles.Count -eq 0) {
            throw "dotnet publish produced no files: $publishDir"
        }

        foreach ($file in $publishFiles) {
            $relative = $file.FullName.Substring($publishDir.Length).TrimStart('\', '/')
            $target = Join-Path $packageDir $relative
            $targetDir = Split-Path -Parent $target
            if (-not (Test-Path -LiteralPath $targetDir -PathType Container)) {
                New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
            }

            Copy-Item -LiteralPath $file.FullName -Destination $target -Force
        }

        $exeName = 'Aoto-DevOps-Gui.exe'
        if (-not (Test-Path -LiteralPath (Join-Path $packageDir $exeName) -PathType Leaf)) {
            throw "Published executable not found in staging: $exeName"
        }

        # CLI runtime files required by ScriptLocator / Batch-OSDeploy.ps1.
        foreach ($name in @('Batch-OSDeploy.ps1', 'VERSION', 'README.md')) {
            $source = Join-Path $root $name
            if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
                throw "Missing runtime file: $source"
            }

            Copy-Item -LiteralPath $source -Destination (Join-Path $packageDir $name) -Force
        }

        $docsDest = Join-Path $packageDir 'docs'
        New-Item -ItemType Directory -Path $docsDest -Force | Out-Null
        $manual = Join-Path $root 'docs/operation-manual.md'
        if (-not (Test-Path -LiteralPath $manual -PathType Leaf)) {
            throw "Missing manual: $manual"
        }

        Copy-Item -LiteralPath $manual -Destination (Join-Path $docsDest 'operation-manual.md') -Force

        Copy-TreeFiles -Source (Join-Path $root 'scripts') -Destination (Join-Path $packageDir 'scripts') -Filter '*.ps1'
        Copy-TreeFiles -Source (Join-Path $root 'templates') -Destination (Join-Path $packageDir 'templates')

        $configSource = Join-Path $root 'config'
        if (-not (Test-Path -LiteralPath $configSource -PathType Container)) {
            throw "Missing config directory: $configSource"
        }

        $configDest = Join-Path $packageDir 'config'
        New-Item -ItemType Directory -Path $configDest -Force | Out-Null
        Get-ChildItem -LiteralPath $configSource -File | Where-Object { $_.Name -like '*.sample.*' } | ForEach-Object {
            Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $configDest $_.Name) -Force
        }

        $vendorSource = Join-Path $root 'vendor'
        if (-not (Test-Path -LiteralPath $vendorSource -PathType Container)) {
            throw "Missing vendor directory: $vendorSource"
        }

        $vendorDest = Join-Path $packageDir 'vendor'
        New-Item -ItemType Directory -Path $vendorDest -Force | Out-Null
        Get-ChildItem -LiteralPath $vendorSource -File -Filter '*.ps1' | ForEach-Object {
            Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $vendorDest $_.Name) -Force
        }

        $vendorBrandsSource = Join-Path $vendorSource 'brands'
        if (Test-Path -LiteralPath $vendorBrandsSource -PathType Container) {
            $vendorBrandsDest = Join-Path $vendorDest 'brands'
            New-Item -ItemType Directory -Path $vendorBrandsDest -Force | Out-Null
            Get-ChildItem -LiteralPath $vendorBrandsSource -File |
                Where-Object { ($_.Name -like '*.brand.json' -or $_.Name -like '*.brand.ps1') -and $_.Name -notlike '_template.*' } |
                ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $vendorBrandsDest $_.Name) -Force }
        }

        $brandsSource = Join-Path $guiRoot 'brands'
        if (-not (Test-Path -LiteralPath $brandsSource -PathType Container)) {
            throw "Missing brands directory: $brandsSource"
        }

        # Reusable HDM discovery component (CLI discover depends on it).
        Copy-TreeFiles -Source (Join-Path $root 'components/HdmDiscovery') -Destination (Join-Path $packageDir 'components/HdmDiscovery')

        $brandsDest = Join-Path $packageDir 'gui/brands'
        New-Item -ItemType Directory -Path $brandsDest -Force | Out-Null
        Get-ChildItem -LiteralPath $brandsSource -File -Filter '*.brand.json' | ForEach-Object {
            Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $brandsDest $_.Name) -Force
        }

        # The packaged layout must satisfy ScriptLocator:
        #   <root>/Batch-OSDeploy.ps1 and <root>/gui/brands/*.brand.json
        $entries = @(Get-ChildItem -LiteralPath $packageDir -Recurse -File |
            ForEach-Object { $_.FullName.Substring($packageDir.Length).TrimStart('\', '/').Replace('\', '/') } |
            Sort-Object)

        $required = @(
            $exeName,
            'VERSION',
            'README.md',
            'Batch-OSDeploy.ps1',
            'docs/operation-manual.md',
            'scripts/Bat-Common.ps1',
            'templates/kylin-v10sp3-desktop.template',
            'templates/kylin-v10sp3-minimal.template',
            'templates/windows-server2022.template',
            'config/deploy.sample.json',
            'config/hosts.sample.csv',
            'vendor/H3C-Redfish-Lib.ps1',
            'vendor/H3C-Brand-Lib.ps1',
            'vendor/brands/h3c.brand.json',
            'vendor/brands/_default.brand.json',
            'vendor/brands/dell.brand.ps1',
            'components/HdmDiscovery/Invoke-HdmDiscovery.ps1',
            'gui/brands/h3c.brand.json',
            'gui/brands/xorcore.brand.json'
        )
        foreach ($requiredEntry in $required) {
            if ($entries -notcontains $requiredEntry) {
                throw "Required package entry missing: $requiredEntry"
            }
        }

        $forbiddenPatterns = @(
            '(^|/)(tests|outputs|dist|\.superpowers)/',
            '(^|/)docs/superpowers/',
            '\.bak',
            '(^|/)credentials\.json$',
            '(^|/)hosts\.csv$',
            '(^|/)plan-[^/]*\.json$',
            '(^|/)journal\.jsonl$',
            '(^|/)appsettings\.json$'
        )
        foreach ($entry in $entries) {
            foreach ($pattern in $forbiddenPatterns) {
                if ($entry -match $pattern) {
                    throw "Forbidden package entry: $entry (pattern $pattern)"
                }
            }
        }

        $zipPlain = Join-Path $OutputDir 'aoto-dev-ops-gui.zip'
        $zipVersioned = Join-Path $OutputDir ("aoto-dev-ops-gui-v{0}.zip" -f $version)
        New-ZipFromDirectory -Source $packageDir -Destination $zipPlain
        New-ZipFromDirectory -Source $packageDir -Destination $zipVersioned

        $entriesPlain = Get-ZipEntryList -Path $zipPlain
        $entriesVersioned = Get-ZipEntryList -Path $zipVersioned
        $diff = @(Compare-Object -ReferenceObject $entriesPlain -DifferenceObject $entriesVersioned)
        if ($diff.Count -gt 0) {
            throw "Zip entry lists differ between $zipPlain and $zipVersioned"
        }

        $sizePlain = (Get-Item -LiteralPath $zipPlain).Length
        $sizeVersioned = (Get-Item -LiteralPath $zipVersioned).Length
        Write-Output ("Version: {0}" -f $version)
        Write-Output ("Created: {0} ({1} bytes, {2} entries)" -f $zipPlain, $sizePlain, $entriesPlain.Count)
        Write-Output ("Created: {0} ({1} bytes, {2} entries)" -f $zipVersioned, $sizeVersioned, $entriesVersioned.Count)
    } finally {
        if (Test-Path -LiteralPath $workDir) {
            Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
catch {
    Write-Error ("pack-gui failed: " + $_.Exception.Message)
    exit 1
}
