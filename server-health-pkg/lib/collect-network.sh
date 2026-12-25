#!/usr/bin/env bash
# 网络与链路采集（设计 §4.5 / 计划 Task 5）—— 本包里最重的采集器
#
# 契约：collect_network <fast|full>（无返回值要求）
#   写 $FACTS_DIR 下的 net.tsv 与 nic.tsv（5 列，见 lib/facts.sh），
#   原始证据落 ${RAW_DIR:-$SH_TMP/raw}，evidence 写 `raw/<file>:<line>`（行号指向真实命中的那一行）。
#
# net.<if>.*（if = /sys/class/net 下除 lo 外的网口，按名字字典序）
#   operstate                /sys/class/net/<if>/operstate；不可读时退到 `ip -br link` 的状态列
#   carrier                  /sys/class/net/<if>/carrier（管理 down 时内核返回 EINVAL → 不写）
#   admin_up                 `ip -br link` 的 <...> 标志里有 UP 令牌 → yes，有标志但无 UP → no；
#                            没有标志块（老 iproute2 / ip 缺失）时退到 /sys/class/net/<if>/flags 的 IFF_UP
#   speed_mb                 /sys/class/net/<if>/speed（链路 down 时内核给负值 → 不写）
#   bdf                      readlink -f /sys/class/net/<if>/device 的末段（非 PCI 网口 → 不写）
#   role                     默认路由出口 → mgmt；有地址但不是默认出口 → data；都判不出 → 不写
#   crc_err / symbol_err / link_down_events / tx_discard    full：ethtool -S 归一化（见下）
#   module.vendor / module.rx_power_dbm / module.temp_c / module.alarm   full：ethtool -m
# nic.<bdf>.*
#   driver                   fast：/sys/bus/pci/devices/<bdf>/uevent 的 DRIVER=，取不到再退 ethtool -i
#   netdev_count             fast：该 BDF 下的 netdev 个数；sysfs PCI 里的以太网设备（class 0x0200）
#                            即使没有 netdev 也写 0 —— "驱动绑定了但没网口"（NET-003）靠这条
# net.route.default.count    fast：`ip route show default` + `ip -6 route show default` 的 default 行数
# net.dns.count              fast：/etc/resolv.conf 的 nameserver 行数
# net.mgmt.method            fast：netplan | nmcli | ifcfg | none
#
# 三种 down 必须分清（不得把管理 down 误判成硬件坏），判据全在上面这些 fact 里：
#   管理 down   ：admin_up=no（operstate 一般也是 down）
#   物理 down   ：admin_up=yes 且 carrier=0（或 operstate=down）
#   L3 未配置   ：carrier=1 但没有 role（无地址且非默认出口），且 net.route.default.count=0
#
# 约束：
#   - 系统文件一律经 read_sys（自动拼 $SH_ROOT），命令一律经 run_cmd（超时 + 退出码入 .rc）
#   - 命令缺失/非零返回（含 124 超时）→ 不写对应 key（规则层退 SKIP），不写 unknown 顶位，
#     也不中断其它采集
#   - `ethtool -S` 的键名各驱动差异极大，按子串 crc / symbol_err / link_down / discard
#     模糊匹配后归一化成固定 key；同类多行求和，一行都匹配不到就不写
#   - `ethtool -m` 逐字段解析，解析不到的字段单独跳过（不整体丢弃）
#   - 大输出（ethtool -S / -m、dmesg）一律落文件后流式 grep/awk，不整段塞进变量
#   - 可重复执行：进入时先清掉上一轮的 net.tsv / nic.tsv
#
# 未覆盖（留给后续任务）：FEC 只落原始证据（FEC 未进冻结 key 清单）、dmesg 的 mlx5
# health/fatal 只落 raw（NET-008 的 key 命名待 Task 7 规则文件定稿）。

SH_NET_TIMEOUT=${SH_NET_TIMEOUT:-10}
SH_NET_FULL_TIMEOUT=${SH_NET_FULL_TIMEOUT:-20}

