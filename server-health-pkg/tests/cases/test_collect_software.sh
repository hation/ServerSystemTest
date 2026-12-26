#!/usr/bin/env bash
# 软件/服务采集 + 带内 IPMI 采集用例（计划 Task 6）
#
# 覆盖：
#   1) apt 分支（Ubuntu）：两个 failed unit、journal 错误按消息体去重、包审计无异常
#   2) rpm 分支（Kylin V10）：rpm -Va 干净 → 0；有异常行 → 逐行计数
#   3) 缺工具 / 命令返回非零 ≠ 假 0：**不写** count，日志与 raw 都要说清原因
#   4) 时间同步：timedatectl → synced/unsynced；两个来源都没有 → unknown（不猜）
#   5) 带内 IPMI：无 /dev/ipmi0 → available=no 且**不写任何**传感器 key；
#      有 /dev/ipmi0 但缺 ipmitool → 同样 available=no（不是 FAIL、不是假 0）
#   6) BMC 请求硬上限：每资源只取一次（正常 4 次）、探活失败重试 1 次即停、
#      上限压到 2 时后续请求被拦下（用假 ipmitool 计数）
. "$SH_PKG_DIR/lib/collect-software.sh"
. "$SH_PKG_DIR/lib/collect-bmc.sh"

_SW_ORIG_PATH=${_SW_ORIG_PATH:-$PATH}

# _sw_isolated_path <tag> → 只含最小 coreutils 的目录（验证"命令缺失不中断、不写假 0"）
#   必须用 source 时刻的原始 PATH 找命令：用例会改写 PATH，后一个 testcase 起步时已被收窄。
_sw_isolated_path() {
  local tag=${1-}
  local dir="$SH_TMP/iso-sw-$tag"
  local c p
  (PATH="$_SW_ORIG_PATH"; rm -rf "$dir")
  (PATH="$_SW_ORIG_PATH"; mkdir -p "$dir")
  for c in timeout setsid bash sh sleep cat mkdir rm rmdir tr date awk grep sed mktemp ls sort head tail tee ln cp chmod dirname basename env; do
    p=$( (PATH="$_SW_ORIG_PATH"; command -v "$c") 2>/dev/null ) || continue
    (PATH="$_SW_ORIG_PATH"; ln -sf "$p" "$dir/$c")
  done
  printf '%s' "$dir"
}

# _sw_fake_cmd <dir> <name> <body> [fallback]：生成假命令，body 先跑，其余参数透传给 fallback
#   用来构造夹具表达不了的场景（rpm 有异常行、systemctl 报错、timedatectl 两种结论）。
_sw_fake_cmd() {
  local dir=${1-} name=${2-} body=${3-} fallback=${4-}
  (PATH="$_SW_ORIG_PATH"; rm -rf "$dir"; mkdir -p "$dir")
  {
    printf '#!/usr/bin/env bash\n'
    printf '%s\n' "$body"
    if [ -n "$fallback" ]; then
      printf 'exec "%s" "$@"\n' "$fallback"
    fi
  } >"$dir/$name"
  (PATH="$_SW_ORIG_PATH"; chmod +x "$dir/$name")
  printf '%s' "$dir"
}

# _sw_assert_in <actual> <allowed(|分隔)> <msg>：值必须属于固定枚举
_sw_assert_in() {
  local actual=${1-} allowed=${2-} msg=${3-}
  case "|$allowed|" in
    *"|$actual|"*) return 0 ;;
  esac
  _assert_fail "$msg" "期望属于: [$allowed]" "实际: [$actual]"
}

# _sw_fact_evidence <domain> <key> → 该 fact 的 evidence 列
_sw_fact_evidence() {
  awk -F'\t' -v k="${2-}" '$1 == k { print $4; exit }' "${FACTS_DIR:-}/${1-}.tsv" 2>/dev/null
}

# _sw_exists <path> → yes/no（raw 侧说明文件是否存在）
_sw_exists() {
  if [ -e "${1-}" ]; then
    printf 'yes'
  else
    printf 'no'
  fi
}

