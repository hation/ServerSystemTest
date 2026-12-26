# Windows 合并与对外报告回归（离线，不联网；夹具 + Task 11 的 mock 夹具替代真实 BMC）
#
# 覆盖场景（对应计划 Task 12 的必测清单 + 评审修复）：
#   1) 只有带内（无 OOB）：三件产物齐全、source 只有 in-band、五态计数正确
#   2) 只有带外：mode=bmc-only、summary 明确"未做带内采集"，不假 PASS
#   3) 带内 + 带外合并：计数 = 两侧之和 - 同 id 去重；跨来源同 id 冲突时严重者胜、证据合并、severity 取更严重
#   4) 空 findings：无异常结论、JSON 合法、HTML 无外链
#   5) 值含中文/引号/<script>/制表符：JSON 合法、HTML 转义
#   6) 输出路径含空格：产物完整
#   7) 列数不足 / 状态非法的行：丢弃 + 告警 + 继续（与 lib/report.sh 同口径）；超列按第 2 列锚点重排
#   8) 两档打包：内部含全量 raw、对外只含 FAIL/WARN 引用的证据（保留相对子目录、逐行脱敏、带 NEXT-STEPS）
#   9) health.json 与 tests/fixtures/baseline/pre.json 结构同构（递归比对 key 路径）
#  10) 全部 SKIP → 总判定不可用（不假绿）；跨机身份不一致 → 退出码 2
#  11) diff 只在 Linux 侧做：本工具只原样复制已有 diff.txt，不做任何计算
#  12) tar.exe 缺失 / 重复打包自我嵌套 / 200MB 上限与裁剪说明 / 编码与脱敏口径
#  13) 脚本编码与语法约束：CRLF、无 PS7 专有语法、不调用 bash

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

# New-MergeCrossMachineOob <标签>：带外身份改成另一台机器（H999DIFFERENT），其余沿用 mock 采集结果
#   用来回归设计 §8.2 红线："目录里出现多个 machine_id 时绝不静默合并两台机器的数据"
function New-MergeCrossMachineOob {
    param([string]$Tag = 'cross')
    $oob = New-MergeOobDir $Tag
    $rows = @(
        ('model' + "`t" + 'H620-G50' + "`t" + 'redfish' + "`t" + 'raw/redfish-system.json:1'),
        ('serial' + "`t" + 'H999DIFFERENT' + "`t" + 'redfish' + "`t" + 'raw/redfish-system.json:1'),
        ('machine_id' + "`t" + 'H999DIFFERENT' + "`t" + 'redfish' + "`t" + 'raw/redfish-system.json:1'),
        ('id_quality' + "`t" + 'sn' + "`t" + 'redfish' + "`t" + 'raw/redfish-system.json:1')
    )
    Set-TextUtf8NoBom (Join-Path $oob.Phase 'env.tsv') (($rows -join "`n") + "`n")
    return $oob
}

# New-MergePlaceholderOob <标签>：带外身份是占位值（只有 BMC 地址 + id_quality=placeholder）
#   现场常见产物：BMC 可达、但 FRU 里取不到 SN → machine_id 只能退化成管理口 IP
function New-MergePlaceholderOob {
    param([string]$Tag = 'placeholder')
    $oob = New-MergeOobDir $Tag
    $rows = @(
        ('model' + "`t" + 'H620-G50' + "`t" + 'redfish' + "`t" + 'raw/redfish-system.json:1'),
        ('serial' + "`t" + 'Not Specified' + "`t" + 'redfish' + "`t" + 'raw/redfish-system.json:1'),
        ('machine_id' + "`t" + '10.0.0.5' + "`t" + 'redfish' + "`t" + 'raw/redfish-system.json:1'),
        ('id_quality' + "`t" + 'placeholder' + "`t" + 'redfish' + "`t" + 'raw/redfish-system.json:1')
    )
    Set-TextUtf8NoBom (Join-Path $oob.Phase 'env.tsv') (($rows -join "`n") + "`n")
    return $oob
}

# Set-MergeInBandPlaceholder <run 目录>：把带内身份改成占位值（DMI 取不到 SN 的现场）
function Set-MergeInBandPlaceholder {
    param([string]$Run)
    $envPath = Join-Path (Join-Path $Run 'facts') 'env.tsv'
    $rows = New-Object System.Collections.Generic.List[string]
    foreach ($line in (Get-FileLines $envPath)) {
        $cols = @($line -split "`t")
        if ($cols[0] -ceq 'machine_id') { $line = @('machine_id', 'To be filled by O.E.M.', 'in-band', 'raw/dmidecode-system.txt:1', '') -join "`t" }
        elseif ($cols[0] -ceq 'serial') { $line = @('serial', 'To be filled by O.E.M.', 'in-band', 'raw/dmidecode-system.txt:5', '') -join "`t" }
        elseif ($cols[0] -ceq 'id_quality') { $line = @('id_quality', 'placeholder', 'in-band', 'raw/dmidecode-system.txt:1', '') -join "`t" }
        [void]$rows.Add($line)
    }
    Set-TextUtf8NoBom $envPath (($rows -join "`n") + "`n")
}

# Expand-MergeZip <zip 路径> <标签> → 解包目录（对外包断言用）
function Expand-MergeZip {
    param([string]$Zip, [string]$Tag)
    $dst = Join-Path (New-TestTempDir ('merge-zip-' + $Tag)) 'x'
    Expand-Archive -LiteralPath $Zip -DestinationPath $dst -Force
    return $dst
}