_NET_IFS=''          # 网口名（换行分隔）
_NET_LINK_PARSED=''  # ip -br link：if\tstate\tadmin_up\tline
_NET_ADDR_PARSED=''  # ip -br addr：if\taddr_count\tline
_NET_DEFDEV=''       # 默认路由出口（第一个 default 行的 dev）
_NET_DEF_COUNT=''    # 默认路由行数（空 = 采不到）
_NET_DEF_EVIDENCE='' # 默认路由计数证据

# _net_raw_dir → 原始证据目录（自动创建；失败时 log_warn 带路径与原因并返回 1）
_net_raw_dir() {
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

# _net_evidence <file> [line] → `raw/<file>:<line>`
_net_evidence() {
  printf 'raw/%s:%s' "${1-}" "${2:-1}"
}

# _net_trim <str> → 去掉首尾空白与尾部 CR
_net_trim() {
  local s=${1-}
  s=${s%$'\r'}
  s=${s#"${s%%[![:space:]]*}"}
  s=${s%"${s##*[![:space:]]}"}
  printf '%s' "$s"
}

# _net_rc <file> → 读 <file>.rc（缺失按 1）
_net_rc() {
  local f=${1-}.rc rc=1
  if [ -r "$f" ]; then
    rc=$(<"$f")
  fi
  printf '%s' "${rc:-1}"
}

# _net_add <domain> <key> <value> <evidence> [excerpt]：value 为空不写（"读不到就不写行"）
_net_add() {
  local domain=${1-} key=${2-} value=${3-} evidence=${4-} excerpt=${5:-}
  if [ -z "$value" ]; then
    return 0
  fi
  fact_add "$domain" "$key" "$value" "$evidence" "$excerpt"
}

# _net_dump <dumpfile> <line-text> → 写入的行号（逐字段证据用；文件本身是派生摘要）
_net_dump() {
  printf '%s\n' "$2" >>"$1"
  awk 'END { print NR }' "$1"
}

# _net_bdf_ok <bdf>：形如 0000:01:00.0
_net_bdf_ok() {
  case "${1-}" in
    [0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f].[0-7])
      return 0
      ;;
    *) return 1 ;;
  esac
}

# _net_link_field <if> <state|admin|line>：从 `ip -br link` 解析结果取值
_net_link_field() {
  local want_if=${1-} field=${2-}
  [ -n "$_NET_LINK_PARSED" ] || return 1
  awk -F'\t' -v i="$want_if" -v f="$field" '
    $1 == i {
      if (f == "state") print $2
      else if (f == "admin") print $3
      else print $4
      found = 1
      exit
    }
    END { exit(found ? 0 : 1) }
  ' <<<"$_NET_LINK_PARSED"
}

# _net_addr_field <if> <count|line>：从 `ip -br addr` 解析结果取值
_net_addr_field() {
  local want_if=${1-} field=${2-}
  [ -n "$_NET_ADDR_PARSED" ] || return 1
  awk -F'\t' -v i="$want_if" -v f="$field" '
    $1 == i {
      print (f == "count" ? $2 : $3)
      found = 1
      exit
    }
    END { exit(found ? 0 : 1) }
  ' <<<"$_NET_ADDR_PARSED"
}

# _net_reset_domains：net / nic 是每轮重采的快照，进入时清掉上一轮
_net_reset_domains() {
  local f
  for f in net nic; do
    if [ -n "${FACTS_DIR:-}" ] && [ -f "$FACTS_DIR/$f.tsv" ]; then
      rm -f "$FACTS_DIR/$f.tsv"
    fi
  done
  return 0
}

