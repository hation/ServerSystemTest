# 打包脚本与文档回归（PowerShell 5.1，离线，不联网）
#
# 覆盖（对应计划 Task 15）：
#   1) pack.ps1 能跑通，产出两个 zip（使用版 + 带版本号版）
#   2) 两个 zip 条目数 / 条目清单完全一致（内容一致）
#   3) 包内必修成员齐全：health.sh / VERSION / pack.ps1 / lib / profiles / rules / share / windows / docs
#      + docs/README.md + docs/runbook/*.md
#   4) 包内不含 tests/、dist/、server-health-out、*.json 运行数据、*.log
#   5) 包内条目名不含本机绝对路径（C:\ / C:/ / /Users/ / /mnt/c/），分隔符统一为 /
#   6) runbook 与 rules/*.rules 的判定 id 双向对齐（带外专用 id 走白名单）；文档为 LF（不得混入 CRLF）
#
# 说明：pack.ps1 用 -OutDir 指到测试临时目录，绝不污染仓库里的 dist/。

$script:PackScript = Join-Path $script:PkgRoot 'pack.ps1'
$script:PackRulesDir = Join-Path $script:PkgRoot 'rules'
$script:PackDocsDir = Join-Path $script:PkgRoot 'docs'
$script:PackRunbookDir = Join-Path $script:PackDocsDir 'runbook'
$script:PackCache = $null

# 带外专用判定 id：只有带外（BMC）通道产出，带内 rules/*.rules 里没有规则行——
#   BMC-005「带外采集降级」由 windows\Collect-Bmc.ps1 判定，带内 rules 不可能有它的行。
#   与 bash 侧 tests\cases\test_rules.sh 的口径一致（合法引用集合 = 规则 id ∪ windows 脚本引用的 runbook）。
$script:OutOfBandOnlyIds = @('BMC-005')

# Get-ZipEntryNames <zip>：条目名列表（读不出来返回空数组，由用例显式断言）
function Get-ZipEntryNames {
    param([string]$ZipPath)
    if (-not (Test-Path -LiteralPath $ZipPath -PathType Leaf)) { return @() }
    try { Add-Type -AssemblyName System.IO.Compression.FileSystem } catch { return @() }
    try {
        $zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
        try { return @($zip.Entries | ForEach-Object { $_.FullName }) } finally { $zip.Dispose() }
    } catch { return @() }
}

# Get-PackRun：跑一次 pack.ps1（结果缓存，多个用例共用；不打仓库 dist/）
function Get-PackRun {
    if ($null -ne $script:PackCache) { return $script:PackCache }

    $outDir = Join-Path (New-TestTempDir 'pack') 'dist'
    $output = ''
    $code = -1
    try {
        $output = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script:PackScript -OutDir $outDir 2>&1 | Out-String)
        $code = $LASTEXITCODE
    } catch {
        $output = $output + "`n" + $_.Exception.Message
        $code = -1
    }
    if ($null -eq $code) { $code = -1 }

    $useZip = Join-Path $outDir 'server-health-pkg.zip'
    # 带版本号的留档包：按文件名模式找（版本号来自 VERSION，不在这里写死）
    $bakZip = ''
    if (Test-Path -LiteralPath $outDir -PathType Container) {
        $bak = @(Get-ChildItem -LiteralPath $outDir -Filter 'server-health-pkg-v*.zip' -File -ErrorAction SilentlyContinue)
        if ($bak.Count -gt 0) { $bakZip = $bak[0].FullName }
    }

    $script:PackCache = [pscustomobject]@{
        ExitCode    = [int]$code
        Output      = [string]$output
        OutDir      = $outDir
        UseZip      = $useZip
        BakZip      = $bakZip
        UseEntries  = @(Get-ZipEntryNames $useZip)
        BakEntries  = @(Get-ZipEntryNames $bakZip)
    }
    return $script:PackCache
}

# Test-IdInRules <判定 id>：该 id 是否作为规则行出现在 rules/*.rules（行首 "ID|"）
function Test-IdInRules {
    param([string]$Id)
    $pattern = '(?m)^' + [regex]::Escape($Id) + '\|'
    foreach ($f in @(Get-ChildItem -LiteralPath $script:PackRulesDir -Filter '*.rules' -File -ErrorAction SilentlyContinue)) {
        $text = Read-TextUtf8 $f.FullName
        if ([regex]::IsMatch($text, $pattern)) { return $true }
    }
    return $false
}

