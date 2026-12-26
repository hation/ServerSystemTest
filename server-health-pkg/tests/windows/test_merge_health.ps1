# Windows 合并与对外报告回归（离线，不联网；夹具 + Task 11 的 mock 夹具替代真实 BMC）
#
# 覆盖场景（对应计划 Task 12 的必测清单）：
#   1) 只有带内（无 OOB）：三件产物齐全、source 只有 in-band、五态计数正确
#   2) 只有带外：mode=bmc-only、summary 明确"未做带内采集"，不假 PASS
#   3) 带内 + 带外合并：计数 = 两侧之和 - 同 id 去重；两端同 id 冲突时严重者胜且有来源标注
#   4) 空 findings：无异常结论、JSON 合法、HTML 无外链
#   5) 值含中文/引号/<script>/制表符：JSON 合法、HTML 转义
#   6) 输出路径含空格：产物完整
#   7) OOB TSV 列数错位 / 缺文件：中文原因 + 退出码 2，不崩栈、不假绿
#   8) 两档打包：内部含全量 raw、对外只含 FAIL/WARN 引用的证据（且脱敏）
#   9) health.json 与 tests/fixtures/baseline/pre.json 结构同构（递归比对 key 路径）
#  10) -BaselineDir 可选：产出 diff.txt（等价于 lib/baseline.sh 的判定变化口径）
#  11) 脚本编码与语法约束：CRLF、无 PS7 专有语法、不调用 bash

$script:MergeScript = Join-Path $script:PkgRoot 'windows\Merge-Health.ps1'
$script:MergeRunFixture = Join-Path $script:FixturesRoot 'merge-run'
$script:MergePreJson = Join-Path $script:FixturesRoot 'baseline\pre.json'
$script:MergeCollectScript = Join-Path $script:PkgRoot 'windows\Collect-Bmc.ps1'

# Invoke-MergeHealth <参数数组> → { ExitCode, Output }；被测脚本跑在独立子进程里
function Invoke-MergeHealth {
    param([string[]]$Arguments)
    $out = ''
    $code = -1
    try {
        $out = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script:MergeScript @Arguments 2>&1 | Out-String)
        $code = $LASTEXITCODE
    } catch {
        $out = $out + "`n" + $_.Exception.Message
        $code = -1
    }
    if ($null -eq $code) { $code = -1 }
    return [pscustomobject]@{ ExitCode = [int]$code; Output = [string]$out }
}

# ConvertFrom-MergeJson <路径> → 解析结果（解析失败返回 $null，由用例显式断言）
function ConvertFrom-MergeJson {
    param([string]$Path)
    $text = Read-TextUtf8 $Path
    if ($text -eq '') { return $null }
    try { return ($text | ConvertFrom-Json) } catch { return $null }
}

# New-MergeRunCopy <标签>：复制带内夹具到临时目录（用例要改写时用，绝不改仓库夹具）
function New-MergeRunCopy {
    param([string]$Tag)
    return (New-FixtureCopy -Source $script:MergeRunFixture -Tag ('merge-' + $Tag))
}

