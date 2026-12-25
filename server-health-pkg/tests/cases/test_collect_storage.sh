#!/usr/bin/env bash
# 存储与 HBA 采集用例（计划 Task 4）
#
# 夹具 storage-hba 还原昨天的现场判定链：
#   1) 根盘 sda 在 ps3stor HBA（0000:3b:00.0）之后 → "禁止 rmmod" 这条判定的依据
#   2) 两张同型号 HBA（1ff2:20a2）只写一份 driver/modinfo，vermagic 供 STO-002 比对
#   3) df 的挂载点含空格（/mnt/My USB）不得被空格分词截断
#   4) fast 只取 smartctl -H，full 才取 -a 并附加 Reallocated_Sector_Ct
# 假 sysfs 里 /sys/block/sda 是普通目录（Windows 上无法提交软链），链路由假 readlink 提供，
# 与真实机（sysfs 软链）走同一条代码路径。
. "$SH_PKG_DIR/lib/collect-storage.sh"

_STO_ORIG_PATH=${_STO_ORIG_PATH:-$PATH}

# _sto_isolated_path <tag> → 只含最小 coreutils 的目录（验证"命令缺失不中断采集"）
#   必须用 source 时刻的原始 PATH 找命令：用例会改写 PATH，后一个 testcase 起步时已被收窄。
_sto_isolated_path() {
  local tag=${1-}
  local dir="$SH_TMP/iso-sto-$tag"
  local c p
  (PATH="$_STO_ORIG_PATH"; rm -rf "$dir")
  (PATH="$_STO_ORIG_PATH"; mkdir -p "$dir")
  for c in timeout setsid bash sh sleep cat mkdir rm rmdir tr date awk grep sed mktemp ls sort head tail tee ln cp chmod; do
    p=$( (PATH="$_STO_ORIG_PATH"; command -v "$c") 2>/dev/null ) || continue
    (PATH="$_STO_ORIG_PATH"; ln -sf "$p" "$dir/$c")
  done
  printf '%s' "$dir"
}

# _sto_reset_facts：同一用例文件里的 testcase 共用一个 FACTS_DIR，起步先清掉上一轮的输出，
# 否则 fact_get 会读到前一个 testcase 的记录（假绿/假红都可能）。
_sto_reset_facts() {
  rm -f "${FACTS_DIR:-}/storage.tsv"
}

# _sto_fact_evidence <domain> <key> → 该 fact 的 evidence 列
_sto_fact_evidence() {
  awk -F'\t' -v k="${2-}" '$1 == k { print $4; exit }' "${FACTS_DIR:-}/${1-}.tsv" 2>/dev/null
}

testcase_storage_hba_and_root() {
  _sto_reset_facts
  local RAW_DIR="$SH_TMP/raw-hba"
  local SH_ROOT="$FIXTURES/storage-hba/root"
  local PATH="$FIXTURES/storage-hba/bin:$PATH"
  collect_storage fast

  assert_eq '2' "$(fact_count storage 'storage.disk.*.model')" "两块盘"
  assert_eq 'ps3stor' "$(fact_get storage 'storage.hba.1ff2:20a2.driver')" "HBA 驱动"
  assert_eq 'yes' "$(fact_get storage 'storage.root.on_hba')" "根盘在 HBA 后"
  assert_eq '' "$(fact_get storage 'storage.smart.sda.reallocated')" "fast 模式不采 SMART 全量"

  assert_eq 'sda' "$(fact_get storage 'storage.root.disk')" "根盘取内核盘名（/dev/sda2 → sda）"
  assert_eq '6.8.0-71-generic SMP preempt mod_unload modversions' \
    "$(fact_get storage 'storage.hba.1ff2:20a2.modinfo.vermagic')" "HBA 驱动 vermagic（STO-002 比对用）"
  assert_eq '2.9.0.13' "$(fact_get storage 'storage.hba.1ff2:20a2.modinfo.version')" "HBA 驱动版本"
  assert_eq '3' "$(fact_count storage 'storage.hba.1ff2:20a2.*')" "两张同型号 HBA 只写一份 driver/modinfo"
  assert_eq '0' "$(fact_count storage 'storage.hba.15b3:101d.*')" "网卡不是 HBA，不写 hba fact"

  assert_eq 'INTEL SSDSC2KB480G8' "$(fact_get storage 'storage.disk.sda.model')" "sda 型号"
  assert_eq '447.1' "$(fact_get storage 'storage.disk.sda.size_gb')" "sda 容量（GiB）"
  assert_eq '0' "$(fact_get storage 'storage.disk.sda.rota')" "SSD rota=0"
  assert_eq 'PHYF12345678' "$(fact_get storage 'storage.disk.sda.serial')" "SCSI 序列号走 lsblk 兜底"
  assert_eq 'S6B8NJ0T123456' "$(fact_get storage 'storage.disk.nvme0n1.serial')" "NVMe 序列号取自 sysfs"
  assert_eq '894.2' "$(fact_get storage 'storage.disk.nvme0n1.size_gb')" "NVMe 容量（GiB）"

  assert_contains "$(_sto_fact_evidence storage 'storage.hba.1ff2:20a2.driver')" \
    'raw/storage-lspci.txt:' "驱动证据指向 lspci 原始输出的真实行"
}

