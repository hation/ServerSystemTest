#!/usr/bin/env bash
# L2 内存 / RAS / PCIe 采集（设计 §6 L2 / 计划 Task 3）
#
# 契约（Task 3）：
#   collect_ras    无参数；写 facts 域 `ras`（EDAC 计数器 + dmesg 错误签名）；恒返回 0
#   collect_pcie   无参数；写 facts 域 `pci`（设备清单/驱动/链路/槽位/BAR）；恒返回 0
#
# ras key（dmesg 不可得时 dmesg 那组整组不写，由规则层退 SKIP）：
#   ras.edac.mc<N>.ce      /sys/devices/system/edac/mc/mc<N>/ce_count
#   ras.edac.mc<N>.ue      /sys/devices/system/edac/mc/mc<N>/ue_count
#   ras.mce.count          dmesg 里**真正的** MCE 错误行数（启动横幅不计，口径见下）
#   ras.aer.fatal.count    dmesg 命中 `severity=Fatal` / `AER: ... Fatal` 的行数
#   dmesg.mlx5.health_fatal  mlx5 健康类致命签名存在标志（1/0）
#   dmesg.oom.count        dmesg 命中 `Out of memory:` / `oom-kill:` 的行数
#   dmesg 来源优先级：`dmesg -T`（经 run_cmd）→ 失败/为空则 read_sys /var/log/dmesg → 都没有则不写。
#   命中行号写进 evidence，指到 raw 文件里的真实行号，便于现场回溯。
#
# pci key：
#   pci.<vendor:device>.count     同一 vendor:device 的设备数量
#   pci.<vendor:device>.driver    `Kernel driver in use`（取首个非空）
#   pci.<bdf>.link_speed          lspci -vv `LnkSta: Speed ...` 原样（如 2.5GT/s、16GT/s）
#   pci.<bdf>.link_width          同上 `Width ...` 原样（如 x1、x16）
#   pci.<bdf>.presence_detected   槽位/设备状态里出现 `PresDet+` / `PrsDet+` → 1
#   pci.<bdf>.downstream_empty    桥的 secondary bus 上没有任何已知 BDF → 1（"空桥"/链路没起来）
#                                 比对键是 `domain:bus`（多 PCI segment 的机器上 domain 必须带，见口径）
#   pci.bar.no_space.count        dmesg 里 BAR 分配失败的行数（lspci 不打印这类文本，只能取自 dmesg）
#
# 判定口径（写死，改需评审）：
#   - 空桥只看桥的 **secondary bus**：直连设备必然落在 secondary bus 上，secondary 为空即下游为空；
#     subordinate 区段更深的总线由嵌套桥自己的 secondary 覆盖，不必在这里展开。
#   - 空桥的"已知 BDF"与 secondary 的比对**必须带 PCI domain**（键 `domain:bus`，两段都归一化成十进制）：
#     多 PCI segment 的机器上 `0001:02:xx` 的存在不能被当成 `0000` 域 bus 2 已知，否则 `0000` 域里
#     真正的空桥会被漏报（单 domain 机器 domain 恒为 0000，行为不变）。
#   - `PresDet`/`PrsDet` 只会出现在槽位/设备状态字段里，故整块匹配即可，不依赖 pciutils 版本差异。
#   - ras.mce.count 只统计**真正的错误行**，命中以下三族才计入：
#       `machine check`                （Machine Check / machine check exception）
#       `hardware error`               （mce: [Hardware Error]: ...）
#       `mce:.*(error|bank [0-9]+|corrected|uncorrected)`
#     并显式排除以下已知无害信息行（一条一条写明，新增排除必须同步改这里和 _ras_dmesg 的注释）：
#       `supports .* banks`           —— `mce: CPU supports 22 MCE banks`：启动横幅，复数 banks 是"能力"
#       `thermal monitoring enabled`  —— `mce: CPU0: Thermal monitoring enabled`：温度监控能力
#       `notifier`                    —— MCE Notifier 注册通知
#       `mce:.* disabled`             —— 内核/BIOS 显式关闭 MCE 的提示
#     否则健康机器上这些行会让计数恒 >0，规则层全线误报。
#   - pci.bar.no_space.count 由 PCIe 采集写，但数据只能来自 dmesg（`lspci -vv` 里没有这个文本）：
#     命中三类内核 BAR 分配失败签名之一的行数 ——
#       `no space for`       （`pci 0000:00:1c.0: BAR 9: no space for [mem size 0x...]`）
#       `failed to assign`   （`pci 0000:03:00.0: BAR 1: failed to assign [mem size 0x...]`）
#       `bar <n> ... failed` （`BAR 0: assign failed`，兜住不同内核版本的措辞）
#     dmesg 不可得 → 不写（规则层 SKIP），绝不写 0 冒充"没有 BAR 分配失败"。
#
# 约束：系统文件一律 read_sys、外部命令一律 run_cmd；命令缺失/失败只跳过对应 key，不写 unknown。

