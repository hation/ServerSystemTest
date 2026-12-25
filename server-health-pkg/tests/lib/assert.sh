#!/usr/bin/env bash
# server-health 断言库（零依赖，bash 内建实现）
#
# 契约：
#   assert_eq <expected> <actual> [msg]
#   assert_contains <haystack> <needle> [msg]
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
