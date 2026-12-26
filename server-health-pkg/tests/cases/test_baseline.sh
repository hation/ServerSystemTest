#!/usr/bin/env bash
# 基线用例：目录解析优先级与可写性、保存落盘、取最新、前后 diff 口径（设计 §7.4 / 计划 Task 9）
#
# 口径：diff 的"退化"= 判定变差 / 新增 FAIL|WARN / 温度上升；风扇转速上升不算退化（只记录）。
. "$SH_PKG_DIR/lib/baseline.sh"

FIX_BL="$FIXTURES/baseline"

# 造一个"普通文件占位"，它下面任何 mkdir -p 都必然失败（模拟不可写/只读挂载点）
_baseline_blockfile() {
  local p="$SH_TMP/blockfile"
  rm -rf "$p"
  : >"$p"
}

# 计划 Step 1 用例一：状态退化 + 温度指标上升必须被发现
testcase_diff_detects_regression() {
  baseline_diff "$FIX_BL/pre.json" "$FIX_BL/post-regress.json" >"$SH_TMP/d.txt" 2>"$SH_TMP/d.err"
  assert_eq 0 "$?" "diff 正常结束"
  local out
  out=$(cat "$SH_TMP/d.txt")
  assert_contains "$out" 'NET-005' "状态退化被发现"
  assert_contains "$out" '温度上升' "温度指标退化被发现"
  assert_contains "$out" '退化' "明确标注退化"
  assert_contains "$out" '62 → 98' "温度给出前后值"
  assert_contains "$out" '改善' "改善也被标注"
  assert_contains "$out" '新增' "新增 finding 被标注"
  assert_contains "$out" '消失' "消失 finding 被标注"
  assert_contains "$out" '检测到' "结论给出退化项计数"
}

# 无变化时不能输出空文本，必须明确"无退化"
testcase_diff_no_change_says_no_regression() {
  baseline_diff "$FIX_BL/pre.json" "$FIX_BL/pre.json" >"$SH_TMP/same.txt" 2>/dev/null
  local out
  out=$(cat "$SH_TMP/same.txt")
  assert_contains "$out" '无退化' "无变化时输出「无退化」而不是空"
  assert_contains "$out" '判定变化' "输出仍带分节标题（避免空 diff）"
}

testcase_diff_missing_file_returns_1() {
  baseline_diff "$SH_TMP/no-such-base.json" "$FIX_BL/pre.json" >/dev/null 2>&1
  assert_eq 1 "$?" "基线文件不可读返回 1"
}

# 计划 Step 1 用例二：默认落到 <out>/_baseline
testcase_baseline_dir_prefers_writable() {
  BASELINE_DIR=""
  local d
  d=$(baseline_dir_resolve "$SH_TMP/out")
  assert_contains "$d" '_baseline' "默认落到 out 目录下"
  assert_eq 0 "$([ -d "$d" ] && echo 0 || echo 1)" "解析后目录已创建"
}

testcase_baseline_dir_explicit_wins() {
  local want
  BASELINE_DIR="$SH_TMP/bl-explicit"
  local d
  d=$(baseline_dir_resolve "$SH_TMP/out2")
  want="$(cd "$SH_TMP" && pwd)/bl-explicit"
  assert_eq "$want" "$d" "显式目录优先于 out/_baseline"
}

testcase_baseline_dir_skips_unwritable_explicit() {
  _baseline_blockfile
  BASELINE_DIR="$SH_TMP/blockfile/bl"
  local d
  d=$(baseline_dir_resolve "$SH_TMP/out3")
  assert_contains "$d" '_baseline' "显式目录不可写时降级到 out/_baseline"
}

testcase_baseline_dir_all_unwritable_returns_1() {
  _baseline_blockfile
  local old_pkg=$SH_PKG_DIR
  SH_PKG_DIR="$SH_TMP/blockfile/pkg"
  # cwd 换到 /proc：连 ./server-health-baseline 这一级也建不出来
  (cd /proc && BASELINE_DIR="$SH_TMP/blockfile/bl" baseline_dir_resolve "$SH_TMP/blockfile/out") \
    >"$SH_TMP/res.txt" 2>"$SH_TMP/res.err"
  local rc=$?
  SH_PKG_DIR=$old_pkg
  assert_eq 1 "$rc" "全部不可写时返回非 0（不静默降级到 /tmp）"
  assert_contains "$(cat "$SH_TMP/res.err")" '基线目录' "失败时给出原因"
}

