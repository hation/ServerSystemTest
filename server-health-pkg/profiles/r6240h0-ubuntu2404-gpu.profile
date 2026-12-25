[meta]
name = r6240h0-ubuntu2404-gpu
schema = 2
desc = R6240H0 + Ubuntu 24.04：单路 Hygon 7390、4×32G DDR4、GPU(类 0300)、25G×2、板载 1G×2
# 期望值含估算项（GPU 温度阈值）→ no：期望比对不符只 WARN，现场核对后改 yes
verified = no

[target]
model = R6240H0
vendor = H3C
os = Ubuntu
os_version = 24.04
# 不锁内核小版本
kernel =
kernel_lock = off
secure_boot = disabled
pkgmgr = apt
cpu.sockets = 1
cpu.model = Hygon 7390
dimm.count = 4
dimm.size_gb = 32
dimm.type = DDR4

[expected_pci]
#  id | count | driver | role
pci.1 = 10de | 1 | nvidia | gpu-0300
pci.2 = 15b3:101d | 2 | mlx5_core | 25g-data
pci.3 = 8086:1521 | 2 | igb | 1g-mgmt

[expected_absent]
# 无必须缺失的组件

[thresholds]
temp.mlx_asic_warn_c = 105
temp.mlx_asic_critical_c = 115
temp.mlx_asic_emergency_c = 130
# GPU 温度阈值 assumed（按消费级/数据中心卡常见区间估的），现场核对后调整
temp.gpu_warn_c = 85
temp.gpu_critical_c = 95
disk.usage_warn_pct = 85
disk.usage_fail_pct = 90
disk.inode_warn_pct = 85
disk.inode_fail_pct = 95

[ignore]
ignore.1 = ps3stor module verification failed
ignore.2 = Module verification failed: signature and/or required key missing
