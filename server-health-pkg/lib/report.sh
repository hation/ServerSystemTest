#!/usr/bin/env bash
# 报告层：summary.txt / health.json / report.html / manifest.sha256 / 两档交付包
# （设计 §7.3、§4.3；计划 Task 8）
#
# 输入（全部只读，不改采集结果）：
#   ${WORK:-$PWD}/findings.tsv   Task 7 的判定输出，固定 11 列 Tab 分隔：
#                                id status severity title actual expected evidence impact hint runbook source
#   ${WORK:-$PWD}/collectors.tsv 可选，3 列：name status reason（run.collectors 的来源）
#   $FACTS_DIR/*.tsv             env / platform / pci / ras / storage / net / nic / sw / bmc
#                                （env.tsv 缺失时退到 ${WORK:-$PWD}/env.tsv，兼容单独跑报告的场景）
#
# run 段元信息（编排层 export；缺省值见括号）：
#   SH_PHASE（pre） SH_MODE（inband） SH_STARTED_AT（ts_now） SH_DURATION_S（0）
#   machine_id / id_quality / hostname 一律取自 facts env.tsv（detect_env 写入），取不到留空。
#
# 产出：
#   report_summary <out.txt>   中文三段：总判定 / 关键 FAIL·WARN / 统计与资产
#   report_json    <out.json>  schema 与 tests/fixtures/baseline/pre.json **逐字段同构**
#                              （Task 9 的手写 awk diff 直接吃这份结构，多/少一个字段都会让它错位）
#   report_html    <out.html>  读 share/report.tpl 做占位符替换（自包含、无外链）
#   report_manifest <run_dir>  → <run_dir>/manifest.sha256（sha256 + 相对路径）
#   report_pack    <run_dir>   → 内部 server-health-<id>-<ts>.tar.gz（summary/health.json/report.html/raw/facts 全量）
#                               对外 server-health-summary-<id>-<ts>.zip（summary/health.json/report.html + evidence/）
#
# 约定与降级（写死，改需评审）：
#   - 运行时零依赖：不引 jq / python / yq；JSON 与 HTML 全部手写，字符串逐个过 json_escape。
#   - 路径一律加引号：现场 U 盘挂载点可能是 /mnt/My USB。
#   - HTML 模板占位符 **必须独占一行**（{{TITLE}} {{META}} {{KPI}} {{FINDINGS}} {{FOOTER}}）：
#     报告正文里可能含 `&`，用 ${var//pat/repl} 替换会被 bash 5.2 的 patsub_replacement 吃掉，
#     所以这里按行整体替换，正文原样 printf 输出。**占位符不能和标签同行**（否则整行被替换，
#     `<title>`/`<h1>` 标签会被一起吞掉），模板里一律让占位符单独成行。
#   - 状态五态：PASS / WARN / FAIL / INFO / SKIP；总判定取最差：有 FAIL→FAIL，有 WARN→WARN，否则 PASS。
#   - 判定结果缺失（findings.tsv 不存在/不可读）**不算通过**：summary 写明「判定结果缺失，本档无法给出
#     结论」并 log_err，report_summary 返回 1，report_pack 不产包、返回非 0（绝不把假绿做成交付物）。
#   - **0 行判定**（findings.tsv 存在但一条可用行都没有：WinPE 的 `: > findings.tsv`、复制不完整的
#     run 目录、判定层崩在中途）与"缺失"同档处理，理由同上：没有判定就不是"无异常"。
#   - 全部判定项被跳过（n_pass==n_fail==n_warn==0 且 n_skip>0）：结论不可用，提示以 root 重跑。
#   - findings 归一化时整体脱敏：title/actual/expected/evidence/impact/hint/runbook 命中敏感词就替换成
#     「（已脱敏：本字段命中敏感词）」（不整行删除，否则会破坏表格与 JSON 结构），口径与
#     windows/Merge-Health.ps1 的 Protect-Text 一致。
#   - 对外包只带 FAIL/WARN 引用的那些 raw（按相对路径保留子目录），复制前过 sanitize_text（脱敏二次兜底）；
#     内部包带 raw 全量原文（raw 本身已在采集层脱敏过一次）。
#   - 工具降级一律 log_warn 说明并继续，不让报告层把整轮巡检判失败：
#       tar 缺失 → 内部包退化为目录 <run>/pack/internal/；
#       zip 缺失或 zip 执行失败 → 对外包退化为目录 <run>/pack/external/ + 同名 tar.gz（便于外发）；
#       sha256sum/shasum/md5sum 都缺失 → manifest 只记录文件清单并注明无法校验。
#   - report_pack 发现 summary.txt / health.json / report.html 缺失时自己补生成（菜单 9「重新生成报告包」）；
#     打包前先清 <run>/pack/，并排除上一次的包与 manifest，避免"把自己打进内部包"。
#   - raw 总量超过上限：summary 只提示，裁剪由编排层（lib/live.sh 的 live_trim_raw）完成后写
#     <phase>/summary-raw-trim.txt，report_summary 负责把该段整段拼进 summary。
#   - SH_RAW_LIMIT_MB 非数字时按 200 处理（0 是合法值，测试与编排层用它强制触发裁剪）。

SH_RAW_LIMIT_MB=${SH_RAW_LIMIT_MB:-200}

# 敏感词表唯一来源是 lib/common.sh（本文件**不再复制一份**：两处词表漂移＝某处漏脱敏）
if ! declare -F sanitize_pattern >/dev/null 2>&1; then
  # shellcheck source=common.sh
  . "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
fi
SH_SANITIZE_PATTERN=${SH_SANITIZE_PATTERN:-$(sanitize_pattern)}

# _report_raw_limit → 校验过的上限（非数字一律回退 200；0 合法）
_report_raw_limit() {
  local v=${SH_RAW_LIMIT_MB:-200}
  case "$v" in
    '' | *[!0-9]*) v=200 ;;
  esac
  printf '%s' "$v"
}

# ---------------------------------------------------------------- 基础取值

# _report_work_dir → findings.tsv / collectors.tsv 所在目录
_report_work_dir() {
  printf '%s' "${WORK:-$PWD}"
}

_report_findings_file() {
  printf '%s/findings.tsv' "$(_report_work_dir)"
}

# _report_env_file → env.tsv 路径（优先 $FACTS_DIR，退到 work 目录，再退到 work/facts）；都没有返回 1
_report_env_file() {
  if [ -n "${FACTS_DIR:-}" ] && [ -r "$FACTS_DIR/env.tsv" ]; then
    printf '%s' "$FACTS_DIR/env.tsv"
    return 0
  fi
  local w
  w=$(_report_work_dir)
  if [ -r "$w/env.tsv" ]; then
    printf '%s' "$w/env.tsv"
    return 0
  fi
  local p
  p=$(_report_phase_dir "$w")
  if [ -r "$p/facts/env.tsv" ]; then
    printf '%s' "$p/facts/env.tsv"
    return 0
  fi
  return 1
}

# _report_env_get <key> → env.tsv 里该 key 的第一行值；没有则空串（恒返回 0）
_report_env_get() {
  local key=${1-}
  local f
  if ! f=$(_report_env_file); then
    return 0
  fi
  SH_ENV_KEY=$key awk -F'\t' \
    'BEGIN { k = ENVIRON["SH_ENV_KEY"] } $1 == k { print $2; exit }' "$f"
}

# _report_phase_dir <run_dir> → 本次运行的产物目录（phase-post > phase-pre > run 本身）
_report_phase_dir() {
  local run=${1-}
  if [ -d "$run/phase-post" ]; then
    printf '%s' "$run/phase-post"
  elif [ -d "$run/phase-pre" ]; then
    printf '%s' "$run/phase-pre"
  else
    printf '%s' "$run"
  fi
}

# _report_safe_name <str> → 只留 [A-Za-z0-9._-]（SN / 占位串可能带空格、斜杠）
_report_safe_name() {
  local s=${1-}
  s=${s//[^A-Za-z0-9._-]/_}
  case "$s" in
    '' | '.' | '..') s='unknown' ;;
  esac
  printf '%s' "$s"
}

