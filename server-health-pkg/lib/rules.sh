#!/usr/bin/env bash
# 声明式规则引擎（设计 §4.5 / 计划 Task 7）
#
# 契约：
#   rules_run <rules_dir> [--only <文件名前缀>] [--rules-file <单个规则文件>]
#       读 $FACTS_DIR/*.tsv，产出 ${WORK:-$PWD}/findings.tsv，**11 列 Tab 分隔**：
#         id status severity title actual expected evidence impact hint runbook source
#       返回 0 = 正常执行完；1 = 参数/规则目录/规则文件错误（绝不静默产出"全绿"）；
#            2 = 参数非法（`--only` 给了空值：调用方 bug，不能当成"跑全部"）
#       $FACTS_DIR 缺失或不是目录时打 log_warn（否则 50 条 SKIP + rc=0 看起来像"跑完了"）。
#   rules_summary
#       打印 `PASS=n WARN=n FAIL=n INFO=n SKIP=n`（口径 = findings.tsv 里的行数）
#
# 规则行格式（10 列 `|` 分隔，列数固定）：
#   id|status|severity|key|op|value|title|hint|runbook|impact
#
# 判定模型（写死，改需评审）：
#   - 一个 id = 一条结论（一行 finding）。同 id 多行 = AND。
#   - rule 的 status 是"命中判定条件"时的状态；未命中 → PASS；缺 key → SKIP（原因写进 actual）。
#   - 缺 key 一律 SKIP，绝不 FAIL / 绝不 PASS（"采集没跑"与"没问题"必须能区分）。
#     唯一例外是 op=missing（显式声明"这个 key 不存在本身就是问题"）。
#   - `{inst}` 实例作用域：同 id 组内所有含 {inst} 的行用同一实例展开，
#     **只有某实例在该组所有行上都命中**才把它算作命中实例（避免"四口坏一口"误报全部端口）。
#     实例集合取自该组各行 key 展开的并集（可用 anchor 另行指定，见下）；并集为空 → SKIP。
#   - **实例缺 key 的处置**（曾经假绿过，勿改）：某个实例在组内任一 {inst} 行上缺 key（判定返回
#     "不可判定"）时，该实例计入 **skip 集**（不算命中，也不算未命中）；若
#     `命中实例数 == 0 且 skip > 0` → 整条 **SKIP**（actual 写明被跳过的实例与缺哪个 key）。
#     只有"所有实例都完整判定过且未命中"才允许 PASS。
#   - op=missing 的 value 有两种合法形态：
#       `-`                        不声明锚点，实例集合由该行 key 展开；
#       `anchor:<含 * 的 key 模式>` 实例集合改由该模式展开（如 anchor:net.*.operstate），
#                                  用于"拿不到 bdf 的网口根本不会出现在 key 集合里"这类死规则。
#     锚点只影响实例集合，缺 key 退 SKIP 的总体语义不受影响（两者不互相污染）。
#   - `*` 只用于单行规则的聚合：对匹配到的**所有行**逐行判定，任一行命中即命中
#     （同一 key 多行——多盘/多网口/多传感器——不会被"只取第一行"吞掉）。
#   - 比较算子见下面 pred()；lt/gt 遇非数值 → 该行不可判定，整组退 SKIP（不猜）。
#   - count_lt / count_gt 数的是**匹配到的 fact 行数**；0 行 → SKIP。
#   - actual ≤200 **字节**（截断点退到合法 UTF-8 字符边界，不产出半个汉字）；evidence 取被命中
#     fact 的真实 `<file>:<line>`，绝不编造；source 取该 fact 的 source 列。
#   - evidence 兜底（FAIL/WARN 不得空着）：先退到该域的主证据文件（pci → collect-pcie-dnnk.txt，
#     net/nic → net-bdf-map.txt，文件不存在就不用）；仍拿不到则由引擎写
#     `raw/rules-<id>.txt`（判定说明）并引用它，同时打 log_warn。
#   - impact 为空 → 按 severity 映射默认文案（设计 §4.5）。
#   - 期望比对分级（Profile）：profile_verified=no 的机型"期望不符"最高只能 WARN；
#     kernel_lock=off → SKIP；base → 只比 X.Y.Z，补丁号差异降 WARN；exact → 严格比对。
#   - 报告层（lib/report.sh）与基线层（lib/baseline.sh）按这 11 列消费，列序不得改。
#   - SH_SKIP_KEY_GLOBS（可选环境变量，空格分隔的 key 通配）＝"本轮档位压根没采的域"，
#     由编排层按 fast/full 设置（如快检不跑 collect_pcie → `pci.*`）。
#     该域相关 id 退 SKIP 时，原因**前置**「快检不含该项，请用 full 补齐」：
#     "没查"与"本机没有"必须能区分，且这段提示放在最前面，避免被 actual 200 字节截断吃掉。
#
# 依赖：lib/common.sh 的 log_err/log_warn、lib/facts.sh 的 FACTS_DIR 契约、
#       lib/profile.sh 的 profile_*（未 source 时 profile 类算子退 SKIP，不做假判定）。
# 零运行时依赖：纯 bash + GNU awk（不用 jq/python/yq）。

SH_RULES_MAX_ACTUAL=${SH_RULES_MAX_ACTUAL:-200}

# _rules_work_dir → findings.tsv 所在目录（与 lib/report.sh 同口径）
_rules_work_dir() {
  printf '%s' "${WORK:-$PWD}"
}