# Get-RuleIds → rules/*.rules 里出现过的判定 id（行首 "ID|"，去重排序）
function Get-RuleIds {
    $ids = New-Object System.Collections.Generic.List[string]
    foreach ($f in @(Get-ChildItem -LiteralPath $script:PackRulesDir -Filter '*.rules' -File -ErrorAction SilentlyContinue)) {
        foreach ($m in [regex]::Matches((Read-TextUtf8 $f.FullName), '(?m)^([A-Z][A-Z]*-[0-9]+)\|')) {
            $id = $m.Groups[1].Value
            if (-not $ids.Contains($id)) { [void]$ids.Add($id) }
        }
    }
    return @($ids | Sort-Object)
}

Test-Case 'pack_creates_two_zips' {
    $r = Get-PackRun
    Assert-Equal 0 $r.ExitCode ('pack.ps1 应退出 0；实际输出：' + (Limit-Text $r.Output))
    Assert-True (Test-Path -LiteralPath $r.UseZip -PathType Leaf) ('缺少使用版 zip：' + $r.UseZip)
    Assert-True (Test-Path -LiteralPath $r.BakZip -PathType Leaf) ('缺少带版本号的留档 zip：' + $r.OutDir)
    Assert-True ($r.UseEntries.Count -gt 0) '使用版 zip 条目为空'
    Assert-Contains $r.Output '自检通过' '打包输出应打印自检通过'
    Assert-Contains $r.Output '条目数' '打包输出应打印条目数'
}

Test-Case 'pack_two_zips_have_identical_entries' {
    $r = Get-PackRun
    Assert-Equal $r.UseEntries.Count $r.BakEntries.Count '两个 zip 条目数必须一致'
    $diff = @(Compare-Object -ReferenceObject @($r.UseEntries | Sort-Object) -DifferenceObject @($r.BakEntries | Sort-Object))
    Assert-Equal 0 $diff.Count ('两个 zip 条目清单必须一致；差异：' + (Limit-Text ($diff | Out-String)))
}

Test-Case 'pack_contains_required_members' {
    $r = Get-PackRun
    $joined = ($r.UseEntries -join "`n")
    foreach ($m in @('health.sh', 'VERSION', 'pack.ps1', 'lib/', 'profiles/', 'rules/', 'share/', 'windows/', 'docs/')) {
        Assert-Contains $joined ('server-health-pkg/' + $m) ('包内缺少必修成员：' + $m)
    }
    Assert-Contains $joined 'server-health-pkg/docs/README.md' '包内缺少 docs/README.md'
    Assert-Contains $joined 'server-health-pkg/docs/operation-manual.md' '包内缺少 docs/operation-manual.md'
    Assert-Contains $joined 'server-health-pkg/docs/win-usage.md' '包内缺少 docs/win-usage.md'
    $runbooks = @($r.UseEntries | Where-Object { $_.StartsWith('server-health-pkg/docs/runbook/') -and $_.EndsWith('.md') })
    Assert-True ($runbooks.Count -ge 15) ('包内 docs/runbook 篇数过少：' + $runbooks.Count)
    # 判定规则与采集器必须在包里（现场只有这个包，缺了跑不起来）
    Assert-True (@($r.UseEntries | Where-Object { $_.StartsWith('server-health-pkg/rules/') }).Count -ge 5) '包内 rules/ 少于 5 份规则文件'
    Assert-True (@($r.UseEntries | Where-Object { $_.StartsWith('server-health-pkg/windows/') }).Count -ge 3) '包内 windows/ 少于 3 个脚本'
}