testcase_sw_apt_failed() {
  local RAW_DIR="$SH_TMP/raw-sw-apt"
  local PATH="$FIXTURES/sw-apt-failed/bin:$PATH"
  collect_software

  assert_eq '2' "$(fact_get sw 'sw.failed_units.count')" "两个失败服务"
  assert_eq 'apt' "$(fact_get sw 'sw.pkg.mgr')" "apt 分支"
  assert_eq '0' "$(fact_get sw 'sw.pkg.audit.count')" "包审计无异常"

  assert_eq 'nginx.service,postfix.service' "$(fact_get sw 'sw.failed_units.names')" \
    "失败 unit 名逐条保留（不得只留第一个）"
  assert_contains "$(_sw_fact_evidence sw 'sw.failed_units.count')" 'raw/sw-' \
    "证据指向本轮的 raw 摘要"
  assert_contains "$(_sw_fact_evidence sw 'sw.pkg.audit.count')" 'raw/' \
    "包审计证据落在 raw"
  _sw_assert_in "$(fact_get sw 'sw.timesync')" 'synced|unsynced|unknown' "时间同步只允许三态"
}

testcase_sw_rpm_branch() {
  local RAW_DIR="$SH_TMP/raw-sw-rpm"
  rm -f "$CASE_DIR/dnf-called"
  # 真机上 Kylin 没有 dpkg，但测试机（Ubuntu/WSL）自带 dpkg 会抢戏：
  # 用隔离 PATH 只暴露夹具里的 rpm/dnf，模拟 Kylin V10 的真实环境。
  local iso
  iso=$(_sw_isolated_path rpm)
  local PATH="$FIXTURES/sw-rpm-clean/bin:$iso"
  collect_software

  assert_eq 'rpm' "$(fact_get sw 'sw.pkg.mgr')" "rpm 分支"
  assert_eq '0' "$(fact_get sw 'sw.pkg.audit.count')" "rpm -Va 干净 → 0"
  assert_eq '0' "$(fact_get sw 'sw.failed_units.count')" "0 loaded units listed → 0（rc=0 的 0 是事实）"
  assert_eq '0' "$(fact_get sw 'sw.journal_err.count')" "本启动无 err 日志 → 0"
  assert_eq 'no' "$(_sw_exists "$CASE_DIR/dnf-called")" "不得调用 dnf（可联网、会改元数据缓存）"
}

testcase_sw_journal_dedup() {
  local RAW_DIR="$SH_TMP/raw-sw-journal"
  local PATH="$FIXTURES/sw-apt-failed/bin:$PATH"
  collect_software

  # 夹具原始 4 行：AER 重复 3 次 + nvme 1 次 → 去重后 2 条
  assert_eq '2' "$(fact_get sw 'sw.journal_err.count')" "同一错误重复只算一条"
  assert_contains "$(fact_get sw 'sw.journal_err.top')" 'AER: Corrected error received' \
    "top 取出现次数最多的一条"
  assert_contains "$(_sw_fact_evidence sw 'sw.journal_err.top')" 'raw/sw-journalctl-err.txt:' \
    "top 的证据指向 journalctl 原始输出的真实行"
  assert_eq '2' "$(fact_count sw 'sw.journal_err.*')" "journal 只写 count/top 两个 key"
}

