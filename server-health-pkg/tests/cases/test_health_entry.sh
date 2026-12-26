#!/usr/bin/env bash
# 入口编排用例（设计 §5 入口与菜单 / §7.2 退出码 / §7.3 产物 / 计划 Task 10）
#
# 覆盖：
#   1) 版本 / 帮助 / 未知子命令 / 子命令非契约退出码归一化（Task 1 的既有断言，保留）
#   2) 参数错误（--out 缺值、未知选项）→ 退出码 2
#   3) 夹具 + 假根（SH_ROOT）跑完整快检：summary.txt / health.json / report.html / manifest.sha256 全部产出，退出码 0
#   4) 植入一条 FAIL（Secure Boot enabled）→ 退出码 1，且 FAIL 条目进 summary
#   5) --out 含空格路径（"$SH_TMP/my out dir"）全流程通过
#   6) 未知 Profile → 退 generic-linux + WARN，不崩
#   7) 非 tty 调 menu → 不挂死，按默认快检执行
#   8) summary-raw-trim.txt 存在时被拼进 summary.txt（用 SH_RAW_LIMIT_MB=0 真实触发裁剪说明）；不存在时不报错
#   9) NEXT-STEPS.txt 含证据路径与「发给」字样；verify-pre 子命令 0/1；快检→全量保留 history/fast；基线保存 + post 对比
#  10) 脱敏兜底失败 → 拒绝出包并返回非 0；菜单 9 重打包在判定缺失时报失败（不再打印"已重新生成"）
#
# 说明：全部断言都跑在"假根 SH_ROOT + 夹具 bin"里，不读宿主机 /sys、不用真网卡真盘；
#       health.sh 一律以子进程方式调用（与现场一致），断言只看产物与退出码。

# ---------------------------------------------------------------------------
# 用例内小工具（不进 lib，避免污染运行时契约）
# ---------------------------------------------------------------------------

_ENTRY_ORIG_PATH=${_ENTRY_ORIG_PATH:-$PATH}
_ENTRY_ENV=()
_ENTRY_LAST_LOG=''

# _entry_iso_path <tag>：把真实 coreutils 软链进一个隔离目录
#   目的是把宿主机的 lspci/lsblk/ip/dmesg/systemctl 等一律藏起来，采集器只看到夹具 bin，
#   否则同一份用例在不同宿主机上会得到不同 facts（结论不可复现）。
_entry_iso_path() {
  local tag=${1-}
  local dir="$SH_TMP/iso-entry-$tag" c p
  ( PATH="$_ENTRY_ORIG_PATH"; rm -rf "$dir" )
  ( PATH="$_ENTRY_ORIG_PATH"; mkdir -p "$dir" )
  for c in timeout setsid bash sh sleep cat mkdir rm rmdir tr date awk grep sed mktemp od \
    ls sort head tail tee ln chmod cp mv find du wc df dirname basename sha256sum cksum tar gzip; do
    p=$( ( PATH="$_ENTRY_ORIG_PATH"; command -v "$c" ) 2>/dev/null ) || continue
    ( PATH="$_ENTRY_ORIG_PATH"; ln -sf "$p" "$dir/$c" )
  done
  printf '%s' "$dir"
}

# _entry_root <目标目录> <夹具名...>：把多个夹具的 root/ 叠成一个假根（后面的覆盖前面的同名文件）
_entry_root() {
  local dest=${1-}
  shift
  local fx
  mkdir -p "$dest"
  for fx in "$@"; do
    ( PATH="$_ENTRY_ORIG_PATH"; cp -a "$FIXTURES/$fx/root/." "$dest/" )
  done
}

# _entry_fake_bin <tag> <命令名> <脚本内容>：造一个假命令目录（放在 PATH 最前面覆盖夹具）
_entry_fake_bin() {
  local tag=${1-} name=${2-} body=${3-}
  local dir="$SH_TMP/fakebin-$tag"
  mkdir -p "$dir"
  printf '%s\n' "$body" >"$dir/$name"
  chmod +x "$dir/$name"
  printf '%s' "$dir"
}

