# server-health Windows 侧回归入口（PowerShell 5.1，纯离线，不联网）
#
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File server-health-pkg\tests\run-win-tests.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File server-health-pkg\tests\run-win-tests.ps1 -Filter ipmi
#   powershell -NoProfile -ExecutionPolicy Bypass -File server-health-pkg\tests\run-win-tests.ps1 -List
#
# 口径：
#   - 一个 Test-Case 注册体 = 一个用例；断言失败只累计不中断（一次看全）。
#   - 用例文件为 tests\windows\test_*.ps1，按文件名排序执行；新增用例文件无需改本文件。
#   - 末行固定 "PASS n / FAIL m"；FAIL > 0 时退出码 1，绝不允许假绿。
#   - 被测脚本一律以**子进程**方式调用：Collect-Bmc.ps1 用 exit 返回退出码，同进程调用会带走 runner。

[CmdletBinding()]
param(
    [string]$Filter = '',
    [switch]$List
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }

$script:TestsRoot = Split-Path -Parent $PSCommandPath
$script:PkgRoot = Split-Path -Parent $script:TestsRoot
$script:FixturesRoot = Join-Path $script:TestsRoot 'fixtures'
$script:CollectBmcScript = Join-Path $script:PkgRoot 'windows\Collect-Bmc.ps1'

# 子进程（Collect-Bmc.ps1）在控制台里跑时不得因为"交互式读口令"卡住自动化：
# 用环境变量显式关闭交互（非交互时脚本自己只告警，不读输入）。
$env:SH_BMC_NO_PROMPT = '1'

$script:Cases = New-Object System.Collections.Generic.List[object]
$script:AssertFails = 0
$script:TempDirs = New-Object System.Collections.Generic.List[string]

# ---------------------------------------------------------------------------
# 用例注册与断言（零依赖，失败只累计）
# ---------------------------------------------------------------------------

# Test-Case <名称> <脚本块>：注册一个用例
function Test-Case {
    param(
        [Parameter(Mandatory = $true, Position = 0)][string]$Name,
        [Parameter(Mandatory = $true, Position = 1)][scriptblock]$Body
    )
    [void]$script:Cases.Add([pscustomobject]@{ Name = $Name; Body = $Body })
}

function Assert-Fail {
    param([string]$Message, [string[]]$Detail)
    $script:AssertFails = $script:AssertFails + 1
    Write-Output ('    [FAIL] ' + $Message)
    foreach ($d in @($Detail)) {
        if ($null -ne $d) { Write-Output ('           ' + $d) }
    }
}

function Assert-Equal {
    param($Expected, $Actual, [string]$Message)
    if ([string]$Expected -ceq [string]$Actual) { return }
    Assert-Fail $Message @(('期望: [{0}]' -f $Expected), ('实际: [{0}]' -f $Actual))
}

function Assert-True {
    param($Condition, [string]$Message)
    if ($Condition) { return }
    Assert-Fail $Message @('期望为真，实际为假')
}

function Assert-False {
    param($Condition, [string]$Message)
    if (-not $Condition) { return }
    Assert-Fail $Message @('期望为假，实际为真')
}

function Assert-Contains {
    param([string]$Haystack, [string]$Needle, [string]$Message)
    if ([string]$Haystack -clike ('*' + $Needle + '*')) { return }
    Assert-Fail $Message @(('期望包含: [{0}]' -f $Needle), ('实际: [{0}]' -f (Limit-Text $Haystack)))
}

function Assert-NotContains {
    param([string]$Haystack, [string]$Needle, [string]$Message)
    if (-not ([string]$Haystack -clike ('*' + $Needle + '*'))) { return }
    Assert-Fail $Message @(('不得包含: [{0}]' -f $Needle))
}

function Assert-FileExists {
    param([string]$Path, [string]$Message)
    if (Test-Path -LiteralPath $Path -PathType Leaf) { return }
    Assert-Fail $Message @(('缺少文件: [{0}]' -f $Path))
}