testcase_sw_rpm_audit_count() {
  local RAW_DIR="$SH_TMP/raw-sw-rpm-bad"
  local iso
  iso=$(_sw_isolated_path rpmbad)
  local bin
  bin=$(_sw_fake_cmd "$SH_TMP/bin-sw-rpm-bad" rpm \
    'if [ "$1" = -Va ]; then
  printf "..5....T.  c /etc/ssh/sshd_config\n.M.......    /usr/bin/passwd\nmissing     /usr/lib64/libfoo.so.1\n"
  exit 0
fi' "$FIXTURES/sw-rpm-clean/bin/rpm")
  local PATH="$bin:$FIXTURES/sw-rpm-clean/bin:$iso"
  collect_software

  assert_eq 'rpm' "$(fact_get sw 'sw.pkg.mgr')" "rpm 分支"
  assert_eq '3' "$(fact_get sw 'sw.pkg.audit.count')" "rpm -Va 三行异常 → 3"
  assert_contains "$(_sw_fact_evidence sw 'sw.pkg.audit.count')" 'raw/sw-rpm-audit.txt:' \
    "非零计数证据指向 rpm -Va 原始输出的真实行"
}

testcase_sw_missing_tools_skip_with_reason() {
  local RAW_DIR="$SH_TMP/raw-sw-nocmd"
  local PATH
  PATH=$(_sw_isolated_path nocmd)
  local out rc
  out=$(collect_software 2>&1)
  rc=$?

  assert_eq 0 "$rc" "缺 systemctl/journalctl/dpkg/rpm 时不中断"
  fact_get sw 'sw.failed_units.count' >/dev/null
  assert_eq 1 "$?" "缺 systemctl → 不写 count（假 0 会把没查过说成没故障）"
  fact_get sw 'sw.journal_err.count' >/dev/null
  assert_eq 1 "$?" "缺 journalctl → 不写 count"
  fact_get sw 'sw.pkg.audit.count' >/dev/null
  assert_eq 1 "$?" "两个包管理器都不在 → 不写审计计数"
  assert_eq 'unknown' "$(fact_get sw 'sw.pkg.mgr')" "包管理器只能写 apt|rpm|unknown"
  assert_eq 'unknown' "$(fact_get sw 'sw.timesync')" "无 timedatectl/chronyc → unknown（不猜 synced）"
  assert_contains "$out" 'systemctl' "日志点名缺的工具"
  assert_contains "$out" 'journalctl' "日志点名缺的工具"
  assert_eq 'yes' "$(_sw_exists "$RAW_DIR/sw-failed-units-skip.txt")" "raw 侧留存跳过原因"
  assert_eq 'yes' "$(_sw_exists "$RAW_DIR/sw-timesync-unknown.txt")" "raw 侧留存 unknown 原因"
}

testcase_sw_command_failure_is_skip_not_zero() {
  local RAW_DIR="$SH_TMP/raw-sw-fail"
  local iso
  iso=$(_sw_isolated_path fail)
  local bin
  bin=$(_sw_fake_cmd "$SH_TMP/bin-sw-systemctl-fail" systemctl \
    'printf "System has not been booted with systemd as init system (PID 1). Can not operate.\n" >&2
exit 1')
  local PATH="$bin:$FIXTURES/sw-apt-failed/bin:$iso"
  local out
  out=$(collect_software 2>&1)

  fact_get sw 'sw.failed_units.count' >/dev/null
  assert_eq 1 "$?" "systemctl 返回非零 → 不写 count（不写假 0）"
  assert_contains "$out" 'systemctl' "日志说明 systemctl 没查成"
  assert_eq 'yes' "$(_sw_exists "$RAW_DIR/sw-failed-units-skip.txt")" "raw 侧留存跳过原因"
  assert_eq '0' "$(fact_get sw 'sw.pkg.audit.count')" "dpkg 正常时其它项照常采"
  assert_eq 'apt' "$(fact_get sw 'sw.pkg.mgr')" "包管理器判定不受 systemctl 失败影响"
}

testcase_sw_timesync() {
  local RAW_DIR="$SH_TMP/raw-sw-timesync"
  local iso
  iso=$(_sw_isolated_path timesync)

  local bin
  bin=$(_sw_fake_cmd "$SH_TMP/bin-sw-timesync-on" timedatectl 'printf "yes\n"')
  local PATH="$bin:$iso"
  collect_software
  assert_eq 'synced' "$(fact_get sw 'sw.timesync')" "NTPSynchronized=yes → synced"

  bin=$(_sw_fake_cmd "$SH_TMP/bin-sw-timesync-off" timedatectl 'printf "no\n"')
  PATH="$bin:$iso"
  collect_software
  assert_eq 'unsynced' "$(fact_get sw 'sw.timesync')" "NTPSynchronized=no → unsynced"

  # timedatectl 不支持 show -p（老 systemd）→ 退 chronyc tracking 的 Leap status
  bin=$(_sw_fake_cmd "$SH_TMP/bin-sw-timesync-old" timedatectl \
    'printf "Unknown operation show\n" >&2
exit 1')
  local bin2
  bin2=$(_sw_fake_cmd "$SH_TMP/bin-sw-chronyc" chronyc \
    'printf "Reference ID    : 0A000001 (ntp.example)\nStratum         : 3\nLeap status     : Normal\n"')
  PATH="$bin:$bin2:$iso"
  collect_software
  assert_eq 'synced' "$(fact_get sw 'sw.timesync')" "timedatectl 不支持 show -p → 退 chronyc"
}

testcase_bmc_absent_is_skip_not_fail() {
  local RAW_DIR="$SH_TMP/raw-bmc-absent"
  local SH_ROOT="$FIXTURES/sw-apt-failed/root" # 无 /dev/ipmi0
  collect_bmc

  assert_eq 'no' "$(fact_get bmc 'bmc.available')" "无带内 IPMI"
  assert_eq '0' "$(fact_count bmc 'bmc.sensor.*')" "不写任何传感器 key"
  assert_eq '0' "$(fact_count bmc 'bmc.sel.*')" "不造 SEL 的假 0"
  assert_eq '0' "$(fact_count bmc 'bmc.psu.*')" "不造 PSU 的假 0"
  assert_contains "$(_sw_fact_evidence bmc 'bmc.available')" 'raw/bmc-ipmi-absent.txt:1' \
    "证据说明 /dev/ipmi0 不存在"
}

testcase_bmc_present_resources() {
  local RAW_DIR="$SH_TMP/raw-bmc"
  local SH_ROOT="$FIXTURES/bmc-present/root"
  local log="$SH_TMP/bmc-calls.txt"
  : >"$log"
  export BMC_CALL_LOG="$log"
  local PATH="$FIXTURES/bmc-present/bin:$PATH"
  collect_bmc

  assert_eq 'yes' "$(fact_get bmc 'bmc.available')" "有 /dev/ipmi0 且 ipmitool 可用"
  assert_eq '1' "$(fact_get bmc 'bmc.sel.critical.count')" "SEL 里只有一条带 Critical"
  assert_eq 'ok' "$(fact_get bmc 'bmc.sensor.CPU0_Temp.status')" "传感器名归一成合法 key"
  assert_eq 'ok' "$(fact_get bmc 'bmc.sensor.FAN1.status')" "正常风扇"
  assert_eq 'cr' "$(fact_get bmc 'bmc.sensor.FAN2.status')" "临界风扇（BMC-002 判据）"
  fact_get bmc 'bmc.sensor.DIMM_A1_Temp.status' >/dev/null
  assert_eq 1 "$?" "状态 na（未安装/不可读）不写，避免误判成传感器异常"
  fact_get bmc 'bmc.sensor.PS1_Status.status' >/dev/null
  assert_eq 1 "$?" "离散传感器的 0x0100 不是 ok/cr 状态码，不写、不猜"
  assert_eq '2' "$(fact_get bmc 'bmc.psu.count')" "两个 PSU"
  assert_eq 'ok' "$(fact_get bmc 'bmc.psu.redundancy')" "两个 PSU 都 ok → 冗余 ok"
  assert_eq '4' "$(wc -l <"$log" | tr -d ' ')" "每个资源只取一次（mc info/sel/sensor/psu 共 4 次请求）"
  assert_contains "$(cat "$log")" 'sdr type Power Supply' "PSU 走 sdr type，未额外重复取 sensor list"
}

testcase_bmc_psu_degraded() {
  local RAW_DIR="$SH_TMP/raw-bmc-degraded"
  local SH_ROOT="$FIXTURES/bmc-present/root"
  local log="$SH_TMP/bmc-calls-degraded.txt"
  : >"$log"
  export BMC_CALL_LOG="$log"
  local bin
  bin=$(_sw_fake_cmd "$SH_TMP/bin-bmc-psu-degraded" ipmitool \
    'if [ "$*" = "sdr type Power Supply" ]; then
  printf "PS1 Status       | 01h | ok  | 10.1 | Presence detected\nPS2 Status       | 02h | cr  | 10.2 | Power Supply AC lost\n"
  exit 0
fi' "$FIXTURES/bmc-present/bin/ipmitool")
  local PATH="$bin:$PATH"
  collect_bmc

  assert_eq '2' "$(fact_get bmc 'bmc.psu.count')" "两个 PSU 仍都采到"
  assert_eq 'degraded' "$(fact_get bmc 'bmc.psu.redundancy')" "任一 PSU 非 ok → degraded"
  assert_contains "$(_sw_fact_evidence bmc 'bmc.psu.redundancy')" 'raw/bmc-sdr-psu.txt:2' \
    "降级证据指向出问题的 PSU 原始行"
}

# 只有 1 个 PSU：不存在"冗余"可比 → 不写 bmc.psu.redundancy（BMC-003 缺 key 退 SKIP）
testcase_bmc_single_psu_not_redundant_ok() {
  local RAW_DIR="$SH_TMP/raw-bmc-single-psu"
  local SH_ROOT="$FIXTURES/bmc-present/root"
  local log="$SH_TMP/bmc-calls-single.txt"
  : >"$log"
  export BMC_CALL_LOG="$log"
  local bin
  bin=$(_sw_fake_cmd "$SH_TMP/bin-bmc-single-psu" ipmitool \
    'if [ "$*" = "sdr type Power Supply" ]; then
  printf "PS1 Status       | 01h | ok  | 10.1 | Presence detected\n"
  exit 0
fi' "$FIXTURES/bmc-present/bin/ipmitool")
  local PATH="$bin:$PATH"
  collect_bmc

  assert_eq '1' "$(fact_get bmc 'bmc.psu.count')" "PSU 计数照写（1 个）"
  fact_get bmc 'bmc.psu.redundancy' >/dev/null
  assert_eq 1 "$?" "单 PSU 不得写 bmc.psu.redundancy（写 ok 等于判冗余正常）"
  assert_eq 'yes' "$(_sw_exists "$RAW_DIR/bmc-psu-single.txt")" "raw 侧留存单 PSU 原因"
  assert_contains "$(cat "$RAW_DIR/bmc-psu-single.txt" 2>/dev/null)" '仅 1 个 PSU' \
    "原因写明只有一个 PSU，无可比冗余"
}

testcase_bmc_ipmitool_missing() {
  local RAW_DIR="$SH_TMP/raw-bmc-noipmitool"
  local SH_ROOT="$FIXTURES/bmc-present/root" # /dev/ipmi0 存在
  local PATH
  PATH=$(_sw_isolated_path bmc)
  local out
  out=$(collect_bmc 2>&1)

  assert_eq 'no' "$(fact_get bmc 'bmc.available')" "有 /dev/ipmi0 但缺 ipmitool → available=no"
  assert_eq '0' "$(fact_count bmc 'bmc.sensor.*')" "不写任何传感器 key"
  assert_eq '0' "$(fact_count bmc 'bmc.sel.*')" "不造 SEL 假 0"
  assert_eq '0' "$(fact_count bmc 'bmc.psu.*')" "不造 PSU 假 0"
  assert_contains "$out" 'ipmitool' "日志说明缺 ipmitool"
  assert_eq 'yes' "$(_sw_exists "$RAW_DIR/bmc-ipmitool-missing.txt")" "raw 侧留存原因"
}

testcase_bmc_probe_retry_once_and_stop() {
  local RAW_DIR="$SH_TMP/raw-bmc-probe-fail"
  local SH_ROOT="$FIXTURES/bmc-present/root"
  local log="$SH_TMP/bmc-calls-fail.txt"
  : >"$log"
  export BMC_CALL_LOG="$log"
  local bin
  bin=$(_sw_fake_cmd "$SH_TMP/bin-bmc-probe-fail" ipmitool \
    'if [ -n "${BMC_CALL_LOG:-}" ]; then
  printf "%s\n" "$*" >>"$BMC_CALL_LOG"
fi
printf "Error: Unable to establish IPMI v2 / RMCP+ session\n" >&2
exit 1')
  local PATH="$bin:$PATH"
  local out
  out=$(collect_bmc 2>&1)

  assert_eq 'no' "$(fact_get bmc 'bmc.available')" "mc info 失败 → available=no"
  assert_eq '2' "$(wc -l <"$log" | tr -d ' ')" "失败只重试 1 次就停（共 2 次请求）"
  assert_eq '0' "$(fact_count bmc 'bmc.sensor.*')" "探活失败后不再取传感器"
  assert_contains "$out" '重试' "日志说明已重试并停止"
  assert_eq 'yes' "$(_sw_exists "$RAW_DIR/bmc-unreachable.txt")" "raw 侧留存不可达原因"
}

testcase_bmc_request_cap() {
  local RAW_DIR="$SH_TMP/raw-bmc-cap"
  local SH_ROOT="$FIXTURES/bmc-present/root"
  local log="$SH_TMP/bmc-calls-cap.txt"
  : >"$log"
  export BMC_CALL_LOG="$log"
  # 把硬上限压到 2：mc info + sel elist 用满配额后，sensor/psu 请求必须被拦下
  local SH_BMC_MAX_REQUESTS=2
  local PATH="$FIXTURES/bmc-present/bin:$PATH"
  local out
  out=$(collect_bmc 2>&1)

  assert_eq '2' "$(wc -l <"$log" | tr -d ' ')" "请求数不超过上限（2）"
  assert_eq 'yes' "$(fact_get bmc 'bmc.available')" "上限内已采到的可用性照常写"
  assert_eq '0' "$(fact_count bmc 'bmc.sensor.*')" "配额用尽后不再请求传感器"
  assert_contains "$out" '上限' "日志说明因上限停止"
}