# _entry_run <tag> <假根> <PATH 目录> <工作目录> [health.sh 参数...]
#   子进程调用入口；stdout+stderr 落 $SH_TMP/log-<tag>.txt（路径记在 _ENTRY_LAST_LOG）。
#   返回 health.sh 的退出码。stdin 固定 /dev/null：保证"非 tty"语义可复现，且菜单不会挂死。
_entry_run() {
  local tag=${1-} root=${2-} pdir=${3-} cwd=${4-}
  shift 4
  local log="$SH_TMP/log-$tag.txt"
  _ENTRY_LAST_LOG=$log
  (
    cd "$cwd" || exit 1
    export SH_ROOT="$root"
    export PATH="$pdir"
    if [ "${#_ENTRY_ENV[@]}" -gt 0 ]; then
      export "${_ENTRY_ENV[@]}"
    fi
    timeout 300 bash "$SH_PKG_DIR/health.sh" "$@"
  ) >"$log" 2>&1 </dev/null
  return $?
}

# _entry_out_path <out 目录> <相对路径>：取唯一 run 目录下的产物路径（找不到输出空串）
_entry_out_path() {
  local out=${1-} rel=${2-} run
  run=$(find "$out" -maxdepth 1 -mindepth 1 -type d -name 'server-health-*' 2>/dev/null | sort | tail -n 1)
  if [ -z "$run" ]; then
    printf ''
    return 0
  fi
  printf '%s' "$run/$rel"
}

# _entry_log：上一次 _entry_run 的完整输出
_entry_log() {
  if [ -r "${_ENTRY_LAST_LOG:-}" ]; then
    cat "$_ENTRY_LAST_LOG"
  fi
}

# _entry_fake_df：夹具 df
#   宿主机磁盘占用（WSL 的根盘常常已经 90%+）会把 STO-005 判成 FAIL，让用例随机器变化；
#   这里给一份固定的 30% 输出，既满足 live_free_mb 的 -Pk 解析（第 4 列 = 可用 KB），
#   也满足 collect-storage 的 -hP / -iP 使用率解析。
_entry_fake_df() {
  local dir="$SH_TMP/fakebin-df"
  mkdir -p "$dir"
  cat >"$dir/df" <<'STUB'
#!/usr/bin/env bash
# 夹具 df：容量 30%（低于 90% 阈值），可用约 70GB
printf 'Filesystem            1024-blocks     Used Available Capacity Mounted on\n'
printf '/dev/mapper/vg-root     104857600 31457280  73338880      30%% /\n'
STUB
  chmod +x "$dir/df"
  printf '%s' "$dir"
}

# _entry_std_path <tag>：夹具环境（假根 h620 + 四口网卡夹具 + 夹具 df）；返回 PATH 目录
_entry_std_path() {
  local tag=${1-}
  printf '%s' "$(_entry_fake_df):$(_entry_iso_path "$tag"):$FIXTURES/detect-h620/bin:$FIXTURES/net-four-down/bin"
}

# ---------------------------------------------------------------------------
# 1) 版本 / 帮助 / 未知子命令 / 退出码归一化
# ---------------------------------------------------------------------------

testcase_version_and_help_exit_zero() {
  local out rc
  out=$(bash "$SH_PKG_DIR/health.sh" --version 2>/dev/null)
  rc=$?
  assert_eq 0 "$rc" "--version 退出码 0"
  assert_contains "$out" 'server-health' "--version 输出工具名"

  bash "$SH_PKG_DIR/health.sh" --help >/dev/null 2>&1
  assert_eq 0 "$?" "--help 退出码 0"

  bash "$SH_PKG_DIR/health.sh" help >/dev/null 2>&1
  assert_eq 0 "$?" "help 子命令退出码 0"

  bash "$SH_PKG_DIR/health.sh" version >/dev/null 2>&1
  assert_eq 0 "$?" "version 子命令退出码 0"

  # 无参数（菜单）在 Task 10 起会真的跑快检，退出码随判定变化，故由
  # testcase_menu_non_tty_degrades_to_fast 用夹具覆盖"不挂死 + 按默认快检执行"。
}

