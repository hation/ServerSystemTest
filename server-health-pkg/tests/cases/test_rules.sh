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

# 五份规则文件自检：列数、id 段、状态/级别/算子取值、同 id 组一致性、无 tab/CR
testcase_rule_files_selfcheck() {
  local files=("$RULES"/10-platform.rules "$RULES"/30-ras-pcie.rules "$RULES"/40-storage.rules \
    "$RULES"/50-network.rules "$RULES"/60-software.rules)
  local OPS=' eq ne lt gt contains in regex missing count_lt count_gt delta_gt profile_eq profile_pci profile_absent gt_profile vermagic_match '
  local f line n fields id status sev key op val title hint run impact
  local prev_status='' prev_status_status=''
  local per_file_rules=0
  for f in "${files[@]}"; do
    if [ ! -f "$f" ]; then
      _assert_fail "规则文件缺失" "缺文件: [$f]"
      continue
    fi
    n=0
    per_file_rules=0
    prev_status=''
    while IFS= read -r line; do
      n=$((n + 1))
      case "$line" in
        '' | '#'*) continue ;;
      esac
      per_file_rules=$((per_file_rules + 1))
      case "$line" in
        *$'\t'*) _assert_fail "${f##*/}:$n 不得含制表符（会破坏 TSV 列）" ;;
      esac
      case "$line" in
        *$'\r'*) _assert_fail "${f##*/}:$n 带 CRLF" ;;
      esac
      fields=$(printf '%s' "$line" | awk -F'|' '{ print NF }')
      if [ "$fields" != 10 ]; then
        _assert_fail "${f##*/}:$n 列数应为 10" "实际: [$fields] 行: [$line]"
        continue
      fi
      IFS='|' read -r id status sev key op val title hint run impact <<<"$line"
      case "$id" in
        SYS-[0-9][0-9][0-9] | APP-[0-9][0-9][0-9] | RAS-[0-9][0-9][0-9] | PCI-[0-9][0-9][0-9] | \
          STO-[0-9][0-9][0-9] | NET-[0-9][0-9][0-9] | SW-[0-9][0-9][0-9] | BMC-[0-9][0-9][0-9]) ;;
        *) _assert_fail "${f##*/}:$n 非法 id（应形如 NET-003）" "实际: [$id]" ;;
      esac
      case "$status" in
        PASS | WARN | FAIL | INFO | SKIP) ;;
        *) _assert_fail "${f##*/}:$n 非法状态" "实际: [$status]" ;;
      esac
      case "$sev" in
        P0 | P1 | P2 | P3) ;;
        *) _assert_fail "${f##*/}:$n 非法级别" "实际: [$sev]" ;;
      esac
      case "$OPS" in
        *" $op "*) ;;
        *) _assert_fail "${f##*/}:$n 非法算子" "实际: [$op]" ;;
      esac
      [ -n "$key" ] || _assert_fail "${f##*/}:$n key 不能为空"
      [ -n "$title" ] || _assert_fail "${f##*/}:$n title 不能为空"
      [ -n "$hint" ] || _assert_fail "${f##*/}:$n hint 不能为空"
      [ -n "$impact" ] || _assert_fail "${f##*/}:$n impact 不能为空"
      case "$run" in
        docs/runbook/*.md) ;;
        *) _assert_fail "${f##*/}:$n runbook 应形如 docs/runbook/<ID>.md" "实际: [$run]" ;;
      esac
      # 同 id 多行 = AND：状态/级别/文案必须一致，否则取哪一行都说不清
      if [ "$prev_status" = "$id" ] && [ "$status" != "$prev_status_status" ]; then
        _assert_fail "${f##*/}:$n 同 id 组的状态不一致" "id=$id 前值=[$prev_status_status] 现值=[$status]"
      fi
      prev_status=$id
      prev_status_status=$status
      # 计数类阈值必须可比较
      case "$op" in
        count_lt | count_gt | lt | gt | delta_gt)
          case "$val" in
            '' | *[!0-9.-]*) _assert_fail "${f##*/}:$n $op 的值必须是数字" "实际: [$val]" ;;
          esac
          ;;
        gt_profile)
          case "$val" in
            *:*[0-9]*) ;;
            *) _assert_fail "${f##*/}:$n gt_profile 的值应为 <阈值key>:<默认值>" "实际: [$val]" ;;
          esac
          ;;
      esac
      # 通配与实例作用域不能混用（{inst} 展开与 * 聚合是两套语义）
      case "$key" in
        *'{inst}'*) case "$key" in *'*'*) _assert_fail "${f##*/}:$n {inst} 与 * 不能同时出现" "实际: [$key]" ;; esac ;;
      esac
    done <"$f"
    if [ "$per_file_rules" -lt 8 ] || [ "$per_file_rules" -gt 15 ]; then
      _assert_fail "${f##*/} 规则条数应在 8..15" "实际: [$per_file_rules]"
    fi
  done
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
