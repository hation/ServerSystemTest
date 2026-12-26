#!/usr/bin/env bash
# 规则引擎用例（设计 §4.5 / 计划 Task 7）：
#   实例作用域、缺 key 退 SKIP、值含 | 与中文、多行同 key、计数边界、
#   规则文件自检、Profile 分级（verified / kernel_lock）、actual 截断与真实证据
. "$SH_PKG_DIR/lib/profile.sh"
. "$SH_PKG_DIR/lib/rules.sh"

RULES="$SH_PKG_DIR/rules"
WORK="$SH_TMP/work/test_rules-out"
mkdir -p "$WORK"
export WORK

# 规则引擎的期望值来自 Profile，用例之间必须复位（同一个子 shell 内全局可见）
_rules_unload_profile() {
  PROFILE_FILE=''
  PROFILE_NAME=''
}

_rules_tmpfile() {
  mkdir -p "$SH_TMP/work/test_rules-in"
  printf '%s/work/test_rules-in/%s.rules' "$SH_TMP" "${1-}"
}

# findings 的第 7 列（evidence）——assert.sh 只提供 count/status/actual 三个取值助手
_rules_findings_col() {
  local f="$WORK/findings.tsv"
  [ -r "$f" ] || {
    printf '\n'
    return 0
  }
  awk -F'\t' -v id="${1-}" -v col="${2-2}" '$1 == id { print $col; exit }' "$f"
}

# 一个 id 在 findings.tsv 里必须恰好一行（每个 id 一个结论，不按实例分行）
testcase_inst_scope_only_bad_instance() {
  _rules_unload_profile
  fact_reset
  fact_add nic 'nic.0000:01:00.0.driver' 'mlx5_core' 'raw/lspci-nnk.txt:1'
  fact_add nic 'nic.0000:01:00.0.netdev_count' '2' 'raw/net-bdf-map.txt:1'
  fact_add nic 'nic.0000:02:00.0.driver' 'mlx5_core' 'raw/lspci-nnk.txt:9'
  fact_add nic 'nic.0000:02:00.0.netdev_count' '0' 'raw/net-bdf-map.txt:9'
  rules_run "$RULES" --only 50-network
  assert_eq 0 "$?" "50-network 规则加载并执行成功"
  assert_eq '1' "$(findings_count NET-003)" "只有坏的那个实例触发（id 只出一行）"
  assert_contains "$(findings_actual NET-003)" '0000:02:00.0' "证据指向坏实例"
  assert_not_contains "$(findings_actual NET-003)" '0000:01:00.0' "好的实例不进 actual"
}

# 多个实例同时坏 → 仍是一个 id 一行，actual 汇总所有命中实例
testcase_inst_scope_multi_instance_aggregated() {
  _rules_unload_profile
  fact_reset
  fact_add nic 'nic.0000:01:00.0.netdev_count' '2' 'raw/net-bdf-map.txt:1'
  fact_add nic 'nic.0000:02:00.0.netdev_count' '0' 'raw/net-bdf-map.txt:9'
  fact_add nic 'nic.0000:03:00.0.netdev_count' '0' 'raw/net-bdf-map.txt:17'
  rules_run "$RULES" --only 50-network
  assert_eq '1' "$(findings_count NET-003)" "两个坏实例仍只产出一行结论"
  assert_eq 'FAIL' "$(findings_status NET-003)" "驱动绑定但无网口 → FAIL"
  assert_contains "$(findings_actual NET-003)" '0000:02:00.0' "actual 含第一个坏实例"
  assert_contains "$(findings_actual NET-003)" '0000:03:00.0' "actual 含第二个坏实例"
  assert_contains "$(findings_actual NET-003)" '命中 2 个实例' "actual 注明命中实例数"
}

# 缺 key 必须退 SKIP（不是 FAIL、不是 PASS），且 SKIP 必须写原因
testcase_missing_key_is_skip() {
  _rules_unload_profile
  local f
  f=$(_rules_tmpfile missing)
  printf 'NET-003|FAIL|P0|nic.{inst}.driver|eq|mlx5_core|t|h|docs/runbook/NET-003.md|i\n' >"$f"
  fact_reset
  rules_run "$SH_TMP/work/test_rules-in" --rules-file "$f"
  assert_eq 'SKIP' "$(findings_status NET-003)" "缺 key 退 SKIP 而不是 FAIL"
  assert_contains "$(findings_actual NET-003)" 'nic.{inst}.driver' "SKIP 原因写明缺哪个 key"
}

# BMC-00x 的 id/status/severity 必须与带外 windows/Collect-Bmc.ps1 一致（设计 §6 唯一口径）。
# 带外一侧由 tests/windows/test_collect_bmc.ps1 的 oob_ids_match_inband_rules 反向校验；
# 改任一侧都必须同时改另一侧与这里。
testcase_bmc_ids_aligned_with_oob() {
  _rules_unload_profile
  fact_reset
  fact_add bmc 'bmc.available' 'no' 'raw/bmc-probe.txt:1' '无 /dev/ipmi0'
  fact_add bmc 'bmc.sensor.CPU0_Temp.status' 'cr' 'raw/bmc-sensor-list.txt:3' 'CPU0 Temp = cr'
  fact_add bmc 'bmc.psu.redundancy' 'degraded' 'raw/bmc-sdr-psu.txt:2' 'PS2 Status = cr'
  fact_add bmc 'bmc.sel.critical.count' '2' 'raw/bmc-sel-elist.txt:2' 'SEL 条目 9 条，Critical 2 条'
  rules_run "$RULES" --only 60-software
  assert_eq 'INFO' "$(findings_status BMC-001)" "BMC-001=INFO（带内 IPMI 不可用，只提醒）"
  assert_eq 'P2' "$(awk -F'\t' '$1 == "BMC-001" { print $3; exit }' "$WORK/findings.tsv")" \
    "BMC-001 级别 P2"
  assert_eq 'WARN' "$(findings_status BMC-002)" "BMC-002=WARN（传感器非 ok，与带外一致）"
  assert_eq 'P2' "$(awk -F'\t' '$1 == "BMC-002" { print $3; exit }' "$WORK/findings.tsv")" \
    "BMC-002 级别 P2（Critical 传感器也不升级，两端同口径）"
  assert_eq 'WARN' "$(findings_status BMC-003)" "BMC-003=WARN（PSU 冗余降级）"
  assert_eq 'P1' "$(awk -F'\t' '$1 == "BMC-003" { print $3; exit }' "$WORK/findings.tsv")" \
    "BMC-003 级别 P1"
  assert_eq 'FAIL' "$(findings_status BMC-004)" "BMC-004=FAIL（SEL Critical，与带外一致）"
  assert_eq 'P0' "$(awk -F'\t' '$1 == "BMC-004" { print $3; exit }' "$WORK/findings.tsv")" \
    "BMC-004 级别 P0"
  assert_eq 'SKIP' "$(findings_status BMC-006)" "带内不产 bmc.asset.problem → BMC-006 恒 SKIP（兜底行）"
}

