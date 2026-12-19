# stress 离线安装与使用说明（Kylin V10 SP3 x86_64 / aarch64）

## 1. 背景与适用环境

- 当前包版本：v1.6.0（打包时按语义化递增：修复/小改动补丁号+1，新增功能次版本号+1，破坏性变更主版本号+1）
- 本包用于在**无网络**的服务器上离线安装 Linux 压测工具 `stress`（1.0.4）。

- 适用系统：Kylin V10 SP3 2403 **x86_64** 与 **aarch64（ARM64）**（`install.sh` 按 `uname -m` 自动选包：x86_64 用 `*.x86_64.rpm`，aarch64 用 `*.aarch64.rpm`；已适配 H3C UniServer R4970 G7（2× 飞腾 S5000C，ARM64）这类国产 ARM 机型）
- 传输方式：通过 **U 盘**拷贝到服务器
- 参考服务器配置：Hygon 7380 双路 CPU（**64 物理核**）、**1024 GB 内存**（仅第 8 节的手工 `stress` 示例基于该配置；`stress-test.sh` 的正式压测参数按本机实测推导，ARM 机型同样按实测核数/DIMM 根数推导）
- 软件包：`stress-1.0.4-24.el8.<arch>.rpm`、`dmidecode-3.2-10.el8.<arch>.rpm`、`nvme-cli-1.14-3.el8.<arch>.rpm`（`<arch>` 为 x86_64 或 aarch64，两套同时内置；含 SHA256 完整性校验；dmidecode 用于自动探测内存条根数；nvme-cli 用于 check-nvme-health.sh 健康检查）

## 2. 包结构说明

```
offline-stress-pkg/
├── README.md                      本说明文档
├── install.sh                     安装脚本（含 root 检查、SHA256 校验、已装同版本检测）
├── verify.sh                      验证脚本（检查安装版本 + 10 秒冒烟压测 + dmidecode/nvme-cli 可用性）
├── stress-test.sh                 压测主控脚本入口（CPU/内存/硬盘压测：start/status/stop/review/snapshot）
├── stress-lib-common.sh           stress 公共子模块（工具/CPU 探测/DIMM 推导/参数解析）
├── stress-lib-devices.sh          stress 设备子模块（devices.txt 写入/设备名解析/disk-map.txt 生成）
├── stress-lib-snapshot.sh         stress 快照子模块（运行时证据快照/实际参数解析）
├── stress-lib-monitor.sh          stress 监控子模块（monitor-loop/状态与结束落盘）
├── stress-lib-commands.sh         stress 命令子模块（cmd_start/status/stop/review/snapshot 实现）
├── stress-report.sh               压测报告入口（单机报告 + 批次汇总：--dir/--out/--title，纯 bash+awk）
├── stress-lib-report.sh           报告子模块（判定规则/分时段聚合/报告与汇总渲染）
├── oneclick.sh                    一键压测入口（菜单/子命令：自动挂载+分窗+自动复盘+自动清理）
├── oneclick-lib-basic.sh          oneclick 基础子模块（usage/环境快照/命令显示）
├── oneclick-lib-run.sh            oneclick 运行子模块（precheck/计划/启动/等待/复盘/自动清理）
├── disk-mount.sh                  挂载辅助脚本入口（list/mount/umount/clean，硬盘压测前挂载测试盘、压测后清空数据盘）
├── disk-mount-lib-detect.sh       挂载探测子模块（系统盘识别/设备探测/状态判定）
├── disk-mount-lib-plan.sh         挂载计划子模块（build_plan/挂载点编号/重建步骤）
├── disk-mount-lib-commands.sh     挂载命令子模块（cmd_list/cmd_mount/cmd_umount/cmd_clean 实现）
├── disk-wipe.sh                   人工勾选清盘向导（清单→序号勾选→YES 双确认→释放链 swap/LVM/RAID/umount→强制释放(--force/FORCE)→wipefs -a(-f)+partprobe，零依赖独立脚本）
├── wipe-all.sh                    救援模式一键清盘（整机恢复出厂：列盘自动跳过 U 盘→y/yes 确认→释放占用→wipefs/清 GPT/清零前 64MiB→blkid 校验→清 UEFI Kylin/Linux 启动项；--dry-run/-y/--secure/--no-efi）
│   （整机清理工具已独立到 ../server-wipe-pkg/：diag.sh 自检 + self-wipe.sh 系统内清盘 + wipe-live.sh 救援清盘）
├── mount-iso.sh                   U盘+yum源脚本入口（build/mount/status/umount，构建源并配置本地源）
├── mount-iso-lib-usb.sh           U盘识别与挂载子模块（usb_disk/mount_usb）
├── mount-iso-lib-repo.sh          yum 源构建子模块（createrepo/复制/写 repo 文件）
├── mount-iso-lib-commands.sh      mount-iso 命令子模块（cmd_build/cmd_mount/cmd_status/cmd_umount 实现）
├── usb-eject.sh                   U盘安全弹出脚本入口（自动识别并卸载全部挂载点，--poweroff 可断电）
├── usb-eject-lib.sh               usb-eject 子模块（卸载/断电弹出/占用排查）
├── usb-mount-guide.md             U盘挂载操作说明（未挂载时先看这个，纯命令可直接复制）
├── factory-reset-guide.md         整机恢复出厂（清盘）手册：Kylin 救援模式跑 wipe-all.sh 清空全部磁盘 + 清残留 UEFI 启动项
├── operation-manual.md            压测操作手册（三类机型 CPU/内存/硬盘实操）
└── rpms/
    ├── stress-1.0.4-24.el8.x86_64.rpm       stress RPM（x86_64）
    ├── dmidecode-3.2-10.el8.x86_64.rpm      dmidecode RPM（x86_64，自动探测内存条根数）
    ├── nvme-cli-1.14-3.el8.x86_64.rpm       nvme-cli RPM（x86_64，check-nvme-health.sh 健康检查）
    ├── stress-1.0.4-24.el8.aarch64.rpm      stress RPM（aarch64/ARM64）
    ├── dmidecode-3.2-10.el8.aarch64.rpm     dmidecode RPM（aarch64）
    └── nvme-cli-1.14-3.el8.aarch64.rpm      nvme-cli RPM（aarch64）
```

拷贝时请**保持整个目录结构不变**：各入口脚本通过 `source` 加载同目录的 `*-lib-*.sh` 子模块，**整个目录（含全部 15 个 lib 子模块）必须整体拷贝**，缺失任一 lib 文件入口脚本会提示"缺少模块文件"并退出；脚本另按相对路径 `rpms/` 定位 RPM 文件。

> `oneclick.sh` 每次运行会在批次目录 `/root/stress-test/oneclick-<时间>/` 下**自动生成**三个记录文件（命令清单 + 重放脚本 + 环境快照）（不属于离线包内容，随每次执行重建）：
>
> | 文件 | 用途 |
> |---|---|
> | `commands.txt` | 本次实际执行过的命令逐条记录（可直接复制重跑；复盘命令自动去重） |
> | `commands.sh` | 可重放的启动脚本（含 shebang、批次路径、重放警告；只含挂载与各任务启动命令，不含复盘；权限 0644；**执行它会重新发起一轮压测**） |
> | `env.txt` | 本次执行环境快照（`BATCH`/`MODE`/`START_TIME`/`TIMEOUT`/`STRESS_TEST_ROOT`/`STRESS_TEST_SH`/`DISK_MOUNT_SH`/`TERM_KIND`/`POLL_INTERVAL`/`READY_TIMEOUT`/`REBUILD`/`SHOW_CMD`/`CLEANUP`） |

