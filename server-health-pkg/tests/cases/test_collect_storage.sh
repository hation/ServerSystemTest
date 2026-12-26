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
  assert_eq '5' "$(fact_count storage 'storage.hba.1ff2:20a2.*')" \
    "两张同型号 HBA 只写一份 driver/modinfo，另加 card_count/driver_missing_count 两条聚合事实"
  assert_eq '2' "$(fact_get storage 'storage.hba.1ff2:20a2.card_count')" "同型号 HBA 的卡数"
  assert_eq '0' "$(fact_get storage 'storage.hba.1ff2:20a2.driver_missing_count')" "两张卡都加载了驱动"
  assert_eq '0' "$(fact_count storage 'storage.hba.15b3:101d.*')" "网卡不是 HBA，不写 hba fact"

  assert_eq 'INTEL SSDSC2KB480G8' "$(fact_get storage 'storage.disk.sda.model')" "sda 型号"
  assert_eq '447.1' "$(fact_get storage 'storage.disk.sda.size_gb')" "sda 容量（GiB）"
  assert_eq '0' "$(fact_get storage 'storage.disk.sda.rota')" "SSD rota=0"
  assert_eq 'PHYF12345678' "$(fact_get storage 'storage.disk.sda.serial')" "SCSI 序列号走 lsblk 兜底"
  assert_eq 'S6B8NJ0T123456' "$(fact_get storage 'storage.disk.nvme0n1.serial')" "NVMe 序列号取自 sysfs"
  assert_eq '894.2' "$(fact_get storage 'storage.disk.nvme0n1.size_gb')" "NVMe 容量（GiB）"

  # lspci 夹具第 5 行就是第一张卡（0000:3b:00.0）的 `Kernel driver in use: ps3stor`
  assert_eq 'raw/storage-lspci.txt:5' "$(_sto_fact_evidence storage 'storage.hba.1ff2:20a2.driver')" \
    "驱动证据指向 lspci 原始输出的真实行"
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
  # smartctl -a 夹具里 Reallocated_Sector_Ct 在第 8 行（第 7 行是属性表表头）
  assert_eq 'raw/storage-smartctl-a-sda.txt:8' "$(_sto_fact_evidence storage 'storage.smart.sda.reallocated')" \
    "reallocated 证据指向 smartctl -a 原始输出的真实行"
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
  # mdstat 夹具：第 1 行 Personalities、第 2 行 md0 头、第 3 行才是带 [2/1] [U_] 的那行
  assert_eq 'raw/storage-md.txt:3' "$(_sto_fact_evidence storage 'storage.md.degraded.count')" \
    "降级计数证据指向 mdstat 里真正命中的那一行"

  # 健康阵列 → 0（0 是事实，不是 SKIP）
  printf 'Personalities : [raid1]\nmd0 : active raid1 sdb1[1] sda1[0]\n      1046528 blocks super 1.2 [2/2] [UU]\n\nunused devices: <none>\n' \
    >"$root/proc/mdstat"
  _sto_reset_facts
  collect_storage fast
  assert_eq '0' "$(fact_get storage 'storage.md.degraded.count')" "健康阵列写 0"
}

# _sto_root_copy <dir>：把夹具的假 sysfs 复制到用例自造的 SH_ROOT（用例里要改 mdstat/slaves 时用）
_sto_root_copy() {
  local dir=${1-}
  mkdir -p "$dir/sys/block" "$dir/proc"
  cp -R "$FIXTURES/storage-hba/root/sys/block/." "$dir/sys/block/"
}

# _sto_duplicate_keys <domain> → 同一次采集里出现多行的 key（每行一个；无则空）
_sto_duplicate_keys() {
  awk -F'\t' '{ if (seen[$1]++) print $1 }' "${FACTS_DIR:-}/${1-}.tsv" 2>/dev/null
}

