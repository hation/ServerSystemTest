# server-health 合并与对外报告（Windows 侧，PowerShell 5.1，只读；只做拼接/计数/渲染/打包）
#
# 设计：docs/superpowers/specs/2026-12-25-server-health-v2-design.md §4.3 / §7.3 / §8.2 / §8.4
# 计划：docs/superpowers/plans/2026-12-25-server-health-v2.md Task 12
#
# 用法：
#   # 只合并带内（Linux 侧运行目录）
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\Merge-Health.ps1 -RunDir D:\run\server-health-xxx
#   # 带内 + 带外（带外由 Collect-Bmc.ps1 产出）
#   powershell ... -File .\Merge-Health.ps1 -RunDir D:\run\xxx -OobDir D:\oob -Out 'C:\My Out Dir'
#   # 只带外（WinPE / 无 OS 场景）
#   powershell ... -File .\Merge-Health.ps1 -OobDir D:\oob
#   # 两端机器身份不一致、但确认是同一台（换了标识口径）时显式放行
#   powershell ... -File .\Merge-Health.ps1 -RunDir D:\run\xxx -OobDir D:\oob -AllowMachineMismatch
#
# 输入（全部只读，绝不重新判定任何规则结论）：
#   -RunDir <dir>  Linux 侧运行目录。判定唯一来源是其中 findings.tsv（11 列 Tab）：
#                   <run>/phase-post/findings.tsv > <run>/phase-pre/findings.tsv > <run>/findings.tsv
#                   env：facts/env.tsv（5 列）与 health.json（run/env/assets/metrics 元信息）
#   -OobDir <dir>  带外目录：<dir>/phase-oob 或 <dir> 本身，须含 findings.tsv（11 列，Task 11 产出）
#                   可选 facts/bmc.tsv（读 bmc.available 判断带外是否可用）与 env.tsv（补 model/serial/bmc.version）
#   -Out <dir>     产物目录（默认沿用 -RunDir；只给 -OobDir 时默认取 phase-oob 的上一级）
#   -Mode          both（默认，两档都出）| internal（只出内部全量 tar.gz）| external（只出对外精简 zip）
#   -AllowMachineMismatch  显式放行"两端机器身份不一致"（默认拒绝合并，见职责边界）
#
# 产物（-Out）：
#   summary.txt / health.json / report.html / manifest.sha256
#   server-health-<id>-<ts>.tar.gz         内部全量包（summary/health.json/report.html + 带内 raw/facts + 带外 phase-oob 全量）
#   server-health-summary-<id>-<ts>.zip    对外精简包（summary/health.json/report.html/NEXT-STEPS + evidence/ 只含 FAIL/WARN 引用文件，逐行脱敏）
#   diff.txt                              **仅当**输入目录里已有 Linux 侧生成的 diff.txt 时原样复制（本工具不做基线对比）
#
# 职责边界（越界即返工）：
#   - 只做拼接、重新计数（五态）、渲染、打包；不改写上游 status、不重算规则。
#   - 带外 findings 原样并入，source 保持 redfish|oob-ipmi。
#   - 跨来源同 id：按"更严重者胜"（FAIL>WARN>PASS>INFO>SKIP）保留一条，severity 取更严重者，
#     evidence 合并两侧、actual 拼接两侧并标注来源，title 标注两端来源，summary 的「合并冲突」段显式列出。
#     **同一来源内同 id 不合并**（按行计数，与 lib/report.sh 口径一致）。
#   - 只有带外时 run.mode=bmc-only，summary/HTML 明确写"未做带内采集"，绝不假装带内 PASS。
#   - 全部判定项被跳过（PASS/WARN/FAIL 都为 0 且 SKIP>0）→ 总判定「不可用」+ 提示以 root 重跑，
#     绝不写成 PASS／无异常（与 lib/report.sh 的 _report_verdict_note 同口径）。
#   - findings.tsv 存在但 0 行有效判定（total=0）→ 与"全 SKIP"同档：总判定「不可用」+ 中文原因，
#     并**不产两档交付包**（与 bash 侧 report_pack「判定结果缺失不产包」同口径），退出码 2，绝不假绿。
#   - 两端机器身份（env.tsv 的 machine_id / serial）都有值且完全不重叠 → 中文报错 + 退出码 2，
#     绝不静默合并两台机器的数据（设计 §8.2 红线）；确认同一台时用 -AllowMachineMismatch 显式放行并在 summary 顶部标注。
#   - 任一侧 id_quality=placeholder（BMC 可达但 FRU/DMI 取不到 SN 的正常产物）时，该侧身份值**不计入**比对集合，
#     改为在 summary 顶部写 [注意] 说明已跳过一致性校验；只有两侧都是真实值且不重叠才拒绝合并。
#   - findings.tsv 的行级容错与 lib/report.sh 同口径：列数不足 / 状态非法的行**丢弃 + [注意] 告警 + 继续**；
#     超列（>11）以第 2 列（状态）为锚点重排，多余列并入 actual（若 evidence 整格都是路径则并入 evidence），
#     定位失败则丢弃并告警。缺 findings.tsv 一律中文原因 + 退出码 2。
#   - 计数口径与 lib/report.sh 一致；health.json 与 tests/fixtures/baseline/pre.json 逐字段同构
#     （字段名、嵌套、数字不加引号）。
#   - 基线 diff 只在 Linux 侧做（设计 §7.4）：本脚本**不参与 diff**，只在输入目录里已有 diff.txt 时原样复制。
#   - 退出码：0 无 FAIL；1 存在 FAIL；2 参数或运行错误（含跨机身份不一致）。
#   - 运行时零依赖：只用 ConvertFrom-Json / Compress-Archive / Expand-Archive / tar.exe（Win10+ 自带）；
#     不联网、不读真实配置、不调用 bash、不用 PowerShell 7 专有语法。
#   - 凭据红线：summary / health.json / report.html 与对外包证据都不含疑似口令行
#     （password|passwd|token|secret|authorization|private key|psk 整行剔除，等同 lib/common.sh 的 sanitize_text）。

[CmdletBinding()]
param(
    # Linux 侧运行目录（含 findings.tsv）
    [string]$RunDir = '',

    # 带外目录（<dir>/phase-oob 或 <dir> 本身，含 findings.tsv）
    [string]$OobDir = '',

    # 输出目录（默认沿用 -RunDir）
    [string]$Out = '',

    # 打包档位：both（两档）/ internal（只内部全量）/ external（只对外精简）
    [ValidateSet('both', 'internal', 'external')]
    [string]$Mode = 'both',

    # 显式放行"两端机器身份不一致"（默认拒绝合并；设计 §8.2 红线）
    [switch]$AllowMachineMismatch
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }

$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$script:PkgRoot = Split-Path -Parent (Split-Path -Parent $PSCommandPath)
$script:TemplatePath = Join-Path (Join-Path $script:PkgRoot 'share') 'report.tpl'
$script:VersionFile = Join-Path $script:PkgRoot 'VERSION'
$script:SensitivePattern = '(?i)password|passwd|token|secret|authorization|private[ _-]?key|psk'
$script:RawLimitMb = 200

# 运行时状态
$script:PhaseDir = ''
$script:OobPhaseDir = ''
$script:OutDir = ''
$script:HasInBand = $false
$script:HasOob = $false
$script:InBandCount = 0
$script:OobCount = 0
$script:Merged = New-Object System.Collections.Generic.List[object]
$script:Conflicts = New-Object System.Collections.Generic.List[string]
$script:Collectors = New-Object System.Collections.Generic.List[object]
$script:RunInfo = [ordered]@{}
$script:EnvInfo = [ordered]@{}
$script:Assets = [ordered]@{}
$script:Metrics = [ordered]@{}
$script:Version = 'unknown'
$script:DiffCopied = $false
$script:MismatchIgnored = $false
$script:MismatchDetail = ''
$script:IdentityPlaceholder = ''

# ---------------------------------------------------------------------------
# 基础工具
# ---------------------------------------------------------------------------

function Write-Info {
    param([string]$Message)
    Write-Host ('[信息] ' + $Message)
}

function Write-Warn2 {
    param([string]$Message)
    Write-Host ('[注意] ' + $Message)
}

function Read-Text {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
    return [IO.File]::ReadAllText($Path, $script:Utf8NoBom)
}

function Save-Text {
    param([string]$Path, [string]$Text)
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
    [IO.File]::WriteAllText($Path, $Text, $script:Utf8NoBom)
}

# Read-Lines <路径> → 行数组（去 CR；空文件返回空数组）
function Read-Lines {
    param([string]$Path)
    $text = Read-Text $Path
    if ($text -eq '') { return @() }
    return @($text -split "`n" | ForEach-Object { $_.TrimEnd("`r") })
}

