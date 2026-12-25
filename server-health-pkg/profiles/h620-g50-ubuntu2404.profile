[meta]
name = h620-g50-ubuntu2404
schema = 2
desc = H620-G50 + Ubuntu 24.04：ConnectX-6 Dx 25G×2 / 2230 HBA×2 / 板载 1G×2
# 期望值是否已在真机核对：本机型有明确设计依据（设计 §10）→ yes；改动期望值后需重新核对
verified = yes

[target]
model = H620-G50
vendor = H3C
os = Ubuntu
os_version = 24.04
kernel = 6.8.0-71-generic
# 只比 X.Y.Z 基础版本：补丁号（-N-xxx）差异只 WARN，不误 FAIL
kernel_lock = base
secure_boot = disabled
pkgmgr = apt

[expected_pci]
#  id | count | driver | role
pci.1 = 15b3:101d | 2 | mlx5_core | 25g-data
pci.2 = 1ff2:20a2 | 2 | ps3stor | hba
pci.3 = 8086:1521 | 2 | igb | 1g-mgmt

[expected_absent]
# 本配置没有"必须不存在"的组件；裸机/空槽由 barebone Profile 表达

[modules]
ps3stor.version = 2.9.0.13
ps3stor.vermagic = 6.8.0-71-generic

[thresholds]
temp.mlx_asic_warn_c = 105
temp.mlx_asic_critical_c = 115
temp.mlx_asic_emergency_c = 130
disk.usage_warn_pct = 85
disk.usage_fail_pct = 90
disk.inode_warn_pct = 85
disk.inode_fail_pct = 95

[ignore]
ignore.1 = ps3stor module verification failed
ignore.2 = Module verification failed: signature and/or required key missing