# New-MergeOobDir <标签>：用 Task 11 的 mock 夹具离线产出真实 phase-oob（不发网络请求）
function New-MergeOobDir {
    param([string]$Tag = 'oob')
    $mock = Join-Path $script:FixturesRoot 'oob-redfish-h620'
    $root = New-TestTempDir ('merge-oob-' + $Tag)
    $out = Join-Path $root 'out'
    $null = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script:MergeCollectScript `
        -Address '127.0.0.1' -Protocol Redfish -Out $out -MockFixture $mock -User 'svc-oob' 2>&1
    return [pscustomobject]@{ Out = $out; Phase = (Join-Path $out 'phase-oob') }
}

# Get-MergeKeyPaths <JSON 节点>：递归取 key 路径（数组元素折叠为 []）
function Get-MergeKeyPaths {
    param($Node, [string]$Prefix = '')
    $out = New-Object System.Collections.Generic.List[string]
    if ($null -eq $Node) { return $out }
    if ($Node -is [System.Array]) {
        foreach ($item in $Node) {
            foreach ($p in (Get-MergeKeyPaths -Node $item -Prefix ($Prefix + '[]'))) { [void]$out.Add($p) }
        }
        return $out
    }
    if ($Node -is [pscustomobject]) {
        foreach ($prop in $Node.PSObject.Properties) {
            $path = $prop.Name
            if ($Prefix -ne '') { $path = $Prefix + '.' + $prop.Name }
            [void]$out.Add((ConvertTo-MergeSchemaPath $path))
            foreach ($p in (Get-MergeKeyPaths -Node $prop.Value -Prefix $path)) { [void]$out.Add($p) }
        }
    }
    return $out
}

# ConvertTo-MergeSchemaPath <路径>：metrics 下的具体传感器/计数器名折叠成 *（不同机器名字必然不同）
function ConvertTo-MergeSchemaPath {
    param([string]$Path)
    if ($Path -match '^metrics\.(temps|fans|counters|smart|dmesg)\..*$') {
        return ('metrics.' + $Matches[1] + '.*')
    }
    return $Path
}

# Get-MergeFindingInJson <JSON> <id> → finding 对象；没有返回 $null
function Get-MergeFindingInJson {
    param($Json, [string]$Id)
    foreach ($f in @($Json.findings)) {
        if ($null -ne $f -and $f.id -ceq $Id) { return $f }
    }
    return $null
}

# Get-MergeEvidenceFiles <解包目录>：evidence/ 下的文件名清单（含相对路径，正斜杠）
function Get-MergeEvidenceFiles {
    param([string]$Root)
    $names = New-Object System.Collections.Generic.List[string]
    $ev = Join-Path $Root 'evidence'
    if (-not (Test-Path -LiteralPath $ev -PathType Container)) { return $names }
    foreach ($f in (Get-ChildItem -LiteralPath $ev -Recurse -File -Force)) {
        [void]$names.Add($f.Name)
    }
    return $names
}

Test-Case 'merge_inband_only_products' {
    $out = Join-Path (New-TestTempDir 'merge-inband') 'out'
    $r = Invoke-MergeHealth @('-RunDir', $script:MergeRunFixture, '-Out', $out)

    Assert-Equal 1 $r.ExitCode '带内夹具含 1 项 FAIL → 退出码 1'
    Assert-NotContains $r.Output 'Exception' '不得抛栈'
    foreach ($name in @('summary.txt', 'health.json', 'report.html', 'manifest.sha256')) {
        Assert-FileExists (Join-Path $out $name) ('必须产出 ' + $name)
    }
    $tars = @(Get-ChildItem -LiteralPath $out -Filter 'server-health-*.tar.gz' -File -ErrorAction SilentlyContinue)
    Assert-Equal 1 $tars.Count '必须产出 1 个内部全量 tar.gz'
    $zips = @(Get-ChildItem -LiteralPath $out -Filter 'server-health-summary-*.zip' -File -ErrorAction SilentlyContinue)
    Assert-Equal 1 $zips.Count '必须产出 1 个对外精简 zip'
    if ($zips.Count -eq 1) {
        $expanded = Join-Path (New-TestTempDir 'merge-inband-expand') 'x'
        Expand-Archive -LiteralPath $zips[0].FullName -DestinationPath $expanded -Force
        $evidence = @(Get-MergeEvidenceFiles $expanded) -join "`n"
        Assert-Contains $evidence 'dmesg-mlx5.txt' '只有带内时对外包也要带 FAIL 引用的证据'
        Assert-NotContains $evidence 'lscpu.txt' '对外包不得含 PASS 引用的证据'
    }

    $j = ConvertFrom-MergeJson (Join-Path $out 'health.json')
    Assert-True ($null -ne $j) 'health.json 必须是合法 JSON'
    if ($null -eq $j) { return }
    Assert-Equal 'H620G50SNABC123' $j.run.machine_id 'machine_id 取自带内 env.tsv/health.json'
    Assert-Equal 'sn' $j.run.id_quality 'id_quality 原样保留'
    Assert-Equal 'inband' $j.run.mode '只有带内时 mode=inband'
    Assert-Equal 7 @($j.findings).Count '7 条带内判定必须全部保留'
    foreach ($f in @($j.findings)) {
        Assert-Equal 'in-band' $f.source ('无带外时 source 只能是 in-band：' + $f.id)
    }
    Assert-Equal 2 $j.summary.PASS 'PASS 计数'
    Assert-Equal 2 $j.summary.WARN 'WARN 计数'
    Assert-Equal 1 $j.summary.FAIL 'FAIL 计数'
    Assert-Equal 1 $j.summary.INFO 'INFO 计数'
    Assert-Equal 1 $j.summary.SKIP 'SKIP 计数'
    Assert-Equal 'H620-G50' $j.env.model 'env.model 透传'
    Assert-Equal 2 @($j.assets.cpus).Count 'assets 透传（2 路 CPU）'

    $summary = Read-TextUtf8 (Join-Path $out 'summary.txt')
    Assert-Contains $summary '总判定：FAIL' 'summary 总判定应为 FAIL'
    Assert-Contains $summary '状态统计：PASS 2 / WARN 2 / FAIL 1 / INFO 1 / SKIP 1（共 7 项）' '五态计数口径'
    Assert-Contains $summary 'NET-008' 'summary 必须列出 FAIL 编号'
    Assert-NotContains $summary 'NOT_A_REAL_SECRET' 'summary 不得出现疑似口令行'

    $html = Read-TextUtf8 (Join-Path $out 'report.html')
    Assert-Equal 0 ([regex]::Matches($html, 'https?://').Count) 'HTML 不得有任何外链'
    Assert-Contains $html 'NET-008' 'HTML 必须含 FAIL 编号'
    Assert-False ($html -match '\{\{(TITLE|META|KPI|FINDINGS|FOOTER)\}\}') '模板占位符必须全部被替换'
}