# 值里含 | 与中文不得破坏 11 列
testcase_value_with_pipe_and_chinese() {
  _rules_unload_profile
  local f
  f=$(_rules_tmpfile pipe)
  printf 'SW-001|WARN|P2|sw.journal_err.top|contains|含竖线|中文标题|中文提示|docs/runbook/SW-001.md|中文影响\n' >"$f"
  fact_reset
  fact_add sw 'sw.journal_err.top' '中文 错误|含竖线' 'raw/sw-journalctl-err.txt:3' '出现 7 次'
  rules_run "$SH_TMP/work/test_rules-in" --rules-file "$f"
  assert_eq 0 "$?" "含 | 与中文的 fact 不破坏执行"
  assert_eq 'WARN' "$(findings_status SW-001)" "contains 命中 → WARN"
  assert_contains "$(findings_actual SW-001)" '中文 错误|含竖线' "actual 原样保留 | 与中文"
  assert_tsv_columns "$WORK/findings.tsv" 11 "findings 恒为 11 列"
}

# 同一个 key 多行（多盘/多网口/多传感器）不能被"只取第一行"吞掉
testcase_multi_row_same_key_not_swallowed() {
  _rules_unload_profile
  fact_reset
  fact_add storage 'storage.smart.sda.health' 'PASSED' 'raw/smart-sda.txt:4'
  fact_add storage 'storage.smart.sdb.health' 'PASSED' 'raw/smart-sdb.txt:4'
  fact_add storage 'storage.smart.sdc.health' 'FAILED' 'raw/smart-sdc.txt:4'
  rules_run "$RULES" --only 40-storage
  assert_eq 'FAIL' "$(findings_status STO-003)" "第三块盘 SMART FAILED 必须被抓到"
  assert_contains "$(findings_actual STO-003)" 'storage.smart.sdc.health' "actual 指向真正失败的盘"
  assert_eq 'raw/smart-sdc.txt:4' "$(_rules_findings_col STO-003 7)" "evidence 取命中行的真实证据"

  fact_reset
  fact_add storage 'storage.smart.sda.health' 'PASSED' 'raw/smart-sda.txt:4'
  fact_add storage 'storage.smart.sdb.health' 'PASSED' 'raw/smart-sdb.txt:4'
  rules_run "$RULES" --only 40-storage
  assert_eq 'PASS' "$(findings_status STO-003)" "全部 PASSED → PASS"
}

# count_lt 边界：等于阈值不触发
testcase_count_lt_boundary() {
  _rules_unload_profile
  local f
  f=$(_rules_tmpfile countlt)
  printf 'SW-901|WARN|P2|net.*.operstate|count_lt|2|t|h|docs/runbook/SW-901.md|i\n' >"$f"
  fact_reset
  fact_add net 'net.enp1s0.operstate' 'up' 'raw/net-a.txt:1'
  fact_add net 'net.enp2s0.operstate' 'up' 'raw/net-a.txt:2'
  rules_run "$SH_TMP/work/test_rules-in" --rules-file "$f"
  assert_eq 'PASS' "$(findings_status SW-901)" "匹配数 == 阈值（2）不触发"

  fact_reset
  fact_add net 'net.enp1s0.operstate' 'up' 'raw/net-a.txt:1'
  rules_run "$SH_TMP/work/test_rules-in" --rules-file "$f"
  assert_eq 'WARN' "$(findings_status SW-901)" "匹配数 < 阈值触发"
}

# count_gt 边界：等于阈值不触发
testcase_count_gt_boundary() {
  _rules_unload_profile
  local f
  f=$(_rules_tmpfile countgt)
  printf 'SW-902|WARN|P2|net.*.operstate|count_gt|2|t|h|docs/runbook/SW-902.md|i\n' >"$f"
  fact_reset
  fact_add net 'net.enp1s0.operstate' 'up' 'raw/net-a.txt:1'
  fact_add net 'net.enp2s0.operstate' 'down' 'raw/net-a.txt:2'
  rules_run "$SH_TMP/work/test_rules-in" --rules-file "$f"
  assert_eq 'PASS' "$(findings_status SW-902)" "匹配数 == 阈值（2）不触发"

  fact_add net 'net.enp3s0.operstate' 'up' 'raw/net-a.txt:3'
  rules_run "$SH_TMP/work/test_rules-in" --rules-file "$f"
  assert_eq 'WARN' "$(findings_status SW-902)" "匹配数 > 阈值触发"
}