# _net_ip_link：`ip -br link` → 每口的 operstate 与"管理是否 UP"
#   UP 判定看 <...> 里的 UP **令牌**（LOWER_UP / NO-CARRIER 不算），
#   这样"管理 up 但没插线"（物理 down）与"管理 down"才分得开。
_net_ip_link() {
  local raw out rc
  raw=$(_net_raw_dir) || return 0
  out="$raw/net-ip-br-link.txt"
  _NET_LINK_PARSED=''
  run_cmd "$SH_NET_TIMEOUT" "$out" ip -br link
  rc=$(_net_rc "$out")
  if [ "$rc" != 0 ]; then
    log_info "ip -br link 不可用（rc=$rc），管理状态改用 /sys/class/net/<if>/flags"
    return 0
  fi
  _NET_LINK_PARSED=$(awk '
    NF == 0 { next }
    {
      flags = ""
      if (match($0, /<[^>]*>/)) {
        flags = substr($0, RSTART + 1, RLENGTH - 2)
      }
      admin = "unknown"
      if (flags != "") {
        admin = "no"
        n = split(flags, tok, ",")
        for (i = 1; i <= n; i++) {
          if (tok[i] == "UP") { admin = "yes" }
        }
      }
      print $1 "\t" $2 "\t" admin "\t" NR
    }
  ' "$out")
}

# _net_ip_addr：`ip -br addr` → 每口地址条数（role 与"未配置 L3"判据用）
_net_ip_addr() {
  local raw out rc
  raw=$(_net_raw_dir) || return 0
  out="$raw/net-ip-br-addr.txt"
  _NET_ADDR_PARSED=''
  run_cmd "$SH_NET_TIMEOUT" "$out" ip -br addr
  rc=$(_net_rc "$out")
  if [ "$rc" != 0 ]; then
    log_info "ip -br addr 不可用（rc=$rc），role 只能按默认路由判"
    return 0
  fi
  _NET_ADDR_PARSED=$(awk '
    NF <= 2 { next }
    { print $1 "\t" (NF - 2) "\t" NR }
  ' "$out")
}

# _net_ip_route：v4/v6 的 default 路由计数 + 默认出口（net.route.default.count / role 依据）
_net_ip_route() {
  local raw out4 out6 rc4 rc6 f c line file
  raw=$(_net_raw_dir) || return 0
  out4="$raw/net-ip-route-default-v4.txt"
  out6="$raw/net-ip-route-default-v6.txt"
  _NET_DEF_COUNT=''
  _NET_DEFDEV=''
  _NET_DEF_EVIDENCE=''

  run_cmd "$SH_NET_TIMEOUT" "$out4" ip route show default
  rc4=$(_net_rc "$out4")
  run_cmd "$SH_NET_TIMEOUT" "$out6" ip -6 route show default
  rc6=$(_net_rc "$out6")
  if [ "$rc4" != 0 ] && [ "$rc6" != 0 ]; then
    log_info "ip route 不可用（v4 rc=$rc4 / v6 rc=$rc6），不写 net.route.default.count"
    return 0
  fi

  c=0
  line=''
  file=''
  for f in "$out4" "$out6"; do
    if [ "$(_net_rc "$f")" != 0 ]; then
      continue
    fi
    c=$((c + $(awk '/^default[[:space:]]/ { n++ } END { print n + 0 }' "$f")))
    if [ -z "$line" ]; then
      line=$(awk '/^default[[:space:]]/ { print NR; exit }' "$f")
      if [ -n "$line" ]; then
        file=${f##*/}
      fi
    fi
  done

  _NET_DEF_COUNT=$c
  if [ -n "$file" ]; then
    _NET_DEF_EVIDENCE=$(_net_evidence "$file" "$line")
    _NET_DEFDEV=$(awk '/^default[[:space:]]/ {
        for (i = 1; i < NF; i++) {
          if ($i == "dev") { print $(i + 1); exit }
        }
      }' "$out4" "$out6")
  else
    # 计数为 0 时两份原始输出都是空的，行号没有落点：另写一份带结论的说明文件作证据，
    # 保证每条 fact 都能回溯（同 detect_env 处理 secure_boot 无结论的做法）。
    printf 'ip route show default / ip -6 route show default 均无 default 行（v4 rc=%s，v6 rc=%s）\n' \
      "$rc4" "$rc6" >"$raw/net-route-default-none.txt"
    _NET_DEF_EVIDENCE=$(_net_evidence net-route-default-none.txt 1)
  fi
  _net_add net net.route.default.count "$_NET_DEF_COUNT" "$_NET_DEF_EVIDENCE" \
    "v4+v6 default 行数=$_NET_DEF_COUNT"
}

# _net_if_facts <if> <raw> <mapfile> <ethtool_i_parsed>：单口的 sysfs/IP facts
_net_if_facts() {
  local ifname=${1-} raw=${2-} map=${3-} i_parsed=${4-}
  local dump="$raw/net-sys-$ifname.txt"
  local v ln rc bdf rl hex drv out

  : >"$dump"

  # operstate：sysfs 优先，读不到退化到 ip -br link 的状态列
  v=''
  if v=$(read_sys "/sys/class/net/$ifname/operstate" 2>/dev/null); then
    v=$(_net_trim "$v")
    if [ -n "$v" ]; then
      ln=$(_net_dump "$dump" "operstate = $v")
      _net_add net "net.$ifname.operstate" "$v" "$(_net_evidence "net-sys-$ifname.txt" "$ln")" "operstate=$v"
    fi
  else
    v=$(_net_link_field "$ifname" state) || v=''
    if [ -n "$v" ]; then
      ln=$(_net_dump "$dump" "operstate = $v (ip -br link；sysfs 不可读)")
      _net_add net "net.$ifname.operstate" "$v" "$(_net_evidence "net-sys-$ifname.txt" "$ln")" "ip -br link=$v"
    fi
  fi

  # carrier：0/1 之外（含读取失败）都不写
  if v=$(read_sys "/sys/class/net/$ifname/carrier" 2>/dev/null); then
    v=$(_net_trim "$v")
    case "$v" in
      0 | 1)
        ln=$(_net_dump "$dump" "carrier = $v")
        _net_add net "net.$ifname.carrier" "$v" "$(_net_evidence "net-sys-$ifname.txt" "$ln")" "carrier=$v"
        ;;
    esac
  fi

  # admin_up：ip 的 UP 令牌优先，没有标志块时退到 sysfs flags 的 IFF_UP(0x1)
  v=$(_net_link_field "$ifname" admin) || v=''
  if [ "$v" = yes ] || [ "$v" = no ]; then
    ln=$(_net_link_field "$ifname" line) || ln=1
    _net_add net "net.$ifname.admin_up" "$v" "$(_net_evidence net-ip-br-link.txt "$ln")" "admin_up=$v"
  elif v=$(read_sys "/sys/class/net/$ifname/flags" 2>/dev/null); then
    v=$(_net_trim "$v")
    hex=${v#0x}
    hex=${hex#0X}
    case "$hex" in
      '' | *[!0-9A-Fa-f]*) ;;
      *)
        if [ "$((16#$hex & 1))" -eq 1 ]; then
          v=yes
        else
          v=no
        fi
        ln=$(_net_dump "$dump" "flags = $hex → IFF_UP=$v")
        _net_add net "net.$ifname.admin_up" "$v" "$(_net_evidence "net-sys-$ifname.txt" "$ln")" "IFF_UP=$v"
        ;;
    esac
  fi

  # speed_mb：链路 down 时内核给 -1（无符号读时是 4294967295），只认正整数
  if v=$(read_sys "/sys/class/net/$ifname/speed" 2>/dev/null); then
    v=$(_net_trim "$v")
    case "$v" in
      '' | *[!0-9]*) ;;
      *)
        if [ "$v" -gt 0 ]; then
          ln=$(_net_dump "$dump" "speed = $v")
          _net_add net "net.$ifname.speed_mb" "$v" "$(_net_evidence "net-sys-$ifname.txt" "$ln")" "speed=${v}Mb"
        fi
        ;;
    esac
  fi

  # bdf：readlink -f <if>/device 末段（软链/目录都成立）
  rl="$raw/net-readlink-$ifname.txt"
  run_cmd "$SH_NET_TIMEOUT" "$rl" readlink -f "$SH_ROOT/sys/class/net/$ifname/device"
  bdf=''
  if [ "$(_net_rc "$rl")" = 0 ]; then
    v=$(_net_trim "$(<"$rl")")
    bdf=${v##*/}
    _net_bdf_ok "$bdf" || bdf=''
  fi
  if [ -n "$bdf" ]; then
    _net_add net "net.$ifname.bdf" "$bdf" "$(_net_evidence "net-readlink-$ifname.txt" 1)" "$bdf"
    printf '%s\t%s\n' "$ifname" "$bdf" >>"$map"
  fi

  # role：默认出口 → mgmt；有地址但非默认出口 → data；都判不出就不写
  if [ -n "${_NET_DEFDEV:-}" ] && [ "$ifname" = "$_NET_DEFDEV" ]; then
    _net_add net "net.$ifname.role" mgmt "${_NET_DEF_EVIDENCE:-$(_net_evidence net-ip-br-link.txt 1)}" \
      "default dev=$ifname"
  else
    ln=$(_net_addr_field "$ifname" line) || ln=''
    if [ -n "$ln" ]; then
      _net_add net "net.$ifname.role" data "$(_net_evidence net-ip-br-addr.txt "$ln")" \
        "有地址但不是默认出口"
    fi
  fi

  # ethtool -i：驱动名（nic.<bdf>.driver 的兜底来源，同时留 raw 供交叉核对）
  out="$raw/net-ethtool-i-$ifname.txt"
  run_cmd "$SH_NET_TIMEOUT" "$out" ethtool -i "$ifname"
  if [ "$(_net_rc "$out")" = 0 ]; then
    drv=$(awk -F': *' '/^[[:space:]]*driver:/ { print $2; exit }' "$out")
    drv=$(_net_trim "$drv")
    if [ -n "$drv" ]; then
      printf '%s\t%s\n' "$ifname" "$drv" >>"$i_parsed"
    fi
  fi
}

# _net_interfaces：枚举 /sys/class/net 下的物理网口（lo 不是网口，排除）
_net_interfaces() {
  local raw map i_parsed d ifname
  raw=$(_net_raw_dir) || return 0
  map="$raw/net-bdf-netdev.txt"
  i_parsed="$raw/net-ethtool-i-parsed.txt"
  : >"$map"
  : >"$i_parsed"
  _NET_IFS=''
  for d in "$SH_ROOT"/sys/class/net/*; do
    [ -d "$d" ] || continue
    ifname=${d##*/}
    if [ "$ifname" = lo ]; then
      continue
    fi
    _NET_IFS="${_NET_IFS:+$_NET_IFS$'\n'}$ifname"
    _net_if_facts "$ifname" "$raw" "$map" "$i_parsed"
  done
}

