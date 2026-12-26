#!/usr/bin/env bash
# 带内 IPMI 采集（设计 §4.5 L1 / 计划 Task 6）
#
# 契约：collect_bmc（无参数，恒返回 0；只有"原始证据目录不可写"时返回 1）
#   写 $FACTS_DIR/bmc.tsv，原始证据落 ${RAW_DIR:-$SH_TMP/raw}。
#
# bmc 域 key 清单：
#   bmc.available           yes | no —— 带内 IPMI 是否可用。
#                           无 /dev/ipmi0、缺 ipmitool、mc info 探活失败（含重试一次）→ no，
#                           并且**不写任何 bmc.sensor.* / bmc.sel.* / bmc.psu.***
#                           （不可用就是不可用，绝不写 0 条 critical 之类的假 0）。
#   bmc.sel.critical.count  SEL 里带 Critical 的条目数。带内 `sel elist` 不带 severity 列，
#                           按行内 Critical 关键字判定（**排除 non-critical**）；raw 全量保留
#                           供交叉核对，无法判定时降级为不写。
#   bmc.sensor.<name>.status  `sensor list` 的传感器状态。name 按 [A-Za-z0-9._:-] 归一
#                           （空格等压成 _）；**只写可判定的状态**（ok/nc/cr/nr/lnr/lcr/
#                           lnc/unc/ucr/unr）；na/ns（未安装/不可读）与离散传感器的 0x0100
#                           不写 —— 写了会把"没装内存"误判成传感器异常。
#   bmc.psu.count           `sdr type "Power Supply"` 的 PSU 传感器行数；解析不出则不写。
#   bmc.psu.redundancy      ok | degraded —— **至少 2 个 PSU** 才判：全部 PSU 状态 ok → ok；
#                           任一非 ok → degraded（这是从 PSU 传感器状态推导的冗余结论，不是 BMC
#                           的冗余模式本身）。只有 1 个 PSU 时**不写**（没有"冗余"可比，
#                           判 ok 等于说"冗余正常" → BMC-003 缺 key 退 SKIP）。
#
# 硬约束（违背即返工）：
#   - **单次运行最多 40 个请求**（SH_BMC_MAX_REQUESTS 可覆盖，仅测试用），
#     **每资源只取一次**，**失败重试 1 次后停止**；
#   - 每个资源一份固定原始输出：mc info / sel elist / sensor list / sdr type "Power Supply"
#     → 正常 4 个请求；
#   - 全部命令走 run_cmd（超时 20 秒，判失败只看 .rc）；
#   - 所有已落盘的 ipmitool 输出都过 sanitize_text（防口令/令牌落盘）；
#   - 只读：不 power on/off/reset、不 sel delete / clear、不 sdr set。

SH_BMC_TIMEOUT=${SH_BMC_TIMEOUT:-20}

_BMC_REQUESTS=0 # 本次运行已发出的请求数（collect_bmc 入口归零）

# _bmc_raw_dir → 原始证据目录（自动创建；不可用则 log_warn 并返回 1）
_bmc_raw_dir() {
  local d=${RAW_DIR:-${SH_TMP:-/tmp}/raw}
  if ! mkdir -p "$d" 2>/dev/null || [ ! -w "$d" ]; then
    log_warn "带内 IPMI 采集跳过：原始证据目录不可用: $d（set RAW_DIR 到可写目录）"
    return 1
  fi
  printf '%s' "$d"
}

# _bmc_evidence <file> [line] → `raw/<file>:<line>`
_bmc_evidence() {
  printf 'raw/%s:%s' "${1-}" "${2:-1}"
}

