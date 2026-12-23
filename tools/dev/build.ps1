<#
tools\dev\build.ps1 —— 开发期增量构建/测试（只跑受影响的工程）

用法：
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target fru
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target fru,config -Test
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target shared -Test -Filter "FullyQualifiedName~FileCredentialStore"

参数：
  -Target    fru / config / aoto / restore / barcode / shared / all，可逗号分隔，默认 all
  -Test      构建完成后运行对应测试工程
  -Filter    透传给 dotnet test --filter
  -NoRestore 默认开启（--no-restore）；若工程 obj 下没有 project.assets.json 则自动补一次还原。
             需要强制还原时用 -NoRestore:$false

退出码：0 全部成功；1 有工程构建或测试失败。
本脚本可重复执行，无副作用（不打包、不部署、不改文件）。
#>
param(
    [string[]]$Target = @('all'),
    [switch]$Test,
    [string]$Filter = '',
    [bool]$NoRestore = $true
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)

# ---- 工程映射（路径相对仓库根；受影响的工程才构建）----
$buildMap = [ordered]@{
    shared = @(
        'shared\gui\ServerTools.Gui.Core\ServerTools.Gui.Core.csproj',
        'shared\gui\ServerTools.Gui.Wpf\ServerTools.Gui.Wpf.csproj'
    )
    fru = @('h3c-bios-config\gui\src\H3CFruGui\H3CFruGui.csproj')
    config = @('h3c-bios-config\gui\src\H3CConfigGui\H3CConfigGui.csproj')
    aoto = @('aoto-dev-ops\gui\src\AotoDevOpsGui\AotoDevOpsGui.csproj')
    restore = @(
        'server-restore\gui\src\ServerRestore.Core\ServerRestore.Core.csproj',
        'server-restore\gui\src\ServerRestore.Cli\ServerRestore.Cli.csproj',
        'server-restore\gui\src\ServerRestoreGui\ServerRestoreGui.csproj'
    )
    barcode = @('barcode-scan\gui\src\BarcodeScanGui\BarcodeScanGui.csproj')
}
$testMap = [ordered]@{
    shared = @(
        'shared\gui\ServerTools.Gui.Core.Tests\ServerTools.Gui.Core.Tests.csproj',
        'h3c-bios-config\gui\tests\H3CFruGui.Tests\H3CFruGui.Tests.csproj',
        'h3c-bios-config\gui\tests\H3CConfigGui.Tests\H3CConfigGui.Tests.csproj'
    )
    fru = @('h3c-bios-config\gui\tests\H3CFruGui.Tests\H3CFruGui.Tests.csproj')
    config = @('h3c-bios-config\gui\tests\H3CConfigGui.Tests\H3CConfigGui.Tests.csproj')
    aoto = @('aoto-dev-ops\gui\tests\AotoDevOpsGui.Tests\AotoDevOpsGui.Tests.csproj')
    restore = @('server-restore\gui\tests\ServerRestore.Tests\ServerRestore.Tests.csproj')
    barcode = @('barcode-scan\gui\tests\BarcodeScanGui.Tests\BarcodeScanGui.Tests.csproj')
}

function Resolve-Targets {
    param([string[]]$Raw)
    $valid = @('fru', 'config', 'aoto', 'restore', 'barcode', 'shared', 'all')
    $list = @()
    foreach ($item in $Raw) {
        foreach ($part in ($item -split ',')) {
            $p = $part.Trim().ToLowerInvariant()
            if (-not $p) { continue }
            if ($valid -notcontains $p) {
                Write-Host ("未知 -Target：{0}（可选 fru/config/aoto/restore/barcode/shared/all）" -f $part) -ForegroundColor Red
                exit 1
            }
            if ($p -eq 'all') { $list += @('shared', 'fru', 'config', 'aoto', 'restore', 'barcode') } else { $list += $p }
        }
    }
    $uniq = @($list | Select-Object -Unique)
    if ($uniq.Count -eq 0) { $uniq = @('shared', 'fru', 'config', 'aoto', 'restore', 'barcode') }
    return $uniq
}

