#!/usr/bin/env bash
# 网络采集用例（计划 Task 5）
#
# 夹具 net-four-down 还原昨天现场的两条主诉：
#   1) 四个口全 DOWN、无 IP、无默认路由、无 netplan/nmcli（管理 down ≠ 硬件坏）
#   2) 一块网卡驱动已绑定但没有生成 netdev（0000:03:00.0，NET-003 的判据）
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

testcase_net_four_down() {
  local RAW_DIR="$SH_TMP/raw-four-down"
  local SH_ROOT="$FIXTURES/net-four-down/root"
  local PATH="$FIXTURES/net-four-down/bin:$PATH"
  collect_network fast

  assert_eq '4' "$(fact_count net 'net.*.operstate')" "四个口全部出现"
  assert_eq 'no' "$(fact_get net 'net.enp1s0f0np0.admin_up')" "管理 down"
  assert_eq 'down' "$(fact_get net 'net.enp1s0f0np0.operstate')" "operstate 取自 sysfs"
  assert_eq 'none' "$(fact_get net 'net.mgmt.method')" "无 netplan/nmcli/ifcfg"
  assert_eq '0' "$(fact_get net 'net.route.default.count')" "无默认路由"

  # 三种 down 的区分依据（管理 down / 物理 down / 未配置 L3）
  assert_eq '0' "$(fact_get net 'net.enp1s0f0np0.carrier')" "carrier=0 → 物理链路 down"
  assert_eq '0000:01:00.0' "$(fact_get net 'net.enp1s0f0np0.bdf')" "netdev→BDF 映射"
  assert_eq '2' "$(fact_get net 'net.dns.count')" "resolv.conf 里 2 个 nameserver"
  assert_eq '0' "$(fact_count net 'net.lo.*')" "lo 不是物理口，不计入"

  fact_get net 'net.enp1s0f0np0.speed_mb' >/dev/null
  assert_eq 1 "$?" "sysfs speed=-1（链路 down）时不写 speed_mb"
  fact_get net 'net.enp1s0f0np0.role' >/dev/null
  assert_eq 1 "$?" "既无地址又非默认出口 → 不写 role"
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
  fact_get net 'net.route.default.count' >/dev/null
  assert_eq 1 "$?" "无 ip 命令 → 不写默认路由计数（规则层退 SKIP）"
  assert_eq 'none' "$(fact_get net 'net.mgmt.method')" "无 netplan/nmcli/ifcfg → none"
}