## 3. U 盘拷贝步骤

> **U 盘还没挂载？** 先按 [usb-mount-guide.md](usb-mount-guide.md) 复制命令完成挂载（纯手工命令，不依赖包内脚本），再回来做拷贝。

**主路径（推荐）：拷贝整个目录**

1. 在联网的机器上（或直接从资料交接处）拿到 `offline-stress-pkg` 目录；
2. 将**整个 `offline-stress-pkg` 目录**拷贝到 U 盘（保持目录层级不变）；
3. 服务器上插入 U 盘，挂载后把整个目录拷到服务器，例如：

```bash
# 以挂载点为 /mnt/usb 为例（具体路径以实际挂载为准）
mkdir -p ~/offline-stress-pkg
cp -r /mnt/usb/offline-stress-pkg/* ~/offline-stress-pkg/
cd ~/offline-stress-pkg
```

> 说明：若为了方便将包打成 zip 拷贝，服务器上**必须已安装 unzip** 才能解压；**若服务器缺 unzip，请直接使用目录拷贝方式**，不要依赖 zip。

## 4. 安装

在包目录下执行：

```bash
sudo bash install.sh
```

- 已是 root 用户时直接执行 `bash install.sh` 即可；
- **非 root 且未加 sudo 时，脚本会提示并退出**（提示：请以 root 运行：sudo bash install.sh）；
- 脚本会自动完成：架构判定（`uname -m` → x86_64 / aarch64，其它架构直接报错退出）→ root 检查 → RPM 文件存在性检查（stress 缺失退出；dmidecode/nvme-cli 缺失只告警跳过）→ SHA256 完整性校验 → 已安装同版本检测（已装或命令已可用则提示"已安装/已可用"并跳过）→ 逐个 `rpm -Uvh` 安装 `stress`、`dmidecode` 与 `nvme-cli`；
- 安装成功输出 `stress 安装成功：stress-1.0.4-24.el8.<arch>`、`dmidecode 安装成功：...` 与 `nvme-cli 安装成功：...`，退出码 0；其中 **dmidecode / nvme-cli 属可选组件，安装失败只告警不阻断**（stress 失败才退出 1）。
- 若目标机不允许安装 dmidecode，`stress-test.sh` 仍可通过 EDAC 或手动 `--vm` 完成内存压测（见操作手册边界说明）。

### 4.1 一键压测（推荐）

装完 `stress` 后，用 `oneclick.sh` 一条命令跑完整个流程。

**引导菜单**（直接运行 `oneclick.sh` 进入；当前超时默认 10h，可用 `--timeout` 覆盖）：

```text
==== 一键压测 ====
  1) 求稳强度压测（CPU+内存组合 + 每盘独立 + 系统盘；参数自动推导，保守）
  2) 中高强度整机压测（同上任务构成；参数按朋友规则推导，FULL_* 显式设置可覆盖）
  3) 测 CPU+内存（排除硬盘）
  4) 只测硬盘（数据盘）
  5) 只测系统盘
  6) 只测 CPU
  7) 只测内存
  8) 查看状态
  9) 生成复盘
  10) 清空数据盘（全部非系统盘、非U盘；卸载并 wipefs 整盘，需 y 确认）
  0) 退出
当前超时：10h（可用 --timeout 覆盖）
```

菜单项对应子命令（CLI 等价，均可 `--timeout` 指定时长）：

| 菜单项 | 子命令等价 | 说明 |
|---|---|---|
| 1 求稳强度压测 | `all` | 全测：自动挂载 + CPU+内存组合 + 每盘 HDDxx + 系统盘；参数按本机实测自动推导（保守） |
| 2 中高强度整机压测 | `full` / `--high` | 任务构成同上；参数默认按朋友规则推导（CPU≈逻辑线程×70%、VM=DIMM 根数、vm-bytes=脚本单根推导不裁剪），`FULL_*` 显式设置可覆盖 |
| 3 测 CPU+内存（排除硬盘） | `all --no-hdd` | 仅 CPU+内存，跳过自动挂载；与 `--rebuild` 互斥 |
| 4 只测硬盘（数据盘） | `hdd` | 每块数据盘独立 HDDxx 任务 |
| 5 只测系统盘 | `sysdisk` | 根文件系统压测（`/stresstest-hdd`，不分区不格式化） |
| 6 只测 CPU | `cpu` | 仅 CPU 压测 |
| 7 只测内存 | `mem` | 仅内存压测（固定 `--vm-keep`） |
| 8 查看状态 | `status` | 查看最近批次任务状态 |
| 9 生成复盘 | `review` | 重新生成最近批次汇总复盘 |
| 10 清空数据盘 | `clean` | 卸载并 wipefs 清空全部非系统盘、非U盘（交互 y/N 确认；不进批次） |
| 0 退出 | — | — |

```bash
sudo bash oneclick.sh                # 进入引导菜单（见上）
sudo bash oneclick.sh all --timeout 10h
sudo bash oneclick.sh hdd --timeout 8h
sudo bash oneclick.sh all --no-hdd --timeout 10h   # 排除所有硬盘（数据盘+系统盘），仅测 CPU+内存（COMBO peer=0）；跳过自动挂载，与 --rebuild 互斥
sudo bash oneclick.sh full --timeout 10h           # 中高强度整机压测：全盘挂载 + COMBO 高强度参数 + 每盘 HDDxx + 系统盘
sudo bash oneclick.sh --high --timeout 10h         # 一键中高强度整机压测（等价 full，不弹菜单）
sudo bash oneclick.sh all --high                   # 等价 full（中高强度整机压测）
sudo bash oneclick.sh clean                        # 清空全部非系统盘、非U盘（交互 y/N 确认；不进批次）
```

要点：

- **全测任务构成（顺序即启动顺序）**：自动挂载（`disk-mount.sh mount --disks all --yes`）→ **COMBO**（CPU+内存组合任务：一个终端、一个结果目录，不再拆成 CPU、内存两个任务）→ **每块数据盘一个 `HDDxx` 任务**（独立终端、独立结果目录）→ **SYSDISK**（系统盘任务，`--sysdisk-only`，独立终端）；
- **`full` 中高强度整机压测**：编排结构与 `all` 完全一致（自动挂载 → COMBO 先启动 → 每盘 HDDxx → SYSDISK），COMBO 参数默认按**朋友规则**推导中高强度值（CPU≈`round(逻辑线程×70%)`、VM=DIMM 根数、vm-bytes=脚本单根推导公式 单条容量−`max(单条/8,6G)`，如 32G 条→26G、64G 条→56G），推导值作为**显式参数**写入 COMBO 计划、`--vm-bytes` 只告警不裁剪；`FULL_*` 显式设置可覆盖（显式优先，未设置项仍由推导补齐）；CPU 推导的 SMT 兜底与自动推导一致（ARM64 未知按 1、x86 未知按开 2），物理核数明显少于逻辑线程 1/4 时打印"物理核探测结果异常"并回退 `round(nproc×70%)`：
  - 默认参数：按朋友规则推导——未设置 `FULL_CPU`/`FULL_VM`/`FULL_VMBYTES` 时由脚本按本机实测推导（如 64 逻辑线程/12×32G → `--cpu 45 --vm 12 --vm-bytes 26G`）；显式设置任一项时该项固定为所给值，其余项继续按推导补齐；
  - 换机器可用环境变量覆盖：`FULL_CPU` / `FULL_VM` / `FULL_VMBYTES`（如 `FULL_VMBYTES=32G sudo bash oneclick.sh full --timeout 10h`）；**未设置时按朋友规则推导**，无需手动调参；
  - **求稳 vs 中高一句话**：`all`（求稳）= 脚本按本机实测自动推导参数（保守，受三道上限约束自动下调）；`full` / `--high`（中高）= 按朋友规则推导 CPU≈70% + 内存脚本单根推导（如 5380 → 45/12/26G=312G），推导值显式下发、不裁剪（强度优先，靠页缓存兜底），**大内存 + 多盘并发下注意观察是否抖动 / OOM**；`--rebuild` 对 full 生效（同 all 口径），`--no-hdd` 仅 all 模式支持（full 带 `--no-hdd` 会报错）；
