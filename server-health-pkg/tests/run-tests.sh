#!/usr/bin/env bash
# server-health 测试入口（bash，可在 Linux / WSL 运行）
#
# 用法：
#   bash tests/run-tests.sh            # 跑全部用例
#   bash tests/run-tests.sh test_facts # 只跑某个用例文件
#
# 供用例使用的环境变量：
#   SH_TMP    本次运行的临时目录
#   CASE_DIR  当前用例的夹具目录（tests/fixtures/<用例名>），执行用例前会 cd 进去
#   FIXTURES  tests/fixtures 的绝对路径
#   FACTS_DIR 本次用例的 facts 输出目录
#
# 计数口径：一个用例文件（tests/cases/*.sh）= 一个用例；文件内任一 testcase_ 函数有断言失败
# 则该用例记 FAIL。明细行逐条打印 testcase_ 函数的 PASS/FAIL，便于定位。
# 输出末行固定为 "PASS n / FAIL m"；FAIL > 0 时退出码非 0。
set -uo pipefail

SH_TEST_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SH_PKG_DIR=$(cd "$SH_TEST_DIR/.." && pwd)
FIXTURES="$SH_TEST_DIR/fixtures"
SH_TMP=$(mktemp -d "${TMPDIR:-/tmp}/server-health-tests.XXXXXX")

cleanup() {
  if [ -n "${SH_TMP:-}" ] && [ -d "$SH_TMP" ]; then
    rm -rf "$SH_TMP"
  fi
}
trap cleanup EXIT

export SH_PKG_DIR FIXTURES SH_TMP

# shellcheck source=lib/assert.sh
. "$SH_TEST_DIR/lib/assert.sh"
# shellcheck source=../lib/common.sh
. "$SH_PKG_DIR/lib/common.sh"
# shellcheck source=../lib/facts.sh
. "$SH_PKG_DIR/lib/facts.sh"

sh_init

FILTER=${1:-}
PASS=0
FAIL=0

run_case() {
  local case_file=$1
  local case_name
  case_name=$(basename "$case_file" .sh)

  if [ -n "$FILTER" ] && [ "$FILTER" != "$case_name" ]; then
    return 0
  fi

  CASE_DIR="$FIXTURES/$case_name"
  mkdir -p "$CASE_DIR"
  export CASE_DIR

  FACTS_DIR="$SH_TMP/facts/$case_name"
  rm -rf "$FACTS_DIR"
  mkdir -p "$FACTS_DIR"
  export FACTS_DIR

  printf '== %s ==\n' "$case_name"

  local output
  output=$(
    cd "$CASE_DIR" || exit 1
    ASSERT_FAILS=0
    case_fails=0
    tc_seen=0
    # shellcheck disable=SC1090
    . "$case_file"

    for tc in $(declare -F | awk '{print $3}' | grep '^testcase_' | sort); do
      tc_seen=$((tc_seen + 1))
      before=$ASSERT_FAILS
      "$tc"
      if [ "$ASSERT_FAILS" -gt "$before" ]; then
        case_fails=$((case_fails + 1))
        printf '  FAIL %s\n' "$tc"
      else
        printf '  PASS %s\n' "$tc"
      fi
    done

    if [ "$tc_seen" -eq 0 ]; then
      case_fails=$((case_fails + 1))
      printf '  FAIL 用例文件里没有 testcase_ 函数\n'
    fi

    if [ "$case_fails" -eq 0 ]; then
      printf 'RESULT PASS\n'
    else
      printf 'RESULT FAIL\n'
    fi
  )

  local line result=PASS
  while IFS= read -r line; do
    case "$line" in
      'RESULT '*)
        result=${line#RESULT }
        ;;
      *)
        printf '%s\n' "$line"
        ;;
    esac
  done <<<"$output"

  if [ "$result" = 'PASS' ]; then
    PASS=$((PASS + 1))
    printf '  -> PASS\n'
  else
    FAIL=$((FAIL + 1))
    printf '  -> FAIL\n'
  fi
}

for case_file in "$SH_TEST_DIR"/cases/*.sh; do
  [ -f "$case_file" ] || continue
  run_case "$case_file"
done

printf '\nPASS %d / FAIL %d\n' "$PASS" "$FAIL"

if [ "$FAIL" -gt 0 ]; then
  exit 1
fi
exit 0