# Get-Prop <对象> <属性名>：缺失一律 $null，不抛
function Get-Prop {
    param($Object, [string]$Name)
    if ($null -eq $Object) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

# Get-PropText <对象> <属性名> → 去空白字符串；没有返回 ''
function Get-PropText {
    param($Object, [string]$Name)
    $v = Get-Prop $Object $Name
    if ($null -eq $v) { return '' }
    if ($v -is [string]) { return $v.Trim() }
    return ([string]$v).Trim()
}

# Get-MapValue <哈希> <键> → 字符串；没有返回 ''
function Get-MapValue {
    param($Map, [string]$Key)
    if ($null -eq $Map) { return '' }
    if ($Map.ContainsKey($Key)) { return ([string]$Map[$Key]) }
    return ''
}

# Get-FirstNonEmpty <候选值数组> → 第一个非空值
function Get-FirstNonEmpty {
    param([string[]]$Values)
    foreach ($v in $Values) {
        if (-not [string]::IsNullOrWhiteSpace($v)) { return $v }
    }
    return ''
}

# ConvertTo-JsonString <文本> → 带引号的 JSON 字符串（转义 \ " 控制符）
function ConvertTo-JsonString {
    param([string]$Text)
    if ($null -eq $Text) { return '""' }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('"')
    foreach ($ch in $Text.ToCharArray()) {
        $c = [string]$ch
        if ($c -ceq '"') { [void]$sb.Append('\"') }
        elseif ($c -ceq '\') { [void]$sb.Append('\\') }
        elseif ($c -ceq "`b") { [void]$sb.Append('\b') }
        elseif ($c -ceq "`f") { [void]$sb.Append('\f') }
        elseif ($c -ceq "`n") { [void]$sb.Append('\n') }
        elseif ($c -ceq "`r") { [void]$sb.Append('\r') }
        elseif ($c -ceq "`t") { [void]$sb.Append('\t') }
        else {
            $code = [int]$ch
            if ($code -lt 32) { [void]$sb.Append(('\u{0:x4}' -f $code)) }
            else { [void]$sb.Append($ch) }
        }
    }
    [void]$sb.Append('"')
    return $sb.ToString()
}

# Format-JsonValue <值> → 数字原样（不加引号），其余走 JSON 字符串（与 lib/report.sh 的 _report_jnum 同口径）
function Format-JsonValue {
    param($Value)
    if ($null -eq $Value) { return '""' }
    if ($Value -is [bool]) {
        if ($Value) { return 'true' }
        return 'false'
    }
    if (($Value -is [int]) -or ($Value -is [long]) -or ($Value -is [double]) -or
        ($Value -is [decimal]) -or ($Value -is [single]) -or ($Value -is [int16]) -or ($Value -is [byte])) {
        return ([string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0}', $Value))
    }
    $s = [string]$Value
    if ($s -match '^-?(0|[1-9][0-9]*)(\.[0-9]+)?$') { return $s }
    return (ConvertTo-JsonString $s)
}

# Get-StatusRank：FAIL 0 → SKIP 4（越小越严重；未知排最后）
function Get-StatusRank {
    param([string]$Status)
    if ($Status -ceq 'FAIL') { return 0 }
    if ($Status -ceq 'WARN') { return 1 }
    if ($Status -ceq 'PASS') { return 2 }
    if ($Status -ceq 'INFO') { return 3 }
    if ($Status -ceq 'SKIP') { return 4 }
    return 5
}

# Get-SeverityRank：P0 0 → P3 3
function Get-SeverityRank {
    param([string]$Severity)
    if ($Severity -ceq 'P0') { return 0 }
    if ($Severity -ceq 'P1') { return 1 }
    if ($Severity -ceq 'P2') { return 2 }
    if ($Severity -ceq 'P3') { return 3 }
    return 4
}

# Protect-Text <文本>：命中敏感词就把整个字段替换成脱敏标记（宁可丢证据，不可泄口令）
#   标记文案与 lib/report.sh 的 redact() 一致
function Protect-Text {
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return $Text }
    if ($Text -match $script:SensitivePattern) {
        return '（已脱敏：本字段命中敏感词）'
    }
    return $Text
}

# Get-SafeName <文本>：只留 [A-Za-z0-9._-]（SN / 主机名可能带空格与斜杠）
function Get-SafeName {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return 'unknown' }
    $s = $Text.Trim() -replace '[^A-Za-z0-9._-]', '_'
    if ($s -eq '' -or $s -eq '.' -or $s -eq '..') { return 'unknown' }
    return $s
}

# ---------------------------------------------------------------------------
# findings.tsv（11 列）读取与校验
# ---------------------------------------------------------------------------

# Test-StatusCell <文本> → 是否是五态之一
function Test-StatusCell {
    param([string]$Text)
    if ($Text -ceq 'PASS' -or $Text -ceq 'WARN' -or $Text -ceq 'FAIL' -or $Text -ceq 'INFO' -or $Text -ceq 'SKIP') { return $true }
    return $false
}

# Test-PathLikeCell <单元格> → 是否整格都是证据路径（`路径` 或 `路径:行号`，逗号/分号分隔）
function Test-PathLikeCell {
    param([string]$Cell)
    if ([string]::IsNullOrWhiteSpace($Cell)) { return $false }
    foreach ($tok in ($Cell -split '[,;]')) {
        $t = $tok.Trim()
        if ($t -eq '') { return $false }
        if (-not ($t -match '^[^ ]+:[0-9][0-9-]*$' -or $t -match '^[^ ]+/')) { return $false }
    }
    return $true
}

# Get-MappedCell <列数组> <状态列下标 0 基> <多余列数> <逻辑列号 1..11> <归并列号> → 该逻辑列的取值
#   多余列（>11）归并到 MergeField（5=actual 用空格，7=evidence 用逗号），与 lib/report.sh 的 mappos/mapval 同口径
function Get-MappedCell {
    param([string[]]$Cols, [int]$Anchor, [int]$Surplus, [int]$Field, [int]$MergeField)
    $pos = $Anchor + ($Field - 2)
    if ($Field -gt $MergeField) { $pos = $pos + $Surplus }
    if ($Field -ne $MergeField -or $Surplus -le 0) { return $Cols[$pos] }
    $sep = ' '
    if ($MergeField -eq 7) { $sep = ',' }
    $s = $Cols[$pos]
    for ($j = 1; $j -le $Surplus; $j++) { $s = $s + $sep + $Cols[$pos + $j] }
    return $s
}

# Test-Utf8File <路径> → 是否是合法 UTF-8（严格解码；空文件按合法处理）
function Test-Utf8File {
    param([string]$Path)
    try { $bytes = [IO.File]::ReadAllBytes($Path) } catch { return $true }
    if ($bytes.Length -eq 0) { return $true }
    $strict = New-Object System.Text.UTF8Encoding($false, $true)
    try { $null = $strict.GetString($bytes); return $true } catch { return $false }
}

# Read-FindingsTsv <路径> <来源标签>：归一成恰好 11 列（缺列不补，不足 11 列直接丢弃该行）
#   行级容错与 lib/report.sh 的 _report_findings_norm 同口径（改需评审）：
#   - 状态必须 ∈ 五态、列数必须 ≥ 11，否则**丢弃该行 + [注意] 告警 + 继续**（绝不带着错位继续统计）。
#   - 超列（>11）以**第 2 列（状态）为锚点**重排：id 里混进的制表符会被并回 id，状态右移 k 列。
#     多余列并入 actual（第 5 列）；若并入 evidence（第 7 列）后整格都像证据路径，则并入 evidence，
#     这样证据路径不会因为错位而丢失。
#   - 非 UTF-8（GBK/ANSI）输入只告警不中断：中文可能乱码，但状态列是 ASCII，行仍可统计。
function Read-FindingsTsv {
    param([string]$Path, [string]$Label)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw ('{0} 缺少 findings.tsv（期望路径：{1}）' -f $Label, $Path)
    }
    if (-not (Test-Utf8File $Path)) {
        Write-Warn2 ('{0} 的 findings.tsv 不是 UTF-8 编码（疑似 GBK/ANSI）：中文可能显示为乱码，请用 UTF-8（无 BOM）重新导出' -f $Label)
    }

    $list = New-Object System.Collections.Generic.List[object]
    $lines = Read-Lines $Path
    $no = 0
    foreach ($line in $lines) {
        $no++
        if ($line.Trim() -eq '') { continue }
        $cols = @($line -split "`t")
        $count = $cols.Count

        # 锚点：第 2 列是状态；id 里混进制表符时状态会右移 k 列（其后至少还要有 9 列）
        $anchor = -1
        for ($k = 0; $k -le $count - 11; $k++) {
            if ((Test-StatusCell $cols[1 + $k]) -and (($count - 2 - $k) -ge 9)) { $anchor = 1 + $k; break }
        }
        if ($anchor -lt 0) {
            if ($count -lt 11) {
                Write-Warn2 ('{0} 的 findings.tsv 丢弃第 {1} 行：列数不足（{2} 列 < 11 列）' -f $Label, $no, $count)
            } else {
                Write-Warn2 ('{0} 的 findings.tsv 丢弃第 {1} 行：状态非法（第 2 列起找不到 PASS/WARN/FAIL/INFO/SKIP）' -f $Label, $no)
            }
            continue
        }

        $surplus = $count - ($anchor + 1) - 9
        $mergeField = 5
        if ($surplus -gt 0) {
            if (Test-PathLikeCell (Get-MappedCell $cols $anchor $surplus 7 7)) { $mergeField = 7 }
            $where = 'actual'
            if ($mergeField -eq 7) { $where = 'evidence' }
            Write-Warn2 ('{0} 的 findings.tsv 第 {1} 行有 {2} 个多余列（共 {3} 列），按第 2 列锚点重排：多余列并入第 {4} 列（{5}）' -f `
                $Label, $no, $surplus, $count, $mergeField, $where)
        }

        $idText = $cols[0]
        for ($i = 1; $i -lt $anchor; $i++) { $idText = $idText + ' ' + $cols[$i] }
        $idText = $idText.Trim()
        if ($idText -eq '') { continue }

        $vals = New-Object System.Collections.Generic.List[string]
        [void]$vals.Add($idText)
        [void]$vals.Add($cols[$anchor].Trim())
        for ($i = 3; $i -le 11; $i++) { [void]$vals.Add((Get-MappedCell $cols $anchor $surplus $i $mergeField).Trim()) }

        [void]$list.Add([pscustomobject]@{
            Id       = $vals[0]
            Status   = $vals[1]
            Severity = $vals[2]
            Title    = Protect-Text $vals[3]
            Actual   = Protect-Text $vals[4]
            Expected = Protect-Text $vals[5]
            Evidence = Protect-Text $vals[6]
            Impact   = Protect-Text $vals[7]
            Hint     = Protect-Text $vals[8]
            Runbook  = Protect-Text $vals[9]
            Source   = $vals[10]
        })
    }
    return $list
}

# ---------------------------------------------------------------------------
# 合并（带内 + 带外；跨来源同 id 严重者胜，来源写进 title）
# ---------------------------------------------------------------------------

# Merge-EvidenceCells <证据单元格数组> → 去重合并后的单元格（占位符不算证据）
function Merge-EvidenceCells {
    param([string[]]$Cells)
    $tokens = New-Object System.Collections.Generic.List[string]
    foreach ($cell in @($Cells)) {
        if ([string]::IsNullOrWhiteSpace($cell)) { continue }
        foreach ($tok in ($cell -split '[,;]')) {
            $t = $tok.Trim()
            if ($t -eq '') { continue }
            if ($t -ceq '—' -or $t -ceq '-' -or $t -ceq '无' -or $t -ceq 'n/a' -or $t -ceq 'N/A') { continue }
            if ($tokens -contains $t) { continue }
            [void]$tokens.Add($t)
        }
    }
    return ($tokens -join ', ')
}

# Merge-ActualCells <带内 actual> <带外 actual> <带外标签> → 拼接两侧摘要（标注来源）
function Merge-ActualCells {
    param([string]$InBand, [string]$Other, [string]$OtherSide)
    $a = $InBand
    $b = $Other
    if ($a -ceq $b) { return $a }
    if ([string]::IsNullOrWhiteSpace($a)) { return ('（' + $OtherSide + '）' + $b) }
    if ([string]::IsNullOrWhiteSpace($b)) { return ('（带内）' + $a) }
    return ('（带内）' + $a + ' ；（' + $OtherSide + '）' + $b)
}

# Merge-IntoFinding <带内 finding> <带外 finding> <带外标签>：把另一侧并入（严重者胜、severity 取更严重、证据合并）
function Merge-IntoFinding {
    param($Target, $Other, [string]$OtherSide = '带外')

    $targetSource = $Target.Source
    if ([string]::IsNullOrWhiteSpace($targetSource)) { $targetSource = 'in-band' }
    $otherSource = $Other.Source
    if ([string]::IsNullOrWhiteSpace($otherSource)) { $otherSource = 'oob' }

    $originText = ('带内 {0}（{1}） / {2} {3}（{4}）' -f $Target.Status, $targetSource, $OtherSide, $Other.Status, $otherSource)

    # 状态取更严重者；更严重的那一侧的判定描述也一起接过来（否则会出现"PASS 的标题 + FAIL 的状态"）
    if ((Get-StatusRank $Other.Status) -lt (Get-StatusRank $Target.Status)) {
        $Target.Status = $Other.Status
        $Target.Title = $Other.Title
        $Target.Expected = $Other.Expected
        $Target.Impact = $Other.Impact
        $Target.Hint = $Other.Hint
        $Target.Runbook = $Other.Runbook
        $Target.Source = $Other.Source
    }
    if ((Get-SeverityRank $Other.Severity) -lt (Get-SeverityRank $Target.Severity)) {
        $Target.Severity = $Other.Severity
    }
    $Target.Evidence = Merge-EvidenceCells @($Target.Evidence, $Other.Evidence)
    $Target.Actual = Merge-ActualCells $Target.Actual $Other.Actual $OtherSide
    $Target.Title = $Target.Title + ('（合并来源：{0}；按最严重者保留）' -f $originText)
    [void]$script:Conflicts.Add(('{0}：{1} → 保留 {2}' -f $Target.Id, $originText, $Target.Status))
}

# Merge-Findings <带内 findings> <带外 findings>：跨来源同 id 合并
#   **同一来源内同 id 不合并**（原样保留、按行计数，与 lib/report.sh 的逐行口径一致）
function Merge-Findings {
    param($InBand, $Oob)

    $merged = New-Object System.Collections.Generic.List[object]
    $index = @{}
    foreach ($f in @($InBand)) {
        if ($null -eq $f) { continue }
        [void]$merged.Add($f)
        if (-not $index.ContainsKey($f.Id)) { $index[$f.Id] = New-Object System.Collections.Generic.List[object] }
        [void]$index[$f.Id].Add($f)
    }
    foreach ($g in @($Oob)) {
        if ($null -eq $g) { continue }
        $group = $null
        if ($index.ContainsKey($g.Id)) { $group = [System.Collections.Generic.List[object]]$index[$g.Id] }
        if ($null -ne $group -and $group.Count -gt 0) {
            Merge-IntoFinding -Target $group[0] -Other $g -OtherSide '带外'
            [void]$group.Add($g)
            continue
        }
        [void]$merged.Add($g)
        if (-not $index.ContainsKey($g.Id)) { $index[$g.Id] = New-Object System.Collections.Generic.List[object] }
        [void]$index[$g.Id].Add($g)
    }
    return $merged
}

# Get-StatusFindings <状态> → 合并后该状态的条数
function Get-StatusCount {
    param([string]$Status)
    $n = 0
    foreach ($f in $script:Merged) {
        if ($f.Status -ceq $Status) { $n++ }
    }
    return $n
}

# Get-SortedFindings → 按状态/级别/id 稳定排序（展示用；health.json 保持文件原顺序）
function Get-SortedFindings {
    return @($script:Merged | Sort-Object -Property `
        @{ Expression = { Get-StatusRank $_.Status } }, `
        @{ Expression = { Get-SeverityRank $_.Severity } }, `
        @{ Expression = { $_.Id } })
}

# Get-VerdictNote → 结论不可用的原因（空串 = 结论有效）
#   0 行判定（findings.tsv 存在但没有有效行）/ 全部判定项被跳过（PASS/WARN/FAIL 都为 0 且 SKIP>0）
#   时结论不可用：这两种现场都不能写成 PASS／无异常（与 lib/report.sh 的 _report_verdict_note 同口径）
function Get-VerdictNote {
    $nPass = Get-StatusCount 'PASS'
    $nWarn = Get-StatusCount 'WARN'
    $nFail = Get-StatusCount 'FAIL'
    $nSkip = Get-StatusCount 'SKIP'
    if ($script:Merged.Count -eq 0) {
        return '本档判定结果为空（findings.tsv 存在但没有任何有效判定行），结论不可用，请检查上游采集与规则是否执行，并重新跑一次巡检。'
    }
    if ($nPass -eq 0 -and $nWarn -eq 0 -and $nFail -eq 0 -and $nSkip -gt 0) {
        return '本档全部判定项被跳过（缺数据源/权限），结论不可用，请以 root 重跑。'
    }
    return ''
}

# Get-SkipNote → SKIP>0 时的补充说明「其中 N 项因缺数据源未判定」；SKIP=0 时是空串
#   口径与 lib/report.sh 的 _report_skip_note 一致：结论只覆盖"已判定项"，
#   SKIP>0 时不允许把整机写成"无异常"。
function Get-SkipNote {
    $nSkip = Get-StatusCount 'SKIP'
    if ($nSkip -le 0) { return '' }
    return ('其中 {0} 项因缺数据源未判定' -f $nSkip)
}

# Get-Verdict → 总判定（不可用 > FAIL > WARN > PASS）
function Get-Verdict {
    if ((Get-VerdictNote) -ne '') { return '不可用' }
    if ((Get-StatusCount 'FAIL') -gt 0) { return 'FAIL' }
    if ((Get-StatusCount 'WARN') -gt 0) { return 'WARN' }
    return 'PASS'
}

# Get-EvidencePairs <evidence 单元格> → {File, Lines} 列表（占位符不算证据）
function Get-EvidencePairs {
    param([string]$Cell)
    $pairs = New-Object System.Collections.Generic.List[object]
    if ([string]::IsNullOrWhiteSpace($Cell)) { return $pairs }
    foreach ($tok in ($Cell -split '[,;]')) {
        $t = $tok.Trim()
        if ($t -eq '') { continue }
        if ($t -ceq '—' -or $t -ceq '-' -or $t -ceq '无' -or $t -ceq 'n/a' -or $t -ceq 'N/A') { continue }
        $file = $t
        $linesPart = ''
        $idx = $t.LastIndexOf(':')
        if ($idx -gt 0) {
            $tail = $t.Substring($idx + 1)
            if ($tail -match '^[0-9][-0-9,]*$') {
                $file = $t.Substring(0, $idx)
                $linesPart = $tail
            }
        }
        if ($file -eq '') { continue }
        [void]$pairs.Add([pscustomobject]@{ File = $file; Lines = $linesPart })
    }
    return $pairs
}

# Strip-Expected <文本>：去掉规则层带来的「期望：」前缀（表头已写明）
function Strip-Expected {
    param([string]$Text)
    if ($null -eq $Text) { return '' }
    $s = $Text
    if ($s.StartsWith('期望：')) { $s = $s.Substring(3) }
    elseif ($s.StartsWith('期望:')) { $s = $s.Substring(3) }
    return $s
}

# Or-Default <值> <占位>：空值统一显示占位
function Or-Default {
    param([string]$Value, [string]$Fallback = '未知')
    if (-not [string]::IsNullOrWhiteSpace($Value)) { return $Value }
    return $Fallback
}

# ---------------------------------------------------------------------------
# 元信息（run / env / assets / metrics，全部只读上游）
# ---------------------------------------------------------------------------

# Format-PathOrNone <路径>：空路径显示成 <无>（日志用）
function Format-PathOrNone {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return '<无>' }
    return $Path
}

# Read-EnvTsv <路径> → 哈希表（首列 key，次列 value；同 key 只取第一行）
function Read-EnvTsv {
    param([string]$Path)
    $map = @{}
    foreach ($line in (Read-Lines $Path)) {
        if ($line.Trim() -eq '') { continue }
        $cols = @($line -split "`t")
        if ($cols.Count -lt 2) { continue }
        $k = $cols[0].Trim()
        if ($k -eq '') { continue }
        if (-not $map.ContainsKey($k)) { $map[$k] = $cols[1].Trim() }
    }
    return $map
}

# Find-EnvTsv <phase 目录> → 存在的 env.tsv 路径；都没有返回 ''
function Find-EnvTsv {
    param([string]$Dir)
    foreach ($rel in @('facts\env.tsv', 'env.tsv')) {
        $p = Join-Path $Dir $rel
        if (Test-Path -LiteralPath $p -PathType Leaf) { return $p }
    }
    return ''
}

# Find-InBandHealth <phase 目录> → health.json 解析对象；没有返回 $null
function Find-InBandHealth {
    param([string]$Dir)
    $p = Join-Path $Dir 'health.json'
    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { return $null }
    $text = Read-Text $p
    if ($text.Trim() -eq '') { return $null }
    try { return ($text | ConvertFrom-Json) } catch {
        Write-Warn2 ('带内 health.json 解析失败，env/assets/metrics 退化为从 facts/env.tsv 取值：' + $_.Exception.Message)
        return $null
    }
}

# Get-OobAvailability <phase-oob 目录> → @{ Status; Reason }（只读 bmc.available，不重判）
function Get-OobAvailability {
    param([string]$Dir)
    $facts = Join-Path (Join-Path $Dir 'facts') 'bmc.tsv'
    $line = ''
    foreach ($l in (Read-Lines $facts)) {
        $cols = @($l -split "`t")
        if ($cols.Count -ge 2 -and $cols[0].Trim() -ceq 'bmc.available') { $line = $cols[1].Trim(); break }
    }
    if ($line -ceq 'yes') { return [pscustomobject]@{ Status = 'ok'; Reason = '' } }
    if ($line -ceq 'no') {
        return [pscustomobject]@{ Status = 'skipped'; Reason = '带外采集不可用（BMC 不可达或不可用），带外判定全部 SKIP' }
    }
    return [pscustomobject]@{ Status = 'partial'; Reason = '未记录 bmc.available 事实（带外可用性未知）' }
}

# Get-PhaseFromDir <目录> → pre / post（按 phase-pre / phase-post 目录名推断；不是 phase-* 返回 ''）
function Get-PhaseFromDir {
    param([string]$Dir)
    if ([string]::IsNullOrWhiteSpace($Dir)) { return '' }
    $leaf = Split-Path -Leaf $Dir
    if ($leaf -ceq 'phase-pre') { return 'pre' }
    if ($leaf -ceq 'phase-post') { return 'post' }
    return ''
}

# Get-IdentityValues <env 哈希> → 该侧可用于识别机器的值（machine_id / serial；空与占位不算）
function Get-IdentityValues {
    param($Map)
    $vals = New-Object System.Collections.Generic.List[string]
    if ($null -eq $Map) { return $vals }
    foreach ($key in @('machine_id', 'serial')) {
        $v = Get-MapValue $Map $key
        if ([string]::IsNullOrWhiteSpace($v)) { continue }
        if ($v -ceq 'unknown' -or $v -ceq 'placeholder') { continue }
        if ($vals -contains $v) { continue }
        [void]$vals.Add($v)
    }
    return $vals
}

# Test-PlaceholderIdentity <env 哈希> → 该侧身份是否为占位值（id_quality=placeholder）
#   现场常见：BMC 可达但 FRU 取不到 SN，带外 machine_id 只能退化成管理口 IP；DMI 取不到 SN 时带内同理。
#   这种占位身份不是"另一台机器"的证据，否则会误拒合法合并。
function Test-PlaceholderIdentity {
    param($Map)
    if ($null -eq $Map) { return $false }
    $q = Get-MapValue $Map 'id_quality'
    if ([string]::IsNullOrWhiteSpace($q)) { return $false }
    return ($q.Trim() -eq 'placeholder')
}

# Test-MachineMismatch <带内 env> <带外 env> → ''（同一台/无法判定/占位身份）或中文说明
#   两侧身份值**完全不重叠**才判定为"两台机器"：同一台机器的 machine_id 与 serial 口径可能不同，
#   只要有一个值对得上就按同一台处理（不误报），并在需要时由 -AllowMachineMismatch 显式放行。
#   任一侧 id_quality=placeholder 时该侧身份值不计入比对集合（占位值不是"另一台机器"的证据）。
function Test-MachineMismatch {
    param($InBandEnv, $OobEnv)
    if ((Test-PlaceholderIdentity $InBandEnv) -or (Test-PlaceholderIdentity $OobEnv)) { return '' }
    $a = Get-IdentityValues $InBandEnv
    $b = Get-IdentityValues $OobEnv
    if (@($a).Count -eq 0 -or @($b).Count -eq 0) { return '' }
    foreach ($v in @($a)) {
        if (@($b) -contains $v) { return '' }
    }
    return ('带内身份 {0} 与带外身份 {1} 完全不同' -f (@($a) -join '/'), (@($b) -join '/'))
}

# Set-RunMeta <带内 health.json>：run 段（machine_id / id_quality / hostname / phase / mode / started_at / duration_s）
function Set-RunMeta {
    param($Health, $InBandEnv, $OobEnv)

    $machineId = ''
    $idQuality = ''
    $hostname = ''
    $phase = ''
    $mode = ''
    $started = ''
    $duration = 0

    if ($null -ne $Health) {
        $run = Get-Prop $Health 'run'
        $machineId = Get-PropText $run 'machine_id'
        $idQuality = Get-PropText $run 'id_quality'
        $hostname = Get-PropText $run 'hostname'
        $phase = Get-PropText $run 'phase'
        $mode = Get-PropText $run 'mode'
        $started = Get-PropText $run 'started_at'
        $durValue = Get-Prop $run 'duration_s'
        if ($null -ne $durValue) {
            $parsed = 0
            if ([int]::TryParse(([string]$durValue), [ref]$parsed)) { $duration = $parsed }
        }
        foreach ($c in @(Get-Prop $run 'collectors')) {
            if ($null -eq $c) { continue }
            [void]$script:Collectors.Add([pscustomobject]@{
                Name = Get-PropText $c 'name'; Status = Get-PropText $c 'status'; Reason = Get-PropText $c 'reason'
            })
        }
    }

    $machineId = Get-FirstNonEmpty @($machineId, (Get-MapValue $InBandEnv 'machine_id'), (Get-MapValue $OobEnv 'machine_id'))
    if ($machineId -eq '') { $machineId = 'unknown' }
    $idQuality = Get-FirstNonEmpty @($idQuality, (Get-MapValue $InBandEnv 'id_quality'), (Get-MapValue $OobEnv 'id_quality'))
    if ($idQuality -eq '') { $idQuality = 'placeholder' }
    $hostname = Get-FirstNonEmpty @($hostname, (Get-MapValue $InBandEnv 'hostname'))
    $phase = Get-FirstNonEmpty @($phase, (Get-PhaseFromDir $script:PhaseDir), (Get-PhaseFromDir $script:OobPhaseDir))
    if ($phase -eq '') { $phase = 'pre' }
    if ($script:HasInBand) {
        if ($mode -eq '') { $mode = 'inband' }
    } else {
        $mode = 'bmc-only'
    }
    if ($started -eq '') { $started = [DateTimeOffset]::Now.ToString('yyyy-MM-ddTHH:mm:sszzz') }

    if (-not $script:HasInBand) {
        $script:Collectors.Insert(0, [pscustomobject]@{
            Name = 'in-band'; Status = 'skipped'; Reason = '未做带内采集（仅带外合并，OS 侧数据缺失不代表硬件故障）'
        })
    }
    if ($script:HasOob) {
        $avail = Get-OobAvailability $script:OobPhaseDir
        [void]$script:Collectors.Add([pscustomobject]@{ Name = 'oob-bmc'; Status = $avail.Status; Reason = $avail.Reason })
    }

    $script:RunInfo = [ordered]@{
        machine_id = $machineId
        id_quality = $idQuality
        hostname = $hostname
        phase = $phase
        mode = $mode
        started_at = $started
        duration_s = $duration
    }
}

# Set-EnvMeta <带内 health.json> <带内 env> <带外 env>：env 段（空值按 带内 health → 带内 env → 带外 env 顺序补）
function Set-EnvMeta {
    param($Health, $InBandEnv, $OobEnv)

    $hEnv = $null
    if ($null -ne $Health) { $hEnv = Get-Prop $Health 'env' }

    # 口径与 lib/report.sh 的 _report_os_text 一致：优先 os.pretty_name，没有才拼 os.id + os.version
    $osTsv = Get-MapValue $InBandEnv 'os.pretty_name'
    $osId = Get-MapValue $InBandEnv 'os.id'
    $osVer = Get-MapValue $InBandEnv 'os.version'
    if ($osTsv -eq '') {
        if ($osId -ne '' -and $osVer -ne '') { $osTsv = $osId + ' ' + $osVer }
        elseif ($osVer -ne '') { $osTsv = $osVer }
        else { $osTsv = $osId }
    }

    $tainted = New-Object System.Collections.Generic.List[string]
    if ($null -ne $hEnv) {
        foreach ($t in @(Get-Prop $hEnv 'tainted')) {
            if ($null -eq $t) { continue }
            $tv = ([string]$t).Trim()
            if ($tv -ne '') { [void]$tainted.Add($tv) }
        }
    }
    if ($tainted.Count -eq 0) {
        $tv = Get-MapValue $InBandEnv 'tainted'
        if ($tv -ne '' -and $tv -ne '0') { [void]$tainted.Add('tainted=' + $tv) }
    }

    $script:EnvInfo = [ordered]@{
        model       = Get-FirstNonEmpty @((Get-PropText $hEnv 'model'), (Get-MapValue $InBandEnv 'model'), (Get-MapValue $OobEnv 'model'))
        serial      = Get-FirstNonEmpty @((Get-PropText $hEnv 'serial'), (Get-MapValue $InBandEnv 'serial'), (Get-MapValue $OobEnv 'serial'))
        bios        = Get-FirstNonEmpty @((Get-PropText $hEnv 'bios'), (Get-MapValue $InBandEnv 'bios.version'))
        bmc         = Get-FirstNonEmpty @((Get-PropText $hEnv 'bmc'), (Get-MapValue $InBandEnv 'bmc.version'), (Get-MapValue $OobEnv 'bmc.version'))
        os          = Get-FirstNonEmpty @((Get-PropText $hEnv 'os'), $osTsv)
        kernel      = Get-FirstNonEmpty @((Get-PropText $hEnv 'kernel'), (Get-MapValue $InBandEnv 'kernel'))
        arch        = Get-FirstNonEmpty @((Get-PropText $hEnv 'arch'), (Get-MapValue $InBandEnv 'arch'))
        secure_boot = Get-FirstNonEmpty @((Get-PropText $hEnv 'secure_boot'), (Get-MapValue $InBandEnv 'secure_boot'))
        tainted     = @($tainted)
    }
}

# Set-AssetsAndMetrics <带内 health.json>：assets / metrics 原样透传（带外不补，避免凭空造数据）
function Set-AssetsAndMetrics {
    param($Health)

    foreach ($group in @('pci', 'netdev', 'disks', 'cpus', 'dimms')) {
        $items = New-Object System.Collections.Generic.List[string]
        if ($null -ne $Health) {
            foreach ($a in @(Get-Prop (Get-Prop $Health 'assets') $group)) {
                if ($null -eq $a) { continue }
                [void]$items.Add(([string]$a).Trim())
            }
        }
        $script:Assets[$group] = @($items)
    }

    foreach ($group in @('temps', 'fans', 'counters', 'smart', 'dmesg')) {
        $obj = $null
        if ($null -ne $Health) { $obj = Get-Prop (Get-Prop $Health 'metrics') $group }
        $script:Metrics[$group] = $obj
    }
}

# Format-MetricsObject <对象> → JSON 对象文本（空/缺失输出 {}）
function Format-MetricsObject {
    param($Object)
    if ($null -eq $Object) { return '{}' }
    $parts = New-Object System.Collections.Generic.List[string]
    foreach ($p in $Object.PSObject.Properties) {
        [void]$parts.Add((ConvertTo-JsonString $p.Name) + ': ' + (Format-JsonValue $p.Value))
    }
    if ($parts.Count -eq 0) { return '{}' }
    return '{' + ($parts -join ', ') + '}'
}

# Format-JsonArray <字符串数组> → ["a", "b"]（空输出 []）
function Format-JsonArray {
    param($Items)
    $parts = New-Object System.Collections.Generic.List[string]
    foreach ($i in @($Items)) {
        if ($null -eq $i) { continue }
        [void]$parts.Add((ConvertTo-JsonString ([string]$i)))
    }
    if ($parts.Count -eq 0) { return '[]' }
    return '[' + ($parts -join ', ') + ']'
}

# ---------------------------------------------------------------------------
# health.json（与 tests/fixtures/baseline/pre.json 逐字段同构）
# ---------------------------------------------------------------------------

function Write-HealthJson {
    param([string]$Path)

    $o = New-Object System.Collections.Generic.List[string]
    [void]$o.Add('{')
    [void]$o.Add('  "schema_version": "1.0",')
    [void]$o.Add('  "tool": {"name": "server-health", "version": ' + (ConvertTo-JsonString $script:Version) + '},')

    [void]$o.Add('  "run": {')
    [void]$o.Add('    "machine_id": ' + (ConvertTo-JsonString ([string]$script:RunInfo['machine_id'])) + ',')
    [void]$o.Add('    "id_quality": ' + (ConvertTo-JsonString ([string]$script:RunInfo['id_quality'])) + ',')
    [void]$o.Add('    "hostname": ' + (ConvertTo-JsonString ([string]$script:RunInfo['hostname'])) + ',')
    [void]$o.Add('    "phase": ' + (ConvertTo-JsonString ([string]$script:RunInfo['phase'])) + ',')
    [void]$o.Add('    "mode": ' + (ConvertTo-JsonString ([string]$script:RunInfo['mode'])) + ',')
    [void]$o.Add('    "started_at": ' + (ConvertTo-JsonString ([string]$script:RunInfo['started_at'])) + ',')
    [void]$o.Add('    "duration_s": ' + [string]([int]$script:RunInfo['duration_s']) + ',')
    if ($script:Collectors.Count -eq 0) {
        [void]$o.Add('    "collectors": []')
    } else {
        [void]$o.Add('    "collectors": [')
        $i = 0
        foreach ($c in $script:Collectors) {
            $i++
            $line = '      {"name": ' + (ConvertTo-JsonString $c.Name) + ', "status": ' + (ConvertTo-JsonString $c.Status) +
                    ', "reason": ' + (ConvertTo-JsonString $c.Reason) + '}'
            if ($i -lt $script:Collectors.Count) { $line = $line + ',' }
            [void]$o.Add($line)
        }
        [void]$o.Add('    ]')
    }
    [void]$o.Add('  },')

    [void]$o.Add('  "env": {')
    [void]$o.Add('    "model": ' + (ConvertTo-JsonString ([string]$script:EnvInfo['model'])) + ',')
    [void]$o.Add('    "serial": ' + (ConvertTo-JsonString ([string]$script:EnvInfo['serial'])) + ',')
    [void]$o.Add('    "bios": ' + (ConvertTo-JsonString ([string]$script:EnvInfo['bios'])) + ',')
    [void]$o.Add('    "bmc": ' + (ConvertTo-JsonString ([string]$script:EnvInfo['bmc'])) + ',')
    [void]$o.Add('    "os": ' + (ConvertTo-JsonString ([string]$script:EnvInfo['os'])) + ',')
    [void]$o.Add('    "kernel": ' + (ConvertTo-JsonString ([string]$script:EnvInfo['kernel'])) + ',')
    [void]$o.Add('    "arch": ' + (ConvertTo-JsonString ([string]$script:EnvInfo['arch'])) + ',')
    [void]$o.Add('    "secure_boot": ' + (ConvertTo-JsonString ([string]$script:EnvInfo['secure_boot'])) + ',')
    [void]$o.Add('    "tainted": ' + (Format-JsonArray $script:EnvInfo['tainted']))
    [void]$o.Add('  },')

    [void]$o.Add('  "summary": {"PASS": ' + (Get-StatusCount 'PASS') + ', "WARN": ' + (Get-StatusCount 'WARN') +
                 ', "FAIL": ' + (Get-StatusCount 'FAIL') + ', "INFO": ' + (Get-StatusCount 'INFO') +
                 ', "SKIP": ' + (Get-StatusCount 'SKIP') + '},')

    if ($script:Merged.Count -eq 0) {
        [void]$o.Add('  "findings": [],')
    } else {
        [void]$o.Add('  "findings": [')
        $i = 0
        foreach ($f in $script:Merged) {
            $i++
            [void]$o.Add('    {')
            [void]$o.Add('      "id": ' + (ConvertTo-JsonString $f.Id) + ',')
            [void]$o.Add('      "status": ' + (ConvertTo-JsonString $f.Status) + ',')
            [void]$o.Add('      "severity": ' + (ConvertTo-JsonString $f.Severity) + ',')
            [void]$o.Add('      "title": ' + (ConvertTo-JsonString $f.Title) + ',')
            [void]$o.Add('      "actual": ' + (ConvertTo-JsonString $f.Actual) + ',')
            [void]$o.Add('      "expected": ' + (ConvertTo-JsonString $f.Expected) + ',')
            $pairs = Get-EvidencePairs $f.Evidence
            $evParts = New-Object System.Collections.Generic.List[string]
            foreach ($p in $pairs) {
                [void]$evParts.Add('{"file": ' + (ConvertTo-JsonString $p.File) + ', "lines": ' + (ConvertTo-JsonString $p.Lines) + '}')
            }
            $evText = '[]'
            if ($evParts.Count -gt 0) { $evText = '[' + ($evParts -join ', ') + ']' }
            [void]$o.Add('      "evidence": ' + $evText + ',')
            [void]$o.Add('      "source": ' + (ConvertTo-JsonString $f.Source))
            $tail = '    }'
            if ($i -lt $script:Merged.Count) { $tail = $tail + ',' }
            [void]$o.Add($tail)
        }
        [void]$o.Add('  ],')
    }

    [void]$o.Add('  "assets": {')
    [void]$o.Add('    "pci": ' + (Format-JsonArray $script:Assets['pci']) + ',')
    [void]$o.Add('    "netdev": ' + (Format-JsonArray $script:Assets['netdev']) + ',')
    [void]$o.Add('    "disks": ' + (Format-JsonArray $script:Assets['disks']) + ',')
    [void]$o.Add('    "cpus": ' + (Format-JsonArray $script:Assets['cpus']) + ',')
    [void]$o.Add('    "dimms": ' + (Format-JsonArray $script:Assets['dimms']))
    [void]$o.Add('  },')

    [void]$o.Add('  "metrics": {')
    [void]$o.Add('    "temps": ' + (Format-MetricsObject $script:Metrics['temps']) + ',')
    [void]$o.Add('    "fans": ' + (Format-MetricsObject $script:Metrics['fans']) + ',')
    [void]$o.Add('    "counters": ' + (Format-MetricsObject $script:Metrics['counters']) + ',')
    [void]$o.Add('    "smart": ' + (Format-MetricsObject $script:Metrics['smart']) + ',')
    [void]$o.Add('    "dmesg": ' + (Format-MetricsObject $script:Metrics['dmesg']))
    [void]$o.Add('  }')
    [void]$o.Add('}')

    Save-Text $Path (($o -join "`n") + "`n")
}

# ---------------------------------------------------------------------------
# summary.txt（固定三段：总判定 → 关键 FAIL/WARN → 统计与资产）
# ---------------------------------------------------------------------------

# Get-RawLine <目录> <标签> → "带内原始证据：N 个文件，合计 X MB（上限 200 MB）"
function Get-RawLine {
    param([string]$Dir, [string]$Label)
    if ($Dir -eq '' -or -not (Test-Path -LiteralPath $Dir -PathType Container)) {
        return ($Label + '原始证据：无 raw 目录（本档无原始输出）')
    }
    $files = @(Get-ChildItem -LiteralPath $Dir -Recurse -File -Force -ErrorAction SilentlyContinue)
    $bytes = ($files | Measure-Object -Property Length -Sum).Sum
    if ($null -eq $bytes) { $bytes = 0 }
    $mb = '{0:N1}' -f ([double]$bytes / 1MB)
    return ('{0}原始证据：{1} 个文件，合计 {2} MB（上限 {3} MB；内部包含全量，对外包只带 FAIL/WARN 引用文件）' -f `
        $Label, $files.Count, $mb, $script:RawLimitMb)
}

# Get-RawTrimNotice → 编排层写完的裁剪说明原文（没有返回 ''）
#   裁剪由 Linux 侧 live_trim_raw 完成后写 <phase>/summary-raw-trim.txt，本层只负责整段拼接
function Get-RawTrimNotice {
    foreach ($d in @($script:PhaseDir, $script:OobPhaseDir)) {
        if ([string]::IsNullOrWhiteSpace($d)) { continue }
        $p = Join-Path $d 'summary-raw-trim.txt'
        if ((Test-Path -LiteralPath $p -PathType Leaf) -and ((Get-Item -LiteralPath $p).Length -gt 0)) {
            return ((Read-Lines $p) -join "`n")
        }
    }
    return ''
}

