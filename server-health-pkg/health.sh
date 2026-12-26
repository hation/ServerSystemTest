#!/usr/bin/env bash
# server-health 巡检入口：子命令分发 + 交互菜单 + 快检/全量编排 + NEXT-STEPS
# （设计 §5 入口与菜单 / §7.2 退出码 / §7.3 产物 / §8.1 提醒机制；计划 Task 10）
#
# 用法：
#   health.sh [选项]                      等价于 snapshot（无参数且 stdin 是终端时进菜单）
#   health.sh snapshot [选项]             一次巡检（默认快检）
#   health.sh full [选项]                 全量取证
#   health.sh menu                        交互菜单（stdin 非终端时自动退化为默认快检）
#   health.sh baseline <list|dir|save|compare> [选项]   基线管理
#   health.sh verify-pre [--snapshot-dir DIR]           采集前自检 / 快照完整性检查
#   health.sh version | help
#
# 编排流程（顺序写死，改需评审）：
#   live_resolve_out（不可写即中止，绝不退 /tmp）→ live_detect →（WinPE 只跑带外）
#   → Profile 加载（失败退 generic-linux 并 WARN）→ live_verify_pre 门禁
#   → detect_env（先拿机器身份，run 目录名要用）→ run_round（各域采集，fast/full 分级）
#   → rules_run → live_trim_raw → live_sanitize_dir（失败即拒出包并返回 2）
#   → report_summary/report_json/report_html → 拼接 summary-raw-trim.txt
#   → 基线（可选）→ write_next_steps → report_pack → report_manifest → 终端醒目块
#
# 退出码（设计 §7.2）：0 无 FAIL（含 WARN） / 1 存在 FAIL / 2 参数或运行错误 / 3 保留
#
# 硬约束：
#   - 纯 bash 4 + GNU awk + coreutils，零运行时依赖（不引 jq/python/yq）。
#   - 严格只读：不写目标系统盘、不改网络/驱动/BIOS/BMC/RAID、不联网、不装包。
#   - 默认输出 ./server-health-out；**绝不默认写 /tmp 或 /var/lib**。
#   - 系统文件读经 read_sys、外部命令经 run_cmd（都在 lib/ 内）；本文件只做编排，不直接抓取。
#   - `set -uo pipefail`（**不加 -e**）：单个采集器/单条命令失败不得中断整轮。
set -uo pipefail

SH_PKG_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
export SH_PKG_DIR

# shellcheck source=lib/common.sh
. "$SH_PKG_DIR/lib/common.sh"
# shellcheck source=lib/facts.sh
. "$SH_PKG_DIR/lib/facts.sh"
# shellcheck source=lib/detect.sh
. "$SH_PKG_DIR/lib/detect.sh"
# shellcheck source=lib/profile.sh
. "$SH_PKG_DIR/lib/profile.sh"
# shellcheck source=lib/collect-platform.sh
. "$SH_PKG_DIR/lib/collect-platform.sh"
# shellcheck source=lib/collect-ras.sh
. "$SH_PKG_DIR/lib/collect-ras.sh"
# shellcheck source=lib/collect-storage.sh
. "$SH_PKG_DIR/lib/collect-storage.sh"
# shellcheck source=lib/collect-network.sh
. "$SH_PKG_DIR/lib/collect-network.sh"
# shellcheck source=lib/collect-software.sh
. "$SH_PKG_DIR/lib/collect-software.sh"
# shellcheck source=lib/collect-bmc.sh
. "$SH_PKG_DIR/lib/collect-bmc.sh"
# shellcheck source=lib/rules.sh
. "$SH_PKG_DIR/lib/rules.sh"
# shellcheck source=lib/report.sh
. "$SH_PKG_DIR/lib/report.sh"
# shellcheck source=lib/baseline.sh
. "$SH_PKG_DIR/lib/baseline.sh"
# shellcheck source=lib/live.sh
. "$SH_PKG_DIR/lib/live.sh"

sh_init

# 未进入编排前的 facts 目录（单独调用 lib 或报告层时的兜底；编排中会被改到 <run>/phase-*/facts）
FACTS_DIR="${FACTS_DIR:-$SH_TMP/facts}"
export FACTS_DIR

DEFAULT_OUT='./server-health-out'
ENTRY_OUT=''
ENTRY_RUN=''
ENTRY_PHASE_DIR=''
ENTRY_COLOR=0
ENTRY_ASSUME_YES=0
ENTRY_BASELINE_PATH=''
ENTRY_DIFF_PATH=''

usage() {
  cat <<EOF
server-health $SH_VERSION —— 服务器健康巡检（离线只读）

用法：
  health.sh [选项]                       等价于 health.sh snapshot（无参数时进交互菜单）
  health.sh snapshot [选项]              一次巡检（默认快检）
  health.sh full [选项]                  全量取证（逐盘 SMART / 全设备 lspci -vv）
  health.sh menu                         交互菜单（stdin 非终端时自动退化为默认快检）
  health.sh baseline <list|dir|save|compare> [选项]   基线管理（列出 / 保存 / 对比）
  health.sh verify-pre [--snapshot-dir DIR]           采集前自检；带 --snapshot-dir 时查快照完整性
  health.sh version | --version          打印版本
  health.sh help | --help                打印本帮助

选项（snapshot / full 通用）：
  --out <目录>            输出目录（默认 ./server-health-out，可指到 U 盘；绝不默认 /tmp）
  --fast | --full         快检（默认）/ 全量
  --profile <名字>        Profile 名（找不到回退 generic-linux 并 WARN）
  --phase <pre|post>      阶段（post = 修复后验收，默认与上次基线对比）
  --machine-id <ID>       覆盖机器标识（占位身份或多机场景）
  --baseline-dir <目录>   基线目录（等价于环境变量 BASELINE_DIR）
  --baseline-save         本次结果写入基线
  --baseline-compare      与上次基线做前后对比（输出 <run>/diff.txt）
  --no-color              关闭彩色（默认仅在终端加粗，管道下本就无色）
  --yes                   非交互确认（跳过菜单里的确认提示）

退出码：0 无 FAIL（含 WARN） / 1 存在 FAIL / 2 参数或运行错误 / 3 保留
产物：<out>/server-health-<机器>-<时间>/phase-pre/{summary.txt,health.json,report.html,NEXT-STEPS.txt,facts/,raw/}
      <out>/server-health-<机器>-<时间>/{manifest.sha256, *.tar.gz, server-health-summary-*.zip}
EOF
}

# ---------------------------------------------------------------- 小工具

# _entry_normalize_rc <rc>：只放行契约码，其余折成 2（运行错误）
_entry_normalize_rc() {
  case "${1-}" in
    0 | 1 | 2 | 3) return "${1-}" ;;
    *)
      log_err "非契约退出码 ${1-}，归一化为 2"
      return 2
      ;;
  esac
}

# _entry_cleanup_tmp：只清理"本进程自己创建"的 SH_TMP（sh_init 里置 SH_TMP_OWNED=1）
_entry_cleanup_tmp() {
  if [ "${SH_TMP_OWNED:-0}" = 1 ] && [ -n "${SH_TMP:-}" ] && [ -d "$SH_TMP" ]; then
    rm -rf "$SH_TMP"
  fi
}

