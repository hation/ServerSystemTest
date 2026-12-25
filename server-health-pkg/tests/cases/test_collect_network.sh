#!/usr/bin/env bash
# 网络采集用例（计划 Task 5）
#
# 夹具 net-four-down 用四个口分别表达"三种 down"里的每一种 + 一个已配置 L3 的口：
#   ① 管理 down        enp1s0f0np0  无 IFF_UP，carrier 读不到（内核 EINVAL，夹具无该文件）
#   ② 物理 down        enp1s0f1np1  admin up + carrier=0 + operstate=down
#   ③ 有链路但未配 L3  enp2s0f0np0  carrier=1 + operstate=up，但只有 fe80:: 与 169.254.
#   ④ 已配置 L3        enp2s0f1np1  carrier=1 + up + 可路由地址 10.20.30.40/24（非默认出口）
# 真机上"管理 down 且 carrier=0"不可能同时出现（管理 down 时内核读 carrier 返回 EINVAL），
# 所以三种状态必须落在不同的口上，否则夹具只能证明实现没区分它们。
#
# 另一个主诉：一块网卡驱动已绑定但没有生成 netdev（0000:03:00.0，NET-003 的判据）。
# 夹具 root 里 /sys/class/net/<if>/device 是**普通目录**（不是软链，便于在 Windows 上提交），
# readlink -f 会原样返回该路径，末段即 BDF —— 与真实 sysfs（软链）走同一条代码路径。
. "$SH_PKG_DIR/lib/collect-network.sh"

_NET_ORIG_PATH=${_NET_ORIG_PATH:-$PATH}

# _net_isolated_path <tag> → 只含最小 coreutils 的目录（验证"命令缺失不中断采集"）
#   必须用 source 时刻的原始 PATH 找命令：用例会改写 PATH，后一个 testcase 起步时已被收窄。
_net_isolated_path() {
  local tag=${1-}
  local dir="$SH_TMP/iso-net-$tag"
  local c p
  (PATH="$_NET_ORIG_PATH"; rm -rf "$dir")
  (PATH="$_NET_ORIG_PATH"; mkdir -p "$dir")
  for c in timeout setsid bash sh sleep cat mkdir rm rmdir tr date awk grep sed mktemp ls sort head tail tee ln readlink basename dirname; do
    p=$( (PATH="$_NET_ORIG_PATH"; command -v "$c") 2>/dev/null ) || continue
    (PATH="$_NET_ORIG_PATH"; ln -sf "$p" "$dir/$c")
  done
  printf '%s' "$dir"
}

# _net_fake_ip <dir> <body>：生成假 ip —— body 先跑，其余参数透传给 net-four-down 夹具的 ip
#   用来构造"单族路由查询失败"这类夹具 ip 表达不了的场景（ipv6.disable=1 / 裁剪 rootfs）。
_net_fake_ip() {
  local dir=${1-}
  local body=${2-}
  (PATH="$_NET_ORIG_PATH"; rm -rf "$dir"; mkdir -p "$dir")
  {
    printf '#!/usr/bin/env bash\n'
    printf '%s\n' "$body"
    printf 'exec "%s" "$@"\n' "$FIXTURES/net-four-down/bin/ip"
  } >"$dir/ip"
  (PATH="$_NET_ORIG_PATH"; chmod +x "$dir/ip")
  printf '%s' "$dir"
}

