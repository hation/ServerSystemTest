#!/usr/bin/env bash
# server-health 测试入口（bash，可在 Linux / WSL 运行）
#
# 用法：
#   bash tests/run-tests.sh            # 跑全部用例
#   bash tests/run-tests.sh test_facts # 只跑某个用例文件
#
# 环境变量：
#   SH_TEST_CASES_DIR  覆盖用例目录（默认 tests/cases）；test_framework.sh 用它把本 runner
#                      指向临时目录里的迷你用例，验证"测试框架自身失效"这类场景。
#
# 供用例使用的环境变量：
#   SH_TMP    本次运行的临时目录
#   CASE_DIR  当前用例的夹具目录（tests/fixtures/<用例名>，不存在则退到 $SH_TMP/work/<用例名>），
#             执行用例前会 cd 进去
#   FIXTURES  tests/fixtures 的绝对路径
#   FACTS_DIR 本次用例的 facts 输出目录
#
# 计数口径：按 **testcase_ 函数**计数（一个函数 = 一个用例）。
#   子 shell 打印 `#TC PASS <name>` / `#TC FAIL <name>`，父进程据此累加总数。
#   子 shell 自身异常退出（用例里引用未定义变量触发 set -u、或用例里 exit）拿不到完整
#   标记时，补记一条 `#CASE FAIL <case>`，**绝不记成 PASS**（防假绿）。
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
  if [ ! -d "$CASE_DIR" ]; then
    # 没有夹具目录时退到临时工作目录，避免在仓库 tests/fixtures/ 下造空目录
    CASE_DIR="$SH_TMP/work/$case_name"
    mkdir -p "$CASE_DIR"
  fi
  export CASE_DIR

  FACTS_DIR="$SH_TMP/facts/$case_name"
  rm -rf "$FACTS_DIR"
  mkdir -p "$FACTS_DIR"
  export FACTS_DIR

  printf '== %s ==\n' "$case_name"

  local output sub_rc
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
        printf '#TC FAIL %s\n' "$tc"
      else
        printf '#TC PASS %s\n' "$tc"
      fi
    done

    if [ "$tc_seen" -eq 0 ]; then
      printf '#CASE FAIL %s（用例文件里没有 testcase_ 函数）\n' "$case_name"
      exit 1
    fi

    if [ "$case_fails" -eq 0 ]; then
      printf '#CASE PASS %s\n' "$case_name"
      exit 0
    fi
    printf '#CASE FAIL %s\n' "$case_name"
    exit 1
  )
  sub_rc=$?

  local line
  local tc_pass=0 tc_fail=0
  local case_marked=0 case_fail_flag=0 case_fail_msg=''
  while IFS= read -r line; do
    case "$line" in
      '#TC PASS '*)
        tc_pass=$((tc_pass + 1))
        PASS=$((PASS + 1))
        printf '  PASS %s\n' "${line#\#TC PASS }"
        ;;
      '#TC FAIL '*)
        tc_fail=$((tc_fail + 1))
        FAIL=$((FAIL + 1))
        printf '  FAIL %s\n' "${line#\#TC FAIL }"
        ;;
      '#CASE PASS '*)
        case_marked=1
        ;;
      '#CASE FAIL '*)
        case_marked=1
        case_fail_flag=1
        case_fail_msg=${line#\#CASE FAIL }
        ;;
      *)
        # 子 shell 的普通输出（命令报错、断言明细等）原样透出，便于定位
        [ -n "$line" ] && printf '  | %s\n' "$line"
        ;;
    esac
  done <<<"$output"

  # 框架级失败兜底：子 shell 崩溃 / 用例文件里没有 testcase_ / 缺 #CASE 标记，
  # 都必须自己记一条 FAIL。绝不能因为"#CASE 行出现过"就把这种用例放过（曾经假绿过）。
  local frame_fail=0 frame_msg=''
  if [ "$case_marked" -eq 0 ]; then
    frame_fail=1
    frame_msg="$case_name（子 shell 异常退出 rc=$sub_rc，可能触发 set -u 或用例内 exit；已完成 $tc_pass 个 testcase）"
  elif [ "$case_fail_flag" -eq 1 ] && [ "$tc_fail" -eq 0 ]; then
    frame_fail=1
    frame_msg=${case_fail_msg:-"$case_name（标记为失败但没有任何失败的 testcase）"}
  fi
  if [ "$frame_fail" -eq 1 ]; then
    FAIL=$((FAIL + 1))
    printf '  FAIL %s\n' "$frame_msg"
  fi

  # 显示口径与计数口径一致：只有"没有任何 testcase 失败且无框架级失败"才叫 PASS
  if [ "$frame_fail" -eq 0 ] && [ "$tc_fail" -eq 0 ] && [ "$sub_rc" -eq 0 ]; then
    printf '  -> PASS\n'
  else
    printf '  -> FAIL\n'
  fi
}

CASES_DIR=${SH_TEST_CASES_DIR:-$SH_TEST_DIR/cases}

for case_file in "$CASES_DIR"/*.sh; do
  [ -f "$case_file" ] || continue
  run_case "$case_file"
done

printf '\nPASS %d / FAIL %d\n' "$PASS" "$FAIL"

if [ "$FAIL" -gt 0 ]; then
  exit 1
fi
exit 0