# _report_run_id [phase_dir] → 用于包文件名的机器标识（env.tsv → health.json → hostname → unknown）
_report_run_id() {
  local phase=${1-}
  if [ -z "$phase" ]; then
    phase=$(_report_phase_dir "$(_report_work_dir)")
  fi

  local id
  id=$(_report_env_get machine_id)
  if [ -z "$id" ] && [ -r "$phase/facts/env.tsv" ]; then
    id=$(SH_ENV_KEY=machine_id awk -F'\t' \
      'BEGIN { k = ENVIRON["SH_ENV_KEY"] } $1 == k { print $2; exit }' "$phase/facts/env.tsv")
  fi
  if [ -z "$id" ] && [ -r "$phase/health.json" ]; then
    id=$(awk '
      BEGIN { RS = "\001" }
      {
        t = $0
        gsub(/[\r\n\t]+/, " ", t)
        if (match(t, /"machine_id"[ ]*:[ ]*"[^"]*"/)) {
          s = substr(t, RSTART, RLENGTH)
          sub(/^"[^"]*"[ ]*:[ ]*"/, "", s)
          sub(/"$/, "", s)
          print s
        }
      }
    ' "$phase/health.json")
  fi
  if [ -z "$id" ]; then
    id=$(hostname 2>/dev/null || true)
  fi
  if [ -z "$id" ]; then
    id='unknown'
  fi
  _report_safe_name "$id"
}

# ---------------------------------------------------------------- findings 归一化

# _report_findings_readable：findings.tsv 存在且可读 → 0；缺失/不可读 → 1
_report_findings_readable() {
  [ -r "$(_report_findings_file)" ]
}

# _report_findings_usable：判定结果可用（文件可读 **且** 归一化后至少 1 条）→ 0
#   0 行 findings 与"文件缺失"同一档：都没有判定可写，不能落成 PASS／无异常。
_report_findings_usable() {
  _report_findings_readable || return 1
  [ "$(_report_total)" -gt 0 ]
}

# _report_findings_missing_note → 判定不可用的统一说明（缺失 / 不可读 / 0 行共用一句结论）
_report_findings_missing_note() {
  if ! _report_findings_readable; then
    printf '判定结果缺失，本档无法给出结论。'
  else
    printf '判定结果缺失（findings.tsv 里没有任何一条可用判定），本档无法给出结论。'
  fi
}

# _report_findings_norm：把 findings.tsv 归一成**恰好 11 列**（缺列补空），去 CR、去首尾空白、
#   丢掉 id 为空的行。
#
# 校验口径（与 windows/Merge-Health.ps1 一致，改需评审）：
#   - 状态必须 ∈ 五态、列数必须 ≥ 11，否则**丢弃该行**并在 stderr 说明（绝不带着错位继续统计，
#     否则各状态计数会自相矛盾且与 Windows 侧行为相反）。
#   - 超列（>11）以**第 2 列（状态）为锚点**重排：允许多余制表符落在 id 里（此时状态右移 k 列，
#     k 取"该列 ∈ 五态且其后至少还有 9 列"的第一个偏移）。多余列并入 evidence（第 7 列）——
#     它是契约里唯一的多项列（`文件:行号,文件:行号`），用逗号连接，这样证据路径不会因错位而丢失；
#     若并入 evidence 后不像路径（说明多余列其实落在 actual 的命令原文里），则退回归并 actual（第 5 列）。
#   - 脱敏：title/actual/expected/evidence/impact/hint/runbook 命中敏感词时整体替换成
#     「（已脱敏：本字段命中敏感词）」，并在 stderr 说明。
_report_findings_norm() {
  local f
  f=$(_report_findings_file)
  if [ ! -r "$f" ]; then
    return 0
  fi
  SH_SANITIZE_PATTERN="$SH_SANITIZE_PATTERN" awk -F'\t' '
    BEGIN { pat = ENVIRON["SH_SANITIZE_PATTERN"] }
    function is_status(s) {
      return (s == "PASS" || s == "WARN" || s == "FAIL" || s == "INFO" || s == "SKIP")
    }
    # 11 列里某列在多列布局下的取值：多余的列并入 fld（第 fld 列与其后 surplus 列合并）
    function mappos(i, fld, p, surplus) {
      return (i > fld) ? p + (i - 2) + surplus : p + (i - 2)
    }
    function mapval(i, fld, p, surplus,   pos, j, s, sep) {
      pos = mappos(i, fld, p, surplus)
      if (i != fld || surplus <= 0) return $pos
      sep = (fld == 7) ? "," : " "
      s = $pos
      for (j = 1; j <= surplus; j++) s = s sep $(pos + j)
      return s
    }
    # evidence 单元格是否"整格都是证据路径"（`路径` 或 `路径:行号`，逗号/分号分隔）
    function all_pathlike(s,   n, a, i, t) {
      n = split(s, a, /[,;]/)
      if (n < 1) return 0
      for (i = 1; i <= n; i++) {
        t = a[i]
        sub(/^[ ]+/, "", t)
        sub(/[ ]+$/, "", t)
        if (t == "") return 0
        if (t !~ /^[^ ]+:[0-9][0-9-]*$/ && t !~ /^[^ ]+\//) return 0
      }
      return 1
    }
    function redact(s, idx) {
      if (tolower(s) ~ pat) {
        printf "[WARN] findings.tsv 第 %d 行第 %d 列命中敏感词，已脱敏（整体替换该字段，不删除整行，避免破坏结构与计数）\n", NR, idx \
          > "/dev/stderr"
        return "（已脱敏：本字段命中敏感词）"
      }
      return s
    }
    {
      n = NF
      # 锚点：第 2 列是状态；若状态前的 id 里混了制表符，状态会右移 k 列
      p = 0
      for (k = 0; k <= n - 11; k++) {
        if (is_status($(2 + k)) && (n - (2 + k) >= 9)) { p = 2 + k; break }
      }
      if (p == 0) {
        if (n < 11) {
          printf "[WARN] findings.tsv 丢弃第 %d 行：列数不足（%d 列 < 11 列）\n", NR, n > "/dev/stderr"
        } else {
          printf "[WARN] findings.tsv 丢弃第 %d 行：状态非法（第 2 列起找不到 PASS/WARN/FAIL/INFO/SKIP）\n", NR \
            > "/dev/stderr"
        }
        next
      }

      surplus = n - p - 9
      fld = 5
      if (surplus > 0 && all_pathlike(mapval(7, 7, p, surplus))) {
        fld = 7
      }
      if (surplus > 0) {
        printf "[WARN] findings.tsv 第 %d 行有 %d 个多余列（共 %d 列），按第 2 列锚点重排：多余列并入第 %d 列（%s）\n", \
          NR, surplus, n, fld, (fld == 7 ? "evidence" : "actual") > "/dev/stderr"
      }

      for (i = 1; i <= 11; i++) v[i] = ""
      id = $1
      for (i = 2; i < p; i++) id = id " " $i
      v[1] = id
      v[2] = $p
      for (i = 3; i <= 11; i++) v[i] = mapval(i, fld, p, surplus)

      for (i = 1; i <= 11; i++) {
        gsub(/\r/, " ", v[i])
        sub(/^[ ]+/, "", v[i])
        sub(/[ ]+$/, "", v[i])
      }
      if (v[1] == "") next
      for (i = 4; i <= 10; i++) v[i] = redact(v[i], i)
      line = v[1]
      for (i = 2; i <= 11; i++) line = line "\t" v[i]
      print line
    }
  ' "$f"
}

# _report_findings_sorted：按 状态（FAIL→WARN→PASS→INFO→SKIP）、级别（P0..P3）、id 稳定排序
_report_findings_sorted() {
  _report_findings_norm | awk -F'\t' '
    function srank(s) {
      if (s == "FAIL") return 0
      if (s == "WARN") return 1
      if (s == "PASS") return 2
      if (s == "INFO") return 3
      if (s == "SKIP") return 4
      return 5
    }
    function vrank(s) {
      if (s == "P0") return 0
      if (s == "P1") return 1
      if (s == "P2") return 2
      if (s == "P3") return 3
      return 4
    }
    {
      n++
      rec[n] = $0
      a[n] = srank($2)
      b[n] = vrank($3)
      c[n] = $1
    }
    END {
      for (i = 2; i <= n; i++) {
        r = rec[i]; x = a[i]; y = b[i]; z = c[i]
        j = i - 1
        while (j >= 1 && (a[j] > x || (a[j] == x && (b[j] > y || (b[j] == y && c[j] > z))))) {
          rec[j + 1] = rec[j]; a[j + 1] = a[j]; b[j + 1] = b[j]; c[j + 1] = c[j]
          j--
        }
        rec[j + 1] = r; a[j + 1] = x; b[j + 1] = y; c[j + 1] = z
      }
      for (i = 1; i <= n; i++) print rec[i]
    }
  '
}

# _report_key_findings：只留 FAIL / WARN（关键段），已排序
_report_key_findings() {
  _report_findings_sorted | awk -F'\t' '$2 == "FAIL" || $2 == "WARN"'
}

# _report_status_count <STATUS> → 该状态的条数
_report_status_count() {
  local want=${1-}
  _report_findings_norm | awk -F'\t' -v s="$want" '$2 == s { c++ } END { print c + 0 }'
}

# _report_total → 全部 finding 条数
_report_total() {
  _report_findings_norm | awk -F'\t' 'END { print NR + 0 }'
}

# _report_collectors：collectors.tsv 归一成 3 列（缺列补空）
_report_collectors() {
  local f
  f="$(_report_work_dir)/collectors.tsv"
  if [ ! -r "$f" ]; then
    return 0
  fi
  awk -F'\t' '
    {
      n = NF
      for (i = 1; i <= 3; i++) v[i] = ""
      for (i = 1; i <= 3 && i <= n; i++) v[i] = $i
      for (i = 4; i <= n; i++) v[3] = v[3] " " $i
      gsub(/\r/, " ", v[3])
      if (v[1] == "") next
      print v[1] "\t" v[2] "\t" v[3]
    }
  ' "$f"
}

# _report_skip_findings：SKIP 项（必须写原因：原因落在 actual 列）
_report_skip_findings() {
  _report_findings_sorted | awk -F'\t' '$2 == "SKIP"'
}

# ---------------------------------------------------------------- 资产与指标（只读 facts）

# _report_asset_list <pci|netdev|disks|cpus|dimms>：逐行输出人读文本
_report_asset_list() {
  local what=${1-}
  local d=${FACTS_DIR:-}
  case "$what" in
    netdev)
      [ -r "$d/net.tsv" ] || return 0
      awk -F'\t' '
        $1 ~ /^net\..*\.operstate$/ {
          n = $1
          sub(/^net\./, "", n)
          sub(/\.operstate$/, "", n)
          if (!(n in seen)) { seen[n] = 1; print n }
        }
      ' "$d/net.tsv"
      ;;
    disks)
      [ -r "$d/storage.tsv" ] || return 0
      awk -F'\t' '
        $1 ~ /^storage\.disk\..*\.size_gb$/ {
          dev = $1
          sub(/^storage\.disk\./, "", dev)
          sub(/\.size_gb$/, "", dev)
          if (!(dev in seen)) { seen[dev] = 1; order[++n] = dev }
          size[dev] = $2
          next
        }
        $1 ~ /^storage\.disk\..*\.model$/ {
          dev = $1
          sub(/^storage\.disk\./, "", dev)
          sub(/\.model$/, "", dev)
          model[dev] = $2
        }
        END {
          for (i = 1; i <= n; i++) {
            dev = order[i]
            line = dev " " size[dev] "GB"
            if (model[dev] != "") line = line " " model[dev]
            print line
          }
        }
      ' "$d/storage.tsv"
      ;;
    cpus)
      [ -r "$d/platform.tsv" ] || return 0
      local cnt model
      cnt=$(awk -F'\t' '$1 == "platform.cpu.count" { print $2; exit }' "$d/platform.tsv")
      model=$(awk -F'\t' '$1 == "platform.cpu.model" { print $2; exit }' "$d/platform.tsv")
      case "$cnt" in
        '' | *[!0-9]*) return 0 ;;
      esac
      local i=0
      while [ "$i" -lt "$cnt" ]; do
        if [ -n "$model" ]; then
          printf 'CPU%s %s\n' "$i" "$model"
        else
          printf 'CPU%s\n' "$i"
        fi
        i=$((i + 1))
      done
      ;;
    dimms)
      [ -r "$d/platform.tsv" ] || return 0
      awk -F'\t' '
        $1 == "platform.dimm.size_mb" { i++; printf "DIMM%s %sMB\n", i, $2 }
      ' "$d/platform.tsv"
      ;;
    pci)
      # 同一台机器上的 PCI 资产来自三处事实：网卡 BDF/驱动、PCIe 链路速率、HBA 型号。
      # 按首个字段（BDF 或 vendor:device）去重，保留首次出现的顺序。
      {
        if [ -r "$d/nic.tsv" ]; then
          awk -F'\t' '
            $1 ~ /^nic\..*\.driver$/ {
              b = $1
              sub(/^nic\./, "", b)
              sub(/\.driver$/, "", b)
              printf "%s %s\n", b, $2
            }
          ' "$d/nic.tsv"
        fi
        if [ -r "$d/pci.tsv" ]; then
          awk -F'\t' '
            $1 ~ /^pci\..*\.link_speed$/ {
              b = $1
              sub(/^pci\./, "", b)
              sub(/\.link_speed$/, "", b)
              speed[b] = $2
              if (!(b in seen)) { seen[b] = 1; order[++n] = b }
              next
            }
            $1 ~ /^pci\..*\.link_width$/ {
              b = $1
              sub(/^pci\./, "", b)
              sub(/\.link_width$/, "", b)
              width[b] = $2
            }
            END {
              for (i = 1; i <= n; i++) {
                b = order[i]
                line = b " " speed[b]
                if (width[b] != "") line = line " " width[b]
                print line
              }
            }
          ' "$d/pci.tsv"
        fi
        if [ -r "$d/storage.tsv" ]; then
          awk -F'\t' '
            $1 ~ /^storage\.hba\..*\.driver$/ {
              v = $1
              sub(/^storage\.hba\./, "", v)
              sub(/\.driver$/, "", v)
              printf "%s %s\n", v, $2
            }
          ' "$d/storage.tsv"
        fi
      } | awk '{
          if ($1 == "" || ($1 in seen)) next
          seen[$1] = 1
          print
        }'
      ;;
  esac
}