# Get-CollectorsLine → "network ok（说明） / storage partial"
function Get-CollectorsLine {
    $parts = New-Object System.Collections.Generic.List[string]
    foreach ($c in $script:Collectors) {
        $one = $c.Name + ' ' + (Or-Default $c.Status 'unknown')
        if (-not [string]::IsNullOrWhiteSpace($c.Reason)) { $one = $one + '（' + $c.Reason + '）' }
        [void]$parts.Add($one)
    }
    if ($parts.Count -eq 0) { return '（无采集器记录）' }
    return ($parts -join ' / ')
}

function Write-SummaryTxt {
    param([string]$Path)

    $nPass = Get-StatusCount 'PASS'
    $nWarn = Get-StatusCount 'WARN'
    $nFail = Get-StatusCount 'FAIL'
    $nInfo = Get-StatusCount 'INFO'
    $nSkip = Get-StatusCount 'SKIP'
    $total = $script:Merged.Count
    $verdict = Get-Verdict
    $note = Get-VerdictNote

    $o = New-Object System.Collections.Generic.List[string]
    [void]$o.Add('================ 服务器健康巡检摘要 ================')
    [void]$o.Add('生成时间：' + [DateTimeOffset]::Now.ToString('yyyy-MM-ddTHH:mm:sszzz'))
    if ($script:MismatchIgnored) {
        [void]$o.Add('机器身份：已忽略机器身份不一致（' + $script:MismatchDetail + '）—— 本次按 -AllowMachineMismatch 显式放行合并，请自行确认两端确为同一台机器。')
    }
    if ($script:IdentityPlaceholder -ne '') {
        [void]$o.Add('[注意] 机器身份为占位值（placeholder），已跳过一致性校验（' + $script:IdentityPlaceholder +
            '侧身份值未参与比对，请人工核对机型/序列号；占位值不代表两端是不同机器）。')
    }
    [void]$o.Add('机型：' + (Or-Default ([string]$script:EnvInfo['model'])) +
                 '    序列号：' + (Or-Default ([string]$script:EnvInfo['serial'])) +
                 '    主机名：' + (Or-Default ([string]$script:RunInfo['hostname'])) +
                 '（身份可信度：' + (Or-Default ([string]$script:RunInfo['id_quality']) 'unknown') + '）')
    [void]$o.Add('运行：阶段 ' + [string]$script:RunInfo['phase'] + ' / 模式 ' + [string]$script:RunInfo['mode'] +
                 ' / 耗时 ' + [string]([int]$script:RunInfo['duration_s']) + ' 秒 / 包版本 ' + $script:Version)
    if ($script:HasInBand -and $script:HasOob) {
        [void]$o.Add(('合并口径：带内 {0} 条 + 带外 {1} 条 → 跨来源同 id 合并后 {2} 条（同来源内的重复 id 按行计数）' -f $script:InBandCount, $script:OobCount, $total))
    } elseif ($script:HasInBand) {
        [void]$o.Add(('合并口径：带内 {0} 条（本次无带外输入，BMC 侧未参与判定）' -f $script:InBandCount))
    } else {
        [void]$o.Add(('合并口径：带外 {0} 条（本次无带内输入）' -f $script:OobCount))
    }
    if (-not $script:HasInBand) {
        [void]$o.Add('本次为带外模式：未做带内采集（仅带外判定；OS 侧数据缺失不代表硬件故障，SKIP/INFO 也不代表带内正常）。')
    }

    [void]$o.Add('')
    [void]$o.Add('== 一、总判定 ==')
    [void]$o.Add('总判定：' + $verdict)
    if ($note -ne '') {
        [void]$o.Add('说明：' + $note)
    } elseif ($verdict -ceq 'FAIL') {
        [void]$o.Add(('说明：存在 {0} 项 FAIL，需按下方「证据」与「手册」逐项定位处理。' -f $nFail))
    } elseif ($verdict -ceq 'WARN') {
        [void]$o.Add(('说明：无 FAIL，存在 {0} 项 WARN，建议本批跟进（不阻塞上线）。' -f $nWarn))
    } else {
        # "无异常"只允许在没有任何 SKIP 时说：有 SKIP 就只覆盖"已判定项"，不给整机背书
        $skipNote = Get-SkipNote
        if ($skipNote -ne '') {
            [void]$o.Add(('说明：无 FAIL / WARN；{0}（见第三段「跳过项」），结论仅覆盖已判定项。' -f $skipNote))
        } else {
            [void]$o.Add('说明：无 FAIL / WARN，无异常。')
        }
    }
    [void]$o.Add(('状态统计：PASS {0} / WARN {1} / FAIL {2} / INFO {3} / SKIP {4}（共 {5} 项）' -f `
        $nPass, $nWarn, $nFail, $nInfo, $nSkip, $total))

    $sorted = Get-SortedFindings
    $key = New-Object System.Collections.Generic.List[object]
    foreach ($f in $sorted) {
        if ($f.Status -ceq 'FAIL' -or $f.Status -ceq 'WARN') { [void]$key.Add($f) }
    }
    [void]$o.Add('')
    [void]$o.Add(('== 二、关键 FAIL 与 WARN（按严重度排序，共 {0} 项）==' -f $key.Count))
    if ($key.Count -eq 0) {
        $skipNote = Get-SkipNote
        if ($note -ne '') {
            [void]$o.Add('无关键项：本档没有可比对的判定结果（见「一、总判定」）。')
        } elseif ($nSkip -gt 0 -and $total -eq $nSkip) {
            [void]$o.Add('无有效判定项（全部被跳过）。')
        } elseif ($skipNote -ne '') {
            [void]$o.Add(('无 FAIL / WARN：本档未发现 FAIL / WARN；{0}（见第三段）。' -f $skipNote))
        } else {
            [void]$o.Add('无异常：本档未发现 FAIL / WARN。')
        }
    } else {
        $idx = 0
        foreach ($f in $key) {
            $idx++
            $sev = $f.Severity
            if ($sev -eq '') { $sev = '--' }
            $title = $f.Title
            if ($title -eq '') { $title = '（无标题）' }
            [void]$o.Add(('[{0}] {1}  {2} {3}  {4}' -f $idx, $f.Id, $f.Status, $sev, $title))
            [void]$o.Add('    实际：' + (Or-Default $f.Actual '—'))
            [void]$o.Add('    期望：' + (Or-Default (Strip-Expected $f.Expected) '—'))
            [void]$o.Add('    证据：' + (Or-Default $f.Evidence '（无证据路径）'))
            [void]$o.Add('    影响：' + (Or-Default $f.Impact '—'))
            [void]$o.Add('    建议：' + (Or-Default $f.Hint '—'))
            [void]$o.Add('    手册：' + (Or-Default $f.Runbook '—'))
            $src = $f.Source
            if ([string]::IsNullOrWhiteSpace($src)) { $src = 'in-band' }
            [void]$o.Add('    来源：' + $src)
        }
    }

    if ($script:Conflicts.Count -gt 0) {
        [void]$o.Add('')
        [void]$o.Add(('== 二-B、合并冲突（同 id 两端都有，按严重者胜，共 {0} 项）==' -f $script:Conflicts.Count))
        foreach ($c in $script:Conflicts) { [void]$o.Add('    - ' + $c) }
    }

    [void]$o.Add('')
    [void]$o.Add('== 三、统计与资产 ==')
    [void]$o.Add('采集器：' + (Get-CollectorsLine))
    if ($nSkip -eq 0) {
        [void]$o.Add('跳过项（SKIP，缺数据源）：无')
    } else {
        [void]$o.Add(('跳过项（SKIP，缺数据源，共 {0} 项）：' -f $nSkip))
        foreach ($f in $sorted) {
            if ($f.Status -cne 'SKIP') { continue }
            $title = $f.Title
            if ($title -eq '') { $title = '—' }
            [void]$o.Add('    - ' + $f.Id + ' ' + $title + '：' + (Or-Default $f.Actual '未记录原因'))
        }
    }
    [void]$o.Add('环境：OS ' + (Or-Default ([string]$script:EnvInfo['os'])) +
                 ' / 内核 ' + (Or-Default ([string]$script:EnvInfo['kernel'])) +
                 ' / 架构 ' + (Or-Default ([string]$script:EnvInfo['arch'])))
    [void]$o.Add('      BIOS ' + (Or-Default ([string]$script:EnvInfo['bios'])) +
                 ' / BMC ' + (Or-Default ([string]$script:EnvInfo['bmc'])) +
                 ' / SecureBoot ' + (Or-Default ([string]$script:EnvInfo['secure_boot'])))
    [void]$o.Add(('资产：PCI {0} 项 / 网口 {1} 个 / 磁盘 {2} 块 / CPU {3} 路 / DIMM {4} 条' -f `
        @($script:Assets['pci']).Count, @($script:Assets['netdev']).Count, @($script:Assets['disks']).Count, `
        @($script:Assets['cpus']).Count, @($script:Assets['dimms']).Count))
    $mcount = @{}
    foreach ($g in @('temps', 'fans', 'counters', 'smart', 'dmesg')) {
        $n = 0
        $obj = $script:Metrics[$g]
        if ($null -ne $obj) { $n = @($obj.PSObject.Properties).Count }
        $mcount[$g] = $n
    }
    [void]$o.Add(('指标：温度 {0} 项 / 风扇 {1} 项 / 计数器 {2} 项 / SMART {3} 项 / dmesg 签名 {4} 项' -f `
        $mcount['temps'], $mcount['fans'], $mcount['counters'], $mcount['smart'], $mcount['dmesg']))
    if ($script:HasInBand) { [void]$o.Add((Get-RawLine (Join-Path $script:PhaseDir 'raw') '带内')) }
    if ($script:HasOob) { [void]$o.Add((Get-RawLine (Join-Path $script:OobPhaseDir 'raw') '带外')) }
    if ($script:DiffCopied) {
        [void]$o.Add('基线对比：见同目录 diff.txt（由 Linux 侧生成，本工具原样复制，未做任何计算与改写）')
    }
    $trimNotice = Get-RawTrimNotice
    if ($trimNotice -ne '') {
        [void]$o.Add('')
        [void]$o.Add('-- 原始证据裁剪说明（由编排层写入 summary-raw-trim.txt，本工具原样拼接） --')
        foreach ($l in ($trimNotice -split "`n")) { [void]$o.Add($l) }
    }

    Save-Text $Path (($o -join "`n") + "`n")
}