testcase_lvm_count_ignores_diagnostic_lines() {
  _sto_reset_facts
  local RAW_DIR="$SH_TMP/raw-vgs-warn"
  local SH_ROOT="$FIXTURES/storage-hba/root"
  local bin="$SH_TMP/sto-bin-vgs-warn"
  mkdir -p "$bin"
  # 现场 vgs 会把 WARNING 打到 stderr，run_cmd 合并 stdout+stderr 落同一个 raw 文件：
  # 按"非空行计数"就会把诊断行算成 VG（1 行 WARNING + 2 个 VG 被数成 3）。
  cat >"$bin/vgs" <<'EOF'
#!/usr/bin/env bash
printf '  WARNING: locking_type is deprecated. Please use lvmlocal.conf instead.\n' >&2
printf '  vg_root\n  vg_data\n'
EOF
  chmod +x "$bin/vgs"
  local PATH="$bin:$FIXTURES/storage-hba/bin:$PATH"

  collect_storage fast

  assert_eq '2' "$(fact_get storage 'storage.lvm.vg.count')" "诊断行不算 VG（1 行 WARNING + 2 行 VG → 2）"
  assert_eq 'raw/storage-vgs.txt:2' "$(_sto_fact_evidence storage 'storage.lvm.vg.count')" \
    "证据指向第一条真正的 VG 名"

  # 没有 VG 时 vgs 只打诊断行：必须写 0（0 是事实），且证据行号仍真实
  cat >"$bin/vgs" <<'EOF'
#!/usr/bin/env bash
printf '  No volume groups found\n' >&1
EOF
  chmod +x "$bin/vgs"
  _sto_reset_facts
  collect_storage fast
  assert_eq '0' "$(fact_get storage 'storage.lvm.vg.count')" "只有诊断行 → VG 数 0"
  assert_eq 'raw/storage-vgs.txt:1' "$(_sto_fact_evidence storage 'storage.lvm.vg.count')" \
    "0 个 VG 的证据落在真实存在的第 1 行"
}

testcase_md_degraded_state() {
  _sto_reset_facts
  local RAW_DIR="$SH_TMP/raw-md-state"
  local root="$SH_TMP/storageroot-mdstate"
  _sto_root_copy "$root"
  # 现场四种非健康形态：容量不足（[2/1]）、inactive、auto-read-only、failed
  cat >"$root/proc/mdstat" <<'EOF'
Personalities : [raid1]
md0 : active raid1 sdb1[1] sda1[0]
      1046528 blocks super 1.2 [2/1] [U_]

md1 : inactive sdd1[0](S)
      1046528 blocks super 1.2

md2 : active (auto-read-only) raid1 sde1[0]
      1046528 blocks super 1.2 [1/1] [U]

md3 : failed raid1 sdf1[0]
      1046528 blocks super 1.2

unused devices: <none>
EOF
  local SH_ROOT="$root"
  local PATH="$FIXTURES/storage-hba/bin:$PATH"

  collect_storage fast

  assert_eq '4' "$(fact_get storage 'storage.md.degraded.count')" \
    "[2/1] + inactive + auto-read-only + failed 四个阵列都算降级"
  assert_eq 'active' "$(fact_get storage 'storage.md.md0.state')" "md0 头含 active"
  assert_eq 'inactive' "$(fact_get storage 'storage.md.md1.state')" "md1 头 inactive（旧实现漏报）"
  assert_eq 'auto-read-only' "$(fact_get storage 'storage.md.md2.state')" "md2 头 auto-read-only"
  assert_eq 'failed' "$(fact_get storage 'storage.md.md3.state')" "md3 头 failed"
  # 第 2 行是 md0 头、第 5 行是 md1 头（含 inactive 那一行）
  assert_eq 'raw/storage-md.txt:5' "$(_sto_fact_evidence storage 'storage.md.md1.state')" \
    "state 证据指向该阵列的头行"
}

testcase_root_disk_lvm_mapper_down_drill() {
  _sto_reset_facts
  local RAW_DIR="$SH_TMP/raw-root-dm"
  local root="$SH_TMP/storageroot-dm"
  local bin="$SH_TMP/sto-bin-root-dm"
  _sto_root_copy "$root"
  # LVM 根盘：/dev/mapper/ubuntu--vg-ubuntu--lv 在 sysfs 里是 dm-0（映射名在 dm/name），
  # 物理盘在 dm-0/slaves/sda。只做字符串裁剪既得不到 dm-0，也判不了链路。
  mkdir -p "$root/sys/block/dm-0/slaves/sda" "$root/sys/block/dm-0/dm"
  printf 'ubuntu--vg-ubuntu--lv\n' >"$root/sys/block/dm-0/dm/name"
  printf '937703088\n' >"$root/sys/block/dm-0/size"
  mkdir -p "$bin"
  cat >"$bin/findmnt" <<'EOF'
#!/usr/bin/env bash
printf '/dev/mapper/ubuntu--vg-ubuntu--lv\n'
EOF
  chmod +x "$bin/findmnt"
  local SH_ROOT="$root"
  local PATH="$bin:$FIXTURES/storage-hba/bin:$PATH"

  collect_storage fast

  assert_eq 'dm-0' "$(fact_get storage 'storage.root.disk')" "LVM 根盘经 dm/name 换成 sysfs 里的 dm-0"
  assert_eq 'yes' "$(fact_get storage 'storage.root.on_hba')" \
    "沿 slaves 下钻到 sda 后判出根盘在 HBA 之后"
}