- **`--high` 一键中高**：`sudo bash oneclick.sh --high --timeout 10h` 无模式直接启动中高强度整机压测（等价 `full`，不弹菜单）；`sudo bash oneclick.sh all --high` 亦等价 `full`。与 `--no-hdd` **互斥**（中高强度必含硬盘，同时给出报错）；`cpu`/`mem`/`hdd`/`sysdisk` 带 `--high` 时提示"仅对整机（all/full）生效，本次忽略"；参数覆盖口径同 `full`（`FULL_CPU` / `FULL_VM` / `FULL_VMBYTES`）。
- **COMBO 只跑 CPU+内存**：oneclick 自动为 COMBO 传 `--peer-disks <数据盘数+1>`，让内存计划把同时在跑的各数据盘与系统盘计入页缓存预留（`cap_disk`），但 COMBO 内不启动任何 hdd 进程，每块盘只由自己的 `HDDxx` 任务压一次；
- **硬盘数量影响压测（N = 数据盘数，含 1 路系统盘）**：盘数越多，内存分配上限越低、页缓存余量越紧，是内存参数的关键变量：
  - **公式**：`cap_disk(N) = MemTotal − ((N+1)×12 + 8) G`（`hdd-bytes` 默认 10G 时，12 = 每盘 10G×1.2 页缓存预留 + 8G 系统）；
  - **`all`（求稳，自动响应）**：单 worker 从 26G 按 `min(模块×88%, MemTotal×92%, cap_disk(N))` 逐 GiB 下调——N=4→25G（300G/78%）、N=7→22G（264G/69%）、**N=14→15G（180G/48%）**、N=20→9G（108G/28%）。盘越多内存压得越低，**N≥14 时内存已明显测不到位**；
  - **`full`（中高，默认按朋友规则推导不裁剪；FULL_* 显式设置时固定不裁剪）**：默认按朋友规则推导（CPU≈逻辑线程×70%、vm-bytes=脚本单根推导），推导值显式下发、**不受三道上限裁剪**（`--vm-bytes` 只告警）；显式设置 `FULL_VMBYTES`（如 288G）时固定不裁剪——页缓存可回收余量 ≈ MemTotal−288−系统 ≈ 78G；写盘页缓存峰值 = N×10G，**N≥8 时需求超余量**（持续刷盘回写、IO 波动，需监控 `free -h` / `sar -r` / `dmesg | grep -i oom`），N 更大建议降 `FULL_VMBYTES`；
  - **CPU**：N 越大 IO 线程需求越大，显式设置 `FULL_CPU` 时（如 45 ≈ 逻辑线程 70%，14 盘口径）20+ 盘建议评估降到 40；
  - **调参**：`FULL_VMBYTES ≈ (MemTotal − 系统 − N×12) / VM`（保守预留 1.2 倍盘流），`all` 无需手动（自动重算）。完整推导见 `docs/硬盘数量对压测方案的影响-20261120.md`；
- **数据盘默认复用（不清盘）**：自动挂载**默认复用已有文件系统**——有分区时取**序号最小的容量达标（≥12G）分区**（分区无文件系统时自动 `mkfs.ext4 -m 0` 该分区；所有分区都不达标则跳过该盘并提示 `--rebuild`），无分区但整盘已有文件系统直接挂载，空盘才整盘格式化；`blkid` 探测失败（重试 5 次）的盘不格式化、直接跳过，其他盘继续（最终退出码 1）；
- **`--rebuild` 会清空数据盘**：`sudo bash oneclick.sh all --rebuild` / `sudo bash oneclick.sh hdd --rebuild` / `sudo bash oneclick.sh full --rebuild` 会卸载旧 `/mnt/HDD*`、清空该盘分区表、重建 1 个 GPT 分区并格式化；菜单选 `1`（求稳）/ `2`（中高）/ `4`（只测硬盘）时会先询问 `是否重新分区并格式化数据盘？(y/N)：`，**默认 N**（直接回车 = 复用）；未指定 `--rebuild` 时输出 `未指定 --rebuild，本次复用已有文件系统；如需重建请加 --rebuild`；`sysdisk` / `cpu` / `mem` 带 `--rebuild` 会被忽略并提示仅对 all/hdd/full 生效（full 与 all 同口径，`--rebuild` 生效）；
- **`--dry-run` 预演挂载**：`bash disk-mount.sh mount --disks all --dry-run` 只打印执行计划、不写任何数据（也不写 `mount.log`），适合正式挂载前核对盘符与动作；
- **每块数据盘一个窗口**，窗口标题为 `压测-HDDxx`；COMBO 窗口为 `压测-组合CPU+内存`，系统盘为 `压测-系统盘`（单资源模式另有 `压测-CPU` / `压测-内存`）；无图形环境（SSH、无 `DISPLAY`）自动降级为后台并行执行，输出写入批次目录的 `<任务>.out`；
- **失败策略**：**COMBO 启动失败 → 中止本批次**，不再启动数据盘与系统盘，批次退出码 1（核心 CPU+内存负载未起来）；**数据盘 / SYSDISK 启动失败 → 记录到 `failed-tasks.txt` 后跳过**，继续启动其余任务，批次最终退出码 1，`summary.txt` 的"启动失败（跳过、未计入复盘）"列出失败任务；
- **自动复盘**：全部结束后自动逐个 `review` 并生成汇总 `summary.txt`，位置为 `/root/stress-test/oneclick-<时间>/summary.txt`（存在异常结论、任务启动失败，或自动挂载阶段存在跳过/失败盘时，批次退出码 1；summary 会标注 `自动挂载: 存在跳过/失败盘（退出码 N…）` 与"启动失败（跳过、未计入复盘）"清单）；
- **自动清理数据盘**：all/full/hdd 批次复盘后**默认自动清空本批数据盘**（范围 = 批次目录 `cleanup-devices.txt` 记录的本批盘整盘名），`--no-cleanup` 关闭；盘已不存在、或盘上出现非 `/mnt/HDD*` 挂载点（业务数据）时自动跳过并在 summary 标注，不整批失败；清理失败只标注并提示手动命令，**不改变复盘结论与批次退出码**（详见 4.3 压测后清理）；
- **命令可见性**：每个任务启动前主终端打印 `[<时间>] 任务 HDD01 将执行：` 与其后的 `  $ bash <包绝对路径>/stress-test.sh start hdd --timeout 10h --dirs /mnt/HDD01`；自动挂载前打印 `  $ bash <包绝对路径>/disk-mount.sh mount --disks all --yes`；复盘前打印 `  $ bash <包绝对路径>/stress-test.sh review --dir <结果目录>`。窗口内首屏也有同样的启动命令 banner（`==== HDD01 启动命令 ====` / `  $ …` / `======================`）；
- **命令落盘**：上述命令写入批次目录的 `commands.txt`（逐条可复制）与 `commands.sh`（可重放启动）；同目录另生成 `env.txt`（环境快照），用途见第 2 节；启动失败时始终单独打印“该任务压测命令（可直接复制重跑）：”；
- **`--quiet` 静默**：`sudo bash oneclick.sh all --quiet`（或 `ONECLICK_SHOW_CMD=0 sudo -E bash oneclick.sh all`）关闭终端命令打印，三个命令文件照常生成；
- **高级用户：`--peer-disks N`（仅 `start combo` / `start mem`）**：显式声明"同时另有 N 路并发 hdd 流"，只参与内存预留与展示（`cap_disk` 按 `max(实际盘目录数+--sysdisk, N)` 计算），**不启动任何 hdd 进程**；`start cpu` / `start hdd` 收到时只告警、不改变行为；取值须为非负整数，`--peer-disks 0` 表示纯 CPU+内存。**该参数一旦出现即禁用自动 glob**——combo/mem 不再扫描 `/mnt/HDD*`，只有显式 `--dirs` 才会在 combo 内启动 hdd 进程，从而避免与外部每盘任务重复压盘；未出现该参数时保持原有自动扫描行为。oneclick `all` 会自动传给 COMBO（值 = 数据盘数 + 1），手工单测一般无需关心。
- 其它子命令：`sudo bash oneclick.sh status` 查看最近批次状态（有批次且存在 `commands.txt` 时会额外提示 `查看本次执行过的命令：cat <批次>/commands.txt`），`sudo bash oneclick.sh review` 重新生成复盘。