# _entry_emph <文本>：终端加粗（--no-color 或非终端时原样输出）
_entry_emph() {
  if [ "${ENTRY_COLOR:-0}" = 1 ]; then
    printf '\033[1m%s\033[0m' "${1-}"
  else
    printf '%s' "${1-}"
  fi
}

# _entry_safe_name <str>：目录名白名单归一并（SN 可能带空格/斜杠）
_entry_safe_name() {
  local s=${1-}
  s=${s//[^A-Za-z0-9._-]/_}
  case "$s" in
    '' | '.' | '..') s='unknown' ;;
  esac
  printf '%s' "$s"
}

# _entry_run_phase_dir <run_dir>：本次 run 的正式产物目录（post 优先，其次 pre）
_entry_run_phase_dir() {
  local run=${1-}
  if [ -d "$run/phase-post" ]; then
    printf '%s' "$run/phase-post"
  elif [ -d "$run/phase-pre" ]; then
    printf '%s' "$run/phase-pre"
  else
    printf '%s' "$run"
  fi
}

# _entry_fail_count <findings.tsv>：FAIL 条数（退出码判定口径）
_entry_fail_count() {
  local f=${1-}
  if [ ! -r "$f" ]; then
    printf '0\n'
    return 0
  fi
  awk -F'\t' '$2 == "FAIL" { c++ } END { print c + 0 }' "$f"
}

# _entry_status_count <断载文件> <STATUS>：某状态条数
_entry_status_count() {
  local f=${1-} want=${2-}
  if [ ! -r "$f" ]; then
    printf '0\n'
    return 0
  fi
  awk -F'\t' -v s="$want" '$2 == s { c++ } END { print c + 0 }' "$f"
}

# ---------------------------------------------------------------- 采集调度

# _entry_collect <名字> <采集命令...>
#   每个采集器都在**子 shell** 里跑：单个采集器崩溃/返回非零都不中断整轮。
#   结果落 $WORK/collectors.tsv（3 列：name status reason），供报告层 run.collectors 使用。
_entry_collect() {
  local name=${1-}
  shift
  if [ "$#" -eq 0 ]; then
    log_err "_entry_collect 需要采集命令（name=$name）"
    return 0
  fi
  local rc=0
  ( "$@" ) || rc=$?
  if [ "$rc" -eq 0 ]; then
    printf '%s\tok\t\n' "$name" >>"$WORK/collectors.tsv"
  else
    printf '%s\tpartial\t采集返回非零（rc=%s），该域缺失项在报告里记 SKIP\n' "$name" "$rc" >>"$WORK/collectors.tsv"
    log_warn "采集器 ${name} 返回 ${rc}：已继续（缺失项会以 SKIP 写进报告，不会当成通过）"
  fi
  return 0
}

# run_round <fast|full>：跑一轮采集 → 规则 → （报告由 _entry_finish 统一出）
run_round() {
  local mode=${1:-fast}
  case "$mode" in
    fast | full) ;;
    *)
      log_err "run_round 需要 fast|full（收到 '$mode'）"
      return 2
      ;;
  esac
  if [ -z "${WORK:-}" ] || [ ! -d "$WORK" ]; then
    log_err "run_round 需要已存在的 WORK 目录（${WORK:-<空>}）"
    return 2
  fi

  : >"$WORK/collectors.tsv"

  # 快检**压根没采**的 key 域（本模式不产出这些事实）：
  #   pci.*            —— 快检不跑 collect_pcie（全设备 lspci -vv / 空桥 / 链路 / BAR）
  #   net.*.module.*   —— 快检不跑 ethtool -m（光模块告警与温度）
  # 规则层据此把相关 SKIP 的原因写成「快检不含该项，请用 full 补齐」：
  # "没查"与"本机没有"必须能区分（dmesg 的 mlx5 事实由 collect_ras 在快检也采，故不在本清单里）。
  if [ "$mode" = full ]; then
    SH_SKIP_KEY_GLOBS=''
  else
    SH_SKIP_KEY_GLOBS='pci.* net.*.module.*'
  fi
  export SH_SKIP_KEY_GLOBS

  _entry_collect platform collect_platform
  _entry_collect ras collect_ras
  if [ "$mode" = full ]; then
    _entry_collect pcie collect_pcie
  else
    printf 'pcie\tskip\t快检不含全设备 lspci -vv（用 full 做全量取证时补齐）\n' >>"$WORK/collectors.tsv"
  fi
  _entry_collect storage collect_storage "$mode"
  _entry_collect network collect_network "$mode"
  _entry_collect software collect_software
  _entry_collect bmc collect_bmc

  return 0
}

# ---------------------------------------------------------------- NEXT-STEPS

