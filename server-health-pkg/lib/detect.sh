#!/usr/bin/env bash
# 环境探测（设计 §4.3 env / 计划 Task 2）
#
# 契约（Task 2 冻结，采集器与规则层按此读）：
#   detect_env                         → 经 fact_add env <key> <value> <evidence> 写 $FACTS_DIR/env.tsv
#   machine_id_quality <candidate> [kind] → sn | uuid | placeholder（kind 默认 sn）
#
# env key 清单（**读不到就不写该 key**，由规则层退 SKIP）：
#   os.id os.version kernel arch model serial uuid board bios.version bios.date
#   bmc.version secure_boot tainted hostname machine_id id_quality virtual pkgmgr
# 例外：secure_boot 允许写 unknown（mokutil 与 efivars 都拿不到结论时，报告 §4.3 需要该字段）。
#
# 约束：
#   - 系统文件一律经 read_sys（自动拼 $SH_ROOT），探测命令一律经 run_cmd（超时 + 退出码入 .rc）
#   - **二进制系统文件豁免（唯一）**：/sys/firmware/efi/efivars/* 是二进制（4 字节属性 + 1 字节值），
#     read_sys（cat）会把内容打坏，故只对这一类允许 `run_cmd od` 读取并落 raw 作证据。
#     除 efivars 外**不允许**任何 cat/od/直接读取 /sys、/proc 的写法，一律走 read_sys。
#   - 原始证据落 ${RAW_DIR:-$SH_TMP/raw}，evidence 写成 `raw/<文件>:<行号>`
#     （编排层应 export RAW_DIR=<run>/raw；未设置时落临时目录并 log_warn，行号语义不变）
#   - 原始证据目录不可写时 log_warn（带路径与原因）且 detect_env 返回 1
#     （宁可整轮失败，也不产出"零事实"的假绿）
#   - detect_env 可重复执行：env 是单例快照，进入时先清掉上一轮的 env.tsv

SH_DETECT_TIMEOUT=${SH_DETECT_TIMEOUT:-10}

# _detect_raw_dir → 原始证据目录（自动创建；失败时 log_warn 带路径与原因并返回 1）
_detect_raw_dir() {
  local d=${RAW_DIR:-${SH_TMP:-/tmp}/raw}
  if ! mkdir -p "$d" 2>/dev/null; then
    log_warn "原始证据目录创建失败: $d（父目录不存在或只读；set RAW_DIR 到可写目录）"
    return 1
  fi
  if [ ! -w "$d" ]; then
    log_warn "原始证据目录不可写: $d（权限不足；set RAW_DIR 到可写目录）"
    return 1
  fi
  printf '%s' "$d"
}

# _detect_evidence <file> [line] → `raw/<file>:<line>`
_detect_evidence() {
  printf 'raw/%s:%s' "${1-}" "${2:-1}"
}