# _report_metric_rows <temps|fans|counters|smart|dmesg>：逐行输出 `<key>\t<value>`
_report_metric_rows() {
  local group=${1-}
  local d=${FACTS_DIR:-}
  case "$group" in
    temps)
      [ -r "$d/net.tsv" ] || return 0
      awk -F'\t' '
        $1 ~ /^net\..*\.module\.temp_c$/ {
          k = $1
          sub(/^net\./, "", k)
          sub(/\.module\.temp_c$/, "", k)
          printf "%s.module_temp_c\t%s\n", k, $2
        }
      ' "$d/net.tsv"
      ;;
    fans)
      # 带内没有风扇转速事实（BMC 传感器只到状态级），留空；带外片段可补
      return 0
      ;;
    counters)
      if [ -r "$d/ras.tsv" ]; then
        awk -F'\t' '
          function name(k) {
            if (k ~ /^ras\.edac\.mc[0-9]+\.ce$/) {
              sub(/^ras\.edac\./, "", k); sub(/\.ce$/, "", k); return "ras." k ".ce_count"
            }
            if (k ~ /^ras\.edac\.mc[0-9]+\.ue$/) {
              sub(/^ras\.edac\./, "", k); sub(/\.ue$/, "", k); return "ras." k ".ue_count"
            }
            if (k == "ras.mce.count") return "ras.mce_count"
            if (k == "ras.aer.fatal.count") return "ras.aer_fatal_count"
            if (k == "dmesg.oom.count") return "dmesg.oom_count"
            return ""
          }
          { nk = name($1); if (nk != "") printf "%s\t%s\n", nk, $2 }
        ' "$d/ras.tsv"
      fi
      if [ -r "$d/pci.tsv" ]; then
        awk -F'\t' '$1 == "pci.bar.no_space.count" { printf "pci.bar_no_space_count\t%s\n", $2 }' "$d/pci.tsv"
      fi
      ;;
    smart)
      [ -r "$d/storage.tsv" ] || return 0
      awk -F'\t' '
        $1 ~ /^storage\.smart\..*\.reallocated$/ {
          k = $1
          sub(/^storage\.smart\./, "", k)
          sub(/\.reallocated$/, "", k)
          printf "%s.reallocated\t%s\n", k, $2
        }
      ' "$d/storage.tsv"
      ;;
    dmesg)
      [ -r "$d/ras.tsv" ] || return 0
      awk -F'\t' '$1 == "dmesg.mlx5.health_fatal" { printf "mlx5_health_fatal\t%s\n", $2 }' "$d/ras.tsv"
      ;;
  esac
}

# _report_metric_count <group> → 该组指标条数
_report_metric_count() {
  _report_metric_rows "${1-}" | awk 'END { print NR + 0 }'
}

# _report_asset_count <asset> → 资产条数
_report_asset_count() {
  _report_asset_list "${1-}" | awk 'END { print NR + 0 }'
}

# ---------------------------------------------------------------- JSON 片段

# _report_jstr <str> → 带引号的 JSON 字符串
_report_jstr() {
  printf '"%s"' "$(json_escape "${1-}")"
}

# _report_jnum <str> → 数字原样，非数字退化成字符串（metrics 里可能混进非数值文本）
#   只有严格形如 `-?digits[.digits][e±digits]` 才算数字：`1-2`、`1.2.3` 这类"只含数字符号"的串
#   必须带引号输出，否则整份 health.json 非法（Windows 侧 ConvertFrom-Json 也会跟着失败）。
_report_jnum() {
  local v=${1-}
  if [[ $v =~ ^-?[0-9]+(\.[0-9]+)?([eE][-+]?[0-9]+)?$ ]]; then
    printf '%s' "$v"
  else
    _report_jstr "$v"
  fi
}

# _report_json_array：从 stdin 读多行，输出 JSON 字符串数组（无元素输出 []）
_report_json_array() {
  local first=1 line out='['
  while IFS= read -r line; do
    if [ -z "$line" ]; then
      continue
    fi
    if [ "$first" -eq 1 ]; then
      first=0
    else
      out+=', '
    fi
    out+=$(_report_jstr "$line")
  done
  out+=']'
  printf '%s' "$out"
}