# _net_nic_facts：BDF 视角的驱动与网口数（NET-003：驱动绑定了但没有 netdev）
_net_nic_facts() {
  local raw map out devdir bdf cls uevent drv count line ev ifname
  local -a bdfs=()
  declare -A seen=()
  raw=$(_net_raw_dir) || return 0
  map="$raw/net-bdf-netdev.txt"
  out="$raw/net-bdf-map.txt"
  : >"$out"

  # 1) sysfs PCI 里的以太网设备（class 0x0200xx）：没生成 netdev 的也在这里
  if [ -d "$SH_ROOT/sys/bus/pci/devices" ]; then
    for devdir in "$SH_ROOT"/sys/bus/pci/devices/*; do
      [ -d "$devdir" ] || continue
      bdf=${devdir##*/}
      _net_bdf_ok "$bdf" || continue
      cls=$(read_sys "/sys/bus/pci/devices/$bdf/class" 2>/dev/null) || continue
      cls=$(_net_trim "$cls")
      case "$cls" in
        0x0200*) ;;
        *) continue ;;
      esac
      if [ -z "${seen[$bdf]:-}" ]; then
        bdfs+=("$bdf")
        seen[$bdf]=1
      fi
    done
  fi

  # 2) netdev→BDF 映射（sysfs PCI 树不完整时兜底）
  if [ -r "$map" ]; then
    while IFS=$'\t' read -r ifname bdf; do
      [ -n "${bdf:-}" ] || continue
      if [ -z "${seen[$bdf]:-}" ]; then
        bdfs+=("$bdf")
        seen[$bdf]=1
      fi
    done <"$map"
  fi

  for bdf in ${bdfs[@]+"${bdfs[@]}"}; do
    count=0
    if [ -r "$map" ]; then
      count=$(awk -F'\t' -v b="$bdf" '$2 == b { n++ } END { print n + 0 }' "$map")
    fi

    drv=''
    if uevent=$(read_sys "/sys/bus/pci/devices/$bdf/uevent" 2>/dev/null); then
      drv=$(printf '%s\n' "$uevent" | awk -F= '$1 == "DRIVER" { print $2; exit }')
      drv=$(_net_trim "$drv")
    fi
    if [ -z "$drv" ] && [ -r "$map" ]; then
      ifname=$(awk -F'\t' -v b="$bdf" '$2 == b { print $1; exit }' "$map")
      if [ -n "$ifname" ] && [ -r "$raw/net-ethtool-i-parsed.txt" ]; then
        drv=$(awk -F'\t' -v i="$ifname" '$1 == i { print $2; exit }' "$raw/net-ethtool-i-parsed.txt")
      fi
    fi

    printf '%s\t%s\t%s\n' "$bdf" "$count" "${drv:--}" >>"$out"
    line=$(awk 'END { print NR }' "$out")
    ev=$(_net_evidence net-bdf-map.txt "$line")
    _net_add nic "nic.$bdf.netdev_count" "$count" "$ev" "netdev=$count driver=${drv:--}"
    _net_add nic "nic.$bdf.driver" "$drv" "$ev" "$drv"
  done
}

