#!/usr/bin/env bash
# 报告层用例（设计 §7.3 / 计划 Task 8）
#
# 覆盖：
#   1) summary 固定三段（总判定 / 关键 FAIL·WARN / 统计与资产）且带证据路径
#   2) health.json 合法，且与 tests/fixtures/baseline/pre.json **同构**（字段名与嵌套层级一致）
#   3) HTML 自包含（无外链、无外字体）、按状态着色、特殊字符被转义、<title>/<h1> 未被占位符吞掉
#   4) 两档交付包：内部 tar.gz 含全量 raw；对外包只含 FAIL/WARN 引用的证据；路径含空格/子目录
#   5) findings.tsv 缺失 → 明确"判定结果缺失"且不产包；0 行（空文件）→ 同档：写"无法给出结论"且不产包；
#      全部 SKIP → 结论不可用
#   6) 证据指向的 raw 文件不存在：不崩、有警告、包照样产出
#   7) tar/zip 缺失或 zip 执行失败：降级并说明实际格式（不把 tar.gz 说成 zip）
#   8) manifest.sha256：每行 sha256 + 相对路径（含尾斜杠 run 目录、不含 .tmp. 中间文件）
#   9) 非法状态 / 列数不足的行被丢弃并告警；超列行按第 2 列锚点重排且不丢证据
#  10) 脱敏：命中敏感词的 finding 字段整体替换（不整行删除），summary/JSON/HTML/对外包都不含明文
#  11) 指标值形如 1-2 / 1.2.3 → JSON 字符串（不产出非法 JSON）
#  12) 重复打包不把上次的包与 pack/ 打进内部包；raw 裁剪说明拼进 summary
#
# 说明：用例里的 python3 只用于断言 JSON 合法性/同构，不参与运行时（lib/report.sh 零依赖）。
. "$SH_PKG_DIR/lib/report.sh"

REPORT_PRE_JSON="$FIXTURES/baseline/pre.json"

# _report_make_zip_stub <dest>：造一个 zip 命令桩
#   本测试机（WSL）没有 zip 二进制，用 python3 的 zipfile 顶替，只为覆盖 report_pack 的
#   "有 zip" 主路径；生产代码只调用系统 zip，不含 python。
_report_make_zip_stub() {
  local dest=$1
  cat >"$dest" <<'STUB'
#!/usr/bin/env bash
# 仅测试用 zip 桩：zip -q -X <out.zip> <file...>
exec python3 -c '
import sys, zipfile
args = [a for a in sys.argv[1:] if not a.startswith("-")]
zf = zipfile.ZipFile(args[0], "w", zipfile.ZIP_DEFLATED)
for p in args[1:]:
    zf.write(p, p)
zf.close()
' "$@"
STUB
  chmod +x "$dest"
}

# _report_make_zip_fail_stub <dest>：造一个"存在但执行失败"的 zip（覆盖回退 tar.gz 的路径）
_report_make_zip_fail_stub() {
  local dest=$1
  cat >"$dest" <<'STUB'
#!/usr/bin/env bash
printf 'zip: simulated failure\n' >&2
exit 1
STUB
  chmod +x "$dest"
}

# _report_seed_run <run_dir>：造一个"含空格路径下"的 run 目录（phase-pre/raw 两个文件 + facts）
_report_seed_run() {
  local run=$1
  mkdir -p "$run/phase-pre/raw" "$run/phase-pre/facts"
  printf 'mlx5_core fatal error\n' >"$run/phase-pre/raw/dmesg-mlx5.txt"
  printf 'irrelevant\n' >"$run/phase-pre/raw/other.txt"
  printf 'machine_id\tH620G50SNABC123\tin-band\traw/detect-dmi.txt:1\t\n' \
    >"$run/phase-pre/facts/env.tsv"
}

# _report_internal_from_log <stderr 文件>：从 pack 日志里取内部全量包路径
_report_internal_from_log() {
  sed -n 's/^\[INFO\] 内部全量包：//p' "${1-}" 2>/dev/null | tail -n 1
}

# ---------------------------------------------------------------------------
# 1) summary 三段
# ---------------------------------------------------------------------------
testcase_summary_three_sections() {
  seed_findings \
    'NET-008|FAIL|P0|Mellanox 报告高温或固件致命错误|dmesg 命中 High temperature|期望：无|raw/dmesg-mlx5.txt:12-35|固件进入 fatal，网口可能消失|检查 ASIC 温度/风扇/风道|docs/runbook/NET-008.md|in-band' \
    'SYS-002|WARN|P2|内核 taint 检查|tainted=1|期望：无 taint|raw/tainted.txt:1|第三方模块污染内核|核实模块签名|x|in-band'

  report_summary "$SH_TMP/s1.txt"
  assert_eq 0 "$?" "report_summary 正常结束"
  local txt
  txt=$(cat "$SH_TMP/s1.txt")

  assert_contains "$txt" '一、总判定' "第一段存在"
  assert_contains "$txt" '总判定：FAIL' "总判定取最差状态"
  assert_contains "$txt" '二、关键 FAIL 与 WARN' "第二段存在"
  assert_contains "$txt" '三、统计与资产' "第三段存在"
  assert_contains "$txt" 'raw/dmesg-mlx5.txt:12-35' "证据路径进 summary"
  assert_contains "$txt" 'docs/runbook/NET-008.md' "处置手册进 summary"
  assert_contains "$txt" 'SYS-002' "WARN 也进关键段"
  assert_contains "$txt" '共 2 项' "关键项计数正确"
  assert_eq '1' "$(printf '%s\n' "$txt" | grep -c '^总判定：FAIL$')" "总判定行唯一"
}