testcase_root_disk_btrfs_subvol() {
  _sto_reset_facts
  local RAW_DIR="$SH_TMP/raw-root-btrfs"
  local SH_ROOT="$FIXTURES/storage-hba/root"
  local bin="$SH_TMP/sto-bin-root-btrfs"
  mkdir -p "$bin"
  # btrfs 子卷：findmnt 给的是 /dev/sda2[/@]，`[/@]` 不是盘名的一部分
  cat >"$bin/findmnt" <<'EOF'
#!/usr/bin/env bash
printf '/dev/sda2[/@]\n'
EOF
  chmod +x "$bin/findmnt"
  local PATH="$bin:$FIXTURES/storage-hba/bin:$PATH"

  collect_storage fast

  assert_eq 'sda' "$(fact_get storage 'storage.root.disk')" "btrfs 子卷后缀不得混进盘名"
  assert_eq '2' "$(fact_count storage 'storage.root.*')" "root 只写 disk 与 on_hba 两条，没有垃圾 key"
  assert_eq 'yes' "$(fact_get storage 'storage.root.on_hba')" "conf 仍是 sda 在 HBA 后"
}

testcase_root_disk_unresolved_is_unknown() {
  _sto_reset_facts
  local RAW_DIR="$SH_TMP/raw-root-unresolved"
  local SH_ROOT="$FIXTURES/storage-hba/root"
  local bin="$SH_TMP/sto-bin-root-unresolved"
  mkdir -p "$bin"
  # findmnt 给出一个 sysfs 里根本不存在的块设备名：**不写** root.disk，on_hba 退 unknown
  cat >"$bin/findmnt" <<'EOF'
#!/usr/bin/env bash
printf '/dev/mapper/missing--vg-root\n'
EOF
  chmod +x "$bin/findmnt"
  local PATH="$bin:$FIXTURES/storage-hba/bin:$PATH"

  collect_storage fast

  fact_get storage 'storage.root.disk' >/dev/null
  assert_eq 1 "$?" "解析出的名字不是真实块设备 → 不写 root.disk"
  assert_eq 'unknown' "$(fact_get storage 'storage.root.on_hba')" "下钻/校验失败 → unknown（不猜 no）"
}

testcase_root_on_hba_readlink_failure() {
  _sto_reset_facts
  local RAW_DIR="$SH_TMP/raw-root-readlink"
  local SH_ROOT="$FIXTURES/storage-hba/root"
  local bin="$SH_TMP/sto-bin-root-readlink"
  mkdir -p "$bin"
  # 真机上 dm 设备没有 /sys/block/<dev>/device，`readlink -f` 会失败：链路拿不到 → unknown
  cat >"$bin/readlink" <<'EOF'
#!/usr/bin/env bash
printf 'readlink: 模拟链路读取失败\n' >&2
exit 1
EOF
  chmod +x "$bin/readlink"
  local PATH="$bin:$FIXTURES/storage-hba/bin:$PATH"

  collect_storage fast

  assert_eq 'sda' "$(fact_get storage 'storage.root.disk')" "盘名仍能定位"
  assert_eq 'unknown' "$(fact_get storage 'storage.root.on_hba')" \
    "readlink 失败 → unknown（旧夹具对任意路径都成功，这条分支从未被覆盖）"
}

testcase_root_on_hba_no_hba_in_link() {
  _sto_reset_facts
  local RAW_DIR="$SH_TMP/raw-root-nohba"
  local SH_ROOT="$FIXTURES/storage-hba/root"
  local bin="$SH_TMP/sto-bin-root-nohba"
  mkdir -p "$bin"
  # 链路里没有任何 HBA 的 BDF，且是带 pci 路径的物理盘 → 这一种才允许判 no
  cat >"$bin/readlink" <<'EOF'
#!/usr/bin/env bash
printf '/sys/devices/pci0000:00/0000:00:17.0/ata1/host0/target0:0:0/0:0:0:0/block/sda\n'
EOF
  chmod +x "$bin/readlink"
  local PATH="$bin:$FIXTURES/storage-hba/bin:$PATH"

  collect_storage fast

  assert_eq 'no' "$(fact_get storage 'storage.root.on_hba')" \
    "确认是物理盘 + 链路含 pci 且无 HBA BDF → no"

  # 链路不含 pci（拿到的不是 PCI 设备链路）→ 只能 unknown，绝不猜 no
  cat >"$bin/readlink" <<'EOF'
#!/usr/bin/env bash
printf '/sys/devices/platform/ahci/block/sda\n'
EOF
  chmod +x "$bin/readlink"
  _sto_reset_facts
  collect_storage fast
  assert_eq 'unknown' "$(fact_get storage 'storage.root.on_hba')" \
    "链路里没有 pci 路径 → unknown（不猜 no）"
}

