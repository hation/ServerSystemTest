[meta]
name = generic-kylin-v10
schema = 2
desc = 麒麟 V10 通用：不锁内核，包审计走 rpm，网卡管理接受 NetworkManager/nmcli 或 ifcfg
# 期望值未经真机核对（阈值/网卡管理方式为估算）→ no：期望比对不符只 WARN
verified = no

[target]
model =
vendor = unknown
os = Kylin
os_version = V10
# 不锁内核：现场内核小版本差异大，锁死会误判
kernel =
kernel_lock = off
pkgmgr = rpm
net.manager = NetworkManager|ifcfg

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
ignore.3 = warning: file /usr/lib/systemd/system/*: No such file or directory