testcase_df_usage_pct() {
  _sto_reset_facts
  local RAW_DIR="$SH_TMP/raw-df"
  local SH_ROOT="$FIXTURES/storage-hba/root"
  local PATH="$FIXTURES/storage-hba/bin:$PATH"
  collect_storage fast

  assert_eq '91' "$(fact_get storage 'storage.df.root.use_pct')" "根分区使用率取整"
  assert_eq '24' "$(fact_get storage 'storage.df.root.inode_pct')" "根分区 inode 使用率"
  assert_eq '71' "$(fact_get storage 'storage.df.mnt_My_USB.use_pct')" "挂载点含空格：按行尾原文保留"
  assert_eq '91' "$(fact_get storage 'storage.df.mnt_My_USB.inode_pct')" "inode 也按行尾原文保留"

  fact_get storage 'storage.df.My.use_pct' >/dev/null
  assert_eq 1 "$?" "挂载点没有被空格截断成 My（截断就会写出这个错 key）"
  fact_get storage 'storage.df.USB.use_pct' >/dev/null
  assert_eq 1 "$?" "挂载点尾段也没有被单独当成挂载点"
  fact_get storage 'storage.df.Filesystem.use_pct' >/dev/null
  assert_eq 1 "$?" "表头不产生 fact"
  assert_contains "$(_sto_fact_evidence storage 'storage.df.mnt_My_USB.use_pct')" \
    'raw/storage-df-h.txt:4' "证据行号指向 df 里含空格的那一行"
}

testcase_smart_fast_and_full() {
  _sto_reset_facts
  local RAW_DIR="$SH_TMP/raw-smart"
  local SH_ROOT="$FIXTURES/storage-hba/root"
  local PATH="$FIXTURES/storage-hba/bin:$PATH"

  collect_storage fast
  assert_eq 'PASSED' "$(fact_get storage 'storage.smart.sda.health')" "fast：只取 smartctl -H 的健康自评"
  assert_eq 'PASSED' "$(fact_get storage 'storage.smart.nvme0n1.health')" "NVMe 走同一条 smartctl -H"
  fact_get storage 'storage.smart.sda.reallocated' >/dev/null
  assert_eq 1 "$?" "fast 不写 reallocated"

  _sto_reset_facts
  collect_storage full
  assert_eq 'PASSED' "$(fact_get storage 'storage.smart.sda.health')" "full 从 -a 里同样取到健康自评"
  assert_eq '12' "$(fact_get storage 'storage.smart.sda.reallocated')" "full 附加 Reallocated_Sector_Ct 原始值"
  assert_contains "$(_sto_fact_evidence storage 'storage.smart.sda.reallocated')" \
    'raw/storage-smartctl-a-sda.txt:' "reallocated 证据指向 smartctl -a 原始输出"
}

testcase_smart_failed_disk_not_dropped() {
  _sto_reset_facts
  local RAW_DIR="$SH_TMP/raw-smart-fail"
  local SH_ROOT="$FIXTURES/storage-hba/root"
  local bin="$SH_TMP/sto-bin-smart-fail"
  mkdir -p "$bin"
  # smartctl 把自评 FAILED 编码在退出码 bit3（8）；若按"非零即丢弃"处理，最该报的盘反而没有 fact
  cat >"$bin/smartctl" <<'EOF'
#!/usr/bin/env bash
cat <<'OUT'
=== START OF READ SMART DATA SECTION ===
SMART overall-health self-assessment test result: FAILED!
OUT
exit 8
EOF
  chmod +x "$bin/smartctl"
  local PATH="$bin:$FIXTURES/storage-hba/bin:$PATH"

  collect_storage fast
  assert_eq 'FAILED' "$(fact_get storage 'storage.smart.sda.health')" "自评 FAILED（rc=8）必须留下"
}

