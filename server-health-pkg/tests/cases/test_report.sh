#!/usr/bin/env bash
# 报告层用例（设计 §7.3 / 计划 Task 8）
#
# 覆盖：
#   1) summary 固定三段（总判定 / 关键 FAIL·WARN / 统计与资产）且带证据路径
#   2) health.json 合法，且与 tests/fixtures/baseline/pre.json **同构**（字段名与嵌套层级一致）
#   3) HTML 自包含（无外链、无外字体）、按状态着色、特殊字符被转义
#   4) 两档交付包：内部 tar.gz 含全量 raw；对外包只含 FAIL/WARN 引用的证据；路径含空格
#   5) 空 findings：summary/JSON/HTML 都不崩，且写"无异常"结论
#   6) 证据指向的 raw 文件不存在：不崩、有警告、包照样产出
#   7) tar/zip 缺失：降级为目录并在 stderr 说明
#   8) manifest.sha256：每行 sha256 + 相对路径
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

# _report_seed_run <run_dir>：造一个"含空格路径下"的 run 目录（phase-pre/raw 两个文件 + facts）
_report_seed_run() {
  local run=$1
  mkdir -p "$run/phase-pre/raw" "$run/phase-pre/facts"
  printf 'mlx5_core fatal error\n' >"$run/phase-pre/raw/dmesg-mlx5.txt"
  printf 'irrelevant\n' >"$run/phase-pre/raw/other.txt"
  printf 'machine_id\tH620G50SNABC123\tin-band\traw/detect-dmi.txt:1\t\n' \
    >"$run/phase-pre/facts/env.tsv"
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
# 5) 两档交付包（含空格路径；zip 桩覆盖 zip 主路径）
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
# 6) 空 findings：不崩 + "无异常"
# ---------------------------------------------------------------------------
testcase_no_findings_says_clean() {
  seed_findings

  report_summary "$SH_TMP/s0.txt"
  assert_eq 0 "$?" "空 findings 时 summary 不崩"
  local txt
  txt=$(cat "$SH_TMP/s0.txt")
  assert_contains "$txt" '总判定：PASS' "无 FAIL/WARN 判 PASS"
  assert_contains "$txt" '无异常' "明确写无异常"
  assert_contains "$txt" '无' "关键段写明无项"

  report_json "$SH_TMP/h0.json"
  assert_eq 0 "$?" "空 findings 时 JSON 不崩"
  assert_exit 0 python3 -c 'import json,sys;json.load(open(sys.argv[1],encoding="utf-8"))' "$SH_TMP/h0.json"
  assert_contains "$(cat "$SH_TMP/h0.json")" '"findings": []' "空数组照契约输出"

  report_html "$SH_TMP/r0.html"
  assert_eq 0 "$?" "空 findings 时 HTML 不崩"
  assert_contains "$(cat "$SH_TMP/r0.html")" '无异常' "HTML 也写无异常"
}

# ---------------------------------------------------------------------------
# 7) 特殊字符：JSON 仍合法、HTML 被转义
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
# 8) 证据指向的 raw 文件不存在：不崩、有说明、包照样产出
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
# 9) tar/zip 都缺失：降级为目录并说明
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
# 10) manifest.sha256
# ---------------------------------------------------------------------------
testcase_manifest_hash_lists_files() {
  local run="$SH_TMP/run-manifest"
  mkdir -p "$run/phase-pre"
  printf '总判定：PASS\n' >"$run/phase-pre/summary.txt"
  printf '{"schema_version": "1.0"}\n' >"$run/phase-pre/health.json"

  report_manifest "$run"
  assert_eq 0 "$?" "report_manifest 正常结束"
  assert_eq 0 "$([ -f "$run/manifest.sha256" ] && echo 0 || echo 1)" "manifest.sha256 已生成"
  local man
  man=$(cat "$run/manifest.sha256")
  assert_eq 1 "$(printf '%s\n' "$man" | grep -c '  phase-pre/summary.txt$')" "记录相对路径"
  assert_eq 1 "$(printf '%s\n' "$man" | grep -c '^[0-9a-f]\{64\}  phase-pre/health.json$')" "行首是 sha256"
  assert_eq 0 "$(printf '%s\n' "$man" | grep -c 'manifest.sha256')" "不含自身"
}