Test-Case 'merge_oob_only_annotated_not_fake_pass' {
    $oob = New-MergeOobDir 'only'
    Assert-FileExists (Join-Path $oob.Phase 'findings.tsv') 'Task 11 夹具应产出 phase-oob/findings.tsv'
    $out = Join-Path (New-TestTempDir 'merge-oobonly') 'out'
    $r = Invoke-MergeHealth @('-OobDir', $oob.Phase, '-Out', $out)

    Assert-Equal 0 $r.ExitCode '带外 5 项全 PASS → 退出码 0'
    Assert-NotContains $r.Output 'Exception' '不得抛栈'
    foreach ($name in @('summary.txt', 'health.json', 'report.html')) {
        Assert-FileExists (Join-Path $out $name) ('只有带外时也必须产出 ' + $name)
    }

    $j = ConvertFrom-MergeJson (Join-Path $out 'health.json')
    Assert-True ($null -ne $j) 'health.json 必须是合法 JSON'
    if ($null -eq $j) { return }
    Assert-Equal 'bmc-only' $j.run.mode '只有带外时 mode=bmc-only（不是 inband）'
    Assert-Equal 5 @($j.findings).Count '5 条带外判定（BMC-002..006，BMC-001 只属带内）'
    foreach ($f in @($j.findings)) {
        Assert-True ((($f.source -ceq 'redfish') -or ($f.source -ceq 'oob-ipmi'))) ('带外 source 必须是 redfish|oob-ipmi：' + $f.id + '=' + $f.source)
    }
    $inbandCollector = $false
    foreach ($c in @($j.run.collectors)) {
        if ($c.name -eq 'in-band' -and $c.status -eq 'skipped') { $inbandCollector = $true }
    }
    Assert-True $inbandCollector 'collectors 必须显式记录带内 skipped'

    $summary = Read-TextUtf8 (Join-Path $out 'summary.txt')
    Assert-Contains $summary '未做带内采集' '只有带外时必须标注"未做带内采集"，不得假 PASS'
    Assert-Contains $summary '带外模式' 'summary 必须说明本次为带外模式'
}

