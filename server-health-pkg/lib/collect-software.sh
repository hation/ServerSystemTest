#!/usr/bin/env bash
# 软件与服务采集（设计 §4.5 L5 / 计划 Task 6）
#
# 契约：collect_software（无参数，恒返回 0；只有"原始证据目录不可写"时返回 1）
#   写 $FACTS_DIR/sw.tsv（5 列，见 lib/facts.sh），原始证据落 ${RAW_DIR:-$SH_TMP/raw}，
#   evidence 写 `raw/<file>:<line>`，行号指向真实命中的那一行（无命中行时另写一份
#   派生摘要作证据，绝不编造行号）。
#
# sw 域 key 清单（**采不到就按下面的规则处理，不得写假 0**）：
#   sw.failed_units.count   `systemctl --failed --no-legend --plain` 解析出的 failed unit 数。
#                           rc=0 时 0 是事实；systemctl 缺失 / rc≠0（未以 systemd 启动、
#                           权限不足）→ **不写**（缺工具 ≠ 0 个失败服务），并落
#                           raw/sw-failed-units-skip.txt 说明原因。
#   sw.failed_units.names   失败 unit 名，逗号分隔（count=0 时不写）。
#   sw.journal_err.count    `journalctl -p err -b -n 2000 --no-pager -o cat` 的输出按
#                           **消息体原文去重**后的条目数（-o cat 只留消息体：带时间戳/PID
#                           会让同一条错误每次都"不同"，去重失效）。rc≠0 → 不写。
#   sw.journal_err.top      出现次数最多的一条（并列取最早出现的），截断到 120 字符；
#                           excerpt 里写出现次数，便于报告直接引用。
#   sw.pkg.mgr              apt | rpm | unknown —— 按 dpkg / rpm 命令存在性判定
#                           （dpkg 优先；两者都没有写 unknown）。
#   sw.pkg.audit.count      只读完整性校验的异常行数：apt → `dpkg -C`（=--audit），
#                           rpm → `rpm -Va --nofiles --nodigest`。**只读**：绝不
#                           `apt-get update`、绝不装包、绝不调用 dnf（会联网改缓存）。
#                           rc≠0 → 不写；mgr=unknown → 不写。
#   sw.timesync             synced | unsynced | unknown —— 先 `timedatectl show -p
#                           NTPSynchronized --value`，不支持时退 `chronyc tracking` 的
#                           `Leap status`；两个来源都拿不到结论 → unknown（不猜 synced）。
#
# 约束：
#   - 系统文件一律 read_sys，外部命令一律 run_cmd（超时 20 秒，判失败只看 .rc）
#   - 每项独立采集：某一项没查成不影响其它项，也不中断整体
#   - 本采集器可在同一进程内重复执行：进入时先清掉上一轮的 sw.tsv
#
# 未覆盖（由其它采集器负责，避免重复采集）：df/inode 在 collect-storage，
# resolvectl/DNS 在 collect-network，内核 taint 在 detect_env。

SH_SW_TIMEOUT=${SH_SW_TIMEOUT:-20}

# _sw_raw_dir → 原始证据目录（自动创建；不可用则 log_warn 并返回 1）
_sw_raw_dir() {
  local d=${RAW_DIR:-${SH_TMP:-/tmp}/raw}
  if ! mkdir -p "$d" 2>/dev/null || [ ! -w "$d" ]; then
    log_warn "软件采集跳过：原始证据目录不可用: $d（set RAW_DIR 到可写目录）"
    return 1
  fi
  printf '%s' "$d"
}

# _sw_evidence <file> [line] → `raw/<file>:<line>`
_sw_evidence() {
  printf 'raw/%s:%s' "${1-}" "${2:-1}"
}