# ---------------------------------------------------------------------------
# 2) health.json 合法 + 转义
# ---------------------------------------------------------------------------
testcase_json_valid_and_escaped() {
  seed_findings \
    'NET-008|FAIL|P0|中文"引号"|a\tb|x|raw/f.txt:1|i|h|r|in-band' \
    'BMC-002|SKIP|P1|传感器状态|无 ipmitool|—|—|—|—|—|in-band'

  report_json "$SH_TMP/h1.json"
  assert_eq 0 "$?" "report_json 正常结束"
  assert_exit 0 python3 -c 'import json,sys;json.load(open(sys.argv[1],encoding="utf-8"))' "$SH_TMP/h1.json"

  local raw
  raw=$(cat "$SH_TMP/h1.json")
  assert_contains "$raw" '中文\"引号\"' "双引号被转义"
  assert_contains "$raw" 'a\\tb' "反斜杠被转义（值里的 \\t 不变成真 Tab）"
  assert_contains "$raw" '"evidence": [{"file": "raw/f.txt", "lines": "1"}]' "证据拆成 file/lines"
  assert_contains "$raw" '"evidence": []' "占位证据（—）不编造路径"
  assert_eq 1 "$(printf '%s\n' "$raw" | grep -c '"started_at": "[0-9-]*T[0-9:]*[+-][0-9][0-9]:[0-9][0-9]"')" "started_at 是 ISO 8601"
}

# ---------------------------------------------------------------------------
# 3) health.json 与基线夹具同构（字段名 + 嵌套层级逐项对齐）
# ---------------------------------------------------------------------------
testcase_json_schema_matches_baseline_fixture() {
  seed_findings 'NET-008|FAIL|P0|标题|实际|期望|raw/f.txt:1-2|影响|提示|docs/runbook/NET-008.md|in-band'
  # 采集器记录：夹具 run.collectors 有元素，生成侧也要有，才能逐项比对
  printf 'network\tok\t\nstorage\tpartial\teno2 链路抖动\n' >"${WORK:-$PWD}/collectors.tsv"

  report_json "$SH_TMP/h_schema.json"
  assert_eq 0 "$?" "report_json 正常结束"
  assert_exit 0 python3 - "$REPORT_PRE_JSON" "$SH_TMP/h_schema.json" <<'PY'
import json
import sys


def paths(obj, prefix=""):
    out = set()
    if isinstance(obj, dict):
        for k, v in obj.items():
            out.add(prefix + "/" + k + ":dict")
            out |= paths(v, prefix + "/" + k)
    elif isinstance(obj, list):
        out.add(prefix + ":list")
        for item in obj:
            if isinstance(item, dict):
                out |= paths(item, prefix + "/[]")
                break
    else:
        out.add(prefix + ":scalar")
    return out


def norm(ps):
    # metrics 下的具体指标名是动态的（温度/风扇/计数随机器变），只比到分组这一层
    return {x for x in ps if not (x.startswith("/metrics/") and x.count("/") > 2)}


base = json.load(open(sys.argv[1], encoding="utf-8"))
gen = json.load(open(sys.argv[2], encoding="utf-8"))
a, b = norm(paths(base)), norm(paths(gen))
missing = sorted(a - b)
extra = sorted(b - a)
if missing or extra:
    print("与基线夹具不同构 —— 缺失: " + (", ".join(missing) or "无"))
    print("与基线夹具不同构 —— 多出: " + (", ".join(extra) or "无"))
    sys.exit(1)
PY
  rm -f "${WORK:-$PWD}/collectors.tsv"
}

# ---------------------------------------------------------------------------
# 4) HTML 自包含
# ---------------------------------------------------------------------------
testcase_html_self_contained() {
  seed_findings 'NET-008|FAIL|P0|Mellanox 高温致命|a|e|raw/f.txt:1|i|h|r|in-band'

  report_html "$SH_TMP/r1.html"
  assert_eq 0 "$?" "report_html 正常结束"
  local html
  html=$(cat "$SH_TMP/r1.html")

  assert_eq 0 "$(grep -c 'https\?://' "$SH_TMP/r1.html")" "无外链（含 http/https）"
  assert_eq 0 "$(grep -c -i '<link' "$SH_TMP/r1.html")" "无外部样式/字体引用"
  assert_eq 0 "$(grep -c -i '@import\|@font-face\|url(' "$SH_TMP/r1.html")" "无外字体与 url() 资源"
  assert_contains "$html" '<style' "CSS 内联"
  assert_contains "$html" 'NET-008' "finding 进表格"
  assert_contains "$html" '总判定' "KPI 区有总判定"
  assert_contains "$html" 'data-status="FAIL"' "行带状态属性供筛选"
  assert_contains "$html" '<div class="num">1</div><div class="lbl">FAIL 失败</div>' "KPI 卡片带真实计数"
  assert_contains "$html" 'querySelectorAll' "有极简内联 JS 筛选"
}

# ---------------------------------------------------------------------------
# 5) <title> / <h1> 不能被执行占位符的"整行替换"吞掉
# ---------------------------------------------------------------------------
testcase_html_title_and_h1_rendered() {
  seed_findings 'NET-008|FAIL|P0|标题|实际|期望|raw/f.txt:1|影响|提示|docs/runbook/NET-008.md|in-band'

  report_html "$SH_TMP/r_title.html"
  assert_eq 0 "$?" "report_html 正常结束"

  assert_eq 1 "$(grep -c '<title>' "$SH_TMP/r_title.html")" "<title> 起始标签存在"
  assert_eq 1 "$(grep -c '</title>' "$SH_TMP/r_title.html")" "</title> 结束标签存在"
  assert_eq 1 "$(grep -c '<h1>' "$SH_TMP/r_title.html")" "<h1> 起始标签存在"
  assert_eq 1 "$(grep -c '</h1>' "$SH_TMP/r_title.html")" "</h1> 结束标签存在"
  assert_contains "$(cat "$SH_TMP/r_title.html")" '服务器健康巡检报告' "标题文本真的渲染出来"
  assert_eq 0 "$(grep -c '{{' "$SH_TMP/r_title.html")" "模板占位符全部被替换"
}

