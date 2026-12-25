[meta]
name = r3215-barebone
schema = 2
desc = R3215 裸机：无 CPU/无内存装配，1×480G SSD，板载 1G×2；未装配项一律 INFO/SKIP，禁止假 FAIL
# 期望值有明确设计依据（设计 §10 裸机配置）→ yes
verified = yes

[target]
model = R3215
vendor = H3C
os = Ubuntu
os_version = 24.04
kernel =
kernel_lock = off
pkgmgr = apt
cpu.sockets = 0
dimm.count = 0
disk.count = 1
disk.size_gb = 480

[expected_pci]
#  id | count | driver | role
pci.1 = 8086:1521 | 2 | igb | 1g-mgmt
pci.2 = 1ff2:20a2 | 0 |  | hba-slot

[expected_absent]
# 裸机未装配：命中记 INFO，不产生 FAIL
cpu.1 = cpu | 0
dimm.1 = dimm | 0

[thresholds]
disk.usage_warn_pct = 85
disk.usage_fail_pct = 90
disk.inode_warn_pct = 85
disk.inode_fail_pct = 95

[ignore]
ignore.1 = ps3stor module verification failed