### 4.2 自动挂载默认行为（disk-mount.sh mount）

`disk-mount.sh mount` **默认不清盘**，按现场口径逐盘决策：

| 盘状态 | 默认动作 |
|---|---|
| 已挂载（含 LVM/RAID 后代） | 跳过，不重复挂载 |
| 有分区 | 取**序号最小的容量达标（≥12G）分区**：分区有文件系统 → 直接挂载；分区无文件系统 → `mkfs.ext4 -m 0 <分区>` 后挂载；所有分区都不达标 → 跳过该盘、计失败（提示 `--rebuild`） |
| 选中源为 LVM 物理卷（`LVM2_member`，整盘或分区） | 只读解析 PV → VG → LV，`vgchange -ay <该 VG>` 后挂载其逻辑卷；该 VG 含系统盘 PV → 跳过计失败 |
| 无分区、整盘有文件系统 | 直接挂载整盘，不重新格式化 |
| 无分区、空盘 | `mkfs.ext4 -m 0 <整盘>` 后挂载 |

> 分区枚举一律**排除 msdos 扩展分区容器**（`0x5`/`0xf`/`0x85`，本身无文件系统、只是逻辑分区的容器）；被选中的分区若文件系统类型为 `swap` / `crypto_LUKS` / `linux_raid_member`，计划阶段即跳过并提示（`分区 sdx1 为 swap，不可直接挂载；请用 --rebuild`），不会等到执行阶段 mount 失败。

要点：

- **多分区盘只测"序号最小的容量达标分区"**：有分区的盘不再固定取首分区，而是按分区序号升序取**第一个容量 ≥ 12G**（`STRESS_MIN_PART_MIB`，默认 12288 MiB）的分区——避免挂上 1G 这类小首分区后压测立刻 ENOSPC；
  - 选中的就是首分区、且盘上多于一个分区：计划附注 `本盘有 N 个分区，仅测第一个达标分区（sdb1，xxxG）；需要整盘覆盖请用 --rebuild`；
  - 选中的不是首分区：计划附注 `首分区 sda1 容量 1G 不足 12G，改用 sda2（446G）`；
  - 所有分区都 < 12G：该盘跳过、**计入失败**，提示 `所有分区容量均小于 12G（最大 8000M），请用 --rebuild 整盘重建或手工调整分区`；
- **扩展分区不参与默认格式化**：msdos 扩展分区（`0x5`/`0xf`/`0x85`）本身不当作可测分区，只在逻辑分区里按"序号最小的容量达标分区"选；若只发现扩展分区容器，或存在分区表但解析不到可用分区，该盘跳过、不自动格式化（需要重建请加 `--rebuild`），批次退出码 1；
- **blkid 失败不格式化**：每个设备最多探测 5 次（间隔 1 秒），仍失败则跳过该盘、其他盘继续，结束时退出码 1，并汇总 `因 blkid 失败跳过：sdb（5 次探测均失败，未格式化）`；
- **LVM 物理卷（`LVM2_member`）**：选中的整盘或分区若为 LVM PV，计划阶段**只读**解析 `pvs`（PV → VG）与 `lvs`（VG → LV），执行阶段只 `vgchange -ay <该 VG>` 激活**目标 VG** 再挂载该 LV：
  - **系统盘 PV 硬拒绝**：该 VG 的任一 PV（或其父盘）属于系统盘 → 跳过该盘并计失败（`PV /dev/sde1 所在 VG=vg00 含系统盘 PV，禁止挂载`），避免挂载到落在系统盘上的 LV；
  - **只选可直接挂载的逻辑卷**：`devices` 含本次 PV、容量 ≥ 12G、未被打开、未挂载，且卷类型为普通线性卷（`lv_attr` 首位 `-`）或稀疏卷 `V`；计划里直接展示真实 LV 路径（`PV /dev/sde1 → VG vg00 → LV /dev/vg00/lv_data（488G）`）；
  - 缺 `pvs`/`lvs`/`vgchange`、无 VG、无达标 LV、激活失败均跳过计失败；缺命令时提示安装 `lvm2`；