SH_RAS_TIMEOUT=${SH_RAS_TIMEOUT:-20}
SH_PCIE_TIMEOUT=${SH_PCIE_TIMEOUT:-30}

# collect_pcie 内部的"同一 key 只写一行"去重集合
_RAS_PCI_SEEN=' '

# _ras_raw_dir → 原始证据目录（自动创建；不可用时 log_warn 并返回 1）
_ras_raw_dir() {
  local d=${RAW_DIR:-${SH_TMP:-/tmp}/raw}
  if ! mkdir -p "$d" 2>/dev/null || [ ! -w "$d" ]; then
    log_warn "RAS/PCIe 采集跳过：原始证据目录不可用: $d（set RAW_DIR 到可写目录）"
    return 1
  fi
  printf '%s' "$d"
}

# _ras_evidence <rawfile> [line] → `raw/<file>:<line>`
_ras_evidence() {
  printf 'raw/%s:%s' "${1-}" "${2:-1}"
}

# _ras_trim <str> → 去掉首尾空白与尾部 CR
_ras_trim() {
  local s=${1-}
  s=${s%$'\r'}
  s=${s#"${s%%[![:space:]]*}"}
  s=${s%"${s##*[![:space:]]}"}
  printf '%s' "$s"
}

# _ras_add <domain> <key> <value> <evidence>：空值不写（"读不到就不写行"）
_ras_add() {
  local domain=${1-} key=${2-} value=${3-} evidence=${4-}
  if [ -z "$value" ]; then
    return 0
  fi
  fact_add "$domain" "$key" "$value" "$evidence"
}

# _ras_add_once <domain> <key> <value> <evidence>：同一 key 只写第一行
_ras_add_once() {
  local key=${2-}
  case "$_RAS_PCI_SEEN" in
    *" $key "*) return 0 ;;
  esac
  _RAS_PCI_SEEN="$_RAS_PCI_SEEN$key "
  _ras_add "$@"
}

# _ras_sys <raw> <domain> <key> <abs_path> <rawfile>：read_sys 整份落 raw 作证据
#   取第一条非空行作 value；读不到（文件不存在/空）则不写
_ras_sys() {
  local raw=${1-} domain=${2-} key=${3-} path=${4-} file=${5-} line value
  if ! read_sys "$path" >"$raw/$file" 2>/dev/null; then
    rm -f "$raw/$file"
    return 0
  fi
  line=$(awk 'NF { print NR; exit }' "$raw/$file")
  if [ -z "$line" ]; then
    rm -f "$raw/$file"
    return 0
  fi
  value=$(_ras_trim "$(awk -v n="$line" 'NR == n { print; exit }' "$raw/$file")")
  _ras_add "$domain" "$key" "$value" "$(_ras_evidence "$file" "$line")"
}

# _ras_bus_dec <hex> → 十进制总线号（大小写不敏感；非法输入返回 1）
_ras_bus_dec() {
  local h=${1-}
  h=${h,,}
  case "$h" in
    '' | *[!0-9a-f]*) return 1 ;;
  esac
  printf '%d' "$((16#$h))"
}

# _ras_edac：遍历 /sys/devices/system/edac/mc/mc<N>，写 ce/ue 计数
#   用 glob 枚举目录（内容仍经 read_sys 读），支持多路多内存控制器
_ras_edac() {
  local raw=${1-} d name base
  for d in "$SH_ROOT"/sys/devices/system/edac/mc/mc*; do
    [ -d "$d" ] || continue
    name=${d##*/}
    case "$name" in
      mc[0-9]*) ;;
      *) continue ;;
    esac
    base="/sys/devices/system/edac/mc/$name"
    _ras_sys "$raw" ras "ras.edac.$name.ce" "$base/ce_count" "collect-ras-edac-$name-ce_count.txt"
    _ras_sys "$raw" ras "ras.edac.$name.ue" "$base/ue_count" "collect-ras-edac-$name-ue_count.txt"
  done
}