# ---------------------------------------------------------------------------
# 6) 指标值只含数字符号但不是数字 → 必须退化成 JSON 字符串（否则整份 JSON 非法）
# ---------------------------------------------------------------------------
testcase_json_metric_non_numeric_becomes_string() {
  mkdir -p "$FACTS_DIR"
  printf 'net.mlx0.module.temp_c\t1-2\n' >"$FACTS_DIR/net.tsv"
  printf 'net.mlx1.module.temp_c\t1.2.3\n' >>"$FACTS_DIR/net.tsv"
  printf 'net.mlx2.module.temp_c\t62\n' >>"$FACTS_DIR/net.tsv"
  seed_findings 'NET-008|PASS|P2|t|a|e|raw/f.txt:1|i|h|r|in-band'

  report_json "$SH_TMP/h_metric.json"
  assert_eq 0 "$?" "report_json 正常结束"
  assert_exit 0 python3 -c 'import json,sys;json.load(open(sys.argv[1],encoding="utf-8"))' "$SH_TMP/h_metric.json"
  assert_exit 0 python3 - "$SH_TMP/h_metric.json" <<'PY'
import json
import sys

temps = json.load(open(sys.argv[1], encoding="utf-8"))["metrics"]["temps"]
assert temps["mlx0.module_temp_c"] == "1-2", temps
assert temps["mlx1.module_temp_c"] == "1.2.3", temps
assert temps["mlx2.module_temp_c"] == 62, temps
PY

  rm -f "$FACTS_DIR/net.tsv"
}

# ---------------------------------------------------------------------------
# 7) 脱敏：命中敏感词的字段整体替换（不整行删除），summary/JSON/HTML/对外包都不含明文
# ---------------------------------------------------------------------------
testcase_sensitive_fields_redacted() {
  seed_findings 'APP-001|FAIL|P0|口令明文 password=hunter2|Authorization: Bearer ABCD|期望：不出现|raw/f.txt:1|影响|hint|runbook|in-band'

  report_summary "$SH_TMP/s_redact.txt" 2>"$SH_TMP/s_redact.err"
  assert_eq 0 "$?" "report_summary 正常结束"
  report_json "$SH_TMP/h_redact.json"
  report_html "$SH_TMP/r_redact.html"

  local sum js html
  sum=$(cat "$SH_TMP/s_redact.txt")
  js=$(cat "$SH_TMP/h_redact.json")
  html=$(cat "$SH_TMP/r_redact.html")

  assert_contains "$sum" '已脱敏' "summary 有脱敏标记"
  assert_not_contains "$sum" 'hunter2' "summary 不含口令明文"
  assert_not_contains "$sum" 'Bearer ABCD' "summary 不含 Authorization 明文"
  assert_contains "$js" '已脱敏' "health.json 有脱敏标记"
  assert_not_contains "$js" 'hunter2' "health.json 不含口令明文"
  assert_not_contains "$js" 'Bearer ABCD' "health.json 不含 Authorization 明文"
  assert_contains "$html" '已脱敏' "HTML 有脱敏标记"
  assert_not_contains "$html" 'hunter2' "HTML 不含口令明文"
  assert_contains "$(cat "$SH_TMP/s_redact.err")" '已脱敏' "stderr 说明发生了脱敏"

  local run="$SH_TMP/run-redact"
  _report_seed_run "$run"
  (report_pack "$run") 2>"$SH_TMP/pack_redact.err"
  assert_eq 0 "$?" "脱敏字段不影响打包"
  local ext="$run/pack/external/summary.txt"
  assert_eq 0 "$([ -f "$ext" ] && echo 0 || echo 1)" "对外包 summary 存在"
  assert_not_contains "$(cat "$ext")" 'hunter2' "对外包 summary 不含口令明文"
}

# ---------------------------------------------------------------------------
# 8) 全部 SKIP（非 root 现场）：不能写 PASS／无异常
# ---------------------------------------------------------------------------
testcase_all_skipped_says_no_conclusion() {
  seed_findings 'BMC-002|SKIP|P1|传感器状态|无 ipmitool|—|—|—|—|—|in-band'

  report_summary "$SH_TMP/s_skip.txt"
  assert_eq 0 "$?" "全 SKIP 时 summary 仍能写出"
  local txt
  txt=$(cat "$SH_TMP/s_skip.txt")
  assert_contains "$txt" '结论不可用' "说明结论不可用"
  assert_contains "$txt" '请以 root 重跑' "给出可执行的下一步"
  assert_not_contains "$txt" '无异常' "不能写无异常"

  report_html "$SH_TMP/r_skip.html"
  assert_eq 0 "$?" "全 SKIP 时 HTML 不崩"
  assert_contains "$(cat "$SH_TMP/r_skip.html")" '结论不可用' "HTML 同步说明结论不可用"
}

# ---------------------------------------------------------------------------
# 9) 非法状态 / 列数不足的行：丢弃 + 告警，计数只算合法行
# ---------------------------------------------------------------------------
testcase_invalid_status_row_dropped() {
  seed_findings \
    'NET-008|FAIL|P0|合法行|a|e|raw/f.txt:1|i|h|r|in-band' \
    'BAD-001|期望|P2|状态非法|a|e|raw/f.txt:1|i|h|r|in-band' \
    'BAD-002|WARN|P2|列数不足|a|e'

  report_summary "$SH_TMP/s_bad.txt" 2>"$SH_TMP/s_bad.err"
  assert_eq 0 "$?" "非法行不中断报告"
  local err txt
  err=$(cat "$SH_TMP/s_bad.err")
  txt=$(cat "$SH_TMP/s_bad.txt")
  assert_contains "$err" '丢弃' "stderr 说明丢弃了行"
  assert_contains "$err" '状态非法' "状态非法要写明原因"
  assert_contains "$err" '列数不足' "列数不足要写明原因"
  assert_contains "$txt" '状态统计：PASS 0 / WARN 0 / FAIL 1 / INFO 0 / SKIP 0（共 1 项）' "计数只算归一化后的合法行"
  assert_not_contains "$txt" 'BAD-001' "被丢弃的行不进 summary"
  assert_not_contains "$txt" 'BAD-002' "被丢弃的短行不进 summary"
}