# _bmc_trim <str> → 去首尾空白与尾部 CR
_bmc_trim() {
  local s=${1-}
  s=${s%$'\r'}
  s=${s#"${s%%[![:space:]]*}"}
  s=${s%"${s##*[![:space:]]}"}
  printf '%s' "$s"
}

# _bmc_rc <outfile> → 读 <outfile>.rc（缺失按 1）
_bmc_rc() {
  local f="${1-}.rc" rc=1
  if [ -r "$f" ]; then
    rc=$(<"$f")
  fi
  printf '%s' "${rc:-1}"
}

# _bmc_add <domain> <key> <value> <evidence> [excerpt]：value 为空不写
_bmc_add() {
  local domain=${1-} key=${2-} value=${3-} evidence=${4-} excerpt=${5:-}
  if [ -z "$value" ]; then
    return 0
  fi
  fact_add "$domain" "$key" "$value" "$evidence" "$excerpt"
}

# _bmc_dump <dumpfile> <text> → 写入后的行号
_bmc_dump() {
  printf '%s\n' "$2" >>"${1-}"
  awk 'END { print NR }' "${1-}"
}

# _bmc_note <file> <text>：写说明文件（不可用/无数据源的 raw 侧留痕）
_bmc_note() {
  printf '%s\n' "${2-}" >"${1-}"
}

# _bmc_line <file> <n> → 第 n 行的原文（去首尾空白）
_bmc_line() {
  _bmc_trim "$(awk -v n="${2-}" 'NR == n { print; exit }' "${1-}" 2>/dev/null)"
}

# _bmc_request <outfile> <cmd...>：发 1 个请求（受硬上限约束），输出过 sanitize_text 后落盘
#   返回 0 = 已发出；1 = 已达上限未发出
_bmc_request() {
  local out=${1-}
  shift
  local cap=${SH_BMC_MAX_REQUESTS:-40}
  local tmp="$out.tmp" rc

  if [ "$_BMC_REQUESTS" -ge "$cap" ]; then
    log_warn "BMC 请求数已达上限（$cap），停止后续请求（硬上限：单次运行最多 $cap 个）"
    return 1
  fi
  _BMC_REQUESTS=$((_BMC_REQUESTS + 1))

  run_cmd "$SH_BMC_TIMEOUT" "$tmp" "$@"
  rc=$(_bmc_rc "$tmp")
  # 脱敏后再落盘：BMC 账号/令牌即便出现在输出里也不进 raw
  if [ -s "$tmp" ]; then
    sanitize_text <"$tmp" >"$out"
  else
    : >"$out"
  fi
  printf '%s\n' "$rc" >"$out.rc"
  rm -f "$tmp" "$tmp.rc"
  return 0
}

# _bmc_fetch <outfile> <cmd...>：请求 + 失败重试 1 次即停
#   返回 0 = 成功；1 = 重试后仍失败；2 = 因请求上限未能发出
_bmc_fetch() {
  local out=${1-}
  shift
  local attempt=0

  while [ "$attempt" -lt 2 ]; do
    attempt=$((attempt + 1))
    if ! _bmc_request "$out" "$@"; then
      return 2
    fi
    if [ "$(_bmc_rc "$out")" = 0 ]; then
      return 0
    fi
  done
  return 1
}

# _bmc_sel：sel elist → bmc.sel.critical.count
_bmc_sel() {
  local raw=${1-}
  local out="$raw/bmc-sel-elist.txt"
  local dump="$raw/bmc-sel-summary.txt"
  local rc c total first ln

  _bmc_fetch "$out" ipmitool sel elist
  rc=$?
  if [ "$rc" != 0 ]; then
    if [ "$rc" = 2 ]; then
      _bmc_note "$raw/bmc-sel-skip.txt" "BMC 请求数已达上限 → 未采 bmc.sel.critical.count（SKIP，不是 0 条）"
    else
      _bmc_note "$raw/bmc-sel-skip.txt" \
        "ipmitool sel elist 失败（rc=$(_bmc_rc "$out")，已重试 1 次）→ 未采 bmc.sel.critical.count（SKIP，不是 0 条）"
      log_warn "SEL 未采到（sel elist，rc=$(_bmc_rc "$out")）→ 不写 bmc.sel.critical.count"
    fi
    return 0
  fi

  total=$(awk '/\|/ { n++ } END { print n + 0 }' "$out")
  # 排除 non-critical / noncritical：它们不是 critical 事件
  c=$(awk 'tolower($0) ~ /(^|[^[:alnum:]_-])critical/ && /\|/ { n++ } END { print n + 0 }' "$out")
  first=$(awk 'tolower($0) ~ /(^|[^[:alnum:]_-])critical/ && /\|/ { print NR; exit }' "$out")

  if [ "$c" -gt 0 ] && [ -n "$first" ]; then
    _bmc_add bmc bmc.sel.critical.count "$c" "$(_bmc_evidence bmc-sel-elist.txt "$first")" \
      "SEL 条目 $total 条，Critical 命中 $c 条"
    return 0
  fi
  ln=$(_bmc_dump "$dump" "sel.critical.count = 0（SEL 条目 $total 条，无 Critical 关键字）")
  _bmc_add bmc bmc.sel.critical.count 0 "$(_bmc_evidence bmc-sel-summary.txt "$ln")" \
    "SEL 条目 $total 条，无 Critical"
}

# _bmc_sensors：sensor list → bmc.sensor.<name>.status（只写可判定的状态）
_bmc_sensors() {
  local raw=${1-}
  local out="$raw/bmc-sensor-list.txt"
  local rc parsed skipped nr key status name

  _bmc_fetch "$out" ipmitool sensor list
  rc=$?
  if [ "$rc" != 0 ]; then
    if [ "$rc" = 2 ]; then
      _bmc_note "$raw/bmc-sensors-skip.txt" "BMC 请求数已达上限 → 未采 bmc.sensor.*（SKIP）"
    else
      _bmc_note "$raw/bmc-sensors-skip.txt" \
        "ipmitool sensor list 失败（rc=$(_bmc_rc "$out")，已重试 1 次）→ 未采 bmc.sensor.*（SKIP）"
      log_warn "传感器未采到（sensor list，rc=$(_bmc_rc "$out")）→ 不写 bmc.sensor.*"
    fi
    return 0
  fi

  parsed=$(awk -F'|' '
    NF >= 4 {
      name = $1
      status = $4
      sub(/^[[:space:]]+/, "", name)
      sub(/[[:space:]]+$/, "", name)
      sub(/^[[:space:]]+/, "", status)
      sub(/[[:space:]]+$/, "", status)
      if (name == "") next
      if (status !~ /^(ok|nc|cr|nr|lnr|lcr|lnc|unc|ucr|unr)$/) next
      key = name
      gsub(/[^A-Za-z0-9._:-]/, "_", key)
      if (key in seen) next
      seen[key] = 1
      printf "%d\t%s\t%s\t%s\n", NR, key, status, name
    }
  ' "$out")

  skipped=$(awk -F'|' '
    NF >= 4 {
      status = $4
      sub(/^[[:space:]]+/, "", status)
      sub(/[[:space:]]+$/, "", status)
      if (status !~ /^(ok|nc|cr|nr|lnr|lcr|lnc|unc|ucr|unr)$/) n++
    }
    END { print n + 0 }
  ' "$out")

  if [ -z "$parsed" ]; then
    _bmc_note "$raw/bmc-sensors-skip.txt" \
      "sensor list 没有可判定的状态行（全是 na/ns 或离散传感器，共 $skipped 条）→ 未采 bmc.sensor.*"
    log_info "sensor list 未解析出可判定的传感器状态 → 不写 bmc.sensor.*"
    return 0
  fi

  if [ "${skipped:-0}" -gt 0 ]; then
    _bmc_note "$raw/bmc-sensors-skipped.txt" \
      "$skipped 条传感器状态为 na/ns 或离散值（如 0x0100），无法判定为 ok/异常，未写 fact；原文见 bmc-sensor-list.txt"
  fi

  while IFS=$'\t' read -r nr key status name; do
    [ -n "${key:-}" ] || continue
    _bmc_add bmc "bmc.sensor.$key.status" "$status" \
      "$(_bmc_evidence bmc-sensor-list.txt "$nr")" "$name = $status"
  done <<<"$parsed"
}

# _bmc_psu：sdr type "Power Supply" → bmc.psu.count / bmc.psu.redundancy
_bmc_psu() {
  local raw=${1-}
  local out="$raw/bmc-sdr-psu.txt"
  local dump="$raw/bmc-psu-summary.txt"
  local rc parsed count red first_bad ln evidence excerpt

  _bmc_fetch "$out" ipmitool sdr type "Power Supply"
  rc=$?
  if [ "$rc" != 0 ]; then
    if [ "$rc" = 2 ]; then
      _bmc_note "$raw/bmc-psu-skip.txt" "BMC 请求数已达上限 → 未采 bmc.psu.*（SKIP，不是 0 个 PSU）"
    else
      _bmc_note "$raw/bmc-psu-skip.txt" \
        "ipmitool sdr type \"Power Supply\" 失败（rc=$(_bmc_rc "$out")，已重试 1 次）→ 未采 bmc.psu.*（SKIP，不是 0 个 PSU）"
      log_warn "PSU 未采到（sdr type \"Power Supply\"，rc=$(_bmc_rc "$out")）→ 不写 bmc.psu.*"
    fi
    return 0
  fi

  parsed=$(awk -F'|' '
    NF >= 4 {
      name = $1
      status = $3
      sub(/^[[:space:]]+/, "", name)
      sub(/[[:space:]]+$/, "", name)
      sub(/^[[:space:]]+/, "", status)
      sub(/[[:space:]]+$/, "", status)
      if (name == "") next
      if (status !~ /^(ok|nc|cr|nr|lnr|lcr|lnc|unc|ucr|unr)$/) next
      printf "%d\t%s\t%s\n", NR, name, status
    }
  ' "$out")

  count=0
  red=ok
  first_bad=''
  if [ -n "$parsed" ]; then
    count=$(printf '%s\n' "$parsed" | awk 'END { print NR + 0 }')
    first_bad=$(printf '%s\n' "$parsed" | awk -F'\t' '$3 != "ok" { print $1; exit }')
    if [ -n "$first_bad" ]; then
      red=degraded
    fi
  fi

  if [ "$count" -eq 0 ]; then
    _bmc_note "$raw/bmc-psu-skip.txt" \
      "sdr type \"Power Supply\" 无可用 PSU 行（该 BMC 未暴露 Power Supply 传感器类型）→ 未采 bmc.psu.*（不写假 0）"
    log_info "未从 SDR 取到 PSU 行 → 不写 bmc.psu.count / bmc.psu.redundancy"
    return 0
  fi

  ln=$(_bmc_dump "$dump" "psu.count = $count")
  _bmc_add bmc bmc.psu.count "$count" "$(_bmc_evidence bmc-psu-summary.txt "$ln")" \
    "PSU 传感器 $count 个"

  # 只有 1 个 PSU：不存在"冗余"，判 ok 就是"冗余正常"的假绿 → 不写 bmc.psu.redundancy
  if [ "$count" -lt 2 ]; then
    _bmc_note "$raw/bmc-psu-single.txt" \
      "仅 1 个 PSU（sdr type \"Power Supply\" 只识别到 1 行），无可比冗余 → 未写 bmc.psu.redundancy（BMC-003 退 SKIP，不当成冗余正常）"
    log_info "仅识别到 1 个 PSU → 不写 bmc.psu.redundancy（BMC-003 退 SKIP）"
    return 0
  fi

  if [ "$red" = degraded ]; then
    evidence=$(_bmc_evidence bmc-sdr-psu.txt "$first_bad")
    excerpt=$(_bmc_line "$out" "$first_bad")
  else
    ln=$(_bmc_dump "$dump" "psu.redundancy = $red（全部 PSU 状态 ok）")
    evidence=$(_bmc_evidence bmc-psu-summary.txt "$ln")
    excerpt="全部 PSU 状态 ok"
  fi
  _bmc_add bmc bmc.psu.redundancy "$red" "$evidence" "$excerpt"
}

# collect_bmc：带内 IPMI 域全部 fact
collect_bmc() {
  local raw out rc ln

  _BMC_REQUESTS=0

  if [ -z "${FACTS_DIR:-}" ]; then
    log_err "FACTS_DIR 未设置，无法采集带内 IPMI 域"
    return 1
  fi

  if ! raw=$(_bmc_raw_dir); then
    log_warn "collect_bmc 中止：没有可写的原始证据目录，未产出任何 bmc fact"
    return 1
  fi
  if [ -z "${RAW_DIR:-}" ]; then
    log_warn "RAW_DIR 未设置，原始证据落 $raw；编排层请 export RAW_DIR=<run>/raw"
  fi

  if [ -f "$FACTS_DIR/bmc.tsv" ]; then
    rm -f "$FACTS_DIR/bmc.tsv"
  fi

  # 1) 无带内 IPMI 通道：直接 available=no，一个传感器 key 都不写
  if [ ! -e "$SH_ROOT/dev/ipmi0" ]; then
    _bmc_note "$raw/bmc-ipmi-absent.txt" \
      "/dev/ipmi0 不存在 → 本机没有带内 IPMI 通道；bmc.available=no（SKIP，不是 FAIL）。请用 Windows 侧 Collect-Bmc.ps1 做带外采集。"
    log_info "无 /dev/ipmi0 → 带内 IPMI 未采集（bmc.available=no，不写任何传感器/SEL/PSU fact）"
    _bmc_add bmc bmc.available no "$(_bmc_evidence bmc-ipmi-absent.txt 1)" "/dev/ipmi0 不存在"
    return 0
  fi

  # 2) 有设备节点但没工具：同样是"采不到"，不是"BMC 一切正常"
  if ! have ipmitool; then
    _bmc_note "$raw/bmc-ipmitool-missing.txt" \
      "/dev/ipmi0 存在，但 ipmitool 不在 PATH 中 → 带内 IPMI 无法采集；bmc.available=no（SKIP，不是 FAIL）。装 ipmitool 后重跑，或改用 Windows 侧带外采集。"
    log_warn "/dev/ipmi0 存在但 ipmitool 不可用 → bmc.available=no（不写任何传感器/SEL/PSU fact）"
    _bmc_add bmc bmc.available no "$(_bmc_evidence bmc-ipmitool-missing.txt 1)" "ipmitool 不在 PATH 中"
    return 0
  fi

  # 3) 探活：mc info 失败重试一次即停，后续请求全部放弃
  out="$raw/bmc-mc-info.txt"
  _bmc_fetch "$out" ipmitool mc info
  rc=$?
  if [ "$rc" != 0 ]; then
    _bmc_note "$raw/bmc-unreachable.txt" \
      "ipmitool mc info 失败（rc=$(_bmc_rc "$out")，已重试 1 次）→ 带内 IPMI 通道不可用；bmc.available=no，后续 SEL/传感器/PSU 请求全部放弃。"
    log_warn "ipmitool mc info 失败（rc=$(_bmc_rc "$out")，已重试 1 次）→ bmc.available=no，停止后续 BMC 请求"
    _bmc_add bmc bmc.available no "$(_bmc_evidence bmc-unreachable.txt 1)" \
      "mc info 失败 rc=$(_bmc_rc "$out")"
    return 0
  fi

  ln=$(awk 'NF { print NR; exit }' "$out")
  [ -n "$ln" ] || ln=1
  _bmc_add bmc bmc.available yes "$(_bmc_evidence bmc-mc-info.txt "$ln")" "$(_bmc_line "$out" "$ln")"

  _bmc_sel "$raw"
  _bmc_sensors "$raw"
  _bmc_psu "$raw"

  return 0
}
