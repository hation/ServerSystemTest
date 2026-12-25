#!/usr/bin/env bash
# fact 契约用例：facts/<domain>.tsv 每行 5 列、同 key 允许多行、值内制表符被压平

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