testcase_hba_driver_missing_count() {
  _sto_reset_facts
  local RAW_DIR="$SH_TMP/raw-hba-missing"
  local SH_ROOT="$FIXTURES/storage-hba/root"
  local bin="$SH_TMP/sto-bin-hba-missing"
  mkdir -p "$bin"
  # 两张同型号 HBA，第二张没有 `Kernel driver in use:`（驱动没加载）：
  # 只按 vendor:device 聚合去重时，第二张卡的缺失完全不可见。
  cat >"$bin/lspci" <<'EOF'
#!/usr/bin/env bash
cat <<'OUT'
0000:3b:00.0 RAID bus controller [0104]: H3C Technologies Co., Ltd. Device [1ff2:20a2]
	Subsystem: H3C Technologies Co., Ltd. Device [1ff2:20a2]
	Kernel driver in use: ps3stor
	Kernel modules: ps3stor
0000:86:00.0 RAID bus controller [0104]: H3C Technologies Co., Ltd. Device [1ff2:20a2]
	Subsystem: H3C Technologies Co., Ltd. Device [1ff2:20a2]
	Kernel modules: ps3stor
OUT
EOF
  chmod +x "$bin/lspci"
  local PATH="$bin:$FIXTURES/storage-hba/bin:$PATH"

  collect_storage fast

  assert_eq 'ps3stor' "$(fact_get storage 'storage.hba.1ff2:20a2.driver')" "命中驱动的那张卡仍写 driver"
  assert_eq '2' "$(fact_get storage 'storage.hba.1ff2:20a2.card_count')" "同型号两张卡 → card_count=2"
  assert_eq '1' "$(fact_get storage 'storage.hba.1ff2:20a2.driver_missing_count')" \
    "第二张卡没驱动 → driver_missing_count=1"
  assert_eq 'raw/storage-lspci.txt:5' \
    "$(_sto_fact_evidence storage 'storage.hba.1ff2:20a2.driver_missing_count')" \
    "证据指向缺驱动那张卡的设备行"
}

testcase_smart_fast_nvme_fallback() {
  _sto_reset_facts
  local RAW_DIR="$SH_TMP/raw-smart-fast-nvme"
  local SH_ROOT="$FIXTURES/storage-hba/root"
  local bin="$SH_TMP/sto-bin-smart-fast"
  mkdir -p "$bin"
  # smartctl 打不开设备（rc=2，bit1）：输出里没有健康自评 → fast 模式同样要退 nvme smart-log
  cat >"$bin/smartctl" <<'EOF'
#!/usr/bin/env bash
printf 'smartctl: Unable to detect device type: %s\n' "${!#}" >&2
exit 2
EOF
  chmod +x "$bin/smartctl"
  local PATH="$bin:$FIXTURES/storage-hba/bin:$PATH"

  collect_storage fast

  assert_eq 'OK' "$(fact_get storage 'storage.smart.nvme0n1.health')" \
    "fast 模式 smartctl 取不到 health 时仍走 nvme smart-log 兜底"
  fact_get storage 'storage.smart.sda.health' >/dev/null
  assert_eq 1 "$?" "SATA 盘没有兜底来源 → 不写 health"
  fact_get storage 'storage.smart.sda.reallocated' >/dev/null
  assert_eq 1 "$?" "fast 模式仍不采 reallocated"
}

testcase_df_mount_key_collision() {
  _sto_reset_facts
  local RAW_DIR="$SH_TMP/raw-df-key"
  local SH_ROOT="$FIXTURES/storage-hba/root"
  local bin="$SH_TMP/sto-bin-df-key"
  mkdir -p "$bin"
  # `/` 与 `/root` 归一化后都是 root；`/mnt/a b` 与 `/mnt/a_b` 撞同一个 key。
  # 撞 key 会写出两行同 key 不同值，规则层只取第一行 → 现场判定随挂载顺序漂移。
  cat >"$bin/df" <<'EOF'
#!/usr/bin/env bash
case "${1-}" in
  -hP)
    cat <<'OUT'