Test-Case 'merge_conflict_severity_wins_and_counts' {
    $oob = New-MergeOobDir 'conflict'
    $out = Join-Path (New-TestTempDir 'merge-conflict') 'out'
    $r = Invoke-MergeHealth @('-RunDir', $script:MergeRunFixture, '-OobDir', $oob.Phase, '-Out', $out)

    Assert-Equal 1 $r.ExitCode '合并后仍有 1 项 FAIL → 退出码 1'
    $j = ConvertFrom-MergeJson (Join-Path $out 'health.json')
    Assert-True ($null -ne $j) 'health.json 必须是合法 JSON'
    if ($null -eq $j) { return }

    # 带内 7 + 带外 5 - 同 id（BMC-004：带内 WARN / 带外 PASS）去重 1 = 11
    Assert-Equal 11 @($j.findings).Count '计数 = 两侧之和减去同 id 去重'
    Assert-Equal 6 $j.summary.PASS 'PASS：带内 2 + 带外 4（BMC-004 带外那条被带内 WARN 顶掉）'
    Assert-Equal 2 $j.summary.WARN 'WARN：SYS-002 与合并后的 BMC-004'
    Assert-Equal 1 $j.summary.FAIL 'FAIL：NET-008'
    Assert-Equal 1 $j.summary.INFO 'INFO：PROF-001'
    Assert-Equal 1 $j.summary.SKIP 'SKIP：FIRM-001'

    $bmc = @(@($j.findings) | Where-Object { $_.id -ceq 'BMC-004' })
    Assert-Equal 1 $bmc.Count '同 id 只能保留一条（不得静默丢两条，也不得重复两条）'
    if ($bmc.Count -eq 1) {
        Assert-Equal 'WARN' $bmc[0].status '两端同 id 冲突时严重者胜（WARN > PASS）'
        Assert-Contains $bmc[0].title 'in-band' 'title 必须标注带内来源'
        Assert-Contains $bmc[0].title 'redfish' 'title 必须标注带外来源'
    }
    $summary = Read-TextUtf8 (Join-Path $out 'summary.txt')
    Assert-Contains $summary '合并冲突' 'summary 必须显式列出冲突'
    Assert-Contains $summary 'BMC-004' 'summary 冲突段必须点名 id'
    Assert-Contains $summary '状态统计：PASS 6 / WARN 2 / FAIL 1 / INFO 1 / SKIP 1（共 11 项）' '合并后五态计数'
}

Test-Case 'merge_empty_findings_no_issue' {
    $run = New-MergeRunCopy 'empty'
    Set-TextUtf8NoBom (Join-Path $run 'findings.tsv') ''
    $out = Join-Path (New-TestTempDir 'merge-empty') 'out'
    $r = Invoke-MergeHealth @('-RunDir', $run, '-Out', $out)

    Assert-Equal 0 $r.ExitCode '无 finding 即无 FAIL → 退出码 0'
    $j = ConvertFrom-MergeJson (Join-Path $out 'health.json')
    Assert-True ($null -ne $j) '空 findings 时 health.json 仍必须合法'
    if ($null -eq $j) { return }
    Assert-Equal 0 @($j.findings).Count 'findings 必须为空数组'
    Assert-Equal 0 $j.summary.FAIL 'FAIL 计数 0'
    Assert-Equal 0 $j.summary.WARN 'WARN 计数 0'
    Assert-Equal 0 $j.summary.SKIP 'SKIP 计数 0'

    $summary = Read-TextUtf8 (Join-Path $out 'summary.txt')
    Assert-Contains $summary '总判定：PASS' '无 FAIL/WARN → 总判定 PASS'
    Assert-Contains $summary '无异常' '空 findings 必须给"无异常"结论'
    $html = Read-TextUtf8 (Join-Path $out 'report.html')
    Assert-Equal 0 ([regex]::Matches($html, 'https?://').Count) 'HTML 不得有外链'
    Assert-Contains $html '无异常' 'HTML 空表要有说明行'
}

