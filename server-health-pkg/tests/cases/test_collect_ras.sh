#!/usr/bin/env bash
# RAS / PCIe 采集用例（计划 Task 3）
#
# 夹具：
#   dmesg-fatal       高温 fatal + 真 MCE 错误行×2 + AER severity=Fatal + OOM×2，行号固定
#                     （可直接断言证据行号）；末尾另有 4 条无害 mce 信息行（banks / Thermal
#                     monitoring / Notifier / Machine check reporting disabled），用来断言它们
#                     **不被**计入 ras.mce.count
#   pci-empty-bridge  0000:00:02.1 槽位 PresDet+ 但 secondary bus 02 上没有任何设备；
#                     另含 domain 0001 的桥 + 其下游 NVMe（多 PCI segment）
#
# 宿主隔离：dmesg / lspci 一律不软链进隔离 PATH。宿主（WSL）的 dmesg 会读到宿主内核日志，
# 不隔离的话夹具断言就随宿主机状态漂移；lspci 同理。
. "$SH_PKG_DIR/lib/collect-ras.sh"

_RAS_ORIG_PATH=${_RAS_ORIG_PATH:-$PATH}

# _ras_isolated_path <tag> → 只含最小 coreutils 的目录（验证"命令缺失不中断采集"）
#   必须用 source 时刻的原始 PATH 找命令：用例会改写 PATH，后一个 testcase 起步时已被收窄。
_ras_isolated_path() {
  local tag=${1-}
  local dir="$SH_TMP/iso-ras-$tag"
  local c p
  (PATH="$_RAS_ORIG_PATH"; rm -rf "$dir")
  (PATH="$_RAS_ORIG_PATH"; mkdir -p "$dir")
  for c in timeout setsid bash sh sleep cat mkdir rm rmdir tr date awk grep sed mktemp ls sort head tail tee ln; do
    p=$( (PATH="$_RAS_ORIG_PATH"; command -v "$c") 2>/dev/null ) || continue
    (PATH="$_RAS_ORIG_PATH"; ln -sf "$p" "$dir/$c")
  done
  printf '%s' "$dir"
}

# _ras_reset_facts：同一用例文件里的 testcase 共用一个 FACTS_DIR，起步先清掉上一轮的输出，
# 否则 fact_get 会读到前一个 testcase 的第一行（假绿/假红都可能）。
_ras_reset_facts() {
  rm -f "${FACTS_DIR:-}/ras.tsv" "${FACTS_DIR:-}/pci.tsv"
}

# _ras_fact_evidence <domain> <key> → 该 fact 的 evidence 列
_ras_fact_evidence() {
  awk -F'\t' -v k="${2-}" '$1 == k { print $4; exit }' "${FACTS_DIR:-}/${1-}.tsv" 2>/dev/null
}

testcase_ras_dmesg_file_and_edac() {
  _ras_reset_facts
  local RAW_DIR="$SH_TMP/raw-ras-file"
  local SH_ROOT="$FIXTURES/dmesg-fatal/root"
  local PATH
  PATH=$(_ras_isolated_path file) # 无 dmesg 命令 → 回退 /var/log/dmesg

  collect_ras

  assert_eq '1' "$(fact_get ras 'dmesg.mlx5.health_fatal')" "高温 fatal 被识别"
  assert_eq 'raw/collect-dmesg.txt:6' "$(_ras_fact_evidence ras 'dmesg.mlx5.health_fatal')" "证据行号指向真实命中行"
  assert_eq '2' "$(fact_get ras 'ras.mce.count')" "只数 2 条真 MCE 错误行（banks/Thermal monitoring/Notifier/disabled 都不算）"
  assert_eq 'raw/collect-dmesg.txt:4' "$(_ras_fact_evidence ras 'ras.mce.count')" "MCE 证据指向首个错误行（不是无害信息行）"
  assert_eq '1' "$(fact_get ras 'ras.aer.fatal.count')" "只有 severity=Fatal 计入（Corrected 不算）"
  assert_eq '2' "$(fact_get ras 'dmesg.oom.count')" "OOM 两行"
  assert_eq '1' "$(fact_get ras 'ras.edac.mc0.ce')" "EDAC CE 计数"
  assert_eq '0' "$(fact_get ras 'ras.edac.mc0.ue')" "EDAC UE 计数为 0 也要写（0 是事实）"
}