# 断言明细太长时截断，避免刷屏
function Limit-Text {
    param([string]$Text)
    if ($null -eq $Text) { return '' }
    if ($Text.Length -le 400) { return $Text }
    return $Text.Substring(0, 400) + '…（已截断）'
}

# ---------------------------------------------------------------------------
# 通用小工具
# ---------------------------------------------------------------------------

function New-TestTempDir {
    param([string]$Tag = 'case')
    $d = Join-Path $env:TEMP ('sh-win-' + $Tag + '-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Force -Path $d | Out-Null
    [void]$script:TempDirs.Add($d)
    return $d
}

function Read-TextUtf8 {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
    try { return [IO.File]::ReadAllText($Path, (New-Object System.Text.UTF8Encoding($false))) } catch { return '' }
}

function Get-FileLines {
    param([string]$Path)
    $text = Read-TextUtf8 $Path
    if ($text -eq '') { return @() }
    return @($text -split "`n" | ForEach-Object { $_.TrimEnd("`r") } | Where-Object { $_ -ne '' })
}

# Get-TsvField <file> <行号(1 基)> <列号(0 基)>
function Get-TsvField {
    param([string]$Path, [int]$Line, [int]$Column)
    $lines = Get-FileLines $Path
    if ($Line -lt 1 -or $Line -gt $lines.Count) { return '' }
    $cols = @($lines[$Line - 1] -split "`t")
    if ($Column -lt 0 -or $Column -ge $cols.Count) { return '' }
    return $cols[$Column]
}

function Get-TsvColumnCount {
    param([string]$Path, [int]$Line = 1)
    $lines = Get-FileLines $Path
    if ($Line -lt 1 -or $Line -gt $lines.Count) { return 0 }
    return @($lines[$Line - 1] -split "`t").Count
}

# Get-FactRow <域> <key> <Out>：facts/<域>.tsv 里第一条 key 命中的整行
function Get-FactRow {
    param([string]$Domain, [string]$Key, [string]$Out)
    $file = Join-Path (Join-Path $Out 'phase-oob\facts') ($Domain + '.tsv')
    foreach ($line in (Get-FileLines $file)) {
        $cols = @($line -split "`t")
        if ($cols.Count -ge 5 -and $cols[0] -ceq $Key) { return $line }
    }
    return ''
}

# Get-FactField <域> <key> <Out> <列>：0=key 1=value 2=source 3=evidence 4=excerpt
function Get-FactField {
    param([string]$Domain, [string]$Key, [string]$Out, [int]$Column)
    $row = Get-FactRow -Domain $Domain -Key $Key -Out $Out
    if ($row -eq '') { return '' }
    $cols = @($row -split "`t")
    if ($Column -lt 0 -or $Column -ge $cols.Count) { return '' }
    return $cols[$Column]
}

function Get-FactValue {
    param([string]$Domain, [string]$Key, [string]$Out)
    return (Get-FactField -Domain $Domain -Key $Key -Out $Out -Column 1)
}

# env.tsv 在 phase-oob 根目录（不在 facts/），格式与 facts 相同
function Get-EnvValue {
    param([string]$Key, [string]$Out)
    $file = Join-Path $Out 'phase-oob\env.tsv'
    foreach ($line in (Get-FileLines $file)) {
        $cols = @($line -split "`t")
        if ($cols.Count -ge 5 -and $cols[0] -ceq $Key) { return $cols[1] }
    }
    return ''
}

function Get-FindingRow {
    param([string]$Id, [string]$Out)
    $file = Join-Path $Out 'phase-oob\findings.tsv'
    foreach ($line in (Get-FileLines $file)) {
        $cols = @($line -split "`t")
        if ($cols.Count -ge 1 -and $cols[0] -ceq $Id) { return $line }
    }
    return ''
}

# Get-FindingField <id> <Out> <列>：0=id 1=status 2=severity 3=title … 10=source
function Get-FindingField {
    param([string]$Id, [string]$Out, [int]$Column)
    $row = Get-FindingRow -Id $Id -Out $Out
    if ($row -eq '') { return '' }
    $cols = @($row -split "`t")
    if ($Column -lt 0 -or $Column -ge $cols.Count) { return '' }
    return $cols[$Column]
}

# 递归取目录下所有文件（用于"凭据不落盘"的全量扫描）
function Get-AllFiles {
    param([string]$Root)
    if (-not (Test-Path -LiteralPath $Root -PathType Container)) { return @() }
    return @(Get-ChildItem -LiteralPath $Root -Recurse -File -Force | ForEach-Object { $_.FullName })
}

# Invoke-CollectBmc <参数数组> → { ExitCode, Output }；被测脚本跑在独立子进程里
function Invoke-CollectBmc {
    param([string[]]$Arguments)
    $out = ''
    $code = -1
    try {
        $out = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script:CollectBmcScript @Arguments 2>&1 | Out-String)
        $code = $LASTEXITCODE
    } catch {
        $out = $out + "`n" + $_.Exception.Message
        $code = -1
    }
    if ($null -eq $code) { $code = -1 }
    return [pscustomobject]@{ ExitCode = [int]$code; Output = [string]$out }
}