testcase_net_four_down() {
  local RAW_DIR="$SH_TMP/raw-four-down"
  local SH_ROOT="$FIXTURES/net-four-down/root"
  local PATH="$FIXTURES/net-four-down/bin:$PATH"
  collect_network fast

  assert_eq '4' "$(fact_count net 'net.*.operstate')" "四个口全部出现"
  assert_eq 'none' "$(fact_get net 'net.mgmt.method')" "无 netplan/nmcli/ifcfg"
  assert_eq '0' "$(fact_get net 'net.route.default.count')" "无默认路由"
  assert_eq '2' "$(fact_get net 'net.dns.count')" "resolv.conf 里 2 个 nameserver"
  assert_eq '0' "$(fact_count net 'net.lo.*')" "lo 不是物理口，不计入"
  assert_eq '0000:01:00.0' "$(fact_get net 'net.enp1s0f0np0.bdf')" "netdev→BDF 映射"

  # ① 管理 down：没有 IFF_UP；carrier 读不到（EINVAL）→ 不写，不能当成物理 down
  assert_eq 'no' "$(fact_get net 'net.enp1s0f0np0.admin_up')" "管理 down：admin_up=no"
  assert_eq 'down' "$(fact_get net 'net.enp1s0f0np0.operstate')" "管理 down：operstate=down"
  fact_get net 'net.enp1s0f0np0.carrier' >/dev/null
  assert_eq 1 "$?" "管理 down：carrier 读不到 → 不写"
  fact_get net 'net.enp1s0f0np0.speed_mb' >/dev/null
  assert_eq 1 "$?" "管理 down：speed=-1 → 不写"

  # ② 物理 down：管理 up 但链路没起来（carrier=0）
  assert_eq 'yes' "$(fact_get net 'net.enp1s0f1np1.admin_up')" "物理 down：admin_up=yes"
  assert_eq '0' "$(fact_get net 'net.enp1s0f1np1.carrier')" "物理 down：carrier=0"
  assert_eq 'down' "$(fact_get net 'net.enp1s0f1np1.operstate')" "物理 down：operstate=down"

  # ③ 有链路但未配置 L3：只有 fe80:: / 169.254. 这类不可路由地址
  assert_eq 'yes' "$(fact_get net 'net.enp2s0f0np0.admin_up')" "未配置 L3：admin_up=yes"
  assert_eq '1' "$(fact_get net 'net.enp2s0f0np0.carrier')" "未配置 L3：carrier=1"
  assert_eq 'up' "$(fact_get net 'net.enp2s0f0np0.operstate')" "未配置 L3：operstate=up"
  assert_eq '0' "$(fact_get net 'net.enp2s0f0np0.l3_addr_count')" "fe80:: 与 169.254. 不算可路由地址"
  assert_eq 'no' "$(fact_get net 'net.enp2s0f0np0.l3_configured')" "只有 link-local → 未配置 L3"
  fact_get net 'net.enp2s0f0np0.role' >/dev/null
  assert_eq 1 "$?" "未配置 L3 不得写成 role=data"

  # ④ 已配置 L3 但不是默认出口 → role=data
  assert_eq '25000' "$(fact_get net 'net.enp2s0f1np1.speed_mb')" "已配置 L3：speed_mb"
  assert_eq '1' "$(fact_get net 'net.enp2s0f1np1.l3_addr_count')" "只数可路由地址（fe80:: 不算）"
  assert_eq 'yes' "$(fact_get net 'net.enp2s0f1np1.l3_configured')" "有可路由地址 → l3_configured=yes"
  assert_eq 'data' "$(fact_get net 'net.enp2s0f1np1.role')" "已配置 L3 且非默认出口 → data"

  fact_get net 'net.enp1s0f0np0.crc_err' >/dev/null
  assert_eq 1 "$?" "fast 模式不采 ethtool -S 计数器"
}

testcase_nic_bound_but_no_netdev() {
  local RAW_DIR="$SH_TMP/raw-nic"
  local PATH="$FIXTURES/net-four-down/bin:$PATH"
  # BDF 含冒号，NTFS 不允许作为目录名提交，PCI 设备树（sys/bus/pci/devices/<bdf>）在
  # Linux 临时目录里按 sysfs 真实形态构造；netdev 部分沿用静态夹具。
  local root="$SH_TMP/netroot-pci"
  mkdir -p "$root"
  cp -R "$FIXTURES/net-four-down/root/." "$root/"
  mkdir -p "$root/sys/bus/pci/devices/0000:01:00.0" "$root/sys/bus/pci/devices/0000:03:00.0"
  printf '0x020000\n' >"$root/sys/bus/pci/devices/0000:01:00.0/class"
  printf '0x020000\n' >"$root/sys/bus/pci/devices/0000:03:00.0/class"
  printf 'DRIVER=mlx5_core\nPCI_CLASS=20000\nPCI_SLOT_NAME=0000:03:00.0\n' \
    >"$root/sys/bus/pci/devices/0000:03:00.0/uevent"
  local SH_ROOT="$root"
  collect_network fast

  assert_eq 'mlx5_core' "$(fact_get nic 'nic.0000:01:00.0.driver')" "驱动已绑定（driver 取自 ethtool -i）"
  assert_eq '1' "$(fact_get nic 'nic.0000:01:00.0.netdev_count')" "有 netdev 时不写 0"
  assert_eq 'mlx5_core' "$(fact_get nic 'nic.0000:03:00.0.driver')" "驱动已绑定（driver 取自 sysfs uevent）"
  assert_eq '0' "$(fact_get nic 'nic.0000:03:00.0.netdev_count')" "绑定但无网口 → 0（NET-003 判据）"
}

