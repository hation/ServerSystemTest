[meta]
name = r6240h0-whitelabel-barebone
schema = 2
desc = R6240H0 白牌裸机 12 盘位：vendor=unknown、无 CPU/无内存/无盘、Riser×2 空槽；资产不完整只 WARN
# 期望值有明确设计依据（设计 §10 白牌裸机 12 盘位）→ yes
verified = yes

[target]
model = R6240H0-WHITELABEL
vendor = unknown
os = Ubuntu
os_version = 24.04
kernel =
kernel_lock = off
pkgmgr = apt
cpu.sockets = 0
dimm.count = 0
disk.count = 0
backplane.bays = 12
riser.slots = 2
# 资产字段占位：报告标"资产不完整 WARN"，不误判硬件故障
asset.completeness = incomplete

[expected_pci]
#  id | count | driver | role
pci.1 = 8086:1521 | 2 | igb | 1g-mgmt

[expected_absent]
# 裸机未装配：命中记 INFO，不产生 FAIL
cpu.1 = cpu | 0
dimm.1 = dimm | 0
disk.1 = disk | 0
riser.1 = riser | 0
riser.2 = riser | 0

[thresholds]
disk.usage_warn_pct = 85
disk.usage_fail_pct = 90
disk.inode_warn_pct = 85
disk.inode_fail_pct = 95

[ignore]
ignore.1 = ps3stor module verification failed