testcase_unknown_subcommand_exit_2() {
  bash "$SH_PKG_DIR/health.sh" nosuchcmd >/dev/null 2>&1
  assert_eq 2 "$?" "未知子命令退出码 2"
}

# 参数错误必须退 2（不是 1）：1 是"有 FAIL"，把用法错误混进 1 会让自动化误判现场状态。
testcase_args_error_exit_2() {
  bash "$SH_PKG_DIR/health.sh" snapshot --out >/dev/null 2>&1
  assert_eq 2 "$?" "--out 缺值退出码 2"

  bash "$SH_PKG_DIR/health.sh" snapshot --nonsense >/dev/null 2>&1
  assert_eq 2 "$?" "未知选项退出码 2"

  bash "$SH_PKG_DIR/health.sh" verify-pre --snapshot-dir >/dev/null 2>&1
  assert_eq 2 "$?" "verify-pre --snapshot-dir 缺值退出码 2"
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

# ---------------------------------------------------------------------------
# 2) 完整快检：四件产物齐 + 退出码 0 + NEXT-STEPS 内容
# ---------------------------------------------------------------------------

testcase_snapshot_artifacts() {
  local root="$CASE_DIR/root-ok" out="$CASE_DIR/out-ok" pdir
  _entry_root "$root" detect-h620 net-four-down
  pdir=$(_entry_std_path ok)

  _entry_run ok "$root" "$pdir" "$CASE_DIR" snapshot --fast --out "$out" --profile generic-linux
  assert_eq 0 "$?" "无 FAIL 的快检退出码 0（日志：$_ENTRY_LAST_LOG）"

  local phase="$(_entry_out_path "$out" phase-pre)"
  assert_file_exists "$phase/summary.txt" "summary.txt 已产出"
  assert_file_exists "$phase/health.json" "health.json 已产出"
  assert_file_exists "$phase/report.html" "report.html 已产出"
  assert_file_exists "$(_entry_out_path "$out" manifest.sha256)" "manifest.sha256 已产出（run 目录根）"
  assert_file_exists "$phase/NEXT-STEPS.txt" "NEXT-STEPS.txt 已产出"

  local summary ns
  summary=$(cat "$phase/summary.txt" 2>/dev/null)
  assert_contains "$summary" '一、总判定' "summary 固定三段"
  assert_not_contains "$summary" '原始证据裁剪说明' "未超限时 summary 不拼裁剪说明"

  # NEXT-STEPS：证据路径 + 怎么发给别人 + 带外补采命令（设计 §8.1 硬性要求）
  ns=$(cat "$phase/NEXT-STEPS.txt" 2>/dev/null)
  assert_contains "$ns" "$phase" "NEXT-STEPS 写明证据路径"
  assert_contains "$ns" '发给' "NEXT-STEPS 写明怎么发给别人"
  assert_contains "$ns" 'Collect-Bmc.ps1' "NEXT-STEPS 给出带外补采命令"
  assert_contains "$(_entry_log)" 'NEXT-STEPS' "终端也提示 NEXT-STEPS 位置"
}

# ---------------------------------------------------------------------------
# 3) 存在 FAIL → 退出码 1
# ---------------------------------------------------------------------------

testcase_snapshot_exit_1_on_fail() {
  local root="$CASE_DIR/root-fail" out="$CASE_DIR/out-fail" fake pdir
  _entry_root "$root" detect-h620 net-four-down
  # 植入 FAIL：Secure Boot = enabled（规则 SYS-004 是 FAIL/P0）
  fake=$(_entry_fake_bin fail mokutil '#!/usr/bin/env bash
printf "SecureBoot enabled\n"')
  pdir="$fake:$(_entry_std_path fail)"

  _entry_run fail "$root" "$pdir" "$CASE_DIR" snapshot --fast --out "$out"
  assert_eq 1 "$?" "存在 FAIL 时退出码 1（日志：$_ENTRY_LAST_LOG）"

  local summary
  summary=$(cat "$(_entry_out_path "$out" phase-pre/summary.txt)" 2>/dev/null)
  assert_contains "$summary" '总判定：FAIL' "summary 总判定为 FAIL"
  assert_contains "$summary" 'SYS-004' "FAIL 条目进 summary"
}

# ---------------------------------------------------------------------------
# 4) --out 含空格路径（U 盘挂载点 /mnt/My USB 的等价场景）
# ---------------------------------------------------------------------------

testcase_out_dir_with_spaces() {
  local root="$CASE_DIR/root-space" pdir out
  _entry_root "$root" detect-h620 net-four-down
  pdir=$(_entry_std_path space)
  out="$SH_TMP/my out dir"

  _entry_run space "$root" "$pdir" "$CASE_DIR" snapshot --fast --out "$out"
  assert_eq 0 "$?" "含空格输出目录全流程退出码 0（日志：$_ENTRY_LAST_LOG）"
  assert_file_exists "$(_entry_out_path "$out" phase-pre/summary.txt)" "含空格路径下 summary.txt 已产出"
  assert_file_exists "$(_entry_out_path "$out" manifest.sha256)" "含空格路径下 manifest 已产出"
}

# ---------------------------------------------------------------------------
# 5) 未知 Profile → 退 generic-linux + WARN，不崩
# ---------------------------------------------------------------------------

testcase_unknown_profile_falls_back() {
  local root="$CASE_DIR/root-prof" out="$CASE_DIR/out-prof" pdir
  _entry_root "$root" detect-h620 net-four-down
  pdir=$(_entry_std_path prof)

  _entry_run prof "$root" "$pdir" "$CASE_DIR" snapshot --fast --out "$out" --profile nosuch-model
  assert_eq 0 "$?" "未知 Profile 不崩（退出码 0，日志：$_ENTRY_LAST_LOG）"
  assert_contains "$(_entry_log)" '[WARN]' "未知 Profile 有 WARN"
  assert_contains "$(_entry_log)" 'generic-linux' "回退到 generic-linux 并在日志里说明"
  assert_file_exists "$(_entry_out_path "$out" phase-pre/summary.txt)" "回退后仍产出 summary.txt"
}

# ---------------------------------------------------------------------------
# 6) 非 tty 调 menu：不挂死，按默认快检执行
# ---------------------------------------------------------------------------

testcase_menu_non_tty_degrades_to_fast() {
  local root="$CASE_DIR/root-menu" pdir work
  _entry_root "$root" detect-h620 net-four-down
  pdir=$(_entry_std_path menu)
  work="$SH_TMP/menu-work"
  mkdir -p "$work"

  _entry_run menu "$root" "$pdir" "$work" menu
  assert_eq 0 "$?" "menu 在非 tty 下不挂死且退出码 0（日志：$_ENTRY_LAST_LOG）"
  assert_contains "$(_entry_log)" '快检' "非 tty 时提示自动退化为快检"
  assert_file_exists "$work/server-health-out" "默认输出目录 ./server-health-out 被创建"
  assert_file_exists "$(_entry_out_path "$work/server-health-out" phase-pre/summary.txt)" "默认快检产出 summary.txt"
}

# ---------------------------------------------------------------------------
# 7) summary-raw-trim.txt → summary.txt（存在时拼接，不存在时不报错）
# ---------------------------------------------------------------------------

testcase_trim_notice_merged_into_summary() {
  local root="$CASE_DIR/root-trim" pdir out="$CASE_DIR/out-trim"
  _entry_root "$root" detect-h620 net-four-down
  pdir=$(_entry_std_path trim)

  # SH_RAW_LIMIT_MB=0：raw 必然超限 → live_trim_raw 写 summary-raw-trim.txt → 编排层拼进 summary.txt
  _ENTRY_ENV=("SH_RAW_LIMIT_MB=0")
  _entry_run trim "$root" "$pdir" "$CASE_DIR" snapshot --fast --out "$out"
  local rc=$?
  _ENTRY_ENV=()
  assert_eq 0 "$rc" "超限裁剪不改变退出码（日志：$_ENTRY_LAST_LOG）"

  local phase="$(_entry_out_path "$out" phase-pre)"
  assert_file_exists "$phase/summary-raw-trim.txt" "裁剪说明落在 summary 侧"
  assert_contains "$(cat "$phase/summary.txt" 2>/dev/null)" '原始证据裁剪说明' "裁剪说明被拼进 summary.txt"
}

# ---------------------------------------------------------------------------
# 8) verify-pre 子命令：不完整 → 1，完整 → 0
# ---------------------------------------------------------------------------

testcase_verify_pre_subcommand() {
  local root="$CASE_DIR/root-vp" pdir out="$CASE_DIR/out-vp" empty="$CASE_DIR/empty-run"
  _entry_root "$root" detect-h620 net-four-down
  pdir=$(_entry_std_path vp)
  mkdir -p "$empty"

  _entry_run vp-missing "$root" "$pdir" "$CASE_DIR" verify-pre --snapshot-dir "$empty"
  assert_eq 1 "$?" "不完整快照返回 1（日志：$_ENTRY_LAST_LOG）"
  assert_contains "$(_entry_log)" '缺少' "列出缺失项"

  _entry_run vp-run "$root" "$pdir" "$CASE_DIR" snapshot --fast --out "$out"
  assert_eq 0 "$?" "先跑一次快检（日志：$_ENTRY_LAST_LOG）"

  local run
  run=$(find "$out" -maxdepth 1 -mindepth 1 -type d -name 'server-health-*' 2>/dev/null | sort | tail -n 1)
  _entry_run vp-ok "$root" "$pdir" "$CASE_DIR" verify-pre --snapshot-dir "$run"
  assert_eq 0 "$?" "完整快照返回 0（日志：$_ENTRY_LAST_LOG）"
}

# ---------------------------------------------------------------------------
# 9) 快检 → 全量：同一个 run 目录保留 history/fast
# ---------------------------------------------------------------------------

testcase_fast_then_full_keeps_history() {
  local root="$CASE_DIR/root-hf" pdir out="$CASE_DIR/out-hf"
  _entry_root "$root" detect-h620 net-four-down
  pdir=$(_entry_std_path hf)

  _entry_run hf-fast "$root" "$pdir" "$CASE_DIR" snapshot --fast --out "$out"
  assert_eq 0 "$?" "快检退出码 0（日志：$_ENTRY_LAST_LOG）"

  _entry_run hf-full "$root" "$pdir" "$CASE_DIR" full --out "$out"
  assert_eq 0 "$?" "全量退出码 0（日志：$_ENTRY_LAST_LOG）"

  assert_file_exists "$(_entry_out_path "$out" history/fast/health.json)" "快检那一版保留在 history/fast"
  assert_file_exists "$(_entry_out_path "$out" phase-pre/summary.txt)" "全量结果覆盖正式产物"
}

# ---------------------------------------------------------------------------
# 11) 菜单 9「重新生成报告包」：判定缺失时必须报失败，不能再打印"已重新生成"
# ---------------------------------------------------------------------------

testcase_regen_missing_findings_no_false_success() {
  # shellcheck source=../../health.sh
  . "$SH_PKG_DIR/health.sh"

  local out="$CASE_DIR/regen-out" run log
  run="$out/server-health-regen-sn-20260101-000000"
  mkdir -p "$run/phase-pre/facts" "$run/phase-pre/raw"
  printf 'machine_id\tREGEN-SN-1\tin-band\t\t\n' >"$run/phase-pre/facts/env.tsv"
  printf 'x\n' >"$run/phase-pre/raw/x.txt"
  # 0 行 findings：等价于"复制不完整的 run 目录"（也是 WinPE 的 : > findings.tsv 现场）
  : >"$run/phase-pre/findings.tsv"
  log="$CASE_DIR/regen.log"

  ( SH_OUT="$out"; _entry_regen ) >"$log" 2>&1
  assert_eq 2 "$?" "判定缺失时重打包返回非 0（不再假成功）"

  local txt
  txt=$(cat "$log")
  assert_not_contains "$txt" '已重新生成' "不能打印'报告包已重新生成'"
  assert_contains "$txt" '未能重新生成' "打印中文失败原因"
  assert_eq 0 "$(ls "$run"/*.tar.gz 2>/dev/null | wc -l | tr -d ' ')" "不产出内部全量包"
  assert_eq 0 "$(ls "$run"/*summary*.zip 2>/dev/null | wc -l | tr -d ' ')" "不产出对外精简包"
}

# ---------------------------------------------------------------------------
# 12) 脱敏兜底失败（假 mv 让写回失败）→ 拒绝出包，子命令返回非 0
# ---------------------------------------------------------------------------

testcase_sanitize_failure_refuses_pack() {
  local root="$CASE_DIR/root-sanfail" out="$CASE_DIR/out-sanfail" pdir fake real_mv run
  _entry_root "$root" detect-h620 net-four-down
  real_mv=$(command -v mv)
  # 只让"脱敏写回"用的临时文件命名失败，其余 mv 调用（打包/搬运）保持真实行为
  fake=$(_entry_fake_bin sanfail mv "#!/usr/bin/env bash
for a in \"\$@\"; do
  case \"\$a\" in
    *sh-sanitize.*) printf 'mv: 模拟写回失败\n' >&2; exit 1 ;;
  esac
done
exec $real_mv \"\$@\"")
  pdir="$fake:$(_entry_std_path sanfail)"

  _entry_run sanfail "$root" "$pdir" "$CASE_DIR" snapshot --fast --out "$out"
  assert_eq 2 "$?" "脱敏失败 → 子命令返回非 0（不再带未脱敏内容出包）"
  assert_contains "$(_entry_log)" '[ERR]' "stderr 有 [ERR]"
  assert_contains "$(_entry_log)" '脱敏' "中文说明脱敏失败"

  run=$(find "$out" -maxdepth 1 -mindepth 1 -type d -name 'server-health-*' 2>/dev/null | sort | tail -n 1)
  assert_eq 0 "$([ -n "$run" ] && echo 0 || echo 1)" "run 目录仍保留（证据不删）"
  assert_eq 0 "$(ls "$run"/*.tar.gz 2>/dev/null | wc -l | tr -d ' ')" "不产出内部全量包"
  assert_eq 0 "$(ls "$run"/*summary*.zip 2>/dev/null | wc -l | tr -d ' ')" "不产出对外精简包"
}

# ---------------------------------------------------------------------------
# 13) 基线：pre 保存 → post 对比出 diff.txt；baseline list 可用
# ---------------------------------------------------------------------------

testcase_baseline_save_and_compare() {
  local root="$CASE_DIR/root-base" pdir out="$CASE_DIR/out-base" bdir="$CASE_DIR/base"
  _entry_root "$root" detect-h620 net-four-down
  pdir=$(_entry_std_path base)

  _entry_run base-pre "$root" "$pdir" "$CASE_DIR" snapshot --fast --out "$out" --baseline-dir "$bdir"
  assert_eq 0 "$?" "快检（pre）退出码 0（日志：$_ENTRY_LAST_LOG）"

  local saved
  saved=$(find "$bdir" -name '*.json' -type f 2>/dev/null | head -n 1)
  assert_file_exists "$saved" "pre 阶段写入基线"

  _entry_run base-post "$root" "$pdir" "$CASE_DIR" snapshot --fast --phase post --out "$out" --baseline-dir "$bdir"
  assert_eq 0 "$?" "post 阶段退出码 0（日志：$_ENTRY_LAST_LOG）"

  local run
  run=$(find "$out" -maxdepth 1 -mindepth 1 -type d -name 'server-health-*' 2>/dev/null | sort | tail -n 1)
  assert_file_exists "$run/diff.txt" "post 阶段产出 diff.txt"
  assert_contains "$(cat "$run/diff.txt" 2>/dev/null)" '基线差异' "diff.txt 是中文基线差异"

  _entry_run base-list "$root" "$pdir" "$CASE_DIR" baseline list --baseline-dir "$bdir"
  assert_eq 0 "$?" "baseline list 退出码 0（日志：$_ENTRY_LAST_LOG）"
  assert_contains "$(_entry_log)" '基线' "baseline list 输出中文清单"
}