# write_next_steps <run_dir>：写 <phase>/NEXT-STEPS.txt（中文：证据路径 / FAIL 条目 / 怎么发出去 /
#   前后对比 / U 盘与 WinPE 下一步），并返回文件路径（stdout 不打印正文，正文由终端块摘要提示）
write_next_steps() {
  local run=${1-} phase_dir nfail nwarn bmc_avail bmc_line fails out_file
  if [ -z "$run" ] || [ ! -d "$run" ]; then
    log_err "write_next_steps 需要一个存在的 run 目录：${run:-<空>}"
    return 1
  fi
  phase_dir=$(_entry_run_phase_dir "$run")
  out_file="$phase_dir/NEXT-STEPS.txt"

  nfail=$(_entry_fail_count "$phase_dir/findings.tsv")
  nwarn=$(_entry_status_count "$phase_dir/findings.tsv" WARN)

  fails=''
  if [ -r "$phase_dir/findings.tsv" ]; then
    fails=$(awk -F'\t' '$2 == "FAIL" {
        printf "  - %s %s %s\n    实际：%s\n    证据：%s\n    手册：%s\n", $1, ($3 == "" ? "--" : $3), $4, $5, $7, $9
      }' "$phase_dir/findings.tsv")
  fi

  bmc_avail=$(fact_get bmc bmc.available 2>/dev/null) || bmc_avail=''
  case "$bmc_avail" in
    yes) bmc_line='带内 IPMI 已采到 SEL/SDR/传感器：带外 Redfish 只是"可选补充"（固件清单与 Thermal/Power 明细）' ;;
    no) bmc_line='带内 IPMI 未采到（本机无 /dev/ipmi0 或缺少 ipmitool）：BMC SEL / 传感器 / PSU 需按下面命令做带外补采' ;;
    *) bmc_line='本档未产出 BMC 事实：BMC SEL / 传感器 / PSU 需按下面命令做带外补采' ;;
  esac

  {
    printf '================ 下一步（NEXT-STEPS） ================\n'
    printf '生成时间：%s\n' "$(ts_now)"
    printf '包版本：%s    模式：%s    阶段：%s\n' "$SH_VERSION" "${SH_MODE:-inband}" "${SH_PHASE:-pre}"
    printf '\n== 一、证据在哪里 ==\n'
    printf '本次证据目录：%s\n' "$phase_dir"
    printf '  - 一页结论（先看这个）：%s/summary.txt\n' "$phase_dir"
    printf '  - 机器可读结论：%s/health.json\n' "$phase_dir"
    printf '  - 给人看的报告：%s/report.html（双击用浏览器打开，自包含、无外链）\n' "$phase_dir"
    printf '  - 原始证据：%s/raw/（facts/ 是归一化事实）\n' "$phase_dir"
    printf '  - 完整性校验：%s/manifest.sha256\n' "$run"
    printf '\n== 二、必看的 FAIL 条目（共 %s 项；WARN %s 项见 summary）==\n' "$nfail" "$nwarn"
    if [ "$nfail" -eq 0 ]; then
      printf '（无 FAIL：本档没有必须立即处理的项，按 summary 第二段的 WARN 跟进即可）\n'
    else
      printf '%s\n' "$fails"
      printf '处理顺序：先 P0，再 P1；每条都按"实际 / 证据 / 建议 / 手册"四行定位。\n'
    fi
    printf '\n== 三、怎么发给别人 ==\n'
    printf '  对外精简包（推荐先发这个）：%s/server-health-summary-*.zip\n' "$run"
    printf '    （目标机没有 zip 命令时会退化为同名 .tar.gz，内容相同）\n'
    printf '    只含 summary.txt + health.json + report.html + FAIL/WARN 引用的证据，已二次脱敏。\n'
    printf '  内部全量包（要完整现场证据时发这个）：%s/server-health-*.tar.gz\n' "$run"
    printf '  只贴文字时：把 %s/summary.txt 的内容贴进工单即可。\n' "$phase_dir"
    printf '  发给别人前：确认 %s/manifest.sha256 一并附上（对方可校验文件未被改动）。\n' "$run"
    printf '\n== 四、怎么做前后对比（修复后验收）==\n'
    if [ -n "${ENTRY_BASELINE_PATH:-}" ]; then
      printf '  1) 本次结果已写入基线：%s\n' "$ENTRY_BASELINE_PATH"
    else
      printf '  1) 本次没有写基线：如需前后对比，重跑一次并加 --baseline-save\n'
    fi
    if [ -n "${ENTRY_DIFF_PATH:-}" ]; then
      printf '  2) 本次已产出前后差异：%s（只看「退化」行）\n' "$ENTRY_DIFF_PATH"
    else
      printf '  2) 修复后再跑一次同一命令并加 --phase post --baseline-compare，差异写进 <run>/diff.txt\n'
    fi
    printf '  3) 重装/清盘场景：基线必须外置（--baseline-dir /mnt/USB/...），否则重装后基线就没了\n'
    printf '\n== 五、U 盘 / WinPE 场景下一步 ==\n'
    printf '  - %s\n' "$bmc_line"
    printf '  - 在一台 Windows（或 WinPE）上执行带外采集（命令可直接复制）：\n'
    printf '      powershell -ExecutionPolicy Bypass -File .\\windows\\Collect-Bmc.ps1 -BmcUrl https://<BMC-IP> -Out .\\out\n'
    printf '  - 采集完成后合并出正式报告：\n'
    printf '      powershell -ExecutionPolicy Bypass -File .\\windows\\Merge-Health.ps1 -OobDir .\\out -Out .\\report\n'
    printf '  - WinPE 里没有 bash/lspci/dmidecode：只跑带外（windows\\Invoke-WinPE.cmd -Address <BMC-IP> -Out .\\out），回正常 Windows 后再用 Merge-Health.ps1 合并\n'
    printf '  - 需要重装/清盘：把本 run 目录与基线目录一起拷到 U 盘；重装前用 verify-pre 确认快照完整\n'
    printf '  - 输出目录在 U 盘上时请保留 original 路径：路径含空格也可用，命令里记得加引号\n'
    printf '======================================================\n'
  } >"$out_file" 2>/dev/null || {
    log_warn "NEXT-STEPS 写入失败：$out_file（不影响结论，终端仍会提示）"
    return 1
  }

  printf '%s\n' "$out_file"
  return 0
}

# _entry_terminal_block <run_dir>：终端醒目块（总判定 / 证据路径 / 必看项 / NEXT-STEPS 位置）
_entry_terminal_block() {
  local run=${1-} phase_dir nfail nwarn nskip verdict
  phase_dir=$(_entry_run_phase_dir "$run")
  nfail=$(_entry_fail_count "$phase_dir/findings.tsv")
  nwarn=$(_entry_status_count "$phase_dir/findings.tsv" WARN)
  nskip=$(_entry_status_count "$phase_dir/findings.tsv" SKIP)
  if [ "$nfail" -gt 0 ]; then
    verdict='FAIL'
  elif [ "$nwarn" -gt 0 ]; then
    verdict='WARN'
  else
    verdict='PASS'
  fi

  printf '\n%s\n' "$(_entry_emph '================ 服务器健康巡检完成 ================')"
  printf '总判定：%s    FAIL %s / WARN %s / SKIP %s\n' "$(_entry_emph "$verdict")" "$nfail" "$nwarn" "$nskip"
  printf '证据目录：%s\n' "$phase_dir"
  printf '  结论：%s/summary.txt\n' "$phase_dir"
  printf '  报告：%s/report.html（浏览器打开）\n' "$phase_dir"
  printf '  交付包：%s/（server-health-*.tar.gz 内部全量 / server-health-summary-*.zip 对外）\n' "$run"
  if [ -n "${ENTRY_DIFF_PATH:-}" ]; then
    printf '  前后对比：%s\n' "$ENTRY_DIFF_PATH"
  fi
  printf 'NEXT-STEPS：%s/NEXT-STEPS.txt（证据路径 / FAIL 条目 / 怎么发给别人 / 前后对比 / U 盘与 WinPE）\n' "$phase_dir"
  printf '%s\n' "$(_entry_emph '==================================================')"
}

# ---------------------------------------------------------------- 基线

# _entry_baseline_save <out_abs> <phase_dir>：保存本次基线，并在 run 目录留一份副本
_entry_baseline_save() {
  local out_abs=${1-} phase_dir=${2-} bdir saved
  if ! bdir=$(baseline_dir_resolve "$out_abs" 2>/dev/null); then
    log_warn '没有可写的基线目录 → 本次跳过保存基线（可用 --baseline-dir 指到 U 盘或工作目录）'
    return 0
  fi
  if ! saved=$(baseline_save "$phase_dir/health.json" "$bdir" 2>/dev/null); then
    log_warn "保存基线失败（目录：$bdir）→ 本次跳过"
    return 0
  fi
  ENTRY_BASELINE_PATH=$saved
  if mkdir -p "$ENTRY_RUN/baseline" 2>/dev/null; then
    cp -f "$saved" "$ENTRY_RUN/baseline/$(basename "$saved")" 2>/dev/null || true
  fi
  log_info "基线已保存：$saved"
  return 0
}