testcase_ras_prefers_dmesg_command() {
  _ras_reset_facts
  local RAW_DIR="$SH_TMP/raw-ras-cmd"
  local root="$SH_TMP/rasroot-cmd"
  mkdir -p "$root/var/log"
  # 文件里没有任何签名：若实现没优先用 dmesg 命令，下面的断言会全挂
  printf '[Tue Dec 23 09:00:00 2025] boot ok\n' >"$root/var/log/dmesg"

  local bin="$SH_TMP/ras-bin-cmd"
  mkdir -p "$bin"
  cat >"$bin/dmesg" <<'EOF'
#!/usr/bin/env bash
[ "${1-}" = '-T' ] || exit 2
printf '%s\n' \
  '[Tue Dec 23 09:31:44 2025] mce: [Hardware Error]: Machine check events logged' \
  '[Tue Dec 23 09:40:02 2025] mlx5_core 0000:3b:00.0: Health issue observed, high temperature (synd 0x10), Fatal error' \
  '[Tue Dec 23 09:42:20 2025] pcieport 0000:00:02.1: PCIe Bus Error: severity=Fatal, type=Data Link Layer'
EOF
  chmod +x "$bin/dmesg"

  local SH_ROOT="$root"
  local PATH="$bin:$(_ras_isolated_path cmd)"

  collect_ras

  assert_eq '1' "$(fact_get ras 'dmesg.mlx5.health_fatal')" "从 dmesg 命令识别 fatal"
  assert_eq 'raw/collect-dmesg.txt:2' "$(_ras_fact_evidence ras 'dmesg.mlx5.health_fatal')" "证据行号来自命令输出"
  assert_eq '1' "$(fact_get ras 'ras.mce.count')" "1 条 mce"
  assert_eq '1' "$(fact_get ras 'ras.aer.fatal.count')" "severity=Fatal 命中"
  assert_eq '0' "$(fact_get ras 'dmesg.oom.count')" "无 OOM 写 0（不是 SKIP）"
  fact_get ras 'ras.edac.mc0.ce' >/dev/null
  assert_eq 1 "$?" "无 EDAC sysfs → 不写 edac key"
}

testcase_ras_no_dmesg_source_skips_dmesg_keys() {
  _ras_reset_facts
  local RAW_DIR="$SH_TMP/raw-ras-none"
  local root="$SH_TMP/rasroot-none"
  mkdir -p "$root"
  local SH_ROOT="$root"
  local PATH
  PATH=$(_ras_isolated_path none)

  local out rc
  out=$(collect_ras 2>&1)
  rc=$?

  assert_eq 0 "$rc" "无 dmesg 来源也不中断"
  fact_get ras 'ras.mce.count' >/dev/null
  assert_eq 1 "$?" "无 dmesg 来源 → 不写 mce 计数（规则层退 SKIP，不写 0 顶位）"
  fact_get ras 'dmesg.mlx5.health_fatal' >/dev/null
  assert_eq 1 "$?" "无 dmesg 来源 → 不写 fatal 标志"
  assert_contains "$out" 'dmesg' "日志说明跳过原因"
}

testcase_pci_empty_bridge_detected() {
  _ras_reset_facts
  local RAW_DIR="$SH_TMP/raw-pci"
  # 隔离 PATH：夹具 lspci + 最小 coreutils，不含宿主 dmesg（否则 pci.bar.no_space 随宿主内核漂移）
  local PATH="$FIXTURES/pci-empty-bridge/bin:$(_ras_isolated_path pci)"

  collect_pcie

  assert_eq '1' "$(fact_get pci 'pci.0000:00:02.1.downstream_empty')" "PresDet+ 但下游为空"
  assert_eq '1' "$(fact_get pci 'pci.0000:00:02.1.presence_detected')" "槽位 PresDet+"
  assert_eq '2.5GT/s' "$(fact_get pci 'pci.0000:00:02.1.link_speed')" "链路速率被解析"
  assert_eq 'x1' "$(fact_get pci 'pci.0000:00:02.1.link_width')" "链路宽度被解析（x1 原样）"
  assert_eq '4' "$(fact_count pci 'pci.0000:00:02.1.*')" "该桥四条 fact（速率/宽度/在位/空桥）"
}

testcase_pci_empty_bridge_keeps_domain_0001_apart() {
  _ras_reset_facts
  local RAW_DIR="$SH_TMP/raw-pci-domain"
  local PATH="$FIXTURES/pci-empty-bridge/bin:$(_ras_isolated_path pcidomain)"

  collect_pcie

  # 夹具里 0001 域 bus 02 上有 NVMe：若比对丢了 domain，0000 域 bus 02 会被当成"已知"而漏报空桥
  assert_eq '1' "$(fact_get pci 'pci.0000:00:02.1.downstream_empty')" "0001 域 bus 02 有设备不影响 0000 域空桥判定"
  fact_get pci 'pci.0001:00:02.1.downstream_empty' >/dev/null
  assert_eq 1 "$?" "0001 域的桥下游有设备 → 不标空桥"
}