function Get-AssetsPath {
    param([string]$RelProject)
    $dir = Split-Path -Parent (Join-Path $repoRoot $RelProject)
    return (Join-Path $dir 'obj\project.assets.json')
}

function Invoke-DotNet {
    param([string[]]$CommandArgs)
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $out = & dotnet @CommandArgs 2>&1 | Out-String
    $code = $LASTEXITCODE
    $sw.Stop()
    return [pscustomobject]@{
        Output   = $out
        ExitCode = $code
        Seconds  = [math]::Round($sw.Elapsed.TotalSeconds, 1)
    }
}

# 解析 dotnet 摘要（中英双语）：警告数 / 错误数 / 成功标记
function Read-BuildStats {
    param([string]$Text)
    $warn = $null
    $err = $null
    $m = [regex]::Match($Text, '(?m)^\s*(\d+)\s+(?:Warning\(s\)|个警告)')
    if ($m.Success) { $warn = [int]$m.Groups[1].Value }
    $m = [regex]::Match($Text, '(?m)^\s*(\d+)\s+(?:Error\(s\)|个错误)')
    if ($m.Success) { $err = [int]$m.Groups[1].Value }
    $okMarker = $Text -match '已成功生成|Build succeeded'
    $failMarker = $Text -match '生成失败|Build FAILED'
    return [pscustomobject]@{
        Warnings      = $warn
        Errors        = $err
        OkMarker      = $okMarker
        FailMarker    = $failMarker
    }
}

# 解析 dotnet test 汇总：通过 / 失败条数（中英双语）
function Read-TestStats {
    param([string]$Text)
    $passed = $null
    $failed = $null
    $m = [regex]::Match($Text, '通过:\s*(\d+)|Passed:\s*(\d+)')
    if ($m.Success) { $passed = [int]($m.Groups[1].Value + $m.Groups[2].Value) }
    $m = [regex]::Match($Text, '失败:\s*(\d+)|Failed:\s*(\d+)')
    if ($m.Success) { $failed = [int]($m.Groups[1].Value + $m.Groups[2].Value) }
    return [pscustomobject]@{ Passed = $passed; Failed = $failed }
}

function Format-Count {
    param($Value)
    if ($null -eq $Value) { return '-' }
    return [string]$Value
}

$targets = Resolve-Targets -Raw $Target

if (($targets -contains 'shared') -and ($targets.Count -lt 4)) {
    Write-Host '提示：共享层改动会影响三个 GUI，建议同时 -Target all' -ForegroundColor Yellow
}

$buildProjects = @()
$testProjects = @()
foreach ($t in $targets) {
    $buildProjects += $buildMap[$t]
    if ($Test) { $testProjects += $testMap[$t] }
}
$buildProjects = @($buildProjects | Select-Object -Unique)
$testProjects = @($testProjects | Select-Object -Unique)

Write-Host ('==> 仓库：{0}' -f $repoRoot)
Write-Host ('==> Target：{0}；构建工程 {1} 个；测试工程 {2} 个；NoRestore={3}' -f ($targets -join ','), $buildProjects.Count, $testProjects.Count, $NoRestore)
if ($Filter) { Write-Host ('==> Filter：{0}' -f $Filter) }
Write-Host ''

$rows = New-Object System.Collections.ArrayList
$total = $buildProjects.Count + $testProjects.Count
$index = 0
$failedCount = 0
$grandSw = [System.Diagnostics.Stopwatch]::StartNew()