- **挂载后容量复核（所有动作）**：`mount` / `mkfs_mount` / `lvm_mount` / `rebuild` 挂载成功后都用 `df` 复核可用空间，< 10G（`STRESS_MIN_AVAIL_MIB`，默认 10240 MiB）则立即 `umount` 该挂载点、打印 `挂载点 /mnt/HDD01 剩余空间 5G 不足 10G，已卸载并跳过该盘`、计入失败；卸载不掉时文案为 `仍处于挂载状态（卸载失败），请手工 umount`（`df` 取不到数按"无法复核"放行）；
- **挂载点编号不复用**：已占用的 `/mnt/HDDnn` 不会被覆盖，按最小可用编号分配（如已挂 `HDD01`，新盘用 `HDD02`）；
- **`--rebuild` 会清空该盘分区表**：卸载 `/mnt/HDD*` 旧挂载 → `parted mklabel gpt` → `mkpart primary ext4 1MiB 100%` → `partprobe` → `mkfs.ext4 -m 0 <分区>` → 挂载分区（NVMe 为 `p1`，不盲拼）；同盘存在非 `/mnt/HDD*` 挂载点（含 LVM/RAID 后代，如业务目录 `/data`）时整盘跳过、不做任何写操作；重建挂载后同样做 ≥10G 可用空间复核（`STRESS_MIN_AVAIL_MIB`），不足则卸载并计失败；
- **`--dry-run`**：`bash disk-mount.sh mount --disks all --dry-run`（等价 `DRY_RUN=1`）只打印计划、末尾输出 `（DRY RUN，未执行）`、不写 `mount.log`，退出码与真实执行一致；
- **系统盘永不参与**：`df /` 识别到的系统盘在任何模式都不分区 / 不格式化 / 不挂载；系统盘识别不可靠（如 `df /` 为 `/dev/root`）时，非 dry-run 直接中止、不执行任何写操作；
- **容量门槛可调（新增两个环境变量）**：`STRESS_MIN_PART_MIB`（选分区/逻辑卷的最小容量，默认 `12288` = 12G；空/非数字/<1024 回落 12288）与 `STRESS_MIN_AVAIL_MIB`（挂载后 `df` 复核的最小可用空间，默认 `10240` = 10G；同样回落 10240）。后者单列是因为 `mkfs` 元数据开销会让 12G 分区只剩约 11.6G 可用，用 10G 复核才不会"自己卸自己"。

### 4.3 压测后清理

压测结束、结果已拷回后，可一键清空数据盘（恢复到空白状态，便于下次直接重建或交接）。

**一键全测自动清理**：`oneclick` 的 `all` / `full` / `hdd` 批次**默认开启**——复盘结束后自动清空**本批数据盘**（范围 = 批次目录 `cleanup-devices.txt` 中记录的本批数据盘整盘名）；不需要时加 `--no-cleanup` 关闭（`sudo bash oneclick.sh all --no-cleanup`）。清理结果追加进批次 `summary.txt`（`数据盘清理: ...`）；盘已不存在、或盘上出现非 `/mnt/HDD*` 挂载点（业务数据）时自动跳过并在 summary 标注，不整批失败；清理失败只标注并提示手动命令，**不改变复盘结论与批次退出码**。菜单项 **10「清空数据盘」** 等价手动 `bash oneclick.sh clean`（交互 y/N 确认，不进批次）。

**手动清空（disk-mount.sh clean）**：

```bash
sudo bash disk-mount.sh clean                        # 清空全部非系统盘、非U盘（逐盘打印计划后 y 确认）
sudo bash disk-mount.sh clean --disks sdb,sdc        # 只清指定盘（分区自动归一为整盘）
sudo bash disk-mount.sh clean --disks sdb,sdc --yes  # 跳过 y 确认（供脚本化调用）
sudo bash disk-mount.sh clean --dry-run              # 只打印执行计划，不执行任何写操作
```

- **语义**：逐盘 `umount` 全部子树挂载点（含业务挂载点盘，计划中醒目标注、需自行确认）→ `wipefs -a <整盘>` 清空文件系统/分区表签名 → `partprobe` 刷新，盘回到**空白状态**（无分区、无签名）；只清理、**不重建分区表**（重建用 `mount --rebuild`）；
- **不影响 SMART 数据**：`wipefs` 只清块设备上的签名，**不读写 SMART 属性**——清理后盘的**通电时间、通电次数**等统计保持不变；
- **安全**：**系统盘与 U 盘永不清理**——默认范围只含非系统盘、非U盘；`--disks` 显式指定系统盘/U 盘/不存在的盘直接拒绝退出（退出码 1）；系统盘识别不可靠时非 dry-run 中止、零写操作；空白盘自动跳过；执行前必打印计划并要求 `y` 确认。

**人工勾选清盘（disk-wipe.sh，零依赖最小向导）**：

```bash
sudo bash disk-wipe.sh                        # 交互：打印盘清单 → 输入序号（空格分隔，如 1 3）→ 输入 YES 确认 → 清空
sudo bash disk-wipe.sh --force                # 选中的盘直接走强制释放（不逐盘询问 FORCE）
bash disk-wipe.sh --dry-run                   # 只打印清单与释放链，不询问、零写操作（退出 0）
bash disk-wipe.sh --dry-run --force           # 只打印强制路径的完整释放链，零写操作（退出 0）
sudo bash disk-wipe.sh --disks sda,sde --yes  # 非交互指定盘（--yes 跳过 YES 确认，仍打印清单）
```

- **与 `disk-mount.sh clean` 的区别**：`disk-wipe.sh` 是"**人工勾选 + 双确认**（序号 + `YES`）"的最小向导，**不 source 任何 `disk-mount-lib-*.sh`**（零依赖，只做清盘、不做挂载），也**不做 `wipefs -n` 空白盘探测与业务挂载点醒目标注**（清单里只给出签名与挂载点，由人工判断后再清）；
- **清单与拒绝**：表格逐行列出全部物理盘（序号/盘名/容量/总线/分区数/型号/序列号/当前签名/挂载点/备注），系统盘标 `系统盘，禁止`、U 盘标 `U 盘，禁止`；交互勾选受保护盘会被拒绝且不计入，`--disks` 指定受保护盘直接拒绝并退出（退出码 1，零写操作，**`--force` 也不放行**）；
- **释放链（逐级打印日志，解决"盘被占用/设备忙就不擦了"）**：`swapoff`（该盘或其分区在 swap 中）→ `vgchange -an <VG>`（分区 `blkid` = `LVM2_member`，再按 `pvs` 查所属 VG；`dmsetup` 残留映射逐个 `dmsetup remove`）→ `mdadm --stop /dev/mdX`（该盘是 md/RAID 成员）→ `umount` 全部挂载点（`findmnt` ∪ `lsblk` 收集，**按路径深度倒序、先子后父**，路径含空格整串处理；失败再 `umount -l` 懒卸载）→ **强制释放（仅确有占用时：`--force` 或交互输入 `FORCE`）** → `wipefs -a <整盘>`（强制释放后或 `wipefs` 报忙时才用 `wipefs -a -f`）→ `partprobe` → `blkid` 校验；
- **系统盘关联校验（整盘拒绝，退出码 1）**：LVM 的 VG 里只要有一个 PV 上溯到**系统盘**（例如 `pvs` 显示 `/dev/sda2 vg00` + `/dev/sdb1 vg00`），或根文件系统落在该 VG 的 `/dev/mapper/<vg>-*` 上 → **不执行 `vgchange -an`、不 `dmsetup remove`、不 `wipefs`**，判 `未清空：/dev/<盘>（VG <vg> 含系统盘 PV，请先 pvs -S vg_name=<vg> 人工确认）`；md 的成员里只要有一个在**系统盘**（或根文件系统依赖该 md）→ **不 `mdadm --stop`、不 `wipefs`**，同样整盘拒绝；查询不到依赖关系时按不安全处理（fail-closed）；
- **释放不彻底不擦盘（退出码 1）**：`vgchange -an` / `mdadm --stop` 返回非 0 → 该盘直接判失败，不擦除、不 `partprobe`；`wipefs` 前还会检查 `lsblk` 里是否仍有 `lvm`/`raid*`/`crypt` 映射（holders），有则同样不擦除；
- **强制释放的副作用**（仅在本盘**确有占用**——挂载点未卸载或 `wipefs` 报设备忙——且走了 `--force` / 输入 `FORCE` 时才发生）：`systemctl stop udisks2`（停桌面自动挂载，避免卸载后被重新挂上；**属全机副作用**，所有盘的桌面自动挂载都会暂停，含被保护的 U 盘）、按 `fuser -vm` 先打印占用清单再 `fuser -km` **结束占用该盘的进程**、对仍失败的挂载点 `umount -l` 重试；仍被占用则打印 `lsblk`（含 holders）/`findmnt`/`fuser -vm` 结果，该盘判 `未清空（仍有挂载点）`，**仍不擦除**（fail-safe 不破坏正在使用的盘）；**干净盘加 `--force` 不会停 udisks2、不会 `fuser -km`，只用 `wipefs -a`**；
- **交互提示 `FORCE`**（未加 `--force` 时）：逐盘执行到卸载步骤后若仍有挂载点未卸载（或 `wipefs` 报设备忙），打印占用清单并提示
  `/dev/sdb 仍被占用（挂载点：/run/media/root/xxx；进程见上）。输入 FORCE 强制处理该盘（会停止 udisks2、结束占用进程、懒卸载），其它输入跳过该盘：`，
  只有输入大写 `FORCE` 才继续强制，其它输入跳过该盘并计失败（退出码 1）；`--disks … --yes` 属非交互模式不会弹提示，盘被占用时请显式加 `--force`；