Filesystem      Size  Used Avail Capacity  Mounted on
/dev/sda2       446G  400G   24G      91%  /
/dev/sda3       100G   40G   55G      42%  /root
/dev/nvme0n1p2  500G  250G  250G      50%  /mnt/a b
/dev/nvme0n1p3  500G  300G  200G      60%  /mnt/a_b
OUT
    ;;
  -iP)
    cat <<'OUT'
Filesystem      Inodes   IUsed    IFree IUse% Mounted on
/dev/sda2      1310720  312000   998720   24% /
/dev/sda3       655360   65536   589824   10% /root
/dev/nvme0n1p2 1310720  131072  1179648   11% /mnt/a b
/dev/nvme0n1p3 1310720  262144  1048576   20% /mnt/a_b
OUT
    ;;
  *) exit 1 ;;
esac
EOF
  chmod +x "$bin/df"
  local PATH="$bin:$FIXTURES/storage-hba/bin:$PATH"

  collect_storage fast

  assert_eq '91' "$(fact_get storage 'storage.df.root.use_pct')" "/ 仍映射 root"
  assert_eq '42' "$(fact_get storage 'storage.df.root_2.use_pct')" "/root 换到独立 key，不覆盖 /"
  assert_eq '50' "$(fact_get storage 'storage.df.mnt_a_b.use_pct')" "首个撞 key 的挂载点"
  assert_eq '60' "$(fact_get storage 'storage.df.mnt_a_b_2.use_pct')" "第二个撞 key 的挂载点加序号"
  assert_eq '10' "$(fact_get storage 'storage.df.root_2.inode_pct')" \
    "容量与 inode 两次 df 用同一份 key 映射"
  assert_eq '' "$(_sto_duplicate_keys storage)" "同一次采集里不出现同 key 两行"
}

testcase_storage_nonzero_exit_skips_facts() {
  _sto_reset_facts
  local RAW_DIR="$SH_TMP/raw-rc"
  local root="$SH_TMP/storageroot-rc"
  local bin="$SH_TMP/sto-bin-rc"
  _sto_root_copy "$root"
  printf 'Personalities : [raid1]\nmd0 : active raid1 sdb1[1] sda1[0]\n      1046528 blocks super 1.2 [2/2] [UU]\n\nunused devices: <none>\n' \
    >"$root/proc/mdstat"
  mkdir -p "$bin"
  local c
  for c in df vgs mdadm; do
    cat >"$bin/$c" <<'EOF'
#!/usr/bin/env bash
printf 'fake: device not supported\n' >&2
exit 5
EOF
    chmod +x "$bin/$c"
  done
  local SH_ROOT="$root"
  local PATH="$bin:$FIXTURES/storage-hba/bin:$PATH"

  local out rc
  out=$(collect_storage fast 2>&1)
  rc=$?

  assert_eq 0 "$rc" "命令非零退出不得中断采集"
  fact_get storage 'storage.df.root.use_pct' >/dev/null
  assert_eq 1 "$?" "df 失败 → 不写使用率"
  fact_get storage 'storage.lvm.vg.count' >/dev/null
  assert_eq 1 "$?" "vgs 失败 → 不写 vg 计数"
  assert_eq '0' "$(fact_get storage 'storage.md.degraded.count')" "mdstat 可读 → 降级计数仍写 0"
  assert_contains "$out" 'vgs 失败' "日志写明 vgs 的跳过原因"
  assert_contains "$out" 'df -hP 失败' "日志写明 df 的跳过原因"
}

testcase_sys_block_missing_warns() {
  _sto_reset_facts
  local RAW_DIR="$SH_TMP/raw-nosysblock"
  local root="$SH_TMP/storageroot-nosysblock"
  mkdir -p "$root"
  local SH_ROOT="$root"
  local PATH="$FIXTURES/storage-hba/bin:$PATH"

  local out rc
  out=$(collect_storage fast 2>&1)
  rc=$?

  assert_eq 0 "$rc" "缺 /sys/block 也不中断"
  assert_eq '0' "$(fact_count storage 'storage.disk.*')" "没有块设备目录 → 不写 disk fact"
  assert_contains "$out" 'sys/block' "日志写清跳过原因（不静默 continue）"
  assert_eq 'yes' "$([ -s "$RAW_DIR/storage-sys-block-missing.txt" ] && printf yes || printf no)" \
    "原因与路径落 raw 作证据"
}
