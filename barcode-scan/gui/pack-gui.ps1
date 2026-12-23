# pack-gui.ps1
# Build and package the mobile barcode summary GUI as a self-contained
# win-x64 executable and ship it together with VERSION, README.md and the
# user manual.
# Output: <tool-root>/dist/barcode-scan-gui.zip (root level files, no wrapper dir)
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

# Ship name is U+4F7F U+7528 U+624B U+518C + ".md" (docs user manual). Built from
# code points so this script stays pure ASCII (PS 5.1 reads non-BOM scripts as ANSI).
$manualName = "$([char]0x4F7F)$([char]0x7528)$([char]0x624B)$([char]0x518C).md"

function New-ZipFromDirectory {
    # Build entries manually so zip paths always use forward slashes.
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

    $csproj = Join-Path $guiRoot 'src/BarcodeScanGui/BarcodeScanGui.csproj'
    if (-not (Test-Path -LiteralPath $csproj -PathType Leaf)) {
        throw "Missing project file: $csproj"
    }

    if (-not (Test-Path -LiteralPath $OutputDir -PathType Container)) {
        New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
    }

    # Remove stale archives so repeated runs produce the same output set.
    Get-ChildItem -LiteralPath $OutputDir -File -Filter 'barcode-scan-gui*.zip' -ErrorAction SilentlyContinue |
        ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force }

    $workDir = Join-Path ([System.IO.Path]::GetTempPath()) ('barcode-gui-pack-' + [guid]::NewGuid().ToString('N'))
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

        $exeName = 'Barcode-Scan-Gui.exe'
        $exePath = Join-Path $packageDir $exeName
        if (-not (Test-Path -LiteralPath $exePath -PathType Leaf)) {
            throw "Published executable not found in staging: $exeName"
        }

        # Root level runtime files: VERSION (for post-deploy check), README.md and
        # docs/<user manual>.md. No scripts/ and no samples/ - the GUI is self-contained.
        foreach ($name in @('VERSION', 'README.md')) {
            $source = Join-Path $root $name
            if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
                throw "Missing runtime file: $source"
            }

            Copy-Item -LiteralPath $source -Destination (Join-Path $packageDir $name) -Force
        }

        $docsDest = Join-Path $packageDir 'docs'
        New-Item -ItemType Directory -Path $docsDest -Force | Out-Null
        $manual = Join-Path $root ('docs/' + $manualName)
        if (-not (Test-Path -LiteralPath $manual -PathType Leaf)) {
            throw "Missing manual: $manual"
        }

        Copy-Item -LiteralPath $manual -Destination (Join-Path $docsDest $manualName) -Force

        # Staged VERSION must equal the repository value (deploy compares both).
        $stagedVersion = ((Get-Content -LiteralPath (Join-Path $packageDir 'VERSION') -Raw) -replace '\s', '')
        if ($stagedVersion -ne $version) {
            throw "Staged VERSION mismatch: $stagedVersion (expected $version)"
        }

        $entries = @(Get-ChildItem -LiteralPath $packageDir -Recurse -File |
            ForEach-Object { $_.FullName.Substring($packageDir.Length).TrimStart('\', '/').Replace('\', '/') } |
            Sort-Object)

        $required = @(
            $exeName,
            'VERSION',
            'README.md',
            ('docs/' + $manualName)
        )
        foreach ($requiredEntry in $required) {
            if ($entries -notcontains $requiredEntry) {
                throw "Required package entry missing: $requiredEntry"
            }
        }

        # Dev time leftovers and runtime data must never reach the shipped archive.
        $forbiddenPatterns = @(
            '(^|/)(samples|output|outputs|bin|obj|dist|logs?)/',
            '(^|/)docs/superpowers/',
            '\.bak$',
            '\.log$',
            '(^|/)(credentials\.json|appsettings\.json|hosts\.csv)$'
        )
        foreach ($entry in $entries) {
            foreach ($pattern in $forbiddenPatterns) {
                if ($entry -match $pattern) {
                    throw "Forbidden package entry: $entry (pattern $pattern)"
                }
            }
        }

        $zipPlain = Join-Path $OutputDir 'barcode-scan-gui.zip'
        New-ZipFromDirectory -Source $packageDir -Destination $zipPlain

        $zipEntries = Get-ZipEntryList -Path $zipPlain
        $sizePlain = (Get-Item -LiteralPath $zipPlain).Length
        Write-Output ("Version: {0}" -f $version)
        Write-Output ("Created: {0} ({1} bytes, {2} entries)" -f $zipPlain, $sizePlain, $zipEntries.Count)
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