# _entry_baseline_compare <out_abs> <phase_dir>：与同机最新基线对比，产出 <run>/diff.txt
_entry_baseline_compare() {
  local out_abs=${1-} phase_dir=${2-} bdir base mid
  if ! bdir=$(baseline_dir_resolve "$out_abs" 2>/dev/null); then
    log_warn '没有可写的基线目录 → 本次跳过前后对比'
    return 0
  fi
  mid=$(fact_get env machine_id 2>/dev/null) || mid=''
  if ! base=$(baseline_latest "$bdir" "${mid:-unknown}" 2>/dev/null); then
    log_warn "基线目录里还没有本机（${mid:-unknown}）的历史基线 → 本次跳过对比（先跑一次快检以保存基线）"
    return 0
  fi
  if baseline_diff "$base" "$phase_dir/health.json" >"$ENTRY_RUN/diff.txt" 2>/dev/null; then
    ENTRY_DIFF_PATH="$ENTRY_RUN/diff.txt"
    log_info "与上次基线对比完成：$ENTRY_RUN/diff.txt"
  else
    rm -f "$ENTRY_RUN/diff.txt"
    log_warn "基线对比失败（基线文件：$base）"
  fi
  return 0
}

# ---------------------------------------------------------------- 收尾（报告 → 基线 → NEXT-STEPS → 打包）

# _entry_finish <out_abs> <run_dir> <phase_dir> <save:0|1> <compare:0|1>
#   报告 → 基线 → NEXT-STEPS → 打包 → manifest → 终端块
#   raw 裁剪说明（summary-raw-trim.txt）由 report_summary 自己拼接，这里不再二次追加（否则会重复）。
#   返回 0 = 交付完整；2 = 报告层写失败（交付不完整，不能报"一切正常"）
_entry_finish() {
  local out_abs=${1-} run=${2-} phase_dir=${3-} want_save=${4:-0} want_compare=${5:-0}
  local report_rc=0

  report_summary "$phase_dir/summary.txt" || report_rc=1
  report_json "$phase_dir/health.json" || report_rc=1
  report_html "$phase_dir/report.html" || report_rc=1
  if [ "$report_rc" -ne 0 ]; then
    log_err '报告生成不完整（summary.txt / health.json / report.html 至少一个写失败）：本次交付不完整'
    return 2
  fi

  if [ "$want_compare" = 1 ]; then
    _entry_baseline_compare "$out_abs" "$phase_dir"
  fi
  if [ "$want_save" = 1 ]; then
    _entry_baseline_save "$out_abs" "$phase_dir"
  fi

  # 基线路径已在上一步确定，NEXT-STEPS 正文里直接带上，不需要二次重写
  write_next_steps "$run" >/dev/null || log_warn 'NEXT-STEPS.txt 未写出（终端仍会提示证据路径）'

  report_pack "$run" || log_warn '打包降级（报告与证据仍然可用，见 <run>/pack/ 目录）'
  report_manifest "$run" >/dev/null || log_warn 'manifest.sha256 生成失败（不影响结论，但无法校验完整性）'

  _entry_terminal_block "$run"
  return 0
}

# ---------------------------------------------------------------- WinPE（只跑带外）

# _entry_winpe_only <out_abs>：WinPE 里没有 bash/lspci/dmidecode，带内采集全部跳过，
#   只产出一份"NEXT-STEPS 包"告诉人怎么在 Windows 侧做带外采集（设计 §8.3，退出码 0 不算失败）
_entry_winpe_only() {
  local out_abs=${1-} run phase_dir
  run="$out_abs/server-health-winpe-$(date +%Y%m%d-%H%M%S)"
  phase_dir="$run/phase-pre"
  if ! mkdir -p "$phase_dir/facts" "$phase_dir/raw"; then
    log_err "无法创建输出目录：$phase_dir"
    return 2
  fi
  ENTRY_RUN=$run
  ENTRY_PHASE_DIR=$phase_dir
  export WORK="$phase_dir" FACTS_DIR="$phase_dir/facts" RAW_DIR="$phase_dir/raw"
  export SH_PHASE='pre' SH_MODE='live'

  fact_add env machine_id "winpe-$(date +%Y%m%d%H%M%S)" 'winpe:auto' 'WinPE 无带内采集' 2>/dev/null || true
  fact_add env id_quality 'placeholder' 'winpe:auto' 'WinPE 身份不可信' 2>/dev/null || true

  : >"$phase_dir/collectors.tsv"
  printf 'inband\tskip\t本机为 WinPE：没有 bash/lspci/dmidecode，带内采集全部跳过\n' >>"$phase_dir/collectors.tsv"
  : >"$phase_dir/findings.tsv"

  log_warn "本机判定为 WinPE：只做带外（${SH_WINPE_REASON:-未给出原因}），带内采集已全部跳过"
  _entry_finish "$out_abs" "$run" "$phase_dir" 0 0
  return 0
}

# ---------------------------------------------------------------- snapshot / full

