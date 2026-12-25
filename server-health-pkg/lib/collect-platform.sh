#!/usr/bin/env bash
# L0 平台与固件采集（设计 §6 L0 / 计划 Task 3）
#
# 契约（Task 3）：
#   collect_platform   无参数；把"这台机器的平台/固件事实"写成 facts 域 `platform`；恒返回 0
#
# key 清单（**读不到/命令缺失就不写该 key**，由规则层退 SKIP；绝不写 unknown 顶位）：
#   platform.cpu.count        /proc/cpuinfo 里 `processor` 行数
#   platform.cpu.model        /proc/cpuinfo 的 `model name`（x86）；无则退 `Hardware`（ARM）
#   platform.dimm.count       dmidecode -t 17 里已插 DIMM 槽位数（dmidecode 成功但全空槽 → 写 0）
#   platform.dimm.size_mb     每个已插 DIMM 一行（多行同 key，事实契约允许），单位 MB
#   platform.bios.version     /sys/class/dmi/id/bios_version
#   platform.bmc.version      复用 env 域 bmc.version（原因见"与 detect.sh 的分工"）
#   platform.kernel.cmdline   /proc/cmdline 原文
#   platform.tainted          /proc/sys/kernel/tainted 原值（位含义解码归规则/报告层）
#
# 与 detect.sh 的分工：
#   一条 read_sys / 一条命令就能读到的（cpuinfo、cmdline、tainted、DMI BIOS 版本）这里自行采集，
#   这样 collect_platform 可以单独跑、单独断言；**只有** bmc.version 复用 detect_env 的 env fact ——
#   带内 IPMI 的可用性判断（/dev/ipmi0 + ipmitool + `mc info` 解析）已在 detect.sh 实现一份，
#   再复制一份只会出现两处解析漂移。detect_env 未跑时 platform.bmc.version 不写（规则层 SKIP）。
#
# 约束：
#   - 系统文件一律 read_sys（自动拼 $SH_ROOT），外部命令一律 run_cmd（超时 + 退出码入 .rc）
#   - 证据统一 `raw/<文件>:<真实行号>`；原始证据落 ${RAW_DIR:-$SH_TMP/raw}
#   - 命令缺失 / 返回非零 / 超时 只跳过对应 key，不写 unknown、不中断其它采集

SH_PLATFORM_TIMEOUT=${SH_PLATFORM_TIMEOUT:-20}

# _plat_raw_dir → 原始证据目录（自动创建；不可用时 log_warn 并返回 1）
_plat_raw_dir() {
  local d=${RAW_DIR:-${SH_TMP:-/tmp}/raw}
  if ! mkdir -p "$d" 2>/dev/null || [ ! -w "$d" ]; then
    log_warn "平台采集跳过：原始证据目录不可用: $d（set RAW_DIR 到可写目录）"
    return 1
  fi
  printf '%s' "$d"
}

# _plat_evidence <rawfile> [line] → `raw/<file>:<line>`
_plat_evidence() {
  printf 'raw/%s:%s' "${1-}" "${2:-1}"
}