# ---------------------------------------------------------------------------
# report.html（渲染逻辑与 lib/report.sh 的 report_html 同构；占位符必须独占一行）
# ---------------------------------------------------------------------------

# ConvertTo-HtmlText <文本>：逐字符转义 & < > " '
function ConvertTo-HtmlText {
    param([string]$Text)
    if ($null -eq $Text) { return '' }
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $Text.ToCharArray()) {
        $c = [string]$ch
        if ($c -ceq '&') { [void]$sb.Append('&amp;') }
        elseif ($c -ceq '<') { [void]$sb.Append('&lt;') }
        elseif ($c -ceq '>') { [void]$sb.Append('&gt;') }
        elseif ($c -ceq '"') { [void]$sb.Append('&quot;') }
        elseif ($c -ceq "'") { [void]$sb.Append('&#39;') }
        else { [void]$sb.Append($ch) }
    }
    return $sb.ToString()
}

function Get-HtmlTitle {
    $model = [string]$script:EnvInfo['model']
    $host2 = [string]$script:RunInfo['hostname']
    if (-not [string]::IsNullOrWhiteSpace($model)) { return (ConvertTo-HtmlText ('服务器健康巡检报告 — ' + $model)) }
    if (-not [string]::IsNullOrWhiteSpace($host2)) { return (ConvertTo-HtmlText ('服务器健康巡检报告 — ' + $host2)) }
    return (ConvertTo-HtmlText '服务器健康巡检报告')
}

