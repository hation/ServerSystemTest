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

# assert_file_exists <path> [msg]：路径必须存在（普通文件或目录都算，含 0 字节文件）
assert_file_exists() {
  local path=${1-}
  local msg=${2-}
  if [ -e "$path" ]; then
    return 0
  fi
  _assert_fail "${msg:-文件应存在}" "缺文件: [$path]"
}

# assert_file_absent <path> [msg]：文件必须不存在（用于"不该产生说明文件/不该有探针残留"）
assert_file_absent() {
  local path=${1-}
  local msg=${2-}
  if [ ! -e "$path" ]; then
    return 0
  fi
  _assert_fail "${msg:-文件不应存在}" "多余文件: [$path]"
}

# assert_line_count <file> <expected> [msg]：精确比对行数（裁剪口径：200 头 + 1 标记 + 200 尾 = 401）
assert_line_count() {
  local file=${1-}
  local expected=${2-}
  local msg=${3-}
  if [ ! -r "$file" ]; then
    _assert_fail "${msg:-行数断言}" "缺文件: [$file]"
    return 1
  fi
  local actual
  actual=$(wc -l <"$file" 2>/dev/null | tr -d ' ')
  assert_eq "$expected" "${actual:-0}" "${msg:-$file 的行数}"
}

# assert_dir_empty <dir> [msg]：目录下不得有任何条目（含隐藏文件、子目录）
assert_dir_empty() {
  local dir=${1-}
  local msg=${2-}
  if [ ! -d "$dir" ]; then
    _assert_fail "${msg:-目录应为空}" "目录不存在: [$dir]"
    return 1
  fi
  local n
  n=$(find "$dir" -mindepth 1 2>/dev/null | wc -l | tr -d ' ')
  assert_eq 0 "${n:-0}" "${msg:-$dir 应为空目录}"
}

# assert_tsv_columns <file> <expected> [msg]：每行按 Tab 计的列数必须**恒等于** expected
#   按 Tab 个数统计（而不是 awk 的 NF），行尾空字段（如事实表第 5 列为空）也算一列，
#   这样"脱敏把行尾空列吞掉"能被抓出来。
assert_tsv_columns() {
  local file=${1-}
  local expected=${2-}
  local msg=${3-}
  if [ ! -r "$file" ]; then
    _assert_fail "${msg:-TSV 列数断言}" "缺文件: [$file]"
    return 1
  fi
  local bad
  bad=$(awk -v want="$expected" '
    { line = $0; n = gsub(/\t/, "\t", line); if (n + 1 != want) { c++ } }
    END { print c + 0 }
  ' "$file")
  assert_eq 0 "${bad:-0}" "${msg:-$file 每行应为 $expected 列}"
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

# _findings_file → ${WORK:-$PWD}/findings.tsv（与 lib/report.sh、lib/rules.sh 同口径）
_findings_file() {
  printf '%s/findings.tsv' "${WORK:-$PWD}"
}

# unseed_findings：删掉 ${WORK:-$PWD}/findings.tsv（造"判定层没产出"的现场）
unseed_findings() {
  rm -f "$(_findings_file)"
}

# findings_count <id>：findings.tsv 里该 id 的行数（没有文件或没有匹配 → 0）
findings_count() {
  local f
  f=$(_findings_file)
  if [ ! -r "$f" ]; then
    printf '0\n'
    return 0
  fi
  awk -F'\t' -v id="${1-}" '$1 == id { c++ } END { print c + 0 }' "$f"
}

# findings_status <id>：该 id 第一行的状态列（2 列）；没有 → 空串
findings_status() {
  local f
  f=$(_findings_file)
  if [ ! -r "$f" ]; then
    printf '\n'
    return 0
  fi
  awk -F'\t' -v id="${1-}" '$1 == id { print $2; found = 1; exit } END { exit(found ? 0 : 1) }' "$f"
}

# findings_actual <id>：该 id 第一行的 actual 列（5 列）；没有 → 空串
findings_actual() {
  local f
  f=$(_findings_file)
  if [ ! -r "$f" ]; then
    printf '\n'
    return 0
  fi
  awk -F'\t' -v id="${1-}" '$1 == id { print $5; found = 1; exit } END { exit(found ? 0 : 1) }' "$f"
}