# _report_json_metrics <group> → {"key": value, ...}（同 key 只留首次出现）
_report_json_metrics() {
  local first=1 key value out='{'
  while IFS=$'\t' read -r key value; do
    if [ -z "$key" ]; then
      continue
    fi
    if [ "$first" -eq 1 ]; then
      first=0
    else
      out+=', '
    fi
    out+=$(printf '%s: %s' "$(_report_jstr "$key")" "$(_report_jnum "$value")")
  done < <(_report_metric_rows "${1-}" | awk -F'\t' '!($1 in seen) { seen[$1] = 1; print }')
  out+='}'
  printf '%s' "$out"
}

# _report_evidence_json <evidence 单元格> → [{"file": "...", "lines": "..."}]（可多项）
#   占位符（空 / — / - / 无 / n/a）不算证据，输出 []，绝不编造证据路径
_report_evidence_json() {
  local cell=${1-}
  local out='[' first=1 tok file lines
  local IFS=',;'
  local -a parts=()
  read -r -a parts <<<"$cell"
  for tok in ${parts[@]+"${parts[@]}"}; do
    tok=${tok#"${tok%%[![:space:]]*}"}
    tok=${tok%"${tok##*[![:space:]]}"}
    case "$tok" in
      '' | '—' | '-' | '无' | 'n/a' | 'N/A') continue ;;
    esac
    case "$tok" in
      *:*) file=${tok%:*} ; lines=${tok##*:} ;;
      *) file=$tok ; lines='' ;;
    esac
    if [ "$first" -eq 1 ]; then
      first=0
    else
      out+=', '
    fi
    out+=$(printf '{"file": %s, "lines": %s}' "$(_report_jstr "$file")" "$(_report_jstr "$lines")")
  done
  unset IFS
  out+=']'
  printf '%s' "$out"
}

# ---------------------------------------------------------------- health.json

_report_json_body() {
  local mid iq host phase mode started dur tainted
  mid=$(_report_env_get machine_id)
  iq=$(_report_env_get id_quality)
  host=$(_report_env_get hostname)
  phase=${SH_PHASE:-pre}
  mode=${SH_MODE:-inband}
  started=${SH_STARTED_AT:-}
  if [ -z "$started" ]; then
    started=$(ts_now)
  fi
  dur=${SH_DURATION_S:-0}
  case "$dur" in
    '' | *[!0-9]*) dur=0 ;;
  esac
  if [ -z "$iq" ]; then
    iq='placeholder'
  fi

  printf '{\n'
  printf '  "schema_version": "1.0",\n'
  printf '  "tool": {"name": "server-health", "version": %s},\n' "$(_report_jstr "${SH_VERSION:-unknown}")"

  printf '  "run": {\n'
  printf '    "machine_id": %s,\n' "$(_report_jstr "$mid")"
  printf '    "id_quality": %s,\n' "$(_report_jstr "$iq")"
  printf '    "hostname": %s,\n' "$(_report_jstr "$host")"
  printf '    "phase": %s,\n' "$(_report_jstr "$phase")"
  printf '    "mode": %s,\n' "$(_report_jstr "$mode")"
  printf '    "started_at": %s,\n' "$(_report_jstr "$(_report_iso_ts "$started")")"
  printf '    "duration_s": %s,\n' "$dur"
  printf '    "collectors": ['
  local first=1 name st reason
  while IFS=$'\t' read -r name st reason; do
    if [ -z "$name" ]; then
      continue
    fi
    if [ "$first" -eq 1 ]; then
      printf '\n'
      first=0
    else
      printf ',\n'
    fi
    printf '      {"name": %s, "status": %s, "reason": %s}' \
      "$(_report_jstr "$name")" "$(_report_jstr "$st")" "$(_report_jstr "$reason")"
  done < <(_report_collectors)
  if [ "$first" -eq 1 ]; then
    printf ']\n'
  else
    printf '\n    ]\n'
  fi
  printf '  },\n'

  printf '  "env": {\n'
  printf '    "model": %s,\n' "$(_report_jstr "$(_report_env_get model)")"
  printf '    "serial": %s,\n' "$(_report_jstr "$(_report_env_get serial)")"
  printf '    "bios": %s,\n' "$(_report_jstr "$(_report_env_get bios.version)")"
  printf '    "bmc": %s,\n' "$(_report_jstr "$(_report_env_get bmc.version)")"
  printf '    "os": %s,\n' "$(_report_jstr "$(_report_os_text)")"
  printf '    "kernel": %s,\n' "$(_report_jstr "$(_report_env_get kernel)")"
  printf '    "arch": %s,\n' "$(_report_jstr "$(_report_env_get arch)")"
  printf '    "secure_boot": %s,\n' "$(_report_jstr "$(_report_env_get secure_boot)")"
  tainted=$(_report_env_get tainted)
  if [ -z "$tainted" ] || [ "$tainted" = "0" ]; then
    printf '    "tainted": []\n'
  else
    printf '    "tainted": [%s]\n' "$(_report_jstr "tainted=$tainted")"
  fi
  printf '  },\n'

  printf '  "summary": {"PASS": %s, "WARN": %s, "FAIL": %s, "INFO": %s, "SKIP": %s},\n' \
    "$(_report_status_count PASS)" "$(_report_status_count WARN)" "$(_report_status_count FAIL)" \
    "$(_report_status_count INFO)" "$(_report_status_count SKIP)"

  printf '  "findings": ['
  first=1
  local id status severity title actual expected evidence impact hint runbook source
  while IFS=$'\t' read -r id status severity title actual expected evidence impact hint runbook source; do
    if [ -z "$id" ]; then
      continue
    fi
    if [ "$first" -eq 1 ]; then
      printf '\n'
      first=0
    else
      printf ',\n'
    fi
    printf '    {\n'
    printf '      "id": %s,\n' "$(_report_jstr "$id")"
    printf '      "status": %s,\n' "$(_report_jstr "$status")"
    printf '      "severity": %s,\n' "$(_report_jstr "$severity")"
    printf '      "title": %s,\n' "$(_report_jstr "$title")"
    printf '      "actual": %s,\n' "$(_report_jstr "$actual")"
    printf '      "expected": %s,\n' "$(_report_jstr "$expected")"
    printf '      "evidence": %s,\n' "$(_report_evidence_json "$evidence")"
    printf '      "source": %s\n' "$(_report_jstr "$source")"
    printf '    }'
  done < <(_report_findings_norm)
  if [ "$first" -eq 1 ]; then
    printf '],\n'
  else
    printf '\n  ],\n'
  fi

  printf '  "assets": {\n'
  printf '    "pci": %s,\n' "$(_report_asset_list pci | _report_json_array)"
  printf '    "netdev": %s,\n' "$(_report_asset_list netdev | _report_json_array)"
  printf '    "disks": %s,\n' "$(_report_asset_list disks | _report_json_array)"
  printf '    "cpus": %s,\n' "$(_report_asset_list cpus | _report_json_array)"
  printf '    "dimms": %s\n' "$(_report_asset_list dimms | _report_json_array)"
  printf '  },\n'

  printf '  "metrics": {\n'
  printf '    "temps": %s,\n' "$(_report_json_metrics temps)"
  printf '    "fans": %s,\n' "$(_report_json_metrics fans)"
  printf '    "counters": %s,\n' "$(_report_json_metrics counters)"
  printf '    "smart": %s,\n' "$(_report_json_metrics smart)"
  printf '    "dmesg": %s\n' "$(_report_json_metrics dmesg)"
  printf '  }\n'
  printf '}\n'
}

# _report_os_text → "Ubuntu 24.04.1 LTS" 这类人读串
#   口径（与 Windows 侧一致）：优先 detect 层给出的 os.pretty_name；没有则拼 os.id + os.version
#   （真实链路只写 id/version，pretty_name 存在时才是完整的发行版名）。
_report_os_text() {
  local pretty id ver
  pretty=$(_report_env_get os.pretty_name)
  if [ -n "$pretty" ]; then
    printf '%s' "$pretty"
    return 0
  fi
  id=$(_report_env_get os.id)
  ver=$(_report_env_get os.version)
  if [ -n "$id" ] && [ -n "$ver" ]; then
    printf '%s %s' "$id" "$ver"
  elif [ -n "$ver" ]; then
    printf '%s' "$ver"
  else
    printf '%s' "$id"
  fi
}

report_json() {
  local out=${1-}
  if [ -z "$out" ]; then
    log_err "report_json 需要输出文件路径"
    return 1
  fi
  local dir
  dir=$(dirname "$out")
  if ! mkdir -p "$dir" 2>/dev/null; then
    log_err "无法创建 health.json 的输出目录: $dir"
    return 1
  fi
  if ! _report_json_body >"$out"; then
    log_err "写 health.json 失败: $out"
    return 1
  fi
  return 0
}

# ---------------------------------------------------------------- summary.txt

# _report_or_default <value> <占位>：空值统一显示「未知」
_report_or_default() {
  if [ -n "${1-}" ]; then
    printf '%s' "$1"
  else
    printf '%s' "${2:-未知}"
  fi
}

