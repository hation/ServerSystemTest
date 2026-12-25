#!/usr/bin/env bash
# 入口用例：版本/帮助/未知子命令/退出码归一化（设计 §7.2：0 无 FAIL / 1 有 FAIL / 2 参数或运行错误 / 3 保留）

testcase_version_and_help_exit_zero() {
  local out rc
  out=$(bash "$SH_PKG_DIR/health.sh" --version 2>/dev/null)
  rc=$?
  assert_eq 0 "$rc" "--version 退出码 0"
  assert_contains "$out" 'server-health' "--version 输出工具名"

  bash "$SH_PKG_DIR/health.sh" --help >/dev/null 2>&1
  assert_eq 0 "$?" "--help 退出码 0"

  bash "$SH_PKG_DIR/health.sh" >/dev/null 2>&1
  assert_eq 0 "$?" "无参数（菜单占位）退出码 0"
}

testcase_unknown_subcommand_exit_2() {
  bash "$SH_PKG_DIR/health.sh" nosuchcmd >/dev/null 2>&1
  assert_eq 2 "$?" "未知子命令退出码 2"
}

# 子命令返回非契约码（127/126/143…）时入口折成 2，避免把 shell 错误码泄漏给调用脚本。
testcase_subcommand_exit_code_normalized() {
  # shellcheck source=../../health.sh
  . "$SH_PKG_DIR/health.sh"

  cmd_probe_ok() { return 0; }
  cmd_probe_one() { return 1; }
  cmd_probe_usage() { return 2; }
  cmd_probe_127() { return 127; }
  cmd_probe_143() { return 143; }

  main probe_ok >/dev/null 2>&1
  assert_eq 0 "$?" "契约码 0 原样透传"
  main probe_one >/dev/null 2>&1
  assert_eq 1 "$?" "契约码 1 原样透传"
  main probe_usage >/dev/null 2>&1
  assert_eq 2 "$?" "契约码 2 原样透传"
  main probe_127 >/dev/null 2>&1
  assert_eq 2 "$?" "127 归一化为 2"
  main probe_143 >/dev/null 2>&1
  assert_eq 2 "$?" "143 归一化为 2"
}