# _ras_dmesg_fetch <raw> → dmesg 原始证据文件的绝对路径（不可得时什么都不输出）
#   来源优先级：`dmesg -T`（经 run_cmd）→ 失败/为空则 read_sys /var/log/dmesg。
#   ras 的错误签名与 pci.bar.no_space 共用这一份证据，所以单独成函数，避免两处各自取一遍。
_ras_dmesg_fetch() {
  local raw=${1-} file=collect-dmesg.txt out rc
  out="$raw/$file"
  rc=1

  if have dmesg; then
    run_cmd "$SH_RAS_TIMEOUT" "$out" dmesg -T
    if [ -r "$out.rc" ]; then
      rc=$(<"$out.rc")
    fi
  fi

  if [ "${rc:-1}" != 0 ] || [ ! -s "$out" ]; then
    # 无 dmesg 命令 / 非 root / 内核禁 dmesg：退 /var/log/dmesg（真实行号语义不变）
    if ! read_sys /var/log/dmesg >"$out" 2>/dev/null || [ ! -s "$out" ]; then
      rm -f "$out"
      log_warn 'dmesg 不可得（dmesg 命令失败且无 /var/log/dmesg）：跳过依赖 dmesg 的 key（规则层退 SKIP）'
      return 0
    fi
  fi

  printf '%s' "$out"
}

# _ras_dmesg：取 dmesg（命令优先，文件回退）→ 一次流式扫描出四组签名计数
_ras_dmesg() {
  local raw=${1-} out file parsed sig cnt ln flag

  out=$(_ras_dmesg_fetch "$raw")
  [ -n "$out" ] || return 0
  file=${out##*/}

  # 一次扫描：只统计、只记首个命中行号，不把整份 dmesg 搬进 shell 变量
  parsed=$(awk '
    # 只认真正的 MCE 错误行。排除模式（与文件头注释一一对应）：
    #   supports .* banks          启动横幅     mce: CPU supports 22 MCE banks
    #   thermal monitoring enabled 温度监控能力 mce: CPU0: Thermal monitoring enabled
    #   notifier                   MCE Notifier 注册通知
    #   mce:.* disabled            内核/BIOS 显式关闭 MCE 的提示
    function is_mce_err(low) {
      if (low ~ /supports .* banks/) return 0
      if (low ~ /thermal monitoring enabled/) return 0
      if (low ~ /notifier/) return 0
      if (low ~ /mce:.* disabled/) return 0
      if (low ~ /machine check/) return 1
      if (low ~ /hardware error/) return 1
      if (low ~ /mce:/ && low ~ /(error|bank [0-9]+|corrected|uncorrected)/) return 1
      return 0
    }
    {
      low = tolower($0)
      if (is_mce_err(low)) { mce++; if (mce_line == 0) { mce_line = NR } }
      if (low ~ /severity=fatal/ || low ~ /aer:.*fatal/) { aer++; if (aer_line == 0) { aer_line = NR } }
      if (low ~ /out of memory:/ || low ~ /oom-kill:/) { oom++; if (oom_line == 0) { oom_line = NR } }
      if (low ~ /mlx5/ && (low ~ /health issue/ || low ~ /fatal error/ || low ~ /high temperature/ || low ~ /synd 0x10/)) {
        mlx++; if (mlx_line == 0) { mlx_line = NR }
      }
    }
    END {
      printf "mce\t%d\t%d\n", mce + 0, mce_line + 0
      printf "aer\t%d\t%d\n", aer + 0, aer_line + 0
      printf "oom\t%d\t%d\n", oom + 0, oom_line + 0
      printf "mlx5\t%d\t%d\n", mlx + 0, mlx_line + 0
    }
  ' "$out")

  local sig cnt ln flag
  while IFS=$'\t' read -r sig cnt ln; do
    [ -n "${sig:-}" ] || continue
    if [ "${ln:-0}" -le 0 ]; then
      ln=1
    fi
    case "$sig" in
      mce) _ras_add ras ras.mce.count "$cnt" "$(_ras_evidence "$file" "$ln")" ;;
      aer) _ras_add ras ras.aer.fatal.count "$cnt" "$(_ras_evidence "$file" "$ln")" ;;
      oom) _ras_add ras dmesg.oom.count "$cnt" "$(_ras_evidence "$file" "$ln")" ;;
      mlx5)
        flag=0
        if [ "${cnt:-0}" -gt 0 ]; then
          flag=1
        fi
        _ras_add ras dmesg.mlx5.health_fatal "$flag" "$(_ras_evidence "$file" "$ln")"
        ;;
    esac
  done <<<"$parsed"
}