# _report_iso_ts <ts>：`+0800` → `+08:00`（health.json 夹具用的是带冒号的 ISO 8601 写法）
_report_iso_ts() {
  local ts=${1-}
  case "$ts" in
    *[+-][0-9][0-9][0-9][0-9]) printf '%s:%s' "${ts%??}" "${ts: -2}" ;;
    *) printf '%s' "$ts" ;;
  esac
}

# _report_strip_expected <str>：去掉规则层带过来的「期望：」前缀（标签/表头已写明「期望」）
_report_strip_expected() {
  local s=${1-}
  s=${s#期望：}
  s=${s#期望:}
  printf '%s' "$s"
}

# _report_collectors_line → "network ok / storage partial（eno2 链路抖动）"
_report_collectors_line() {
  local out='' first=1 name st reason
  while IFS=$'\t' read -r name st reason; do
    if [ -z "$name" ]; then
      continue
    fi
    if [ "$first" -eq 1 ]; then
      first=0
    else
      out+=' / '
    fi
    out+="$name ${st:-unknown}"
    if [ -n "$reason" ]; then
      out+="（$reason）"
    fi
  done < <(_report_collectors)
  if [ -z "$out" ]; then
    out='（无采集器记录）'
  fi
  printf '%s' "$out"
}

# _report_raw_line <phase_dir> → 原始证据体量说明（含上限提示）
_report_raw_line() {
  local phase=${1-}
  local raw="$phase/raw"
  local limit
  limit=$(_report_raw_limit)
  if [ ! -d "$raw" ]; then
    printf '原始证据：raw/ 未生成（本档无原始输出）\n'
    return 0
  fi
  local files kb mb
  files=$(find "$raw" -type f 2>/dev/null | wc -l | tr -d ' ')
  kb=$(du -sk "$raw" 2>/dev/null | awk '{ print $1 + 0 }')
  mb=$(awk -v k="${kb:-0}" 'BEGIN { printf "%.1f", k / 1024 }')
  printf '原始证据：raw/ 共 %s 个文件，合计 %s MB（上限 %s MB）\n' "$files" "$mb" "$limit"
  if [ "${kb:-0}" -gt $((limit * 1024)) ]; then
    printf '提示：raw 总量超过 %s MB 上限 —— 裁剪由编排层完成后在本节列明；\n' "$limit"
    printf '      报告层只读现场证据，不代做裁剪（两档交付包按裁剪后的内容打包）。\n'
  fi
}

# _report_verdict_note → 结论不可用的原因（空串 = 结论有效）
#   判定结果缺失（含 0 行）/ 全部判定项被跳过 时给出原因：这两种现场都不能写成 PASS／无异常。
_report_verdict_note() {
  if ! _report_findings_usable; then
    printf '%s' "$(_report_findings_missing_note)"
    return 0
  fi
  local n_pass n_warn n_fail n_skip
  n_pass=$(_report_status_count PASS)
  n_warn=$(_report_status_count WARN)
  n_fail=$(_report_status_count FAIL)
  n_skip=$(_report_status_count SKIP)
  if [ "$n_pass" -eq 0 ] && [ "$n_fail" -eq 0 ] && [ "$n_warn" -eq 0 ] && [ "$n_skip" -gt 0 ]; then
    printf '本档全部判定项被跳过（缺数据源/权限），结论不可用，请以 root 重跑。'
  fi
}

# _report_skip_note → SKIP>0 时的补充说明（「其中 N 项因缺数据源未判定」）；0 项时是空串
#   口径：结论只覆盖"已判定项"，SKIP 占比高时不允许把整机说成"无异常"。
_report_skip_note() {
  local n_skip
  n_skip=$(_report_status_count SKIP)
  if [ "$n_skip" -gt 0 ]; then
    printf '其中 %s 项因缺数据源未判定' "$n_skip"
  fi
}

_report_summary_body() {
  local work phase_dir
  work=$(_report_work_dir)
  phase_dir=$(_report_phase_dir "$work")

  local n_pass n_warn n_fail n_info n_skip key_total verdict note total
  n_pass=$(_report_status_count PASS)
  n_warn=$(_report_status_count WARN)
  n_fail=$(_report_status_count FAIL)
  n_info=$(_report_status_count INFO)
  n_skip=$(_report_status_count SKIP)
  total=$(_report_total)
  key_total=$((n_fail + n_warn))
  note=$(_report_verdict_note)
  if [ -n "$note" ]; then
    verdict='不可用'
  elif [ "$n_fail" -gt 0 ]; then
    verdict='FAIL'
  elif [ "$n_warn" -gt 0 ]; then
    verdict='WARN'
  else
    verdict='PASS'
  fi

  printf '================ 服务器健康巡检摘要 ================\n'
  printf '生成时间：%s\n' "$(ts_now)"
  printf '机型：%s    序列号：%s    主机名：%s（身份可信度：%s）\n' \
    "$(_report_or_default "$(_report_env_get model)")" \
    "$(_report_or_default "$(_report_env_get serial)")" \
    "$(_report_or_default "$(_report_env_get hostname)")" \
    "$(_report_or_default "$(_report_env_get id_quality)" 'unknown')"
  printf '运行：阶段 %s / 模式 %s / 耗时 %s 秒 / 包版本 %s\n' \
    "${SH_PHASE:-pre}" "${SH_MODE:-inband}" "${SH_DURATION_S:-0}" "${SH_VERSION:-unknown}"

  printf '\n== 一、总判定 ==\n'
  printf '总判定：%s\n' "$verdict"
  if [ -n "$note" ]; then
    printf '说明：%s\n' "$note"
  else
    case "$verdict" in
      FAIL)
        printf '说明：存在 %s 项 FAIL，需按下方「证据」与「手册」逐项定位处理。\n' "$n_fail"
        ;;
      WARN)
        printf '说明：无 FAIL，存在 %s 项 WARN，建议本批跟进（不阻塞上线）。\n' "$n_warn"
        ;;
      *)
        # "无异常"只允许在没有任何 SKIP 时说：有 SKIP 就只覆盖"已判定项"，不给整机背书
        if [ "$n_skip" -gt 0 ]; then
          printf '说明：无 FAIL / WARN；%s（见第三段「跳过项」），结论仅覆盖已判定项。\n' "$(_report_skip_note)"
        else
          printf '说明：无 FAIL / WARN，无异常。\n'
        fi
        ;;
    esac
  fi
  printf '状态统计：PASS %s / WARN %s / FAIL %s / INFO %s / SKIP %s（共 %s 项）\n' \
    "$n_pass" "$n_warn" "$n_fail" "$n_info" "$n_skip" "$total"

  printf '\n== 二、关键 FAIL 与 WARN（按严重度排序，共 %s 项）==\n' "$key_total"
  if [ "$key_total" -eq 0 ]; then
    if [ -n "$note" ]; then
      printf '无关键项：本档没有可比对的判定结果（见「一、总判定」）。\n'
    elif [ "$n_skip" -gt 0 ] && [ "$total" -eq "$n_skip" ]; then
      printf '无有效判定项（全部被跳过）。\n'
    elif [ "$n_skip" -gt 0 ]; then
      printf '无 FAIL / WARN：本档未发现 FAIL / WARN；%s（见第三段）。\n' "$(_report_skip_note)"
    else
      printf '无异常：本档未发现 FAIL / WARN。\n'
    fi
  else
    local idx=0 id status severity title actual expected evidence impact hint runbook source
    while IFS=$'\t' read -r id status severity title actual expected evidence impact hint runbook source; do
      if [ -z "$id" ]; then
        continue
      fi
      idx=$((idx + 1))
      printf '[%s] %s  %s %s  %s\n' "$idx" "$id" "$status" "${severity:---}" "${title:-（无标题）}"
      printf '    实际：%s\n' "$(_report_or_default "$actual" '—')"
      printf '    期望：%s\n' "$(_report_or_default "$(_report_strip_expected "$expected")" '—')"
      printf '    证据：%s\n' "$(_report_or_default "$evidence" '（无证据路径）')"
      printf '    影响：%s\n' "$(_report_or_default "$impact" '—')"
      printf '    建议：%s\n' "$(_report_or_default "$hint" '—')"
      printf '    手册：%s\n' "$(_report_or_default "$runbook" '—')"
      printf '    来源：%s\n' "$(_report_or_default "$source" 'in-band')"
    done < <(_report_key_findings)
  fi

  printf '\n== 三、统计与资产 ==\n'
  printf '采集器：%s\n' "$(_report_collectors_line)"

  local skip_total
  skip_total=$(_report_status_count SKIP)
  if [ "$skip_total" -eq 0 ]; then
    printf '跳过项（SKIP，缺数据源）：无\n'
  else
    printf '跳过项（SKIP，缺数据源，共 %s 项）：\n' "$skip_total"
    local sid stitle sactual
    while IFS=$'\t' read -r sid _ _ stitle sactual _ _ _ _ _ _; do
      if [ -z "$sid" ]; then
        continue
      fi
      printf '    - %s %s：%s\n' "$sid" "${stitle:-—}" "$(_report_or_default "$sactual" '未记录原因')"
    done < <(_report_skip_findings)
  fi

  printf '环境：OS %s / 内核 %s / 架构 %s\n' \
    "$(_report_or_default "$(_report_os_text)")" \
    "$(_report_or_default "$(_report_env_get kernel)")" \
    "$(_report_or_default "$(_report_env_get arch)")"
  printf '      BIOS %s / BMC %s / SecureBoot %s\n' \
    "$(_report_or_default "$(_report_env_get bios.version)")" \
    "$(_report_or_default "$(_report_env_get bmc.version)")" \
    "$(_report_or_default "$(_report_env_get secure_boot)")"
  printf '资产：PCI %s 项 / 网口 %s 个 / 磁盘 %s 块 / CPU %s 路 / DIMM %s 条\n' \
    "$(_report_asset_count pci)" "$(_report_asset_count netdev)" "$(_report_asset_count disks)" \
    "$(_report_asset_count cpus)" "$(_report_asset_count dimms)"
  printf '指标：温度 %s 项 / 风扇 %s 项 / 计数器 %s 项 / SMART %s 项 / dmesg 签名 %s 项\n' \
    "$(_report_metric_count temps)" "$(_report_metric_count fans)" "$(_report_metric_count counters)" \
    "$(_report_metric_count smart)" "$(_report_metric_count dmesg)"
  _report_raw_line "$phase_dir"
  printf '交付包：内部全量 server-health-*.tar.gz（raw 全量）/ 对外 server-health-summary-*.zip（含 evidence/）；\n'
  printf '        目标机没有 zip 命令或 zip 打包失败时，对外包退化为同名 .tar.gz（内容相同）。\n'

  # raw 裁剪由编排层（live_trim_raw）完成后写 summary-raw-trim.txt，本层只负责整段拼接
  local trim_notice="$phase_dir/summary-raw-trim.txt"
  if [ -s "$trim_notice" ]; then
    printf '\n'
    cat "$trim_notice" 2>/dev/null || true
  fi
}