# _rules_selfcheck_dir <dir>：规则文件自检（对任意目录都能跑，便于用坏样本证明自检真的会红）
#   覆盖：列数、id 形态、状态/级别/算子取值、impact 非空、runbook 形态、无 tab/CR、
#        阈值可比较、{inst} 与 * 不混用、anchor 值形态、
#        **同 id 一致性（整文件范围，不只看相邻行）**、**跨文件 id 去重**。
#   命中问题：每处打印一行说明并最终返回 1（不调 _assert_fail，便于用例断言具体命中了什么）。
_rules_selfcheck_dir() {
  local dir=${1-}
  local OPS=' eq ne lt gt contains in regex missing count_lt count_gt delta_gt profile_eq profile_pci profile_absent gt_profile vermagic_match '
  local f line n per_file fields id status sev key op val title hint run impact tk tv bad=0
  local -A seen=() seen_file=() seen_line=()
  for f in "$dir"/*.rules; do
    [ -f "$f" ] || continue
    n=0
    per_file=0
    while IFS= read -r line; do
      n=$((n + 1))
      case "$line" in
        '' | '#'*) continue ;;
      esac
      per_file=$((per_file + 1))
      case "$line" in
        *$'\t'*)
          printf '%s:%d 不得含制表符（会破坏 TSV 列）\n' "${f##*/}" "$n"
          bad=$((bad + 1))
          ;;
      esac
      case "$line" in
        *$'\r'*)
          printf '%s:%d 带 CRLF\n' "${f##*/}" "$n"
          bad=$((bad + 1))
          ;;
      esac
      fields=$(printf '%s' "$line" | awk -F'|' '{ print NF }')
      if [ "$fields" != 10 ]; then
        printf '%s:%d 列数应为 10（实际 %s）\n' "${f##*/}" "$n" "$fields"
        bad=$((bad + 1))
        continue
      fi
      IFS='|' read -r id status sev key op val title hint run impact <<<"$line"
      case "$id" in
        SYS-[0-9][0-9][0-9] | APP-[0-9][0-9][0-9] | RAS-[0-9][0-9][0-9] | PCI-[0-9][0-9][0-9] | \
          STO-[0-9][0-9][0-9] | NET-[0-9][0-9][0-9] | SW-[0-9][0-9][0-9] | BMC-[0-9][0-9][0-9]) ;;
        *)
          printf '%s:%d 非法 id（应形如 NET-003）：[%s]\n' "${f##*/}" "$n" "$id"
          bad=$((bad + 1))
          ;;
      esac
      case "$status" in
        PASS | WARN | FAIL | INFO | SKIP) ;;
        *)
          printf '%s:%d 非法状态：[%s]\n' "${f##*/}" "$n" "$status"
          bad=$((bad + 1))
          ;;
      esac
      case "$sev" in
        P0 | P1 | P2 | P3) ;;
        *)
          printf '%s:%d 非法级别：[%s]\n' "${f##*/}" "$n" "$sev"
          bad=$((bad + 1))
          ;;
      esac
      case "$OPS" in
        *" $op "*) ;;
        *)
          printf '%s:%d 非法算子：[%s]\n' "${f##*/}" "$n" "$op"
          bad=$((bad + 1))
          ;;
      esac
      if [ -z "$key" ]; then
        printf '%s:%d key 不能为空\n' "${f##*/}" "$n"
        bad=$((bad + 1))
      fi
      if [ -z "$title" ]; then
        printf '%s:%d title 不能为空\n' "${f##*/}" "$n"
        bad=$((bad + 1))
      fi
      if [ -z "$hint" ]; then
        printf '%s:%d hint 不能为空\n' "${f##*/}" "$n"
        bad=$((bad + 1))
      fi
      if [ -z "$impact" ]; then
        printf '%s:%d impact 不能为空（空值只能靠 severity 默认文案兜底，规则文件必须显式写）\n' "${f##*/}" "$n"
        bad=$((bad + 1))
      fi
      case "$run" in
        docs/runbook/*.md) ;;
        *)
          printf '%s:%d runbook 应形如 docs/runbook/<ID>.md：[%s]\n' "${f##*/}" "$n" "$run"
          bad=$((bad + 1))
          ;;
      esac
      # 同 id 多行 = AND：状态/级别/标题/提示/runbook/impact 必须一致。
      # 必须做**整文件范围**比对：只比相邻行时，末尾再注入一行冲突照样能过（曾经的盲区）。
      if [ -n "${seen[$id]:-}" ]; then
        if [ "${seen[$id]}" != "$status|$sev|$title|$hint|$run|$impact" ]; then
          printf '%s:%d 同 id 组不一致（id=%s 首次出现于 %s:%s）\n' \
            "${f##*/}" "$n" "$id" "${seen_file[$id]}" "${seen_line[$id]:-?}"
          bad=$((bad + 1))
        fi
      else
        seen[$id]="$status|$sev|$title|$hint|$run|$impact"
        seen_file[$id]="${f##*/}"
        seen_line[$id]=$n
      fi
      # 跨文件 id 去重：同 id 的多行只能写在同一文件里，否则一个 id 会有两个结论来源
      if [ "${seen_file[$id]}" != "${f##*/}" ]; then
        printf '%s:%d id %s 跨文件重复（已在 %s 出现）\n' "${f##*/}" "$n" "$id" "${seen_file[$id]}"
        bad=$((bad + 1))
      fi
      # 计数类阈值必须可比较
      case "$op" in
        count_lt | count_gt | lt | gt | delta_gt)
          if [[ ! "$val" =~ ^-?[0-9]+(\.[0-9]+)?$ ]]; then
            printf '%s:%d %s 的值必须是数字：[%s]\n' "${f##*/}" "$n" "$op" "$val"
            bad=$((bad + 1))
          fi
          ;;
        gt_profile)
          # 形如 <阈值key>:<默认值>，默认值必须是**严格数字**（85abc 这种旧写法必须被抓住）
          case "$val" in
            *:*) tk=${val%:*} ; tv=${val##*:} ;;
            *) tk='' ; tv='' ;;
          esac
          case "$tk" in
            '' | *[!A-Za-z0-9._-]*)
              printf '%s:%d gt_profile 的值应为 <阈值key>:<默认值>：[%s]\n' "${f##*/}" "$n" "$val"
              bad=$((bad + 1))
              ;;
            *)
              if [[ ! "$tv" =~ ^-?[0-9]+(\.[0-9]+)?$ ]]; then
                printf '%s:%d gt_profile 的默认值必须是数字：[%s]\n' "${f##*/}" "$n" "$val"
                bad=$((bad + 1))
              fi
              ;;
          esac
          ;;
        missing)
          # 缺 key 类规则的 value 只有两种合法形态：`-`（不带锚点）或 `anchor:<含 * 的 key 模式>`
          case "$val" in
            '-') ;;
            anchor:*'*'*) ;;
            *)
              printf '%s:%d missing 的 value 应为 - 或 anchor:<含 * 的 key 模式>：[%s]\n' "${f##*/}" "$n" "$val"
              bad=$((bad + 1))
              ;;
          esac
          ;;
      esac
      # 通配与实例作用域不能混用（{inst} 展开与 * 聚合是两套语义）
      case "$key" in
        *'{inst}'*)
          case "$key" in
            *'*'*)
              printf '%s:%d {inst} 与 * 不能同时出现：[%s]\n' "${f##*/}" "$n" "$key"
              bad=$((bad + 1))
              ;;
          esac
          ;;
      esac
    done <"$f"
    if [ "$per_file" -lt 8 ] || [ "$per_file" -gt 15 ]; then
      printf '%s 规则条数应在 8..15（实际 %s）\n' "${f##*/}" "$per_file"
      bad=$((bad + 1))
    fi
  done
  [ "$bad" -eq 0 ] && return 0
  return 1
}

