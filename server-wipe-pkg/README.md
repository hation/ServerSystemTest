# server-wipe-pkg —— 服务器整机清理 / 裸机恢复工具

适用场景：服务器交付、归还、返修或重装系统前，清除系统分区与引导，把机器恢复到"不可启动的裸机状态"。

- 支持架构：ARM64 / x86_64（Kylin、openEuler、CentOS 等 Linux）
- 依赖：系统自带 `lsblk / wipefs / dd / findmnt`，无网络、无第三方包
- 当前版本：v1.0.7

## 包里有什么

| 文件 | 用途 |
| --- | --- |
| `diag.sh` | 环境自检（只读），判断该在系统内清还是走 U 盘救援 |
| `self-wipe.sh` | 在当前系统里直接清盘（不需要 U 盘/网络） |
| `wipe-live.sh` | U 盘救援模式清盘（系统内卡死或识别异常时用，最稳） |
| `legacy/wipe-all.sh` | 旧版整机清盘脚本，仅归档 |
| `docs/使用手册-命令版.md` | 完整操作手册 |
| `docs/清理后核实清单.md` | 清理完成后逐项核对 |
| `docs/适用边界与兼容性.md` | 适用场景、系统/存储兼容、能力边界 |

## 三步快速开始

1. 把整个 `server-wipe-pkg` 目录拷到服务器 `/root/`（不能放数据盘）
2. 先自检：

```bash
sudo bash /root/server-wipe-pkg/diag.sh
```

3. 按自检结论执行：

```bash
# 结论 1：可以在系统内清
sudo bash /root/server-wipe-pkg/self-wipe.sh --dry-run
sudo bash /root/server-wipe-pkg/self-wipe.sh

# 结论 2：不要在系统内清（U 盘救援 shell 里）
bash /mnt/tool/server-wipe-pkg/wipe-live.sh
```

确认时输入 `y` 或 `yes`。

## 执行前必须确认

- 机器上的系统、数据全部不要了
- 压测报告/日志等需要保留的内容已拷出
- 记录物理盘数量，用于判断是否存在 RAID

## 安全设计

- U 盘、可移动盘、光驱、loop/dm/md 设备自动跳过
- 系统盘判定：根设备（sysfs MAJ:MIN）优先，其次按挂载点兜底（挂 `/`、`/boot` 的盘一律按系统盘）
- 数据盘仍有挂载点或活动 LVM/RAID/加密映射时跳过，不硬写
- 只卸载 `/mnt`、`/media`、`/run/media` 下的挂载点，绝不动 `/`、`/boot`
- 任意一块盘清理失败即停止：不清系统盘、不自动重启
- 先清数据盘，系统盘最后只擦分区表/签名；全部成功才 `reboot -f`

## 数据可恢复性

默认只擦分区表/签名，系统无法启动，但数据块仍可被恢复工具扫描。
需要"数据不可恢复"时加 `--secure`（整盘覆写 0，耗时按容量）。RAID 机型还需在 BIOS/HDM 删除逻辑盘。

## 文档

- [使用手册-命令版](docs/使用手册-命令版.md)
- [清理后核实清单](docs/清理后核实清单.md)
- [适用边界与兼容性](docs/适用边界与兼容性.md)

## 发布包

- `dist/server-wipe-pkg-v1.0.7.zip`：带版本号，留档
- `dist/server-wipe-pkg.zip`：最新版，日常使用
- `archive/`：历史版本