testcase_nic_netdev_count_skipped_when_mapping_incomplete() {
  local RAW_DIR="$SH_TMP/raw-map-broken"
  local root="$SH_TMP/netroot-map-broken"
  mkdir -p "$root"
  cp -R "$FIXTURES/net-four-down/root/." "$root/"
  mkdir -p "$root/sys/bus/pci/devices/0000:01:00.0" "$root/sys/bus/pci/devices/0000:03:00.0"
  printf '0x020000\n' >"$root/sys/bus/pci/devices/0000:01:00.0/class"
  printf '0x020000\n' >"$root/sys/bus/pci/devices/0000:03:00.0/class"
  printf 'DRIVER=mlx5_core\n' >"$root/sys/bus/pci/devices/0000:01:00.0/uevent"
  printf 'DRIVER=mlx5_core\n' >"$root/sys/bus/pci/devices/0000:03:00.0/uevent"

  # readlink 整体不可用（裁剪 rootfs / 权限 / 被替换）→ 所有网口都解析不出 BDF。
  # 这时计数必然偏小，写 0 会让规则层对**每块**网卡都报"驱动绑定但无网口"。
  local bin="$SH_TMP/bin-readlink-broken"
  mkdir -p "$bin"
  printf '#!/usr/bin/env bash\nexit 1\n' >"$bin/readlink"
  chmod +x "$bin/readlink"

  local PATH="$bin:$FIXTURES/net-four-down/bin:$PATH"
  local SH_ROOT="$root"
  collect_network fast

  fact_get net 'net.enp1s0f0np0.bdf' >/dev/null
  assert_eq 1 "$?" "readlink 不可用 → 不写 bdf"
  assert_eq 'mlx5_core' "$(fact_get nic 'nic.0000:01:00.0.driver')" "driver 照常采（不受映射影响）"
  assert_eq 'mlx5_core' "$(fact_get nic 'nic.0000:03:00.0.driver')" "无 netdev 的卡也照常采 driver"
  fact_get nic 'nic.0000:01:00.0.netdev_count' >/dev/null
  assert_eq 1 "$?" "映射不完整 → 不写 netdev_count（避免假 NET-003）"
  fact_get nic 'nic.0000:03:00.0.netdev_count' >/dev/null
  assert_eq 1 "$?" "映射不完整 → 连真 0 也不写（分不清 0 与偏小）"
}