Test-Case 'merge_escaping_special_chars' {
    $run = New-MergeRunCopy 'escape'
    $title = '温度 偏高 "双引号" <script>alert(1)</script>'
    $line = @(
        'TEMP-001',
        'WARN',
        'P2',
        $title,
        ("温度`t偏高"),
        '期望：<= 105',
        'raw/tab.txt:1',
        '可能降频',
        '检查风道',
        'docs/runbook/TEMP-001.md',
        'in-band'
    ) -join "`t"
    Set-TextUtf8NoBom (Join-Path $run 'findings.tsv') ($line + "`n")
    $out = Join-Path (New-TestTempDir 'merge-escape') 'out'
    $r = Invoke-MergeHealth @('-RunDir', $run, '-Out', $out)

    Assert-Equal 0 $r.ExitCode '只有 1 项 WARN、无 FAIL → 退出码 0'
    $jsonText = Read-TextUtf8 (Join-Path $out 'health.json')
    $j = ConvertFrom-MergeJson (Join-Path $out 'health.json')
    Assert-True ($null -ne $j) '含中文/引号/<script>/制表符时 JSON 必须合法'
    if ($null -eq $j) { return }
    Assert-Equal 1 @($j.findings).Count '超列（actual 内嵌制表符）必须并入 actual，不得错位成多条'
    Assert-Equal $title $j.findings[0].title 'title 原样保留（含引号与尖括号）'
    Assert-Contains ([string]$j.findings[0].actual) '温度' 'actual 保留中文'
    Assert-Contains $jsonText '\"双引号\"' 'JSON 里引号必须被转义'

    $html = Read-TextUtf8 (Join-Path $out 'report.html')
    Assert-Contains $html '&lt;script&gt;' 'HTML 必须转义尖括号'
    Assert-False ($html -match '<script>alert') 'HTML 不得出现未转义的数据内 <script>'
    Assert-Contains $html '&quot;双引号&quot;' 'HTML 必须转义双引号'
    Assert-Contains $html '温度' 'HTML 保留中文'
}

Test-Case 'merge_path_with_spaces' {
    $base = New-TestTempDir 'merge-space'
    $out = Join-Path $base 'My Out Dir'
    $r = Invoke-MergeHealth @('-RunDir', $script:MergeRunFixture, '-Out', $out)

    Assert-Equal 1 $r.ExitCode '带内夹具含 FAIL → 退出码 1'
    Assert-NotContains $r.Output 'Exception' '路径含空格不得抛栈'
    foreach ($name in @('summary.txt', 'health.json', 'report.html', 'manifest.sha256')) {
        Assert-FileExists (Join-Path $out $name) ('路径含空格时仍须产出 ' + $name)
    }
    $tars = @(Get-ChildItem -LiteralPath $out -Filter 'server-health-*.tar.gz' -File -ErrorAction SilentlyContinue)
    Assert-Equal 1 $tars.Count '路径含空格时内部包必须生成'
    $manifest = Read-TextUtf8 (Join-Path $out 'manifest.sha256')
    Assert-Contains $manifest 'summary.txt' 'manifest 必须覆盖产物'
    Assert-Contains $manifest 'health.json' 'manifest 必须覆盖产物'
}

Test-Case 'merge_oob_bad_tsv_and_missing_file' {
    $oob = New-MergeOobDir 'bad'
    # 只留 4 列：列数错位必须停下（不能把 title 读成 severity 还继续出报告）
    Set-TextUtf8NoBom (Join-Path $oob.Phase 'findings.tsv') (('BMC-001' + "`t" + 'PASS' + "`t" + 'P0' + "`t" + '列数错位' + "`n"))
    $out = Join-Path (New-TestTempDir 'merge-badtsv') 'out'
    $r = Invoke-MergeHealth @('-OobDir', $oob.Phase, '-Out', $out)
    Assert-Equal 2 $r.ExitCode '列数错位必须非 0（参数/运行错误 = 2）'
    Assert-Contains $r.Output '列' '必须用中文说明列数问题'
    Assert-NotContains $r.Output 'Exception' '不得崩栈'
    Assert-NotContains $r.Output 'At line:' '不得打印调用栈'
    Assert-False (Test-Path -LiteralPath (Join-Path $out 'health.json')) '出错时不得留下看似正常的报告（不假绿）'

    # 缺 findings.tsv
    $empty = New-TestTempDir 'merge-nooob'
    $out2 = Join-Path $empty 'out'
    $r2 = Invoke-MergeHealth @('-OobDir', $empty, '-Out', $out2)
    Assert-Equal 2 $r2.ExitCode 'OOB 缺 findings.tsv 必须退出 2'
    Assert-Contains $r2.Output 'findings.tsv' '必须中文说明缺哪个文件'

    # 什么都没给
    $r3 = Invoke-MergeHealth @('-Out', (Join-Path $empty 'out3'))
    Assert-Equal 2 $r3.ExitCode '既无 -RunDir 也无 -OobDir 必须退出 2'
    Assert-NotContains $r3.Output 'Exception' '参数错误不得崩栈'
}

