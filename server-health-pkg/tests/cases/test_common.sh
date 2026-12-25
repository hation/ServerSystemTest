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

testcase_run_cmd_always_returns_zero() {
  run_cmd 5 "$SH_TMP/rz.txt" bash -c 'exit 7'
  assert_eq 0 "$?" "run_cmd 恒返回 0（失败码只进 .rc）"
  assert_eq 7 "$(cat "$SH_TMP/rz.txt.rc")" "失败退出码写入 .rc"

  run_cmd 2 "$SH_TMP/rz2.txt" bash -c 'sleep 5'
  assert_eq 0 "$?" "超时同样返回 0"
  assert_eq 124 "$(cat "$SH_TMP/rz2.txt.rc")" "超时仍记 124"
}

# 模拟目标机没有 GNU timeout：用裁剪后的 PATH 跑 run_cmd，断言 124 且**孙进程**被带走。
# 用 PATH 裁剪而不是真去卸载 timeout；同时不链 setsid，覆盖 set -m 进程组那条退化分支。
testcase_run_cmd_without_gnu_timeout_kills_process_group() {
  local bindir="$SH_TMP/no-timeout/bin"
  local tag="sht-sleep-$$"
  local sleeper="$SH_TMP/no-timeout/$tag"
  local rcfile="$SH_TMP/no-timeout/out.rc"

  rm -rf "$SH_TMP/no-timeout"
  mkdir -p "$bindir"

  local c p
  for c in bash sleep cat mkdir rm tr date awk grep sed mktemp; do
    p=$(command -v "$c" 2>/dev/null) && ln -sf "$p" "$bindir/$c"
  done
  ln -sf "$(command -v sleep)" "$sleeper"

  (
    PATH="$bindir"
    export PATH
    # 末尾加 `; :` 强制 bash 为 sleep 单独 fork（否则 bash -c 会把唯一命令 exec 掉，
    # 根本不存在孙进程，用例就测不出进程组清理）
    run_cmd 2 "$SH_TMP/no-timeout/out.txt" bash -c "$sleeper 30; :"
    cat "$SH_TMP/no-timeout/out.txt.rc" >"$rcfile"
  )

  assert_eq 124 "$(cat "$rcfile" 2>/dev/null)" "无 GNU timeout 时超时仍记 124"

  local i remaining=1
  for i in 1 2 3 4 5; do
    remaining=$(ps -eo args= 2>/dev/null | grep -c "[s]ht-sleep-$$")
    [ "$remaining" -eq 0 ] && break
    sleep 1
  done
  assert_eq 0 "$remaining" "超时后孙进程必须被终止（进程组清理）"
}

testcase_sanitize_text() {
  assert_eq 0 "$(printf 'password=abc123\ncpu ok\n' | sanitize_text | grep -c password)" "密码行被过滤"
  assert_eq 'cpu ok' "$(printf 'password=abc123\ncpu ok\n' | sanitize_text)" "非敏感行原样保留"
}
