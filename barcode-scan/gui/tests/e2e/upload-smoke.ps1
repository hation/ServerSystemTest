# upload-smoke.ps1 - dev-time E2E smoke test for barcode-scan (never packaged).
#
# Flow:
#   1. GET /ping with the GUI token (fail fast when the GUI is not running).
#   2. POST N JPEG images to /upload?t=<token>&name=<urlencoded>&seq=<i>.
#   3. POST /done and wait for a fresh scan-result workbook (<prefix>-*.xlsx) in the batch directory.
#   4. Open the xlsx, count sheet rows (>= images + 1) and, for synthetic
#      samples, assert every expected barcode text is present in the sheet.
#
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File barcode-scan\gui\tests\e2e\upload-smoke.ps1 `
#       -BaseUrl http://127.0.0.1:8765 -Token <token>
#
#   The token is the t= value of the link shown in the GUI
#   (http://<ip>:<port>/?t=<token>&maxEdge=0), also reachable via the "copy link" button.
#
#   powershell ... -File .\upload-smoke.ps1 -BaseUrl http://127.0.0.1:8765 -Token xxx `
#       -Images .\a.jpg,.\b.jpg -BatchDir C:\barcode-scan-gui\output\20261223-101010
#
# Exit code: 0 = PASS, 1 = FAIL. ASCII only (PS 5.1 reads non-BOM scripts as ANSI).
[CmdletBinding()]
param(
    [string]$BaseUrl = 'http://127.0.0.1:8765',

    [Parameter(Mandatory = $true)]
    [string]$Token,

    # Optional real sample images (jpg). Defaults to barcode-scan\samples\*.jpg,
    # otherwise synthetic QR JPEGs are generated with ZXing.Net from the NuGet cache.
    [string[]]$Images = @(),

    # Batch directory with images\ and the exported xlsx. Auto-detected when omitted.
    [string]$BatchDir = '',

    # Override the output root when auto-detecting the batch directory.
    [string]$OutputRoot = '',

    # Number of synthetic images to upload when -Images is not given.
    [ValidateRange(1, 50)]
    [int]$Count = 3,

    [ValidateRange(5, 300)]
    [int]$TimeoutSeconds = 60,

    # Optional explicit ZXing.Net assembly (net48+ build) used to draw the QR codes.
    [string]$ZXingPath = '',

    [switch]$KeepImages
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

# -Images accepts both repeated parameters and one comma-separated argument:
# powershell -File binds "a.jpg,b.jpg" to a single element, so split each element here.
if ($Images.Count -gt 0) {
    $flattened = @()
    foreach ($entry in $Images) {
        if ([string]::IsNullOrWhiteSpace($entry)) { continue }
        foreach ($piece in $entry.Split(',')) {
            $candidate = $piece.Trim().Trim('"')
            if (-not [string]::IsNullOrWhiteSpace($candidate)) { $flattened += $candidate }
        }
    }

    $Images = $flattened
}

# The workbook prefix and the synthetic upload name are built from code points so this
# script stays pure ASCII (PS 5.1 would mis-decode UTF-8 without a BOM):
# 0x626B/0x7801/0x7ED3/0x679C = scan-result workbook prefix, 0x5408/0x6210 = 2-char upload name.
$excelPrefix = "$([char]0x626B)$([char]0x7801)$([char]0x7ED3)$([char]0x679C)"
$cnNameBase = "$([char]0x5408)$([char]0x6210)"

$toolRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))

function Resolve-ZXingAssembly {
    param([string]$Explicit)

    if (-not [string]::IsNullOrWhiteSpace($Explicit)) {
        if (-not (Test-Path -LiteralPath $Explicit -PathType Leaf)) {
            throw "ZXing assembly not found: $Explicit"
        }

        return (Resolve-Path -LiteralPath $Explicit).Path
    }

    $root = Join-Path (Join-Path $env:USERPROFILE '.nuget\packages') 'zxing.net'
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        $hint = 'ZXing.Net is not in the NuGet cache ({0}). Build the Core project once offline, ' +
            'or pass -ZXingPath, or pass -Images with real sample photos.'
        throw ($hint -f $root)
    }

    $versions = @(Get-ChildItem -LiteralPath $root -Directory | Sort-Object Name -Descending)
    foreach ($version in $versions) {
        foreach ($target in @('net48', 'net472', 'net462', 'net45', 'net40')) {
            $candidate = Join-Path (Join-Path $version.FullName 'lib') (Join-Path $target 'zxing.dll')
            if (Test-Path -LiteralPath $candidate -PathType Leaf) {
                return $candidate
            }
        }
    }

    throw ("No .NET Framework build of ZXing.Net found under {0}. Pass -ZXingPath or -Images." -f $root)
}

