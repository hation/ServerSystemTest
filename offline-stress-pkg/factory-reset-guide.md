# 整机恢复出厂（清盘）操作手册

> 适用对象：压测/验收完成后把服务器恢复到出厂状态（清空测试数据 + 删除系统）。
> 适用机型：H3C UniServer R4970 G7（2× 飞腾 S5000C，ARM64）+ Kylin V10 SP3 2403 ARM64；其它 Kylin/anaconda 系 Linux（含 x86_64）同样适用。
> 做法：Kylin 安装盘启动 → 救援模式 shell → 执行 `wipe-all.sh` 一条命令，清空全部内部盘并清理 UEFI 启动项。
> 只清测试数据、保留系统：不用本手册，直接在系统里执行 `sudo bash disk-mount.sh clean --disks all --yes`（见 operation-manual.md）。

> ⚠️ 本手册的所有操作都会**不可逆地销毁数据**。执行前请确认：压测报告/日志已拷走、盘上不需要保留任何数据。

---

## 0. 前置检查（还能进现有系统时）

```bash
# 1) 压测报告/日志已拷出（默认在 /root/stress-test/）
ls -l /root/stress-test/

# 2) 先卸载测试盘（可选，减少残留；不清也会被清盘脚本覆盖）
cd ~/offline-stress-pkg
sudo bash disk-mount.sh umount --all
```

---

## 1. 准备启动盘和工具盘

- **启动盘**：8G 以上 U 盘写入 `Kylin-Server-V10-SP3-2403-Release-20240426-ARM64.iso`
  - Ventoy（推荐）：把 ISO 直接拷进 U 盘
  - Rufus：选 ISO，分区类型 `GPT`、目标系统 `UEFI`，提示 ISOHybrid 时选 **“以 DD 镜像模式写入”**
- **工具盘**：FAT32 U 盘，根目录放本目录的 `wipe-all.sh`
  - 用 Ventoy 时可以直接放在 Ventoy 数据分区（数据分区需为 FAT32；exFAT 在部分救援镜像里挂不上）
  - 用 Rufus DD 模式写的 ISO 盘是只读的，放不进脚本，这时用第二只小 U 盘装 `wipe-all.sh`

---

## 2. 服务器从 U 盘启动

1. 插 U 盘，登录 **HDM → 远程控制台**（或接显示器键盘）；
2. 开机按 `F7`（部分固件为 `F11`/`F6`）进一次性启动菜单，选 `UEFI: <U盘>`；
3. 看不到 U 盘时：BIOS 里关闭 Secure Boot，确认是 UEFI 方式，换 USB 口重试。

---

## 3. 进入救援模式 shell

1. GRUB 菜单选 **Troubleshooting** → **Rescue a Kylin Linux system**；
2. 语言/键盘提示按回车跳过；
3. 出现选项时输入 `3`（Skip to shell），提示符变为 `#`；
4. 没有救援项时，在安装器界面按 `Ctrl+Alt+F2` 切到 shell，同样可用。

> 提示 `No Linux partitions found` 属正常（盘上可能已无系统），照样输入 `3` 进 shell。

---

## 4. 一键清盘

在救援 shell（提示符 `#`）里整段复制执行，自动挂载放有 `wipe-all.sh` 的工具 U 盘：

```bash
mkdir -p /mnt/tool
for p in $(lsblk -lpno NAME,FSTYPE | awk '$2=="vfat" || $2=="exfat" {print $1}'); do
  mount "$p" /mnt/tool 2>/dev/null || continue
  [ -f /mnt/tool/wipe-all.sh ] && break
  umount /mnt/tool
done
bash /mnt/tool/wipe-all.sh
```

脚本先打印将被清空的内部盘（U 盘、可移动盘、光驱自动跳过），输入 `y` 或 `yes` 后执行：

1. `swapoff -a` / `vgchange -an` / `mdadm --stop` / `dmsetup remove_all` 释放占用；
2. 卸载内部盘上的挂载点；
3. 逐盘 `wipefs -a` → `sgdisk --zap-all`（有则执行）→ 清零前 64MiB（GPT 主备表 + 引导记录）→ `partprobe`；
4. 逐盘 `blkid` 校验，全部无签名才算成功；
5. 删除 UEFI 启动项里的 Kylin/Linux 项（USB/网络启动项保留；救援镜像没有 `efibootmgr` 时会提示去 HDM 手工删）。