cmd_snapshot() {
  local mode=fast phase=pre out_req='' profile_req='' machine_id=''
  local color=auto bsave='' bcompare=''

  while [ "$#" -gt 0 ]; do
    case "${1-}" in
      --out)
        if [ "$#" -lt 2 ]; then
          log_err '--out 需要一个目录参数（例：--out /mnt/USB/server-health-out）'
          return 2
        fi
        out_req=$2
        shift 2
        ;;
      --out=*)
        out_req=${1#--out=}
        shift
        ;;
      --fast)
        mode=fast
        shift
        ;;
      --full)
        mode=full
        shift
        ;;
      --profile)
        if [ "$#" -lt 2 ]; then
          log_err '--profile 需要一个 Profile 名（例：--profile h620-g50）'
          return 2
        fi
        profile_req=$2
        shift 2
        ;;
      --profile=*)
        profile_req=${1#--profile=}
        shift
        ;;
      --phase)
        if [ "$#" -lt 2 ]; then
          log_err '--phase 需要 pre|post'
          return 2
        fi
        phase=$2
        shift 2
        ;;
      --phase=*)
        phase=${1#--phase=}
        shift
        ;;
      --machine-id)
        if [ "$#" -lt 2 ]; then
          log_err '--machine-id 需要一个标识串'
          return 2
        fi
        machine_id=$2
        shift 2
        ;;
      --machine-id=*)
        machine_id=${1#--machine-id=}
        shift
        ;;
      --baseline-dir)
        if [ "$#" -lt 2 ]; then
          log_err '--baseline-dir 需要一个目录'
          return 2
        fi
        BASELINE_DIR=$2
        export BASELINE_DIR
        shift 2
        ;;
      --baseline-dir=*)
        BASELINE_DIR=${1#--baseline-dir=}
        export BASELINE_DIR
        shift
        ;;
      --baseline-save)
        bsave=1
        shift
        ;;
      --baseline-compare)
        bcompare=1
        shift
        ;;
      --no-color)
        color=no
        shift
        ;;
      --yes | -y)
        ENTRY_ASSUME_YES=1
        shift
        ;;
      -h | --help)
        usage
        return 0
        ;;
      *)
        log_err "未知参数：${1-}（用法见 health.sh help）"
        return 2
        ;;
    esac
  done

  case "$phase" in
    pre | post) ;;
    *)
      log_err "--phase 只接受 pre|post（收到 '$phase'）"
      return 2
      ;;
  esac

  ENTRY_COLOR=0
  if [ "$color" != 'no' ] && [ -t 1 ]; then
    ENTRY_COLOR=1
  fi

  # 1) 输出目录：不可写就中止，绝不静默退 /tmp 或 /var/lib（设计红线）
  local out_abs
  if ! out_abs=$(live_resolve_out "$out_req"); then
    log_err '输出目录不可用，已中止（本工具不会自动改写到 /tmp 或 /var/lib）'
    return 2
  fi
  ENTRY_OUT=$out_abs

  # 2) 运行环境识别（Live / WinPE）
  live_detect
  if live_winpe_oob_only; then
    _entry_winpe_only "$out_abs"
    return $?
  fi

  # 3) Profile：找不到就退 generic-linux（WARN，不崩）
  profile_req=${profile_req:-generic-linux}
  if ! profile_load "$profile_req" >/dev/null 2>&1; then
    log_warn "Profile '${profile_req}' 无法加载 → 回退 generic-linux（机型/固件期望值改按通用库处理）"
    profile_req='generic-linux'
  fi
  if profile_load "$profile_req" >/dev/null 2>&1; then
    log_info "Profile：${PROFILE_NAME:-$profile_req}（${PROFILE_FILE:-}）"
  else
    log_warn 'generic-linux 也加载失败（profiles/ 目录缺失？）→ 继续采集，Profile 类判定会记 SKIP'
  fi

  # 4) 先探测身份（run 目录名要用 machine_id），探测结果先落临时目录
  local stage="$out_abs/.sh-stage-$$"
  rm -rf "$stage"
  if ! mkdir -p "$stage/facts" "$stage/raw"; then
    log_err "无法创建临时采集目录：$stage（输出目录不可写？）"
    return 2
  fi
  export FACTS_DIR="$stage/facts"
  export RAW_DIR="$stage/raw"

  # 5) 采集前自检门禁（工具/空间/输出与 raw 可写/Profile）
  if ! live_verify_pre --profile "${PROFILE_NAME:-$profile_req}" --out "$out_abs" --raw "$RAW_DIR"; then
    log_err '采集前自检未通过：先按上面 FAIL 项补齐再采集（零事实的报告等于假绿）'
    rm -rf "$stage"
    return 2
  fi

  SH_STARTED_AT=$(ts_now)
  export SH_STARTED_AT
  local t0
  t0=$(date +%s)

  if ! detect_env; then
    log_err '环境探测失败：没有产出任何事实，已中止（不会输出"一切正常"的空报告）'
    rm -rf "$stage"
    return 2
  fi
  if [ -n "$machine_id" ]; then
    _entry_override_machine_id "$machine_id"
  fi

  # 6) 定 run 目录：全量取证复用同一 out 下"上一轮快检"的 run 目录（快检结果进 history/fast/）
  local mid
  mid=$(fact_get env machine_id 2>/dev/null) || mid=''
  mid=$(_entry_safe_name "${mid:-unknown}")

  local reuse=0
  if _entry_reuse_run "$out_abs" "$phase" "$mode" "$mid"; then
    reuse=1
  fi

  if [ "$reuse" -eq 1 ]; then
    ENTRY_PHASE_DIR="$ENTRY_RUN/phase-$phase"
    log_info "复用同一 run 目录做全量取证：$ENTRY_RUN（上一轮快检结果移入 history/fast/）"
    _entry_archive_phase "$ENTRY_RUN" "$ENTRY_PHASE_DIR" 'history/fast'
  else
    ENTRY_RUN="$out_abs/server-health-$mid-$(date +%Y%m%d-%H%M%S)"
    local base_run="$ENTRY_RUN" n=1
    while [ -e "$ENTRY_RUN" ]; do
      ENTRY_RUN="$base_run-$n"
      n=$((n + 1))
    done
    ENTRY_PHASE_DIR="$ENTRY_RUN/phase-$phase"
  fi

  if ! mkdir -p "$ENTRY_PHASE_DIR/facts" "$ENTRY_PHASE_DIR/raw"; then
    log_err "无法创建产物目录：$ENTRY_PHASE_DIR"
    rm -rf "$stage"
    return 2
  fi
  if ! cp -a "$stage/facts/." "$ENTRY_PHASE_DIR/facts/" 2>/dev/null \
    || ! cp -a "$stage/raw/." "$ENTRY_PHASE_DIR/raw/" 2>/dev/null; then
    log_err "把探测结果搬进产物目录失败：$stage → $ENTRY_PHASE_DIR"
    rm -rf "$stage"
    return 2
  fi
  rm -rf "$stage"

  export WORK="$ENTRY_PHASE_DIR"
  export FACTS_DIR="$ENTRY_PHASE_DIR/facts"
  export RAW_DIR="$ENTRY_PHASE_DIR/raw"
  export SH_PHASE="$phase"
  export SH_MODE="${SH_MODE:-inband}"
  export SH_DURATION_S=0

  _entry_run_meta_write "$ENTRY_RUN" "$mode" "$phase" "$mid"

  log_info "开始巡检：模式 $mode / 阶段 $phase / 产物 $ENTRY_PHASE_DIR"

  # 7) 采集 + 判定
  if ! run_round "$mode"; then
    log_err '采集调度失败（参数或环境问题）'
    return 2
  fi
  if ! rules_run "$SH_PKG_DIR/rules"; then
    log_err '规则引擎执行失败：本档没有可信结论（不会按"一切正常"处理）'
    return 2
  fi

  # 8) raw 裁剪（超 200MB 时）与脱敏兜底（都在报告之前，报告只读已脱敏结果）
  live_trim_raw "$RAW_DIR" --findings "$ENTRY_PHASE_DIR/findings.tsv" \
    || log_warn 'raw 裁剪未完全达标（关键证据不裁，详见 summary-raw-trim.txt）'
  if ! live_sanitize_dir "$ENTRY_PHASE_DIR"; then
    log_err "脱敏兜底失败：$ENTRY_PHASE_DIR 里仍有未脱敏文件，本次拒绝出包（交付物不得带明文凭据）"
    log_err "证据仍留在本机目录（未打包）：修好写权限/磁盘空间后，用菜单 9「重新生成报告包」重试。"
    return 2
  fi

  SH_DURATION_S=$(( $(date +%s) - t0 ))
  export SH_DURATION_S

  # 9) 基线策略：pre 默认保存（供修复后对比），post 默认先对比再保存
  local want_save=${bsave:-} want_compare=${bcompare:-}
  if [ -z "$want_save" ]; then
    case "$phase" in
      pre) want_save=1 ;;
      *) want_save=0 ;;
    esac
  fi
  if [ -z "$want_compare" ]; then
    case "$phase" in
      post) want_compare=1 ;;
      *) want_compare=0 ;;
    esac
  fi

  local finish_rc=0
  _entry_finish "$out_abs" "$ENTRY_RUN" "$ENTRY_PHASE_DIR" "$want_save" "$want_compare" || finish_rc=$?
  if [ "$finish_rc" -ne 0 ]; then
    return "$finish_rc"
  fi

  local nfail
  nfail=$(_entry_fail_count "$ENTRY_PHASE_DIR/findings.tsv")
  if [ "$nfail" -gt 0 ]; then
    return 1
  fi
  return 0
}