report_summary() {
  local out=${1-}
  if [ -z "$out" ]; then
    log_err "report_summary 需要输出文件路径"
    return 1
  fi
  local dir
  dir=$(dirname "$out")
  if ! mkdir -p "$dir" 2>/dev/null; then
    log_err "无法创建 summary 的输出目录: $dir"
    return 1
  fi
  # 判定结果缺失（文件不可读 / 0 行判定）：绝不输出"PASS／无异常"（宁可显式报缺失，也不给假绿结论）
  if ! _report_findings_usable; then
    log_err "本档无法给出结论：$(_report_findings_missing_note)（$(_report_findings_file)）"
    _report_summary_missing >"$out" || {
      log_err "写 summary 失败: $out"
      return 1
    }
    return 1
  fi
  if ! _report_summary_body >"$out"; then
    log_err "写 summary 失败: $out"
    return 1
  fi
  return 0
}

# _report_summary_missing：判定结果缺失时的 summary 正文（只说明缺失，不给任何结论）
_report_summary_missing() {
  printf '================ 服务器健康巡检摘要 ================\n'
  printf '生成时间：%s\n' "$(ts_now)"
  printf '机型：%s    序列号：%s    主机名：%s（身份可信度：%s）\n' \
    "$(_report_or_default "$(_report_env_get model)")" \
    "$(_report_or_default "$(_report_env_get serial)")" \
    "$(_report_or_default "$(_report_env_get hostname)")" \
    "$(_report_or_default "$(_report_env_get id_quality)" 'unknown')"
  printf '运行：阶段 %s / 模式 %s / 耗时 %s 秒 / 包版本 %s\n' \
    "${SH_PHASE:-pre}" "${SH_MODE:-inband}" "${SH_DURATION_S:-0}" "${SH_VERSION:-unknown}"
  printf '\n== 一、总判定 ==\n'
  printf '总判定：不可用\n'
  printf '说明：%s\n' "$(_report_findings_missing_note)"
  printf '状态统计：不可用（没有读到可用的判定记录，无法统计）\n'
  printf '期望路径：%s\n' "$(_report_findings_file)"
  printf '处置：确认判定层（rules_run）已跑完并产出 findings.tsv；WinPE 只做带外时本就没有带内判定；本目录是否指错（WORK 环境变量）。\n'
  printf '\n== 二、关键 FAIL 与 WARN ==\n'
  printf '无关键项：本档没有判定结果。\n'
  printf '\n== 三、统计与资产 ==\n'
  printf '采集器：%s\n' "$(_report_collectors_line)"
  printf '资产与指标：不可用（缺判定结果，本摘要不给结论）\n'
}

# ---------------------------------------------------------------- report.html

# _html_escape：按字符逐个转义（不用 ${var//pat/repl}：bash 5.2 的 patsub_replacement 会把
# 替换串里的 `&` 当成"匹配到的原文"，`<` → `&lt;` 会被它吃成 `<lt;`）
_html_escape() {
  local s=${1-}
  local out='' i ch
  for ((i = 0; i < ${#s}; i++)); do
    ch=${s:i:1}
    case "$ch" in
      '&') out+='&amp;' ;;
      '<') out+='&lt;' ;;
      '>') out+='&gt;' ;;
      '"') out+='&quot;' ;;
      "'") out+='&#39;' ;;
      *) out+=$ch ;;
    esac
  done
  printf '%s' "$out"
}

_report_html_title() {
  local model host
  model=$(_report_env_get model)
  host=$(_report_env_get hostname)
  if [ -n "$model" ]; then
    printf '服务器健康巡检报告 — %s' "$model"
  elif [ -n "$host" ]; then
    printf '服务器健康巡检报告 — %s' "$host"
  else
    printf '服务器健康巡检报告'
  fi
}

_report_html_meta() {
  printf '<div class="meta">\n'
  printf '<span>总判定：<b class="v-%s">%s</b></span>\n' "$(_report_verdict)" "$(_report_verdict)"
  printf '<span>机型：%s</span>\n' "$(_html_escape "$(_report_or_default "$(_report_env_get model)")")"
  printf '<span>序列号：%s</span>\n' "$(_html_escape "$(_report_or_default "$(_report_env_get serial)")")"
  printf '<span>主机名：%s</span>\n' "$(_html_escape "$(_report_or_default "$(_report_env_get hostname)")")"
  printf '<span>OS：%s</span>\n' "$(_html_escape "$(_report_or_default "$(_report_os_text)")")"
  printf '<span>内核：%s</span>\n' "$(_html_escape "$(_report_or_default "$(_report_env_get kernel)")")"
  printf '<span>BIOS：%s</span>\n' "$(_html_escape "$(_report_or_default "$(_report_env_get bios.version)")")"
  printf '<span>BMC：%s</span>\n' "$(_html_escape "$(_report_or_default "$(_report_env_get bmc.version)")")"
  printf '<span>阶段：%s</span>\n' "$(_html_escape "${SH_PHASE:-pre}")"
  printf '<span>生成时间：%s</span>\n' "$(_html_escape "$(ts_now)")"
  local note
  note=$(_report_verdict_note)
  if [ -n "$note" ]; then
    printf '<span>结论：%s</span>\n' "$(_html_escape "$note")"
  fi
  printf '</div>\n'
}

# _report_verdict → 总判定（FAIL > WARN > PASS；判定缺失/全部跳过时是「不可用」）
_report_verdict() {
  if [ -n "$(_report_verdict_note)" ]; then
    printf '不可用'
  elif [ "$(_report_status_count FAIL)" -gt 0 ]; then
    printf 'FAIL'
  elif [ "$(_report_status_count WARN)" -gt 0 ]; then
    printf 'WARN'
  else
    printf 'PASS'
  fi
}

_report_html_kpi() {
  local pass warn fail info skip verdict
  pass=$(_report_status_count PASS)
  warn=$(_report_status_count WARN)
  fail=$(_report_status_count FAIL)
  info=$(_report_status_count INFO)
  skip=$(_report_status_count SKIP)
  verdict=$(_report_verdict)
  printf '<div class="kpi k-pass"><div class="num">%s</div><div class="lbl">PASS 通过</div></div>\n' "$pass"
  printf '<div class="kpi k-warn"><div class="num">%s</div><div class="lbl">WARN 告警</div></div>\n' "$warn"
  printf '<div class="kpi k-fail"><div class="num">%s</div><div class="lbl">FAIL 失败</div></div>\n' "$fail"
  printf '<div class="kpi k-info"><div class="num">%s</div><div class="lbl">INFO 记录</div></div>\n' "$info"
  printf '<div class="kpi k-skip"><div class="num">%s</div><div class="lbl">SKIP 跳过</div></div>\n' "$skip"
  printf '<div class="kpi k-verdict"><div class="num v-%s">%s</div><div class="lbl">总判定</div></div>\n' "$verdict" "$verdict"
}