# _net_mgmt_method：netplan → nmcli → ifcfg → none
_net_mgmt_method() {
  local raw out f found='' ln
  raw=$(_net_raw_dir) || return 0
  out="$raw/net-mgmt-detect.txt"
  : >"$out"

  for f in "$SH_ROOT"/etc/netplan/*.yaml; do
    [ -f "$f" ] || continue
    printf 'netplan: %s\n' "${f#"$SH_ROOT"}" >>"$out"
    found=netplan
    break
  done

  if [ -z "$found" ] && have nmcli; then
    run_cmd "$SH_NET_TIMEOUT" "$raw/net-nmcli-connections.txt" nmcli -t -f NAME connection show
    if [ "$(_net_rc "$raw/net-nmcli-connections.txt")" = 0 ] && [ -s "$raw/net-nmcli-connections.txt" ]; then
      printf 'nmcli: 存在连接配置（见 net-nmcli-connections.txt）\n' >>"$out"
      found=nmcli
    fi
  fi

  if [ -z "$found" ]; then
    for f in "$SH_ROOT"/etc/sysconfig/network-scripts/ifcfg-*; do
      [ -f "$f" ] || continue
      printf 'ifcfg: %s\n' "${f#"$SH_ROOT"}" >>"$out"
      found=ifcfg
      break
    done
  fi

  if [ -z "$found" ]; then
    printf 'none: 无 netplan yaml / nmcli 连接 / ifcfg 配置\n' >>"$out"
    found=none
  fi

  ln=$(awk 'END { print NR }' "$out")
  _net_add net net.mgmt.method "$found" "$(_net_evidence net-mgmt-detect.txt "$ln")" "$found"
}

# _net_dns：/etc/resolv.conf 的 nameserver 行数（有文件就写，0 也是有效事实）
_net_dns() {
  local raw out c ln
  raw=$(_net_raw_dir) || return 0
  out="$raw/net-resolv-conf.txt"
  read_sys /etc/resolv.conf >"$out" 2>/dev/null || return 0
  c=$(awk '/^[[:space:]]*nameserver[[:space:]]/ { n++ } END { print n + 0 }' "$out")
  ln=$(awk '/^[[:space:]]*nameserver[[:space:]]/ { print NR; exit }' "$out")
  [ -n "$ln" ] || ln=1
  _net_add net net.dns.count "$c" "$(_net_evidence net-resolv-conf.txt "$ln")" "nameserver 行数=$c"
}

# _net_ethtool_stats：full —— ethtool -S 归一化计数器
#   各驱动键名差异极大（rx_crc_errors_phy / rx_crc_errors_symbol_errors / link_down_events_phy …），
#   按子串匹配后归一化；同类多行求和；匹配不到任何行就不写。
_net_ethtool_stats() {
  local raw out ifname parsed cat sum line orig
  raw=$(_net_raw_dir) || return 0
  while IFS= read -r ifname; do
    [ -n "$ifname" ] || continue
    out="$raw/net-ethtool-S-$ifname.txt"
    run_cmd "$SH_NET_FULL_TIMEOUT" "$out" ethtool -S "$ifname"
    if [ "$(_net_rc "$out")" != 0 ]; then
      continue
    fi
    parsed=$(awk '
      NF >= 2 && $1 ~ /^[A-Za-z0-9_.:-]+$/ && $2 ~ /^-?[0-9]+$/ {
        lk = tolower($1)
        cat = ""
        if (lk ~ /crc/) cat = "crc_err"
        else if (lk ~ /symbol_err/) cat = "symbol_err"
        else if (lk ~ /link_down/) cat = "link_down_events"
        else if (lk ~ /discard/ && lk !~ /rx/) cat = "tx_discard"
        if (cat == "") next
        sum[cat] += $2
        if (!(cat in first)) {
          first[cat] = NR
          orig[cat] = $0
        }
      }
      END {
        for (c in sum) {
          print c "\t" sum[c] "\t" first[c] "\t" orig[c]
        }
      }
    ' "$out" | sort)
    while IFS=$'\t' read -r cat sum line orig; do
      [ -n "${cat:-}" ] || continue
      _net_add net "net.$ifname.$cat" "$sum" \
        "$(_net_evidence "net-ethtool-S-$ifname.txt" "${line:-1}")" "$orig"
    done <<<"$parsed"
  done <<<"$_NET_IFS"
}

# _net_ethtool_module：full —— ethtool -m 逐字段解析（vendor / PN / RX power / temp / alarm）
#   解析不到的字段单独跳过；PN 未进冻结 key 清单，作为 vendor 的 excerpt 保留可追溯性。
_net_ethtool_module() {
  local raw out ifname parsed pn field value line
  raw=$(_net_raw_dir) || return 0
  while IFS= read -r ifname; do
    [ -n "$ifname" ] || continue
    out="$raw/net-ethtool-m-$ifname.txt"
    run_cmd "$SH_NET_FULL_TIMEOUT" "$out" ethtool -m "$ifname"
    if [ "$(_net_rc "$out")" != 0 ]; then
      continue
    fi
    parsed=$(awk '
      {
        lk = tolower($0)
        if (vendor == "" && lk ~ /vendor name/) {
          v = $0
          sub(/^[^:]*:[[:space:]]*/, "", v)
          gsub(/[[:space:]]+$/, "", v)
          vendor = v
          vline = NR
        }
        if (pn == "" && lk ~ /vendor pn/) {
          v = $0
          sub(/^[^:]*:[[:space:]]*/, "", v)
          gsub(/[[:space:]]+$/, "", v)
          pn = v
        }
        if (rx == "" && lk ~ /(receiver signal average optical power|rx power)/) {
          v = $0
          sub(/^[^:]*:[[:space:]]*/, "", v)
          if (match(v, /[-+]?[0-9]+(\.[0-9]+)?[[:space:]]*dBm/)) {
            p = substr(v, RSTART, RLENGTH)
            gsub(/[[:space:]]*dBm/, "", p)
            rx = p
            rxline = NR
          } else if (match(v, /[0-9]+(\.[0-9]+)?[[:space:]]*mW/)) {
            p = substr(v, RSTART, RLENGTH)
            gsub(/[[:space:]]*mW/, "", p)
            if (p + 0 > 0) {
              rx = sprintf("%.2f", 10 * log(p + 0) / log(10))
              rxline = NR
            }
          }
        }
        if (temp == "" && lk ~ /module temperature/ && lk ~ /degrees/) {
          v = $0
          sub(/^[^:]*:[[:space:]]*/, "", v)
          if (match(v, /[-+]?[0-9]+(\.[0-9]+)?[[:space:]]*degrees/)) {
            p = substr(v, RSTART, RLENGTH)
            sub(/[[:space:]]*degrees.*$/, "", p)
            temp = p
            templine = NR
          }
        }
        if (lk ~ /(high|low)[[:space:]]+(alarm|warning)/) {
          flags = 1
          if (flagline == 0) flagline = NR
          a = $0
          sub(/^[^:]*:[[:space:]]*/, "", a)
          gsub(/[[:space:]]+$/, "", a)
          if (tolower(a) == "on" && on == 0) {
            on = 1
            online = NR
          }
        }
      }
      END {
        if (vendor != "") print "module.vendor\t" vendor "\t" vline
        if (rx != "") print "module.rx_power_dbm\t" rx "\t" rxline
        if (temp != "") print "module.temp_c\t" temp "\t" templine
        if (on == 1) print "module.alarm\tyes\t" online
        else if (flags == 1) print "module.alarm\tno\t" flagline
        if (pn != "") print "MODULE_PN\t" pn "\t" 0
      }
    ' "$out")
    pn=$(awk -F'\t' '$1 == "MODULE_PN" { print $2; exit }' <<<"$parsed")
    while IFS=$'\t' read -r field value line; do
      [ -n "${field:-}" ] || continue
      if [ "$field" = MODULE_PN ]; then
        continue
      fi
      if [ "$field" = module.vendor ] && [ -n "$pn" ]; then
        _net_add net "net.$ifname.$field" "$value" \
          "$(_net_evidence "net-ethtool-m-$ifname.txt" "${line:-1}")" "Vendor PN=$pn"
      else
        _net_add net "net.$ifname.$field" "$value" \
          "$(_net_evidence "net-ethtool-m-$ifname.txt" "${line:-1}")" "$value"
      fi
    done <<<"$parsed"
  done <<<"$_NET_IFS"
}