# New-FixtureCopy <夹具目录> <标签>：复制到临时目录（用例要改写夹具时用，绝不改仓库里的夹具）
function New-FixtureCopy {
    param([string]$Source, [string]$Tag)
    $dst = Join-Path (New-TestTempDir ('fx-' + $Tag)) 'fixture'
    Copy-Item -LiteralPath $Source -Destination $dst -Recurse -Force
    return $dst
}

# Set-TextUtf8NoBom <路径> <内容>：写 UTF-8 无 BOM（与脚本自身写 TSV 的口径一致）
function Set-TextUtf8NoBom {
    param([string]$Path, [string]$Text)
    [IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($false)))
}

# ---------------------------------------------------------------------------
# 执行
# ---------------------------------------------------------------------------

$caseFiles = @(Get-ChildItem -Path (Join-Path $script:TestsRoot 'windows') -Filter 'test_*.ps1' -File -ErrorAction SilentlyContinue | Sort-Object Name)
if ($caseFiles.Count -eq 0) {
    Write-Output 'FAIL：tests\windows 下没有任何 test_*.ps1 用例文件'
    exit 1
}

foreach ($f in $caseFiles) {
    . $f.FullName
}

if ($script:Cases.Count -eq 0) {
    Write-Output 'FAIL：用例文件没有注册任何 Test-Case'
    exit 1
}

$selected = $script:Cases.ToArray()
if (-not [string]::IsNullOrWhiteSpace($Filter)) {
    $selected = @($script:Cases | Where-Object { $_.Name -like ('*' + $Filter + '*') })
    if ($selected.Count -eq 0) {
        Write-Output ('FAIL：-Filter "{0}" 未命中任何用例（可用 -List 查看）' -f $Filter)
        exit 1
    }
}

if ($List) {
    $k = 0
    foreach ($c in $selected) { $k++; Write-Output ('[{0}] {1}' -f $k, $c.Name) }
    exit 0
}

if (-not (Test-Path -LiteralPath $script:CollectBmcScript -PathType Leaf)) {
    Write-Output ('注意：未找到被测脚本 {0}（相关用例必然失败，这是 TDD 的"先红"状态）' -f $script:CollectBmcScript)
}

$passed = 0
$failed = 0
$failedNames = New-Object System.Collections.Generic.List[string]

foreach ($c in $selected) {
    Write-Output ('== {0} ==' -f $c.Name)
    $before = $script:AssertFails
    try {
        & $c.Body
    } catch {
        Assert-Fail ('用例抛出异常：' + $_.Exception.Message) @($_.ScriptStackTrace)
    }
    if ($script:AssertFails -gt $before) {
        $failed++
        [void]$failedNames.Add($c.Name)
        Write-Output '  -> FAIL'
    } else {
        $passed++
        Write-Output '  -> PASS'
    }
}

foreach ($d in $script:TempDirs) {
    Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Output ''
Write-Output ('PASS {0} / FAIL {1}' -f $passed, $failed)
if ($failed -gt 0) {
    Write-Output ('失败用例：' + ($failedNames -join ', '))
    exit 1
}
exit 0
