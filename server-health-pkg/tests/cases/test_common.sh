#!/usr/bin/env bash
# 公共库契约用例：json_escape / read_sys / run_cmd / sanitize_text

testcase_json_escape() {
  assert_eq 'a\"b\\c' "$(json_escape 'a"b\c')" "引号与反斜杠"
  assert_eq 'a\tb' "$(json_escape "$(printf 'a\tb')")" "制表转义为字面 \\t"
  assert_eq '中文ok' "$(json_escape '中文ok')" "中文原样保留"
}

testcase_read_sys_and_run_cmd() {
  SH_ROOT="$CASE_DIR/root"
  assert_eq 'fake-model' "$(read_sys /sys/class/dmi/id/product_name)" "read_sys 带 SH_ROOT 前缀"
  read_sys /sys/does-not-exist >/dev/null
  assert_eq 1 "$?" "缺文件返回 1"

  run_cmd 2 "$SH_TMP/o.txt" bash -c 'sleep 5'
  assert_eq 124 "$(cat "$SH_TMP/o.txt.rc")" "超时记为 124"

  run_cmd 5 "$SH_TMP/p.txt" bash -c 'echo hi; exit 3'
  assert_eq 3 "$(cat "$SH_TMP/p.txt.rc")" "非零退出码被记录"
  assert_contains "$(cat "$SH_TMP/p.txt")" 'hi' "输出被保留"

  SH_ROOT=""
}

testcase_sanitize_text() {
  assert_eq 0 "$(printf 'password=abc123\ncpu ok\n' | sanitize_text | grep -c password)" "密码行被过滤"
  assert_eq 'cpu ok' "$(printf 'password=abc123\ncpu ok\n' | sanitize_text)" "非敏感行原样保留"
}