# Get-VerdictClass <总判定> → 样式用的类名（模板与 bash 共用，不改模板：不可用复用 SKIP 的灰色样式）
function Get-VerdictClass {
    param([string]$Verdict)
    if ($Verdict -ceq '不可用') { return 'SKIP' }
    return $Verdict
}

function Get-HtmlMeta {
    $verdict = Get-Verdict
    $cls = Get-VerdictClass $verdict
    $o = New-Object System.Collections.Generic.List[string]
    [void]$o.Add('<div class="meta">')
    [void]$o.Add('<span>总判定：<b class="v-' + $cls + '">' + $verdict + '</b></span>')
    [void]$o.Add('<span>机型：' + (ConvertTo-HtmlText (Or-Default ([string]$script:EnvInfo['model']))) + '</span>')
    [void]$o.Add('<span>序列号：' + (ConvertTo-HtmlText (Or-Default ([string]$script:EnvInfo['serial']))) + '</span>')
    [void]$o.Add('<span>主机名：' + (ConvertTo-HtmlText (Or-Default ([string]$script:RunInfo['hostname']))) + '</span>')
    [void]$o.Add('<span>OS：' + (ConvertTo-HtmlText (Or-Default ([string]$script:EnvInfo['os']))) + '</span>')
    [void]$o.Add('<span>内核：' + (ConvertTo-HtmlText (Or-Default ([string]$script:EnvInfo['kernel']))) + '</span>')
    [void]$o.Add('<span>BIOS：' + (ConvertTo-HtmlText (Or-Default ([string]$script:EnvInfo['bios']))) + '</span>')
    [void]$o.Add('<span>BMC：' + (ConvertTo-HtmlText (Or-Default ([string]$script:EnvInfo['bmc']))) + '</span>')
    [void]$o.Add('<span>阶段：' + (ConvertTo-HtmlText ([string]$script:RunInfo['phase'])) + '</span>')
    [void]$o.Add('<span>模式：' + (ConvertTo-HtmlText ([string]$script:RunInfo['mode'])) + '</span>')
    [void]$o.Add('<span>生成时间：' + (ConvertTo-HtmlText ([DateTimeOffset]::Now.ToString('yyyy-MM-dd HH:mm:ss'))) + '</span>')
    $note = Get-VerdictNote
    if ($note -ne '') { [void]$o.Add('<span>结论：' + (ConvertTo-HtmlText $note) + '</span>') }
    # 与 summary 同口径：SKIP>0 时不得让本页读成"整机无异常"，只覆盖已判定项
    $skipNote = Get-SkipNote
    if ($note -eq '' -and $skipNote -ne '') {
        [void]$o.Add('<span>结论口径：' + (ConvertTo-HtmlText ($skipNote + '（findings 表里为 SKIP），结论仅覆盖已判定项')) + '</span>')
    }
    [void]$o.Add('</div>')
    return ($o -join "`n")
}

