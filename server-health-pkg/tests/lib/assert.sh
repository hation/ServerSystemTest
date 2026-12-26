#!/usr/bin/env bash
# server-health 断言库（零依赖，bash 内建实现）
#
# 契约：
#   assert_eq <expected> <actual> [msg]
#   assert_contains <haystack> <needle> [msg]
#   assert_not_contains <haystack> <needle> [msg]
#   assert_exit <expected_rc> <cmd...>          （stdout/stderr 透出，便于失败定位）
#   seed_findings '<col|col|col...>' [...]      （造 $WORK/findings.tsv 夹具）
# 断言失败只累计 ASSERT_FAILS 并写 stderr，不中断当前用例（便于一次看全）。

ASSERT_FAILS=0

_assert_fail() {
  local msg=${1-}
  shift
  ASSERT_FAILS=$((ASSERT_FAILS + 1))
  printf '    [FAIL] %s\n' "${msg:-未命名断言}" >&2
  local detail
  for detail in "$@"; do
    printf '           %s\n' "$detail" >&2
  done
  return 1
}

assert_eq() {
  local expected=${1-}
  local actual=${2-}
  local msg=${3-}
  if [ "$expected" = "$actual" ]; then
    return 0
  fi
  _assert_fail "$msg" "期望: [$expected]" "实际: [$actual]"
}

assert_contains() {
  local haystack=${1-}
  local needle=${2-}
  local msg=${3-}
  case "$haystack" in
    *"$needle"*) return 0 ;;
  esac
  _assert_fail "$msg" "期望包含: [$needle]" "实际: [$haystack]"
}

# assert_not_contains <haystack> <needle> [msg]：用于"必须被转义/必须不存在"的断言
assert_not_contains() {
  local haystack=${1-}
  local needle=${2-}
  local msg=${3-}
  case "$haystack" in
    *"$needle"*) _assert_fail "$msg" "不应包含: [$needle]" ;;
  esac
  return 0
}

# assert_exit <expected_rc> <cmd...>：跑命令并比对退出码；输出原样透出（失败时能直接看到原因）
assert_exit() {
  local expected=${1-}
  shift
  local out rc
  out=$("$@" 2>&1)
  rc=$?
  if [ "$expected" = "$rc" ]; then
    return 0
  fi
  _assert_fail "退出码应为 $expected（命令：$*）" "实际: [$rc]" "输出: [$out]"
}

# seed_findings '<11 列，| 分隔>' [...]：造 findings.tsv 夹具（Task 7 产出契约，Tab 分隔 11 列）
#   - 写入 ${WORK:-$PWD}/findings.tsv（与 lib/report.sh 的输入目录口径一致）
#   - **每次调用重置文件**：用例之间不串味；要造多条就一次传多个参数
#   - 参数里的 `|` 全部换成 Tab；值里想放真实 Tab 时用 $'\t' 拼接
seed_findings() {
  local dir=${WORK:-$PWD}
  if ! mkdir -p "$dir"; then
    _assert_fail "seed_findings 无法创建目录: $dir"
    return 1
  fi
  : >"$dir/findings.tsv" || {
    _assert_fail "seed_findings 无法写入: $dir/findings.tsv"
    return 1
  }
  local row
  for row in "$@"; do
    printf '%s\n' "$row" | tr '|' '\t' >>"$dir/findings.tsv"
  done
  return 0
}