# _detect_trim <str> → 去掉首尾空白与尾部 CR
_detect_trim() {
  local s=${1-}
  s=${s%$'\r'}
  s=${s#"${s%%[![:space:]]*}"}
  s=${s%"${s##*[![:space:]]}"}
  printf '%s' "$s"
}

# _detect_add <key> <value> <evidence>：空值不写（"读不到就不写行"）
_detect_add() {
  local key=${1-} value=${2-} evidence=${3-}
  if [ -z "$value" ]; then
    return 0
  fi
  fact_add env "$key" "$value" "$evidence"
}

# _detect_line_value <file> <line> → 该行原文（去首尾空白）
_detect_line_value() {
  local file=${1-} line=${2-} value
  value=$(awk -v n="$line" 'NR == n { print; exit }' "$file")
  _detect_trim "$value"
}

# _detect_sys <key> <syspath> <rawfile>
#   经 read_sys 读，原文整份落 raw 作证据，取第一条非空行写 fact
_detect_sys() {
  local key=${1-} syspath=${2-} rawfile=${3-} raw value line
  raw=$(_detect_raw_dir) || return 0
  value=$(read_sys "$syspath" 2>/dev/null) || return 0
  printf '%s\n' "$value" >"$raw/$rawfile"
  line=$(awk 'NF { print NR; exit }' "$raw/$rawfile")
  if [ -z "$line" ]; then
    return 0
  fi
  value=$(_detect_line_value "$raw/$rawfile" "$line")
  _detect_add "$key" "$value" "$(_detect_evidence "$rawfile" "$line")"
}

# _detect_cmd <key> <rawfile> <cmd...>
#   经 run_cmd 执行（超时/证据同一套），退出码非 0（含 124 超时）或输出为空则不写 key
_detect_cmd() {
  local key=${1-} rawfile=${2-} raw out rc line value
  shift 2
  raw=$(_detect_raw_dir) || return 0
  out="$raw/$rawfile"
  run_cmd "$SH_DETECT_TIMEOUT" "$out" "$@"
  rc=1
  if [ -r "$out.rc" ]; then
    rc=$(<"$out.rc")
  fi
  if [ "${rc:-1}" != 0 ]; then
    return 0
  fi
  line=$(awk 'NF { print NR; exit }' "$out")
  if [ -z "$line" ]; then
    return 0
  fi
  value=$(_detect_line_value "$out" "$line")
  _detect_add "$key" "$value" "$(_detect_evidence "$rawfile" "$line")"
}

# _detect_os_release：/etc/os-release → os.id / os.version（保留行号作证据）
_detect_os_release() {
  local raw out parsed ln k v
  raw=$(_detect_raw_dir) || return 0
  out="$raw/detect-os-release.txt"
  read_sys /etc/os-release >"$out" 2>/dev/null || return 0
  parsed=$(awk '
    /^[[:space:]]*#/ { next }
    {
      eq = index($0, "=")
      if (eq == 0) { next }
      k = substr($0, 1, eq - 1)
      if (k != "ID" && k != "VERSION_ID") { next }
      v = substr($0, eq + 1)
      gsub(/^"|"$/, "", v)
      print NR "\t" k "\t" v
    }
  ' "$out")
  while IFS=$'\t' read -r ln k v; do
    [ -n "${ln:-}" ] || continue
    v=$(_detect_trim "$v")
    case "$k" in
      ID) _detect_add 'os.id' "$v" "$(_detect_evidence detect-os-release.txt "$ln")" ;;
      VERSION_ID) _detect_add 'os.version' "$v" "$(_detect_evidence detect-os-release.txt "$ln")" ;;
    esac
  done <<<"$parsed"
}

# _detect_secure_boot：mokutil --sb-state → efivars → unknown（唯一允许写 unknown 的字段）
_detect_secure_boot() {
  local raw out rc line value='' evidence=''
  raw=$(_detect_raw_dir) || return 0

  if have mokutil; then
    out="$raw/detect-mokutil.txt"
    run_cmd "$SH_DETECT_TIMEOUT" "$out" mokutil --sb-state
    rc=1
    if [ -r "$out.rc" ]; then
      rc=$(<"$out.rc")
    fi
    if [ "${rc:-1}" = 0 ]; then
      # 只认 "SecureBoot enabled/disabled"；其它输出（如 "EFI variables are not supported"）视为无结论
      read -r value < <(awk 'tolower($0) ~ /secureboot[[:space:]]+enabled/ { print "enabled"; exit }
                             tolower($0) ~ /secureboot[[:space:]]+disabled/ { print "disabled"; exit }' "$out")
      if [ -n "$value" ]; then
        line=$(awk 'tolower($0) ~ /secureboot/ { print NR; exit }' "$out")
        evidence=$(_detect_evidence detect-mokutil.txt "${line:-1}")
      fi
    fi
  fi

  # 无 mokutil 或 mokutil 无结论：读 efivars（二进制：4 字节属性 + 1 字节值，read_sys 只能安全读文本）
  if [ -z "$value" ]; then
    local f v
    for f in "$SH_ROOT"/sys/firmware/efi/efivars/SecureBoot-*; do
      [ -r "$f" ] || continue
      out="$raw/detect-efivars.txt"
      run_cmd "$SH_DETECT_TIMEOUT" "$out" od -An -tu1 -j 4 -N 1 "$f"
      rc=1
      if [ -r "$out.rc" ]; then
        rc=$(<"$out.rc")
      fi
      if [ "${rc:-1}" != 0 ]; then
        break
      fi
      v=$(_detect_trim "$(<"$out")")
      case "$v" in
        0) value=disabled ;;
        1) value=enabled ;;
      esac
      if [ -n "$value" ]; then
        evidence=$(_detect_evidence detect-efivars.txt 1)
      fi
      break
    done
  fi

  if [ -z "$value" ]; then
    value=unknown
    out="$raw/detect-secureboot.txt"
    printf 'secure_boot 无结论：mokutil 不可用或无结论，且无 SecureBoot efivar\n' >"$out"
    evidence=$(_detect_evidence detect-secureboot.txt 1)
  fi

  fact_add env secure_boot "$value" "$evidence"
}