# cmd_full：全量取证（等价于 snapshot --full）
cmd_full() {
  cmd_snapshot --full "$@"
}

# _entry_run_meta_write <run> <mode> <phase> <machine_id>
#   记录"这一轮是什么档"，供 full 复用同一 run 目录时判断（也便于人工追溯）
_entry_run_meta_write() {
  local run=${1-} mode=${2-} phase=${3-} mid=${4-}
  {
    printf 'mode=%s\n' "$mode"
    printf 'phase=%s\n' "$phase"
    printf 'machine_id=%s\n' "$mid"
    printf 'version=%s\n' "$SH_VERSION"
    printf 'started=%s\n' "${SH_STARTED_AT:-}"
  } >"$run/.sh-run-meta" 2>/dev/null || log_warn "run 元信息写入失败：$run/.sh-run-meta"
  return 0
}

# _entry_reuse_run <out_abs> <phase> <mode> <machine_id>
#   0 = 复用（仅 full 复用"上一轮同阶段快检"的 run 目录）；命中时设 ENTRY_RUN
_entry_reuse_run() {
  local out_abs=${1-} phase=${2-} mode=${3-} mid=${4-} run=''
  if [ "$mode" != 'full' ]; then
    return 1
  fi
  run=$(find "$out_abs" -maxdepth 1 -mindepth 1 -type d -name 'server-health-*' 2>/dev/null | sort | tail -n 1)
  if [ -z "$run" ] || [ ! -r "$run/.sh-run-meta" ]; then
    return 1
  fi
  grep -qx 'mode=fast' "$run/.sh-run-meta" || return 1
  grep -qx "phase=$phase" "$run/.sh-run-meta" || return 1
  if [ -n "$mid" ]; then
    grep -qx "machine_id=$mid" "$run/.sh-run-meta" || return 1
  fi
  ENTRY_RUN=$run
  return 0
}

# _entry_archive_phase <run> <phase_dir> <子目录>：把上一轮正式产物移到 history/<档>/ 下留档
_entry_archive_phase() {
  local run=${1-} phase_dir=${2-} dest=${3-} f
  if ! mkdir -p "$run/$dest" 2>/dev/null; then
    log_warn "无法创建留档目录：$run/$dest（继续，旧结果会留在原位）"
    return 0
  fi
  for f in summary.txt health.json report.html NEXT-STEPS.txt findings.tsv collectors.tsv summary-raw-trim.txt; do
    if [ -e "$phase_dir/$f" ]; then
      mv -f "$phase_dir/$f" "$run/$dest/$f" 2>/dev/null || log_warn "留档失败：$phase_dir/$f"
    fi
  done
  for f in facts raw; do
    if [ -d "$phase_dir/$f" ]; then
      rm -rf "$run/$dest/$f"
      mv -f "$phase_dir/$f" "$run/$dest/$f" 2>/dev/null || log_warn "留档失败：$phase_dir/$f"
    fi
  done
  return 0
}

# _entry_override_machine_id <id>：把 env.tsv 的 machine_id 换成指定值（id_quality=manual）
_entry_override_machine_id() {
  local id=${1-} file="${FACTS_DIR:-}/env.tsv" ev tmp
  if [ -z "$id" ] || [ ! -r "$file" ]; then
    return 0
  fi
  ev=$(awk -F'\t' '$1 == "machine_id" { print $4; exit }' "$file")
  if [ -z "$ev" ]; then
    ev='cli:--machine-id'
  fi
  tmp="$file.tmp.$$"
  if ! awk -F'\t' -v id="$id" -v ev="$ev" 'BEGIN { OFS = "\t" }
      $1 == "machine_id" {
        if (done == 0) {
          print "machine_id", id, "manual", ev, "由 --machine-id 指定"
          done = 1
        }
        next
      }
      $1 == "id_quality" { next }
      { print }
      END {
        if (done == 0) {
          print "machine_id", id, "manual", ev, "由 --machine-id 指定"
        }
      }' "$file" >"$tmp" 2>/dev/null; then
    rm -f "$tmp"
    log_warn "覆盖 machine_id 失败：$file（继续用探测到的身份）"
    return 0
  fi
  printf 'id_quality\tmanual\tmanual\t%s\t由 --machine-id 指定\n' "$ev" >>"$tmp"
  if ! mv -f "$tmp" "$file" 2>/dev/null; then
    rm -f "$tmp"
    log_warn "覆盖 machine_id 失败：$file（继续用探测到的身份）"
    return 0
  fi
  log_info "machine_id 已按 --machine-id 覆盖为 $id（id_quality=manual）"
  return 0
}

# ---------------------------------------------------------------- verify-pre

# _entry_verify_snapshot <目录>：T0 门禁。0 = 完整；1 = 不完整（列出缺失项）
_entry_verify_snapshot() {
  local dir=${1-} run_dir='' phase_dir='' missing='' f
  if [ -z "$dir" ]; then
    log_err 'verify-pre --snapshot-dir 需要一个目录'
    return 2
  fi
  if [ ! -d "$dir" ]; then
    log_err "目录不存在：$dir"
    return 1
  fi

  if [ -d "$dir/phase-post" ]; then
    run_dir=$dir
    phase_dir="$dir/phase-post"
  elif [ -d "$dir/phase-pre" ]; then
    run_dir=$dir
    phase_dir="$dir/phase-pre"
  else
    run_dir=$(dirname "$dir")
    phase_dir=$dir
  fi

  for f in summary.txt health.json report.html NEXT-STEPS.txt findings.tsv; do
    if [ ! -s "$phase_dir/$f" ]; then
      missing="$missing $f"
    fi
  done
  if [ ! -d "$phase_dir/facts" ] || [ -z "$(ls -A "$phase_dir/facts" 2>/dev/null)" ]; then
    missing="$missing facts/"
  fi
  if [ ! -d "$phase_dir/raw" ] || [ -z "$(ls -A "$phase_dir/raw" 2>/dev/null)" ]; then
    missing="$missing raw/"
  fi
  if [ ! -s "$run_dir/manifest.sha256" ]; then
    missing="$missing manifest.sha256"
  fi

  printf '== 快照完整性检查（verify-pre --snapshot-dir）==\n'
  printf '快照目录：%s\n' "$dir"
  printf '正式产物：%s\n' "$phase_dir"
  if [ -n "$missing" ]; then
    printf '结论：不完整（重装/清盘前必须补齐）\n'
    for f in $missing; do
      printf '  - 缺少 %s\n' "$f"
    done
    printf '处理：重跑一次快检（health.sh snapshot --fast --out <目录>）补齐后再重装。\n'
    return 1
  fi
  printf '结论：完整（summary / health.json / report.html / NEXT-STEPS / facts / raw / manifest 齐全）\n'
  printf '可以进入重装/清盘；如需前后对比，请把本 run 目录与 _baseline/ 一起拷到 U 盘。\n'
  return 0
}