# 五份规则文件自检必须通过（列数/取值/同 id 一致/跨文件去重/阈值严格数字/impact 非空）
testcase_rule_files_selfcheck() {
  local out
  out=$(_rules_selfcheck_dir "$RULES" 2>&1)
  if [ -n "$out" ]; then
    _assert_fail "五份规则文件自检不通过" "$out"
  fi
  local files=0
  files=$(printf '%s\n' "$RULES"/*.rules | wc -l | tr -d ' ')
  assert_eq '5' "$files" "规则文件应有五份"
}

# 自检本身必须真会红：用坏样本证明"非相邻同 id 冲突 / 跨文件重复 / 非数字默认值 / 空 impact"都能被抓到
testcase_rule_selfcheck_detects_blind_spots() {
  local d="$SH_TMP/work/rules-bad"
  mkdir -p "$d"
  # ① 同 id 冲突**不相邻**（中间夹一条别的 id）——只比相邻行的旧自检会放过
  cat >"$d/10-a.rules" <<'EOF'
SW-101|FAIL|P2|sw.a|eq|1|t|h|docs/runbook/SW-101.md|i
SW-102|FAIL|P2|sw.b|eq|1|t|h|docs/runbook/SW-102.md|i
SW-101|WARN|P2|sw.c|eq|1|t|h|docs/runbook/SW-101.md|i
EOF
  # ② 跨文件重复 id；③ gt_profile 默认值 `85abc`；④ impact 为空
  cat >"$d/20-b.rules" <<'EOF'
SW-101|FAIL|P2|sw.d|eq|1|t|h|docs/runbook/SW-101.md|i
SW-103|WARN|P2|sw.e|gt_profile|disk.pct:85abc|t|h|docs/runbook/SW-103.md|i
SW-104|WARN|P2|sw.f|eq|1|t|h|docs/runbook/SW-104.md|
EOF
  local out rc
  out=$(_rules_selfcheck_dir "$d" 2>&1)
  rc=$?
  assert_eq 1 "$rc" "坏样本必须被自检抓出来"
  assert_contains "$out" 'SW-101' "抓到同 id 冲突（含不相邻）与跨文件重复"
  assert_contains "$out" '同 id 组不一致' "抓到的原因写明同 id 组不一致"
  assert_contains "$out" '跨文件重复' "抓到跨文件 id 重复"
  assert_contains "$out" 'gt_profile 的默认值必须是数字' "抓到 gt_profile 默认值 85abc"
  assert_contains "$out" 'impact 不能为空' "抓到 impact 为空"
}

# 规则文件里的 id 必须能被引擎完整加载（每个 id 恰好一条结论）
testcase_all_rule_ids_produce_one_finding() {
  _rules_unload_profile
  fact_reset
  rules_run "$RULES"
  assert_eq 0 "$?" "五份规则文件全部加载成功"
  local total ids
  total=$(awk 'END { print NR + 0 }' "$WORK/findings.tsv")
  ids=$(awk -F'\t' '{ print $1 }' "$WORK/findings.tsv" | sort -u | wc -l | tr -d ' ')
  assert_eq "$ids" "$total" "每个 id 只产出一行结论"
  assert_tsv_columns "$WORK/findings.tsv" 11 "findings 恒为 11 列"
  assert_eq '0' "$(awk -F'\t' '$2 == "FAIL" || $2 == "WARN" { c++ } END { print c + 0 }' "$WORK/findings.tsv")" \
    "无任何事实时不得凭空 FAIL/WARN"
}

# profile_verified=no：期望比对不符只降级为 WARN
testcase_profile_verified_no_downgrades_pci_mismatch() {
  _rules_unload_profile
  profile_load r6240h0-ubuntu2404-gpu
  assert_eq 'no' "$(profile_verified)" "该 Profile verified=no"
  fact_reset
  fact_add pci 'pci.10de:2684.count' '1' 'raw/lspci-nnk.txt:10'
  fact_add pci 'pci.10de:2684.driver' 'nvidia' 'raw/lspci-nnk.txt:12'
  fact_add pci 'pci.15b3:101d.count' '1' 'raw/lspci-nnk.txt:20'
  fact_add pci 'pci.15b3:101d.driver' 'mlx5_core' 'raw/lspci-nnk.txt:21'
  fact_add pci 'pci.8086:1521.count' '2' 'raw/lspci-nnk.txt:30'
  fact_add pci 'pci.8086:1521.driver' 'igb' 'raw/lspci-nnk.txt:31'
  rules_run "$RULES" --only 30-ras-pcie
  assert_eq 'WARN' "$(findings_status PCI-001)" "verified=no：数量不符降 WARN"
  assert_contains "$(findings_actual PCI-001)" '15b3:101d' "actual 指向不符的期望项"
}

# verified=yes 的机型：同样的不符保留 FAIL
testcase_profile_verified_yes_keeps_fail() {
  _rules_unload_profile
  profile_load h620-g50-ubuntu2404
  assert_eq 'yes' "$(profile_verified)" "该 Profile verified=yes"
  fact_reset
  fact_add pci 'pci.15b3:101d.count' '1' 'raw/lspci-nnk.txt:20'
  fact_add pci 'pci.15b3:101d.driver' 'mlx5_core' 'raw/lspci-nnk.txt:21'
  rules_run "$RULES" --only 30-ras-pcie
  assert_eq 'FAIL' "$(findings_status PCI-001)" "verified=yes：数量不符保留 FAIL"
}

# kernel_lock=base：补丁号差异 → WARN；基础版本差异 → FAIL
testcase_kernel_lock_base_patch_diff_is_warn() {
  _rules_unload_profile
  profile_load h620-g50-ubuntu2404
  assert_eq 'base' "$(profile_kernel_lock_mode)" "该 Profile kernel_lock=base"
  fact_reset
  fact_add env 'kernel' '6.8.0-99-generic' 'raw/detect-uname-kernel.txt:1'
  rules_run "$RULES" --only 10-platform
  assert_eq 'WARN' "$(findings_status SYS-003)" "基础版本一致、补丁号不同 → WARN"
  assert_contains "$(findings_actual SYS-003)" '6.8.0-99-generic' "actual 给出真实内核版本"
}

testcase_kernel_lock_base_major_diff_is_fail() {
  _rules_unload_profile
  profile_load h620-g50-ubuntu2404
  fact_reset
  fact_add env 'kernel' '6.9.0-71-generic' 'raw/detect-uname-kernel.txt:1'
  rules_run "$RULES" --only 10-platform
  assert_eq 'FAIL' "$(findings_status SYS-003)" "基础版本不同 → FAIL"
}

# kernel_lock=off：整条规则退 SKIP 并写原因
testcase_kernel_lock_off_is_skip() {
  _rules_unload_profile
  profile_load generic-kylin-v10
  assert_eq 'off' "$(profile_kernel_lock_mode)" "该 Profile kernel_lock=off"
  fact_reset
  fact_add env 'kernel' '5.10.0-1-generic' 'raw/detect-uname-kernel.txt:1'
  rules_run "$RULES" --only 10-platform
  assert_eq 'SKIP' "$(findings_status SYS-003)" "kernel_lock=off → SKIP"
  assert_contains "$(findings_actual SYS-003)" 'kernel_lock' "SKIP 原因写明 kernel_lock"
}

# actual 截断到 200 字符以内，evidence 用被命中 fact 的真实证据（不得编造）
testcase_actual_truncated_and_evidence_real() {
  _rules_unload_profile
  local f long
  f=$(_rules_tmpfile trunc)
  printf 'SW-903|WARN|P2|sw.journal_err.top|contains|xx|t|h|docs/runbook/SW-903.md|i\n' >"$f"
  printf -v long '%*s' 400 ''
  long=${long// /x}
  fact_reset
  fact_add sw 'sw.journal_err.top' "$long" 'raw/sw-journalctl-err.txt:42'
  rules_run "$SH_TMP/work/test_rules-in" --rules-file "$f"
  local act
  act=$(findings_actual SW-903)
  assert_eq 1 "$([ "${#act}" -le 200 ] && echo 1 || echo 0)" "actual 截断到 ≤200 字符（实际 ${#act}）"
  assert_eq 'raw/sw-journalctl-err.txt:42' "$(_rules_findings_col SW-903 7)" "evidence 取自被命中 fact"
  assert_eq 'in-band' "$(_rules_findings_col SW-903 11)" "source 取自被命中 fact"
}

# rules_summary 的格式与计数必须与 findings.tsv 一致
testcase_summary_counts_and_format() {
  _rules_unload_profile
  fact_reset
  fact_add sw 'sw.failed_units.count' '1' 'raw/sw-failed-units-parsed.txt:1'
  rules_run "$RULES" --only 60-software
  local s expect_pass expect_fail expect_skip nfind
  s=$(rules_summary)
  if ! [[ "$s" =~ ^PASS=[0-9]+[[:space:]]WARN=[0-9]+[[:space:]]FAIL=[0-9]+[[:space:]]INFO=[0-9]+[[:space:]]SKIP=[0-9]+$ ]]; then
    _assert_fail "rules_summary 格式应为 PASS=n WARN=n FAIL=n INFO=n SKIP=n" "实际: [$s]"
  fi
  nfind=$(awk 'END { print NR + 0 }' "$WORK/findings.tsv")
  expect_pass=$(awk -F'\t' '$2 == "PASS" { c++ } END { print c + 0 }' "$WORK/findings.tsv")
  expect_fail=$(awk -F'\t' '$2 == "FAIL" { c++ } END { print c + 0 }' "$WORK/findings.tsv")
  expect_skip=$(awk -F'\t' '$2 == "SKIP" { c++ } END { print c + 0 }' "$WORK/findings.tsv")
  assert_contains "$s" "PASS=$expect_pass" "PASS 计数与 findings 一致"
  assert_contains "$s" "FAIL=$expect_fail" "FAIL 计数与 findings 一致"
  assert_contains "$s" "SKIP=$expect_skip" "SKIP 计数与 findings 一致"
  assert_eq 1 "$([ "$expect_fail" -ge 1 ] && echo 1 || echo 0)" "失败服务应触发 FAIL"
  assert_eq 1 "$([ "$nfind" -ge 8 ] && echo 1 || echo 0)" "规则条数应覆盖整份文件"
}

# --only 前缀过滤与 --rules-file 单文件模式
testcase_only_prefix_and_rules_file_filters() {
  _rules_unload_profile
  fact_reset
  rules_run "$RULES" --only 40-storage
  local ids
  ids=$(awk -F'\t' '{ print $1 }' "$WORK/findings.tsv" | sort -u | tr '\n' ' ')
  case "$ids" in
    STO-*) ;;
    *) _assert_fail "--only 40-storage 只应产出 STO-* 结论" "实际: [$ids]" ;;
  esac
  assert_not_contains "$ids" 'NET-' "--only 不加载网络规则"

  local f
  f=$(_rules_tmpfile single)
  printf 'SW-904|INFO|P3|sw.pkg.mgr|eq|apt|t|h|docs/runbook/SW-904.md|i\n' >"$f"
  fact_add sw 'sw.pkg.mgr' 'apt' 'raw/sw-pkgmgr.txt:1'
  rules_run "$SH_TMP/work/test_rules-in" --rules-file "$f"
  assert_eq '1' "$(awk 'END { print NR + 0 }' "$WORK/findings.tsv")" "--rules-file 只产出一条结论"
  assert_eq 'INFO' "$(findings_status SW-904)" "单文件模式状态正确"
}

# STO-002：vermagic 比的是**运行中的内核**（不是 Profile 里的锁定值）
testcase_vermagic_compares_running_kernel() {
  _rules_unload_profile
  profile_load h620-g50-ubuntu2404
  fact_reset
  fact_add env 'kernel' '6.8.0-99-generic' 'raw/detect-uname-kernel.txt:1'
  fact_add storage 'storage.hba.1ff2:20a2.driver_missing_count' '0' 'raw/storage-lspci.txt:63'
  fact_add storage 'storage.hba.1ff2:20a2.modinfo.vermagic' '6.8.0-71-generic SMP mod_unload modversions' 'raw/storage-modinfo.txt:4'
  rules_run "$RULES" --only 40-storage
  assert_eq 'WARN' "$(findings_status STO-002)" "vermagic 与运行内核补丁号不同 → WARN（base 模式）"

  fact_reset
  fact_add env 'kernel' '6.8.0-99-generic' 'raw/detect-uname-kernel.txt:1'
  fact_add storage 'storage.hba.1ff2:20a2.modinfo.vermagic' '6.8.0-99-generic SMP mod_unload modversions' 'raw/storage-modinfo.txt:4'
  rules_run "$RULES" --only 40-storage
  assert_eq 'PASS' "$(findings_status STO-002)" "vermagic 与运行内核一致 → PASS"
}

# 裸机 Profile 的 [expected_absent]：组件存在只记 INFO，绝不 FAIL
testcase_profile_absent_hits_info_not_fail() {
  _rules_unload_profile
  profile_load r3215-barebone
  fact_reset
  fact_add platform 'platform.cpu.count' '64' 'raw/collect-platform-cpuinfo.txt:1'
  fact_add platform 'platform.dimm.count' '0' 'raw/collect-platform-dmidecode-t17.txt:12'
  rules_run "$RULES" --only 30-ras-pcie
  assert_eq 'INFO' "$(findings_status RAS-006)" "期望不存在的组件实际存在 → INFO"
  assert_contains "$(findings_actual RAS-006)" 'cpu' "actual 指出是哪个组件"
}

# 参数错误：目录不存在 / 没有匹配文件 / 未知参数 → 返回 1（绝不静默产出"全绿"）
testcase_rules_run_argument_errors() {
  _rules_unload_profile
  rules_run "$SH_TMP/no-such-dir" >/dev/null 2>&1
  assert_eq 1 "$?" "规则目录不存在 → 返回 1"
  rules_run "$RULES" --only 99-nonexistent >/dev/null 2>&1
  assert_eq 1 "$?" "没有匹配的规则文件 → 返回 1"
  rules_run "$RULES" --bogus >/dev/null 2>&1
  assert_eq 1 "$?" "未知参数 → 返回 1"
}

# {inst} 组内某实例在某行上缺 key → 该实例不可判定，必须计入 skip 集；
# 命中实例数 == 0 且存在 skip 时整条 SKIP（否则"全部实例都缺 key"会假绿成 PASS）。
testcase_inst_missing_key_is_skip_not_pass() {
  # 路径 ①：kernel_lock=off 的 Profile → vermagic 不可判定（STO-002 曾经假绿成 PASS）
  _rules_unload_profile
  profile_load generic-kylin-v10
  fact_reset
  fact_add env 'kernel' '5.10.0-1-generic' 'raw/detect-uname-kernel.txt:1'
  fact_add storage 'storage.hba.1ff2:20a2.modinfo.vermagic' '5.10.0-1-generic SMP mod_unload modversions' \
    'raw/storage-modinfo.txt:4'
  rules_run "$RULES" --only 40-storage
  assert_eq 'SKIP' "$(findings_status STO-002)" "kernel_lock=off 下 vermagic 不可判定 → SKIP（不是 PASS）"
  assert_contains "$(findings_actual STO-002)" '1ff2:20a2' "SKIP 原因写明被跳过的实例"
  assert_contains "$(findings_actual STO-002)" 'storage.hba.{inst}.modinfo.vermagic' "SKIP 原因写明缺哪个 key"
  assert_contains "$(findings_actual STO-002)" 'kernel_lock' "SKIP 原因写明 kernel_lock"

  # 路径 ②：PCI-002 只采到 downstream_empty、没有 presence_detected（两个独立分支）
  #          → 空桥这个 P0 绝不能因为"实例未命中"就判 PASS
  _rules_unload_profile
  fact_reset
  fact_add pci 'pci.0000:00:01.0.downstream_empty' '1' 'raw/collect-pcie-vv.txt:21'
  rules_run "$RULES" --only 30-ras-pcie
  assert_eq 'SKIP' "$(findings_status PCI-002)" "缺 presence_detected 的实例不可判定 → SKIP（不是 PASS）"
  assert_contains "$(findings_actual PCI-002)" 'presence_detected' "SKIP 原因写明缺 presence_detected"
  assert_contains "$(findings_actual PCI-002)" '0000:00:01.0' "SKIP 原因写明被跳过的实例"
}

# NVMe 兜底口径：critical_warning≠0 → collect-storage 写 health=WARN，STO-003 必须判 FAIL
testcase_nvme_warn_health_counts_as_fail() {
  _rules_unload_profile
  fact_reset
  fact_add storage 'storage.smart.nvme0n1.health' 'WARN' 'raw/storage-nvme-smart-log-nvme0n1.txt:7'
  rules_run "$RULES" --only 40-storage
  assert_eq 'FAIL' "$(findings_status STO-003)" "NVMe health=WARN（critical_warning≠0）→ FAIL"
  assert_contains "$(findings_actual STO-003)" 'nvme0n1' "actual 指向该 NVMe 盘"
  assert_eq 'raw/storage-nvme-smart-log-nvme0n1.txt:7' "$(_rules_findings_col STO-003 7)" \
    "evidence 取自 critical_warning 行"
}

# NET-002 的实例集合必须由 anchor（net.*.operstate）展开：
# "有 operstate 但没有 bdf" 的网口才可能被判定（否则缺 bdf 的网口永远不在集合里 = 死规则）
testcase_net002_anchor_expands_instance_set() {
  _rules_unload_profile
  fact_reset
  fact_add net 'net.eth0.operstate' 'up' 'raw/net-sysfs-eth0-operstate.txt:1'
  fact_add net 'net.eth1.operstate' 'up' 'raw/net-sysfs-eth1-operstate.txt:1'
  fact_add net 'net.eth1.bdf' '0000:01:00.0' 'raw/net-bdf-map.txt:9'
  rules_run "$RULES" --only 50-network
  assert_eq 'WARN' "$(findings_status NET-002)" "有 operstate 但无 bdf → WARN"
  assert_contains "$(findings_actual NET-002)" 'eth0' "actual 指向缺 bdf 的 eth0"
  assert_not_contains "$(findings_actual NET-002)" 'eth1' "已映射到 BDF 的 eth1 不进 actual"
  assert_eq 1 "$(findings_count NET-002)" "仍在实例作用域内只产出一行"

  # 两个口都有 bdf → 不命中；此时实例集合完整判定过，才可以 PASS
  fact_add net 'net.eth0.bdf' '0000:02:00.0' 'raw/net-bdf-map.txt:1'
  rules_run "$RULES" --only 50-network
  assert_eq 'PASS' "$(findings_status NET-002)" "全部网口都映射到 BDF → PASS"
}

# FAIL/WARN 必须带真实证据（设备没被枚举到恰是最需要证据的结论）
testcase_fail_warn_always_have_evidence() {
  _rules_unload_profile
  profile_load h620-g50-ubuntu2404
  fact_reset
  # 只采到 1G 网卡的计数与驱动：25G 网卡与 HBA 整卡未枚举（pci.<id>.count 一行都没有）
  fact_add pci 'pci.8086:1521.count' '2' 'raw/collect-pcie-dnnk.txt:30'
  fact_add pci 'pci.8086:1521.driver' 'igb' 'raw/collect-pcie-dnnk.txt:31'
  rules_run "$RULES"
  assert_eq 0 "$?" "五份规则文件全部执行成功"
  local empty
  empty=$(awk -F'\t' '$2 == "FAIL" || $2 == "WARN" { if ($7 == "") c++ } END { print c + 0 }' "$WORK/findings.tsv")
  assert_eq 0 "$empty" "每条 FAIL/WARN 都必须带 evidence"
  assert_eq 'FAIL' "$(findings_status NET-001)" "网卡整卡未枚举到 → FAIL"
  assert_eq 'FAIL' "$(findings_status PCI-001)" "PCI 期望设备未枚举到 → FAIL"
  assert_contains "$(_rules_findings_col NET-001 7)" 'raw/rules-NET-001.txt' \
    "无 raw 证据行时回退到引擎判定说明文件"
  assert_file_exists "$WORK/raw/rules-NET-001.txt" "回退证据文件必须真实存在（不得编造路径）"
  assert_contains "$(cat "$WORK/raw/rules-NET-001.txt" 2>/dev/null)" 'NET-001' "说明文件写明 id"

  # 该域主证据文件存在时优先用它（设备缺失最该引 lspci 的枚举输出）
  printf '0000:00:01.0 Ethernet controller [0200]: Intel Corporation I350\n' \
    >"$WORK/raw/collect-pcie-dnnk.txt"
  rules_run "$RULES"
  assert_eq 'raw/collect-pcie-dnnk.txt:1' "$(_rules_findings_col PCI-001 7)" \
    "pci 域证据文件存在时优先引用它"
  rm -f "$WORK/raw/collect-pcie-dnnk.txt"
}

# actual 截断必须退到合法 UTF-8 字符边界（不产出半个汉字）
testcase_actual_truncation_keeps_utf8_valid() {
  _rules_unload_profile
  local f val act bytes i
  f=$(_rules_tmpfile utf8)
  printf 'SW-905|WARN|P2|sw.journal_err.top|contains|中|t|h|docs/runbook/SW-905.md|i\n' >"$f"
  # 130 个汉字 = 390 字节；200 字节处必然落在第 67 个汉字中间
  val=''
  for ((i = 0; i < 130; i++)); do val="${val}中"; done
  fact_reset
  fact_add sw 'sw.journal_err.top' "$val" 'raw/sw-journalctl-err.txt:7'
  rules_run "$SH_TMP/work/test_rules-in" --rules-file "$f"
  act=$(findings_actual SW-905)
  bytes=$(printf '%s' "$act" | LC_ALL=C wc -c | tr -d ' ')
  assert_eq 1 "$([ "$bytes" -le 200 ] && echo 1 || echo 0)" "actual 按字节截断到 ≤200（实际 ${bytes} 字节）"
  printf '%s' "$act" | iconv -f UTF-8 -t UTF-8 >/dev/null 2>&1
  assert_eq 0 "$?" "截断后仍是合法 UTF-8（不产出半个汉字）"
  assert_eq 1 "$([ "${#act}" -le 200 ] && echo 1 || echo 0)" "按字符口径同样 ≤200（实际 ${#act}）"
}

# impact 为空时按 severity 映射默认文案（设计 §4.5）
testcase_impact_default_by_severity() {
  _rules_unload_profile
  local f n
  f=$(_rules_tmpfile impact)
  printf '%s\n%s\n' \
    'SW-906|WARN|P2|sw.timesync|eq|unsynced|时间未同步|h|docs/runbook/SW-906.md|' \
    'SW-907|FAIL|P0|sw.timesync|eq|unsynced|时间未同步|h|docs/runbook/SW-907.md|' >"$f"
  fact_reset
  fact_add sw 'sw.timesync' 'unsynced' 'raw/sw-timesync.txt:2'
  rules_run "$SH_TMP/work/test_rules-in" --rules-file "$f"
  assert_contains "$(_rules_findings_col SW-906 8)" 'P2' "impact 为空 → 按 P2 生成默认文案"
  assert_contains "$(_rules_findings_col SW-907 8)" 'P0' "impact 为空 → 按 P0 生成默认文案"
  n=$(awk -F'\t' '$8 == "" { c++ } END { print c + 0 }' "$WORK/findings.tsv")
  assert_eq 0 "$n" "findings 的 impact 列不得为空"
}

# [expected_absent] 要支持 disk / riser 两类（白牌裸机 Profile 的 5 条 absent 里有 3 条）
testcase_profile_absent_supports_disk_and_riser() {
  _rules_unload_profile
  profile_load r6240h0-whitelabel-barebone
  fact_reset
  fact_add storage 'storage.disk.sda.model' 'SAMSUNG MZ7L3480' 'raw/storage-sys-sda-model.txt:1'
  fact_add pci 'pci.0000:00:01.0.link_width' 'x8' 'raw/collect-pcie-vv.txt:12'
  rules_run "$RULES" --only 30-ras-pcie
  assert_eq 'INFO' "$(findings_status RAS-006)" "期望不存在的 disk/riser 实际存在 → INFO"
  assert_contains "$(findings_actual RAS-006)" 'disk' "actual 指出 disk 实际存在"
  assert_contains "$(findings_actual RAS-006)" 'riser' "actual 指出 riser 实际存在"
  assert_not_contains "$(findings_actual RAS-006)" 'cpu' "没有对应事实的项不臆断（cpu 仍记 unk）"
}

# FACTS_DIR 缺失必须告警（否则 50 条 SKIP + rc=0 看起来像"跑完了"）；--only '' 属参数错误
testcase_facts_dir_missing_warns_and_empty_only_is_error() {
  _rules_unload_profile
  local FACTS_DIR='' err rc
  err=$(rules_run "$RULES" --only 10-platform 2>&1 >/dev/null)
  rc=$?
  assert_eq 0 "$rc" "facts 目录缺失时仍正常执行（产出 SKIP，不是失败）"
  assert_contains "$err" 'facts 目录不存在' "facts 目录缺失必须 log_warn，不能静默全 SKIP"
  assert_eq 'SKIP' "$(findings_status SYS-003)" "没有 facts 时判定项一律 SKIP"

  rules_run "$RULES" --only '' >/dev/null 2>&1
  assert_eq 2 "$?" "--only 空值视为参数错误返回 2"
}

# "每条判定都有处置手册"这句承诺必须真的成立：
#   rules/*.rules 引用的每个 id 都要有 docs/runbook/<id>.md；
#   反向也不许有多余手册（多出来的多半是拼错 id，或是已删规则留下的死手册）。
#   合法引用集合 = 规则 id ∪ windows/*.ps1 里引用的 runbook（BMC-005 这类带外专用 id 没有带内规则行）。
testcase_every_rule_id_has_runbook() {
  local ids refs md missing extra n_ids
  mkdir -p "$SH_TMP/work"
  ids="$SH_TMP/work/rule-ids.txt"
  refs="$SH_TMP/work/rule-ids-and-oob.txt"
  md="$SH_TMP/work/runbook-ids.txt"
  awk -F'|' '!/^[[:space:]]*#/ && NF >= 10 {
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", $1)
      if ($1 != "") print $1
    }' "$SH_PKG_DIR"/rules/*.rules | sort -u >"$ids"
  {
    cat "$ids"
    # 带外侧把手册名拼在 $runbookBase 之后（'BMC-005.md'），所以按 <ID>.md 片段抓取
    grep -oh '[A-Z][A-Z]*-[0-9][0-9]*\.md' "$SH_PKG_DIR"/windows/*.ps1 2>/dev/null \
      | sed 's|\.md$||'
  } | sort -u >"$refs"
  ls "$SH_PKG_DIR/docs/runbook" 2>/dev/null | sed -n 's/^\(.*\)\.md$/\1/p' | sort -u >"$md"

  n_ids=$(awk 'END { print NR + 0 }' "$ids")
  assert_eq 1 "$([ "$n_ids" -ge 40 ] && echo 1 || echo 0)" "规则 id 数量应覆盖整包（实际 ${n_ids}）"

  missing=$(comm -23 "$ids" "$md" | tr '\n' ' ')
  assert_eq '' "${missing% }" "每个判定 id 都必须有 docs/runbook/<id>.md（缺：${missing% })"

  extra=$(comm -13 "$refs" "$md" | tr '\n' ' ')
  assert_eq '' "${extra% }" "docs/runbook 里不得有没被引用的手册（多：${extra% })"
}

# 快检不采的域（pci.* / net.*.module.*）：SKIP 原因必须点明"快检不含该项，请用 full 补齐"，
# 否则「采集未产出」与「本机没有」会被读成同一句话（这是终审提出的 7 项恒 SKIP 问题）。
testcase_fast_skip_reason_points_to_full() {
  _rules_unload_profile
  fact_reset
  SH_SKIP_KEY_GLOBS='pci.* net.*.module.*'
  export SH_SKIP_KEY_GLOBS
  rules_run "$RULES"
  assert_eq 0 "$?" "带快检跳过清单时规则仍正常执行（不是失败）"
  assert_eq 'SKIP' "$(findings_status PCI-002)" "快检没有 pci 事实 → PCI-002 SKIP"
  assert_contains "$(findings_actual PCI-002)" 'full' "PCI-002 的 SKIP 原因指向 full 补齐"
  assert_contains "$(findings_actual PCI-002)" '快检不含该项' "原因写明是快检没采这个域"
  assert_contains "$(findings_actual NET-006)" 'full' "NET-006（光模块告警）的 SKIP 原因指向 full 补齐"
  assert_contains "$(findings_actual NET-007)" 'full' "NET-007（光模块温度）的 SKIP 原因指向 full 补齐"
  unset SH_SKIP_KEY_GLOBS

  # 没有该清单（全量取证）时不得凭空出现"快检"字样：SKIP 就是真的缺数据
  fact_reset
  rules_run "$RULES" --only 30-ras-pcie
  assert_eq 'SKIP' "$(findings_status PCI-002)" "没有事实时 PCI-002 仍 SKIP"
  assert_not_contains "$(findings_actual PCI-002)" '快检不含该项' "全量取证下 SKIP 原因不得提快检"
}