常用参数：

| 参数 | 作用 |
|---|---|
| `--dry-run` | 只列盘清单，零写操作 |
| `-y` | 跳过确认 |
| `--secure` | 清完后再整盘覆写 0（数据不可恢复，耗时按容量） |
| `--no-efi` | 不清理 UEFI 启动项 |

> 在已安装的 Kylin 系统里运行 `wipe-all.sh` 会被直接拒绝（系统盘正在使用），必须从 U 盘救援模式运行。

---

## 5. 验收

脚本末尾会打印每块盘的结果；需要再复核时执行：

```bash
lsblk -o NAME,SIZE,TYPE,FSTYPE,MODEL   # 期望：全部 TYPE=disk，无 part、FSTYPE 为空
blkid                                  # 期望：无任何输出
efibootmgr -v                          # 期望：只剩 U 盘/网络等非 Linux 项（有该命令时）
```

| 检查项 | 期望结果 |
|---|---|
| `lsblk` | 所有盘均无 `part`、无 `lvm`、无 `md` |
| `blkid` | 无输出（无文件系统签名） |
| `efibootmgr -v` | 无 Kylin/Linux 启动项 |
| 拔 U 盘后开机 | 提示无可启动设备（预期，出厂状态） |

---

## 6. 关机拔盘

```bash
sync
poweroff
```

关机后拔掉 U 盘，服务器即为“无系统、无数据、无残留启动项”的出厂状态。
需要连 BMC 一起恢复：HDM → 系统管理 → 恢复出厂设置（清 BMC 配置与日志）。

---

## 附 A：脚本无法运行时的手动命令

```bash
cd /
swapoff -a
vgchange -an 2>/dev/null
for md in /dev/md*; do [ -b "$md" ] && mdadm --stop "$md" 2>/dev/null; done
dmsetup remove_all 2>/dev/null

# 自动跳过 USB 盘，逐盘清空
for d in $(lsblk -dpno NAME,TRAN | awk '$2!="usb"{print $1}'); do
  echo "== 正在清理：$d"
  wipefs -a "$d"
  command -v sgdisk >/dev/null 2>&1 && sgdisk --zap-all "$d"
  dd if=/dev/zero of="$d" bs=1M count=64 conv=fsync status=none
  partprobe "$d" 2>/dev/null
  blkid "$d"
done
```

清理 UEFI 启动项（有 `efibootmgr` 时）：

```bash
efibootmgr -v
# 按输出删除 Kylin/Linux 项的 BootXXXX 编号
efibootmgr -b 0003 -B
```

没有 `efibootmgr` 时，在 HDM → 系统管理 → 启动项里删除 Kylin/Linux 项。

---

## 附 B：常见问题

| 现象 | 原因 / 处理 |
|---|---|
| 救援模式提示 `No Linux partitions found` | 正常（盘已清空），输入 `3` 进 shell 即可继续 |
| `wipefs: Device or resource busy` | 盘仍被 LVM/swap/挂载占用：重跑 `swapoff -a; vgchange -an; dmsetup remove_all`，`mount | grep sd` 确认无挂载 |
| `sgdisk: command not found` | 救援镜像未带，`wipe-all.sh` 会自动跳过；`wipefs + dd` 已足够 |
| 无法从 U 盘启动 | BIOS 关闭 Secure Boot；确认是 UEFI 方式；换 USB 口 / 重新写盘 |
| 找不到 `/mnt/tool/wipe-all.sh` | 工具盘不是 FAT32 或脚本不在根目录；挂载后 `ls /mnt/tool` 确认 |
| `lsblk` 只看到 1~2 块大盘 | 机器带 RAID 卡：先在 BIOS/RAID 配置里删除逻辑盘，再清盘 |
| 只想清数据盘、保留系统 | 不用本手册，系统内执行 `sudo bash disk-mount.sh clean --disks all --yes` |

---

## 附：为什么不用 FirPE

FirPE 是 Windows PE（x86/x64），**无法在飞腾 ARM64 服务器上启动**；仓库内的 `FirpeCleaner-Native-v38.zip` 也只在 x86 WinPE 里运行（用于清 UEFI 启动项）。本机清盘与清启动项用 Kylin 救援模式 + `wipe-all.sh` 即可，效果等价。