Test-Case 'merge_pack_two_tiers' {
    $oob = New-MergeOobDir 'pack'
    $out = Join-Path (New-TestTempDir 'merge-pack') 'out'
    $r = Invoke-MergeHealth @('-RunDir', $script:MergeRunFixture, '-OobDir', $oob.Phase, '-Out', $out)
    Assert-Equal 1 $r.ExitCode '合并后仍有 FAIL → 退出码 1'

    $tarFile = @(Get-ChildItem -LiteralPath $out -Filter 'server-health-*.tar.gz' -File)[0].FullName
    $members = @((& tar.exe -tzf $tarFile) | ForEach-Object { ([string]$_).Trim().TrimStart('.', '/') })
    $memberText = $members -join "`n"
    Assert-Contains $memberText 'summary.txt' '内部包含报告'
    Assert-Contains $memberText 'raw/lscpu.txt' '内部包含带内 raw 全量'
    Assert-Contains $memberText 'raw/unused-throughput.txt' '内部包含未被引用的 raw（全量）'
    Assert-Contains $memberText 'phase-oob/raw/redfish-power.json' '内部包含带外 raw 全量'
    Assert-Contains $memberText 'facts/env.tsv' '内部包含带内 facts'

    $zipFile = @(Get-ChildItem -LiteralPath $out -Filter 'server-health-summary-*.zip' -File)[0].FullName
    $expanded = Join-Path (New-TestTempDir 'merge-expand') 'x'
    Expand-Archive -LiteralPath $zipFile -DestinationPath $expanded -Force
    $evidence = @(Get-MergeEvidenceFiles $expanded)
    $evText = $evidence -join "`n"
    Assert-Contains $evText 'dmesg-mlx5.txt' '对外包含 FAIL 引用的证据'
    Assert-Contains $evText 'tainted.txt' '对外包含 WARN 引用的证据'
    Assert-Contains $evText 'ipmitool-sel.txt' '对外包含合并后 BMC-004 引用的证据'
    Assert-NotContains $evText 'lscpu.txt' '对外包不得含 PASS 引用的证据'
    Assert-NotContains $evText 'unused-throughput.txt' '对外包不得含未被引用的证据'
    Assert-NotContains $evText 'redfish-power.json' '对外包不得含本次未被引用的带外证据'
    Assert-FileExists (Join-Path $expanded 'summary.txt') '对外包含 summary.txt'
    Assert-FileExists (Join-Path $expanded 'health.json') '对外包含 health.json'
    Assert-FileExists (Join-Path $expanded 'report.html') '对外包含 report.html'

    $evTextFile = Read-TextUtf8 (Join-Path $expanded 'evidence\dmesg-mlx5.txt')
    Assert-NotContains $evTextFile 'NOT_A_REAL_SECRET' '对外证据必须逐行脱敏（口令行剔除）'
    Assert-Contains $evTextFile 'High temperature' '脱敏只剔除敏感行，其余证据保留'
    # 内部包按契约保留 raw 原文（二次脱敏只作用于对外包，与 lib/report.sh 一致）
    $inner = @((& tar.exe -xzOf $tarFile './raw/dmesg-mlx5.txt') | Out-String)
    Assert-Contains $inner 'NOT_A_REAL_SECRET' '内部包保留 raw 原文'

    $summary = Read-TextUtf8 (Join-Path $out 'summary.txt')
    Assert-NotContains $summary 'NOT_A_REAL_SECRET' 'summary 不得泄口令'
    Assert-NotContains (Read-TextUtf8 (Join-Path $out 'health.json')) 'NOT_A_REAL_SECRET' 'health.json 不得泄口令'
}