# _detect_bmc_version：仅当存在 /dev/ipmi0 且有 ipmitool 时取 mc info 的 Firmware Revision
_detect_bmc_version() {
  local raw out rc line value
  [ -e "$SH_ROOT/dev/ipmi0" ] || return 0
  have ipmitool || return 0
  raw=$(_detect_raw_dir) || return 0
  out="$raw/detect-ipmitool-mc-info.txt"
  run_cmd "$SH_DETECT_TIMEOUT" "$out" ipmitool mc info
  rc=1
  if [ -r "$out.rc" ]; then
    rc=$(<"$out.rc")
  fi
  if [ "${rc:-1}" != 0 ]; then
    return 0
  fi
  line=$(awk 'tolower($0) ~ /firmware revision/ { print NR; exit }' "$out")
  if [ -z "$line" ]; then
    return 0
  fi
  value=$(_detect_trim "$(awk -v n="$line" 'NR == n { sub(/^[^:]*:/, ""); print; exit }' "$out")")
  _detect_add 'bmc.version' "$value" "$(_detect_evidence detect-ipmitool-mc-info.txt "$line")"
}

# _detect_virtual：systemd-detect-virt（rc=1 表示物理机 → 写 none）
_detect_virtual() {
  local raw out rc value
  have systemd-detect-virt || return 0
  raw=$(_detect_raw_dir) || return 0
  out="$raw/detect-virt.txt"
  run_cmd "$SH_DETECT_TIMEOUT" "$out" systemd-detect-virt
  rc=1
  if [ -r "$out.rc" ]; then
    rc=$(<"$out.rc")
  fi
  case "${rc:-1}" in
    0) value=$(_detect_trim "$(<"$out")") ;;
    1) value=none ;;
    *) return 0 ;;
  esac
  _detect_add virtual "$value" "$(_detect_evidence detect-virt.txt 1)"
}

# _detect_pkgmgr：dpkg → apt，rpm → rpm；两者都没有则不写 key（规则层退 SKIP）
_detect_pkgmgr() {
  local raw out
  raw=$(_detect_raw_dir) || return 0
  out="$raw/detect-pkgmgr.txt"
  if have dpkg; then
    printf 'command -v dpkg: %s\n' "$(command -v dpkg)" >"$out"
    _detect_add pkgmgr apt "$(_detect_evidence detect-pkgmgr.txt 1)"
  elif have rpm; then
    printf 'command -v rpm: %s\n' "$(command -v rpm)" >"$out"
    _detect_add pkgmgr rpm "$(_detect_evidence detect-pkgmgr.txt 1)"
  fi
}

# _detect_fact_evidence <key> <fallback> → 复用 env 里已写 fact 的 evidence（缺失时用 fallback）
_detect_fact_evidence() {
  local key=${1-} fallback=${2-} file="${FACTS_DIR:-}/env.tsv" ev=''
  if [ -r "$file" ]; then
    ev=$(awk -F'\t' -v k="$key" '$1 == k { print $4; found = 1; exit } END { exit(found ? 0 : 1) }' "$file")
  fi
  printf '%s\n' "${ev:-$fallback}"
}