# _plat_trim <str> → 去掉首尾空白与尾部 CR
_plat_trim() {
  local s=${1-}
  s=${s%$'\r'}
  s=${s#"${s%%[![:space:]]*}"}
  s=${s%"${s##*[![:space:]]}"}
  printf '%s' "$s"
}

# _plat_add <key> <value> <evidence>：空值不写（"读不到就不写行"）
_plat_add() {
  local key=${1-} value=${2-} evidence=${3-}
  if [ -z "$value" ]; then
    return 0
  fi
  fact_add platform "$key" "$value" "$evidence"
}

# _plat_sys <raw> <abs_path> <rawfile>：read_sys 整份落 raw 作证据；成功 0（失败清掉半成品）
_plat_sys() {
  local raw=${1-} path=${2-} file=${3-}
  if ! read_sys "$path" >"$raw/$file" 2>/dev/null; then
    rm -f "$raw/$file"
    return 1
  fi
  if [ ! -s "$raw/$file" ]; then
    rm -f "$raw/$file"
    return 1
  fi
  return 0
}

# _plat_line_value <file> <line> → 该行原文（去首尾空白）
_plat_line_value() {
  local file=${1-} line=${2-}
  _plat_trim "$(awk -v n="$line" 'NR == n { print; exit }' "$file")"
}

# _plat_cpu：/proc/cpuinfo → cpu.count / cpu.model
_plat_cpu() {
  local raw=${1-} file=collect-platform-cpuinfo.txt count line model
  _plat_sys "$raw" /proc/cpuinfo "$file" || return 0

  count=$(awk '/^processor[[:space:]]*:/ { c++ } END { print c + 0 }' "$raw/$file")
  if [ "${count:-0}" -gt 0 ]; then
    _plat_add platform.cpu.count "$count" "$(_plat_evidence "$file" 1)"
  fi

  line=$(awk 'tolower($0) ~ /^model name[[:space:]]*:/ { print NR; exit }' "$raw/$file")
  if [ -z "$line" ]; then
    # ARM64 的 cpuinfo 没有 model name，只有 Hardware 行
    line=$(awk 'tolower($0) ~ /^hardware[[:space:]]*:/ { print NR; exit }' "$raw/$file")
  fi
  [ -n "$line" ] || return 0
  model=$(_plat_line_value "$raw/$file" "$line")
  model=${model#*:}
  model=$(_plat_trim "$model")
  _plat_add platform.cpu.model "$model" "$(_plat_evidence "$file" "$line")"
}

# _plat_dimm：dmidecode -t 17 → dimm.count / dimm.size_mb
#   逐行流式解析 `Size:`，跳过空槽（No Module Installed / Not Installed / Unknown / 0），
#   GB 换算成 MB（事实单位统一为 MB）；`Size:` 取值按"开头数字 + 单位"解析，
#   允许尾随修饰语（如 `32 GB (Single Rank)`）；槽位顺序按 dmidecode 输出顺序。
_plat_dimm() {
  local raw=${1-} file=collect-platform-dmidecode-t17.txt out rc parsed tag v ln count='' first=''

  have dmidecode || {
    log_warn 'dmidecode 不存在：跳过 DIMM 采集（platform.dimm.* 不写，规则层退 SKIP）'
    return 0
  }

  out="$raw/$file"
  run_cmd "$SH_PLATFORM_TIMEOUT" "$out" dmidecode -t 17
  rc=1
  if [ -r "$out.rc" ]; then
    rc=$(<"$out.rc")
  fi
  if [ "${rc:-1}" != 0 ]; then
    # 非 root 时 dmidecode 常返回非零；此时整组 dimm key 不写
    log_warn "dmidecode -t 17 失败（rc=${rc:-1}）：跳过 DIMM 采集"
    return 0
  fi

  parsed=$(awk '
    /^[[:space:]]*Size:/ {
      if (first == 0) { first = NR }
      v = substr($0, index($0, ":") + 1)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", v)
      low = tolower(v)
      if (low == "" || low ~ /no module installed/ || low ~ /not installed/ || low ~ /^unknown/) { next }
      # 取"开头数字 + 单位"，忽略其后的修饰语：`32768 MB` / `32 GB` / `32 GB (Single Rank)`
      mb = ""
      if (match(low, /^[0-9]+[[:space:]]*(mb|gb)/)) {
        unit = substr(low, 1, RLENGTH)
        num = unit
        sub(/[^0-9].*$/, "", num)
        if (unit ~ /gb/) {
          mb = num * 1024
        } else {
          mb = num
        }
      }
      if (mb == "" || mb + 0 == 0) { next }
      n++
      print "S\t" (mb + 0) "\t" NR
    }
    END { printf "C\t%d\t%d\n", n + 0, first + 0 }
  ' "$out")

  while IFS=$'\t' read -r tag v ln; do
    [ -n "${tag:-}" ] || continue
    case "$tag" in
      C) count=$v; first=$ln ;;
      S) _plat_add platform.dimm.size_mb "$v" "$(_plat_evidence "$file" "$ln")" ;;
    esac
  done <<<"$parsed"

  if [ -n "${count:-}" ] && [ "${first:-0}" -gt 0 ]; then
    _plat_add platform.dimm.count "$count" "$(_plat_evidence "$file" "$first")"
  fi
}

# _plat_bios：/sys/class/dmi/id/bios_version → bios.version
_plat_bios() {
  local raw=${1-} file=collect-platform-bios_version.txt line value
  _plat_sys "$raw" /sys/class/dmi/id/bios_version "$file" || return 0
  line=$(awk 'NF { print NR; exit }' "$raw/$file")
  [ -n "$line" ] || return 0
  value=$(_plat_line_value "$raw/$file" "$line")
  _plat_add platform.bios.version "$value" "$(_plat_evidence "$file" "$line")"
}

# _plat_cmdline：/proc/cmdline → kernel.cmdline
_plat_cmdline() {
  local raw=${1-} file=collect-platform-cmdline.txt line value
  _plat_sys "$raw" /proc/cmdline "$file" || return 0
  line=$(awk 'NF { print NR; exit }' "$raw/$file")
  [ -n "$line" ] || return 0
  value=$(_plat_line_value "$raw/$file" "$line")
  _plat_add platform.kernel.cmdline "$value" "$(_plat_evidence "$file" "$line")"
}

# _plat_tainted：/proc/sys/kernel/tainted → tainted（原值，不解码）
_plat_tainted() {
  local raw=${1-} file=collect-platform-tainted.txt line value
  _plat_sys "$raw" /proc/sys/kernel/tainted "$file" || return 0
  line=$(awk 'NF { print NR; exit }' "$raw/$file")
  [ -n "$line" ] || return 0
  value=$(_plat_line_value "$raw/$file" "$line")
  _plat_add platform.tainted "$value" "$(_plat_evidence "$file" "$line")"
}

# _plat_bmc：复用 env 域 bmc.version（带内 IPMI 解析只在 detect.sh 一处），证据一并复用
#   证据必须取自 env.tsv 的同一行：取不到真实 evidence 就不写这条 fact（绝不编造证据路径）。
_plat_bmc() {
  local value evidence=''
  value=$(fact_get env bmc.version 2>/dev/null) || return 0
  if [ -z "$value" ]; then
    return 0
  fi
  if [ ! -r "${FACTS_DIR:-}/env.tsv" ]; then
    return 0
  fi
  evidence=$(awk -F'\t' '$1 == "bmc.version" { print $4; exit }' "$FACTS_DIR/env.tsv")
  if [ -z "$evidence" ]; then
    return 0
  fi
  _plat_add platform.bmc.version "$value" "$evidence"
}

# collect_platform：平台/固件采集入口
collect_platform() {
  local raw
  raw=$(_plat_raw_dir) || return 0

  _plat_cpu "$raw"
  _plat_dimm "$raw"
  _plat_bios "$raw"
  _plat_cmdline "$raw"
  _plat_tainted "$raw"
  _plat_bmc

  return 0
}