function Get-HtmlKpi {
    $o = New-Object System.Collections.Generic.List[string]
    [void]$o.Add('<div class="kpi k-pass"><div class="num">' + (Get-StatusCount 'PASS') + '</div><div class="lbl">PASS 通过</div></div>')
    [void]$o.Add('<div class="kpi k-warn"><div class="num">' + (Get-StatusCount 'WARN') + '</div><div class="lbl">WARN 告警</div></div>')
    [void]$o.Add('<div class="kpi k-fail"><div class="num">' + (Get-StatusCount 'FAIL') + '</div><div class="lbl">FAIL 失败</div></div>')
    [void]$o.Add('<div class="kpi k-info"><div class="num">' + (Get-StatusCount 'INFO') + '</div><div class="lbl">INFO 记录</div></div>')
    [void]$o.Add('<div class="kpi k-skip"><div class="num">' + (Get-StatusCount 'SKIP') + '</div><div class="lbl">SKIP 跳过</div></div>')
    $verdict = Get-Verdict
    $cls = Get-VerdictClass $verdict
    $card = 'kpi k-verdict'
    if ($verdict -ceq '不可用') { $card = 'kpi k-verdict k-skip' }
    [void]$o.Add('<div class="' + $card + '"><div class="num v-' + $cls + '">' + $verdict + '</div><div class="lbl">总判定</div></div>')
    return ($o -join "`n")
}

function Get-HtmlFindings {
    $o = New-Object System.Collections.Generic.List[string]
    [void]$o.Add('<table id="findings">')
    [void]$o.Add('<thead><tr><th>编号</th><th>状态</th><th>级别</th><th>标题</th><th>实际</th><th>期望</th><th>证据</th><th>影响</th><th>建议</th><th>手册</th><th>来源</th></tr></thead>')
    [void]$o.Add('<tbody>')
    $rows = 0
    foreach ($f in (Get-SortedFindings)) {
        $rows++
        $st = ConvertTo-HtmlText $f.Status
        [void]$o.Add('<tr class="st-' + $st + '" data-status="' + $st + '"><td class="mono">' + (ConvertTo-HtmlText $f.Id) +
            '</td><td><span class="badge b-' + $st + '">' + $st + '</span></td><td class="mono">' + (ConvertTo-HtmlText $f.Severity) +
            '</td><td>' + (ConvertTo-HtmlText $f.Title) + '</td><td class="mono">' + (ConvertTo-HtmlText $f.Actual) +
            '</td><td class="mono">' + (ConvertTo-HtmlText (Strip-Expected $f.Expected)) + '</td><td class="mono path">' +
            (ConvertTo-HtmlText $f.Evidence) + '</td><td>' + (ConvertTo-HtmlText $f.Impact) + '</td><td>' +
            (ConvertTo-HtmlText $f.Hint) + '</td><td class="mono">' + (ConvertTo-HtmlText $f.Runbook) +
            '</td><td class="mono">' + (ConvertTo-HtmlText $f.Source) + '</td></tr>')
    }
    if ($rows -eq 0) {
        if ((Get-VerdictNote) -ne '') {
            [void]$o.Add('<tr class="empty"><td colspan="11">结论不可用：本档没有可给出的判定结果（findings.tsv 存在但没有有效判定行）</td></tr>')
        } else {
            [void]$o.Add('<tr class="empty"><td colspan="11">无异常：本档未发现任何判定项（数据源缺失的项会记为 SKIP 并写明原因）</td></tr>')
        }
    }
    [void]$o.Add('</tbody>')
    [void]$o.Add('</table>')
    return ($o -join "`n")
}

function Get-HtmlFooter {
    $o = New-Object System.Collections.Generic.List[string]
    [void]$o.Add('<p>本报告由 server-health ' + (ConvertTo-HtmlText $script:Version) + ' 自动生成：全部结论来自只读采集，未改动目标系统。</p>')
    [void]$o.Add('<p>数据来源：带内 ' + $script:InBandCount + ' 条 + 带外 ' + $script:OobCount + ' 条 → 合并 ' +
        $script:Merged.Count + ' 条（同 id 按最严重者保留，冲突见 summary.txt）。</p>')
    if (-not $script:HasInBand) {
        [void]$o.Add('<p><b>注意：本次未做带内采集（仅带外判定），OS 侧数据缺失不代表硬件故障。</b></p>')
    }
    [void]$o.Add('<p>原始证据：对外包在 <code>evidence/</code>（只含 FAIL/WARN 引用文件），内部包在 <code>raw/</code> 与 <code>phase-oob/raw/</code>（全量）。</p>')
    [void]$o.Add('<p>采集器：' + (ConvertTo-HtmlText (Get-CollectorsLine)) + '</p>')
    [void]$o.Add('<p>留存提示：建议与 <code>summary.txt</code> 一并留存；处置步骤见各条「手册」列。</p>')
    [void]$o.Add('<p class="dim">输出目录：' + (ConvertTo-HtmlText $script:OutDir) + '</p>')
    return ($o -join "`n")
}

function Write-ReportHtml {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $script:TemplatePath -PathType Leaf)) {
        throw ('HTML 模板不可读：' + $script:TemplatePath)
    }
    $title = Get-HtmlTitle
    $meta = Get-HtmlMeta
    $kpi = Get-HtmlKpi
    $findings = Get-HtmlFindings
    $footer = Get-HtmlFooter

    $o = New-Object System.Collections.Generic.List[string]
    foreach ($line in @((Read-Text $script:TemplatePath) -split "`n")) {
        $l = $line.TrimEnd("`r")
        if ($l.Contains('{{TITLE}}')) { [void]$o.Add($title) }
        elseif ($l.Contains('{{META}}')) { [void]$o.Add($meta) }
        elseif ($l.Contains('{{KPI}}')) { [void]$o.Add($kpi) }
        elseif ($l.Contains('{{FINDINGS}}')) { [void]$o.Add($findings) }
        elseif ($l.Contains('{{FOOTER}}')) { [void]$o.Add($footer) }
        else { [void]$o.Add($l) }
    }
    Save-Text $Path ($o -join "`n")
}