function New-SyntheticJpeg {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string[]]$Codes
    )

    $width = 1200
    $height = 900
    $side = 280
    $spots = @(@{ X = 70; Y = 70 }, @{ X = 850; Y = 550 })

    $writer = New-Object ZXing.BarcodeWriter
    $writer.Format = [ZXing.BarcodeFormat]::QR_CODE
    $options = New-Object ZXing.QrCode.QrCodeEncodingOptions
    $options.Width = $side
    $options.Height = $side
    $options.Margin = 1
    $writer.Options = $options

    $canvas = New-Object System.Drawing.Bitmap($width, $height)
    $graphics = [System.Drawing.Graphics]::FromImage($canvas)
    try {
        $graphics.Clear([System.Drawing.Color]::White)
        $index = 0
        foreach ($code in $Codes) {
            if ($index -ge $spots.Count) {
                break
            }

            $bitmap = $writer.Write($code)
            try {
                $graphics.DrawImage($bitmap, $spots[$index].X, $spots[$index].Y)
            } finally {
                $bitmap.Dispose()
            }

            $index++
        }
    } finally {
        $graphics.Dispose()
    }

    try {
        $jpegCodec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() |
            Where-Object { $_.MimeType -eq 'image/jpeg' } |
            Select-Object -First 1
        if ($null -eq $jpegCodec) {
            throw 'No JPEG encoder available in System.Drawing.'
        }

        $encoderParams = New-Object System.Drawing.Imaging.EncoderParameters(1)
        $encoderParams.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter(
            [System.Drawing.Imaging.Encoder]::Quality, [int64]95)
        $canvas.Save($Path, $jpegCodec, $encoderParams)
    } finally {
        $canvas.Dispose()
    }
}

function Resolve-BatchDirectory {
    param([string]$Explicit, [string]$RootOverride, [string]$ToolDir)

    if (-not [string]::IsNullOrWhiteSpace($Explicit)) {
        if (-not (Test-Path -LiteralPath $Explicit -PathType Container)) {
            throw "Batch directory not found: $Explicit"
        }

        return (Resolve-Path -LiteralPath $Explicit).Path
    }

    $roots = @()
    if (-not [string]::IsNullOrWhiteSpace($RootOverride)) {
        $roots += $RootOverride
    }
    else {
        $guiBin = Join-Path $ToolDir 'gui\src\BarcodeScanGui\bin'
        if (Test-Path -LiteralPath $guiBin -PathType Container) {
            $roots += @(Get-ChildItem -LiteralPath $guiBin -Recurse -Directory -Filter 'output' -ErrorAction SilentlyContinue |
                Select-Object -ExpandProperty FullName)
        }

        $documents = [Environment]::GetFolderPath('MyDocuments')
        if (-not [string]::IsNullOrWhiteSpace($documents)) {
            $roots += (Join-Path $documents 'BarcodeScan')
        }

        $roots += 'C:\barcode-scan-gui\output'
    }

    foreach ($root in $roots) {
        if (-not (Test-Path -LiteralPath $root -PathType Container)) {
            continue
        }

        $batches = @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^\d{8}-\d{6}' } |
            Sort-Object -Property LastWriteTime -Descending)
        if ($batches.Count -gt 0) {
            Write-Host ("Batch directory (auto): {0}" -f $batches[0].FullName)
            return $batches[0].FullName
        }
    }

    throw ('Cannot locate the batch directory. Pass -BatchDir (see "open output folder" in the GUI) ' +
        'or -OutputRoot (e.g. the folder that contains the batch folders).')
}