Test-Case 'merge_health_json_schema_matches_pre' {
    $oob = New-MergeOobDir 'schema'
    $out = Join-Path (New-TestTempDir 'merge-schema') 'out'
    $null = Invoke-MergeHealth @('-RunDir', $script:MergeRunFixture, '-OobDir', $oob.Phase, '-Out', $out)

    $pre = ConvertFrom-MergeJson $script:MergePreJson
    $j = ConvertFrom-MergeJson (Join-Path $out 'health.json')
    Assert-True ($null -ne $pre) 'pre.json 夹具本身必须可解析'
    Assert-True ($null -ne $j) 'health.json 必须可解析'
    if ($null -eq $pre -or $null -eq $j) { return }

    $expected = @(Get-MergeKeyPaths -Node $pre | Sort-Object -Unique)
    $actual = @(Get-MergeKeyPaths -Node $j | Sort-Object -Unique)
    $diff = @(Compare-Object -ReferenceObject $expected -DifferenceObject $actual)
    $detail = @($diff | ForEach-Object { [string]$_.InputObject + ' (' + [string]$_.SideIndicator + ')' }) -join '; '
    Assert-Equal 0 $diff.Count ('health.json 必须与 pre.json 结构同构（<= 仅 pre 有，=> 仅本产物有）：' + $detail)

    $jsonText = Read-TextUtf8 (Join-Path $out 'health.json')
    Assert-True ($jsonText -match '"schema_version":\s*"1\.0"') 'schema_version 固定 1.0'
    Assert-True ($jsonText -match '"duration_s":\s*\d+') 'duration_s 必须是数字（不加引号）'
    Assert-True ($jsonText -match '"summary":\s*\{"PASS":\s*\d+, "WARN":\s*\d+, "FAIL":\s*\d+, "INFO":\s*\d+, "SKIP":\s*\d+\}') 'summary 五个计数必须是数字'
    Assert-True ($jsonText -match '"CPU0":\s*45') 'metrics 数值必须是数字（不加引号）'
    Assert-True ($jsonText -match '"evidence":\s*\[\{"file":\s*"[^"]+", "lines":\s*"[^"]*"\}\]') 'evidence 必须是 {file, lines} 对象数组'
    Assert-Equal 5 @($j.summary.PSObject.Properties).Count 'summary 恰好 5 个键（五态）'
}

Test-Case 'merge_baseline_diff_optional' {
    $bdir = New-TestTempDir 'merge-base'
    $sub = Join-Path $bdir 'H620G50SNABC123'
    New-Item -ItemType Directory -Force -Path $sub | Out-Null
    Copy-Item -LiteralPath $script:MergePreJson -Destination (Join-Path $sub '20261225T140000.json') -Force
    $out = Join-Path (New-TestTempDir 'merge-diff') 'out'
    $r = Invoke-MergeHealth @('-RunDir', $script:MergeRunFixture, '-Out', $out, '-BaselineDir', $bdir)

    Assert-Equal 1 $r.ExitCode '带内夹具含 FAIL → 退出码 1（基线对比不改变退出码口径）'
    $diffPath = Join-Path $out 'diff.txt'
    Assert-FileExists $diffPath '-BaselineDir 给定时必须产出 diff.txt'
    $diff = Read-TextUtf8 $diffPath
    Assert-Contains $diff '-- 判定变化 --' 'diff 必须按判定变化分段'
    Assert-Contains $diff '退化：BMC-004' 'pre.json 的 BMC-004 INFO → 本次 WARN 应判为退化'
    Assert-Contains $diff '新增：NET-008' '只在本次出现的 FAIL 应记为新增'
    Assert-Contains (Read-TextUtf8 (Join-Path $out 'summary.txt')) '基线' 'summary 必须提到基线对比'
}

Test-Case 'merge_script_encoding_and_constraints' {
    Assert-FileExists $script:MergeScript '被测脚本 windows/Merge-Health.ps1 必须存在'
    $text = [IO.File]::ReadAllText($script:MergeScript)
    Assert-True ($text -clike "*`r`n*") '.ps1 必须用 CRLF'
    $badLines = 0
    $allLines = $text -split "`n"
    for ($i = 0; $i -lt $allLines.Count - 1; $i++) {
        if (-not $allLines[$i].EndsWith("`r")) { $badLines++ }
    }
    Assert-Equal 0 $badLines '每一行都必须以 CRLF 结尾（不得混入纯 LF 行）'
    Assert-False ($text -match '-AsHashtable') '不得使用 PowerShell 7 的 ConvertFrom-Json -AsHashtable'
    Assert-False ($text -match 'ForEach-Object\s+-Parallel') '不得使用 PowerShell 7 的 -Parallel'
    Assert-False ($text -match '(?m)^\s*&\s*bash\b|(?m)\bbash\s+-c') '不得调用 bash'
    Assert-True ($text -clike "*param(*") '必须声明参数块'
    foreach ($p in @('-RunDir', '-OobDir', '-Out', '-Mode', '-BaselineDir')) {
        Assert-Contains $text $p ('必须提供参数 ' + $p)
    }
}