- **动作与校验**：`wipefs` 失败时判 `未清空（设备忙）` 并打印 `fuser -vm` / `lsof | grep` 占用排查命令、其它盘继续处理（退出码 1）；`blkid` 按 util-linux 语义判定：退出码 `0`/`2` 且有输出 = `仍有签名：…`（未清空，退出码 1）、退出码 `0` 且无输出 = `已清空（无签名）`、退出码 `2` 且无输出 = 同样 `已清空（无签名）`（util-linux 用 2 表示"未找到任何签名"）、其它退出码或 `blkid` 报错 = `校验失败（未验证，请手工执行 blkid /dev/<盘> 确认）`（计为该盘失败，退出码 1）；
- **退出码**：`0` 全部成功、`1` 存在失败/被拒绝的盘或用法错误、`2` 用户取消（直接回车 / 空输入 / 输入非 `YES`，零写操作）；汇总区分"已清空"、"未清空（仍有挂载点）"、"未清空（设备忙）"、"未验证"；清空后盘为无分区空盘，压测会整盘 `mkfs.ext4` 后挂载。

**救援模式一键清盘（wipe-all.sh，整机恢复出厂）**：

```bash
bash wipe-all.sh               # 救援 shell 内：列出内部盘（U 盘自动跳过）→ 输入 y/yes → 清空全部内部盘
bash wipe-all.sh --dry-run     # 只列清单与磁盘结构，零写操作
bash wipe-all.sh -y            # 跳过确认（脚本化调用）
bash wipe-all.sh --secure      # 清完后再整盘覆写 0（数据不可恢复，耗时按容量）
bash wipe-all.sh --no-efi      # 不清理 UEFI 里的 Kylin/Linux 启动项
```

- **运行环境**：只能从 **U 盘救援模式**运行（Kylin 安装盘 → Troubleshooting → Rescue → `3) Skip to shell`）；在已安装的系统里运行会被直接拒绝（根文件系统在内部盘上），避免自清系统盘；
- **动作**：列盘（`TYPE=disk`，跳过 `TRAN=usb`/可移动盘/光驱/loop/md/dm）→ 输入 `y/yes` 确认 → `swapoff -a`/`vgchange -an`/`mdadm --stop`/`dmsetup remove_all` → 卸载挂载点 → 逐盘 `wipefs -a`（失败升 `-f`）→ `sgdisk --zap-all` → 清零前 64MiB → `partprobe` → `blkid` 校验；
- **启动项**：默认删除 UEFI 启动项中标签含 `Kylin`/`Linux` 的项（USB/网络项保留）；救援镜像无 `efibootmgr` 时提示去 HDM 手工删；
- **退出码**：`0` 全部清空、`1` 有失败/环境不符、`2` 用户取消；完整流程与验收清单见 `factory-reset-guide.md`。

**现系统自毁式清盘（self-wipe.sh）**：

已独立为整机清理工具 `server-wipe-pkg`，见仓库根目录 `../server-wipe-pkg/`：

```bash
sudo bash ../server-wipe-pkg/diag.sh              # 先自检（只读）
sudo bash ../server-wipe-pkg/self-wipe.sh         # 系统内清盘
bash ../server-wipe-pkg/wipe-live.sh              # U 盘救援清盘
```

- 仅用于"系统确定报废、机器恢复裸机"：执行成功后重启即无可启动系统；
- 顺序固定：清数据盘 → 系统盘最后只擦签名/分区表 → `reboot -f`；任一块盘失败即停止，不清系统盘、不自动重启；
- 识别不到系统盘时直接中止（fail-closed）；挂 `/`、`/boot` 的盘一律按系统盘处理；
- U 盘/可移动盘/光驱/loop/md/dm 自动跳过。

### 4.4 结果判定要点

`stress-test.sh review` 生成 `summary.txt`，首行按以下**优先级**给出 `结论:`（后者不覆盖前者）：

1. **内核 I/O 错误 → 异常**：`dmesg` 增量命中 `EXT4-fs error`、`I/O error`、`Buffer I/O error`、`blk_update_request`、`critical medium error`、`ata`/`nvme` 错误等即判 `异常（内核 I/O 错误，见 error.log）`，**即使 `status.txt` 为 `OK` 也不覆盖**；错误按设备归因（`devices.txt` 记录本任务分区名 + 整盘名 + `lsblk` KNAME），报错行带 SN 标注 `dmesg io: (dev=nvme2n1 SN=SH231801357) <原始行>`（SN 经 sysfs 零依赖采集），其他盘的报错进入 `error-unattributed.log`（未归因日志同样标注 `dmesg io 未归因: (dev=X SN=Y) <行>`；无 SN 时保持原样），只计数、不污染本盘结论（summary 中显示 `未归因内核 I/O 错误 N 条`）；每次 `start` 还会在结果目录生成 `disk-map.txt`（全机数据盘定位表，每行 `设备名 | SN | 挂载点`），供按 SN 定位物理盘；
2. **ENOSPC → 空间不足（非磁盘故障）**：命中 `No space left on device` 时结论为 `异常（空间不足 ENOSPC，非磁盘故障）`，与磁盘硬件故障区分；
3. 其他 `error.log` 命中（`检测到 stress` / `dmesg`）→ 异常；否则按 `status.txt`（`OK` 正常 / `FAILED` 异常 / `ABORTED` 按原因 / `STOPPED` 已手动停止）。
4. **执行一致性**：`review` 会把 `run-config.txt` 的计划值与 `actual-params.txt` 的实际 CPU/VM worker、`--vm-keep`、hdd Hog 数（`--hdd N` 的 N，与计划 disk_streams 比较；进程总数含 stress 父进程，包装 shell 不计，仅展示）、cwd、RSS 逐项对拍，输出 `== 执行一致性 ==` 的 PASS/FAIL/UNKNOWN。UNKNOWN（旧目录、缺字段、只有 start/60s 快照）不改变结论；FAIL 只在原结论为“正常”时改为“异常（执行与计划不一致）”，I/O/ENOSPC/STOPPED 优先级不变。