# _pcie_bar_no_space <raw>：从 dmesg 数 BAR 分配失败行 → pci.bar.no_space.count
#   lspci -vv 不打印这类文本（内核在 BAR 分配阶段才报），所以只能看 dmesg；
#   签名见文件头（`no space for` / `failed to assign` / `bar <n> ... failed`）。
#   dmesg 不可得时不写该 key（规则层 SKIP），绝不写 0 冒充"没有 BAR 分配失败"。
_pcie_bar_no_space() {
  local raw=${1-} out file info cnt ln

  out=$(_ras_dmesg_fetch "$raw")
  [ -n "$out" ] || return 0
  file=${out##*/}

  info=$(awk '
    {
      low = tolower($0)
      if (low ~ /no space for/ || low ~ /failed to assign/ || low ~ /bar [0-9]+.*failed/) {
        c++
        if (f == 0) { f = NR }
      }
    }
    END { printf "%d\t%d\n", c + 0, f + 0 }
  ' "$out")

  cnt=${info%%$'\t'*}
  ln=${info##*$'\t'}
  if [ "${ln:-0}" -le 0 ]; then
    ln=1
  fi
  _ras_add pci pci.bar.no_space.count "$cnt" "$(_ras_evidence "$file" "$ln")"
}

# collect_ras：EDAC 计数器 + dmesg 错误签名
collect_ras() {
  local raw
  raw=$(_ras_raw_dir) || return 0
  _ras_edac "$raw"
  _ras_dmesg "$raw"
  return 0
}

# collect_pcie：设备清单/驱动/链路/槽位/空桥/BAR
collect_pcie() {
  local raw dni vv file_dni=collect-pcie-dnnk.txt file_vv=collect-pcie-vv.txt rc
  raw=$(_ras_raw_dir) || return 0
  dni="$raw/$file_dni"
  vv="$raw/$file_vv"

  if ! have lspci; then
    log_warn 'lspci 不存在：跳过 PCIe 采集（pci 域 key 全部不写，规则层退 SKIP）'
    return 0
  fi

  # 1) 设备清单：bdf / vendor:device / 驱动 in use
  run_cmd "$SH_PCIE_TIMEOUT" "$dni" lspci -Dnnk
  rc=1
  if [ -r "$dni.rc" ]; then
    rc=$(<"$dni.rc")
  fi
  if [ "${rc:-1}" != 0 ] || [ ! -s "$dni" ]; then
    log_warn "lspci -Dnnk 失败（rc=${rc:-1}）：跳过 PCIe 采集（pci 域 key 全部不写）"
    return 0
  fi

  local dev_recs tag f1 f2 f3 domhex bushex domdec busdec secdec known=' '
  dev_recs=$(awk '
    /^[0-9a-fA-F][0-9a-fA-F]*:[0-9a-fA-F][0-9a-fA-F]*:[0-9a-fA-F][0-9a-fA-F]*\.[0-9a-fA-F]+/ {
      cur = $1
      dom = cur
      sub(/:.*$/, "", dom)
      bus = cur
      sub(/^[^:]*:/, "", bus)
      sub(/:.*$/, "", bus)
      curid = ""
      if (match($0, /\[[0-9a-fA-F]+:[0-9a-fA-F]+\]/)) {
        curid = substr($0, RSTART + 1, RLENGTH - 2)
        cnt[curid]++
        if (!(curid in cntline)) { cntline[curid] = NR }
      }
      # 已知 BDF 的键带 domain（多 PCI segment 时不能把别的域的 bus 当成自己的）
      buskey = dom ":" bus
      if (!(buskey in busline)) { busline[buskey] = 1 }
      next
    }
    /^[[:space:]]+Kernel driver in use:/ {
      if (curid == "") { next }
      drv = $0
      sub(/^[^:]*:/, "", drv)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", drv)
      if (drv != "" && !(curid in drvid)) {
        drvid[curid] = drv
        drvline[curid] = NR
      }
    }
    END {
      for (id in cnt) { printf "C\t%s\t%d\t%d\n", id, cnt[id], cntline[id] }
      for (id in drvid) { printf "R\t%s\t%s\t%d\n", id, drvid[id], drvline[id] }
      for (bus in busline) { printf "B\t%s\n", bus }
    }
  ' "$dni")

  while IFS=$'\t' read -r tag f1 f2 f3; do
    [ -n "${tag:-}" ] || continue
    case "$tag" in
      C) _ras_add pci "pci.$f1.count" "$f2" "$(_ras_evidence "$file_dni" "${f3:-1}")" ;;
      R) _ras_add pci "pci.$f1.driver" "$f2" "$(_ras_evidence "$file_dni" "${f3:-1}")" ;;
      B)
        # 已知 BDF 键恒为 `domain:bus`（两段都归一化成十进制）：多 PCI segment 的机器上
        # `0001:02:xx` 不能被当成 `0000` 域 bus 2 已知，否则 0000 域的空桥会漏报。
        domhex=${f1%%:*}
        bushex=${f1##*:}
        if ! domdec=$(_ras_bus_dec "$domhex"); then
          continue
        fi
        if ! busdec=$(_ras_bus_dec "$bushex"); then
          continue
        fi
        known="$known$domdec:$busdec "
        ;;
    esac
  done <<<"$dev_recs"

  # 2) 详细状态：Bus(secondary) / LnkSta / PresDet
  run_cmd "$SH_PCIE_TIMEOUT" "$vv" lspci -vv
  rc=1
  if [ -r "$vv.rc" ]; then
    rc=$(<"$vv.rc")
  fi
  if [ "${rc:-1}" != 0 ] || [ ! -s "$vv" ]; then
    log_warn "lspci -vv 失败（rc=${rc:-1}）：跳过链路/槽位/BAR（设备计数已采）"
    return 0
  fi

  _RAS_PCI_SEEN=' '
  local det_recs t
  det_recs=$(awk '
    /^[0-9a-fA-F][0-9a-fA-F]*:[0-9a-fA-F][0-9a-fA-F]*:[0-9a-fA-F][0-9a-fA-F]*\.[0-9a-fA-F]+/ { cur = $1; next }
    cur == "" { next }
    /^[[:space:]]+Bus:.*secondary=/ {
      if (match($0, /secondary=[0-9a-fA-F]+/)) {
        printf "B\t%s\t%s\t%d\n", cur, substr($0, RSTART + 10, RLENGTH - 10), NR
      }
      next
    }
    /^[[:space:]]+LnkSta:/ {
      if (match($0, /Speed [^ ,]+/)) {
        v = substr($0, RSTART + 6, RLENGTH - 6)
        if (v !~ /^[Uu]nknown/) { printf "S\t%s\t%s\t%d\n", cur, v, NR }
      }
      if (match($0, /Width [^ ,]+/)) {
        v = substr($0, RSTART + 6, RLENGTH - 6)
        if (v !~ /^[Uu]nknown/) { printf "W\t%s\t%s\t%d\n", cur, v, NR }
      }
      next
    }
    /PresDet\+/ { printf "P\t%s\t%d\n", cur, NR; next }
    /PrsDet\+/ { printf "P\t%s\t%d\n", cur, NR }
  ' "$vv")

  while IFS=$'\t' read -r t f1 f2 f3; do
    [ -n "${t:-}" ] || continue
    case "$t" in
      S) _ras_add_once pci "pci.$f1.link_speed" "$f2" "$(_ras_evidence "$file_vv" "${f3:-1}")" ;;
      W) _ras_add_once pci "pci.$f1.link_width" "$f2" "$(_ras_evidence "$file_vv" "${f3:-1}")" ;;
      P) _ras_add_once pci "pci.$f1.presence_detected" 1 "$(_ras_evidence "$file_vv" "${f2:-1}")" ;;
      B)
        # secondary 是 hex；domain 取自当前 BDF —— 比对键必须是 `domain:secondary`
        domhex=${f1%%:*}
        if ! domdec=$(_ras_bus_dec "$domhex"); then
          continue
        fi
        if ! secdec=$(_ras_bus_dec "$f2"); then
          continue
        fi
        case "$known" in
          *" $domdec:$secdec "*) ;;
          *) _ras_add_once pci "pci.$f1.downstream_empty" 1 "$(_ras_evidence "$file_vv" "${f3:-1}")" ;;
        esac
        ;;
    esac
  done <<<"$det_recs"

  # 3) BAR 分配失败痕迹：只能取自 dmesg（lspci 不打印这类文本），dmesg 不可得则整条不写
  _pcie_bar_no_space "$raw"

  return 0
}