Test-Case 'pack_excludes_tests_and_runtime_data' {
    $r = Get-PackRun
    $joined = ($r.UseEntries -join "`n")
    Assert-NotContains $joined 'tests/' '包内不得包含 tests/'
    Assert-NotContains $joined 'server-health-out' '包内不得包含运行产物目录 server-health-out'
    Assert-NotContains $joined 'server-health-baseline' '包内不得包含基线目录'
    Assert-NotContains $joined '.json' '包内不得包含 *.json 运行数据'
    Assert-NotContains $joined '.log' '包内不得包含 *.log'
    Assert-NotContains $joined '/dist/' '包内不得包含 dist/'
}

Test-Case 'pack_has_no_absolute_paths' {
    $r = Get-PackRun
    $bad = @($r.UseEntries | Where-Object {
            $e = $_
            ($e.Contains('C:\')) -or ($e.Contains('C:/')) -or ($e.Contains('/Users/')) -or
            ($e.Contains('/mnt/c/')) -or ($e.Contains('\'))
        })
    Assert-Equal 0 $bad.Count ('包内条目名不得含本机绝对路径或反斜杠分隔符；命中：' + (Limit-Text ($bad -join ' | ')))
    # 所有条目都必须在 server-health-pkg/ 这一层根目录下（解包不会撒进当前目录）
    $outside = @($r.UseEntries | Where-Object { -not $_.StartsWith('server-health-pkg/') })
    Assert-Equal 0 $outside.Count ('包内条目必须都在 server-health-pkg/ 下；越界：' + (Limit-Text ($outside -join ' | ')))
}

Test-Case 'runbook_ids_exist_in_rules' {
    # 正向：带外的每篇手册（带外专用 id 除外）都要有带内规则行，否则手册承诺的处理项根本不会被判定
    $files = @(Get-ChildItem -LiteralPath $script:PackRunbookDir -Filter '*.md' -File -ErrorAction SilentlyContinue)
    Assert-True ($files.Count -ge 15) ('docs/runbook 篇数过少：' + $files.Count)
    $missing = New-Object System.Collections.Generic.List[string]
    foreach ($f in $files) {
        $id = [System.IO.Path]::GetFileNameWithoutExtension($f.Name)
        if ($script:OutOfBandOnlyIds -contains $id) { continue }
        if (-not (Test-IdInRules $id)) { [void]$missing.Add($id) }
    }
    Assert-Equal 0 $missing.Count ('runbook 引用了 rules/*.rules 里不存在的判定 id（带外专用 id 白名单：' +
        ($script:OutOfBandOnlyIds -join ', ') + '）：' + ($missing -join ', '))

    # 反向：规则里的每个 id 都必须有 docs/runbook/<id>.md（缺了现场遇到该条就没有处置步骤）
    $orphan = New-Object System.Collections.Generic.List[string]
    foreach ($id in (Get-RuleIds)) {
        if (-not (Test-Path -LiteralPath (Join-Path $script:PackRunbookDir ($id + '.md')) -PathType Leaf)) {
            [void]$orphan.Add($id)
        }
    }
    Assert-Equal 0 $orphan.Count ('rules/*.rules 里的判定 id 缺少 docs/runbook/<id>.md（缺：' + ($orphan -join ', ') + '）')

    # 白名单不得成为"手册缺失"的挡箭牌：白名单里的 id 同样必须有手册
    foreach ($id in $script:OutOfBandOnlyIds) {
        Assert-FileExists (Join-Path $script:PackRunbookDir ($id + '.md')) ('带外专用判定 id 也必须有处置手册：' + $id)
    }
}

Test-Case 'docs_and_runbooks_are_lf' {
    # 编码红线：.md 必须是 LF；混入 CRLF 会让包内文本在 Linux 侧出现 ^M
    $docs = @(Get-ChildItem -LiteralPath $script:PackDocsDir -Recurse -File -Filter '*.md' -ErrorAction SilentlyContinue)
    Assert-True ($docs.Count -ge 15) ('docs 下 *.md 过少：' + $docs.Count)
    $withCr = New-Object System.Collections.Generic.List[string]
    foreach ($f in $docs) {
        $bytes = [IO.File]::ReadAllBytes($f.FullName)
        foreach ($b in $bytes) {
            if ($b -eq 13) { [void]$withCr.Add($f.Name); break }
        }
    }
    Assert-Equal 0 $withCr.Count ('以下文档含 CR（应为纯 LF）：' + ($withCr -join ', '))
}