# ---------------------------------------------------------------------------
# 基线 diff（设计 §7.4：diff 只在 Linux 侧做，本脚本不参与 diff）
# ---------------------------------------------------------------------------

# Copy-LinuxDiff：输入目录里已有 Linux 侧生成的 diff.txt 时**原样复制**进产物（逐字节，不重算、不改写）
function Copy-LinuxDiff {
    $src = ''
    foreach ($d in @($script:PhaseDir, $script:OobPhaseDir)) {
        if ([string]::IsNullOrWhiteSpace($d)) { continue }
        $p = Join-Path $d 'diff.txt'
        if (Test-Path -LiteralPath $p -PathType Leaf) { $src = $p; break }
    }
    if ($src -eq '') { return }

    $dst = Join-Path $script:OutDir 'diff.txt'
    $script:DiffCopied = $true
    if ([IO.Path]::GetFullPath($src) -ceq [IO.Path]::GetFullPath($dst)) {
        Write-Info ('diff.txt 已由 Linux 侧生成在输出目录，原样保留（本工具未做任何计算）：' + $dst)
        return
    }
    [IO.File]::WriteAllBytes($dst, [IO.File]::ReadAllBytes($src))
    Write-Info ('已原样复制 Linux 侧的 diff.txt（本工具不做基线对比计算）：' + $dst)
}

# ---------------------------------------------------------------------------
# 两档交付包
# ---------------------------------------------------------------------------

# Test-PackExcludedName <文件名> → 是否是"上一轮打包产物"（内部包自我嵌套的来源）
#   口径与 lib/report.sh 的 tar --exclude 一致：*.tar.gz / *.zip / manifest.sha256 / pack/
function Test-PackExcludedName {
    param([string]$Name)
    if ($Name -like '*.tar.gz') { return $true }
    if ($Name -like '*.zip') { return $true }
    if ($Name -ceq 'manifest.sha256') { return $true }
    if ($Name -like 'manifest.sha256.tmp.*') { return $true }
    return $false
}

# Copy-DirectoryContent <源目录> <目标目录>：含隐藏文件全量复制
#   -SkipPackArtifacts：排除上一轮的包 / manifest / pack/ 暂存目录（-OobDir X -Out X 连跑两次不会自我嵌套）
function Copy-DirectoryContent {
    param([string]$Source, [string]$Destination, [switch]$SkipPackArtifacts)
    if (-not (Test-Path -LiteralPath $Source -PathType Container)) { return }
    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    foreach ($item in (Get-ChildItem -LiteralPath $Source -Force)) {
        if ($SkipPackArtifacts) {
            if ($item.PSIsContainer -and $item.Name -ceq 'pack') { continue }
            if (-not $item.PSIsContainer -and (Test-PackExcludedName $item.Name)) { continue }
        }
        if ($item.PSIsContainer) {
            Copy-DirectoryContent -Source $item.FullName -Destination (Join-Path $Destination $item.Name) -SkipPackArtifacts:$SkipPackArtifacts
        } else {
            Copy-Item -LiteralPath $item.FullName -Destination (Join-Path $Destination $item.Name) -Force
        }
    }
}

# Resolve-EvidenceFile <相对路径> → 实际文件路径；两端都找不到返回 ''
function Resolve-EvidenceFile {
    param([string]$Rel)
    $rel = $Rel -replace '/', '\'
    foreach ($root in @($script:PhaseDir, $script:OobPhaseDir)) {
        if ($root -eq '') { continue }
        $p = Join-Path $root $rel
        if (Test-Path -LiteralPath $p -PathType Leaf) { return $p }
    }
    return ''
}

# Copy-SanitizedFile <源> <目标>：逐行剔除敏感行（等同 lib/common.sh 的 sanitize_text）
function Copy-SanitizedFile {
    param([string]$Source, [string]$Destination)
    $text = Read-Text $Source
    $kept = New-Object System.Collections.Generic.List[string]
    foreach ($line in @($text -split "`n")) {
        if ($line -match $script:SensitivePattern) { continue }
        [void]$kept.Add($line)
    }
    Save-Text $Destination (($kept -join "`n"))
}

# Resolve-TarExe → tar.exe 路径；没有返回 ''
function Resolve-TarExe {
    foreach ($name in @('tar.exe', 'tar')) {
        $cmd = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue
        if ($null -ne $cmd) {
            $p = @($cmd)[0].Source
            if ($p) { return $p }
        }
    }
    return ''
}

# Invoke-TarGz <归档路径> <源目录>：用 tar.exe -czf（路径含空格靠引号）
function Invoke-TarGz {
    param([string]$Archive, [string]$SourceDir)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:TarExe
    $psi.Arguments = ('-czf "{0}" -C "{1}" .' -f $Archive, $SourceDir)
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $proc = [System.Diagnostics.Process]::Start($psi)
    $outText = $proc.StandardOutput.ReadToEnd()
    $errText = $proc.StandardError.ReadToEnd()
    $proc.WaitForExit()
    return [pscustomobject]@{ Ok = ($proc.ExitCode -eq 0); Reason = ($errText + $outText).Trim() }
}

# Get-ProductNames → 需要进包的产物文件名
function Get-ProductNames {
    return @('summary.txt', 'health.json', 'report.html', 'diff.txt')
}

# Pack-Internal <临时目录> <归档路径> → @{ Path; Desc }（Desc 用于 summary 里的"实际打包格式"）
function Pack-Internal {
    param([string]$TempRoot, [string]$Archive)

    $stage = Join-Path $TempRoot 'internal'
    New-Item -ItemType Directory -Force -Path $stage | Out-Null
    foreach ($name in (Get-ProductNames)) {
        $p = Join-Path $script:OutDir $name
        if (Test-Path -LiteralPath $p -PathType Leaf) { Copy-Item -LiteralPath $p -Destination $stage -Force }
    }
    if ($script:HasInBand) {
        foreach ($sub in @('raw', 'facts')) {
            $p = Join-Path $script:PhaseDir $sub
            if (Test-Path -LiteralPath $p -PathType Container) { Copy-DirectoryContent $p (Join-Path $stage $sub) -SkipPackArtifacts }
        }
        foreach ($name in @('env.tsv', 'findings.tsv', 'NEXT-STEPS.txt')) {
            $p = Join-Path $script:PhaseDir $name
            if (Test-Path -LiteralPath $p -PathType Leaf) { Copy-Item -LiteralPath $p -Destination (Join-Path $stage $name) -Force }
        }
    }
    if ($script:HasOob) {
        Copy-DirectoryContent $script:OobPhaseDir (Join-Path $stage 'phase-oob') -SkipPackArtifacts
    }

    if ($script:TarExe -eq '') {
        # 内部包退化为同名 zip：去掉 .tar.gz 再拼 .zip，绝不产出 *.tar.zip 这种畸形名字
        $base = [IO.Path]::GetFileNameWithoutExtension([IO.Path]::GetFileNameWithoutExtension($Archive))
        $fallback = Join-Path (Split-Path -Parent $Archive) ($base + '.zip')
        Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $fallback -Force -ErrorAction Stop
        Write-Warn2 ('未找到 tar.exe（Windows 10 1803+ 自带）→ 内部全量包改用同名 zip：' + $fallback)
        return [pscustomobject]@{ Path = $fallback; Desc = ('内部全量 ' + (Split-Path -Leaf $fallback) + '（tar.exe 缺失，已用 zip 替代）') }
    }
    $res = Invoke-TarGz -Archive $Archive -SourceDir $stage
    if (-not $res.Ok) {
        throw ('内部全量包打包失败（tar 退出异常）：' + $res.Reason)
    }
    return [pscustomobject]@{ Path = $Archive; Desc = ('内部全量 ' + (Split-Path -Leaf $Archive)) }
}

# Pack-External <临时目录> <归档路径> → @{ Path; Desc }
function Pack-External {
    param([string]$TempRoot, [string]$Archive)

    $stage = Join-Path $TempRoot 'external'
    $evDir = Join-Path $stage 'evidence'
    New-Item -ItemType Directory -Force -Path $evDir | Out-Null
    foreach ($name in (Get-ProductNames)) {
        $p = Join-Path $script:OutDir $name
        if (Test-Path -LiteralPath $p -PathType Leaf) { Copy-Item -LiteralPath $p -Destination $stage -Force }
    }
    # NEXT-STEPS.txt 与 lib/report.sh 的对外包一致：有就带进对外包
    foreach ($d in @($script:PhaseDir, $script:OobPhaseDir)) {
        if ([string]::IsNullOrWhiteSpace($d)) { continue }
        $p = Join-Path $d 'NEXT-STEPS.txt'
        if (Test-Path -LiteralPath $p -PathType Leaf) {
            Copy-Item -LiteralPath $p -Destination (Join-Path $stage 'NEXT-STEPS.txt') -Force
            break
        }
    }

    $no = 1
    $missing = New-Object System.Collections.Generic.List[string]
    foreach ($f in (Get-SortedFindings)) {
        if ($f.Status -cne 'FAIL' -and $f.Status -cne 'WARN') { continue }
        foreach ($pair in (Get-EvidencePairs $f.Evidence)) {
            $src = Resolve-EvidenceFile $pair.File
            if ($src -eq '') {
                if (-not $missing.Contains($pair.File)) { [void]$missing.Add($pair.File) }
                continue
            }
            # 保留相对子目录：报告里写的 raw/sub/x.txt 在对外包里也是 evidence/raw/sub/x.txt
            $rel = ($pair.File -replace '/', '\').TrimStart('\')
            if ($rel -eq '' -or $rel -match '(^|\\)\.\.(\\|$)') {
                if (-not $missing.Contains($pair.File)) { [void]$missing.Add($pair.File) }
                continue
            }
            $dest = Join-Path $evDir $rel
            if (Test-Path -LiteralPath $dest) {
                $dest = Join-Path (Split-Path -Parent $dest) (($no.ToString()) + '-' + (Split-Path -Leaf $dest))
                $no++
            }
            $parent = Split-Path -Parent $dest
            if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
                New-Item -ItemType Directory -Force -Path $parent | Out-Null
            }
            Copy-SanitizedFile $src $dest
        }
    }
    if ($missing.Count -gt 0) {
        Write-Warn2 ('以下证据文件在带内/带外目录里都找不到（不中断打包，报告里仍保留路径）：' + ($missing -join '，'))
    }

    Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $Archive -Force -ErrorAction Stop
    return [pscustomobject]@{ Path = $Archive; Desc = ('对外精简 ' + (Split-Path -Leaf $Archive)) }
}

# Add-PackFormatNote <说明>：把实际打包格式追加到 summary.txt（幂等，与 lib/report.sh 的 _report_note_pack_format 同口径）
function Add-PackFormatNote {
    param([string]$Description)
    if ([string]::IsNullOrWhiteSpace($Description)) { return }
    $p = Join-Path $script:OutDir 'summary.txt'
    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { return }
    $text = Read-Text $p
    foreach ($line in ($text -split "`n")) {
        if ($line.TrimStart().StartsWith('实际打包格式：')) { return }
    }
    Save-Text $p ($text + '实际打包格式：' + $Description + "`n")
}