# _sw_trim <str> → 去首尾空白与尾部 CR
_sw_trim() {
  local s=${1-}
  s=${s%$'\r'}
  s=${s#"${s%%[![:space:]]*}"}
  s=${s%"${s##*[![:space:]]}"}
  printf '%s' "$s"
}

# _sw_rc <outfile> → 读 <outfile>.rc（缺失按 1，即"没查成"）
_sw_rc() {
  local f="${1-}.rc" rc=1
  if [ -r "$f" ]; then
    rc=$(<"$f")
  fi
  printf '%s' "${rc:-1}"
}

# _sw_add <domain> <key> <value> <evidence> [excerpt]：value 为空不写（"读不到就不写行"）
_sw_add() {
  local domain=${1-} key=${2-} value=${3-} evidence=${4-} excerpt=${5:-}
  if [ -z "$value" ]; then
    return 0
  fi
  fact_add "$domain" "$key" "$value" "$evidence" "$excerpt"
}

# _sw_dump <dumpfile> <text> → 写入后的行号（派生摘要，证据行号真实可回溯）
_sw_dump() {
  printf '%s\n' "$2" >>"${1-}"
  awk 'END { print NR }' "${1-}"
}

# _sw_note <file> <text>：写说明文件（缺工具、无权限、无数据源的 raw 侧留痕）
_sw_note() {
  printf '%s\n' "${2-}" >"${1-}"
}

# _sw_failed_units：systemctl --failed → sw.failed_units.count / .names
_sw_failed_units() {
  local raw=${1-}
  local out="$raw/sw-systemctl-failed.txt"
  local dump="$raw/sw-failed-units-parsed.txt"
  local parsed c names ln rc

  if ! have systemctl; then
    _sw_note "$raw/sw-failed-units-skip.txt" \
      "systemctl 不在 PATH 中（未安装 systemd 工具或裁剪 rootfs）→ 未采 sw.failed_units.*（SKIP，不是 0）"
    log_warn "systemctl 不可用 → 不写 sw.failed_units.*（缺工具 ≠ 0 个失败服务）"
    return 0
  fi

  run_cmd "$SH_SW_TIMEOUT" "$out" systemctl --failed --no-legend --plain
  rc=$(_sw_rc "$out")
  if [ "$rc" != 0 ]; then
    _sw_note "$raw/sw-failed-units-skip.txt" \
      "systemctl --failed 返回 rc=$rc（未以 systemd 启动 / 权限不足）→ 未采 sw.failed_units.*（SKIP，不是 0）"
    log_warn "systemctl --failed 不可用（rc=$rc）→ 不写 sw.failed_units.*（不写假 0）"
    return 0
  fi

  # unit 名：第一个形如 <name>.<type> 的字段。纵使不同版本输出带 "●" 前缀或没有
  # --plain，也能取到；汇总行 "0 loaded units listed." 不带 unit 后缀，不会被计进来。
  parsed=$(awk '
    {
      for (i = 1; i <= NF; i++) {
        if ($i ~ /^[^[:space:]]+\.(service|socket|timer|mount|automount|swap|target|path|slice|scope|device)$/) {
          print NR "\t" $i
          break
        }
      }
    }
  ' "$out")

  c=0
  names=''
  if [ -n "$parsed" ]; then
    c=$(printf '%s\n' "$parsed" | awk 'END { print NR + 0 }')
    names=$(printf '%s\n' "$parsed" | awk -F'\t' '{ printf "%s%s", (NR > 1 ? "," : ""), $2 }')
  fi

  : >"$dump"
  ln=$(_sw_dump "$dump" "failed_units.count = $c（systemctl --failed 解析，rc=$rc）")
  _sw_add sw sw.failed_units.count "$c" "$(_sw_evidence sw-failed-units-parsed.txt "$ln")" \
    "failed unit $c 个"
  if [ -n "$names" ]; then
    ln=$(_sw_dump "$dump" "failed_units.names = $names")
    _sw_add sw sw.failed_units.names "$names" "$(_sw_evidence sw-failed-units-parsed.txt "$ln")" "$names"
  fi
}

# _sw_journal：journalctl -p err -b → 去重后的错误条数 + 出现最多的一条
_sw_journal() {
  local raw=${1-}
  local out="$raw/sw-journalctl-err.txt"
  local dump="$raw/sw-journal-parsed.txt"
  local rc unique top topline topcount topmsg ln

  if ! have journalctl; then
    _sw_note "$raw/sw-journal-skip.txt" \
      "journalctl 不在 PATH 中 → 未采 sw.journal_err.*（SKIP，不是 0 条错误日志）"
    log_warn "journalctl 不可用 → 不写 sw.journal_err.*（缺工具 ≠ 0 条错误日志）"
    return 0
  fi

  run_cmd "$SH_SW_TIMEOUT" "$out" journalctl -p err -b -n 2000 --no-pager -o cat
  rc=$(_sw_rc "$out")
  if [ "$rc" != 0 ]; then
    _sw_note "$raw/sw-journal-skip.txt" \
      "journalctl -p err 返回 rc=$rc（journal 不可读 / 未持久化 / 权限不足）→ 未采 sw.journal_err.*（SKIP，不是 0）"
    log_warn "journalctl -p err 不可用（rc=$rc）→ 不写 sw.journal_err.*（不写假 0）"
    return 0
  fi

  unique=$(awk '
    {
      line = $0
      sub(/[[:space:]]+$/, "", line)
      if (line == "") next
      if (!(line in seen)) { seen[line] = 1; n++ }
    }
    END { print n + 0 }
  ' "$out")

  # top：出现次数最多的消息体；次数相同取最早出现的那条
  top=$(awk '
    {
      line = $0
      sub(/[[:space:]]+$/, "", line)
      if (line == "") next
      cnt[line]++
      if (!(line in first)) first[line] = NR
    }
    END {
      best = ""
      bc = 0
      bf = 0
      for (l in cnt) {
        if (cnt[l] > bc || (cnt[l] == bc && bf != 0 && first[l] < bf)) {
          bc = cnt[l]
          bf = first[l]
          best = l
        }
      }
      if (best != "") print bf "\t" bc
    }
  ' "$out")
  topline=${top%%$'\t'*}
  topcount=${top##*$'\t'}

  : >"$dump"
  ln=$(_sw_dump "$dump" "journal_err.count = $unique（-p err -b，按消息体去重，rc=$rc）")
  _sw_add sw sw.journal_err.count "$unique" "$(_sw_evidence sw-journal-parsed.txt "$ln")" \
    "去重后错误 $unique 条"

  if [ -n "${topline:-}" ] && [ -n "${topcount:-}" ]; then
    topmsg=$(_sw_trim "$(awk -v n="$topline" 'NR == n { print; exit }' "$out")")
    if [ "${#topmsg}" -gt 120 ]; then
      topmsg="${topmsg:0:117}..."
    fi
    _sw_add sw sw.journal_err.top "$topmsg" "$(_sw_evidence sw-journalctl-err.txt "$topline")" \
      "出现 $topcount 次"
  fi
}

# _sw_pkg_audit <raw> <rawfile> <cmd...>：只读校验，非空行数 → sw.pkg.audit.count
_sw_pkg_audit() {
  local raw=${1-} outname=${2-}
  shift 2
  local out="$raw/$outname" rc c first dump ln

  run_cmd "$SH_SW_TIMEOUT" "$out" "$@"
  rc=$(_sw_rc "$out")
  if [ "$rc" != 0 ]; then
    _sw_note "$raw/sw-pkg-audit-skip.txt" \
      "$* 返回 rc=$rc → 未采 sw.pkg.audit.count（SKIP，不是 0 条异常）"
    log_warn "包审计不可用（$*，rc=$rc）→ 不写 sw.pkg.audit.count（不写假 0）"
    return 0
  fi

  c=$(awk 'NF { n++ } END { print n + 0 }' "$out")
  first=$(awk 'NF { print NR; exit }' "$out")
  if [ "$c" -gt 0 ] && [ -n "$first" ]; then
    _sw_add sw sw.pkg.audit.count "$c" "$(_sw_evidence "$outname" "$first")" \
      "首条异常见该行；共 $c 行"
    return 0
  fi

  dump="$raw/sw-pkg-audit-parsed.txt"
  ln=$(_sw_dump "$dump" "pkg.audit.count = 0（$* rc=$rc，无异常行）")
  _sw_add sw sw.pkg.audit.count 0 "$(_sw_evidence sw-pkg-audit-parsed.txt "$ln")" "无异常行"
}

# _sw_pkg：包管理器分支 + 只读完整性审计（apt: dpkg -C / rpm: rpm -Va）
_sw_pkg() {
  local raw=${1-}
  local note="$raw/sw-pkgmgr.txt"
  local mgr ln

  : >"$note"
  if have dpkg; then
    mgr=apt
    printf 'command -v dpkg: %s\n' "$(command -v dpkg)" >>"$note"
  elif have rpm; then
    mgr=rpm
    printf 'command -v rpm: %s\n' "$(command -v rpm)" >>"$note"
  else
    mgr=unknown
    printf 'dpkg 与 rpm 都不在 PATH 中 → sw.pkg.mgr=unknown，包审计计数不写（无数据源，不是 0）\n' >>"$note"
  fi
  ln=$(awk 'END { print NR }' "$note")
  _sw_add sw sw.pkg.mgr "$mgr" "$(_sw_evidence sw-pkgmgr.txt "$ln")" "$mgr"

  case "$mgr" in
    apt)
      # dpkg -C（=--audit）：只列半安装/需重配的包，秒级只读；
      # 不用 --verify 全盘 md5（大机器上会跑到超时，且配置文件改动会被误算成异常）。
      _sw_pkg_audit "$raw" sw-dpkg-audit.txt dpkg -C
      ;;
    rpm)
      # rpm -Va --nofiles --nodigest：只读校验，不碰包数据库写锁、不联网
      _sw_pkg_audit "$raw" sw-rpm-audit.txt rpm -Va --nofiles --nodigest
      ;;
    *) : ;;
  esac
}

# _sw_timesync：timedatectl → chronyc → unknown
_sw_timesync() {
  local raw=${1-}
  local out="$raw/sw-timedatectl.txt"
  local rc leap ln

  if have timedatectl; then
    run_cmd "$SH_SW_TIMEOUT" "$out" timedatectl show -p NTPSynchronized --value
    rc=$(_sw_rc "$out")
    if [ "$rc" = 0 ]; then
      case "$(_sw_trim "$(<"$out")")" in
        yes)
          _sw_add sw sw.timesync synced "$(_sw_evidence sw-timedatectl.txt 1)" "NTPSynchronized=yes"
          return 0
          ;;
        no)
          _sw_add sw sw.timesync unsynced "$(_sw_evidence sw-timedatectl.txt 1)" "NTPSynchronized=no"
          return 0
          ;;
      esac
    fi
  fi

  # 老 systemd 不支持 `show -p`，或机器用 chrony 自带服务：退 chronyc tracking
  if have chronyc; then
    out="$raw/sw-chronyc-tracking.txt"
    run_cmd "$SH_SW_TIMEOUT" "$out" chronyc tracking
    rc=$(_sw_rc "$out")
    if [ "$rc" = 0 ]; then
      ln=$(awk 'tolower($0) ~ /^leap status/ { print NR; exit }' "$out")
      leap=$(awk 'tolower($0) ~ /^leap status/ { sub(/^[^:]*:[[:space:]]*/, ""); sub(/[[:space:]]+$/, ""); print tolower($0); exit }' "$out")
      case "$leap" in
        normal*)
          _sw_add sw sw.timesync synced "$(_sw_evidence sw-chronyc-tracking.txt "${ln:-1}")" \
            "Leap status=$leap"
          return 0
          ;;
        '') : ;;
        *)
          _sw_add sw sw.timesync unsynced "$(_sw_evidence sw-chronyc-tracking.txt "${ln:-1}")" \
            "Leap status=$leap"
          return 0
          ;;
      esac
    fi
  fi

  _sw_note "$raw/sw-timesync-unknown.txt" \
    "timedatectl 与 chronyc 都拿不到同步结论（未安装 / 未运行 / 输出不可解析）→ sw.timesync=unknown（不猜 synced）"
  log_info "时间同步无结论（无 timedatectl / chronyc 可用）→ sw.timesync=unknown"
  _sw_add sw sw.timesync unknown "$(_sw_evidence sw-timesync-unknown.txt 1)" "无可用时间同步数据源"
}

# collect_software：软件与服务域全部 fact
collect_software() {
  local raw

  if [ -z "${FACTS_DIR:-}" ]; then
    log_err "FACTS_DIR 未设置，无法采集软件域"
    return 1
  fi

  if ! raw=$(_sw_raw_dir); then
    log_warn "collect_software 中止：没有可写的原始证据目录，未产出任何 sw fact（规则层将全部退 SKIP）"
    return 1
  fi
  if [ -z "${RAW_DIR:-}" ]; then
    log_warn "RAW_DIR 未设置，原始证据落 $raw；编排层请 export RAW_DIR=<run>/raw"
  fi

  if [ -f "$FACTS_DIR/sw.tsv" ]; then
    rm -f "$FACTS_DIR/sw.tsv"
  fi

  _sw_failed_units "$raw"
  _sw_journal "$raw"
  _sw_pkg "$raw"
  _sw_timesync "$raw"

  return 0
}