testcase_net_route_default_count_needs_both_families() {
  local SH_ROOT="$FIXTURES/net-four-down/root"

  # ① v4 成功但没有 default（v6-only 组网），v6 报错（ipv6.disable=1 的常见形态）
  local RAW_DIR="$SH_TMP/raw-route-v6-fail"
  local bin
  bin=$(_net_fake_ip "$SH_TMP/bin-route-v6-fail" \
    'if [ "${1-}" = -6 ]; then printf "Error: IPv6 is disabled on this system.\n" >&2; exit 1; fi')
  local PATH="$bin:$FIXTURES/net-four-down/bin:$PATH"
  collect_network fast
  fact_get net 'net.route.default.count' >/dev/null
  assert_eq 1 "$?" "v6 没采到 → 不写 net.route.default.count（不得写 0）"

  # ② v4 查询失败但 v6 有默认路由：计数仍不写，但默认出口照样判得出 mgmt
  RAW_DIR="$SH_TMP/raw-route-v4-fail"
  bin=$(_net_fake_ip "$SH_TMP/bin-route-v4-fail" \
    'if [ "${1-}" = route ]; then printf "Error: ipv4 route table unavailable\n" >&2; exit 1; fi
if [ "${1-}" = -6 ]; then printf "default via fe80::1 dev enp2s0f1np1 proto ra metric 1024\n"; exit 0; fi')
  PATH="$bin:$FIXTURES/net-four-down/bin:$PATH"
  collect_network fast
  fact_get net 'net.route.default.count' >/dev/null
  assert_eq 1 "$?" "v4 没采到 → 不写 net.route.default.count"
  assert_eq 'mgmt' "$(fact_get net 'net.enp2s0f1np1.role')" "单族采到时默认出口仍判 mgmt"
}

testcase_net_full_counters_and_module() {
  local RAW_DIR="$SH_TMP/raw-full"
  local SH_ROOT="$FIXTURES/net-four-down/root"
  local PATH="$FIXTURES/net-four-down/bin:$PATH"
  collect_network full

  assert_eq '2' "$(fact_get net 'net.enp1s0f0np0.crc_err')" "键名含 crc → 归一成 crc_err"
  assert_eq '3' "$(fact_get net 'net.enp1s0f0np0.symbol_err')" "键名含 symbol_err → 归一成 symbol_err"
  assert_eq '5' "$(fact_get net 'net.enp1s0f0np0.link_down_events')" "键名含 link_down → 归一成 link_down_events"
  assert_eq '1' "$(fact_get net 'net.enp1s0f0np0.tx_discard')" "rx_discards 不计入 tx_discard"
  assert_eq 'Mellanox' "$(fact_get net 'net.enp1s0f0np0.module.vendor')" "光模块厂商"
  assert_eq '-3.01' "$(fact_get net 'net.enp1s0f0np0.module.rx_power_dbm')" "RX 光功率（dBm）"
  assert_eq '41.00' "$(fact_get net 'net.enp1s0f0np0.module.temp_c')" "模块温度"
  assert_eq 'yes' "$(fact_get net 'net.enp1s0f0np0.module.alarm')" "任一 alarm/warning 为 On → yes"
}

testcase_net_mgmt_method_netplan_and_ifcfg() {
  local RAW_DIR="$SH_TMP/raw-mgmt"
  local PATH="$FIXTURES/net-four-down/bin:$PATH"
  local root="$SH_TMP/netroot-netplan"
  mkdir -p "$root/etc/netplan"
  printf 'network:\n  version: 2\n' >"$root/etc/netplan/01-netcfg.yaml"
  printf 'nameserver 10.0.0.1\nnameserver 10.0.0.2\n' >"$root/etc/resolv.conf"

  local SH_ROOT="$root"
  collect_network fast
  assert_eq 'netplan' "$(fact_get net 'net.mgmt.method')" "有 netplan yaml → netplan"
  assert_eq '2' "$(fact_get net 'net.dns.count')" "DNS 计数"

  local root2="$SH_TMP/netroot-ifcfg"
  mkdir -p "$root2/etc/sysconfig/network-scripts"
  printf 'DEVICE=eth0\nBOOTPROTO=dhcp\n' >"$root2/etc/sysconfig/network-scripts/ifcfg-eth0"
  SH_ROOT="$root2"
  collect_network fast
  assert_eq 'ifcfg' "$(fact_get net 'net.mgmt.method')" "有 ifcfg 文件 → ifcfg"
}

testcase_net_commands_missing_does_not_abort() {
  local RAW_DIR="$SH_TMP/raw-nocmd"
  local SH_ROOT="$FIXTURES/net-four-down/root"
  local PATH
  PATH=$(_net_isolated_path nocmd)

  local rc
  collect_network fast
  rc=$?
  assert_eq 0 "$rc" "缺 ip/ethtool/nmcli 时不中断（恒正常返回）"
  assert_eq 'down' "$(fact_get net 'net.enp1s0f0np0.operstate')" "sysfs 仍能采 operstate"
  assert_eq 'no' "$(fact_get net 'net.enp1s0f0np0.admin_up')" "admin_up 退到 /sys/class/net/<if>/flags"
  fact_get net 'net.enp1s0f0np0.bdf' >/dev/null
  assert_eq 1 "$?" "readlink 解析不到 BDF → 不写 bdf（不中断其它采集）"
  assert_eq '0' "$(fact_count nic 'nic.*')" "没有 BDF 就不写任何 nic fact"
  fact_get net 'net.enp1s0f0np0.l3_configured' >/dev/null
  assert_eq 1 "$?" "ip -br addr 采不到 → 不写 l3_configured（采不到 ≠ 未配置）"
  fact_get net 'net.route.default.count' >/dev/null
  assert_eq 1 "$?" "无 ip 命令 → 不写默认路由计数（规则层退 SKIP）"
  assert_eq 'none' "$(fact_get net 'net.mgmt.method')" "无 netplan/nmcli/ifcfg → none"
}