testcase_smart_nvme_fallback_without_smartctl() {
  _sto_reset_facts
  local RAW_DIR="$SH_TMP/raw-nvme"
  local SH_ROOT="$FIXTURES/storage-hba/root"
  local iso
  iso=$(_sto_isolated_path nvme)
  ln -sf "$FIXTURES/storage-hba/bin/nvme" "$iso/nvme"
  local PATH="$iso"

  collect_storage full

  assert_eq 'OK' "$(fact_get storage 'storage.smart.nvme0n1.health')" \
    "缺 smartctl 时 NVMe 走 nvme smart-log（critical_warning=0 → OK）"
  fact_get storage 'storage.smart.sda.health' >/dev/null
  assert_eq 1 "$?" "sda 既无 smartctl 也无 nvme 来源 → 不写 health（规则层退 SKIP）"
}

testcase_storage_commands_missing_does_not_abort() {
  _sto_reset_facts
  local RAW_DIR="$SH_TMP/raw-sto-nocmd"
  local SH_ROOT="$FIXTURES/storage-hba/root"
  local PATH
  PATH=$(_sto_isolated_path nocmd)

  local out rc
  out=$(collect_storage fast 2>&1)
  rc=$?

  assert_eq 0 "$rc" "缺 lspci/df/smartctl/findmnt/vgs 时正常返回、不中断"
  assert_eq 'INTEL SSDSC2KB480G8' "$(fact_get storage 'storage.disk.sda.model')" "sysfs 仍能采到型号"
  assert_eq 'unknown' "$(fact_get storage 'storage.root.on_hba')" \
    "既拿不到链路也不认识 HBA 集合 → unknown（不猜 no）"
  assert_eq '0' "$(fact_count storage 'storage.hba.*')" "无 lspci → 不写任何 hba fact"
  fact_get storage 'storage.df.root.use_pct' >/dev/null
  assert_eq 1 "$?" "无 df → 不写使用率（规则层退 SKIP）"
  fact_get storage 'storage.smart.sda.health' >/dev/null
  assert_eq 1 "$?" "无 smartctl/nvme → 不写 health"
  assert_contains "$out" 'lspci' "日志说明跳过原因"
}

testcase_lvm_and_md_degraded() {
  _sto_reset_facts
  local RAW_DIR="$SH_TMP/raw-lvm-md"
  local root="$SH_TMP/storageroot-lvm"
  mkdir -p "$root/sys/block" "$root/proc"
  cp -R "$FIXTURES/storage-hba/root/sys/block/." "$root/sys/block/"
  printf 'Personalities : [raid1]\nmd0 : active raid1 sdb1[1] sda1[0]\n      1046528 blocks super 1.2 [2/1] [U_]\n\nunused devices: <none>\n' \
    >"$root/proc/mdstat"

  local SH_ROOT="$root"
  local PATH="$FIXTURES/storage-hba/bin:$PATH"
  collect_storage fast

  assert_eq '1' "$(fact_get storage 'storage.lvm.vg.count')" "vgs 报 1 个 VG"
  assert_eq '1' "$(fact_get storage 'storage.md.degraded.count')" "mdstat 里 [U_] → 1 个降级阵列"
  assert_contains "$(_sto_fact_evidence storage 'storage.md.degraded.count')" \
    'raw/storage-md.txt' "降级计数证据指向本次派生的 md 摘要"

  # 健康阵列 → 0（0 是事实，不是 SKIP）
  printf 'Personalities : [raid1]\nmd0 : active raid1 sdb1[1] sda1[0]\n      1046528 blocks super 1.2 [2/2] [UU]\n\nunused devices: <none>\n' \
    >"$root/proc/mdstat"
  _sto_reset_facts
  collect_storage fast
  assert_eq '0' "$(fact_get storage 'storage.md.degraded.count')" "健康阵列写 0"
}