# _net_ethtool_fec：full —— 只落原始证据（FEC 未进冻结 key 清单，判定留给规则层/后续任务）
_net_ethtool_fec() {
  local raw out ifname
  raw=$(_net_raw_dir) || return 0
  while IFS= read -r ifname; do
    [ -n "$ifname" ] || continue
    out="$raw/net-ethtool-fec-$ifname.txt"
    run_cmd "$SH_NET_FULL_TIMEOUT" "$out" ethtool --show-fec "$ifname"
  done <<<"$_NET_IFS"
}

# _net_devlink_health：full —— devlink health 快照（只落 raw，不写 fact）
_net_devlink_health() {
  local raw out
  raw=$(_net_raw_dir) || return 0
  have devlink || return 0
  out="$raw/net-devlink-health.txt"
  run_cmd "$SH_NET_FULL_TIMEOUT" "$out" devlink health show
}

# _net_dmesg_mlx5：full —— dmesg 全量落 raw，再流式过滤出 mlx5 行（NET-008 的证据来源）
_net_dmesg_mlx5() {
  local raw out filt rc
  raw=$(_net_raw_dir) || return 0
  out="$raw/net-dmesg.txt"
  filt="$raw/net-dmesg-mlx5.txt"
  run_cmd "$SH_NET_FULL_TIMEOUT" "$out" dmesg
  rc=$(_net_rc "$out")
  if [ "$rc" != 0 ]; then
    log_info "dmesg 不可读（rc=$rc，常见于 kernel.dmesg_restrict=1），跳过 mlx5 日志过滤"
    return 0
  fi
  grep -ai 'mlx5' "$out" >"$filt" || true
}

# collect_network <fast|full>
collect_network() {
  local mode=${1:-fast}
  local raw

  case "$mode" in
    fast | full) ;;
    *)
      log_err "collect_network 需要 fast|full（收到 '$mode'）"
      return 1
      ;;
  esac

  if ! raw=$(_net_raw_dir); then
    log_warn "collect_network 中止：没有可写的原始证据目录，未产出任何 net/nic fact（下游规则将全部退 SKIP，不要当成\"一切正常\"）"
    return 1
  fi
  if [ -z "${RAW_DIR:-}" ]; then
    log_warn "RAW_DIR 未设置，原始证据落 $raw；编排层请 export RAW_DIR=<run>/raw，否则报告里的 raw/ 证据路径没有对应文件"
  fi

  _net_reset_domains
  _net_ip_link
  _net_ip_addr
  _net_ip_route
  _net_interfaces
  _net_nic_facts
  _net_mgmt_method
  _net_dns

  if [ "$mode" = full ]; then
    _net_ethtool_stats
    _net_ethtool_module
    _net_ethtool_fec
    _net_devlink_health
    _net_dmesg_mlx5
  fi

  return 0
}