testcase_baseline_save_under_machine_id() {
  local dir="$SH_TMP/blstore"
  rm -rf "$dir"
  local p
  p=$(baseline_save "$FIX_BL/pre.json" "$dir")
  assert_eq 0 "$?" "保存成功"
  assert_contains "$p" 'H620G50SNABC123' "落盘路径含 machine_id"
  assert_eq 0 "$([ -f "$p" ] && echo 0 || echo 1)" "文件真的落盘"
  assert_eq "$(cat "$FIX_BL/pre.json")" "$(cat "$p")" "内容与源一致"
  local l
  l=$(baseline_latest "$dir" 'H620G50SNABC123')
  assert_eq "$p" "$l" "取回刚保存的基线"
}

testcase_baseline_save_unknown_machine_id() {
  printf '{"schema_version":"1.0","run":{"hostname":"noid"}}' >"$SH_TMP/noid.json"
  local p
  p=$(baseline_save "$SH_TMP/noid.json" "$SH_TMP/blstore2" 2>"$SH_TMP/warn.err")
  assert_eq 0 "$?" "缺 machine_id 也能保存"
  assert_contains "$p" '/unknown/' "machine_id 缺失时用 unknown"
  assert_contains "$(cat "$SH_TMP/warn.err")" 'machine_id' "同时给出告警"
}

testcase_baseline_path_with_spaces() {
  local dir="$SH_TMP/My USB/baseline"
  local p
  p=$(baseline_save "$FIX_BL/pre.json" "$dir")
  assert_eq 0 "$([ -f "$p" ] && echo 0 || echo 1)" "含空格的目录（U 盘挂载点）也能保存与取回"
  assert_contains "$p" 'My USB' "路径未被空格截断"
}

testcase_baseline_latest_picks_newest() {
  mkdir -p "$SH_TMP/bl2/MID"
  : >"$SH_TMP/bl2/MID/20260101T000000.json"
  : >"$SH_TMP/bl2/MID/20260102T000000.json"
  assert_contains "$(baseline_latest "$SH_TMP/bl2" MID)" '20260102T000000.json' "按文件名时间戳取最新"
  baseline_latest "$SH_TMP/bl2" NO-SUCH-ID >/dev/null 2>&1
  assert_eq 1 "$?" "没有基线返回 1"
}

# findings 段落里出现"有 id 没有 status"这类不成对的情况（字段被截断 / 文本里混进 `"status":`）时，
# 压平+正则配对会错配，整份 JSON 必须判为不可解析而不是给出错误的 diff。
testcase_diff_unpaired_findings_unparsable() {
  printf '{"findings":[{"id":"X-1","title":"缺 status 的条目"}]}' >"$SH_TMP/unpaired.json"
  printf '{"findings":[{"id":"X-1","status":"PASS"}]}' >"$SH_TMP/paired.json"
  baseline_diff "$SH_TMP/unpaired.json" "$SH_TMP/paired.json" \
    >"$SH_TMP/unpaired.txt" 2>"$SH_TMP/unpaired.err"
  assert_eq 1 "$?" "findings 不成对时整份判不可解析（返回 1）"
  assert_contains "$(cat "$SH_TMP/unpaired.err")" '不可解析' "stderr 说明不可解析"
}

# 夹具自身必须是合法 JSON（仅测试代码用 python3，运行时库不依赖）
testcase_fixture_json_is_valid() {
  command -v python3 >/dev/null 2>&1 || return 0
  local f
  for f in "$FIX_BL/pre.json" "$FIX_BL/post-regress.json"; do
    python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$f" >/dev/null 2>&1
    assert_eq 0 "$?" "夹具 JSON 合法：$(basename "$f")"
  done
}