function Invoke-ProjectStep {
    param(
        [string]$RelProject,
        [ValidateSet('build', 'test')][string]$Mode
    )

    $script:index++
    $name = [System.IO.Path]::GetFileNameWithoutExtension($RelProject)
    $full = Join-Path $repoRoot $RelProject

    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) {
        $script:failedCount++
        Write-Host ('[{0}/{1}] {2}  失败  找不到工程：{3}' -f $script:index, $total, $name, $full) -ForegroundColor Red
        [void]$script:rows.Add([pscustomobject]@{ Name = $name; Mode = $Mode; Ok = $false; Warn = '-' ; Err = '-'; Seconds = 0 })
        return
    }

    $assets = Get-AssetsPath -RelProject $RelProject
    $hasAssets = Test-Path -LiteralPath $assets -PathType Leaf
    $cmdArgs = @($Mode, $full, '-v', 'minimal', '-nologo')
    if ($NoRestore -and $hasAssets) {
        $cmdArgs += '--no-restore'
    }
    elseif ($NoRestore -and -not $hasAssets) {
        Write-Host ('[{0}/{1}] {2}  obj 下无 project.assets.json，本次自动 restore' -f $script:index, $total, $name) -ForegroundColor DarkGray
    }
    if ($Mode -eq 'test' -and $Filter) { $cmdArgs += @('--filter', $Filter) }

    $r = Invoke-DotNet -CommandArgs $cmdArgs
    $stats = Read-BuildStats -Text $r.Output

    $ok = ($r.ExitCode -eq 0) -and (-not ($null -ne $stats.Errors -and $stats.Errors -gt 0)) -and (-not $stats.FailMarker)
    if ($r.ExitCode -ne 0) { $ok = $false }

    $extra = ''
    if ($Mode -eq 'test') {
        # dotnet test 不打印构建摘要（警告/错误数为 -），用例数从测试汇总行取
        $t = Read-TestStats -Text $r.Output
        if ($null -ne $t.Passed -or $null -ne $t.Failed) {
            $extra = '  用例 通过 {0} / 失败 {1}' -f (Format-Count $t.Passed), (Format-Count $t.Failed)
        }
        if ($r.Output -notmatch '已通过|Passed!') { $extra += '  （未见测试汇总）' }
    }
    elseif (-not $stats.OkMarker -and $r.ExitCode -eq 0) { $extra += '  （未见成功标记）' }

    $label = if ($Mode -eq 'test') { $name + ' [test]' } else { $name }
    $line = '[{0}/{1}] {2}  {3}  警告 {4}  错误 {5}  {6}s{7}' -f `
        $script:index, $total, $label, $(if ($ok) { '成功' } else { '失败' }), `
        (Format-Count $stats.Warnings), (Format-Count $stats.Errors), $r.Seconds, $extra

    if ($ok) {
        Write-Host $line -ForegroundColor Green
    }
    else {
        $script:failedCount++
        Write-Host $line -ForegroundColor Red
        $tail = ($r.Output -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -Last 25) -join "`n"
        Write-Host $tail -ForegroundColor DarkGray
        Write-Host ''
    }

    [void]$script:rows.Add([pscustomobject]@{
            Name    = $name
            Mode    = $Mode
            Ok      = $ok
            Warn    = (Format-Count $stats.Warnings)
            Err     = (Format-Count $stats.Errors)
            Seconds = $r.Seconds
        })
}

foreach ($p in $buildProjects) { Invoke-ProjectStep -RelProject $p -Mode 'build' }
foreach ($p in $testProjects) { Invoke-ProjectStep -RelProject $p -Mode 'test' }

$grandSw.Stop()
Write-Host ''
Write-Host '---- 汇总 ----'
$rows | ForEach-Object {
    $state = if ($_.Ok) { '成功' } else { '失败' }
    $tag = if ($_.Mode -eq 'test') { 'test' } else { 'build' }
    Write-Host ('  {0,-42} {1,-6} {2,-6} 警告 {3,-4} 错误 {4,-4} {5}s' -f $_.Name, $tag, $state, $_.Warn, $_.Err, $_.Seconds)
}
Write-Host ('  合计 {0} 个工程，成功 {1}，失败 {2}，总耗时 {3}s' -f $total, ($total - $failedCount), $failedCount, [math]::Round($grandSw.Elapsed.TotalSeconds, 1))

if ($failedCount -gt 0) {
    Write-Host '结果：失败（退出码 1）' -ForegroundColor Red
    exit 1
}
Write-Host '结果：全部成功（退出码 0）' -ForegroundColor Green
exit 0
