# Test-PackContract.ps1
# Development-time contract check for the packaged barcode-scan GUI archive.
# Read-only: opens the zip and asserts required entries, VERSION equality and
# forbidden (dev time / runtime data) entries. Exit code 0 = contract holds.
# ASCII only (see pack-gui.ps1 for the same code point trick on the manual name).
[CmdletBinding()]
param(
    [string]$ZipPath = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.IO.Compression.FileSystem

$testsRoot = $PSScriptRoot
$guiRoot = Split-Path -Parent $testsRoot
$toolRoot = Split-Path -Parent $guiRoot
$repoRoot = Split-Path -Parent $toolRoot

if ([string]::IsNullOrWhiteSpace($ZipPath)) {
    $ZipPath = Join-Path $toolRoot 'dist\barcode-scan-gui.zip'
}

$manualName = "$([char]0x4F7F)$([char]0x7528)$([char]0x624B)$([char]0x518C).md"
$exeName = 'Barcode-Scan-Gui.exe'

$failures = New-Object System.Collections.ArrayList

function Add-Failure {
    param([Parameter(Mandatory = $true)][string]$Message)
    [void]$script:failures.Add($Message)
    Write-Host ("FAIL: " + $Message) -ForegroundColor Red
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

function Get-ZipEntryText {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$EntryName
    )

    $archive = [System.IO.Compression.ZipFile]::OpenRead($Path)
    try {
        $entry = $archive.GetEntry($EntryName)
        if ($null -eq $entry) { return $null }
        $reader = New-Object System.IO.StreamReader($entry.Open())
        try { return $reader.ReadToEnd() } finally { $reader.Dispose() }
    } finally {
        $archive.Dispose()
    }
}

function Get-ZipEntryLength {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$EntryName
    )

    $archive = [System.IO.Compression.ZipFile]::OpenRead($Path)
    try {
        $entry = $archive.GetEntry($EntryName)
        if ($null -eq $entry) { return 0 }
        return $entry.Length
    } finally {
        $archive.Dispose()
    }
}

if (-not (Test-Path -LiteralPath $ZipPath -PathType Leaf)) {
    Write-Host ("FAIL: missing archive: {0} (run barcode-scan\gui\pack-gui.ps1 first)" -f $ZipPath) -ForegroundColor Red
    exit 1
}

$entries = Get-ZipEntryList -Path $ZipPath
Write-Host ("Archive: {0} ({1} entries)" -f $ZipPath, $entries.Count)

# 1. Required entries (root level exe + VERSION + README + docs manual).
$required = @(
    $exeName,
    'VERSION',
    'README.md',
    ('docs/' + $manualName)
)
foreach ($requiredEntry in $required) {
    if ($entries -notcontains $requiredEntry) {
        Add-Failure ("required entry missing: " + $requiredEntry)
    }
}
Write-Host ("Checked: {0} required entries" -f $required.Count)

# 2. Exactly one user manual under docs/ (no stray or renamed manuals).
$docEntries = @($entries | Where-Object { $_ -match '^docs/.+\.md$' })
if ($docEntries.Count -ne 1 -or $docEntries[0] -ne ('docs/' + $manualName)) {
    Add-Failure ("docs/ must contain exactly one manual ({0}); found: {1}" -f $manualName, ($docEntries -join ', '))
}

# 3. Published exe is present and not empty.
$exeLength = Get-ZipEntryLength -Path $ZipPath -EntryName $exeName
if ($exeLength -le 0) {
    Add-Failure ("executable entry is empty: " + $exeName)
}
else {
    Write-Host ("Checked: {0} ({1} bytes)" -f $exeName, $exeLength)
}

# 4. Packaged VERSION equals the repository VERSION file.
$expectedVersion = ((Get-Content -LiteralPath (Join-Path $toolRoot 'VERSION') -Raw) -replace '\s', '')
if ($expectedVersion -notmatch '^\d+\.\d+\.\d+$') {
    Add-Failure ("repository VERSION is invalid: " + $expectedVersion)
}
$zipVersionRaw = Get-ZipEntryText -Path $ZipPath -EntryName 'VERSION'
$zipVersion = ''
if ($null -ne $zipVersionRaw) { $zipVersion = ($zipVersionRaw -replace '\s', '') }
if ($zipVersion -ne $expectedVersion) {
    Add-Failure ("packaged VERSION '{0}' != repository VERSION '{1}'" -f $zipVersion, $expectedVersion)
}
else {
    Write-Host ("Checked: VERSION {0}" -f $zipVersion)
}

# 5. Forbidden entries: dev time samples, runtime data, build leftovers, logs.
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
            Add-Failure ("forbidden entry: {0} (pattern {1})" -f $entry, $pattern)
        }
    }
}
Write-Host ("Checked: {0} forbidden patterns" -f $forbiddenPatterns.Count)

# 6. No absolute / backslash entry names and no top level wrapper directory.
foreach ($entry in $entries) {
    if ($entry -match '^[\\/]' -or $entry -match '^(?:[A-Za-z]:)') {
        Add-Failure ("unsafe entry name: " + $entry)
    }
}
if ($entries -notcontains $exeName) {
    Add-Failure ("archive is not root level (wrapper directory detected): " + $exeName)
}

if ($failures.Count -gt 0) {
    Write-Host ("Pack contract FAILED ({0} problem(s))" -f $failures.Count) -ForegroundColor Red
    exit 1
}

Write-Host 'Pack contract PASSED' -ForegroundColor Green
exit 0