_report_html_findings() {
  printf '<table id="findings">\n'
  printf '<thead><tr><th>编号</th><th>状态</th><th>级别</th><th>标题</th><th>实际</th>'
  printf '<th>期望</th><th>证据</th><th>影响</th><th>建议</th><th>手册</th><th>来源</th></tr></thead>\n'
  printf '<tbody>\n'
  local rows=0 id status severity title actual expected evidence impact hint runbook source
  while IFS=$'\t' read -r id status severity title actual expected evidence impact hint runbook source; do
    if [ -z "$id" ]; then
      continue
    fi
    rows=$((rows + 1))
    printf '<tr class="st-%s" data-status="%s">' \
      "$(_html_escape "$status")" "$(_html_escape "$status")"
    printf '<td class="mono">%s</td>' "$(_html_escape "$id")"
    printf '<td><span class="badge b-%s">%s</span></td>' \
      "$(_html_escape "$status")" "$(_html_escape "$status")"
    printf '<td class="mono">%s</td>' "$(_html_escape "$severity")"
    printf '<td>%s</td>' "$(_html_escape "$title")"
    printf '<td class="mono">%s</td>' "$(_html_escape "$actual")"
    printf '<td class="mono">%s</td>' "$(_html_escape "$(_report_strip_expected "$expected")")"
    printf '<td class="mono path">%s</td>' "$(_html_escape "$evidence")"
    printf '<td>%s</td>' "$(_html_escape "$impact")"
    printf '<td>%s</td>' "$(_html_escape "$hint")"
    printf '<td class="mono">%s</td>' "$(_html_escape "$runbook")"
    printf '<td class="mono">%s</td>' "$(_html_escape "$source")"
    printf '</tr>\n'
  done < <(_report_findings_sorted)
  if [ "$rows" -eq 0 ]; then
    if _report_findings_usable; then
      printf '<tr class="empty"><td colspan="11">无异常：本档未发现任何判定项（数据源缺失的项会记为 SKIP 并写明原因）</td></tr>\n'
    else
      printf '<tr class="empty"><td colspan="11">判定结果缺失，本档无法给出结论（没有可用的判定记录）</td></tr>\n'
    fi
  fi
  printf '</tbody>\n'
  printf '</table>\n'
}

_report_html_footer() {
  local phase_dir
  phase_dir=$(_report_phase_dir "$(_report_work_dir)")
  printf '<p>本报告由 server-health %s 自动生成：全部结论来自只读采集，未改动目标系统。</p>\n' \
    "$(_html_escape "${SH_VERSION:-unknown}")"
  printf '<p>原始证据：对外包在 <code>evidence/</code>（只含 FAIL/WARN 引用文件，保留相对路径），内部包在 <code>raw/</code>（全量）。</p>\n'
  printf '<p>对外交付包：有 <code>zip</code> 时为 <code>server-health-summary-*.zip</code>；无 <code>zip</code> 命令或打包失败时退化为同名 <code>.tar.gz</code>（内容相同，实际格式见 summary 与打包日志）。</p>\n'
  printf '<p>采集器：%s</p>\n' "$(_html_escape "$(_report_collectors_line)")"
  printf '<p>留存提示：建议与 <code>summary.txt</code> 一并留存；处置步骤见各条「手册」列。</p>\n'
  printf '<p class="dim">输出目录：%s</p>\n' "$(_html_escape "$phase_dir")"
}

report_html() {
  local out=${1-}
  if [ -z "$out" ]; then
    log_err "report_html 需要输出文件路径"
    return 1
  fi
  local tpl=${SH_REPORT_TPL:-$SH_PKG_DIR/share/report.tpl}
  if [ ! -r "$tpl" ]; then
    log_err "HTML 模板不可读: $tpl"
    return 1
  fi

  local title meta kpi findings footer
  title=$(_html_escape "$(_report_html_title)")
  meta=$(_report_html_meta)
  kpi=$(_report_html_kpi)
  findings=$(_report_html_findings)
  footer=$(_report_html_footer)

  local dir
  dir=$(dirname "$out")
  if ! mkdir -p "$dir" 2>/dev/null; then
    log_err "无法创建 HTML 的输出目录: $dir"
    return 1
  fi

  # 占位符独占一行，按行整体替换：正文里的 & 不会被 bash 的 patsub_replacement 吃掉
  local line
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      *'{{TITLE}}'*) printf '%s\n' "$title" ;;
      *'{{META}}'*) printf '%s\n' "$meta" ;;
      *'{{KPI}}'*) printf '%s\n' "$kpi" ;;
      *'{{FINDINGS}}'*) printf '%s\n' "$findings" ;;
      *'{{FOOTER}}'*) printf '%s\n' "$footer" ;;
      *) printf '%s\n' "$line" ;;
    esac
  done <"$tpl" >"$out"

  return 0
}

# ---------------------------------------------------------------- manifest.sha256

report_manifest() {
  local run=${1-}
  if [ -z "$run" ] || [ ! -d "$run" ]; then
    log_err "report_manifest 需要一个存在的 run 目录：${run:-<空>}"
    return 1
  fi
  # 调用方可能传尾斜杠（`report_manifest "$run/"`）：先归一化，否则 ${f#"$run"/} 剥不掉前缀，
  # 清单里会出现绝对路径
  run=${run%/}
  local prefix="${run}/"
  if [ -z "$run" ]; then
    run='/'
    prefix='/'
  fi

  local tool=''
  if have sha256sum; then
    tool='sha256sum'
  elif have shasum; then
    tool='shasum'
  elif have md5sum; then
    tool='md5sum'
    log_warn "没有 sha256sum / shasum，manifest 退化为 md5（对外说明时请注明算法）"
  else
    log_warn "没有 sha256sum / shasum / md5sum，manifest 只记录文件清单（无法校验完整性）"
  fi

  local out="$run/manifest.sha256"
  local tmp="$out.tmp.$$"
  if ! : >"$tmp"; then
    log_err "无法写入 manifest: $run"
    return 1
  fi

  local f rel hash
  while IFS= read -r f; do
    rel=${f#"$prefix"}
    case "$rel" in
      manifest.sha256 | manifest.sha256.tmp.*) continue ;;
    esac
    if [ -n "$tool" ]; then
      case "$tool" in
        sha256sum) hash=$(sha256sum "$f" 2>/dev/null | awk '{ print $1 }') ;;
        shasum) hash=$(shasum -a 256 "$f" 2>/dev/null | awk '{ print $1 }') ;;
        md5sum) hash=$(md5sum "$f" 2>/dev/null | awk '{ print $1 }') ;;
      esac
      printf '%s  %s\n' "${hash:-unavailable}" "$rel" >>"$tmp"
    else
      printf 'unavailable  %s\n' "$rel" >>"$tmp"
    fi
  done < <(find "$run" -type f 2>/dev/null | sort)

  if ! mv -f "$tmp" "$out"; then
    log_err "manifest 落盘失败: $out"
    rm -f "$tmp"
    return 1
  fi
  printf '%s\n' "$out"
  return 0
}

# ---------------------------------------------------------------- 两档交付包

# _report_evidence_list：FAIL/WARN 引用的证据文件（相对 phase 目录，去重，逐行）
_report_evidence_list() {
  _report_key_findings | awk -F'\t' '{
      n = split($7, parts, /[,;]/)
      for (i = 1; i <= n; i++) {
        p = parts[i]
        sub(/^[ ]+/, "", p)
        sub(/[ ]+$/, "", p)
        # 去掉 `:<行号/行号范围>` 尾巴（路径本身不含冒号）
        if (p ~ /:[-0-9]+$/) sub(/:[^:]*$/, "", p)
        if (p == "" || (p in seen)) continue
        seen[p] = 1
        print p
      }
    }'
}

# _report_dir_copy <src_dir> <dest_dir>：把 src 的内容（含隐藏文件）复制到 dest
_report_dir_copy() {
  local src=${1-} dest=${2-}
  if ! mkdir -p "$dest" 2>/dev/null; then
    log_err "无法创建目录: $dest"
    return 1
  fi
  if ! cp -a "$src/." "$dest/" 2>/dev/null; then
    log_err "目录复制失败: $src → $dest"
    return 1
  fi
  return 0
}

# _report_ensure_outputs <phase_dir>：缺哪个产物就补哪个（菜单 9「重新生成报告包」）
_report_ensure_outputs() {
  local phase=${1-}
  if [ ! -f "$phase/summary.txt" ]; then
    report_summary "$phase/summary.txt" || log_warn "summary.txt 补生成失败，继续打包"
  fi
  if [ ! -f "$phase/health.json" ]; then
    report_json "$phase/health.json" || log_warn "health.json 补生成失败，继续打包"
  fi
  if [ ! -f "$phase/report.html" ]; then
    report_html "$phase/report.html" || log_warn "report.html 补生成失败，继续打包"
  fi
}