function Get-SheetSummary {
    param([Parameter(Mandatory = $true)][string]$ExcelPath)

    $archive = [System.IO.Compression.ZipFile]::OpenRead($ExcelPath)
    try {
        $entry = $archive.Entries |
            Where-Object { $_.FullName -replace '\\', '/' -eq 'xl/worksheets/sheet1.xml' } |
            Select-Object -First 1
        if ($null -eq $entry) {
            throw "xl/worksheets/sheet1.xml is missing from $ExcelPath"
        }

        $buffer = New-Object System.IO.MemoryStream
        try {
            $entryStream = $entry.Open()
            try {
                $entryStream.CopyTo($buffer)
            } finally {
                $entryStream.Dispose()
            }

            $buffer.Position = 0
            $document = New-Object System.Xml.XmlDocument
            $document.Load($buffer)
        } finally {
            $buffer.Dispose()
        }
    } finally {
        $archive.Dispose()
    }

    $ns = New-Object System.Xml.XmlNamespaceManager($document.NameTable)
    $ns.AddNamespace('s', 'http://schemas.openxmlformats.org/spreadsheetml/2006/main')

    $rows = @($document.SelectNodes('//s:worksheet/s:sheetData/s:row', $ns)).Count
    $texts = @($document.SelectNodes('//s:cell/s:is/s:t', $ns) | ForEach-Object { $_.InnerText })

    return [pscustomobject]@{
        Rows  = $rows
        Texts = $texts
    }
}

$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
$tempDir = $null
$exitCode = 0