**运行时证据文件**：`runtime-snapshot.txt`（启动、60s、600s、之后每 600s 及手动 `snapshot` 的进程 cmdline/cwd/VmRSS/Threads）、`actual-params.txt`（最新实际参数）、`runtime-final.txt`（结束状态与退出码）。运行中可执行 `bash stress-test.sh snapshot <结果目录>` 手动补抓一次，仅作展示、不作为一致性证据。

**系统盘压测 = 根文件系统压测**：`--sysdisk` / `--sysdisk-only` 时压测目录固定为 `/stresstest-hdd`（不分区、不格式化、不挂载），`run-config.txt` 与 `summary.txt` 写明 `压测对象: 系统盘（根文件系统压测）` 与 `覆盖边界: 不覆盖 /boot、/boot/efi、swap、未分配空间；LVM/RAID 下写入可能跨多个物理盘`。

**压测目录必须是独立挂载点**：`start hdd` / `start combo` 启动前校验每个目录（默认 `/mnt/HDD*` 或显式 `--dirs`），未挂载或落在系统盘根文件系统上会直接拒绝（退出码 1，不启动压测）。

## 5. 验证

```bash
bash verify.sh
```

- 共 5 项检查：
  - 检查 A：`rpm -q stress` 输出以 `stress-1.0.4-` 开头（不锁架构，x86_64/aarch64 均通过；非 rpm 安装时按 `stress --version` 兜底；版本不符判 FAIL）
  - 检查 B：`stress --version` 输出包含 `1.0.4`
  - 检查 C：10 秒冒烟压测（`stress --cpu 2 --vm 1 --vm-bytes 256M --timeout 10`）
  - 检查 D：`dmidecode` 是否可用（缺失只输出 `WARN`，不影响 PASS/退出码）
  - 检查 E：`nvme-cli` 是否可用（缺失只输出 `WARN`，不影响 PASS/退出码）
- 全部通过输出 `PASS`，退出码 0；任一 `FAIL` 输出 `FAIL`，退出码 1。

**跳过冒烟压测**：若不想运行 10 秒冒烟压测（例如机器正在跑业务），可跳过：

```bash
VERIFY_SKIP_SMOKE=1 bash verify.sh
```

此时检查 C 输出 `SKIP`，A、B 通过即为 `PASS`。

压测实操见同目录 operation-manual.md

## 6. NOKEY 签名警告说明

安装时 rpm 可能输出类似警告：

```
warning: rpms/stress-1.0.4-24.el8.<arch>.rpm: Header V3/V4 RSA/SHA256 Signature, key ID xxx: NOKEY
```

原因：rpm 校验签名需要对应的 EPEL GPG 公钥，而离线服务器**未导入该公钥**，属正常现象，**不影响安装结果**。脚本以 rpm 退出码判定成败，出现 NOKEY 警告后安装仍会成功。

## 7. 卸载

```bash
rpm -e stress
rpm -e dmidecode   # 可选：仅在不需要自动探测内存条根数时卸载
rpm -e nvme-cli    # 可选：仅在不需要 check-nvme-health.sh 健康检查时卸载
```

卸载后可用 `rpm -q stress` 确认（输出"未安装"即卸载成功）。

## 8. 压测用法示例

正式压测请直接用包内 `stress-test.sh`：CPU/内存参数由脚本按**本机实测规格**自动推导（v3 通用公式），**默认命令不需要 `--model`**：

- **CPU worker** = `round(逻辑线程 × 25/32)`（逻辑线程 = 物理核 × 每核线程数，SMT 探测开=2/关=1/未知按架构兜底：ARM64 按 1、x86 默认开=2；如 64 物理核 SMT 开启（128 逻辑线程）→ 100，SMT 关闭（64 逻辑线程）→ 50，5380/7360/7380 对应 50/75/100 与 25/38/50；物理核识别失败时回退 `round(nproc × 78%)`）；
- **SMT 状态参与 CPU worker 分配**（探测顺序：`lscpu` 中英文标签 `Thread(s) per core` / `每个核的线程数` → sysfs smt → **物理核与逻辑线程比值兜底**（两者整除且商为 1/2 时采信，如 96 核/96 线程=1、48 核/96 线程=2；ARM 无 smt sysfs、lscpu 无该标签时也能判定）→ 未知；结果写入 run-config 的 `smt=` 字段；SMT 关闭时逻辑线程减半，worker 相应减半；探测结果同时用于资源计划标注与机型交叉校验；`oneclick.sh` 中高强度 full 模式与本处共用同一兜底口径）；
- **VM worker** = 实际内存条根数；**单 worker** = `单条容量 − max(6G, 单条容量/8)`（32G→26G、64G→56G、128G→112G）；
- **三道上限取最小**：`模块总容量 × 88%`、`MemTotal × 92%`、`MemTotal − (盘数 × hdd-bytes × 1.2 + 8G)`；`combo` / `mem` 的"盘数"取 `max(实际盘目录数 + --sysdisk, --peer-disks N)`（未传该参数时仅按实际盘数）。超限逐 GiB 自动下调（如 1024G/16×64G 在 12 块数据盘场景，单 worker 由 56G 自动降到 54G）。该 12 盘示例按标称容量估算，实际 MemTotal 略低，脚本按 MemTotal 计算时可能再低 1G（例如 512G 约 21G、1024G 约 53G）；
- **`mem` / `combo` 固定追加 `--vm-keep`**（内存常驻、压力持续）；`cpu` / `hdd` 不加。

```bash
bash stress-test.sh start cpu
bash stress-test.sh start mem
bash stress-test.sh start combo

# 显式覆盖示例（显式参数优先，仍受分配上限告警提示）
bash stress-test.sh start mem --vm 16 --vm-bytes 56G
```

**压测跑完出正式报告**（结论先行 + 判定表 + 分时段数据 + 异常风险 + 执行明细，纯 bash + awk 生成，报告口径见 `operation-manual.md` 第 13 节）：

```bash
# 单机：只出该机单机报告
bash stress-report.sh --dir /root/stress-test --out ./压测报告-$(date +%Y%m%d)

# 双机/多机：出 N 份单机报告 + 1 份批次汇总（--dir 可重复或逗号分隔）
bash stress-report.sh --dir /mnt/usb/A1 --dir /mnt/usb/B1 --out /tmp/rpt --title full
```

判定要点（改口径先改 `stress-lib-report.sh` 头部注释与手册 §13.5）：实跑 < 计划超时 × 95% → **不通过（时长不足）**；覆盖率分母按**计划时长**算；全部任务缺 `status.txt` → **不通过（证据缺失）**；任何缺采集依据的字段写**"未采集（缺少 xxx.txt）"**，不编造 0 值、不默认"无异常"；`--dir` 下没有 `*-combo`/`*-hdd` 时直接报错退出、不产出 md。`--title` 默认取本批第一台机器的模式（如 `full`），只影响汇总文件名与标题。

