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
#
# 输入（全部只读，绝不重新判定任何规则结论）：
#   -RunDir <dir>  Linux 侧运行目录。判定唯一来源是其中 findings.tsv（11 列 Tab）：
#                   <run>/phase-post/findings.tsv > <run>/phase-pre/findings.tsv > <run>/findings.tsv
#                   env：facts/env.tsv（5 列）与 health.json（run/env/assets/metrics 元信息）
#   -OobDir <dir>  带外目录：<dir>/phase-oob 或 <dir> 本身，须含 findings.tsv（11 列，Task 11 产出）
#                   可选 facts/bmc.tsv（读 bmc.available 判断带外是否可用）与 env.tsv（补 model/serial/bmc.version）
#   -Out <dir>     产物目录（默认沿用 -RunDir；只给 -OobDir 时默认取 phase-oob 的上一级）
#   -Mode          both（默认，两档都出）| internal（只出内部全量 tar.gz）| external（只出对外精简 zip）
#   -BaselineDir   可选。给定时取 <dir>/<machine_id>/ 下时间戳最新的一份 health.json 做对比，产出 diff.txt
#
# 产物（-Out）：
#   summary.txt / health.json / report.html / manifest.sha256
#   server-health-<id>-<ts>.tar.gz         内部全量包（summary/health.json/report.html + 带内 raw/facts + 带外 phase-oob 全量）
#   server-health-summary-<id>-<ts>.zip    对外精简包（summary/health.json/report.html + evidence/ 只含 FAIL/WARN 引用文件，逐行脱敏）
#
# 职责边界（越界即返工）：
#   - 只做拼接、重新计数（五态）、渲染、打包；不改写上游 status、不重算规则。
#   - 带外 findings 原样并入，source 保持 redfish|oob-ipmi。
#   - 同一 id 两端都有：按"更严重者胜"（FAIL>WARN>PASS>INFO>SKIP）保留一条，title 标注两端来源，
#     summary 的「合并冲突」段显式列出 —— 绝不静默丢一条。
#   - 只有带外时 run.mode=bmc-only，summary/HTML 明确写"未做带内采集"，绝不假装带内 PASS。
#   - 计数口径与 lib/report.sh / lib/baseline.sh 一致；health.json 与 tests/fixtures/baseline/pre.json 逐字段同构
#     （字段名、嵌套、数字不加引号）。
#   - findings.tsv 列数错位 / 缺文件一律中文原因 + 退出码 2；不崩栈、不假绿。
#   - 退出码：0 无 FAIL；1 存在 FAIL；2 参数或运行错误。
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

    # 可选基线目录：<dir>/<machine_id>/*.json，取最新一份做对比
    [string]$BaselineDir = ''
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }

$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$script:PkgRoot = Split-Path -Parent (Split-Path -Parent $PSCommandPath)
$script:TemplatePath = Join-Path (Join-Path $script:PkgRoot 'share') 'report.tpl'
$script:VersionFile = Join-Path $script:PkgRoot 'VERSION'
$script:SensitivePattern = '(?i)password|passwd|token|secret|authorization|private[ _-]?key|psk'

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

# Get-BaselineRank：基线对比用（FAIL 4 → SKIP 0，越大越差）
function Get-BaselineRank {
    param([string]$Status)
    if ($Status -ceq 'FAIL') { return 4 }
    if ($Status -ceq 'WARN') { return 3 }
    if ($Status -ceq 'PASS') { return 2 }
    if ($Status -ceq 'INFO') { return 1 }
    if ($Status -ceq 'SKIP') { return 0 }
    return 1
}