# ---------------------------------------------------------------------------
# 10) 超列（tab 落在 evidence）：按第 2 列锚点重排，两个证据文件都不丢
# ---------------------------------------------------------------------------
testcase_extra_tab_in_evidence_keeps_both() {
  local run="$SH_TMP/run-ev12"
  mkdir -p "$run/phase-pre/raw"
  printf 'a\n' >"$run/phase-pre/raw/a.txt"
  printf 'b\n' >"$run/phase-pre/raw/b.txt"
  seed_findings 'NET-008|FAIL|P0|t|a|e|raw/a.txt:1'$'\t''raw/b.txt:2|i|h|r|in-band'
  assert_eq 12 "$(awk -F'\t' '{ print NF }' "$(_findings_file)")" "夹具确实是 12 列（tab 落在 evidence）"

  local bin="$SH_TMP/bin-zip-ev12"
  mkdir -p "$bin"
  _report_make_zip_stub "$bin/zip"

  (PATH="$bin:$PATH"; report_pack "$run") 2>"$SH_TMP/pack_ev12.err"
  assert_eq 0 "$?" "超列行不中断打包"
  local zipf
  zipf=$(ls "$run"/*summary*.zip 2>/dev/null | tail -n 1)
  assert_eq 1 "$(unzip -l "$zipf" | grep -c 'evidence/raw/a.txt')" "第一个证据文件进对外包"
  assert_eq 1 "$(unzip -l "$zipf" | grep -c 'evidence/raw/b.txt')" "第二个证据文件进对外包"
}

# ---------------------------------------------------------------------------
# 11) 两档交付包（含空格路径；zip 桩覆盖 zip 主路径）
# ---------------------------------------------------------------------------
testcase_pack_two_tiers_with_space_path() {
  local run="$SH_TMP/out dir/run1"
  _report_seed_run "$run"
  seed_findings 'NET-008|FAIL|P0|t|a|e|raw/dmesg-mlx5.txt:1-2|i|h|r|in-band'

  local bin="$SH_TMP/bin-zip"
  mkdir -p "$bin"
  _report_make_zip_stub "$bin/zip"

  (PATH="$bin:$PATH"; report_pack "$run") 2>"$SH_TMP/pack1.err"
  assert_eq 0 "$?" "report_pack 正常结束"

  local tgz
  tgz=$(ls "$run"/*.tar.gz 2>/dev/null | head -n 1)
  assert_eq 0 "$([ -n "$tgz" ] && echo 0 || echo 1)" "内部全量包已生成"
  assert_eq 1 "$(tar tzf "$tgz" | grep -c 'raw/other.txt')" "内部包含全量 raw"
  assert_eq 1 "$(tar tzf "$tgz" | grep -c 'facts/env.tsv')" "内部包含 facts"

  local zipf
  zipf=$(ls "$run"/*summary*.zip 2>/dev/null | head -n 1)
  assert_eq 0 "$([ -n "$zipf" ] && echo 0 || echo 1)" "对外精简包已生成"
  assert_eq 1 "$(unzip -l "$zipf" | grep -c 'dmesg-mlx5.txt')" "对外含被引用证据"
  assert_eq 0 "$(unzip -l "$zipf" | grep -c 'other.txt')" "对外不含无关 raw"
  assert_eq 1 "$(unzip -l "$zipf" | grep -c 'summary.txt')" "对外含 summary"
  assert_eq 1 "$(unzip -l "$zipf" | grep -c 'health.json')" "对外含 health.json"
  assert_eq 1 "$(unzip -l "$zipf" | grep -c 'report.html')" "对外含 HTML"

  # report_pack 在缺产物时自己补生成
  assert_eq 0 "$([ -s "$run/phase-pre/summary.txt" ] && echo 0 || echo 1)" "summary 已补生成"
  assert_eq 0 "$([ -s "$run/phase-pre/health.json" ] && echo 0 || echo 1)" "health.json 已补生成"
}

# ---------------------------------------------------------------------------
# 12) 0 行 findings（WinPE 的 `: > findings.tsv` / 复制不完整的 run 目录）：与"缺文件"同档，
#     必须给"无法给出结论"，且绝不能落成"总判定：PASS／无异常"（假绿）
# ---------------------------------------------------------------------------
testcase_findings_empty_no_conclusion() {
  seed_findings
  assert_eq 0 "$([ -f "$(_findings_file)" ] && echo 0 || echo 1)" "findings.tsv 存在但为 0 行"

  report_summary "$SH_TMP/s0.txt" 2>"$SH_TMP/s0.err"
  assert_eq 1 "$?" "0 行判定时 summary 返回非 0（与缺文件同档）"
  local txt
  txt=$(cat "$SH_TMP/s0.txt")
  assert_not_contains "$txt" '总判定：PASS' "0 行判定不能判 PASS"
  assert_contains "$txt" '无法给出结论' "明确写无法给出结论"
  assert_contains "$txt" '判定结果缺失' "写明判定结果缺失"
  assert_not_contains "$txt" '无异常' "0 行判定不能写无异常"
  assert_contains "$(cat "$SH_TMP/s0.err")" '判定结果缺失' "同时 log_err"

  # 结构化产物照契约输出（不崩、不编造），但 HTML 也不得写"无异常"
  report_json "$SH_TMP/h0.json"
  assert_eq 0 "$?" "0 行判定时 JSON 不崩"
  assert_exit 0 python3 -c 'import json,sys;json.load(open(sys.argv[1],encoding="utf-8"))' "$SH_TMP/h0.json"
  assert_contains "$(cat "$SH_TMP/h0.json")" '"findings": []' "空数组照契约输出"

  report_html "$SH_TMP/r0.html"
  assert_eq 0 "$?" "0 行判定时 HTML 不崩"
  assert_contains "$(cat "$SH_TMP/r0.html")" '无法给出结论' "HTML 同步说明结论缺失"
  assert_not_contains "$(cat "$SH_TMP/r0.html")" '无异常' "HTML 也不能写无异常"
}

# ---------------------------------------------------------------------------
# 12b) 0 行 findings：照常出包＝假绿，report_pack 必须拒绝出包
# ---------------------------------------------------------------------------
testcase_pack_refuses_empty_findings() {
  local run="$SH_TMP/run-empty-findings"
  _report_seed_run "$run"
  seed_findings
  assert_eq 0 "$([ ! -s "$(_findings_file)" ] && echo 0 || echo 1)" "夹具：findings.tsv 为 0 字节"

  local bin="$SH_TMP/bin-zip-empty"
  mkdir -p "$bin"
  _report_make_zip_stub "$bin/zip"

  (PATH="$bin:$PATH"; report_pack "$run") 2>"$SH_TMP/pack_empty.err"
  assert_eq 1 "$?" "0 行判定时 report_pack 返回非 0"
  assert_eq 0 "$(ls "$run"/*.tar.gz 2>/dev/null | wc -l | tr -d ' ')" "不产出内部全量包"
  assert_eq 0 "$(ls "$run"/*summary*.zip 2>/dev/null | wc -l | tr -d ' ')" "不产出对外精简包"
  assert_eq 0 "$(ls "$run"/*summary*.tar.gz 2>/dev/null | wc -l | tr -d ' ')" "也不产出降级 tar.gz"
  assert_contains "$(cat "$SH_TMP/pack_empty.err")" '判定结果缺失' "stderr 说明为什么不出包"
}

# ---------------------------------------------------------------------------
# 12c) 敏感词表单一来源：report.sh 不得再复制一份词表（防两处漂移＝某处漏脱敏）
# ---------------------------------------------------------------------------
testcase_sanitize_pattern_single_source_in_report() {
  local n
  n=$(grep -c 'private\[ _-\]?key' "$SH_PKG_DIR/lib/report.sh" 2>/dev/null || true)
  assert_eq 0 "${n:-0}" "lib/report.sh 不得内联敏感词表副本"
  n=$(grep -c 'password|passwd|token' "$SH_PKG_DIR/lib/report.sh" 2>/dev/null || true)
  assert_eq 0 "${n:-0}" "lib/report.sh 不得内联 password|passwd|token 形式的词表"
  assert_eq "$(sanitize_pattern)" "$SH_SANITIZE_PATTERN" "report.sh 的敏感词表取自 lib/common.sh"
}

# ---------------------------------------------------------------------------
# 13) findings.tsv 缺失（判定层崩溃 / WORK 指错目录）：必须给"结论缺失"，且不产包
# ---------------------------------------------------------------------------
testcase_findings_missing_no_conclusion() {
  unseed_findings
  assert_file_absent "$(_findings_file)" "findings.tsv 已删除（模拟判定层未产出）"

  report_summary "$SH_TMP/s_missing.txt" 2>"$SH_TMP/s_missing.err"
  assert_eq 1 "$?" "缺 findings.tsv 时 summary 返回非 0"
  local txt
  txt=$(cat "$SH_TMP/s_missing.txt")
  assert_contains "$txt" '判定结果缺失' "summary 写明判定结果缺失"
  assert_contains "$txt" '本档无法给出结论' "summary 明确不给结论"
  assert_not_contains "$txt" '无异常' "缺文件时不能写无异常"
  assert_contains "$(cat "$SH_TMP/s_missing.err")" '判定结果缺失' "同时 log_err"

  local run="$SH_TMP/run-no-findings"
  mkdir -p "$run/phase-pre"
  local bin="$SH_TMP/bin-zip-nf"
  mkdir -p "$bin"
  _report_make_zip_stub "$bin/zip"

  (PATH="$bin:$PATH"; report_pack "$run") 2>"$SH_TMP/pack_nf.err"
  assert_eq 1 "$?" "缺 findings.tsv 时 report_pack 返回非 0"
  assert_eq 0 "$(ls "$run"/*.tar.gz 2>/dev/null | wc -l | tr -d ' ')" "不产出内部包"
  assert_eq 0 "$(ls "$run"/*summary*.zip 2>/dev/null | wc -l | tr -d ' ')" "不产出对外包"
  assert_contains "$(cat "$SH_TMP/pack_nf.err")" '判定结果缺失' "stderr 说明为什么不出包"
}

# ---------------------------------------------------------------------------
# 14) 特殊字符：JSON 仍合法、HTML 被转义
# ---------------------------------------------------------------------------
testcase_special_chars_escaped() {
  local row='XSS-001|WARN|P2|标题含 <script>alert(1)</script> 与 & 和 "引号"|值'$'\t''含真实制表符|<期望>|raw/a b.txt:1|影响 & 描述|hint|r|in-band'
  seed_findings "$row"

  report_json "$SH_TMP/h2.json"
  assert_eq 0 "$?" "特殊字符时 JSON 不崩"
  assert_exit 0 python3 -c 'import json,sys;json.load(open(sys.argv[1],encoding="utf-8"))' "$SH_TMP/h2.json"
  assert_contains "$(cat "$SH_TMP/h2.json")" 'raw/a b.txt' "含空格的证据路径保持完整"

  report_html "$SH_TMP/r2.html"
  assert_eq 0 "$?" "特殊字符时 HTML 不崩"
  local html
  html=$(cat "$SH_TMP/r2.html")
  assert_not_contains "$html" '<script>alert' "尖括号被转义（防 XSS）"
  assert_contains "$html" '&lt;script&gt;' "转义成 HTML 实体"
  assert_contains "$html" '&amp;' "& 被转义"
}

# ---------------------------------------------------------------------------
# 15) 证据指向的 raw 文件不存在：不崩、有说明、包照样产出
# ---------------------------------------------------------------------------
testcase_pack_missing_evidence_no_crash() {
  local run="$SH_TMP/run-missing"
  mkdir -p "$run/phase-pre"
  seed_findings 'STO-001|FAIL|P0|盘即将失效|0|期望：>0|raw/不存在.txt:1-2|数据丢失风险|立即更换|docs/runbook/STO-001.md|in-band'

  local bin="$SH_TMP/bin-zip2"
  mkdir -p "$bin"
  _report_make_zip_stub "$bin/zip"

  (PATH="$bin:$PATH"; report_pack "$run") 2>"$SH_TMP/pack2.err"
  assert_eq 0 "$?" "证据缺失时 report_pack 不崩"
  assert_contains "$(cat "$SH_TMP/pack2.err")" '证据文件缺失' "stderr 说明证据缺失"
  assert_eq 1 "$(ls "$run"/*summary*.zip 2>/dev/null | wc -l | tr -d ' ')" "对外包仍然产出"
  assert_contains "$(cat "$run/phase-pre/summary.txt")" 'raw/不存在.txt:1-2' "summary 仍写出证据路径"
}

# ---------------------------------------------------------------------------
# 16) tar/zip 都缺失：降级为目录并说明
# ---------------------------------------------------------------------------
testcase_pack_degrades_without_tar_and_zip() {
  local run="$SH_TMP/run-degrade"
  _report_seed_run "$run"
  seed_findings 'NET-008|FAIL|P0|t|a|e|raw/dmesg-mlx5.txt:1-2|i|h|r|in-band'

  (
    have() {
      case "$1" in
        tar | zip | unzip) return 1 ;;
      esac
      command -v "$1" >/dev/null 2>&1
    }
    report_pack "$run"
  ) 2>"$SH_TMP/pack3.err"
  assert_eq 0 "$?" "工具缺失时 report_pack 仍返回 0"
  assert_contains "$(cat "$SH_TMP/pack3.err")" '降级' "stderr 说明降级"
  assert_eq 0 "$([ -d "$run/pack/internal" ] && echo 0 || echo 1)" "内部包降级为目录"
  assert_eq 0 "$([ -f "$run/pack/internal/summary.txt" ] && echo 0 || echo 1)" "降级目录里有 summary"
  assert_eq 0 "$([ -f "$run/pack/external/health.json" ] && echo 0 || echo 1)" "对外包降级为目录"
}

# ---------------------------------------------------------------------------
# 17) 无 zip：对外产物是 tar.gz，summary/HTML 必须按实际格式写明（不能说成 zip）
# ---------------------------------------------------------------------------
testcase_pack_no_zip_notes_targz() {
  local run="$SH_TMP/run-nozip"
  _report_seed_run "$run"
  seed_findings 'NET-008|FAIL|P0|t|a|e|raw/dmesg-mlx5.txt:1-2|i|h|r|in-band'

  (
    have() {
      case "$1" in
        zip) return 1 ;;
      esac
      command -v "$1" >/dev/null 2>&1
    }
    report_pack "$run"
  ) 2>"$SH_TMP/pack4.err"
  assert_eq 0 "$?" "无 zip 时 report_pack 正常结束"
  assert_eq 1 "$(ls "$run"/*summary*.tar.gz 2>/dev/null | wc -l | tr -d ' ')" "对外包退化为同名 tar.gz"

  local sum html
  sum=$(cat "$run/phase-pre/summary.txt")
  html=$(cat "$run/phase-pre/report.html")
  assert_contains "$sum" 'tar.gz' "summary 写明 tar.gz 这一实际格式"
  assert_contains "$sum" '实际打包格式' "summary 记录本次真实打包格式"
  assert_contains "$html" 'tar.gz' "HTML 同步写明 tar.gz 退化格式"
}

# ---------------------------------------------------------------------------
# 18) zip 存在但执行失败：也要回退 tar.gz（不能只剩目录）
# ---------------------------------------------------------------------------
testcase_pack_zip_failure_falls_back_to_targz() {
  local run="$SH_TMP/run-zipfail"
  _report_seed_run "$run"
  seed_findings 'NET-008|FAIL|P0|t|a|e|raw/dmesg-mlx5.txt:1-2|i|h|r|in-band'

  local bin="$SH_TMP/bin-zipfail"
  mkdir -p "$bin"
  _report_make_zip_fail_stub "$bin/zip"

  (PATH="$bin:$PATH"; report_pack "$run") 2>"$SH_TMP/pack5.err"
  assert_eq 0 "$?" "zip 失败时 report_pack 不崩"
  assert_contains "$(cat "$SH_TMP/pack5.err")" 'zip 打包失败' "stderr 说明 zip 失败"
  assert_eq 1 "$(ls "$run"/*summary*.tar.gz 2>/dev/null | wc -l | tr -d ' ')" "zip 失败时回退同名 tar.gz"
  assert_eq 0 "$(ls "$run"/*summary*.zip 2>/dev/null | wc -l | tr -d ' ')" "不留下半成品 zip"
  assert_contains "$(cat "$run/phase-pre/summary.txt")" 'tar.gz' "summary 记录退化为 tar.gz"
}

# ---------------------------------------------------------------------------
# 19) 重复打包：内部包不能把上次的包与 pack/ 暂存目录打进去
# ---------------------------------------------------------------------------
testcase_pack_twice_no_self_inclusion() {
  local run="$SH_TMP/run-twice"
  mkdir -p "$run/raw" "$run/facts"
  printf 'x\n' >"$run/raw/x.txt"
  printf 'machine_id\tH620G50SNABC123\tin-band\t\t\n' >"$run/facts/env.tsv"
  seed_findings 'NET-008|FAIL|P0|t|a|e|raw/x.txt:1|i|h|r|in-band'

  # 第一次：没有 zip → 对外包退化为 tar.gz，也落在 run 里（正是"把自己打进内部包"的来源）
  (report_pack "$run") 2>"$SH_TMP/pack6a.err"
  assert_eq 0 "$?" "第一次打包正常结束"

  (report_pack "$run") 2>"$SH_TMP/pack6b.err"
  assert_eq 0 "$?" "第二次打包正常结束"

  local second
  second=$(_report_internal_from_log "$SH_TMP/pack6b.err")
  assert_eq 0 "$([ -n "$second" ] && echo 0 || echo 1)" "第二次的内部包路径可从日志取得"
  assert_eq 0 "$(tar tzf "$second" | grep -c '\.tar\.gz')" "内部包不含上次的包"
  assert_eq 0 "$(tar tzf "$second" | grep -c '/pack/')" "内部包不含 pack/ 暂存目录"
  assert_eq 0 "$(tar tzf "$second" | grep -c 'manifest\.sha256')" "内部包不含 manifest 自身"
}

# ---------------------------------------------------------------------------
# 20) 对外包证据保留相对子目录（报告里写的路径在对外包里能对上）
# ---------------------------------------------------------------------------
testcase_pack_keeps_evidence_subdirs() {
  local run="$SH_TMP/run-subdir"
  mkdir -p "$run/phase-pre/raw/sub"
  printf 'deep\n' >"$run/phase-pre/raw/sub/c.txt"
  seed_findings 'NET-008|WARN|P2|t|a|e|raw/sub/c.txt:1|i|h|r|in-band'

  local bin="$SH_TMP/bin-zip-sub"
  mkdir -p "$bin"
  _report_make_zip_stub "$bin/zip"

  (PATH="$bin:$PATH"; report_pack "$run") 2>"$SH_TMP/pack7.err"
  assert_eq 0 "$?" "report_pack 正常结束"
  local zipf
  zipf=$(ls "$run"/*summary*.zip 2>/dev/null | tail -n 1)
  assert_eq 1 "$(unzip -l "$zipf" | grep -c 'evidence/raw/sub/c.txt')" "对外包保留相对子目录"
  assert_contains "$(cat "$run/phase-pre/summary.txt")" 'raw/sub/c.txt' "报告里的路径在对外包里能对上"
}

# ---------------------------------------------------------------------------
# 21) manifest.sha256
# ---------------------------------------------------------------------------
testcase_manifest_hash_lists_files() {
  local run="$SH_TMP/run-manifest"
  mkdir -p "$run/phase-pre"
  printf '总判定：PASS\n' >"$run/phase-pre/summary.txt"
  printf '{"schema_version": "1.0"}\n' >"$run/phase-pre/health.json"

  report_manifest "$run" >/dev/null
  assert_eq 0 "$?" "report_manifest 正常结束"
  assert_eq 0 "$([ -f "$run/manifest.sha256" ] && echo 0 || echo 1)" "manifest.sha256 已生成"
  local man
  man=$(cat "$run/manifest.sha256")
  assert_eq 1 "$(printf '%s\n' "$man" | grep -c '  phase-pre/summary.txt$')" "记录相对路径"
  assert_eq 1 "$(printf '%s\n' "$man" | grep -c '^[0-9a-f]\{64\}  phase-pre/health.json$')" "行首是 sha256"
  assert_eq 0 "$(printf '%s\n' "$man" | grep -c 'manifest.sha256')" "不含自身"
}

# ---------------------------------------------------------------------------
# 22) manifest：run 目录带尾斜杠时不能出现绝对路径 / .tmp. 中间文件
# ---------------------------------------------------------------------------
testcase_manifest_trailing_slash_relative() {
  local run="$SH_TMP/run-manifest2"
  mkdir -p "$run/phase-pre"
  printf '总判定：PASS\n' >"$run/phase-pre/summary.txt"

  report_manifest "$run/" >/dev/null
  assert_eq 0 "$?" "尾斜杠 run 目录也能生成 manifest"
  local man
  man=$(cat "$run/manifest.sha256")
  assert_eq 0 "$(printf '%s\n' "$man" | grep -c '  /')" "清单里没有绝对路径"
  assert_eq 0 "$(printf '%s\n' "$man" | grep -c '\.tmp\.')" "清单里没有 .tmp. 中间文件"
  assert_eq 1 "$(printf '%s\n' "$man" | grep -c '  phase-pre/summary.txt$')" "相对路径正确剥离"
}

# ---------------------------------------------------------------------------
# 23) env.os 口径：优先 os.pretty_name，没有则拼 id+version
# ---------------------------------------------------------------------------
testcase_os_text_prefers_pretty_name() {
  mkdir -p "$FACTS_DIR"
  printf 'os.pretty_name\tUbuntu 24.04.1 LTS\tin-band\traw/detect-os-release.txt:2\t\n' >"$FACTS_DIR/env.tsv"
  printf 'os.id\tubuntu\tin-band\traw/detect-os-release.txt:3\t\n' >>"$FACTS_DIR/env.tsv"
  printf 'os.version\t24.04\tin-band\traw/detect-os-release.txt:5\t\n' >>"$FACTS_DIR/env.tsv"
  seed_findings 'NET-008|PASS|P2|t|a|e|raw/f.txt:1|i|h|r|in-band'

  report_summary "$SH_TMP/s_os.txt"
  assert_eq 0 "$?" "report_summary 正常结束"
  assert_contains "$(cat "$SH_TMP/s_os.txt")" 'OS Ubuntu 24.04.1 LTS' "优先用 os.pretty_name"

  printf 'os.id\tubuntu\tin-band\traw/detect-os-release.txt:3\t\n' >"$FACTS_DIR/env.tsv"
  printf 'os.version\t24.04\tin-band\traw/detect-os-release.txt:5\t\n' >>"$FACTS_DIR/env.tsv"
  report_summary "$SH_TMP/s_os2.txt"
  assert_contains "$(cat "$SH_TMP/s_os2.txt")" 'OS ubuntu 24.04' "没有 pretty_name 时拼 id+version"

  rm -f "$FACTS_DIR/env.tsv"
}

# ---------------------------------------------------------------------------
# 24) SH_RAW_LIMIT_MB 非数字：回退 200（不能当 0 造成"任何体量都超限"）
# ---------------------------------------------------------------------------
testcase_raw_limit_non_numeric_fallbacks() {
  local work="$SH_TMP/limit-work"
  mkdir -p "$work/phase-pre/raw"
  printf 'x\n' >"$work/phase-pre/raw/x.txt"
  seed_findings 'NET-008|PASS|P2|t|a|e|raw/x.txt:1|i|h|r|in-band'
  cp "$(_findings_file)" "$work/phase-pre/findings.tsv"

  (
    WORK="$work/phase-pre"
    export SH_RAW_LIMIT_MB='abc'
    report_summary "$work/phase-pre/summary.txt"
  ) 2>/dev/null
  assert_eq 0 "$?" "上限非数字时 summary 仍能写出"
  assert_contains "$(cat "$work/phase-pre/summary.txt")" '上限 200 MB' "非数字回退到 200 MB"
}

# ---------------------------------------------------------------------------
# 25) raw 超限的裁剪清单：由编排层写在 summary-raw-trim.txt，summary 必须拼接
# ---------------------------------------------------------------------------
testcase_summary_merges_raw_trim_notice() {
  local work="$SH_TMP/trim-work"
  mkdir -p "$work/phase-pre/raw"
  printf 'x\n' >"$work/phase-pre/raw/x.txt"
  seed_findings 'NET-008|FAIL|P0|t|a|e|raw/x.txt:1|i|h|r|in-band'
  cp "$(_findings_file)" "$work/phase-pre/findings.tsv"

  printf '== 原始证据裁剪说明 ==\n本次裁剪 1 个文件：\n  - raw/x.txt：600 行 → 401 行\n' \
    >"$work/phase-pre/summary-raw-trim.txt"

  ( WORK="$work/phase-pre"; report_summary "$work/phase-pre/summary.txt" ) 2>/dev/null
  assert_eq 0 "$?" "有裁剪说明时 summary 正常结束"
  local txt
  txt=$(cat "$work/phase-pre/summary.txt")
  assert_contains "$txt" '原始证据裁剪说明' "裁剪说明被拼进 summary"
  assert_contains "$txt" 'raw/x.txt：600 行 → 401 行' "裁剪清单明细被拼进 summary"
  assert_not_contains "$txt" '不代做裁剪' "措辞不再声称摘要不列裁剪清单"

  rm -f "$work/phase-pre/summary-raw-trim.txt"
  ( WORK="$work/phase-pre"; report_summary "$work/phase-pre/summary2.txt" ) 2>"$SH_TMP/trim.err"
  assert_eq 0 "$?" "没有裁剪说明时也不报错"
  assert_not_contains "$(cat "$SH_TMP/trim.err")" 'ERR' "没有裁剪说明时不报错"
}

# ---------------------------------------------------------------------------
# 26) SKIP>0 时总判定必须写明"N 项因缺数据源未判定"，且不许写"无异常"
#     （实跑 generic-linux 快检 PASS 34 / SKIP 15，旧文案仍写"无异常"= 31% 未判定却给整机背书）
# ---------------------------------------------------------------------------
testcase_summary_skip_note_when_skip() {
  seed_findings \
    'NET-008|PASS|P0|正常项|1|期望：0|raw/f.txt:1|i|h|r|in-band' \
    'BMC-002|SKIP|P2|传感器状态|无 ipmitool|—|—|—|—|—|in-band' \
    'STO-003|SKIP|P0|SMART|无 smartctl|—|—|—|—|—|in-band'
  report_summary "$SH_TMP/s_skipnote.txt" 2>/dev/null
  assert_eq 0 "$?" "有 SKIP 时 summary 正常写出"
  local txt
  txt=$(cat "$SH_TMP/s_skipnote.txt")
  assert_contains "$txt" '总判定：PASS' "无 FAIL/WARN 时总判定仍是 PASS"
  assert_contains "$txt" '2 项因缺数据源未判定' "总判定里写明未判定项数"
  assert_contains "$txt" '结论仅覆盖已判定项' "说明结论的覆盖范围"
  assert_not_contains "$txt" '无异常' "SKIP>0 时不允许说无异常"

  # SKIP==0 才允许说"无异常"（否则这句话就不能再出现）
  seed_findings 'NET-008|PASS|P0|正常项|1|期望：0|raw/f.txt:1|i|h|r|in-band'
  report_summary "$SH_TMP/s_noskip.txt" 2>/dev/null
  assert_contains "$(cat "$SH_TMP/s_noskip.txt")" '无异常' "SKIP==0 时可以写无异常"
}