# _detect_identity：serial → uuid → hostname 依次选取 machine_id，并标注可信度
#   证据复用对应 fact 的 evidence（行号指向该字段真实行，不再写死 1）
_detect_identity() {
  local serial='' uuid='' host='' machine_id='' quality='' evidence=''
  serial=$(fact_get env serial 2>/dev/null) || serial=''
  uuid=$(fact_get env uuid 2>/dev/null) || uuid=''
  host=$(fact_get env hostname 2>/dev/null) || host=''

  if [ -n "$serial" ] && [ "$(machine_id_quality "$serial" sn)" = sn ]; then
    machine_id=$serial
    quality=sn
    evidence=$(_detect_fact_evidence serial "$(_detect_evidence detect-dmi-product_serial.txt 1)")
  elif [ -n "$uuid" ] && [ "$(machine_id_quality "$uuid" uuid)" = uuid ]; then
    machine_id=$uuid
    quality=uuid
    evidence=$(_detect_fact_evidence uuid "$(_detect_evidence detect-dmi-product_uuid.txt 1)")
  elif [ -n "$serial" ]; then
    machine_id=$serial
    quality=placeholder
    evidence=$(_detect_fact_evidence serial "$(_detect_evidence detect-dmi-product_serial.txt 1)")
  elif [ -n "$uuid" ]; then
    machine_id=$uuid
    quality=placeholder
    evidence=$(_detect_fact_evidence uuid "$(_detect_evidence detect-dmi-product_uuid.txt 1)")
  elif [ -n "$host" ]; then
    machine_id=$host
    quality=placeholder
    evidence=$(_detect_fact_evidence hostname "$(_detect_evidence detect-hostname.txt 1)")
  else
    return 0
  fi

  _detect_add machine_id "$machine_id" "$evidence"
  # id_quality 即使 placeholder 也要写：报告需要明确"身份不可信"
  _detect_add id_quality "$quality" "$evidence"
}

# detect_env：把"这台机器是什么"写成 env facts
detect_env() {
  local raw

  if ! raw=$(_detect_raw_dir); then
    log_warn "detect_env 中止：没有可写的原始证据目录，未产出任何 env fact（下游采集器将全部退 SKIP，不要当成\"一切正常\"）"
    return 1
  fi
  if [ -z "${RAW_DIR:-}" ]; then
    log_warn "RAW_DIR 未设置，原始证据落 $raw；编排层请 export RAW_DIR=<run>/raw，否则报告里的 raw/ 证据路径没有对应文件"
  fi

  if [ -n "${FACTS_DIR:-}" ] && [ -f "$FACTS_DIR/env.tsv" ]; then
    rm -f "$FACTS_DIR/env.tsv"
  fi

  _detect_os_release
  _detect_cmd kernel detect-uname-kernel.txt uname -r
  _detect_cmd arch detect-uname-machine.txt uname -m
  _detect_sys model /sys/class/dmi/id/product_name detect-dmi-product_name.txt
  _detect_sys serial /sys/class/dmi/id/product_serial detect-dmi-product_serial.txt
  _detect_sys uuid /sys/class/dmi/id/product_uuid detect-dmi-product_uuid.txt
  _detect_sys board /sys/class/dmi/id/board_name detect-dmi-board_name.txt
  _detect_sys bios.version /sys/class/dmi/id/bios_version detect-dmi-bios_version.txt
  _detect_sys bios.date /sys/class/dmi/id/bios_date detect-dmi-bios_date.txt
  _detect_sys hostname /proc/sys/kernel/hostname detect-hostname.txt
  _detect_sys tainted /proc/sys/kernel/tainted detect-tainted.txt
  _detect_secure_boot
  _detect_bmc_version
  _detect_virtual
  _detect_pkgmgr
  _detect_identity
}

# machine_id_quality <candidate> [kind] → sn | uuid | placeholder
#   占位串判定（大小写不敏感）：空、全 0（含 UUID 全 0）、
#   `To be filled by O.E.M` / `To Be Filled By O.E.M.`（带不带句点、可带前后缀）、
#   `Default string`、`Not Specified`、`Not Applicable`、`None`、`System Serial Number`
machine_id_quality() {
  local candidate=${1-} kind=${2:-sn} lower digits
  candidate=$(_detect_trim "$candidate")
  if [ -z "$candidate" ]; then
    printf 'placeholder\n'
    return 0
  fi
  digits=${candidate//-/}
  case "$digits" in
    *[!0]*)
      ;;
    *)
      printf 'placeholder\n'
      return 0
      ;;
  esac
  lower=${candidate,,}
  case "$lower" in
    'default string' | 'not specified' | 'none' | 'not applicable' | 'system serial number' | *'to be filled by o.e.m'*)
      printf 'placeholder\n'
      return 0
      ;;
  esac
  printf '%s\n' "$kind"
}
