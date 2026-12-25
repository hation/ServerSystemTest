#!/usr/bin/env bash
# 测试框架自身的回归护栏：验证"框架失效"这类场景不会被记成 PASS。
#
# 做法：在临时目录里造迷你用例文件，用 SH_TEST_CASES_DIR 让**真实的** run-tests.sh 去跑，
# 断言它给出的汇总与退出码。这样行为再次退化（又有假绿）时会在这里报出来。

# _fw_run <cases_dir>：跑真实 runner，把输出留在 FW_OUT，返回 suite 退出码
_fw_run() {
  local cases_dir=$1
  FW_OUT=$(SH_TEST_CASES_DIR="$cases_dir" bash "$SH_TEST_DIR/run-tests.sh" 2>&1)
  return $?
}

# _fw_sum <out> <pass|fail>：从汇总行 "PASS n / FAIL m" 取数字
_fw_sum() {
  local out=$1
  local which=$2
  printf '%s\n' "$out" | awk -v w="$which" '
    $1 == "PASS" && $3 == "/" && $4 == "FAIL" { if (w == "pass") print $2; else print $5 }
  ' | tail -1
}

# 崩溃/未定义变量：子 shell 被 set -u 打断，拿不到 #CASE 标记 —— 必须记 FAIL 且 rc 非 0
testcase_suite_marks_crashing_case_as_fail() {
  local dir="$SH_TMP/fw/crash"
  rm -rf "$dir"
  mkdir -p "$dir"
  cat >"$dir/test_crash.sh" <<'CASE'
testcase_crash_on_unbound() {
  echo "[$SH_FW_UNDEFINED_VAR]"
  assert_eq 1 1 不该走到这里
}
CASE
  cat >"$dir/test_exit_midway.sh" <<'CASE'
testcase_exit_inside_case() {
  assert_eq 1 1 先过一条
  exit 3
}
CASE

  _fw_run "$dir"
  local rc=$?
  assert_eq 1 "$rc" "崩溃用例让 suite 退出码非 0"
  assert_eq 2 "$(_fw_sum "$FW_OUT" fail)" "两个崩溃用例都计入 FAIL"
  assert_eq 0 "$(_fw_sum "$FW_OUT" pass)" "崩溃用例不计入 PASS"
  assert_contains "$FW_OUT" '异常退出' "崩溃原因被打印出来"
}

# 空用例文件（只有 helper，没有 testcase_）：必须计入 FAIL，不能 PASS 0 / FAIL 0 静默通过
testcase_suite_marks_empty_case_file_as_fail() {
  local dir="$SH_TMP/fw/empty"
  rm -rf "$dir"
  mkdir -p "$dir"
  cat >"$dir/test_no_testcase.sh" <<'CASE'
helper_foo() {
  echo "我只是个 helper"
}
CASE

  _fw_run "$dir"
  local rc=$?
  assert_eq 1 "$rc" "空用例文件让 suite 退出码非 0"
  assert_eq 1 "$(_fw_sum "$FW_OUT" fail)" "空用例文件计入 FAIL"
  assert_contains "$FW_OUT" '没有 testcase_ 函数' "空用例文件的原因被打印出来"
}

# 正常用例：框架不能把好用例误判成失败（对照组）
testcase_suite_marks_passing_case_as_pass() {
  local dir="$SH_TMP/fw/pass"
  rm -rf "$dir"
  mkdir -p "$dir"
  cat >"$dir/test_ok.sh" <<'CASE'
testcase_all_good() {
  assert_eq 'a' 'a' 正常断言
}
CASE

  _fw_run "$dir"
  local rc=$?
  assert_eq 0 "$rc" "正常用例 suite 退出码 0"
  assert_eq 1 "$(_fw_sum "$FW_OUT" pass)" "正常用例计入 PASS"
  assert_eq 0 "$(_fw_sum "$FW_OUT" fail)" "正常用例不计入 FAIL"
}

# 断言失败：既有 #TC FAIL，也不能被统计成 PASS
testcase_suite_marks_failed_assertions_as_fail() {
  local dir="$SH_TMP/fw/assert"
  rm -rf "$dir"
  mkdir -p "$dir"
  cat >"$dir/test_bad_assert.sh" <<'CASE'
testcase_wrong_expectation() {
  assert_eq 'want' 'got' 故意失败
}
CASE

  _fw_run "$dir"
  local rc=$?
  assert_eq 1 "$rc" "断言失败让 suite 退出码非 0"
  assert_eq 1 "$(_fw_sum "$FW_OUT" fail)" "断言失败计入 FAIL"
  assert_eq 0 "$(_fw_sum "$FW_OUT" pass)" "断言失败不计入 PASS"
}