# Write-Manifest <目录>：sha256 + 相对路径（不含 manifest 自身）
function Write-Manifest {
    param([string]$Root)

    $out = Join-Path $Root 'manifest.sha256'
    $lines = New-Object System.Collections.Generic.List[string]
    $files = @(Get-ChildItem -LiteralPath $Root -Recurse -File -Force -ErrorAction SilentlyContinue | Sort-Object FullName)
    foreach ($f in $files) {
        if ($f.Name -ceq 'manifest.sha256') { continue }
        if ($f.Name -like 'manifest.sha256.tmp.*') { continue }
        $rel = $f.FullName.Substring($Root.Length).TrimStart('\', '/')
        $rel = $rel -replace '\\', '/'
        $hash = 'unavailable'
        try { $hash = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant() } catch { }
        [void]$lines.Add(($hash + '  ' + $rel))
    }
    Save-Text $out (($lines -join "`n") + "`n")
    return $out
}

# ---------------------------------------------------------------------------
# 入口
# ---------------------------------------------------------------------------

# Resolve-PhaseDir <run 目录> → phase-post > phase-pre > run 本身
function Resolve-PhaseDir {
    param([string]$Run)
    foreach ($sub in @('phase-post', 'phase-pre')) {
        $p = Join-Path $Run $sub
        if (Test-Path -LiteralPath $p -PathType Container) { return [IO.Path]::GetFullPath($p) }
    }
    return [IO.Path]::GetFullPath($Run)
}

$script:TarExe = ''

function Invoke-Main {
    # ---- 参数与输入目录 ----
    if ($RunDir -eq '' -and $OobDir -eq '') {
        throw '缺少输入：-RunDir（Linux 侧运行目录）与 -OobDir（带外 phase-oob 目录）至少给一个'
    }
    if ($RunDir -ne '') {
        if (-not (Test-Path -LiteralPath $RunDir -PathType Container)) { throw ('-RunDir 目录不存在：' + $RunDir) }
        $script:PhaseDir = Resolve-PhaseDir $RunDir
        $finds = Join-Path $script:PhaseDir 'findings.tsv'
        if (-not (Test-Path -LiteralPath $finds -PathType Leaf)) {
            throw ('带内运行目录里找不到 findings.tsv：{0}（期望 <run>/phase-pre|phase-post/findings.tsv 或 <run>/findings.tsv；findings.tsv 是判定的唯一来源）' -f $script:PhaseDir)
        }
        $script:HasInBand = $true
    }
    if ($OobDir -ne '') {
        if (-not (Test-Path -LiteralPath $OobDir -PathType Container)) { throw ('-OobDir 目录不存在：' + $OobDir) }
        $cand = Join-Path $OobDir 'phase-oob'
        if (Test-Path -LiteralPath $cand -PathType Container) { $script:OobPhaseDir = [IO.Path]::GetFullPath($cand) }
        else { $script:OobPhaseDir = [IO.Path]::GetFullPath($OobDir) }
        if (-not (Test-Path -LiteralPath (Join-Path $script:OobPhaseDir 'findings.tsv') -PathType Leaf)) {
            throw ('带外目录里找不到 findings.tsv：{0}（期望 <out>/phase-oob/findings.tsv，由 windows/Collect-Bmc.ps1 产出）' -f $script:OobPhaseDir)
        }
        $script:HasOob = $true
    }

    # ---- 输出目录（含空格必须能跑通） ----
    $outDir = $Out
    if ([string]::IsNullOrWhiteSpace($outDir)) {
        if ($script:HasInBand) { $outDir = $RunDir }
        elseif ((Split-Path -Leaf $script:OobPhaseDir) -ceq 'phase-oob') { $outDir = Split-Path -Parent $script:OobPhaseDir }
        else { $outDir = $script:OobPhaseDir }
    }
    try { $script:OutDir = [IO.Path]::GetFullPath($outDir) } catch { throw ('-Out 不合法：' + $Out) }
    if (-not (Test-Path -LiteralPath $script:OutDir)) { New-Item -ItemType Directory -Force -Path $script:OutDir | Out-Null }
    $probe = Join-Path $script:OutDir ('.sh-write-probe.' + $PID)
    try {
        [IO.File]::WriteAllText($probe, 'ok', $script:Utf8NoBom)
        Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
    } catch {
        throw ('输出目录不可写：{0}（{1}）' -f $script:OutDir, $_.Exception.Message)
    }

    # ---- 版本 ----
    $ver = (Read-Text $script:VersionFile).Trim()
    if ($ver -ne '') { $script:Version = $ver }

    Write-Info ('开始合并：带内 {0}；带外 {1}；输出 {2}' -f `
        (Format-PathOrNone $script:PhaseDir), (Format-PathOrNone $script:OobPhaseDir), $script:OutDir)

    # ---- 读取上游判定（只读，不改写） ----
    $inbandFindings = @()
    if ($script:HasInBand) {
        $inbandFindings = @(Read-FindingsTsv (Join-Path $script:PhaseDir 'findings.tsv') '带内')
        $script:InBandCount = $inbandFindings.Count
    }
    $oobFindings = @()
    if ($script:HasOob) {
        $oobFindings = @(Read-FindingsTsv (Join-Path $script:OobPhaseDir 'findings.tsv') '带外')
        $script:OobCount = $oobFindings.Count
    }

    $script:Merged = Merge-Findings -InBand $inbandFindings -Oob $oobFindings

    # ---- 元信息（全部只读上游） ----
    $inbandEnv = @{}
    if ($script:HasInBand) {
        $envPath = Find-EnvTsv $script:PhaseDir
        if ($envPath -ne '') { $inbandEnv = Read-EnvTsv $envPath }
    }
    $oobEnv = @{}
    if ($script:HasOob) { $oobEnv = Read-EnvTsv (Join-Path $script:OobPhaseDir 'env.tsv') }

    $health = $null
    if ($script:HasInBand) { $health = Find-InBandHealth $script:PhaseDir }

    # ---- 跨机拦截（设计 §8.2 红线：绝不静默合并两台机器的数据） ----
    #   带内身份取 env.tsv，env.tsv 缺键时用 health.json 的 run.machine_id / env.serial 兜底；
    #   任一侧 id_quality=placeholder 时该侧身份值不计入比对集合（占位值不是"另一台机器"的证据）
    if ($script:HasInBand -and $script:HasOob) {
        $inbandIds = @{}
        foreach ($key in @('machine_id', 'serial', 'id_quality')) {
            if ($inbandEnv.ContainsKey($key)) { $inbandIds[$key] = $inbandEnv[$key] }
        }
        if ($null -ne $health) {
            if (-not $inbandIds.ContainsKey('machine_id')) {
                $hv = Get-PropText (Get-Prop $health 'run') 'machine_id'
                if ($hv -ne '') { $inbandIds['machine_id'] = $hv }
            }
            if (-not $inbandIds.ContainsKey('serial')) {
                $hv = Get-PropText (Get-Prop $health 'env') 'serial'
                if ($hv -ne '') { $inbandIds['serial'] = $hv }
            }
            if (-not $inbandIds.ContainsKey('id_quality')) {
                $hv = Get-PropText (Get-Prop $health 'run') 'id_quality'
                if ($hv -ne '') { $inbandIds['id_quality'] = $hv }
            }
        }
        $placeholderSides = New-Object System.Collections.Generic.List[string]
        if (Test-PlaceholderIdentity $inbandIds) { [void]$placeholderSides.Add('带内') }
        if (Test-PlaceholderIdentity $oobEnv) { [void]$placeholderSides.Add('带外') }
        if ($placeholderSides.Count -gt 0) {
            $script:IdentityPlaceholder = ($placeholderSides -join '与')
            Write-Warn2 ('机器身份为占位值（placeholder），已跳过一致性校验：{0}侧身份值不计入比对集合（请人工核对机型/序列号）' -f $script:IdentityPlaceholder)
        }
        $mismatch = Test-MachineMismatch $inbandIds $oobEnv
        if ($mismatch -ne '') {
            if (-not $AllowMachineMismatch) {
                throw ('机器身份不一致：{0}。两端数据可能来自不同机器，已拒绝合并（请确认 -RunDir/-OobDir 是否指错；确认是同一台时加 -AllowMachineMismatch 显式放行）' -f $mismatch)
            }
            $script:MismatchIgnored = $true
            $script:MismatchDetail = $mismatch
            Write-Warn2 ('机器身份不一致：{0} —— 已按 -AllowMachineMismatch 忽略并继续（请在报告中自行确认）' -f $mismatch)
        }
    }

    Set-RunMeta -Health $health -InBandEnv $inbandEnv -OobEnv $oobEnv
    Set-EnvMeta -Health $health -InBandEnv $inbandEnv -OobEnv $oobEnv
    Set-AssetsAndMetrics -Health $health

    # ---- 三件产物 ----
    $healthPath = Join-Path $script:OutDir 'health.json'
    Write-HealthJson $healthPath
    Write-Info ('已生成 health.json：' + $healthPath)

    # ---- 基线 diff：只在 Linux 侧做，这里只原样复制已有 diff.txt（设计 §7.4） ----
    Copy-LinuxDiff

    Write-SummaryTxt (Join-Path $script:OutDir 'summary.txt')
    Write-ReportHtml (Join-Path $script:OutDir 'report.html')
    Write-Info '已生成 summary.txt 与 report.html'

    # ---- 0 行判定：结论不可用，且不产交付包（与 bash 侧 report_pack「判定结果缺失不产包」同口径） ----
    #   绝不把"共 0 项 / 无异常"做成对外交付物；报告照写，退出码 2 让调用方立刻发现上游没出判定。
    if ($script:Merged.Count -eq 0) {
        Write-Warn2 '判定结果为空（findings.tsv 存在但没有任何有效判定行）：总判定不可用，已跳过两档交付包，请检查上游采集与规则后重跑。'
        return 2
    }

    # ---- 两档交付包 ----
    $safeId = Get-SafeName ([string]$script:RunInfo['machine_id'])
    $ts = (Get-Date).ToString('yyyyMMdd-HHmmss')
    $script:TarExe = Resolve-TarExe
    $packDescs = New-Object System.Collections.Generic.List[string]
    $tmpRoot = Join-Path $env:TEMP ('sh-merge-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $tmpRoot | Out-Null
    try {
        if ($Mode -eq 'both' -or $Mode -eq 'internal') {
            $archive = Join-Path $script:OutDir ('server-health-' + $safeId + '-' + $ts + '.tar.gz')
            $made = Pack-Internal -TempRoot $tmpRoot -Archive $archive
            Write-Info ('内部全量包：' + $made.Path)
            [void]$packDescs.Add($made.Desc)
        }
        if ($Mode -eq 'both' -or $Mode -eq 'external') {
            $zip = Join-Path $script:OutDir ('server-health-summary-' + $safeId + '-' + $ts + '.zip')
            $made = Pack-External -TempRoot $tmpRoot -Archive $zip
            Write-Info ('对外精简包：' + $made.Path)
            [void]$packDescs.Add($made.Desc)
        }
    } finally {
        Remove-Item -LiteralPath $tmpRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
    # 打包在 summary 之后发生，"实际是 tar.gz 还是 zip"只能在这里补记（与 lib/report.sh 一致）
    Add-PackFormatNote ($packDescs -join '；')

    # ---- manifest.sha256（最后生成，覆盖全部产物） ----
    $manifest = Write-Manifest $script:OutDir
    Write-Info ('已生成 manifest.sha256：' + $manifest)

    # 成功提示放在全部校验与产物写完之后（被拒时不得先报"合并完成"再报错）
    Write-Info ('合并完成：带内 {0} 条 + 带外 {1} 条 → 同 id 去重后 {2} 条（冲突 {3} 项）' -f `
        $script:InBandCount, $script:OobCount, $script:Merged.Count, $script:Conflicts.Count)

    $verdict = Get-Verdict
    Write-Info ('总判定 {0}：PASS={1} WARN={2} FAIL={3} INFO={4} SKIP={5}（共 {6} 项）' -f `
        $verdict, (Get-StatusCount 'PASS'), (Get-StatusCount 'WARN'), (Get-StatusCount 'FAIL'), `
        (Get-StatusCount 'INFO'), (Get-StatusCount 'SKIP'), $script:Merged.Count)
    if ($verdict -ceq 'FAIL') { return 1 }
    return 0
}

$exitCode = 0
try {
    $exitCode = Invoke-Main
} catch {
    Write-Host ('[错误] ' + $_.Exception.Message)
    exit 2
}
exit $exitCode
