<#
server-health 巡检包打包脚本（PowerShell 5.1，零外部依赖，离线可运行）

用法：
  powershell -NoProfile -ExecutionPolicy Bypass -File pack.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File pack.ps1 -Version 0.1.1
  powershell -NoProfile -ExecutionPolicy Bypass -File pack.ps1 -OutDir D:\tmp\dist

行为：
  - 读 VERSION（语义化版本 x.y.z）；-Version 可覆盖（包内 VERSION 与 zip 名同时跟随）；
  - 产出两个 zip，**内容完全一致**（解包后逐条同名）：
      dist\server-health-pkg.zip            使用版（日常拷 U 盘用，不带版本号）
      dist\server-health-pkg-v<版本>.zip    留档版（带版本号）
  - 打包范围用**显式清单**，不用通配大扫（避免把夹具、运行数据、本机路径带进包）：
      文件：health.sh、VERSION、pack.ps1
      目录：lib\、profiles\、rules\、share\、windows\、docs\
  - 排除（不进包）：tests\、dist\、server-health-out\、任何 *.json 运行数据、*.log、
    server-health-baseline\、以及任何带本机绝对路径的东西；
  - 打包后自检：包内条目名不得出现 tests/、dist/、server-health-out、*.json、*.log、
    C:\、/Users/、/mnt/c/；必修成员（health.sh / rules / docs / windows / share / profiles /
    VERSION / pack.ps1）必须齐全；**rules\*.rules 引用的每个判定 id 都要在包内有
    docs\runbook\<id>.md**（缺哪篇就列哪篇）；不合格 → 中文原因 + exit 1。
  - zip 条目分隔符统一成 `/`：Compress-Archive 在 PS 5.1 下写的是 `\`，Linux 侧 unzip 会
    警告 "appears to use backslashes as path separators"，python3 -m zipfile 直接解成带反斜杠
    的文件名。故打包后把条目名规范化为 `/`（用 .NET 自带 ZipArchive，不引第三方库）。

约定：
  - 不联网、不调用 bash、不写用户级环境变量；产物只含模板与示例，不含密钥与真实配置。
  - 编码：本文件 CRLF + UTF-8 BOM；退出码 0 = 成功，1 = 打包或自检失败。
#>
[CmdletBinding()]
param(
    # 覆盖版本号（默认读 VERSION）
    [string]$Version = '',

    # 输出目录（默认 <本目录>\dist）
    [string]$OutDir = ''
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }

# Fail <消息>：打包失败统一出口（中文原因 + exit 1，绝不静默产出半个包）
function Fail {
    param([string]$Message)
    Write-Host ('[ERR] ' + $Message) -ForegroundColor Red
    exit 1
}

$pkgRoot = $PSScriptRoot
$distDir = $OutDir
if ([string]::IsNullOrWhiteSpace($distDir)) { $distDir = Join-Path $pkgRoot 'dist' }

# ---------------------------------------------------------------------------
# 0. 前置检查：Compress-Archive 必须可用（PS 5.1 自带；缺失说明运行环境不满足）
# ---------------------------------------------------------------------------
if (-not (Get-Command Compress-Archive -ErrorAction SilentlyContinue)) {
    Fail '缺少 Compress-Archive 命令：本脚本要求 Windows PowerShell 5.1（该 cmdlet 自 5.0 起自带）。请用 powershell.exe -NoProfile -ExecutionPolicy Bypass -File pack.ps1 运行。'
}
try {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
} catch {
    Fail ('无法加载 System.IO.Compression.FileSystem：' + $_.Exception.Message + '（打包后自检需要它，属于 .NET Framework 自带组件）')
}

# ---------------------------------------------------------------------------
# 1. 版本
# ---------------------------------------------------------------------------
$versionFile = Join-Path $pkgRoot 'VERSION'
if (-not (Test-Path -LiteralPath $versionFile -PathType Leaf)) { Fail ('缺少 VERSION 文件：' + $versionFile) }
if ([string]::IsNullOrWhiteSpace($Version)) {
    $Version = ([IO.File]::ReadAllText($versionFile, (New-Object System.Text.UTF8Encoding($false)))).Trim()
}
if ($Version -notmatch '^\d+\.\d+\.\d+$') {
    Fail ('VERSION 格式非法：' + $Version + '（应为 x.y.z，例如 0.1.0）')
}
Write-Host ('==> 版本：' + $Version)

# ---------------------------------------------------------------------------
# 2. 显式清单（新增顶层目录时必须同步改这里，不允许改成通配大扫）
# ---------------------------------------------------------------------------
# 包内根目录名（解包后是一层 server-health-pkg\，避免直接撒在当前目录）
$zipRootName = 'server-health-pkg'
$includeFiles = @('health.sh', 'VERSION', 'pack.ps1')
$includeDirs = @('lib', 'profiles', 'rules', 'share', 'windows', 'docs')

# 排除项（出现在相对路径里就不进包）：运行数据、夹具、旧包与本机工作目录
$excludeNamePatterns = @(
    '(?i)(^|/)(tests|dist|server-health-out|server-health-baseline|pack|\.git)(/|$)',
    '(?i)\.json$',      # 运行数据（health.json / bmc-fragment.json / 基线）；包里只带模板与示例
    '(?i)\.log$',
    '(?i)\.tmp$',
    '(?i)\.zip$',
    '(?i)\.tar\.gz$',
    '(?i)(^|/)__pycache__(/|$)'
)

$relFiles = New-Object System.Collections.Generic.List[string]

foreach ($name in $includeFiles) {
    $src = Join-Path $pkgRoot $name
    if (-not (Test-Path -LiteralPath $src -PathType Leaf)) { Fail ('清单里的文件不存在：' + $src) }
    [void]$relFiles.Add($name)
}

foreach ($dir in $includeDirs) {
    $src = Join-Path $pkgRoot $dir
    if (-not (Test-Path -LiteralPath $src -PathType Container)) { Fail ('清单里的目录不存在：' + $src) }
    $items = @(Get-ChildItem -LiteralPath $src -Recurse -File -Force -ErrorAction SilentlyContinue)
    if ($items.Count -eq 0) { Fail ('清单里的目录是空的：' + $src) }
    foreach ($it in $items) {
        $rel = $it.FullName.Substring($pkgRoot.Length).TrimStart('\', '/').Replace('\', '/')
        $skip = $false
        foreach ($p in $excludeNamePatterns) {
            if ($rel -match $p) { $skip = $true; break }
        }
        if ($skip) { continue }
        [void]$relFiles.Add($rel)
    }
}

$relFiles = @($relFiles | Sort-Object -Unique)
if ($relFiles.Count -eq 0) { Fail '打包清单为空：没有任何文件可打（检查 includeFiles / includeDirs 与排除规则）' }

# ---------------------------------------------------------------------------
# 3. 组包到临时目录（保留相对结构；只拷清单内的文件）
# ---------------------------------------------------------------------------
$stage = Join-Path $env:TEMP ('server-health-pkg-stage-' + [guid]::NewGuid().ToString('N'))
$inner = Join-Path $stage $zipRootName
try {
    New-Item -ItemType Directory -Force -Path $inner | Out-Null
    foreach ($rel in $relFiles) {
        $src = Join-Path $pkgRoot ($rel.Replace('/', '\'))
        $dst = Join-Path $inner ($rel.Replace('/', '\'))
        $dstDir = Split-Path -Parent $dst
        if (-not (Test-Path -LiteralPath $dstDir)) { New-Item -ItemType Directory -Force -Path $dstDir | Out-Null }
        Copy-Item -LiteralPath $src -Destination $dst -Force
    }
    # 包内 VERSION 写本次实际版本（-Version 覆盖时也要与 zip 名一致）
    $stagedVersionFile = Join-Path $inner 'VERSION'
    [IO.File]::WriteAllText($stagedVersionFile, $Version + "`n", (New-Object System.Text.UTF8Encoding($false)))

    $stagedCount = @(Get-ChildItem -LiteralPath $inner -Recurse -File -Force).Count
    Write-Host ('==> 组包完成：清单 ' + $relFiles.Count + ' 个文件 → 暂存 ' + $stagedCount + ' 个文件')

    # -----------------------------------------------------------------------
    # 4. 产物目录与两个 zip
    # -----------------------------------------------------------------------
    if (-not (Test-Path -LiteralPath $distDir)) { New-Item -ItemType Directory -Force -Path $distDir | Out-Null }
    $useZip = Join-Path $distDir 'server-health-pkg.zip'
    $bakZip = Join-Path $distDir ('server-health-pkg-v' + $Version + '.zip')
    foreach ($zip in @($useZip, $bakZip)) {
        if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force; Write-Host ('==> 删除旧包：' + $zip) }
    }

    # Normalize-ZipEntryNames <zip>：把条目名里的 `\` 换成 `/`（PS 5.1 的 Compress-Archive 写反斜杠，
    #   Linux 侧 unzip 会告警、python3 -m zipfile 会解成带反斜杠的文件名）
    function Normalize-ZipEntryNames {
        param([string]$ZipPath)
        $zip = [System.IO.Compression.ZipFile]::Open($ZipPath, [System.IO.Compression.ZipArchiveMode]::Update)
        try {
            $bad = @($zip.Entries | Where-Object { $_.FullName.Contains('\') })
            foreach ($e in $bad) {
                $target = $e.FullName.Replace('\', '/')
                $new = $zip.CreateEntry($target)
                $in = $e.Open()
                try {
                    $out = $new.Open()
                    try { $in.CopyTo($out) } finally { $out.Dispose() }
                } finally { $in.Dispose() }
                $e.Delete()
            }
            return $bad.Count
        } finally { $zip.Dispose() }
    }

    # Get-ZipEntryList <zip>：条目名列表（已排序）
    function Get-ZipEntryList {
        param([string]$ZipPath)
        $zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
        try { return @($zip.Entries | ForEach-Object { $_.FullName } | Sort-Object) }
        finally { $zip.Dispose() }
    }

    foreach ($zip in @($useZip, $bakZip)) {
        Compress-Archive -Path $inner -DestinationPath $zip -CompressionLevel Optimal
        $fixed = Normalize-ZipEntryNames -ZipPath $zip
        if ($fixed -gt 0) { Write-Host ('==> 条目分隔符已规范化：' + $fixed + ' 条（\ → /）') }
        Write-Host ('==> 生成：' + $zip)
    }

    # -----------------------------------------------------------------------
    # 5. 自检（对**包内条目**做，权威口径与 unzip -l 一致）
    # -----------------------------------------------------------------------
    $useEntries = Get-ZipEntryList -ZipPath $useZip
    $bakEntries = Get-ZipEntryList -ZipPath $bakZip
    $problems = New-Object System.Collections.Generic.List[string]

    if ($useEntries.Count -eq 0) { [void]$problems.Add('使用版 zip 是空的') }
    if ($useEntries.Count -ne $bakEntries.Count) {
        [void]$problems.Add('两个 zip 条目数不一致：' + $useEntries.Count + ' vs ' + $bakEntries.Count)
    }
    $diff = @(Compare-Object -ReferenceObject $useEntries -DifferenceObject $bakEntries)
    if ($diff.Count -gt 0) { [void]$problems.Add('两个 zip 条目清单不一致（差异 ' + $diff.Count + ' 条）') }

    # 5.1 禁止出现的条目（运行数据 / 夹具 / 本机绝对路径）
    $forbidden = @(
        @('tests/', '测试夹具与用例不进包'),
        @('dist/', '旧包不进包'),
        @('server-health-out', '运行产物目录不进包'),
        @('server-health-baseline', '基线目录不进包'),
        @('.json', '运行数据（*.json）不进包，只带模板与示例'),
        @('.log', '日志不进包'),
        @('C:\', '本机绝对路径不得进包'),
        @('C:/', '本机绝对路径不得进包'),
        @('/Users/', '本机绝对路径不得进包'),
        @('/mnt/c/', '本机绝对路径不得进包'),
        @('\', '条目分隔符必须是 /（反斜杠在 Linux 侧解包异常）')
    )
    foreach ($entry in $useEntries) {
        foreach ($pair in $forbidden) {
            $needle = [string]$pair[0]
            if ($entry.IndexOf($needle, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                [void]$problems.Add('包内出现禁止条目「' + $entry + '」：' + [string]$pair[1])
            }
        }
    }

    # 5.2 必修成员
    $required = @('health.sh', 'VERSION', 'pack.ps1', 'lib/', 'profiles/', 'rules/', 'share/', 'windows/', 'docs/')
    foreach ($r in $required) {
        $hit = @($useEntries | Where-Object { $_.StartsWith($zipRootName + '/' + $r) })
        if ($hit.Count -eq 0) { [void]$problems.Add('包内缺少必修成员：' + $r) }
    }
    $runbookCount = @($useEntries | Where-Object { $_.StartsWith($zipRootName + '/docs/runbook/') -and $_.EndsWith('.md') }).Count
    # 判定手册覆盖：rules\*.rules 引用的**每个** id 都必须在包内有 docs/runbook/<id>.md
    #   （"每条判定都有处置手册"是交付承诺，缺一篇就等于该条判定现场无处可查）
    $ruleIds = New-Object System.Collections.Generic.List[string]
    $rulesDir = Join-Path $pkgRoot 'rules'
    foreach ($rf in @(Get-ChildItem -LiteralPath $rulesDir -Filter '*.rules' -File -ErrorAction SilentlyContinue)) {
        foreach ($ln in [IO.File]::ReadAllLines($rf.FullName, (New-Object System.Text.UTF8Encoding($false)))) {
            if ($ln -match '^\s*#') { continue }
            if ($ln -match '^([A-Z]+-[0-9]+)\|') {
                $id = $Matches[1]
                if (-not $ruleIds.Contains($id)) { [void]$ruleIds.Add($id) }
            }
        }
    }
    if ($ruleIds.Count -eq 0) { [void]$problems.Add('无法从 rules\*.rules 解析出判定 id（自检失效）') }
    $missingRunbook = New-Object System.Collections.Generic.List[string]
    foreach ($id in $ruleIds) {
        if (@($useEntries | Where-Object { $_ -eq ($zipRootName + '/docs/runbook/' + $id + '.md') }).Count -eq 0) {
            [void]$missingRunbook.Add($id)
        }
    }
    if ($missingRunbook.Count -gt 0) {
        [void]$problems.Add('以下判定 id 在包内缺少 docs/runbook/<id>.md：' + ($missingRunbook -join '、'))
    }
    if (@($useEntries | Where-Object { $_ -eq ($zipRootName + '/docs/README.md') }).Count -eq 0) {
        [void]$problems.Add('包内缺少 docs/README.md')
    }

    # 5.3 包内 VERSION 与本次版本一致（-Version 覆盖时容易漏改）
    $zipForCheck = [System.IO.Compression.ZipFile]::OpenRead($useZip)
    try {
        $verEntry = $zipForCheck.Entries | Where-Object { $_.FullName -eq ($zipRootName + '/VERSION') } | Select-Object -First 1
        if ($null -eq $verEntry) {
            [void]$problems.Add('包内缺少 VERSION 文件')
        } else {
            $reader = New-Object System.IO.StreamReader($verEntry.Open(), (New-Object System.Text.UTF8Encoding($false)))
            try { $zipVersion = $reader.ReadToEnd().Trim() } finally { $reader.Dispose() }
            if ($zipVersion -ne $Version) {
                [void]$problems.Add('包内 VERSION 与本次版本不一致：包内 ' + $zipVersion + '，期望 ' + $Version)
            }
        }
    } finally { $zipForCheck.Dispose() }

    # -----------------------------------------------------------------------
    # 6. 打印清单与结论
    # -----------------------------------------------------------------------
    Write-Host ''
    Write-Host ('== 包内文件清单（' + $useEntries.Count + ' 条）==')
    foreach ($entry in $useEntries) { Write-Host ('  ' + $entry) }
    Write-Host ''
    Write-Host ('== 使用版：' + $useZip)
    Write-Host ('== 留档版：' + $bakZip)
    Write-Host ('== 条目数：使用版 ' + $useEntries.Count + ' / 留档版 ' + $bakEntries.Count)
    Write-Host ('== 判定手册：包内 runbook ' + $runbookCount + ' 篇 / 规则判定 id ' + $ruleIds.Count + ' 个（每个 id 必须有对应手册）')

    if ($problems.Count -gt 0) {
        Write-Host ''
        foreach ($p in $problems) { Write-Host ('[自检失败] ' + $p) -ForegroundColor Red }
        Fail ('打包自检未通过（' + $problems.Count + ' 项）：包不能交付')
    }
    Write-Host '==> 自检通过：无 tests/、无 dist/、无运行数据（*.json / *.log）、无本机绝对路径、条目分隔符为 /。'
    Write-Host ('==> 完成：server-health-pkg v' + $Version)
}
finally {
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
}
exit 0