# Get-MergeFindingById <JSON> <id> → finding 对象；没有返回 $null
function Get-MergeFindingById {
    param($Json, [string]$Id)
    foreach ($f in @($Json.findings)) {
        if ($null -ne $f -and $f.id -ceq $Id) { return $f }
    }
    return $null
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
    Assert-Contains $r.Output '合并完成' '正常路径必须报告合并结果'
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

Test-Case 'merge_zero_row_findings_verdict_unavailable' {
    # findings.tsv 存在但 0 行有效判定：与"全 SKIP"同档 → 结论不可用，且不产交付包
    # （与 bash 侧 report_pack「判定结果缺失不产包」同口径；绝不把"无异常"做成对外交付物）
    $run = New-MergeRunCopy 'zerorow'
    Set-TextUtf8NoBom (Join-Path $run 'findings.tsv') ''
    $out = Join-Path (New-TestTempDir 'merge-zerorow') 'out'
    $r = Invoke-MergeHealth @('-RunDir', $run, '-Out', $out)

    Assert-Equal 2 $r.ExitCode '0 行判定必须拒绝出包（退出码 2），不得假绿'
    Assert-Contains $r.Output '不可用' '必须中文说明结论不可用'
    Assert-NotContains $r.Output 'Exception' '不得崩栈'
    $summary = Read-TextUtf8 (Join-Path $out 'summary.txt')
    Assert-Contains $summary '总判定：不可用' '0 行判定 → 总判定不可用（不得判 PASS）'
    Assert-NotContains $summary '总判定：PASS' '不得判 PASS'
    Assert-NotContains $summary '无异常' '0 行判定时不得出现"无异常"'
    $html = Read-TextUtf8 (Join-Path $out 'report.html')
    Assert-Equal 0 ([regex]::Matches($html, 'https?://').Count) 'HTML 不得有外链'
    Assert-Contains $html '不可用' 'HTML 必须与 summary 同口径显示不可用'
    Assert-NotContains $html '无异常' 'HTML 不得给"无异常"结论'
    $j = ConvertFrom-MergeJson (Join-Path $out 'health.json')
    Assert-True ($null -ne $j) 'health.json 仍必须是合法 JSON'
    if ($null -ne $j) { Assert-Equal 0 @($j.findings).Count 'findings 必须为空数组' }
    Assert-Equal 0 @(Get-ChildItem -LiteralPath $out -Filter 'server-health-*' -File -ErrorAction SilentlyContinue).Count '0 行判定不得产两档交付包'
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
    # 只留 4 列：列数不足的行必须【丢弃 + 告警 + 继续】（与 lib/report.sh 的 _report_findings_norm 同口径）
    # 同时给一条合法行，保证"丢弃脏行后仍有判定"（0 行判定另有专门用例）
    $goodRow = @('BMC-005', 'PASS', 'P2', '采集完整', '资源全采到', '期望：无降级', '—', '无', '无需处理', 'docs/runbook/BMC-005.md', 'redfish') -join "`t"
    Set-TextUtf8NoBom (Join-Path $oob.Phase 'findings.tsv') (($goodRow + "`n") + ('BMC-001' + "`t" + 'PASS' + "`t" + 'P0' + "`t" + '列数不足' + "`n"))
    $out = Join-Path (New-TestTempDir 'merge-badtsv') 'out'
    $r = Invoke-MergeHealth @('-OobDir', $oob.Phase, '-Out', $out)
    Assert-Equal 0 $r.ExitCode '列数不足的行只丢弃不中断（与 bash 口径一致，不再 exit 2）'
    Assert-Contains $r.Output '丢弃' '必须用中文说明哪一行被丢弃'
    Assert-Contains $r.Output '列数不足' '必须用中文说明丢弃原因（列数）'
    Assert-NotContains $r.Output 'Exception' '不得崩栈'
    Assert-FileExists (Join-Path $out 'health.json') '丢弃非法行后仍须产出报告（不因一行脏数据整轮失败）'
    $j = ConvertFrom-MergeJson (Join-Path $out 'health.json')
    Assert-True ($null -ne $j) 'health.json 必须合法'
    if ($null -ne $j) {
        Assert-Equal 1 @($j.findings).Count '被丢弃的行不得参与计数'
        Assert-Equal 'BMC-005' (@($j.findings)[0].id) '只保留合法行'
    }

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

    $evTextFile = Read-TextUtf8 (Join-Path $expanded 'evidence\raw\dmesg-mlx5.txt')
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

Test-Case 'merge_diff_only_copied_not_computed' {
    # 设计 §7.4：diff 只在 Linux 侧做，Merge-Health.ps1 不参与 diff
    $run = New-MergeRunCopy 'nodiff'
    $out = Join-Path (New-TestTempDir 'merge-nodiff') 'out'
    $r = Invoke-MergeHealth @('-RunDir', $run, '-Out', $out)
    Assert-Equal 1 $r.ExitCode '带内夹具含 FAIL → 退出码 1'
    Assert-False (Test-Path -LiteralPath (Join-Path $out 'diff.txt')) '没有现成 diff.txt 时本工具不得自己算 diff（不造 diff.txt）'

    # run 目录里已有 Linux 侧生成的 diff.txt：必须原样复制（逐字节一致），不做任何计算
    $fake = "== 基线差异 ==`n-- 判定变化 --`n退化：BMC-004 INFO → WARN`n"
    $srcDiff = Join-Path $run 'diff.txt'
    [IO.File]::WriteAllText($srcDiff, $fake, (New-Object System.Text.UTF8Encoding($false)))
    $out2 = Join-Path (New-TestTempDir 'merge-diffcopy') 'out'
    $r2 = Invoke-MergeHealth @('-RunDir', $run, '-Out', $out2)
    Assert-Equal 1 $r2.ExitCode '复制 diff.txt 不改变退出码口径'
    $copied = Join-Path $out2 'diff.txt'
    Assert-FileExists $copied 'run 目录已有 diff.txt 时必须原样复制进产物'
    if (Test-Path -LiteralPath $copied) {
        $h1 = (Get-FileHash -LiteralPath $srcDiff -Algorithm SHA256).Hash
        $h2 = (Get-FileHash -LiteralPath $copied -Algorithm SHA256).Hash
        Assert-Equal $h1 $h2 'diff.txt 必须逐字节一致（本工具不得改写或重算）'
    }
    Assert-Contains (Read-TextUtf8 (Join-Path $out2 'summary.txt')) '原样复制' 'summary 必须注明 diff.txt 来自 Linux 侧原样复制'
}

Test-Case 'merge_all_skip_verdict_unavailable' {
    # C1：全部 SKIP 时绝不能给"PASS / 无异常"（与 lib/report.sh 的 _report_verdict_note 同口径）
    $run = New-MergeRunCopy 'allskip'
    $rows = New-Object System.Collections.Generic.List[string]
    foreach ($i in @(1, 2, 3, 4, 5)) {
        [void]$rows.Add((@(('SKIP-00' + $i), 'SKIP', 'P2', ('缺数据源 ' + $i), '命令不存在，未采到', '期望：可读', '—', '该项未知', '安装工具后重跑', ('docs/runbook/SKIP-00' + $i + '.md'), 'in-band') -join "`t"))
    }
    Set-TextUtf8NoBom (Join-Path $run 'findings.tsv') (($rows -join "`n") + "`n")
    $out = Join-Path (New-TestTempDir 'merge-allskip') 'out'
    $r = Invoke-MergeHealth @('-RunDir', $run, '-Out', $out)

    Assert-Equal 0 $r.ExitCode '全部 SKIP 时无 FAIL/WARN → 退出码 0（但结论必须写"不可用"）'
    Assert-NotContains $r.Output 'Exception' '不得崩栈'
    $summary = Read-TextUtf8 (Join-Path $out 'summary.txt')
    Assert-Contains $summary '总判定：不可用' '全部判定项被跳过 → 总判定不可用（不得判 PASS）'
    Assert-Contains $summary '全部判定项被跳过' '必须写明原因（与 lib/report.sh 同文案）'
    Assert-Contains $summary '请以 root 重跑' '必须给出可执行建议'
    Assert-NotContains $summary '无异常' '全部 SKIP 时不得出现"无异常"'
    Assert-NotContains $summary '总判定：PASS' '不得判 PASS'

    $html = Read-TextUtf8 (Join-Path $out 'report.html')
    Assert-Contains $html '不可用' 'HTML 的 KPI 与 meta 必须同口径显示不可用'
    Assert-NotContains $html '无异常' 'HTML 不得给"无异常"结论'

    $j = ConvertFrom-MergeJson (Join-Path $out 'health.json')
    Assert-True ($null -ne $j) 'health.json 仍必须合法'
    if ($null -ne $j) { Assert-Equal 5 $j.summary.SKIP '5 条 SKIP 原样计数' }
}

Test-Case 'merge_partial_skip_not_claim_clean' {
    # C1-B：SKIP>0 但并非全部跳过时，结论只覆盖"已判定项"，不得把整机写成"无异常"
    # （与 lib/report.sh 的 _report_skip_note / summary 同口径；summary 与 HTML 都要改）
    $run = New-MergeRunCopy 'partial-skip'
    $rows = New-Object System.Collections.Generic.List[string]
    foreach ($i in @(1, 2, 3)) {
        [void]$rows.Add((@(('OK-00' + $i), 'PASS', 'P1', ('已判定 ' + $i), '正常', '期望：正常', 'raw/lscpu.txt:1', '无', '无需处理', ('docs/runbook/SYS-00' + $i + '.md'), 'in-band') -join "`t"))
    }
    foreach ($i in @(1, 2)) {
        [void]$rows.Add((@(('SKIP-00' + $i), 'SKIP', 'P2', ('缺数据源 ' + $i), '命令不存在，未采到', '期望：可读', '—', '该项未知', '安装工具后重跑', ('docs/runbook/SKIP-00' + $i + '.md'), 'in-band') -join "`t"))
    }
    Set-TextUtf8NoBom (Join-Path $run 'findings.tsv') (($rows -join "`n") + "`n")
    $out = Join-Path (New-TestTempDir 'merge-partial-skip') 'out'
    $r = Invoke-MergeHealth @('-RunDir', $run, '-Out', $out)

    Assert-Equal 0 $r.ExitCode '只有 PASS/SKIP、无 FAIL → 退出码 0'
    Assert-NotContains $r.Output 'Exception' '不得崩栈'
    $summary = Read-TextUtf8 (Join-Path $out 'summary.txt')
    Assert-Contains $summary '总判定：PASS' '有 PASS 项且无 FAIL/WARN → 总判定 PASS'
    Assert-Contains $summary '其中 2 项因缺数据源未判定' 'SKIP>0 时必须写明未判定项数与原因'
    Assert-Contains $summary '结论仅覆盖已判定项' 'SKIP>0 时必须限定结论范围'
    Assert-NotContains $summary '无异常' 'SKIP>0 时 summary 不得写"无异常"'

    $html = Read-TextUtf8 (Join-Path $out 'report.html')
    Assert-Contains $html '其中 2 项因缺数据源未判定' 'HTML 必须与 summary 同口径写明未判定项数'
    Assert-Contains $html '结论仅覆盖已判定项' 'HTML 必须限定结论范围'
    Assert-NotContains $html '无异常' 'SKIP>0 时 HTML 也不得写"无异常"'

    # 反例：真的没有 SKIP 时仍允许"无异常"（口径不能被改成一概不敢下结论）
    $run2 = New-MergeRunCopy 'no-skip'
    $rows2 = New-Object System.Collections.Generic.List[string]
    foreach ($i in @(1, 2, 3)) {
        [void]$rows2.Add((@(('OK-01' + $i), 'PASS', 'P1', ('已判定 ' + $i), '正常', '期望：正常', 'raw/lscpu.txt:1', '无', '无需处理', ('docs/runbook/SYS-00' + $i + '.md'), 'in-band') -join "`t"))
    }
    Set-TextUtf8NoBom (Join-Path $run2 'findings.tsv') (($rows2 -join "`n") + "`n")
    $out2 = Join-Path (New-TestTempDir 'merge-no-skip') 'out'
    $r2 = Invoke-MergeHealth @('-RunDir', $run2, '-Out', $out2)

    Assert-Equal 0 $r2.ExitCode '全 PASS → 退出码 0'
    $summary2 = Read-TextUtf8 (Join-Path $out2 'summary.txt')
    Assert-Contains $summary2 '无异常' 'SKIP==0 时仍可写"无异常"'
    Assert-NotContains $summary2 '未判定' 'SKIP==0 时不得出现"未判定"'
    Assert-NotContains (Read-TextUtf8 (Join-Path $out2 'report.html')) '未判定' 'SKIP==0 时 HTML 不得出现"未判定"'
}

Test-Case 'merge_placeholder_identity_not_blocked' {
    # 带外只有 BMC 地址 + id_quality=placeholder（BMC 可达但 FRU 取不到 SN 的正常产物）：
    # 占位侧身份值不计入比对集合，不得因此误拒合法合并
    $oob = New-MergePlaceholderOob 'ph-oob'
    $out = Join-Path (New-TestTempDir 'merge-ph') 'out'
    $r = Invoke-MergeHealth @('-RunDir', $script:MergeRunFixture, '-OobDir', $oob.Phase, '-Out', $out)

    Assert-Equal 1 $r.ExitCode '占位身份不得误拒合并（带内仍有 1 项 FAIL → 退出码 1）'
    Assert-NotContains $r.Output '机器身份不一致' '占位身份不得报"机器身份不一致"'
    Assert-Contains $r.Output 'placeholder' '必须说明跳过了占位身份校验'
    Assert-NotContains $r.Output 'Exception' '不得崩栈'
    foreach ($name in @('summary.txt', 'health.json', 'report.html')) {
        Assert-FileExists (Join-Path $out $name) ('占位身份时必须正常产出 ' + $name)
    }
    $summary = Read-TextUtf8 (Join-Path $out 'summary.txt')
    Assert-Contains $summary '机器身份为占位值（placeholder），已跳过一致性校验' 'summary 顶部必须标注跳过占位身份校验'
    $j = ConvertFrom-MergeJson (Join-Path $out 'health.json')
    Assert-True ($null -ne $j) 'health.json 必须合法'
    if ($null -ne $j) { Assert-Equal 11 @($j.findings).Count '占位身份下两侧判定照常合并（7 + 5 - 同 id 去重 1）' }
}

Test-Case 'merge_inband_placeholder_identity_not_blocked' {
    # 反向：带内身份是占位值（DMI 取不到 SN）、带外是真实 SN → 同样不得拒绝
    $run = New-MergeRunCopy 'ph-inband'
    Set-MergeInBandPlaceholder $run
    $oob = New-MergeOobDir 'ph-inband'
    $out = Join-Path (New-TestTempDir 'merge-ph-inband') 'out'
    $r = Invoke-MergeHealth @('-RunDir', $run, '-OobDir', $oob.Phase, '-Out', $out)

    Assert-Equal 1 $r.ExitCode '带内占位身份不得误拒合并（带内仍有 1 项 FAIL → 退出码 1）'
    Assert-NotContains $r.Output '机器身份不一致' '带内占位身份不得报"机器身份不一致"'
    Assert-FileExists (Join-Path $out 'summary.txt') '带内占位身份时必须正常产出 summary.txt'
    Assert-Contains (Read-TextUtf8 (Join-Path $out 'summary.txt')) '机器身份为占位值（placeholder），已跳过一致性校验' 'summary 顶部必须标注跳过占位身份校验'
}

Test-Case 'merge_machine_mismatch_blocks' {
    # C2：设计 §8.2 红线——两台机器的数据绝不静默合并
    $oob = New-MergeCrossMachineOob 'block'
    $out = Join-Path (New-TestTempDir 'merge-mismatch') 'out'
    $r = Invoke-MergeHealth @('-RunDir', $script:MergeRunFixture, '-OobDir', $oob.Phase, '-Out', $out)

    Assert-Equal 2 $r.ExitCode '两端机器身份不同 → 退出码 2（拒绝合并）'
    Assert-Contains $r.Output '机器身份不一致' '必须中文说明拒绝原因'
    Assert-Contains $r.Output 'H999DIFFERENT' '报错要点名两端身份'
    Assert-Contains $r.Output 'AllowMachineMismatch' '必须提示显式放行开关'
    Assert-NotContains $r.Output 'Exception' '不得崩栈'
    Assert-NotContains $r.Output '合并完成' '被拒时不得先报"合并完成"再报错（成功提示必须在全部校验与产物写完之后）'
    Assert-False (Test-Path -LiteralPath (Join-Path $out 'health.json')) '拒绝合并时不得留下看似正常的报告（不假绿）'
}

Test-Case 'merge_machine_mismatch_allowed_with_flag' {
    $oob = New-MergeCrossMachineOob 'allow'
    $out = Join-Path (New-TestTempDir 'merge-allow') 'out'
    $r = Invoke-MergeHealth @('-RunDir', $script:MergeRunFixture, '-OobDir', $oob.Phase, '-Out', $out, '-AllowMachineMismatch')

    Assert-Equal 1 $r.ExitCode '显式放行后照常合并（带内仍有 1 项 FAIL）'
    Assert-NotContains $r.Output 'Exception' '放行路径不得崩栈'
    foreach ($name in @('summary.txt', 'health.json', 'report.html')) {
        Assert-FileExists (Join-Path $out $name) ('放行后仍须产出 ' + $name)
    }
    $summary = Read-TextUtf8 (Join-Path $out 'summary.txt')
    Assert-Contains $summary '已忽略机器身份不一致' 'summary 顶部必须标注放行'
    Assert-Contains $summary 'H999DIFFERENT' '标注要点名两端身份'
}

Test-Case 'merge_invalid_row_dropped_and_continue' {
    # I1：非法状态的行丢弃 + 告警 + 继续（与 lib/report.sh 同口径，不再 exit 2）
    $run = New-MergeRunCopy 'badrow'
    $rows = New-Object System.Collections.Generic.List[string]
    foreach ($i in @(1, 2, 3, 4, 5, 6)) {
        [void]$rows.Add((@(('OK-00' + $i), 'PASS', 'P1', ('合法行 ' + $i), '正常', '期望：正常', 'raw/lscpu.txt:1', '无', '无需处理', ('docs/runbook/CPU-00' + $i + '.md'), 'in-band') -join "`t"))
    }
    [void]$rows.Add((@('WARN-001', 'WARN', 'P2', '合法告警行', '异常', '期望：正常', 'raw/tainted.txt:1', '需跟进', '复查', 'docs/runbook/SYS-002.md', 'in-band') -join "`t"))
    $bad = @('BROKEN-1', 'BROKEN', 'P2', '状态不在五态内', 'x', '期望：无', '—', 'x', 'x', 'docs/runbook/CPU-001.md', 'in-band') -join "`t"
    Set-TextUtf8NoBom (Join-Path $run 'findings.tsv') ((@($rows) + $bad) -join "`n")
    $out = Join-Path (New-TestTempDir 'merge-badrow') 'out'
    $r = Invoke-MergeHealth @('-RunDir', $run, '-Out', $out)

    Assert-Equal 0 $r.ExitCode '非法状态的行丢弃后继续（剩 7 条无 FAIL → 退出码 0），不得 exit 2'
    Assert-Contains $r.Output '丢弃' '必须告警说明哪一行被丢弃'
    Assert-Contains $r.Output '状态非法' '告警必须指明是状态非法'
    Assert-NotContains $r.Output 'Exception' '不得崩栈'
    foreach ($name in @('summary.txt', 'health.json', 'report.html')) {
        Assert-FileExists (Join-Path $out $name) ('丢弃非法行后仍须产出 ' + $name)
    }
    $j = ConvertFrom-MergeJson (Join-Path $out 'health.json')
    Assert-True ($null -ne $j) 'health.json 必须合法'
    if ($null -ne $j) { Assert-Equal 7 @($j.findings).Count '只保留 7 条合法判定（被丢弃的行不计数）' }
    Assert-Contains (Read-TextUtf8 (Join-Path $out 'summary.txt')) '状态统计：PASS 6 / WARN 1 / FAIL 0 / INFO 0 / SKIP 0（共 7 项）' '计数只算合法行'
}

Test-Case 'merge_over_column_anchor_reorder' {
    # I1/M7：超列时以第 2 列（状态）为锚点重排，并告警说明落点
    $run = New-MergeRunCopy 'anchor'
    $idTab = @('NET', '008', 'FAIL', 'P0', 'Mellanox 报告高温或固件致命错误', 'dmesg 命中 High temperature', '期望：无 High temperature', 'raw/dmesg-mlx5.txt:12-35', '固件进入 fatal', '检查 ASIC 温度', 'docs/runbook/NET-008.md', 'in-band') -join "`t"
    $extra = @('OVR-001', 'PASS', 'P2', '多余列落在 actual', '命令输出 一', '命令输出 二', '期望：无', 'raw/lscpu.txt:1', '无', '无需处理', 'docs/runbook/CPU-001.md', 'in-band') -join "`t"
    Set-TextUtf8NoBom (Join-Path $run 'findings.tsv') ($idTab + "`n" + $extra + "`n")
    $out = Join-Path (New-TestTempDir 'merge-anchor') 'out'
    $r = Invoke-MergeHealth @('-RunDir', $run, '-Out', $out)

    Assert-Equal 1 $r.ExitCode '重排后 NET-008 仍为 FAIL → 退出码 1（不得因 12 列而报错退出）'
    Assert-Contains $r.Output '按第 2 列锚点重排' '超列必须用第 2 列锚点重排'
    Assert-Contains $r.Output '多余列' '必须告警说明有多余列'
    Assert-Contains $r.Output '并入第 5 列' '告警必须说明多余列的落点（actual）'
    $j = ConvertFrom-MergeJson (Join-Path $out 'health.json')
    Assert-True ($null -ne $j) 'health.json 必须合法'
    if ($null -ne $j) {
        Assert-Equal 2 @($j.findings).Count '两行都必须保留'
        $net = Get-MergeFindingById $j 'NET 008'
        Assert-True ($null -ne $net) 'id 里的制表符必须被并回 id（NET 008）'
        if ($null -ne $net) {
            Assert-Equal 'FAIL' $net.status '锚点重排后状态必须取对（FAIL）'
            $ev = (@($net.evidence) | ForEach-Object { $_.file }) -join ' '
            Assert-Contains $ev 'raw/dmesg-mlx5.txt' '锚点重排后证据路径必须对得上'
        }
        $ovr = Get-MergeFindingById $j 'OVR-001'
        Assert-True ($null -ne $ovr) '多余列落在 actual 的行仍须保留'
        if ($null -ne $ovr) { Assert-Contains ([string]$ovr.actual) '命令输出 二' '多余列必须并入 actual（不得错位成一条新行）' }
    }
}

Test-Case 'merge_conflict_merges_evidence_and_severity' {
    # I2：跨来源同 id 冲突 → 状态取更严重、severity 取更严重、证据两侧合并
    $run = New-MergeRunCopy 'conflict2'
    $inbandRow = @('SEL-009', 'FAIL', 'P2', '带内 SEL 出现 Critical', 'SEL 1 条 Critical', '期望：0 条 Critical', 'raw/ipmitool-sel.txt:1', '可能已降级', '查 BMC 明细', 'docs/runbook/BMC-004.md', 'in-band') -join "`t"
    Set-TextUtf8NoBom (Join-Path $run 'findings.tsv') ($inbandRow + "`n")
    $oob = New-MergeOobDir 'conflict2'
    $oobRow = @('SEL-009', 'FAIL', 'P1', '带外 SEL 出现 Critical', 'SEL 2 条 Critical', '期望：0 条 Critical', 'raw/redfish-sel-entries.json:3', '可能已降级', '查 BMC 明细', 'docs/runbook/BMC-004.md', 'redfish') -join "`t"
    Set-TextUtf8NoBom (Join-Path $oob.Phase 'findings.tsv') ($oobRow + "`n")
    $out = Join-Path (New-TestTempDir 'merge-conflict2') 'out'
    $r = Invoke-MergeHealth @('-RunDir', $run, '-OobDir', $oob.Phase, '-Out', $out)

    Assert-Equal 1 $r.ExitCode '两侧都 FAIL → 退出码 1'
    $j = ConvertFrom-MergeJson (Join-Path $out 'health.json')
    Assert-True ($null -ne $j) 'health.json 必须合法'
    if ($null -eq $j) { return }
    Assert-Equal 1 @($j.findings).Count '跨来源同 id 合并成 1 条'
    $f = @($j.findings)[0]
    Assert-Equal 'FAIL' $f.status '状态取更严重者'
    Assert-Equal 'P1' $f.severity 'severity 必须取更严重（P1 比 P2 严重）'
    $ev = (@($f.evidence) | ForEach-Object { $_.file }) -join ' '
    Assert-Contains $ev 'raw/ipmitool-sel.txt' '证据必须合并两侧（带内那条不得丢）'
    Assert-Contains $ev 'raw/redfish-sel-entries.json' '证据必须合并两侧（带外那条不得丢）'
    Assert-Contains ([string]$f.actual) '带内' 'actual 必须标注来源（带内）'
    Assert-Contains ([string]$f.actual) '带外' 'actual 必须标注来源（带外）'
    Assert-Contains ([string]$f.title) 'in-band' 'title 必须保留来源标注（带内 source）'
    Assert-Contains ([string]$f.title) 'redfish' 'title 必须保留来源标注（带外 source）'
    Assert-Contains (Read-TextUtf8 (Join-Path $out 'summary.txt')) '合并冲突' 'summary 必须显式列出冲突'

    $zip = @(Get-ChildItem -LiteralPath $out -Filter 'server-health-summary-*.zip' -File)[0].FullName
    $x = Expand-MergeZip $zip 'conflict2'
    Assert-FileExists (Join-Path $x 'evidence\raw\ipmitool-sel.txt') '对外包必须带带内那份证据'
    Assert-FileExists (Join-Path $x 'evidence\raw\redfish-sel-entries.json') '对外包必须带带外那份证据'
}

Test-Case 'merge_external_evidence_keeps_relative_dirs' {
    # I4：对外包证据保留相对子目录（与 report 里写的路径一致）
    $run = New-MergeRunCopy 'evsub'
    $deep = Join-Path (Join-Path (Join-Path $run 'raw') 'sub') 'deep.txt'
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $deep) | Out-Null
    Set-TextUtf8NoBom $deep ("deep evidence line`n")
    $row = @('DEEP-001', 'WARN', 'P2', '深层证据路径', '深层文件命中', '期望：无', 'raw/sub/deep.txt:1', '需跟进', '查看文件', 'docs/runbook/SYS-002.md', 'in-band') -join "`t"
    Set-TextUtf8NoBom (Join-Path $run 'findings.tsv') ($row + "`n")
    $out = Join-Path (New-TestTempDir 'merge-evsub') 'out'
    $null = Invoke-MergeHealth @('-RunDir', $run, '-Out', $out)

    $zip = @(Get-ChildItem -LiteralPath $out -Filter 'server-health-summary-*.zip' -File)[0].FullName
    $x = Expand-MergeZip $zip 'evsub'
    Assert-FileExists (Join-Path $x 'evidence\raw\sub\deep.txt') '对外包必须保留证据的相对子目录（evidence/raw/sub/deep.txt）'
    Assert-Contains (Read-TextUtf8 (Join-Path $x 'evidence\raw\sub\deep.txt')) 'deep evidence line' '证据内容必须带上'
}

Test-Case 'merge_internal_pack_excludes_previous_archives' {
    # I5：-OobDir X -Out X 连跑两次，内部包不得把上一轮的包打进去
    $oob = New-MergeOobDir 'nested'
    $dir = $oob.Phase
    $null = Invoke-MergeHealth @('-OobDir', $dir, '-Out', $dir)
    $first = @(Get-ChildItem -LiteralPath $dir -File -Force | Where-Object { $_.Name -like 'server-health-*' })
    Assert-True ($first.Count -ge 1) '第一轮必须产出交付包（否则本用例无效）'

    $null = Invoke-MergeHealth @('-OobDir', $dir, '-Out', $dir)
    $tars = @(Get-ChildItem -LiteralPath $dir -Filter '*.tar.gz' -File | Sort-Object Name)
    Assert-True ($tars.Count -ge 1) '第二轮仍须产出内部包'
    if ($tars.Count -eq 0) { return }
    $members = @((& tar.exe -tzf $tars[$tars.Count - 1].FullName) | ForEach-Object { ([string]$_).Trim() })
    $memberText = $members -join "`n"
    Assert-NotContains $memberText '.tar.gz' '内部包不得包含上一轮的 tar.gz（自我嵌套）'
    Assert-NotContains $memberText '.zip' '内部包不得包含上一轮的 zip'
    Assert-NotContains $memberText 'manifest.sha256' '内部包不得包含 manifest（每轮都会变）'
    Assert-Contains $memberText 'findings.tsv' '内部包仍须含本次全量输入'
}

Test-Case 'merge_raw_limit_and_trim_notice' {
    # M1：raw 200MB 上限提示 + 编排层写的裁剪说明整段拼进 summary
    $run = New-MergeRunCopy 'trim'
    $trim = "裁剪清单（由编排层 live_trim_raw 写入）：`n  - raw/dmesg-full.txt 已截断为头尾各 200 行`n"
    Set-TextUtf8NoBom (Join-Path $run 'summary-raw-trim.txt') $trim
    $out = Join-Path (New-TestTempDir 'merge-trim') 'out'
    $null = Invoke-MergeHealth @('-RunDir', $run, '-Out', $out)

    $summary = Read-TextUtf8 (Join-Path $out 'summary.txt')
    Assert-Contains $summary '上限 200 MB' 'summary 必须给出 raw 的 200MB 上限提示（与 lib/report.sh 一致）'
    Assert-Contains $summary 'raw/dmesg-full.txt 已截断为头尾各 200 行' 'summary-raw-trim.txt 必须整段拼进 summary（本工具不代做裁剪）'
}

Test-Case 'merge_tar_missing_fallback_naming' {
    # M2：tar.exe 缺失 → 内部包退化为 zip，且产物名不得变成 *.tar.zip；summary 追加实际打包格式
    $oob = New-MergeOobDir 'notar'
    $out = Join-Path (New-TestTempDir 'merge-notar') 'out'
    $savedPath = $env:PATH
    $psDir = Split-Path -Parent (Get-Command powershell.exe).Source
    $blank = New-TestTempDir 'merge-nopath'
    try {
        $env:PATH = $blank + ';' + $psDir
        $r = Invoke-MergeHealth @('-OobDir', $oob.Phase, '-Out', $out)
    } finally {
        $env:PATH = $savedPath
    }

    Assert-Equal 0 $r.ExitCode 'tar.exe 缺失时内部包退化为 zip，不改变退出码'
    Assert-NotContains $r.Output 'Exception' '降级路径不得崩栈'
    $bad = @(Get-ChildItem -LiteralPath $out -File -Force | Where-Object { $_.Name -like '*.tar.zip' })
    Assert-Equal 0 $bad.Count 'tar.exe 缺失时不得产出 *.tar.zip 这种畸形名字'
    $zips = @(Get-ChildItem -LiteralPath $out -Filter '*.zip' -File)
    Assert-Equal 2 $zips.Count '内部包（zip 替代）与对外包都应产出 zip'
    $summary = Read-TextUtf8 (Join-Path $out 'summary.txt')
    Assert-Contains $summary '实际打包格式' 'summary 必须追加实际打包格式（与 bash _report_note_pack_format 一致）'
    Assert-Contains $summary 'zip' '实际打包格式必须写明 zip'
}

Test-Case 'merge_external_pack_has_next_steps' {
    # M3：对外包必须带 NEXT-STEPS.txt（与 lib/report.sh 一致）
    $run = New-MergeRunCopy 'next'
    $next = "================ 还需补采（带外） ================`n  请在一台 Windows 上执行 Collect-Bmc.ps1`n"
    Set-TextUtf8NoBom (Join-Path $run 'NEXT-STEPS.txt') $next
    $out = Join-Path (New-TestTempDir 'merge-next') 'out'
    $null = Invoke-MergeHealth @('-RunDir', $run, '-Out', $out)

    $zip = @(Get-ChildItem -LiteralPath $out -Filter 'server-health-summary-*.zip' -File)[0].FullName
    $x = Expand-MergeZip $zip 'next'
    Assert-FileExists (Join-Path $x 'NEXT-STEPS.txt') '对外包必须带 NEXT-STEPS.txt'
    Assert-Contains (Read-TextUtf8 (Join-Path $x 'NEXT-STEPS.txt')) '还需补采（带外）' 'NEXT-STEPS 内容必须保留'
}

Test-Case 'merge_env_os_prefers_pretty_name' {
    # M4：env.os 优先 os.pretty_name（与 bash _report_os_text 一致）
    $run = New-MergeRunCopy 'pretty'
    Remove-Item -LiteralPath (Join-Path $run 'health.json') -Force
    $envPath = Join-Path (Join-Path $run 'facts') 'env.tsv'
    $lines = @(Get-FileLines $envPath)
    $lines += ('os.pretty_name' + "`t" + 'Ubuntu 24.04.1 LTS（Noble Numbat）' + "`t" + 'in-band' + "`t" + 'raw/os-release.txt:1')
    Set-TextUtf8NoBom $envPath (($lines -join "`n") + "`n")
    $out = Join-Path (New-TestTempDir 'merge-pretty') 'out'
    $null = Invoke-MergeHealth @('-RunDir', $run, '-Out', $out)

    $j = ConvertFrom-MergeJson (Join-Path $out 'health.json')
    Assert-True ($null -ne $j) 'health.json 必须合法'
    if ($null -ne $j) { Assert-Equal 'Ubuntu 24.04.1 LTS（Noble Numbat）' $j.env.os 'env.os 必须优先 os.pretty_name' }
}

Test-Case 'merge_phase_inferred_from_dir' {
    # M5：缺 health.json 时 phase 从目录名推断（phase-post → post），不得恒写 pre
    $root = New-TestTempDir 'merge-phase'
    $post = Join-Path $root 'phase-post'
    Copy-Item -LiteralPath $script:MergeRunFixture -Destination $post -Recurse -Force
    Remove-Item -LiteralPath (Join-Path $post 'health.json') -Force
    $out = Join-Path (New-TestTempDir 'merge-phaseout') 'out'
    $null = Invoke-MergeHealth @('-RunDir', $post, '-Out', $out)

    $j = ConvertFrom-MergeJson (Join-Path $out 'health.json')
    Assert-True ($null -ne $j) 'health.json 必须合法'
    if ($null -ne $j) { Assert-Equal 'post' $j.run.phase '缺 health.json 时必须从 phase-post 目录名推断阶段' }
}

Test-Case 'merge_input_not_utf8_warns' {
    # M6：输入 TSV 不是 UTF-8（GBK）→ 必须 [注意] 告警，不静默乱码
    $run = New-MergeRunCopy 'gbk'
    $gbk = [System.Text.Encoding]::GetEncoding(936)
    $row = @('GBK-001', 'PASS', 'P1', '中文标题', '实际值', '期望：正常', 'raw/lscpu.txt:1', '无', '无需处理', 'docs/runbook/CPU-001.md', 'in-band') -join "`t"
    [IO.File]::WriteAllText((Join-Path $run 'findings.tsv'), ($row + "`n"), $gbk)
    $out = Join-Path (New-TestTempDir 'merge-gbk') 'out'
    $r = Invoke-MergeHealth @('-RunDir', $run, '-Out', $out)

    Assert-Equal 0 $r.ExitCode '非 UTF-8 只告警不中断'
    Assert-Contains $r.Output '注意' '必须是 [注意] 级告警（不静默乱码）'
    Assert-Contains $r.Output 'UTF-8' '告警必须点名编码不是 UTF-8'
    $j = ConvertFrom-MergeJson (Join-Path $out 'health.json')
    Assert-True ($null -ne $j) 'health.json 仍须是合法 JSON'
    if ($null -ne $j) { Assert-Equal 1 @($j.findings).Count '状态列是 ASCII，该行仍可计入' }
}

Test-Case 'merge_same_source_duplicate_id_kept' {
    # M8：同一来源内同 id 不合并（bash 是 2 行 = 2 项），只有跨来源才合并
    $run = New-MergeRunCopy 'dupe'
    $r1 = @('DUP-001', 'PASS', 'P1', '同一来源重复 id（第一行）', '正常', '期望：正常', 'raw/lscpu.txt:1', '无', '无需处理', 'docs/runbook/CPU-001.md', 'in-band') -join "`t"
    $r2 = @('DUP-001', 'WARN', 'P1', '同一来源重复 id（第二行）', '异常', '期望：正常', 'raw/lscpu.txt:2', '需跟进', '复查', 'docs/runbook/CPU-001.md', 'in-band') -join "`t"
    Set-TextUtf8NoBom (Join-Path $run 'findings.tsv') ($r1 + "`n" + $r2 + "`n")
    $out = Join-Path (New-TestTempDir 'merge-dupe') 'out'
    $null = Invoke-MergeHealth @('-RunDir', $run, '-Out', $out)

    $j = ConvertFrom-MergeJson (Join-Path $out 'health.json')
    Assert-True ($null -ne $j) 'health.json 必须合法'
    if ($null -eq $j) { return }
    Assert-Equal 2 @($j.findings).Count '同一来源内同 id 必须原样保留 2 条'
    Assert-Equal 1 $j.summary.PASS 'PASS 计 1'
    Assert-Equal 1 $j.summary.WARN 'WARN 计 1'
    Assert-NotContains (Read-TextUtf8 (Join-Path $out 'summary.txt')) '合并冲突' '同一来源不算合并冲突'
}

Test-Case 'merge_redaction_marker_and_words' {
    # M9：脱敏标记文案与 bash 统一；敏感词表补齐 passwd / psk
    $run = New-MergeRunCopy 'redact'
    $row = @('SEC-001', 'WARN', 'P2', '脱敏口径', 'login passwd=Abc12345', '期望：不落盘', 'raw/lscpu.txt:1', 'wifi psk 87654321', '无需处理', 'docs/runbook/SYS-002.md', 'in-band') -join "`t"
    Set-TextUtf8NoBom (Join-Path $run 'findings.tsv') ($row + "`n")
    $out = Join-Path (New-TestTempDir 'merge-redact') 'out'
    $null = Invoke-MergeHealth @('-RunDir', $run, '-Out', $out)

    $jsonText = Read-TextUtf8 (Join-Path $out 'health.json')
    Assert-Contains $jsonText '（已脱敏：本字段命中敏感词）' '脱敏标记文案必须与 bash 统一'
    Assert-NotContains $jsonText 'Abc12345' 'actual 命中 passwd 必须整体脱敏'
    Assert-NotContains $jsonText '87654321' 'impact 命中 psk 必须整体脱敏'
    Assert-NotContains (Read-TextUtf8 (Join-Path $out 'summary.txt')) 'Abc12345' 'summary 不得泄口令'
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
    foreach ($p in @('-RunDir', '-OobDir', '-Out', '-Mode', '-AllowMachineMismatch')) {
        Assert-Contains $text $p ('必须提供参数 ' + $p)
    }
    Assert-False ($text -match '-BaselineDir') 'diff 只在 Linux 侧做：本工具不得再有 -BaselineDir（越界即返工）'
}
