#!/usr/bin/env bash
# fact 契约用例：5 列 TSV、同 key 多行、值压平、source 白名单与作用域、非法输入拒绝

testcase_fact_add_escapes_tab_and_counts_multi_row() {
  fact_reset
  fact_add net 'net.eth0.operstate' 'down' 'raw/ip.txt:7'
  fact_add net 'net.eth1.operstate' 'up'   'raw/ip.txt:8'
  fact_add net 'net.eth0.speed' "$(printf '1000\tMb')" 'raw/ip.txt:7'
  assert_eq 2 "$(fact_count net 'net.*.operstate')" "同 key 多行都要计入"
  assert_eq 'down' "$(fact_get net 'net.eth0.operstate')" "取值取第一条"
  assert_eq '' "$(awk -F'\t' 'NF!=5{print NR}' "$FACTS_DIR/net.tsv")" "每行恰好 5 列"
  assert_eq 1 "$(grep -c "$(printf '1000 Mb')" "$FACTS_DIR/net.tsv")" "值里的 tab 被替换为空格"
}

testcase_fact_add_flattens_newline() {
  fact_reset
  fact_add net 'net.nl.value' "$(printf 'a\nb')" 'raw/ip.txt:1'
  assert_eq 'a b' "$(fact_get net 'net.nl.value')" "换行压成空格"
  assert_eq 1 "$(wc -l <"$FACTS_DIR/net.tsv")" "一条 fact 只占一行"
  assert_eq '' "$(awk -F'\t' 'NF!=5{print NR}' "$FACTS_DIR/net.tsv")" "压平后仍恰好 5 列"
}

testcase_fact_source_default_param_and_whitelist() {
  fact_reset
  fact_source_reset

  fact_add net 'net.src.default' 'v' 'raw/ip.txt:1'
  assert_eq 'in-band' "$(awk -F'\t' '$1=="net.src.default"{print $3}' "$FACTS_DIR/net.tsv")" "默认 source 为 in-band"

  fact_add net 'net.src.explicit' 'v' 'raw/ip.txt:1' '' redfish
  assert_eq 'redfish' "$(awk -F'\t' '$1=="net.src.explicit"{print $3}' "$FACTS_DIR/net.tsv")" "第 6 参数优先于默认值"

  fact_add net 'net.src.bad' 'v' 'raw/ip.txt:1' '' bogus 2>/dev/null
  assert_eq 1 "$?" "非法 source 拒绝写入"
  assert_eq 0 "$(fact_count net 'net.src.bad')" "非法 source 未落盘"
}

testcase_fact_source_env_and_scope_helper() {
  fact_reset
  fact_source_reset

  export SH_FACT_SOURCE=oob-ipmi
  fact_add net 'net.src.env' 'v' 'raw/ipmi.txt:1'
  assert_eq 'oob-ipmi' "$(awk -F'\t' '$1=="net.src.env"{print $3}' "$FACTS_DIR/net.tsv")" "SH_FACT_SOURCE 生效"

  SH_FACT_SOURCE=bogus fact_add net 'net.src.envbad' 'v' 'raw/ipmi.txt:1' 2>/dev/null
  assert_eq 1 "$?" "环境变量非法 source 同样拒绝"

  fact_source_reset
  fact_add net 'net.src.after_reset' 'v' 'raw/ip.txt:1'
  assert_eq 'in-band' "$(awk -F'\t' '$1=="net.src.after_reset"{print $3}' "$FACTS_DIR/net.tsv")" "fact_source_reset 后回到默认"

  with_fact_source vendor-cli fact_add net 'net.src.scoped' 'v' 'raw/vendor.txt:1'
  assert_eq 0 "$?" "作用域助手正常返回"
  assert_eq 'vendor-cli' "$(awk -F'\t' '$1=="net.src.scoped"{print $3}' "$FACTS_DIR/net.tsv")" "作用域内 source 生效"
  assert_eq '' "${SH_FACT_SOURCE:-}" "作用域助手退出后不残留全局态"

  fact_add net 'net.src.after_scoped' 'v' 'raw/ip.txt:1'
  assert_eq 'in-band' "$(awk -F'\t' '$1=="net.src.after_scoped"{print $3}' "$FACTS_DIR/net.tsv")" "作用域助手不粘到后续 fact"

  with_fact_source bogus fact_add net 'net.src.scoped_bad' 'v' 'raw/x.txt:1' 2>/dev/null
  assert_eq 1 "$?" "作用域助手也走白名单"
  assert_eq 0 "$(fact_count net 'net.src.scoped_bad')" "非法作用域未落盘"
}