cmd_verify_pre() {
  local snap=''
  local -a passthru=()
  while [ "$#" -gt 0 ]; do
    case "${1-}" in
      --snapshot-dir)
        if [ "$#" -lt 2 ]; then
          log_err 'verify-pre --snapshot-dir 需要一个目录'
          return 2
        fi
        snap=$2
        shift 2
        ;;
      --snapshot-dir=*)
        snap=${1#--snapshot-dir=}
        shift
        ;;
      -h | --help)
        printf '用法：health.sh verify-pre [--snapshot-dir DIR] [--profile X] [--out D] [--raw D] [--min-free-mb N]\n'
        return 0
        ;;
      *)
        passthru+=("${1-}")
        shift
        ;;
    esac
  done

  if [ -n "$snap" ]; then
    _entry_verify_snapshot "$snap"
    return $?
  fi
  live_verify_pre ${passthru[@]+"${passthru[@]}"}
  return $?
}

# ---------------------------------------------------------------- 基线子命令

# _entry_baseline_list <基线目录>：列出每台机器的最新基线与份数
_entry_baseline_list() {
  local bdir=${1-} mid latest cnt n=0
  printf '== 基线清单 ==\n基线目录：%s\n' "$bdir"
  if [ ! -d "$bdir" ]; then
    printf '（目录不存在：还没有保存过基线）\n'
    return 0
  fi
  while IFS= read -r mid; do
    if [ -z "$mid" ]; then
      continue
    fi
    latest=$(find "$bdir/$mid" -maxdepth 1 -type f -name '*.json' 2>/dev/null | sort | tail -n 1)
    if [ -z "$latest" ]; then
      printf '  机器 %s：无基线文件\n' "$mid"
      continue
    fi
    cnt=$(find "$bdir/$mid" -maxdepth 1 -type f -name '*.json' 2>/dev/null | wc -l | tr -d ' ')
    n=$((n + 1))
    printf '  机器 %s：%s 份，最新 %s\n' "$mid" "${cnt:-0}" "$(basename "$latest")"
  done < <(find "$bdir" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort)
  if [ "$n" -eq 0 ]; then
    printf '  （还没有任何机器的基线：跑一次快检会按 pre 阶段自动保存）\n'
  fi
  printf '用法：health.sh snapshot --phase post --baseline-dir %s    # 修复后验收并与最新基线对比\n' "$bdir"
  return 0
}

cmd_baseline() {
  local action='list' base='' target='' from='' out_req='' mid=''
  if [ "$#" -gt 0 ]; then
    case "${1-}" in
      -*) ;;
      *)
        action=$1
        shift
        ;;
    esac
  fi
  while [ "$#" -gt 0 ]; do
    case "${1-}" in
      --baseline-dir)
        if [ "$#" -lt 2 ]; then
          log_err '--baseline-dir 需要一个目录'
          return 2
        fi
        BASELINE_DIR=$2
        export BASELINE_DIR
        shift 2
        ;;
      --baseline-dir=*)
        BASELINE_DIR=${1#--baseline-dir=}
        export BASELINE_DIR
        shift
        ;;
      --out)
        if [ "$#" -lt 2 ]; then
          log_err '--out 需要一个目录参数'
          return 2
        fi
        out_req=$2
        shift 2
        ;;
      --base)
        if [ "$#" -lt 2 ]; then
          log_err '--base 需要一个基线 JSON 路径'
          return 2
        fi
        base=$2
        shift 2
        ;;
      --target)
        if [ "$#" -lt 2 ]; then
          log_err '--target 需要一个 health.json 路径'
          return 2
        fi
        target=$2
        shift 2
        ;;
      --from)
        if [ "$#" -lt 2 ]; then
          log_err '--from 需要一个 health.json 路径'
          return 2
        fi
        from=$2
        shift 2
        ;;
      --machine-id)
        if [ "$#" -lt 2 ]; then
          log_err '--machine-id 需要一个标识串'
          return 2
        fi
        mid=$2
        shift 2
        ;;
      -h | --help)
        printf '用法：health.sh baseline <list|dir|save|compare> [--baseline-dir D] [--out D]\n'
        printf '      save    --from <health.json>\n      compare --base <基线.json> --target <本次 health.json>\n'
        return 0
        ;;
      *)
        log_err "未知参数：${1-}（用法见 health.sh baseline --help）"
        return 2
        ;;
    esac
  done

  local out_abs
  out_abs=$(_live_abs "${out_req:-${SH_OUT:-$DEFAULT_OUT}}" 2>/dev/null) || out_abs=${out_req:-$DEFAULT_OUT}

  case "$action" in
    list)
      local bdir
      if ! bdir=$(baseline_dir_resolve "$out_abs" 2>/dev/null); then
        log_warn '找不到可写的基线目录：请用 --baseline-dir 指定（默认 <out>/_baseline）'
        return 0
      fi
      _entry_baseline_list "$bdir"
      return 0
      ;;
    dir | path)
      local bdir2
      if ! bdir2=$(baseline_dir_resolve "$out_abs"); then
        return 2
      fi
      printf '%s\n' "$bdir2"
      return 0
      ;;
    save)
      if [ -z "$from" ]; then
        log_err 'baseline save 需要 --from <health.json>'
        return 2
      fi
      local bdir3 saved
      if ! bdir3=$(baseline_dir_resolve "$out_abs" 2>/dev/null); then
        log_err '找不到可写的基线目录（用 --baseline-dir 指定）'
        return 2
      fi
      if ! saved=$(baseline_save "$from" "$bdir3"); then
        return 2
      fi
      printf '%s\n' "$saved"
      return 0
      ;;
    compare)
      if [ -z "$base" ] || [ -z "$target" ]; then
        log_err 'baseline compare 需要 --base <基线.json> 与 --target <本次 health.json>'
        return 2
      fi
      if ! baseline_diff "$base" "$target"; then
        return 2
      fi
      return 0
      ;;
    *)
      log_err "未知动作：$action（支持 list | dir | save | compare；--machine-id=${mid:-未用}）"
      return 2
      ;;
  esac
}

# ---------------------------------------------------------------- 菜单

# _entry_menu_header：菜单抬头（机型/SN 直接读 DMI，不跑采集）
_entry_menu_header() {
  local model serial out_abs
  model=$(read_sys /sys/class/dmi/id/product_name 2>/dev/null) || model=''
  serial=$(read_sys /sys/class/dmi/id/product_serial 2>/dev/null) || serial=''
  out_abs=$(_live_abs "${SH_OUT:-$DEFAULT_OUT}" 2>/dev/null) || out_abs=$DEFAULT_OUT
  printf '%s  v%s          机型：%s   SN：%s\n' \
    "$(_entry_emph '服务器健康巡检')" "$SH_VERSION" "${model:-未知}" "${serial:-未知}"
  printf '%s\n' '──────────────────────────────────────────────────────────────'
  printf '输出目录：%s\n\n' "$out_abs"
}