`--model <品牌-型号|auto>` 仅用于 `run-config.txt` / `review` 的机型标注与"实测线程 vs 标称线程"交叉校验，**不影响任何压测参数**（默认 `auto` 已够用）：支持海光四位数字型号（如 5380/7380/7360/9800）、AMD EPYC（如 `EPYC-7763`）、Intel Xeon（如 `Xeon-6338`）。`auto` 优先从 CPU 信息**智能识别多品牌型号**（`lscpu "Model name"` / `/proc/cpuinfo "model name"`：海光提取 `C86-3G` 后型号数字、AMD 提取 `EPYC-<数字>`、Intel 提取 `Xeon-<数字>`，兼容中英文输出），启动时打印"检测到机型 X（来源: 智能识别 CPU 信息）"并写入 `run-config.txt` 机型字段；无品牌匹配（识别失败）才回退**逻辑线程分界**（≥120→7380、≥90→7360、≥64→5380；线程不可用时按内存兜底：MemTotal ≥800G→7380、≥450G→7360、否则 5380，来源标注"逻辑线程分界/内存兜底"）。识别结果与实测逻辑线程交叉校验：不一致（偏差 >10%）时明确提示"型号识别结果与实测线程不符"；**仅海光四位数字型号与实测矛盾时才按实测线程分界修正**（如检测 5380 但实测 128 线程 → 修正为 7380），AMD/Intel 品牌型号保留品牌标注、不做分界修正（避免把 EPYC/Xeon 误标成海光档位）；型号标称未知（如 `EPYC-9999`）时跳过标称校验不误报。CPU/内存参数一律按实测推导，型号仅用于标注，显式指定如 `bash stress-test.sh start mem --model EPYC-7763` 亦可。

以下为直接调用 `stress` 的手工示例（参考 64 核 / 1024G 配置），仅用于了解原始工具用法：

> 所有示例均带 `--timeout`，压测**到时自动结束**，避免长时间占用资源；长时间压测建议用 `nohup` 放后台运行（见下文）。参数请按实际压测需求调整。

**纯 CPU 压测**（占用全部 64 物理核，每个核一个 worker）：

```bash
stress --cpu 64 --timeout 600
```

**内存压测**（16 个 worker 各申请 8G，共约 128G，注意观察内存占用）：

```bash
stress --vm 16 --vm-bytes 8G --timeout 600
```

**组合压测**（CPU + 内存同时压，共 64 worker）：

```bash
stress --cpu 64 --vm 16 --vm-bytes 8G --timeout 600
```

**后台运行 + 日志**（长时间压测，如 1 小时，放后台并记录日志）：

```bash
nohup stress --cpu 64 --vm 16 --vm-bytes 8G --timeout 3600 > stress.log 2>&1 &
```

- 查看日志：`tail -f stress.log`；结束后用 `jobs` / `ps -ef | grep stress` 确认进程已退出；
- 其它常用选项：`--hdd`（写磁盘）、`--io`（I/O 压测）、`-q`（静默输出）等，详见 `stress --help`；
- **注意事项**：`--vm-bytes` 总量不宜超过实际可用内存（本机 1024G，示例共 128G 属安全范围）；压测会显著增加 CPU 温度与功耗，请确认散热与机房环境。

## 9. 故障回退（依赖缺失时）

以下命令需 root 权限执行。

若 `rpm -Uvh` 因依赖缺失失败（如缺 `libc` 相关依赖版本不符），可将 **Kylin V10 SP3 系统 ISO** 挂载为本地 yum 源后重试：

```bash
# 挂载 ISO（以 /dev/cdrom 为例，ISO 文件时用 mount -o loop）
mkdir -p /mnt/iso
mount -o loop /path/to/Kylin-V10-SP3.iso /mnt/iso

# 配置本地源
cat > /etc/yum.repos.d/kylin-local.repo <<'EOF'
[kylin-local]
name=Kylin Local ISO
baseurl=file:///mnt/iso
enabled=1
gpgcheck=0
EOF

# 重试安装（自动解析本地依赖）
yum localinstall rpms/*.rpm -y
```

> 安装成功后无需保留本地源，可卸载 ISO：`umount /mnt/iso`，并删除 `/etc/yum.repos.d/kylin-local.repo`。

## 10. U 盘与本地 yum 源一键管理（mount-iso.sh）

`mount-iso.sh` 提供四个子命令，打通"构建源 → 写入 U 盘 → 挂载复制 → 配置本地源"：

```bash
# 进入离线包目录（按实际位置调整）
cd /root/offline-stress-pkg

# 1) 构建 yum 源（createrepo 生成 repodata，需 root）
#    RPM 来源优先级：U盘内（已挂载且含 *.rpm） > --rpm-dir > 包内 rpms/
sudo bash mount-iso.sh build
sudo bash mount-iso.sh build --rpm-dir /root/my-rpms    # ← 换成你实际的 RPM 目录

# 2) 一键：U盘挂载 → 复制源目录到 /opt/kylin-repo → 配置本地 yum 源
sudo bash mount-iso.sh mount

# 3) 查看状态
bash mount-iso.sh status

# 4) 卸载 U 盘（不影响已复制的本地源）
sudo bash mount-iso.sh umount
```

> 注意：脚本必须在包目录内执行（或写脚本绝对路径）；`build`/`mount`/`umount` 需 root（用 `sudo`），`status` 无需。`--rpm-dir` 后是**实际目录**，不能照抄 `/path/to/rpms`。

要点：

- **build**：用 `createrepo --update` 在 RPM 目录生成 `repodata/`；构建结果复制到 `/opt/kylin-repo`，U 盘已挂载时另写一份 `<U盘>/kylin-repo` 方便拷贝到其他机器。U 盘内 RPM 识别范围为 `maxdepth 2`，优先 `<U盘>/rpms` 子目录，仅以实际含 `*.rpm` 的目录作为源（避免把整盘复制进去）。需系统已装 `createrepo`（或 `createrepo_c`），缺失时脚本提示安装命令。
- **mount**：自动检测首块 USB 盘（`TRAN=usb`，系统盘硬排除）→ 挂载到 `/mnt/usb` → 在 U 盘内查找含 `repodata` 的目录 → 复制到 `/opt/kylin-repo` → 写 `/etc/yum.repos.d/kylin-local.repo`（`baseurl=file:///opt/kylin-repo`）。**repo 文件已存在时不覆盖（会提示实际 baseurl）**。**U 盘可拔，源仍可用**。
- **umount**：仅卸载 U 盘，不删 `/opt/kylin-repo` 与 repo 文件；如需清理请手动 `rm -rf /opt/kylin-repo` 与 `rm -f /etc/yum.repos.d/kylin-local.repo`。
- **演练**：加 `DRY_RUN=1` 只打印执行计划不落盘（如 `DRY_RUN=1 bash mount-iso.sh mount`）。
- 可覆盖路径：`USB_MOUNT_POINT`（默认 /mnt/usb）、`REPO_DEST`（默认 /opt/kylin-repo）、`YUM_REPO_FILE`（默认 /etc/yum.repos.d/kylin-local.repo）。
- **安全弹出**：`sudo bash usb-eject.sh` 自动识别 U 盘并卸载其全部挂载点（含 `/run/media` 自动挂载），加 `--poweroff` 可断电。

---

若仍有问题，将 `install.sh` / `verify.sh` 的输出连同执行命令一并反馈。