# Protect-Text <文本>：命中敏感词就把整个字段替换成脱敏标记（宁可丢证据，不可泄口令）
function Protect-Text {
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return $Text }
    if ($Text -match $script:SensitivePattern) {
        return '（已脱敏：本字段命中敏感词 password/token/secret/authorization，原内容已移除）'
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

# Read-FindingsTsv <路径> <来源标签>：严格校验列数（不足 11 列直接报错，绝不带着错位继续跑）
#   超列（>11）与 lib/report.sh 同口径：多出来的列并入 actual —— 现场偶发未被采集层压平的制表符
function Read-FindingsTsv {
    param([string]$Path, [string]$Label)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw ('{0} 缺少 findings.tsv（期望路径：{1}）' -f $Label, $Path)
    }

    $list = New-Object System.Collections.Generic.List[object]
    $lines = Read-Lines $Path
    $no = 0
    foreach ($line in $lines) {
        $no++
        if ($line.Trim() -eq '') { continue }
        $cols = @($line -split "`t")
        $count = $cols.Count
        if ($count -lt 11) {
            throw ('{0} 的 findings.tsv 第 {1} 行只有 {2} 列：契约固定 11 列（id status severity title actual expected evidence impact hint runbook source），列数错位会把字段读串，已停止合并（未产出任何报告）' -f $Label, $no, $count)
        }
        if ($count -gt 11) {
            $extra = $count - 11
            $fixed = New-Object System.Collections.Generic.List[string]
            for ($i = 0; $i -lt 4; $i++) { [void]$fixed.Add($cols[$i]) }
            $merged = @($cols[4..(4 + $extra)]) -join ' '
            [void]$fixed.Add($merged)
            for ($i = 5 + $extra; $i -lt $count; $i++) { [void]$fixed.Add($cols[$i]) }
            $cols = $fixed.ToArray()
        }

        $vals = New-Object System.Collections.Generic.List[string]
        foreach ($c in $cols) { [void]$vals.Add($c.Trim()) }
        if ($vals[0] -eq '') { continue }

        $status = $vals[1]
        if ($status -ne 'PASS' -and $status -ne 'WARN' -and $status -ne 'FAIL' -and $status -ne 'INFO' -and $status -ne 'SKIP') {
            throw ('{0} 的 findings.tsv 第 {1} 行的状态 "{2}" 不在五态内（PASS/WARN/FAIL/INFO/SKIP），已停止合并' -f $Label, $no, $status)
        }

        [void]$list.Add([pscustomobject]@{
            Id       = $vals[0]
            Status   = $status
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
# 合并（带内 + 带外；同 id 严重者胜，来源写进 title）
# ---------------------------------------------------------------------------

function Merge-Findings {
    param($InBand, $Oob)

    $all = New-Object System.Collections.Generic.List[object]
    foreach ($f in @($InBand)) {
        if ($null -eq $f) { continue }
        [void]$all.Add([pscustomobject]@{ Finding = $f; Side = 'in-band' })
    }
    foreach ($f in @($Oob)) {
        if ($null -eq $f) { continue }
        [void]$all.Add([pscustomobject]@{ Finding = $f; Side = 'oob' })
    }

    $order = New-Object System.Collections.Generic.List[string]
    $groups = @{}
    foreach ($a in $all) {
        $id = $a.Finding.Id
        if (-not $groups.ContainsKey($id)) {
            $groups[$id] = New-Object System.Collections.Generic.List[object]
            [void]$order.Add($id)
        }
        [void]$groups[$id].Add($a)
    }

    $merged = New-Object System.Collections.Generic.List[object]
    foreach ($id in $order) {
        $items = $groups[$id]
        $winner = $items[0].Finding
        foreach ($it in $items) {
            if ((Get-StatusRank $it.Finding.Status) -lt (Get-StatusRank $winner.Status)) {
                $winner = $it.Finding
            }
        }
        if ($items.Count -gt 1) {
            $parts = New-Object System.Collections.Generic.List[string]
            foreach ($it in $items) {
                $sideLabel = '带内'
                if ($it.Side -eq 'oob') { $sideLabel = '带外' }
                $src = $it.Finding.Source
                if ([string]::IsNullOrWhiteSpace($src)) {
                    if ($it.Side -eq 'oob') { $src = 'oob' } else { $src = 'in-band' }
                }
                [void]$parts.Add(('{0} {1}（{2}）' -f $sideLabel, $it.Finding.Status, $src))
            }
            $winner.Title = $winner.Title + ('（合并来源：{0}；按最严重者保留）' -f ($parts -join ' / '))
            [void]$script:Conflicts.Add(('{0}：{1} → 保留 {2}' -f $id, ($parts -join ' / '), $winner.Status))
        }
        [void]$merged.Add($winner)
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

# Get-Verdict → 总判定（FAIL > WARN > PASS）
function Get-Verdict {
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

    $osTsv = ''
    $osId = Get-MapValue $InBandEnv 'os.id'
    $osVer = Get-MapValue $InBandEnv 'os.version'
    if ($osId -ne '' -and $osVer -ne '') { $osTsv = $osId + ' ' + $osVer }
    elseif ($osVer -ne '') { $osTsv = $osVer }
    else { $osTsv = $osId }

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

# Get-RawLine <目录> <标签> → "带内原始证据：N 个文件，合计 X MB"
function Get-RawLine {
    param([string]$Dir, [string]$Label)
    if ($Dir -eq '' -or -not (Test-Path -LiteralPath $Dir -PathType Container)) {
        return ($Label + '原始证据：无 raw 目录（本档无原始输出）')
    }
    $files = @(Get-ChildItem -LiteralPath $Dir -Recurse -File -Force -ErrorAction SilentlyContinue)
    $bytes = ($files | Measure-Object -Property Length -Sum).Sum
    if ($null -eq $bytes) { $bytes = 0 }
    $mb = '{0:N1}' -f ([double]$bytes / 1MB)
    return ('{0}原始证据：{1} 个文件，合计 {2} MB（内部包含全量；对外包只带 FAIL/WARN 引用文件）' -f $Label, $files.Count, $mb)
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

    $o = New-Object System.Collections.Generic.List[string]
    [void]$o.Add('================ 服务器健康巡检摘要 ================')
    [void]$o.Add('生成时间：' + [DateTimeOffset]::Now.ToString('yyyy-MM-ddTHH:mm:sszzz'))
    [void]$o.Add('机型：' + (Or-Default ([string]$script:EnvInfo['model'])) +
                 '    序列号：' + (Or-Default ([string]$script:EnvInfo['serial'])) +
                 '    主机名：' + (Or-Default ([string]$script:RunInfo['hostname'])) +
                 '（身份可信度：' + (Or-Default ([string]$script:RunInfo['id_quality']) 'unknown') + '）')
    [void]$o.Add('运行：阶段 ' + [string]$script:RunInfo['phase'] + ' / 模式 ' + [string]$script:RunInfo['mode'] +
                 ' / 耗时 ' + [string]([int]$script:RunInfo['duration_s']) + ' 秒 / 包版本 ' + $script:Version)
    if ($script:HasInBand -and $script:HasOob) {
        [void]$o.Add(('合并口径：带内 {0} 条 + 带外 {1} 条 → 同 id 去重后 {2} 条' -f $script:InBandCount, $script:OobCount, $total))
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
    if ($verdict -ceq 'FAIL') {
        [void]$o.Add(('说明：存在 {0} 项 FAIL，需按下方「证据」与「手册」逐项定位处理。' -f $nFail))
    } elseif ($verdict -ceq 'WARN') {
        [void]$o.Add(('说明：无 FAIL，存在 {0} 项 WARN，建议本批跟进（不阻塞上线）。' -f $nWarn))
    } else {
        [void]$o.Add('说明：无 FAIL / WARN，无异常。')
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
        [void]$o.Add('无异常：本档未发现 FAIL / WARN。')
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
    if ($script:BaselineDiffPath -ne '') {
        [void]$o.Add('基线对比：见同目录 diff.txt（' + $script:BaselineDiffSummary + '）')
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

function Get-HtmlMeta {
    $verdict = Get-Verdict
    $o = New-Object System.Collections.Generic.List[string]
    [void]$o.Add('<div class="meta">')
    [void]$o.Add('<span>总判定：<b class="v-' + $verdict + '">' + $verdict + '</b></span>')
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
    [void]$o.Add('<div class="kpi k-verdict"><div class="num v-' + $verdict + '">' + $verdict + '</div><div class="lbl">总判定</div></div>')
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
        [void]$o.Add('<tr class="empty"><td colspan="11">无异常：本档未发现任何判定项（数据源缺失的项会记为 SKIP 并写明原因）</td></tr>')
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
# 基线对比（可选；口径与 lib/baseline.sh 的 baseline_diff 一致：findings id→status、指标、版本）
# ---------------------------------------------------------------------------

# Find-LatestBaseline <基线目录> <machine_id> → 最新一份 json；没有返回 ''
function Find-LatestBaseline {
    param([string]$Dir, [string]$MachineId)
    if ($Dir -eq '' -or -not (Test-Path -LiteralPath $Dir -PathType Container)) { return '' }
    $sub = Join-Path $Dir (Get-SafeName $MachineId)
    if (-not (Test-Path -LiteralPath $sub -PathType Container)) { return '' }
    $files = @(Get-ChildItem -LiteralPath $sub -Filter '*.json' -File -ErrorAction SilentlyContinue | Sort-Object Name)
    if ($files.Count -eq 0) { return '' }
    return $files[$files.Count - 1].FullName
}

# Get-MetricValue <metrics 对象> <分组> <键> → 字符串值；没有返回 ''
function Get-MetricValue {
    param($Metrics, [string]$Group, [string]$Key)
    $g = Get-Prop $Metrics $Group
    if ($null -eq $g) { return '' }
    $p = $g.PSObject.Properties[$Key]
    if ($null -eq $p) { return '' }
    return ([string]$p.Value)
}

function Write-BaselineDiff {
    param([string]$BasePath, [string]$TargetPath, [string]$OutPath)

    $o = New-Object System.Collections.Generic.List[string]
    [void]$o.Add('== 基线差异 ==')
    [void]$o.Add('基线: ' + $BasePath)
    [void]$o.Add('本次: ' + $TargetPath)

    $base = $null
    $target = $null
    try { $base = (Read-Text $BasePath | ConvertFrom-Json) } catch { throw ('基线文件不是合法 JSON：' + $BasePath) }
    try { $target = (Read-Text $TargetPath | ConvertFrom-Json) } catch { throw ('本次 health.json 不是合法 JSON：' + $TargetPath) }

    $bStat = @{}
    $bOrder = New-Object System.Collections.Generic.List[string]
    foreach ($f in @(Get-Prop $base 'findings')) {
        if ($null -eq $f) { continue }
        $id = [string]$f.id
        if ($id -eq '') { continue }
        if (-not $bStat.ContainsKey($id)) { $bStat[$id] = [string]$f.status; [void]$bOrder.Add($id) }
    }
    $tStat = @{}
    $tOrder = New-Object System.Collections.Generic.List[string]
    foreach ($f in @(Get-Prop $target 'findings')) {
        if ($null -eq $f) { continue }
        $id = [string]$f.id
        if ($id -eq '') { continue }
        if (-not $tStat.ContainsKey($id)) { $tStat[$id] = [string]$f.status; [void]$tOrder.Add($id) }
    }

    $regress = 0
    [void]$o.Add('-- 判定变化 --')
    $chg = 0
    foreach ($id in $tOrder) {
        $s = $tStat[$id]
        if (-not $bStat.ContainsKey($id)) {
            [void]$o.Add(('新增：{0} {1}' -f $id, $s))
            $chg++
            if ($s -eq 'FAIL' -or $s -eq 'WARN') { $regress++ }
        } elseif ($bStat[$id] -ne $s) {
            if ((Get-BaselineRank $s) -gt (Get-BaselineRank $bStat[$id])) {
                [void]$o.Add(('退化：{0} {1} → {2}' -f $id, $bStat[$id], $s))
                $regress++
            } else {
                [void]$o.Add(('改善：{0} {1} → {2}' -f $id, $bStat[$id], $s))
            }
            $chg++
        }
    }
    foreach ($id in $bOrder) {
        if (-not $tStat.ContainsKey($id)) {
            [void]$o.Add(('消失：{0} {1}' -f $id, $bStat[$id]))
            $chg++
        }
    }
    if ($chg -eq 0) { [void]$o.Add('（无）') }

    [void]$o.Add('-- 指标变化 --')
    $mchg = 0
    $bMetrics = Get-Prop $base 'metrics'
    $tMetrics = Get-Prop $target 'metrics'
    foreach ($group in @('temps', 'fans', 'counters', 'smart', 'dmesg')) {
        $tGroup = Get-Prop $tMetrics $group
        if ($null -eq $tGroup) { continue }
        foreach ($p in $tGroup.PSObject.Properties) {
            $bv = Get-MetricValue $bMetrics $group $p.Name
            $tv = [string]$p.Value
            if ($bv -eq '') {
                [void]$o.Add(('指标新增：{0}/{1} {2}' -f $group, $p.Name, $tv))
                $mchg++
                continue
            }
            if ($bv -ceq $tv) { continue }
            if ($bv -match '^-?[0-9]+(\.[0-9]+)?$' -and $tv -match '^-?[0-9]+(\.[0-9]+)?$') {
                $upWord = '计数上升'
                if ($group -eq 'temps') { $upWord = '温度上升' }
                elseif ($group -eq 'fans') { $upWord = '转速上升' }
                elseif ($group -eq 'dmesg') { $upWord = '次数上升' }
                $downWord = '计数下降'
                if ($group -eq 'temps') { $downWord = '温度下降' }
                elseif ($group -eq 'fans') { $downWord = '转速下降' }
                elseif ($group -eq 'dmesg') { $downWord = '次数下降' }
                if ([double]$tv -gt [double]$bv) {
                    [void]$o.Add(('{0}：{1} {2} → {3}' -f $upWord, $p.Name, $bv, $tv))
                    if ($group -eq 'temps') { $regress++ }
                } else {
                    [void]$o.Add(('{0}：{1} {2} → {3}' -f $downWord, $p.Name, $bv, $tv))
                }
            } else {
                [void]$o.Add(('指标变更：{0}/{1} {2} → {3}' -f $group, $p.Name, $bv, $tv))
            }
            $mchg++
        }
        $bGroup = Get-Prop $bMetrics $group
        if ($null -eq $bGroup) { continue }
        foreach ($p in $bGroup.PSObject.Properties) {
            if ($null -eq (Get-Prop $tGroup $p.Name)) {
                [void]$o.Add(('指标消失：{0}/{1} {2}' -f $group, $p.Name, [string]$p.Value))
                $mchg++
            }
        }
    }
    if ($mchg -eq 0) { [void]$o.Add('（无）') }

    [void]$o.Add('-- 版本变化 --')
    $labels = [ordered]@{ model = '机型'; serial = '序列号'; bios = 'BIOS'; bmc = 'BMC'; os = '操作系统'; kernel = '内核'; arch = '架构'; secure_boot = 'SecureBoot' }
    $echg = 0
    foreach ($key in $labels.Keys) {
        $bv = Get-PropText (Get-Prop $base 'env') $key
        $tv = Get-PropText (Get-Prop $target 'env') $key
        if ($bv -eq '' -and $tv -eq '') { continue }
        if ($bv -eq '') { [void]$o.Add(('版本新增：{0} {1}' -f $labels[$key], $tv)); $echg++; continue }
        if ($tv -eq '') { [void]$o.Add(('版本消失：{0} {1}' -f $labels[$key], $bv)); $echg++; continue }
        if ($bv -cne $tv) {
            [void]$o.Add(('变更：{0} {1} → {2}' -f $labels[$key], $bv, $tv))
            $echg++
        }
    }
    if ($echg -eq 0) { [void]$o.Add('（无）') }

    [void]$o.Add('-- 结论 --')
    if ($regress -eq 0) {
        [void]$o.Add('无退化（判定与指标均未变差）')
    } else {
        [void]$o.Add(('检测到 {0} 项退化' -f $regress))
    }

    Save-Text $OutPath (($o -join "`n") + "`n")
    return ('检测到 ' + $regress + ' 项退化（判定变化 ' + $chg + ' 项 / 指标变化 ' + $mchg + ' 项）')
}

# ---------------------------------------------------------------------------
# 两档交付包
# ---------------------------------------------------------------------------

# Copy-DirectoryContent <源目录> <目标目录>：含隐藏文件全量复制
function Copy-DirectoryContent {
    param([string]$Source, [string]$Destination)
    if (-not (Test-Path -LiteralPath $Source -PathType Container)) { return }
    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    foreach ($item in (Get-ChildItem -LiteralPath $Source -Force)) {
        Copy-Item -LiteralPath $item.FullName -Destination $Destination -Recurse -Force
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

# Pack-Internal <临时目录> <归档路径>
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
            if (Test-Path -LiteralPath $p -PathType Container) { Copy-DirectoryContent $p (Join-Path $stage $sub) }
        }
        foreach ($name in @('env.tsv', 'findings.tsv', 'NEXT-STEPS.txt')) {
            $p = Join-Path $script:PhaseDir $name
            if (Test-Path -LiteralPath $p -PathType Leaf) { Copy-Item -LiteralPath $p -Destination (Join-Path $stage $name) -Force }
        }
    }
    if ($script:HasOob) {
        Copy-DirectoryContent $script:OobPhaseDir (Join-Path $stage 'phase-oob')
    }

    if ($script:TarExe -eq '') {
        $fallback = [IO.Path]::ChangeExtension($Archive, '.zip')
        Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $fallback -Force -ErrorAction Stop
        Write-Warn2 ('未找到 tar.exe（Windows 10 1803+ 自带）→ 内部全量包改为 zip：' + $fallback)
        return $fallback
    }
    $res = Invoke-TarGz -Archive $Archive -SourceDir $stage
    if (-not $res.Ok) {
        throw ('内部全量包打包失败（tar 退出异常）：' + $res.Reason)
    }
    return $Archive
}

# Pack-External <临时目录> <归档路径>
function Pack-External {
    param([string]$TempRoot, [string]$Archive)

    $stage = Join-Path $TempRoot 'external'
    $evDir = Join-Path $stage 'evidence'
    New-Item -ItemType Directory -Force -Path $evDir | Out-Null
    foreach ($name in (Get-ProductNames)) {
        $p = Join-Path $script:OutDir $name
        if (Test-Path -LiteralPath $p -PathType Leaf) { Copy-Item -LiteralPath $p -Destination $stage -Force }
    }

    $used = @{}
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
            $base = Split-Path -Leaf $pair.File
            $dest = Join-Path $evDir $base
            if ($used.ContainsKey($base)) {
                $dest = Join-Path $evDir (($no.ToString()) + '-' + $base)
                $no++
            }
            $used[$base] = $true
            Copy-SanitizedFile $src $dest
        }
    }
    if ($missing.Count -gt 0) {
        Write-Warn2 ('以下证据文件在带内/带外目录里都找不到（不中断打包，报告里仍保留路径）：' + ($missing -join '，'))
    }

    Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $Archive -Force -ErrorAction Stop
    return $Archive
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

$script:BaselineDiffPath = ''
$script:BaselineDiffSummary = ''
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
    Write-Info ('合并完成：带内 {0} 条 + 带外 {1} 条 → 同 id 去重后 {2} 条（冲突 {3} 项）' -f `
        $script:InBandCount, $script:OobCount, $script:Merged.Count, $script:Conflicts.Count)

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
    Set-RunMeta -Health $health -InBandEnv $inbandEnv -OobEnv $oobEnv
    Set-EnvMeta -Health $health -InBandEnv $inbandEnv -OobEnv $oobEnv
    Set-AssetsAndMetrics -Health $health

    # ---- 三件产物 ----
    $healthPath = Join-Path $script:OutDir 'health.json'
    Write-HealthJson $healthPath
    Write-Info ('已生成 health.json：' + $healthPath)

    # ---- 基线对比（可选） ----
    if ($BaselineDir -ne '') {
        if (-not (Test-Path -LiteralPath $BaselineDir -PathType Container)) {
            Write-Warn2 ('-BaselineDir 不存在，跳过基线对比：' + $BaselineDir)
        } else {
            $latest = Find-LatestBaseline $BaselineDir ([string]$script:RunInfo['machine_id'])
            if ($latest -eq '') {
                Write-Warn2 ('基线目录里没有该机（{0}）的历史 health.json，跳过基线对比：{1}' -f $script:RunInfo['machine_id'], $BaselineDir)
            } else {
                $diffPath = Join-Path $script:OutDir 'diff.txt'
                $script:BaselineDiffSummary = Write-BaselineDiff -BasePath $latest -TargetPath $healthPath -OutPath $diffPath
                $script:BaselineDiffPath = $diffPath
                Write-Info ('已生成 diff.txt：' + $diffPath)
            }
        }
    }

    Write-SummaryTxt (Join-Path $script:OutDir 'summary.txt')
    Write-ReportHtml (Join-Path $script:OutDir 'report.html')
    Write-Info '已生成 summary.txt 与 report.html'

    # ---- 两档交付包 ----
    $safeId = Get-SafeName ([string]$script:RunInfo['machine_id'])
    $ts = (Get-Date).ToString('yyyyMMdd-HHmmss')
    $script:TarExe = Resolve-TarExe
    $tmpRoot = Join-Path $env:TEMP ('sh-merge-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $tmpRoot | Out-Null
    try {
        if ($Mode -eq 'both' -or $Mode -eq 'internal') {
            $archive = Join-Path $script:OutDir ('server-health-' + $safeId + '-' + $ts + '.tar.gz')
            $made = Pack-Internal -TempRoot $tmpRoot -Archive $archive
            Write-Info ('内部全量包：' + $made)
        }
        if ($Mode -eq 'both' -or $Mode -eq 'external') {
            $zip = Join-Path $script:OutDir ('server-health-summary-' + $safeId + '-' + $ts + '.zip')
            $made = Pack-External -TempRoot $tmpRoot -Archive $zip
            Write-Info ('对外精简包：' + $made)
        }
    } finally {
        Remove-Item -LiteralPath $tmpRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    # ---- manifest.sha256（最后生成，覆盖全部产物） ----
    $manifest = Write-Manifest $script:OutDir
    Write-Info ('已生成 manifest.sha256：' + $manifest)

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