# _rules_absent_rows：把 Profile 的 [expected_absent] 段读成 `absent|<kind>|<count>` 行
#   profile.sh 只开放 profile_get（按已知 key 取值），段枚举未开放，故这里最小实现一层解析。
_rules_absent_rows() {
  [ -n "${PROFILE_FILE:-}" ] && [ -r "${PROFILE_FILE:-}" ] || return 0
  awk '
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*\[/ {
      sec = $0
      gsub(/^[[:space:]]*\[/, "", sec)
      gsub(/\][[:space:]]*$/, "", sec)
      next
    }
    {
      if (sec != "expected_absent") { next }
      eq = index($0, "=")
      if (eq == 0) { next }
      v = substr($0, eq + 1)
      n = split(v, a, "|")
      k = a[1]
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", k)
      if (k == "") { next }
      printf "absent|%s|0\n", k
    }
  ' "$PROFILE_FILE"
}

# rules_summary：输出 `PASS=n WARN=n FAIL=n INFO=n SKIP=n`（没有 findings.tsv 时全 0）
rules_summary() {
  local f
  f="$(_rules_work_dir)/findings.tsv"
  if [ ! -r "$f" ]; then
    printf 'PASS=0 WARN=0 FAIL=0 INFO=0 SKIP=0\n'
    return 0
  fi
  awk -F'\t' '
    { c[$2]++ }
    END { printf "PASS=%d WARN=%d FAIL=%d INFO=%d SKIP=%d\n", c["PASS"] + 0, c["WARN"] + 0, c["FAIL"] + 0, c["INFO"] + 0, c["SKIP"] + 0 }
  ' "$f"
}

# rules_run <rules_dir> [--only <prefix>] [--rules-file <file>]
rules_run() {
  local rules_dir='' only='' one=''
  if [ "$#" -gt 0 ]; then
    case "${1-}" in
      --*) ;;
      *) rules_dir=$1; shift ;;
    esac
  fi

  while [ "$#" -gt 0 ]; do
    case "${1-}" in
      --only)
        if [ "$#" -lt 2 ]; then
          log_err "rules_run: --only 需要一个文件名前缀"
          return 1
        fi
        only=$2
        if [ -z "$only" ]; then
          # 空前缀若当成"不过滤"，调用方写错变量就会静默跑全部规则 → 必须当参数错误
          log_err "rules_run: --only 的前缀不能为空"
          return 2
        fi
        shift 2
        ;;
      --rules-file)
        if [ "$#" -lt 2 ]; then
          log_err "rules_run: --rules-file 需要一个规则文件路径"
          return 1
        fi
        one=$2
        shift 2
        ;;
      *)
        log_err "rules_run: 未知参数 '${1-}'（支持 --only <前缀> / --rules-file <文件>）"
        return 1
        ;;
    esac
  done

  # 1) 规则文件清单
  local -a files=()
  local f
  if [ -n "$one" ]; then
    if [ ! -r "$one" ]; then
      log_err "rules_run: 规则文件不存在或不可读: $one"
      return 1
    fi
    files=("$one")
  else
    if [ -z "$rules_dir" ]; then
      log_err "rules_run: 需要规则目录（或 --rules-file）"
      return 1
    fi
    if [ ! -d "$rules_dir" ]; then
      log_err "rules_run: 规则目录不存在: $rules_dir"
      return 1
    fi
    for f in "$rules_dir"/*.rules; do
      [ -f "$f" ] || continue
      if [ -n "$only" ]; then
        case "${f##*/}" in
          "$only"*) ;;
          *) continue ;;
        esac
      fi
      files+=("$f")
    done
  fi
  if [ "${#files[@]}" -eq 0 ]; then
    log_err "rules_run: 没有匹配的规则文件（dir=${rules_dir:-无} only=${only:-无}）"
    return 1
  fi

  # 2) 临时工作区：把规则/事实/Profile 归一化成三份 Tab 文件交给同一个 awk
  #    （一次扫描完成判定，避免逐条规则重复读盘；路径含空格也安全）
  local tmp
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/sh-rules.XXXXXX") || {
    log_err "rules_run: 无法创建临时目录"
    return 1
  }
  local rf="$tmp/rules.tsv" ff="$tmp/facts.tsv" pf="$tmp/profile.tsv" tr="$tmp/thresholds.tsv"

  # 2.1 规则：原样保留 10 列，追加 `文件名:行号` 作第 11 列（供报错定位）
  : >"$rf"
  : >"$tr"
  for f in "${files[@]}"; do
    awk -F'|' -v src="${f##*/}" '
      { sub(/\r$/, "") }
      /^[[:space:]]*$/ { next }
      /^[[:space:]]*#/ { next }
      {
        op = $5
        val = $6
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", op)
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", val)
        if (op == "gt_profile") {
          split(val, p, ":")
          if (p[1] != "") { printf "%s\t%s\n", p[1], p[2] }
        }
      }
    ' "$f" >>"$tr"
    awk -v src="${f##*/}" '
      { sub(/\r$/, "") }
      /^[[:space:]]*$/ { next }
      /^[[:space:]]*#/ { next }
      { printf "%s\t%s:%d\n", $0, src, NR }
    ' "$f" >>"$rf"
  done

  # 2.2 事实：所有域文件拼成一份（key 全局唯一语义由采集层保证；同 key 多行照常保留）
  : >"$ff"
  if [ -n "${FACTS_DIR:-}" ] && [ -d "${FACTS_DIR:-}" ]; then
    for f in "$FACTS_DIR"/*.tsv; do
      [ -f "$f" ] || continue
      cat "$f" >>"$ff"
    done
  else
    log_warn "facts 目录不存在（FACTS_DIR=${FACTS_DIR:-未设置}）：全部判定项都会被跳过（SKIP），请先跑采集"
  fi

  # 2.3 Profile：meta / 期望 PCI / 期望缺失 / 阈值，四类行统一给 awk（未加载 Profile 时只有 loaded=0）
  : >"$pf"
  local loaded=0
  if [ -n "${PROFILE_FILE:-}" ] && [ -r "${PROFILE_FILE:-}" ] && declare -F profile_get >/dev/null 2>&1; then
    loaded=1
    printf 'meta|verified|%s\n' "$(profile_verified)" >>"$pf"
    printf 'meta|kernel_mode|%s\n' "$(profile_kernel_lock_mode)" >>"$pf"
    local mk
    for mk in model os kernel bios; do
      printf 'meta|target.%s|%s\n' "$mk" "$(profile_get target "$mk" '')" >>"$pf"
    done
    profile_expected_pci 2>/dev/null | while IFS= read -r line; do
      [ -n "$line" ] || continue
      printf 'pci|%s\n' "$line" >>"$pf"
    done
    _rules_absent_rows >>"$pf"
    if [ -s "$tr" ]; then
      sort -u "$tr" | while IFS=$'\t' read -r tk td; do
        [ -n "${tk:-}" ] || continue
        printf 'thr|%s|%s\n' "$tk" "$(profile_threshold "$tk" "${td:-0}")" >>"$pf"
      done
    fi
  fi
  printf 'meta|loaded|%s\n' "$loaded" >>"$pf"

  # 3) 判定：单个 awk 进程完成分组/实例展开/比较/输出
  local out rawdir
  out="$(_rules_work_dir)/findings.tsv"
  if ! mkdir -p "${out%/*}"; then
    log_err "rules_run: 无法创建 findings 目录: ${out%/*}"
    rm -rf "$tmp"
    return 1
  fi
  # 证据兜底文件（raw/rules-<id>.txt）落在 RAW_DIR；未设时与 findings 同级的 raw/
  rawdir=${RAW_DIR:-${out%/*}/raw}
  if ! mkdir -p "$rawdir"; then
    log_warn "rules_run: 无法创建 raw 目录: $rawdir（evidence 兜底将退化为不落文件）"
    rawdir=''
  fi

  LC_ALL=C awk \
    -v facts_f="$ff" \
    -v profile_f="$pf" \
    -v rules_f="$rf" \
    -v max_act="$SH_RULES_MAX_ACTUAL" \
    -v rawdir="$rawdir" \
    -v skipglobs="${SH_SKIP_KEY_GLOBS:-}" \
    '
    # ---------------------------------------------------------------- 基础工具
    function trim(s) {
      gsub(/^[ \t\r]+/, "", s)
      gsub(/[ \t\r]+$/, "", s)
      return s
    }

    # splitpipe <str> <arr>：按字面 `|` 切分（不用正则，避免各 awk 对计量符的差异）
    function splitpipe(s, arr,    n, p, rest) {
      n = 0
      rest = s
      while ((p = index(rest, "|")) > 0) {
        n++
        arr[n] = substr(rest, 1, p - 1)
        rest = substr(rest, p + 1)
      }
      n++
      arr[n] = rest
      return n
    }

    # glob2re <glob>：只把 * ? 当通配，其余按字面（规则与 lib/facts.sh 的 fact_count 同口径）
    function glob2re(g,    re, i, c, n) {
      re = "^"
      n = length(g)
      for (i = 1; i <= n; i++) {
        c = substr(g, i, 1)
        if (c == "*") re = re ".*"
        else if (c == "?") re = re "."
        else if (c == ".") re = re "[.]"
        else if (c == "[") re = re "[[]"
        else if (c == "]") re = re "[]]"
        else if (c == "^" || c == "$" || c == "+" || c == "(" || c == ")" || c == "{" || c == "}" || c == "|" || c == "\\") re = re "\\" c
        else re = re c
      }
      return re "$"
    }

    # inst_of <keypattern> <key>：取 {inst} 处捕获的实例名；不匹配返回空串（不用正则，避免贪心歧义）
    function inst_of(kp, k,    p, pre, suf, lp, ls) {
      p = index(kp, "{inst}")
      if (p == 0) return ""
      pre = substr(kp, 1, p - 1)
      suf = substr(kp, p + 6)
      lp = length(pre)
      ls = length(suf)
      if (length(k) <= lp + ls) return ""
      if (lp > 0 && substr(k, 1, lp) != pre) return ""
      if (ls > 0 && substr(k, length(k) - ls + 1) != suf) return ""
      return substr(k, lp + 1, length(k) - lp - ls)
    }

    function isnum(s) { return s ~ /^-?[0-9]+([.][0-9]+)?$/ }

    # instkey <keypattern> <inst>：把 {inst} 换成具体实例名（actual/原因里必须能指到实例）
    function instkey(kp, inst,    p) {
      if (inst == "") return kp
      p = index(kp, "{inst}")
      if (p == 0) return kp
      return substr(kp, 1, p - 1) inst substr(kp, p + 6)
    }

    # anchor_pat <anchor glob>：把锚点里的第一个 * 换成 {inst}，供 inst_of 解析
    #   例：net.*.operstate → net.{inst}.operstate
    function anchor_pat(g,    p) {
      p = index(g, "*")
      if (p == 0) return ""
      return substr(g, 1, p - 1) "{inst}" substr(g, p + 1)
    }

    # anchor_glob <rule>：该行声明的实例锚点（op=missing 且 value=anchor:<pattern>），否则空串
    function anchor_glob(ri,    v) {
      if (ROP[ri] != "missing") return ""
      v = RVAL[ri]
      if (substr(v, 1, 7) != "anchor:") return ""
      return substr(v, 8)
    }

    # glob_count <pattern>：匹配的 fact 行数（不做数值累加，用于"某个域/某类 key 是否存在"）
    function glob_count(pat,    r, re, n) {
      re = glob2re(pat)
      n = 0
      for (r = 1; r <= NK; r++) if (FK[r] ~ re) n++
      return n
    }

    # basever <version>：只取 X.Y.Z（内核基础版本）；取不到原样返回
    function basever(s) {
      if (match(s, /^[0-9]+\.[0-9]+\.[0-9]+/)) return substr(s, 1, RLENGTH)
      return s
    }

    # pred <op> <fact 值> <规则值> → 1 命中 / 0 未命中 / -1 不可判定
    #   in：规则值是逗号分隔的集合（用 `,` 而不是 `|`，因为 `|` 是规则文件的列分隔符）
    function pred(op, fv, rv,    x, aa, n2, k2) {
      if (op == "eq") {
        if (isnum(fv) && isnum(rv)) return (fv + 0 == rv + 0) ? 1 : 0
        return (fv == rv) ? 1 : 0
      }
      if (op == "ne") {
        if (isnum(fv) && isnum(rv)) return (fv + 0 != rv + 0) ? 1 : 0
        return (fv != rv) ? 1 : 0
      }
      if (op == "lt") { if (!isnum(fv) || !isnum(rv)) return -1; return (fv + 0 < rv + 0) ? 1 : 0 }
      if (op == "gt") { if (!isnum(fv) || !isnum(rv)) return -1; return (fv + 0 > rv + 0) ? 1 : 0 }
      if (op == "contains") return (index(fv, rv) > 0) ? 1 : 0
      if (op == "regex") return (fv ~ rv) ? 1 : 0
      if (op == "in") {
        n2 = split(rv, aa, ",")
        for (k2 = 1; k2 <= n2; k2++) if (trim(aa[k2]) == fv) return 1
        return 0
      }
      return -1
    }

    function flat(s) {
      gsub(/\t/, " ", s)
      gsub(/\r/, " ", s)
      gsub(/\n/, " ", s)
      return s
    }

    # cut200：按字节截断到 max_act，并退到合法 UTF-8 字符边界（不产出半个汉字）
    #   口径：上限按**字节**计（LC_ALL=C 下 length() 就是字节数）；截断点落在多字节字符中间时
    #   把整个不完整字符丢掉，所以实际长度可能略小于 max_act（绝不留悬挂前导字节）。
    function cut200(s,    n, i, c, need) {
      if (length(s) <= max_act + 0) return s
      s = substr(s, 1, max_act + 0)
      n = length(s)
      i = n
      while (i > 0) {
        c = substr(s, i, 1)
        if (c < "\200" || c > "\277") break   # 找到最后一个字符的起始字节
        i--
      }
      if (i == 0) return ""                   # 整串都是续字节（异常输入），不硬截
      c = substr(s, i, 1)
      if (c < "\300") need = 1
      else if (c < "\340") need = 2
      else if (c < "\360") need = 3
      else need = 4
      if (n - i + 1 >= need) return s         # 末字符是完整的
      return substr(s, 1, i - 1)              # 末字符被切断 → 整个丢掉
    }

    # impact_default <severity>：第 10 列留空时按级别给默认文案（设计 §4.5）
    function impact_default(sev) {
      if (sev == "P0") return "P0：直接影响业务可用性，须立即处理"
      if (sev == "P1") return "P1：显著影响可靠性与可维护性，应尽快处理"
      if (sev == "P2") return "P2：存在潜在风险，建议按计划处理"
      if (sev == "P3") return "P3：提示项，不影响当前运行"
      return "级别 " sev "：处置见 runbook"
    }

    # dom_of <key>：key 的域（第一段），用于挑选该域的主证据文件
    function dom_of(k,    p) {
      p = index(k, ".")
      if (p == 0) return k
      return substr(k, 1, p - 1)
    }

    # dom_rawfile <domain>：该域最可能承载"设备缺失类结论"的 raw 证据文件
    function dom_rawfile(dom) {
      if (dom == "pci") return "collect-pcie-dnnk.txt"
      if (dom == "net" || dom == "nic") return "net-bdf-map.txt"
      return ""
    }

    # raw_ev <raw 文件名>：raw 目录里**确实存在**该文件时给 `raw/<文件名>:1`，否则空串。
    # 证据必须真实：文件不在就返回空，交给 audit_ev 回退到引擎自己的判定说明文件。
    function raw_ev(f,    p, line) {
      if (rawdir == "") return ""
      p = rawdir "/" f
      if ((getline line < p) < 0) { close(p); return "" }
      close(p)
      return "raw/" f ":1"
    }

    # audit_ev <id> ...：FAIL/WARN 但 evidence 为空时的兜底
    #   ① 先退到该域主证据文件（如 pci → raw/collect-pcie-dnnk.txt:1）；
    #   ② 仍拿不到 → 由引擎写 raw/rules-<id>.txt（判定说明）并引用它，同时 log_warn。
    #   "卡没被枚举"这种结论最需要证据，绝不允许 evidence 空着。
    function audit_ev(id, st, sev, title, act, expt,    dom, ev, p) {
      dom = RDOM[id]
      if (dom != "" && dom_rawfile(dom) != "") {
        ev = raw_ev(dom_rawfile(dom))
        if (ev != "") return ev
      }
      p = rawdir "/rules-" id ".txt"
      if (rawdir == "") {
        printf "[WARN] %s 判定为 %s 但 evidence 为空，且 raw 目录不可用\n", id, st > "/dev/stderr"
        return "raw/rules-" id ".txt"
      }
      printf "# 规则引擎判定说明（自动生成）：本条结论没有可直接引用的 fact 证据行\n" > p
      printf "id: %s\n", id >> p
      printf "status: %s\n", st >> p
      printf "severity: %s\n", sev >> p
      printf "title: %s\n", title >> p
      printf "key: %s\n", RKEY_OF[id] >> p
      printf "expected: %s\n", expt >> p
      printf "actual: %s\n", flat(act) >> p
      printf "说明: 判定依据来自 facts 层的事实缺失或期望值比对；对应采集项没有产出可引用的证据行，故回退到本文件。\n" >> p
      close(p)
      printf "[WARN] %s 判定为 %s 但 evidence 为空，已回退到 raw/rules-%s.txt\n", id, st, id > "/dev/stderr"
      return "raw/rules-" id ".txt:1"
    }

    function fmt_one(r) {
      if (FV[r] == "") return FK[r] "=（空）"
      return FK[r] "=" FV[r]
    }

    function fmt_rows(rows, n, mx,    i, s) {
      s = ""
      for (i = 1; i <= n && i <= mx; i++) s = (s == "") ? fmt_one(rows[i]) : s "; " fmt_one(rows[i])
      if (n > mx) s = s "（共 " n " 项）"
      return s
    }

    # keyrows <keypattern> <inst> <输出数组> → 匹配行数（inst 非空时按实例精确匹配该 pattern）
    function keyrows(kp, inst, ROWS,    r, n, re) {
      n = 0
      re = (inst == "" && index(kp, "*") > 0) ? glob2re(kp) : ""
      for (r = 1; r <= NK; r++) {
        if (inst != "") { if (inst_of(kp, FK[r]) != inst) continue }
        else if (re != "") { if (FK[r] !~ re) continue }
        else { if (FK[r] != kp) continue }
        n++
        ROWS[n] = r
      }
      return n
    }

    function fact_first(k,    r) { for (r = 1; r <= NK; r++) if (FK[r] == k) return FV[r]; return "" }
    function fact_has(k,    r) { for (r = 1; r <= NK; r++) if (FK[r] == k) return 1; return 0 }
    function fact_ev(k,    r) { for (r = 1; r <= NK; r++) if (FK[r] == k) return FEV[r]; return "" }
    function fact_src(k,    r) { for (r = 1; r <= NK; r++) if (FK[r] == k) return FSRC[r]; return "" }

    # sum_glob <pattern>：匹配行的数值之和；一行都没匹配到 → -1（与"和是 0"区分）
    function sum_glob(pat,    r, re, s, n) {
      re = glob2re(pat)
      s = 0
      n = 0
      for (r = 1; r <= NK; r++) {
        if (FK[r] !~ re) continue
        n++
        s += FV[r] + 0
      }
      return (n == 0) ? -1 : s
    }

    # exp_text <rule>：expected 列由 op+value 机械生成（含 key，便于现场直接看懂）
    function exp_text(ri,    k, op, v, tk, pp) {
      k = RKEY[ri]
      op = ROP[ri]
      v = RVAL[ri]
      tk = k
      gsub(/[{]inst[}]/, "*", tk)
      if (op == "eq") return tk " ≠ " v
      if (op == "ne") return tk " = " v
      if (op == "lt") return tk " ≥ " v
      if (op == "gt") return tk " ≤ " v
      if (op == "contains") return tk " 不含 " v
      if (op == "in") return tk " 不属于 { " v " }"
      if (op == "regex") return tk " 不匹配 /" v "/"
      if (op == "missing") return "存在 " tk
      if (op == "count_lt") return "匹配 " tk " 的条目 ≥ " v
      if (op == "count_gt") return "匹配 " tk " 的条目 ≤ " v
      if (op == "delta_gt") return "增量 ≤ " v
      if (op == "gt_profile") {
        split(v, pp, ":")
        return tk " ≤ " pp[2] "（Profile 阈值 " pp[1] "）"
      }
      if (op == "vermagic_match") return tk " 的版本与运行内核一致"
      if (op == "profile_absent") return "Profile [expected_absent] 的组件均不存在"
      if (op == "profile_pci") return "Profile [expected_pci] 的设备数量与驱动全部匹配"
      if (op == "profile_eq") {
        if (v == "kernel" && PMETA["kernel_mode"] == "off") return "内核版本（Profile 已关闭校验）"
        if (PMETA["target." v] == "") return k " = （Profile 未声明）"
        return k " = " PMETA["target." v]
      }
      return ""
    }

    # 注意：参数名不能用 awk 内建函数名（exp/log/int/split/... 都是内建），故用 expt
    # skipglobs_hit <id>：该 id 的主 key 是否落在"本轮档位未采集"的域里（见 SH_SKIP_KEY_GLOBS）
    function skipglobs_hit(id,    k, n, g, i) {
      if (skipglobs == "") return 0
      k = RKEY_OF[id]
      if (k == "") return 0
      n = split(skipglobs, g, " ")
      for (i = 1; i <= n; i++) {
        if (g[i] == "") continue
        if (k ~ glob2re(g[i])) return 1
      }
      return 0
    }

    function emit(id, st, sev, title, act, expt, ev, impact, hint, run, src) {
      if (src == "") src = "in-band"
      if (impact == "") impact = impact_default(sev)
      # "没查"必须先说清楚：快检不采这些域，SKIP 不是"本机没有该类实例"
      if (st == "SKIP" && skipglobs_hit(id)) act = "（快检不含该项，请用 full 补齐）" act
      # 护栏：FAIL/WARN 的 evidence 绝不允许为空（见 audit_ev）
      if (ev == "" && (st == "FAIL" || st == "WARN")) ev = audit_ev(id, st, sev, title, act, expt)
      printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", \
        id, st, sev, title, cut200(flat(act)), expt, ev, impact, hint, run, src
    }

    # ---------------------------------------------------------------- 判定：Profile 类算子
    # ev_profile_pci <role 过滤>：Profile [expected_pci] 逐项比对（数量 + 驱动）
    #   role 过滤取值：* （全部）/ net / hba / gpu（按 role 列的子串或形态匹配，避免在规则里写正则）
    function ev_profile_pci(filter,    i, id, expc, expd, c, d, why, bad, act, ev, cnt, rr) {
      if (PLOADED != 1) { E_REASON = "未加载 Profile（先 profile_load 再跑规则）"; return 2 }
      if (NPCI == 0) { E_REASON = "Profile 未声明 [expected_pci]"; return 2 }
      rr = keyrows("pci.*.count", "", TMPR)
      if (rr == 0) { E_REASON = "缺少 pci.*.count 事实（lspci 未采集或不可用），不得当成设备缺失"; return 2 }
      bad = 0; act = ""; ev = ""; cnt = 0
      for (i = 1; i <= NPCI; i++) {
        if (filter == "net") { if (PROLE[i] !~ /(net|mgmt|data|[0-9]+g)/) continue }
        else if (filter == "hba") { if (PROLE[i] !~ /(hba|raid|sas|storage)/) continue }
        else if (filter == "gpu") { if (PROLE[i] !~ /(gpu|display)/) continue }
        else if (filter != "*" && filter != "") { if (index(PROLE[i], filter) == 0) continue }
        cnt++
        id = PID[i]; expc = PCNT[i] + 0; expd = PDFV[i]
        if (index(id, ":") > 0) {
          if (fact_has("pci." id ".count")) c = fact_first("pci." id ".count") + 0
          else c = -1
          d = fact_first("pci." id ".driver")
        } else {
          c = sum_glob("pci." id ":*.count")
          d = ""
        }
        why = ""
        if (c < 0) why = "未枚举到设备（期望 " expc " 个）"
        else if (c != expc) why = "数量 " c "（期望 " expc "）"
        else if (expd != "" && d != expd) why = "驱动 " (d == "" ? "未绑定" : d) "（期望 " expd "）"
        if (why != "") {
          bad++
          act = (act == "") ? id " " why : act "；" id " " why
          if (ev == "") { ev = fact_ev("pci." id ".count"); E_SRC = fact_src("pci." id ".count") }
        }
      }
      if (cnt == 0) { E_REASON = "Profile [expected_pci] 里没有 role 匹配 '" filter "' 的条目"; return 2 }
      if (bad > 0) {
        E_HIT = 1
        E_ACT = act
        E_EV = ev
        if (PMETA["verified"] == "no") E_DOWN = "WARN"
        return 1
      }
      E_ACT = cnt " 项期望设备数量与驱动全部匹配"
      return 0
    }

    # ev_profile_eq <fact key> <Profile 字段>：机型/内核等单值期望比对
    function ev_profile_eq(kp, which,    n, fv, expt, mode, bf, be) {
      if (PLOADED != 1) { E_REASON = "未加载 Profile（先 profile_load 再跑规则）"; return 2 }
      # kernel_lock=off 优先于"Profile 是否声明期望内核"：off 就是不校验，原因必须写清楚
      if (which == "kernel") {
        mode = PMETA["kernel_mode"]
        if (mode == "off") { E_REASON = "Profile 关闭内核校验（kernel_lock = off），不判定内核版本"; return 2 }
      }
      expt = PMETA["target." which]
      if (expt == "") { E_REASON = "Profile 未声明 [target] " which "，该项无可比对的期望值"; return 2 }
      n = keyrows(kp, "", TMPR)
      if (n == 0) { E_REASON = "缺少事实 " kp; return 2 }
      fv = trim(FV[TMPR[1]])
      E_EV = FEV[TMPR[1]]
      E_SRC = FSRC[TMPR[1]]
      if (which == "kernel") {
        E_ACT = kp "=" fv
        if (mode == "exact") {
          if (fv == expt) return 0
          E_HIT = 1
          return 1
        }
        bf = basever(fv)
        be = basever(expt)
        if (bf != be) { E_HIT = 1; return 1 }
        if (fv != expt) { E_HIT = 1; E_DOWN = "WARN"; E_ACT = kp "=" fv "（基础版本一致，补丁号不同）"; return 1 }
        return 0
      }
      E_ACT = kp "=" fv
      if (fv == expt) return 0
      E_HIT = 1
      if (PMETA["verified"] == "no") E_DOWN = "WARN"
      return 1
    }

    # ev_vermagic <fact key> <inst>：外部模块 vermagic 与运行内核比对（模块加载的硬前提）
    function ev_vermagic(kp, inst,    n, fv, tok, kernel, mode) {
      mode = (PLOADED == 1) ? PMETA["kernel_mode"] : "base"
      if (mode == "off") { E_REASON = "Profile 关闭内核校验（kernel_lock = off），不判定 vermagic"; return 2 }
      n = keyrows(kp, inst, TMPR)
      if (n == 0) { E_REASON = "缺少事实 " kp "（modinfo 未采集，或该驱动不是外部模块）"; return 2 }
      fv = trim(FV[TMPR[1]])
      E_EV = FEV[TMPR[1]]
      E_SRC = FSRC[TMPR[1]]
      tok = fv
      sub(/[ \t].*$/, "", tok)
      # 比对基准必须是**运行中的内核**（模块能否加载只看它）；运行内核缺失时才退 Profile 锁定值
      kernel = fact_first("kernel")
      if (kernel == "" && PLOADED == 1) kernel = PMETA["target.kernel"]
      if (kernel == "") { E_REASON = "缺少运行内核版本事实（kernel）"; return 2 }
      E_ACT = kp "=" fv
      if (tok == kernel) return 0
      E_HIT = 1
      if (basever(tok) == basever(kernel)) E_DOWN = "WARN"
      return 1
    }

    # ev_profile_absent：Profile [expected_absent] 的组件命中后记 INFO（裸机/未装配场景，绝不 FAIL）
    # 支持的 kind：cpu / dimm / disk / riser / PCI BDF（vendor:device 或 4 位 hex）。
    #   disk  → 按 storage.disk.* 事实的存在性；riser → 按 pci.* 事实的存在性（插卡笼里有卡即算装配）。
    #   该域一条事实都没有时不可判定（unk），绝不因为"没采到"就当成"确认不存在"。
    function ev_profile_absent(    i, kind, v, present, unk, act) {
      if (PLOADED != 1) { E_REASON = "未加载 Profile（先 profile_load 再跑规则）"; return 2 }
      if (NABS == 0) { E_REASON = "Profile 未声明 [expected_absent]"; return 2 }
      present = 0; unk = 0; act = ""
      for (i = 1; i <= NABS; i++) {
        kind = AKIND[i]
        v = -2
        if (kind == "cpu") { if (fact_has("platform.cpu.count")) v = fact_first("platform.cpu.count") + 0 }
        else if (kind == "dimm") { if (fact_has("platform.dimm.count")) v = fact_first("platform.dimm.count") + 0 }
        else if (kind == "disk") { if (glob_count("storage.*") > 0) v = glob_count("storage.disk.*") }
        else if (kind == "riser") { if (glob_count("pci.*") > 0) v = glob_count("pci.*") }
        else if (kind ~ /^[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F](:[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F])?$/) {
          if (index(kind, ":") > 0) { if (fact_has("pci." kind ".count")) v = fact_first("pci." kind ".count") + 0 }
          else v = sum_glob("pci." kind ":*.count")
        }
        if (v < 0) { unk++; continue }
        if (v > 0) {
          present++
          if (kind == "riser") act = (act == "") ? "riser 已有 PCI 设备 " v " 项" : act "；riser 已有 PCI 设备 " v " 项"
          else act = (act == "") ? kind " 实际存在 " v " 项" : act "；" kind " 实际存在 " v " 项"
        }
      }
      if (present == 0 && unk == NABS) {
        E_REASON = "expected_absent 的条目都没有对应事实（cpu/dimm/disk/riser/pci 未采集，或组件类型不支持）"
        return 2
      }
      if (present > 0) { E_HIT = 1; E_ACT = act; return 1 }
      E_ACT = "期望不存在的组件均未出现（已核对 " (NABS - unk) " 项）"
      return 0
    }

    # ---------------------------------------------------------------- 判定：通用算子
    # eval_row <rule> <inst> → 1 命中 / 0 未命中 / 2 SKIP
    # 结果通过 E_* 全局回传：E_ACT / E_EV / E_SRC / E_REASON / E_DOWN（降级状态）
    function eval_row(ri, inst,    kp, op, val, n, i, h, act, ev, src, p, uneval) {
      kp = RKEY[ri]; op = ROP[ri]; val = RVAL[ri]
      E_HIT = 0; E_ACT = ""; E_EV = ""; E_SRC = ""; E_REASON = ""; E_DOWN = ""

      if (op == "profile_pci") return ev_profile_pci(val)
      if (op == "profile_absent") return ev_profile_absent()
      if (op == "profile_eq") return ev_profile_eq(kp, val)
      if (op == "vermagic_match") return ev_vermagic(kp, inst)
      if (op == "delta_gt") { E_REASON = "delta_gt 需要前后基线，规则层不判定（基线对比见 lib/baseline.sh）"; return 2 }

      n = keyrows(kp, inst, RWS)

      if (op == "missing") {
        if (n > 0) { E_ACT = fmt_rows(RWS, n, 2); E_EV = FEV[RWS[1]]; E_SRC = FSRC[RWS[1]]; return 0 }
        # 命中：actual 必须能指到实例（实例作用域下 kp 里还带着 {inst}）
        E_ACT = "缺少事实 " instkey(kp, inst)
        return 1
      }

      if (op == "count_lt" || op == "count_gt") {
        if (n == 0) { E_REASON = "缺少事实 " kp "（采集未产出，无法计数）"; return 2 }
        if (!isnum(val)) { E_REASON = "规则阈值不是数字：" val; return 2 }
        E_ACT = "匹配 " n " 项：" fmt_rows(RWS, n, 3)
        E_EV = FEV[RWS[1]]
        E_SRC = FSRC[RWS[1]]
        if (op == "count_lt") return (n < val + 0) ? 1 : 0
        return (n > val + 0) ? 1 : 0
      }

      if (n == 0) { E_REASON = "缺少事实 " kp "（采集未产出或该平台无此数据源）"; return 2 }

      if (op == "gt_profile") {
        split(val, TPP, ":")
        if (TPP[1] == "" || !isnum(TPP[2])) { E_REASON = "规则阈值格式错误：" val; return 2 }
        thr = THR[TPP[1]]
        if (!isnum(thr)) thr = TPP[2]
        h = 0; act = ""; ev = ""; src = ""; uneval = 0
        for (i = 1; i <= n; i++) {
          if (!isnum(FV[RWS[i]])) { uneval++; continue }
          if (FV[RWS[i]] + 0 > thr + 0) {
            h++
            if (act == "") { act = fmt_one(RWS[i]) " 超过阈值 " thr; ev = FEV[RWS[i]]; src = FSRC[RWS[i]] }
          }
        }
        if (h == 0 && uneval == n) { E_REASON = "值不是数字，无法与阈值比较：" fmt_rows(RWS, n, 1); return 2 }
        if (h > 0) {
          E_HIT = 1
          if (h > 1) act = act " 等 " h " 项"
          E_ACT = act; E_EV = ev; E_SRC = src
          return 1
        }
        E_ACT = fmt_rows(RWS, n, 3)
        E_EV = FEV[RWS[1]]; E_SRC = FSRC[RWS[1]]
        return 0
      }

      h = 0; act = ""; ev = ""; src = ""; uneval = 0
      for (i = 1; i <= n; i++) {
        p = pred(op, FV[RWS[i]], val)
        if (p < 0) { uneval++; continue }
        if (p == 1) {
          h++
          if (act == "") { act = fmt_one(RWS[i]); ev = FEV[RWS[i]]; src = FSRC[RWS[i]] }
        }
      }
      if (h == 0 && uneval == n) { E_REASON = "值无法与规则比较（" op " " val "）：" fmt_rows(RWS, n, 1); return 2 }
      if (h > 0) {
        E_HIT = 1
        if (h > 1) act = act " 等 " h " 项"
        E_ACT = act; E_EV = ev; E_SRC = src
        return 1
      }
      E_ACT = fmt_rows(RWS, n, 3)
      E_EV = FEV[RWS[1]]; E_SRC = FSRC[RWS[1]]
      return 0
    }

    # ---------------------------------------------------------------- 主流程
    BEGIN {
      NK = 0; NG = 0; NPCI = 0; NABS = 0; PLOADED = 0

      # Profile（先读：expected 文案与分级都要用）
      while ((getline line < profile_f) > 0) {
        n = splitpipe(line, a)
        if (a[1] == "meta") { PMETA[a[2]] = a[3] }
        else if (a[1] == "pci") { NPCI++; PID[NPCI] = trim(a[2]); PCNT[NPCI] = trim(a[3]); PDFV[NPCI] = trim(a[4]); PROLE[NPCI] = trim(a[5]) }
        else if (a[1] == "absent") { NABS++; AKIND[NABS] = trim(a[2]) }
        else if (a[1] == "thr") { THR[trim(a[2])] = trim(a[3]) }
      }
      close(profile_f)
      if (PMETA["loaded"] == "1") PLOADED = 1

      # 事实
      while ((getline line < facts_f) > 0) {
        sub(/\r$/, "", line)
        if (line == "") continue
        n = split(line, f, "\t")
        if (n < 4) continue
        NK++
        FK[NK] = f[1]; FV[NK] = f[2]; FSRC[NK] = f[3]; FEV[NK] = f[4]
      }
      close(facts_f)

      # 规则（第 2 列是 `文件:行号`；第 1 列是原始 10 列规则行）
      while ((getline line < rules_f) > 0) {
        n = split(line, f, "\t")
        if (n < 2) continue
        srcinfo = f[n]
        n = splitpipe(f[1], a)
        if (n != 10) { printf "[WARN] 规则列数不是 10（%s）：%s\n", srcinfo, f[1] > "/dev/stderr"; continue }
        NRID++
        RID[NRID] = trim(a[1]); RSTATUS[NRID] = trim(a[2]); RSEV[NRID] = trim(a[3])
        RKEY[NRID] = trim(a[4]); ROP[NRID] = trim(a[5]); RVAL[NRID] = trim(a[6])
        RTITLE[NRID] = trim(a[7]); RHINT[NRID] = trim(a[8]); RRUN[NRID] = trim(a[9]); RIMPACT[NRID] = trim(a[10])
        if (!(RID[NRID] in GIDX)) { NG++; GORD[NG] = RID[NRID]; GIDX[RID[NRID]] = NG; GCOUNT[NG] = 0 }
        gi = GIDX[RID[NRID]]
        GCOUNT[gi]++
        GROW[gi, GCOUNT[gi]] = NRID
      }
      close(rules_f)

      # expected 文案在规则全部读入后统一生成（Profile 类算子要引用 Profile 值）
      for (i = 1; i <= NRID; i++) REXP[i] = exp_text(i)

      # 每个 id 的主 key 与域（evidence 兜底要按域挑 raw 证据文件）
      for (gi = 1; gi <= NG; gi++) {
        rr = GROW[gi, 1]
        RKEY_OF[GORD[gi]] = RKEY[rr]
        RDOM[GORD[gi]] = dom_of(RKEY[rr])
      }

      # 逐 id 判定
      for (gi = 1; gi <= NG; gi++) {
        id = GORD[gi]
        m = GCOUNT[gi]
        r0 = GROW[gi, 1]
        st = RSTATUS[r0]; sv = RSEV[r0]; ti = RTITLE[r0]
        hi = RHINT[r0]; ru = RRUN[r0]; im = RIMPACT[r0]
        gexp = ""
        for (jj = 1; jj <= m; jj++) {
          x = REXP[GROW[gi, jj]]
          gexp = (gexp == "") ? x : gexp " 且 " x
        }

        hasinst = 0
        for (jj = 1; jj <= m; jj++) if (index(RKEY[GROW[gi, jj]], "{inst}") > 0) hasinst = 1

        if (hasinst) {
          # 实例集合 = 该组各 {inst} 行展开出的实例并集；
          # 声明了 anchor 的行（op=missing 且 value=anchor:<pattern>）按锚点模式展开，
          # 否则"缺 bdf 的网口"永远不在集合里（NET-002 曾经是死规则）。
          split("", ISET)
          ni = 0
          for (jj = 1; jj <= m; jj++) {
            rr = GROW[gi, jj]; kp = RKEY[rr]
            if (index(kp, "{inst}") == 0) continue
            apat = kp
            ag = anchor_glob(rr)
            if (ag != "") {
              apat = anchor_pat(ag)
              if (apat == "") continue
            }
            for (r = 1; r <= NK; r++) {
              x = inst_of(apat, FK[r])
              if (x == "" || (x in ISET)) continue
              ISET[x] = 1
              ni++
              INST[ni] = x
            }
          }
          if (ni == 0) {
            emit(id, "SKIP", sv, ti, "缺少事实 " RKEY[r0] "（采集未产出，或本机没有该类实例）", gexp, "", im, hi, ru, "")
            continue
          }
          # 实例字典序稳定排序（输出可复现）
          for (i = 2; i <= ni; i++) {
            x = INST[i]
            for (k = i - 1; k >= 1 && INST[k] > x; k--) INST[k + 1] = INST[k]
            INST[k + 1] = x
          }
          # 非 {inst} 的行按整体 AND，必须先全部命中
          gok = 1; greason = ""
          for (jj = 1; jj <= m; jj++) {
            rr = GROW[gi, jj]
            if (index(RKEY[rr], "{inst}") > 0) continue
            rc = eval_row(rr, "")
            if (rc != 1) { gok = 0; greason = (rc == 2) ? E_REASON : ""; break }
          }
          # 逐实例判定：rc==2（缺 key/不可判定）的实例进 skip 集，**不算命中也不算未命中**。
          # 曾经的 bug：rc==2 与 rc==0 一样被当成"未命中"，于是全组实例都缺 key 时输出 PASS（假绿）。
          hni = 0; hact = ""; hev = ""; hsrc = ""; hdown = ""
          nskip = 0; skipkey = ""; skipreason = ""
          for (i = 1; i <= ni; i++) {
            ok = 1; iskip = 0; acc = ""; aev = ""; asrc = ""; adown = ""
            for (jj = 1; jj <= m; jj++) {
              rr = GROW[gi, jj]
              if (index(RKEY[rr], "{inst}") == 0) continue
              rc = eval_row(rr, INST[i])
              if (rc == 2) {
                iskip = 1
                # 原因里写**规则里的 key 模板**（实例名已在同一句里列出）
                if (skipkey == "") { skipkey = RKEY[rr]; skipreason = E_REASON }
                break
              }
              if (rc != 1) { ok = 0; break }
              acc = (acc == "") ? E_ACT : acc " " E_ACT
              if (aev == "") { aev = E_EV; asrc = E_SRC }
              if (E_DOWN != "") adown = E_DOWN
            }
            if (iskip) {
              nskip++
              SKIPI[nskip] = INST[i]
              continue
            }
            if (ok && gok) {
              hni++
              HITI[hni] = INST[i]
              if (hact == "") { hact = acc; hev = aev; hsrc = asrc }
              if (adown != "") hdown = adown
            }
          }
          if (hni > 0) {
            if (hni > 1) {
              ilist = ""
              for (i = 1; i <= hni && i <= 3; i++) ilist = (ilist == "") ? HITI[i] : ilist ", " HITI[i]
              if (hni > 3) ilist = ilist " 等"
              hact = hact "（命中 " hni " 个实例：" ilist "）"
            }
            if (nskip > 0) {
              ilist = ""
              for (i = 1; i <= nskip && i <= 3; i++) ilist = (ilist == "") ? SKIPI[i] : ilist ", " SKIPI[i]
              if (nskip > 3) ilist = ilist " 等"
              hact = hact "（另有 " nskip " 个实例缺事实未判定：" ilist "）"
            }
            emit(id, (hdown != "" ? hdown : st), sv, ti, hact, gexp, hev, im, hi, ru, hsrc)
          } else if (!gok && greason != "") {
            emit(id, "SKIP", sv, ti, greason, gexp, "", im, hi, ru, "")
          } else if (nskip > 0) {
            # 命中 0 个但存在不可判定的实例 → SKIP（绝不 PASS："全都没问题"这句话不成立）
            ilist = ""
            for (i = 1; i <= nskip && i <= 3; i++) ilist = (ilist == "") ? SKIPI[i] : ilist ", " SKIPI[i]
            if (nskip > 3) ilist = ilist " 等"
            emit(id, "SKIP", sv, ti, \
              "实例 " nskip " 个（" ilist "）缺判定所需事实，无法判定（不计入 PASS）；缺 key：" skipkey \
              (skipreason == "" ? "" : "（" skipreason "）"), gexp, "", im, hi, ru, "")
          } else {
            ilist = ""
            for (i = 1; i <= ni && i <= 3; i++) ilist = (ilist == "") ? INST[i] : ilist ", " INST[i]
            if (ni > 3) ilist = ilist " 等"
            emit(id, "PASS", sv, ti, "实例 " ni " 个（" ilist "）均未命中", gexp, "", im, hi, ru, "")
          }
          continue
        }

        # 单行 / 同 key 多行组
        rc_all = 1; act = ""; ev = ""; src = ""; reason = ""; down = ""
        for (jj = 1; jj <= m; jj++) {
          rr = GROW[gi, jj]
          rc = eval_row(rr, "")
          if (rc == 2) { rc_all = 2; reason = E_REASON; break }
          if (rc != 1) rc_all = 0
          act = (act == "") ? E_ACT : act " / " E_ACT
          if (ev == "" && E_EV != "") { ev = E_EV; src = E_SRC }
          if (E_DOWN != "") down = E_DOWN
        }
        if (rc_all == 2) emit(id, "SKIP", sv, ti, reason, gexp, "", im, hi, ru, "")
        else if (rc_all == 1) emit(id, (down != "" ? down : st), sv, ti, act, gexp, ev, im, hi, ru, src)
        else emit(id, "PASS", sv, ti, act, gexp, ev, im, hi, ru, src)
      }

      exit 0
    }
  ' >"$out"
  local rc=$?

  rm -rf "$tmp"
  if [ "$rc" -ne 0 ]; then
    log_err "rules_run: 规则判定失败（awk rc=$rc），findings.tsv 可能不完整: $out"
    return 1
  fi
  return 0
}