try {
    $base = $BaseUrl.TrimEnd('/')
    $escapedToken = [Uri]::EscapeDataString($Token)

    # Avoid the .NET Framework 100-continue probe: this server reads the body directly.
    [System.Net.ServicePointManager]::Expect100Continue = $false

    Write-Host ("Base URL: {0}" -f $base)

    try {
        Invoke-WebRequest -Uri ("{0}/ping?t={1}" -f $base, $escapedToken) -UseBasicParsing -TimeoutSec 10 | Out-Null
    }
    catch {
        $hint = 'Cannot reach the GUI upload server ({0}/ping). Start Barcode-Scan-Gui (or run the Debug ' +
            'build), keep the GUI open, and copy the t= value of the link it shows. Server said: {1}'
        throw ($hint -f $base, $_.Exception.Message)
    }

    Write-Host 'Ping OK.'

    $expected = @()
    $imagePaths = @()

    if ($Images.Count -gt 0) {
        foreach ($image in $Images) {
            if (-not (Test-Path -LiteralPath $image -PathType Leaf)) {
                throw "Image not found: $image"
            }

            $imagePaths += (Resolve-Path -LiteralPath $image).Path
        }

        Write-Host ("Using {0} provided image(s); barcode text assertions are skipped." -f $imagePaths.Count)
    }
    else {
        $samples = Join-Path $toolRoot 'samples'
        $sampleFiles = @()
        if (Test-Path -LiteralPath $samples -PathType Container) {
            $sampleFiles = @(Get-ChildItem -LiteralPath $samples -File |
                Where-Object { $_.Extension -in @('.jpg', '.jpeg', '.JPG', '.JPEG') } |
                Sort-Object Name |
                Select-Object -First $Count)
        }

        if ($sampleFiles.Count -gt 0) {
            $imagePaths = @($sampleFiles | ForEach-Object { $_.FullName })
            Write-Host ("Using {0} sample image(s) from {1}" -f $imagePaths.Count, $samples)
        }
        else {
            $zxing = Resolve-ZXingAssembly $ZXingPath
            Add-Type -Path $zxing
            Write-Host ("Generating {0} synthetic JPEG(s) with {1}" -f $Count, $zxing)

            $tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ('barcode-e2e-' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $tempDir -Force | Out-Null

            $runTag = 'E2E' + (Get-Random -Minimum 100000 -Maximum 999999)
            for ($i = 1; $i -le $Count; $i++) {
                $codes = @(("{0}-{1}-A" -f $runTag, $i), ("{0}-{1}-B" -f $runTag, $i))
                $path = Join-Path $tempDir ('e2e-{0}.jpg' -f $i)
                New-SyntheticJpeg -Path $path -Codes $codes
                $imagePaths += $path
                $expected += $codes
            }
        }
    }

    $batchDirectory = Resolve-BatchDirectory -Explicit $BatchDir -RootOverride $OutputRoot -ToolDir $toolRoot
    Write-Host ("Batch directory: {0}" -f $batchDirectory)

    $imagesDirectory = Join-Path $batchDirectory 'images'
    if (-not (Test-Path -LiteralPath $imagesDirectory -PathType Container)) {
        throw "images\ is missing under $batchDirectory (is this the current batch directory?)"
    }

    # Snapshot the exports that already exist so only a fresh file counts as success.
    $existingExcel = @(Get-ChildItem -LiteralPath $batchDirectory -File -Filter '*.xlsx' -ErrorAction SilentlyContinue |
        Select-Object -ExpandProperty Name)
    $startedAt = Get-Date

    $savedNames = @()
    for ($i = 0; $i -lt $imagePaths.Count; $i++) {
        $seq = $i + 1
        $uploadName = '{0}-{1}.jpg' -f $cnNameBase, $seq
        $uri = '{0}/upload?t={1}&name={2}&seq={3}' -f $base, $escapedToken,
            [Uri]::EscapeDataString($uploadName), $seq

        $response = Invoke-WebRequest -Uri $uri -Method Post -InFile $imagePaths[$i] `
            -ContentType 'image/jpeg' -UseBasicParsing -TimeoutSec 30
        $payload = $response.Content | ConvertFrom-Json
        $savedName = [string]$payload.name
        if ([string]::IsNullOrWhiteSpace($savedName)) {
            throw ("Upload #{0} returned no saved file name: {1}" -f $seq, $response.Content)
        }

        $savedNames += $savedName
        Write-Host ("  upload {0}/{1}: {2} -> {3}" -f $seq, $imagePaths.Count, $uploadName, $savedName)
    }

    Invoke-WebRequest -Uri ("{0}/done?t={1}" -f $base, $escapedToken) -Method Post `
        -UseBasicParsing -TimeoutSec 10 | Out-Null
    Write-Host 'POST /done sent; waiting for the Excel export...'

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $excelPath = $null
    while ((Get-Date) -lt $deadline) {
        $fresh = @(Get-ChildItem -LiteralPath $batchDirectory -File -Filter '*.xlsx' -ErrorAction SilentlyContinue |
            Where-Object { ($existingExcel -notcontains $_.Name) -or ($_.LastWriteTime -ge $startedAt) } |
            Sort-Object LastWriteTime -Descending)
        if ($fresh.Count -gt 0) {
            $excelPath = $fresh[0].FullName
            break
        }

        Start-Sleep -Seconds 1
    }

    if ($null -eq $excelPath) {
        $hint = 'No {0}-*.xlsx appeared in {1} within {2}s. Check the GUI status bar: exports wait ' +
            'for in-flight uploads and recognition to finish.'
        throw ($hint -f $excelPrefix, $batchDirectory, $TimeoutSeconds)
    }

    Write-Host ("Excel: {0}" -f $excelPath)

    $sheet = Get-SheetSummary -ExcelPath $excelPath
    $rowFloor = $imagePaths.Count + 1
    if ($sheet.Rows -lt $rowFloor) {
        throw ("Excel has {0} row(s) including the header, expected at least {1}." -f $sheet.Rows, $rowFloor)
    }

    Write-Host ("Rows: {0} (>= {1}); text cells: {2}" -f $sheet.Rows, $rowFloor, $sheet.Texts.Count)

    if ($expected.Count -gt 0) {
        $missing = @($expected | Where-Object { $sheet.Texts -notcontains $_ })
        if ($missing.Count -gt 0) {
            $hint = 'Barcode text missing from the Excel: {0}. Decoded rows may be fewer than expected; ' +
                'check the GUI result table and the archived images.'
            throw ($hint -f ($missing -join ', '))
        }

        Write-Host ("All {0} expected barcode texts found." -f $expected.Count)
    }

    $archived = @(Get-ChildItem -LiteralPath $imagesDirectory -File -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name)
    $notArchived = @($savedNames | Where-Object { $archived -notcontains $_ })
    if ($notArchived.Count -gt 0) {
        Write-Host ("WARN: images\ is missing {0} uploaded file(s); the save-originals switch may be off." -f $notArchived.Count)
    }
    else {
        Write-Host ("Archived images: {0}" -f $savedNames.Count)
    }
}
catch {
    Write-Host ("FAIL: {0}" -f $_.Exception.Message)
    $exitCode = 1
}
finally {
    $stopwatch.Stop()
    if ((-not $KeepImages) -and $null -ne $tempDir -and (Test-Path -LiteralPath $tempDir)) {
        Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    elseif ($KeepImages -and $null -ne $tempDir) {
        Write-Host ("Synthetic images kept in: {0}" -f $tempDir)
    }
}

if ($exitCode -eq 0) {
    Write-Host ("PASS in {0:n1}s" -f $stopwatch.Elapsed.TotalSeconds)
}
else {
    Write-Host ("FAIL in {0:n1}s" -f $stopwatch.Elapsed.TotalSeconds)
}

exit $exitCode