# _entry_show_last：菜单 5「查看上次结论」
_entry_show_last() {
  local out_abs run phase_dir
  out_abs=$(_live_abs "${SH_OUT:-$DEFAULT_OUT}" 2>/dev/null) || out_abs=$DEFAULT_OUT
  run=$(find "$out_abs" -maxdepth 1 -mindepth 1 -type d -name 'server-health-*' 2>/dev/null | sort | tail -n 1)
  if [ -z "$run" ]; then
    log_warn "还没有巡检结果：$out_abs（先做一次 2) 只做快速体检）"
    return 0
  fi
  phase_dir=$(_entry_run_phase_dir "$run")
  if [ ! -r "$phase_dir/summary.txt" ]; then
    log_warn "上次的 run 目录里没有 summary.txt：$phase_dir"
    return 0
  fi
  printf '== 上次结论（%s）==\n' "$phase_dir"
  cat "$phase_dir/summary.txt"
  return 0
}

# _entry_print_bmc_cmd：菜单 6「生成 Windows 侧 BMC 采集指令」
_entry_print_bmc_cmd() {
  cat <<'EOF'
================ 带外补采（Windows / WinPE 侧）================
 1) 带外采集（BMC 地址与只读账号只在交互里输入，不落盘不打印）：
    powershell -ExecutionPolicy Bypass -File .\windows\Collect-Bmc.ps1 -BmcUrl https://<BMC-IP> -Out .\out
 2) 合并出正式报告（不重新判定，只拼接与渲染）：
    powershell -ExecutionPolicy Bypass -File .\windows\Merge-Health.ps1 -OobDir .\out -Out .\report
 3) WinPE 里没有 PowerShell 时：优先用 ipmitool.exe 走 IPMI；两者都没有则手工在 BMC Web 导出 SEL 并截图
需要的信息：BMC 管理口 IP、一个只读账号（账号密码不要写进命令历史）
==============================================================
EOF
}

# _entry_diagnose_hint：菜单 7「按故障域深采」（diagnose 子命令属后续任务）
_entry_diagnose_hint() {
  printf '按故障域深采（nic / storage / ras / gpu / software / bmc）：本版本尚未提供 diagnose 子命令。\n'
  printf '现在的等价做法：选 3) 只做全量取证，再在 summary.txt 第二段按编号定位（NET- / STO- / RAS- / APP-）。\n'
  return 0
}

# _entry_regen：菜单 9「重新生成报告包（不重新采集）」
_entry_regen() {
  local out_abs run phase
  out_abs=$(_live_abs "${SH_OUT:-$DEFAULT_OUT}" 2>/dev/null) || out_abs=$DEFAULT_OUT
  run=$(find "$out_abs" -maxdepth 1 -mindepth 1 -type d -name 'server-health-*' 2>/dev/null | sort | tail -n 1)
  if [ -z "$run" ]; then
    log_warn "没有可重新生成报告的 run 目录：$out_abs"
    return 0
  fi
  # 重打包只读该 run 的产物：WORK/FACTS_DIR 指回它自己的 phase 目录，
  # 否则报告层在 $PWD 里找不到 findings.tsv 会拒绝出包（判定结果缺失时不出包是有意设计）
  phase="$run/phase-post"
  [ -d "$phase" ] || phase="$run/phase-pre"
  [ -d "$phase" ] || phase=$run
  export WORK="$phase" FACTS_DIR="$phase/facts"
  if ! report_pack "$run"; then
    log_err "报告包未能重新生成：该 run 的判定结果缺失或打包失败（原因见上），未产出交付包：$run"
    log_err "处置：确认 $phase/findings.tsv 存在且有判定行；必要时回现场重跑采集。"
    return 2
  fi
  report_manifest "$run" >/dev/null || log_warn 'manifest.sha256 生成失败'
  log_info "报告包已重新生成：$run"
  return 0
}

cmd_menu() {
  if [ ! -t 0 ]; then
    log_warn '标准输入不是终端（非交互）→ 菜单自动退化为默认快检；其它动作请用子命令（health.sh help）'
    cmd_snapshot --fast "$@"
    return $?
  fi

  ENTRY_COLOR=0
  if [ -t 1 ]; then
    ENTRY_COLOR=1
  fi

  _entry_menu_header
  cat <<'EOF'
 1) 一键巡检（快检先出结论 → 自动继续全量取证）
 2) 只做快速体检（T0，目标 ≤90 秒）
 3) 只做全量取证（T1，逐盘 SMART / 全量 lspci -vv / 全部传感器）
 4) 修复后验收（T2 + 与上次基线对比）
 5) 查看上次结论
 6) 生成 Windows 侧 BMC 采集指令（带外补采提醒）
 7) 按故障域深采（nic / storage / ras / gpu / software / bmc）
 8) 查看基线（列出已保存的基线与份数）
 9) 重新生成报告包（不重新采集）
 0) 退出

EOF
  printf '请选择 [0-9]：'
  local ans=''
  if ! IFS= read -r ans; then
    printf '\n'
    log_warn '未读到输入 → 按退出处理'
    return 0
  fi

  case "$ans" in
    1)
      cmd_snapshot --fast "$@" || true
      cmd_snapshot --full "$@"
      ;;
    2)
      cmd_snapshot --fast "$@"
      ;;
    3)
      cmd_snapshot --full "$@"
      ;;
    4)
      cmd_snapshot --phase post --baseline-compare "$@"
      ;;
    5)
      _entry_show_last
      ;;
    6)
      _entry_print_bmc_cmd
      ;;
    7)
      _entry_diagnose_hint
      ;;
    8)
      cmd_baseline list "$@"
      ;;
    9)
      _entry_regen
      ;;
    0 | '')
      printf '已退出。\n'
      return 0
      ;;
    *)
      log_err "无效选择：$ans（请输入 0-9）"
      return 2
      ;;
  esac
}

# ---------------------------------------------------------------- 入口分发

main() {
  local cmd=${1-}

  trap _entry_cleanup_tmp EXIT

  if [ -z "$cmd" ]; then
    cmd_menu
    _entry_normalize_rc $?
    return $?
  fi

  case "$cmd" in
    -h | --help | help)
      usage
      return 0
      ;;
    -V | --version | version)
      printf 'server-health %s\n' "$SH_VERSION"
      return 0
      ;;
    -*)
      # 以选项开头（health.sh --fast --out x）→ 按 snapshot 处理
      cmd_snapshot "$@"
      _entry_normalize_rc $?
      return $?
      ;;
  esac

  shift
  local fn="cmd_${cmd//-/_}"
  if declare -F "$fn" >/dev/null 2>&1; then
    "$fn" "$@"
    _entry_normalize_rc $?
    return $?
  fi

  log_err "未知子命令: $cmd"
  usage >&2
  return 2
}

# 直接执行时才跑 main；被 source 时只暴露函数（便于 tests 直接调 main 验证退出码归一化）
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
  exit $?
fi