testcase_pci_device_count_and_non_empty_bridge() {
  _ras_reset_facts
  local RAW_DIR="$SH_TMP/raw-pci-count"
  local PATH="$FIXTURES/pci-empty-bridge/bin:$(_ras_isolated_path pcicount)"

  collect_pcie

  assert_eq '2' "$(fact_get pci 'pci.15b3:101d.count')" "同 vendor:device 两块网卡"
  assert_eq 'mlx5_core' "$(fact_get pci 'pci.15b3:101d.driver')" "驱动名"
  assert_eq '16GT/s' "$(fact_get pci 'pci.0000:5e:00.0.link_speed')" "16GT/s 原样保留"
  fact_get pci 'pci.0000:5d:00.0.downstream_empty' >/dev/null
  assert_eq 1 "$?" "下游有设备的桥不标空桥"
  fact_get pci 'pci.0000:00:00.0.link_speed' >/dev/null
  assert_eq 0 "$?" "非桥设备只写链路，不写空桥"
  fact_get pci 'pci.0000:00:00.0.downstream_empty' >/dev/null
  assert_eq 1 "$?" "非桥设备不写空桥 key"
}

testcase_pci_bar_no_space_from_dmesg() {
  _ras_reset_facts
  local RAW_DIR="$SH_TMP/raw-pci-bar"
  local root="$SH_TMP/rasroot-bar"
  mkdir -p "$root"

  # 三类内核 BAR 分配失败签名各一条；lspci -vv 里没有这类文本，只能从 dmesg 取
  local bin="$SH_TMP/ras-bin-bar"
  mkdir -p "$bin"
  cat >"$bin/dmesg" <<'EOF'
#!/usr/bin/env bash
[ "${1-}" = '-T' ] || exit 2
printf '%s\n' \
  '[Tue Dec 23 09:12:10 2025] pci 0000:00:1c.0: BAR 9: no space for [mem size 0x00100000 64bit pref]' \
  '[Tue Dec 23 09:12:10 2025] pci 0000:03:00.0: BAR 1: failed to assign [mem size 0x00000010]' \
  '[Tue Dec 23 09:12:11 2025] pci 0000:03:00.1: BAR 0: assign failed, rescanning' \
  '[Tue Dec 23 09:12:12 2025] pci 0000:00:00.0: [8086:2020] type 00 class 0x060000'
EOF
  chmod +x "$bin/dmesg"

  local SH_ROOT="$root"
  local PATH="$bin:$FIXTURES/pci-empty-bridge/bin:$(_ras_isolated_path bar)"

  collect_pcie

  assert_eq '3' "$(fact_get pci 'pci.bar.no_space.count')" "dmesg 三条 BAR 分配失败（无关键不计）"
  assert_eq 'raw/collect-dmesg.txt:1' "$(_ras_fact_evidence pci 'pci.bar.no_space.count')" "证据指向首个命中行"
}

testcase_pci_bar_no_space_absent_without_dmesg() {
  _ras_reset_facts
  local RAW_DIR="$SH_TMP/raw-pci-bar-none"
  local root="$SH_TMP/rasroot-bar-none"
  mkdir -p "$root"

  local SH_ROOT="$root"
  local PATH="$FIXTURES/pci-empty-bridge/bin:$(_ras_isolated_path barnone)"

  collect_pcie

  fact_get pci 'pci.bar.no_space.count' >/dev/null
  assert_eq 1 "$?" "dmesg 不可得 → 不写 BAR 计数（不写 0 冒充「没有 BAR 分配失败」）"
}

testcase_pci_without_lspci_does_not_abort() {
  _ras_reset_facts
  local RAW_DIR="$SH_TMP/raw-pci-none"
  local PATH
  PATH=$(_ras_isolated_path nolspci)

  local out rc
  out=$(collect_pcie 2>&1)
  rc=$?

  assert_eq 0 "$rc" "缺 lspci 时正常返回"
  fact_get pci 'pci.bar.no_space.count' >/dev/null
  assert_eq 1 "$?" "缺 lspci → 不写任何 pci fact（规则层退 SKIP）"
  assert_contains "$out" 'lspci' "日志说明跳过原因"
}
