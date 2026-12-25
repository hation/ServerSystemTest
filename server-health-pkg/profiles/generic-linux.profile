[meta]
name = generic-linux
schema = 2
desc = 通用 Linux：白牌/未知机型默认，不设机型预期，只做通用阈值与软件健康
# 本 Profile 不设机型预期（无可比对的资产/固件期望）→ verified 记 yes；
# 通用阈值仍属经验值，规则层按 WARN 处理阈值类越界
verified = yes

[target]
# 机型/厂商不设预期：白牌或未知机型不得因品牌未知 FAIL
model =
vendor = unknown
os = linux
os_version =
# 不锁内核：任意内核版本都接受
kernel =
kernel_lock = off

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