# _report_note_pack_format <phase> <实际格式说明>：把真实打包格式追加到 summary.txt（幂等）
#   打包在 summary 之后发生，所以"实际是 zip 还是 tar.gz"只能在这里补记；已有该行就不再追加。
_report_note_pack_format() {
  local phase=${1-} desc=${2-}
  local f="$phase/summary.txt"
  if [ ! -r "$f" ]; then
    return 0
  fi
  if grep -q '^实际打包格式：' "$f" 2>/dev/null; then
    return 0
  fi
  printf '实际打包格式：%s\n' "$desc" >>"$f" 2>/dev/null || log_warn "无法把实际打包格式写进 summary：$f"
  return 0
}

# _report_pack_external_tgz <stage> <out.tgz>：对外包降级为 tar.gz；成功 0
_report_pack_external_tgz() {
  local stage=${1-} out=${2-}
  if ! have tar; then
    return 1
  fi
  if tar -czf "$out" -C "$stage" . 2>/dev/null; then
    log_info "对外精简包（tar.gz 替代）：$out"
    return 0
  fi
  rm -f "$out"
  return 1
}

# _report_next_steps_neutral <src> <dst> <phase_dir> <run_dir>
#   对外包专用：把「发送方本机绝对路径」替换成中性文案（<运行目录> / <输出目录>），
#   内部包仍保留原文。逐行用 bash 字面替换（不用 sed/awk 正则：路径里的 . 与 / 不会被当计量符）。
_report_next_steps_neutral() {
  local src=${1-} dst=${2-} phase=${3-} run=${4-} outdir='' line
  if [ ! -r "$src" ]; then
    return 1
  fi
  if [ -n "$run" ]; then
    outdir=${run%/*}
  fi
  : >"$dst" || return 1
  while IFS= read -r line || [ -n "$line" ]; do
    if [ -n "$phase" ] && [ "$phase" != "$run" ]; then
      line=${line//"$phase"/<运行目录>/phase}
    fi
    if [ -n "$run" ]; then
      line=${line//"$run"/<运行目录>}
    fi
    if [ -n "$outdir" ] && [ "$outdir" != "$run" ]; then
      line=${line//"$outdir"/<输出目录>}
    fi
    printf '%s\n' "$line"
  done <"$src" >>"$dst"
}

report_pack() {
  local run=${1-}
  if [ -z "$run" ] || [ ! -d "$run" ]; then
    log_err "report_pack 需要一个存在的 run 目录：${run:-<空>}"
    return 1
  fi
  # 判定结果缺失（含 0 行判定）→ 不出包：否则会把"PASS／无异常／共 0 项"的假绿做成对外交付物
  if ! _report_findings_usable; then
    log_err "不出包：$(_report_findings_missing_note)（$(_report_findings_file)）"
    return 1
  fi

  local phase mid ts
  phase=$(_report_phase_dir "$run")
  mid=$(_report_run_id "$phase")
  ts=$(date +%Y%m%d-%H%M%S)

  _report_ensure_outputs "$phase"

  local internal="$run/server-health-$mid-$ts.tar.gz"
  local external_zip="$run/server-health-summary-$mid-$ts.zip"
  local external_tgz="$run/server-health-summary-$mid-$ts.tar.gz"

  # 上一次打包留下的暂存目录先清掉：它就在 run 里，不清会被这次 tar 打进去
  rm -rf "$run/pack"

  # 1) 内部全量包：summary + health.json + report.html + raw/ 全量 + facts/
  #    先打到临时目录再搬回来：phase 可能就是 run 本身，直接写进 run 会让 tar 读到自己；
  #    同时排除上一次的包、pack/ 暂存目录与 manifest（否则重复打包会"把自己打进内部包"）
  local internal_desc=''
  if have tar; then
    local tmpd
    tmpd=$(mktemp -d "${TMPDIR:-/tmp}/sh-pack.XXXXXX") || tmpd=''
    if [ -n "$tmpd" ] \
      && tar --exclude='*.tar.gz' --exclude='*.zip' --exclude='pack' --exclude='manifest.sha256' \
        --exclude='manifest.sha256.tmp.*' -czf "$tmpd/internal.tar.gz" -C "$phase" . 2>/dev/null \
      && mv -f "$tmpd/internal.tar.gz" "$internal"; then
      log_info "内部全量包：$internal"
      internal_desc="内部全量 $(basename "$internal")"
    else
      log_warn "tar 打包失败 → 内部全量包降级为目录 $run/pack/internal/（内容相同，需自行打包）"
      rm -f "$internal"
      _report_dir_copy "$phase" "$run/pack/internal"
      internal_desc="内部全量目录 $run/pack/internal/"
    fi
    if [ -n "$tmpd" ]; then
      rm -rf "$tmpd"
    fi
  else
    log_warn "未找到 tar 命令 → 内部全量包降级为目录 $run/pack/internal/（内容相同，需自行打包）"
    _report_dir_copy "$phase" "$run/pack/internal"
    internal_desc="内部全量目录 $run/pack/internal/"
  fi

  # 2) 对外精简包：summary + health.json + report.html + evidence/（只含 FAIL/WARN 引用文件）
  local stage="$run/pack/external"
  rm -rf "$stage"
  if ! mkdir -p "$stage/evidence" 2>/dev/null; then
    log_err "无法创建对外包暂存目录: $stage"
    return 1
  fi

  local f
  for f in summary.txt health.json report.html NEXT-STEPS.txt; do
    if [ -f "$phase/$f" ]; then
      if [ "$f" = 'NEXT-STEPS.txt' ]; then
        # 对外包不得带发送方的本机绝对路径（内部包保持原文）
        if ! _report_next_steps_neutral "$phase/$f" "$stage/$f" "$phase" "$run"; then
          log_warn "NEXT-STEPS.txt 去掉本机路径失败，退化为脱敏副本：$phase/$f"
          sanitize_text <"$phase/$f" >"$stage/$f" 2>/dev/null || cp -f "$phase/$f" "$stage/$f"
        fi
        continue
      fi
      cp -f "$phase/$f" "$stage/$f" 2>/dev/null || log_warn "复制失败: $phase/$f"
    fi
  done

  local ev src dst dir n=1
  while IFS= read -r ev; do
    if [ -z "$ev" ]; then
      continue
    fi
    src="$phase/$ev"
    if [ -f "$src" ]; then
      # 保留相对子目录：报告里写的 raw/sub/x.txt 在对外包里也是 evidence/raw/sub/x.txt
      dst="$stage/evidence/$ev"
      if [ -e "$dst" ]; then
        dst="$stage/evidence/$n-$ev"
        n=$((n + 1))
      fi
      dir=$(dirname "$dst")
      if ! mkdir -p "$dir" 2>/dev/null; then
        log_warn "无法创建对外证据目录：$dir（跳过 $ev）"
        continue
      fi
      # 对外件二次脱敏：只发出去的文件才做，内部包保持 raw 原文
      sanitize_text <"$src" >"$dst" 2>/dev/null || cp -f "$src" "$dst" 2>/dev/null
    else
      log_warn "证据文件缺失（不中断打包）：$ev（summary 与 health.json 里仍保留该路径）"
    fi
  done < <(_report_evidence_list)

  local external_desc=''
  if have zip; then
    local -a zargs=()
    local nfiles=0 line
    while IFS= read -r line; do
      zargs[$nfiles]="${line#./}"
      nfiles=$((nfiles + 1))
    done < <(cd "$stage" && find . -type f | sort)
    local zip_ok=1
    if [ "$nfiles" -gt 0 ]; then
      (cd "$stage" && zip -q -X "$external_zip" ${zargs[@]+"${zargs[@]}"}) >/dev/null 2>&1 || zip_ok=0
    else
      zip_ok=0
    fi
    if [ "$zip_ok" -eq 1 ]; then
      log_info "对外精简包：$external_zip"
      external_desc="对外精简 $(basename "$external_zip")"
    else
      # zip 存在但执行失败：和"没有 zip"一样回退 tar.gz，不能只留一个目录就对外说打包成功
      rm -f "$external_zip"
      log_warn "zip 打包失败 → 对外精简包降级为目录 $stage，另产出同名 tar.gz 便于外发"
      if _report_pack_external_tgz "$stage" "$external_tgz"; then
        external_desc="对外精简 $(basename "$external_tgz")（本机 zip 打包失败，已用 tar.gz 替代）"
      else
        external_desc="对外精简目录 $stage（未能压缩，可自行压缩后外发）"
      fi
    fi
  else
    log_warn "未找到 zip 命令 → 对外精简包降级为目录 $stage；另产出同名 tar.gz 便于外发"
    if _report_pack_external_tgz "$stage" "$external_tgz"; then
      external_desc="对外精简 $(basename "$external_tgz")（本机无 zip 命令，已用 tar.gz 替代）"
    else
      external_desc="对外精简目录 $stage（未能压缩，可自行压缩后外发）"
    fi
  fi

  _report_note_pack_format "$phase" "$internal_desc；$external_desc"

  return 0
}