testcase_fact_add_rejects_bad_input() {
  fact_reset
  fact_source_reset

  fact_add net 'net.ev.empty' 'v' '' 2>/dev/null
  assert_eq 1 "$?" "空 evidence 拒绝写入"

  fact_add net 'net.bad key' 'v' 'raw/ip.txt:1' 2>/dev/null
  assert_eq 1 "$?" "key 含空格拒绝写入"

  fact_add '../etc/passwd' 'net.dom' 'v' 'raw/ip.txt:1' 2>/dev/null
  assert_eq 1 "$?" "domain 含路径分隔符拒绝写入"

  assert_eq 0 "$(fact_count net 'net.*')" "被拒绝的 fact 一条都没落盘"
}

testcase_fact_count_treats_pattern_as_glob_only() {
  fact_reset
  fact_add net 'net.eth0.speed' '1000' 'raw/ip.txt:7'
  fact_add net 'net.eth0.speedx' 'v' 'raw/ip.txt:8'
  fact_add net 'net.eth0Xspeed' 'v' 'raw/ip.txt:9'

  assert_eq 1 "$(fact_count net 'net.eth0.speed')" "点号按字面量匹配，不匹配 eth0Xspeed"
  assert_eq 1 "$(fact_count net 'net.*.speed')" "* 匹配任意字符序列"
  assert_eq 3 "$(fact_count net 'net.*')" "前缀通配"
  assert_eq 2 "$(fact_count net 'net.eth0?speed')" "? 只匹配单个字符"

  # 回归（评审第 1 条）：pattern 里的 \ ^ $ + ( ) | { } 一律按字面量，
  # 且 MUST NOT 触发 awk 的 "escape sequence" 警告。
  local err="$SH_TMP/fact_count_stderr.txt"
  : >"$err"
  assert_eq 0 "$(fact_count net 'net.eth0\.speed' 2>"$err")" "反斜杠按字面量（无此 key）"
  assert_eq 0 "$(fact_count net 'a^b' 2>>"$err")" "^ 按字面量"
  assert_eq 0 "$(fact_count net 'a\$b' 2>>"$err")" '$ 按字面量'
  assert_eq 0 "$(fact_count net 'a+b' 2>>"$err")" "+ 按字面量"
  assert_eq 0 "$(fact_count net 'a(b)|c{d}' 2>>"$err")" "括号/竖线/花括号按字面量"
  assert_eq '' "$(cat "$err")" "元字符 pattern 不产生任何 awk 警告"
}

testcase_fact_get_empty_value_semantics() {
  fact_reset
  fact_add net 'net.empty.value' '' 'raw/ip.txt:1'
  assert_eq 0 "$?" "空值 fact 允许写入（采集器判定为存在但为空）"
  assert_eq 0 "$(fact_get net 'net.empty.value' >/dev/null 2>&1; echo $?)" "key 存在但值为空返回 0"
  assert_eq '' "$(fact_get net 'net.empty.value')" "key 存在但值为空输出空串"
  assert_eq 1 "$(fact_get net 'net.absent.key' >/dev/null 2>&1; echo $?)" "key 不存在返回 1"
  assert_eq 1 "$(fact_get nodomain 'net.empty.value' >/dev/null 2>&1; echo $?)" "domain 文件不存在返回 1"
}
