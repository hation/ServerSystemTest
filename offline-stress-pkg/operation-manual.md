# 压测实操手册

Kylin V10 SP3 服务器 **CPU / 内存 / 硬盘** 压力测试操作手册（适用三类机型：海光 5380 / 7380 / 7360）。

配套脚本（本离线包内）：
- `stress-test.sh` —— 压测主控：`start cpu|mem|hdd|combo` / `status` / `stop` / `review` / `snapshot`
- `disk-mount.sh` —— 测试盘挂载/清空辅助：`list` / `mount` / `umount` / `clean`
- `disk-wipe.sh` —— 人工勾选清盘向导（压测前清空指定盘：清单 → 勾序号 → YES 确认 → 释放链 swap/LVM/RAID/umount → 强制释放 `--force`/`FORCE` → wipefs -a(-f) + partprobe）
- `wipe-all.sh` —— 救援模式一键清盘（整机恢复出厂：列盘自动跳过 U 盘 → 输入 `y/yes` 确认 → 释放占用 → wipefs/清 GPT/清零前 64MiB → blkid 校验 → 清 UEFI Kylin/Linux 启动项；用法见 `factory-reset-guide.md`）

---

## 1. 适用环境与准备

适用环境：无外网的 Kylin V10 SP3（**x86_64 或 aarch64/ARM64**）服务器，有 root 或可 sudo；压测工具 `stress` 1.0.4（由本离线包安装到 `/usr/bin/stress`）。`install.sh` 按 `uname -m` 自动选择同架构 RPM（x86_64 / aarch64 两套内置）。三类参考机型：

| 机型 | 服务器 | 特征 |
|---|---|---|
| 5380 | 服务器一 | 2×海光 5380（共 64 线程），384G 内存，12×8TB HDD + 2×480G SSD + 2×1.92T NVMe |
| 7380 | 服务器二 | 2×海光 7380（共 128 线程），1024G 内存，2×3.84T NVMe + 1×480G SSD |
| 7360 | 服务器三 | 2×海光 7360（共 96 线程），512G 内存，2×3.84T NVMe + 1×480G SSD |

> 以上机型与配置仅作参考：`stress-test.sh` 的 CPU/内存参数一律按**本机实测值**推导（见第 8 节），不按机型查表。

准备步骤（先把整个 `offline-stress-pkg` 目录拷到服务器，在包目录内执行；拷贝方式见同目录 README.md）：

```bash
sudo bash install.sh   # 安装 stress、dmidecode 与 nvme-cli（已是 root 可直接 bash install.sh；已装同版本会提示"已安装"）
bash verify.sh         # 验证：版本检查 + 10 秒冒烟压测 + dmidecode/nvme-cli 可用性
```

- `verify.sh` 检查 A/B 为版本校验、检查 C 为 10 秒冒烟压测、检查 D 为 dmidecode 可用性（缺失只 WARN）、检查 E 为 nvme-cli 可用性（缺失只 WARN）；若机器正在跑业务不想跑冒烟压测，可 `VERIFY_SKIP_SMOKE=1 bash verify.sh`。
- 离线包已内置 `rpms/dmidecode-3.2-10.el8.<arch>.rpm`，`install.sh` 会一并安装，装好后 `start mem/combo` 可直接自动探测内存条根数。
- 离线包已内置 `rpms/nvme-cli-1.14-3.el8.<arch>.rpm`，`install.sh` 会一并安装，供 `check-nvme-health.sh` 读取 NVMe SMART（`nvme smart-log` / `nvme list`）。
- **ARM64（aarch64）机型**（如 H3C UniServer R4970 G7，2× 飞腾 S5000C）：安装走 `rpms/*.aarch64.rpm`；CPU/内存参数同样按本机实测推导（飞腾无 SMT，`lscpu` 报告每核 1 线程 → 逻辑线程=物理核；即使 SMT 信息探测不到，ARM64 也按每核 1 线程处理；物理核探测异常时自动回退 `nproc × 78%`）。
- **EDAC 不是可安装的软件**：它是内核 sysfs 接口（`/sys/devices/system/edac/mc`），取决于内核是否加载 `edac_core` 等模块，无法打进离线包；dmidecode 不可用时脚本才回退到它。
- 两个压测脚本无需安装，直接 `bash stress-test.sh …` / `bash disk-mount.sh …` 调用（在包目录内执行，或给脚本绝对路径）。
- 所有压测数据默认落在 `/root/stress-test/`（可用环境变量 `STRESS_TEST_ROOT` 改）。

## 2. 快速上手：四条命令

> 本节为**分步执行**时使用：逐条命令手工启动，适合只想压单项或需要自行控制节奏的场景。想一条命令跑完全流程，直接用 [2.1 一键全测](#21-一键全测oneclicksh)。

默认按**本机实测规格**推导参数（CPU `round(逻辑线程 × 25/32)`（SMT 参与分配：逻辑线程 = 物理核 × 每核线程数，SMT 探测开=2/关=1，探测不到时 ARM64 按 1、x86 按 2）、`--vm` 等于实际内存条根数、单 worker = `单条容量 − max(6G, 单条容量/8)`，三道上限取最小后自动下调，`mem`/`combo` 固定 `--vm-keep`，详见第 8 节），默认时长 **10 小时**（`--timeout 10h`）：

```bash
# CPU 压测
bash stress-test.sh start cpu

# 内存压测
bash stress-test.sh start mem

# 硬盘压测（先挂载测试盘，见第 3 节；默认测全部 /mnt/HDD* 挂载点）
bash stress-test.sh start hdd

# 组合压测（CPU + 内存 + 每块数据盘 hdd，见第 10 节；可加 --sysdisk 再压系统盘，见第 11 节）
bash stress-test.sh start combo
```

启动后脚本会输出结果目录与查看方式：

```
已启动 cpu 压测：/root/stress-test/20261113-143000-cpu
查看状态：bash stress-test.sh status
实时监控：tail -f /root/stress-test/20261113-143000-cpu/monitor.csv
```

压测与监控均 nohup 后台运行、全部落盘，可脱离 ssh 会话，到时自动结束。

> 建议首次先短时验证全链路（如 `--timeout 60s`），确认日志/监控/复盘可用后再正式 10h。

## 2.1 一键全测（oneclick.sh）

前置：先在本包目录内完成安装与验证（见第 1 节）：

```bash
sudo bash install.sh
bash verify.sh
```

然后启动菜单，选 `1`（求稳强度压测）：

```bash
sudo bash oneclick.sh
```

菜单项：`1` 求稳强度压测 / `2` 中高强度整机压测 / `3` 测 CPU+内存（排除硬盘） / `4` 只测硬盘 / `5` 只测系统盘 / `6` 只测 CPU / `7` 只测内存 / `8` 查看状态 / `9` 生成复盘 / `10` 清空数据盘 / `0` 退出。也可用子命令，等价且便于脚本化（默认超时 10h）：

```bash
sudo bash oneclick.sh all --timeout 10h
sudo bash oneclick.sh hdd --timeout 8h
sudo bash oneclick.sh all --no-hdd --timeout 10h   # 排除所有硬盘（数据盘+系统盘），仅测 CPU+内存（COMBO peer=0）；跳过自动挂载，与 --rebuild 互斥；--no-hdd 仅 all 模式支持
sudo bash oneclick.sh full --timeout 10h           # 中高强度整机压测：全盘挂载 + COMBO 高强度参数 + 每盘 HDDxx + 系统盘
sudo bash oneclick.sh --high --timeout 10h         # 一键中高强度整机压测（等价 full，不弹菜单）
sudo bash oneclick.sh all --high                   # 等价 full（中高强度整机压测）
sudo bash oneclick.sh status
sudo bash oneclick.sh review
sudo bash oneclick.sh clean            # 清空全部非系统盘、非U盘（交互 y/N 确认；不进批次）
```

**全测做的事**（按顺序）：自动挂载 `disk-mount.sh mount --disks all --yes` → **COMBO**：CPU+内存组合任务（一个终端、一个结果目录，不再拆成独立的 CPU、内存任务）→ **每块数据盘一个 `HDDxx` 任务**（独立终端、独立结果目录）→ **SYSDISK**：系统盘任务（`--sysdisk-only`，独立终端）→ 等待全部结束 → 自动逐个 `review` 并生成汇总 → **自动清空本批数据盘**（默认开启，`--no-cleanup` 可关；范围 = 批次目录 `cleanup-devices.txt` 记录的本批盘，详见 §3.4）。

> COMBO 由 oneclick 自动带 `--peer-disks <数据盘数+1>`：内存计划会把同时在跑的各数据盘与系统盘计入页缓存预留，但 COMBO 只跑 CPU+内存，不在自己进程内启动 hdd，每块盘只由各自的 `HDDxx` 任务压一次。手工单测一般无需使用该参数（见第 10 节）。

**整机压测（`full` / `--high`，中高强度）**：编排结构与 `all` 完全一致（自动挂载 → COMBO 先启动 → 每盘 HDDxx → SYSDISK），COMBO 参数默认按**朋友规则**推导中高强度值（CPU≈`round(逻辑线程×70%)`、VM=DIMM 根数、vm-bytes=脚本单根推导公式 单条容量−`max(单条/8,6G)`），推导值作为**显式参数**写入 COMBO 计划、`--vm-bytes` 只告警不裁剪；`FULL_*` 显式设置可覆盖（显式优先，未设置项仍由推导补齐）：

- **求稳 vs 中高（何时用 `full` / 何时用 `all`）**：`full` / `--high`（中高）适合**整机验收、高负载找问题**——默认按朋友规则推导（CPU≈逻辑线程 70%、vm-bytes=脚本单根推导，如 5380 → 45/12/26G=312G），推导值显式下发不裁剪，靠页缓存兜底，**大内存 + 多盘并发下注意观察是否抖动 / OOM**；`all`（求稳）适合常规压测——脚本按本机实测自动推导参数（保守，受三道上限约束自动下调）。
- **默认参数**：按朋友规则推导——未设置 `FULL_CPU`/`FULL_VM`/`FULL_VMBYTES` 时由脚本按本机实测推导（64 逻辑线程/12×32G → `--cpu 45 --vm 12 --vm-bytes 26G`）；显式设置任一项时该项固定为所给值，其余项继续按推导补齐。
- **换机器覆盖参数**：`FULL_CPU` / `FULL_VM` / `FULL_VMBYTES` 三个环境变量可覆盖（如 `FULL_VMBYTES=32G sudo bash oneclick.sh full --timeout 10h`）；**未设置时按朋友规则推导**，换更大内存 / 更多核的机器无需调参即可自适应；显式覆盖时请按本机规格调整，避免强度不足或 OOM。
- **`--high` 一键中高**：无模式直接启动中高强度整机压测（等价 `full`，不弹菜单）——`sudo bash oneclick.sh --high --timeout 10h`；`all --high` 亦等价 `full`。与 `--no-hdd` **互斥**（中高强度必含硬盘，同时给出报错）；`cpu`/`mem`/`hdd`/`sysdisk` 带 `--high` 时提示"仅对整机（all/full）生效，本次忽略"；参数覆盖口径同 `full`（`FULL_CPU` / `FULL_VM` / `FULL_VMBYTES`）。
- **与 `all` 相同的口径**：`--rebuild` 对 full 生效（同 all）；`--no-hdd` 仅 all 模式支持，full 带 `--no-hdd` 会报错。


- **数据盘默认复用，`--rebuild` 才重建**：菜单选 `1`（求稳）/ `2`（中高）/ `4`（只测硬盘）时会在启动前询问一次 `是否重新分区并格式化数据盘？(y/N)：`，**默认 N**（直接回车即复用已有文件系统，输入 `y` 才重建）；子命令显式带 `--rebuild` 等效于回答 y，且菜单不再询问：

  ```bash
  sudo bash oneclick.sh all --rebuild
  sudo bash oneclick.sh hdd --rebuild
  sudo bash oneclick.sh full --rebuild
  ```

  未指定时输出 `未指定 --rebuild，本次复用已有文件系统；如需重建请加 --rebuild`；`sysdisk` / `cpu` / `mem` 带 `--rebuild` 会被忽略并提示"仅对 all/hdd/full 生效"。
- **部分盘挂载失败不中断**：自动挂载返回非 0 但已存在 `/mnt/HDD*` 时，`all` / `hdd` / `full` 模式会告警并继续启动已挂载盘的任务（一个挂载点都没有才退出）；批次 summary 标注 `自动挂载: 存在跳过/失败盘（退出码 N，未挂载盘未参与压测）`，批次最终退出码为 1。

- **窗口标题**：`压测-组合CPU+内存`（COMBO）、`压测-HDDxx`（每块数据盘）、`压测-系统盘`；单资源模式另有 `压测-CPU`、`压测-内存`。每个窗口内实时 `tail -f` 该任务的 `monitor.csv`，窗口之间互不影响。
- **窗口关掉不影响压测**：压测与监控本身以 `nohup` 后台运行，窗口只是查看入口；关掉窗口（或 Ctrl-C 只退出查看）压测继续，可再 `sudo bash oneclick.sh status` 查看。
- **无图形环境（SSH）自动降级**：检测不到 `DISPLAY` / `WAYLAND_DISPLAY` 或无可用终端时，自动改为后台并行执行，输出写入批次目录的 `<任务>.out`。需要强制后台（不弹窗）时：

  ```bash
  ONECLICK_GUI=0 sudo -E bash oneclick.sh all
  ```

- **失败策略**：**COMBO 启动失败 → 中止本批次**，不再启动后续数据盘与系统盘，批次退出码 1（核心 CPU+内存负载没起来）；**数据盘 / SYSDISK 启动失败 → 记录到 `failed-tasks.txt` 后跳过**，继续启动其余任务，批次最终退出码 1。现场看到最终 `rc=1` 时，先看 `summary.txt` 的"启动失败（跳过、未计入复盘）"和 `failed-tasks.txt`（含每个失败任务的完整命令）：失败的盘按记录命令单独重跑即可，已成功启动的任务结果不受影响；若 `rc=1` 但无失败任务，则看各任务结论是否有异常。
- **结果位置**：每次运行在 `/root/stress-test/oneclick-<时间>/` 建一个批次目录，汇总在 `/root/stress-test/oneclick-<时间>/summary.txt`。各任务的完整结果在各自的 `<时间戳>-<类型>/` 结果目录：**COMBO 只有一个结果目录**（`<时间戳>-combo/`，仅 CPU+内存组合进程与其 `monitor.csv`，不含任何 hdd 数据），**每块数据盘各自一个** `<时间戳>-hdd/`（该盘的 `stress-HDDxx.log`、`monitor.csv`、`summary.txt`），**系统盘一个** `<时间戳>-hdd/`（仅 `stress-SYSDISK.log` 等系统盘结果）；`summary.txt` 末尾列出全部结果目录。存在异常结论、挂载跳过/失败、或任务启动失败时，批次退出码 1。批次目录内主要文件：

  | 文件 | 含义 |
  |---|---|
  | `summary.txt` | 一键汇总：逐任务结论 + 各任务结果目录 |
  | `plan.txt` | 任务计划（启动前），格式 `id\|类型\|附加参数` |
  | `tasks.txt` | 已启动任务，格式 `id\|类型\|结果目录` |
  | `failed-tasks.txt` | 启动失败被跳过的任务，格式 `任务ID\|完整命令`（summary 同步列出） |
  | `aborted` | COMBO 启动失败、批次中止的标记文件 |
  | `start.time` / `timeout.txt` | 批次开始时间与统一超时 |
  | `mount.log` | 自动挂载输出 |
  | `<任务>.out` | 后台降级模式下该任务的输出 |
  | `<任务>.review.txt` | 该任务 `review` 的完整输出 |

### 2.1.1 命令可见性与事后追溯

启动前，主终端会打印实际执行的每条关键命令，任务启动前形如：

```
[2026-11-15 10:03:12] 任务 HDD01 将执行：
  $ bash /root/offline-stress-pkg/stress-test.sh start hdd --timeout 10h --dirs /mnt/HDD01
```

- 自动挂载前打印 `  $ bash /root/offline-stress-pkg/disk-mount.sh mount --disks all --yes`；
- 自动复盘前打印 `  $ bash /root/offline-stress-pkg/stress-test.sh review --dir <结果目录>`；
- 自动清理前打印 `  $ bash /root/offline-stress-pkg/disk-mount.sh clean --disks <盘列表> --yes`（仅 all/full/hdd 且未 `--no-cleanup` 的批次）；
- 每个任务窗口的首屏也会显示同样一条启动命令 banner：`==== HDD01 启动命令 ====` / `  $ …` / `======================`（窗口标题不变）。

批次目录内同时生成三个命令记录文件（每次运行重建）：

| 文件 | 用途 |
|---|---|
| `commands.txt` | 本次实际执行过的命令，一行一条、可直接复制；复盘命令自动去重只记一次 |
| `commands.sh` | 可直接 `bash commands.sh` 重放的启动脚本（含 shebang、批次路径、重放警告、`set -u`；只含挂载与各任务启动命令，**不含** review；权限 0644） |
| `env.txt` | 本次执行环境快照：`BATCH` / `MODE` / `START_TIME` / `TIMEOUT` / `STRESS_TEST_ROOT` / `STRESS_TEST_SH` / `DISK_MOUNT_SH` / `TERM_KIND` / `POLL_INTERVAL` / `READY_TIMEOUT` / `REBUILD` / `SHOW_CMD` / `CLEANUP` |

> **警告**：`bash commands.sh` 会**重新发起一轮压测（all/hdd 批次还会先重新挂载）**（生成新的结果目录），不是"查看历史"。只想回看本次执行了什么命令，用 `cat <批次>/commands.txt`；重放后复盘新结果用 `bash stress-test.sh review --dir <新结果目录>`。

- **关闭终端显示**：`sudo bash oneclick.sh all --quiet`（或 `ONECLICK_SHOW_CMD=0 sudo -E bash oneclick.sh all`）不再打印命令，但 `commands.txt` / `commands.sh` / `env.txt` 照常生成；启动失败时"该任务压测命令（可直接复制重跑）："提示**始终显示**（便于立即重试）。
- **事后查看**：`sudo bash oneclick.sh status` 在存在批次且 `commands.txt` 存在时会提示 `查看本次执行过的命令：cat <批次>/commands.txt`。

## 3. 硬盘压测完整流程

流程：`list` → `mount` → `start hdd` → 完成后清理（自动或手动，见 3.4）。

### 3.1 查看块设备与系统盘

```bash
bash disk-mount.sh list
```

输出会标出**系统盘**（`df /` 的底层盘，标"（系统盘，跳过）"，永不测试）以及每块非系统盘的状态：
- 已挂载（跳过）
- 有分区（默认测**序号最小的容量达标分区**（≥12G）；分区有文件系统直接挂载，无文件系统先 `mkfs.ext4 -m 0` 该分区；全部分区都不达标则该盘跳过并提示 `--rebuild`）
- 未分区但已有文件系统（将直接挂载，不重新格式化）
- 未分区空盘（将 `mkfs.ext4 -m 0` 后挂载）

> 状态行后另有提示（不改变状态说明本身）：分区全部 < 12G 的盘追加"（分区均小于 12G，压测会跳过，需 --rebuild）"；LVM 物理卷盘追加"（LVM 物理卷，压测会尝试激活并挂载其逻辑卷）"。

> 纳入范围是 `lsblk` 里 `TYPE=disk` 的全部整盘（不限 `sd*`/`nvme*`/`vd*`/`mmcblk*` 前缀，multipath/厂商特殊盘符也能识别），仅排除 loop/ram/zram/sr/nbd/dm-/md 这类非物理整盘名。**系统盘支持多块**：根文件系统在 LVM 上且跨多块盘（如 `klas-root` 同时用 `sda3` 与 `sde1`）时，链路上所有盘都判定为系统盘、永不测试（`list` 会显示"系统盘：sda+sde"）。若 `list` 的一览里只出现系统盘、没有任何数据盘，说明**内核没看到数据盘**：RAID 机型需先在 HDM（存储管理）里把数据盘配成虚拟盘或切 JBOD/直通，再确认驱动已加载（`lspci | grep -Ei 'raid|sas|nvme'`、`dmesg | grep -Ei 'sd |scsi|raid'`）。

### 3.2 挂载测试盘（交互流程）

```bash
bash disk-mount.sh mount
```

交互流程：

1. 列出全部可用非系统盘（盘符、容量、状态），提示 `输入要纳入测试的盘符（逗号分隔，all 全部）：`，输入如 `sdb,sdc` 或 `all`；
2. 脚本打印**完整执行计划**：每盘一行显示设备、容量、动作，例如 `有分区：直接挂载 /dev/sdb1 → /mnt/HDD01`、`分区无文件系统：mkfs.ext4 -m 0 /dev/sdb1 后挂载 → /mnt/HDD01`、`无分区空盘：mkfs.ext4 -m 0 /dev/sdb 后挂载 → /mnt/HDD01`、`重建：清空分区表 → 建 1 分区 → mkfs.ext4 -m 0 /dev/sdb1 → /mnt/HDD01`；
3. 提示 `请确认执行以上计划（y/N）：`，**单个 `y` 确认后才执行**；输入其他任意内容则取消、不执行任何操作；
4. 执行：默认模式按计划挂载/格式化，`--rebuild` 按重建步骤执行；每步写入挂载日志 `/root/stress-test/mount.log`。

**默认模式（不清盘）**：

- 有分区 → **测序号最小的容量达标分区**（容量 ≥ 12G，门槛 `STRESS_MIN_PART_MIB`）：分区已有文件系统直接挂载；分区无文件系统自动 `mkfs.ext4 -m 0 <分区>` 后挂载；
- 无分区 → 整盘已有文件系统直接挂载（不重新格式化）；空盘整盘 `mkfs.ext4 -m 0` 后挂载；
- 多分区盘的两种提示：选中的就是首分区时提示 `本盘有 N 个分区，仅测第一个达标分区（sdb1，xxxG）；需要整盘覆盖请用 --rebuild`；选中的不是首分区时提示 `首分区 sda1 容量 1G 不足 12G，改用 sda2（446G）`；**所有分区容量都小于 12G** → 该盘跳过并计失败，提示 `所有分区容量均小于 12G（最大 8000M），请用 --rebuild 整盘重建或手工调整分区`；
- **扩展分区容器不参与格式化**：msdos 扩展分区（`0x5`/`0xf`/`0x85`）本身不当作可测分区（只作为逻辑分区的容器，对其格式化会覆盖 EBR），选分区时直接排除；若只发现扩展分区容器，或存在分区表但解析不到可用分区，该盘跳过且不自动格式化（需要重建请加 `--rebuild`），最终退出码 1；
- **swap / LUKS / RAID 成员分区跳过**：被选中的分区（或整盘）文件系统类型为 `swap`、`crypto_LUKS`、`linux_raid_member` 时不可直接挂载，计划阶段即跳过并提示 `分区 sdx1 为 swap，不可直接挂载；请用 --rebuild`，计失败（不会等到执行阶段 mount 才报错）；
- **LVM 物理卷（`LVM2_member`）**：选中源为 LVM PV 时，计划阶段**只读**解析 `pvs`（PV → VG）与 `lvs`（VG → LV），计划里直接显示真实 LV（`PV /dev/sde1 → VG vg00 → LV /dev/vg00/lv_data（488G）`），执行阶段只 `vgchange -ay <该 VG>` 激活目标 VG 再挂载该 LV。安全门槛与选卷规则：
  - 该 VG 的任一 PV（或其父盘）落在系统盘上 → 跳过计失败（`PV /dev/sde1 所在 VG=vg00 含系统盘 PV，禁止挂载`）；
  - 只选 `devices` 含本次 PV、容量 ≥ 12G、未被打开、未挂载，且卷类型为普通线性卷（`lv_attr` 首位 `-`）或稀疏卷 `V` 的 LV；
  - 缺 `pvs`/`lvs`/`vgchange`、找不到 VG、无达标 LV、激活失败均跳过计失败（缺命令时提示安装 `lvm2`）；
- **挂载后容量复核**：`mount` / `mkfs_mount` / `lvm_mount` / `rebuild` 挂载成功后都会用 `df` 复核可用空间，< 10G（`STRESS_MIN_AVAIL_MIB`）则立即 `umount` 并打印 `挂载点 /mnt/HDD01 剩余空间 5G 不足 10G，已卸载并跳过该盘`，计失败；卸载失败时提示 `仍处于挂载状态（卸载失败），请手工 umount`；
- `blkid` 探测失败会重试 5 次（间隔 1 秒），仍失败则**跳过该盘、绝不格式化**，其他盘继续，最终退出码 1（汇总 `因 blkid 失败跳过：sdb（5 次探测均失败，未格式化）`）；
- 挂载点编号**不复用**：已占用的 `/mnt/HDDnn` 会跳过，按最小可用编号分配（预置 `HDD01` 时新盘用 `HDD02`）；
- 已挂载的盘跳过；同盘存在非 `/mnt/HDD*` 挂载点（含 LVM/RAID 后代）时显式提示并跳过。

**重建模式（`--rebuild`，会清空该盘分区表）**：

- 步骤：卸载该盘 `/mnt/HDD*` 旧挂载 → `parted -s <盘> mklabel gpt` → `mkpart primary ext4 1MiB 100%` → `partprobe` → `udevadm settle` → 解析分区（NVMe 为 `p1`，不盲拼）→ `mkfs.ext4 -m 0 <分区>` → 挂载分区；
- 重建挂载后同样做可用空间复核：< 10G（`STRESS_MIN_AVAIL_MIB`）则立即 `umount` 并计失败，提示 `挂载点 /mnt/HDD01 剩余空间 5G 不足 10G，已卸载并跳过该盘`；
- 任一步失败只跳过该盘、继续其他盘，结束时退出码 1 并列出失败盘与原因；
- 同盘存在非 `/mnt/HDD*` 挂载点（业务数据，含 LVM/RAID 后代）时整盘跳过、不做任何写操作；系统盘任何模式都不进入该流程；
- 重建会**清空该盘全部数据与分区表**，执行前务必核对盘符与容量。

三种常用命令：

```bash
# 1) 默认复用已有文件系统（已有 ext4 分区直接挂载；仅无文件系统的分区/空盘做 mkfs）
bash disk-mount.sh mount --disks sdb,sdc

# 2) 重建：清空分区表 → 建 1 个分区 → mkfs.ext4 → 挂载（会清空数据盘，需 y 确认）
bash disk-mount.sh mount --disks sdb,sdc --rebuild

# 3) 预演：只打印计划，不执行任何写操作、不写 mount.log
bash disk-mount.sh mount --disks sdb,sdc --dry-run
```

要点：

- **默认不清盘**：只有显式 `--rebuild` 才会清空分区表；默认复用流程中的 `mkfs` 仅针对"分区无文件系统"或"空盘"，且执行前必有"计划 + y 确认"两道关卡；
- 挂载点按最小可用编号分配：`/mnt/HDD01`、`/mnt/HDD02` …（已占用编号不复用）；
- 选择含系统盘或无效盘会被拒绝并退出（exit 1）；
- 系统盘识别不可靠（`df /` 不是 `/dev/*`、`lsblk` 不认识该设备等）时，非 dry-run 直接中止、不执行任何写操作；
- 非交互环境（无终端）必须指定盘：`bash disk-mount.sh mount --disks sdb,sdc`（等价于交互选择，`all` = 全部）；
- **预演用 `--dry-run`（等价 `DRY_RUN=1`）**：`bash disk-mount.sh mount --disks all --dry-run` 只打印执行计划、不执行任何写操作（含不写 mount.log），末尾固定输出 `（DRY RUN，未执行）`，退出码与真实执行一致。

### 3.3 启动硬盘压测

```bash
bash stress-test.sh start hdd
```

- 默认扫描 `/mnt/HDD*` 全部挂载点，每盘一个 `stress --hdd 1 --hdd-bytes 10G` 后台进程，各自独立日志 `stress-HDD01.log`、`stress-HDD02.log` …（stress 的 hdd 模式在当前目录写压测文件，因此每盘必须在各自挂载点下运行，脚本已自动 cd 进各目录）；
- **压测目录必须是独立挂载点**：脚本启动前逐个校验（默认 `/mnt/HDD*` 与显式 `--dirs` 都校验），未挂载或落在系统盘根文件系统上会直接拒绝（退出码 1，不启动压测、不建结果目录）；
- 只测指定盘：`bash stress-test.sh start hdd --dirs "/mnt/HDD01 /mnt/HDD02"`；
- 盘未挂载时脚本会报错并提示（见第 7 节）。

### 3.4 测试完成后清理

压测结束、结果已拷回后，按需清空数据盘（恢复到空白状态，便于下次直接重建或交接）。

**一键全测自动清理（默认开启）**：`oneclick` 的 `all` / `full` / `hdd` 批次在复盘结束后**自动清空本批数据盘**（范围 = 批次目录 `cleanup-devices.txt` 中记录的本批数据盘整盘名）；不需要时加 `--no-cleanup` 关闭（如 `sudo bash oneclick.sh all --no-cleanup`）。清理结果追加进批次 `summary.txt`（`数据盘清理: ...`）；盘已不存在、或盘上出现非 `/mnt/HDD*` 挂载点（业务数据）时自动跳过并在 summary 标注，不整批失败；清理失败只标注并提示手动命令，**不改变复盘结论与批次退出码**。仅想卸载测试盘、保留数据时用 `bash disk-mount.sh umount`（确认后逐个卸载；`--all` 跳过确认）。

**手动一键清空（disk-mount.sh clean）**：

```bash
bash disk-mount.sh clean                        # 清空全部非系统盘、非U盘（逐盘打印计划后 y 确认）
bash disk-mount.sh clean --disks sdb,sdc        # 只清指定盘（分区自动归一为整盘）
bash disk-mount.sh clean --disks sdb,sdc --yes  # 跳过 y 确认（供脚本化调用）
bash disk-mount.sh clean --dry-run              # 只打印执行计划，不执行任何写操作
```

- **语义**：逐盘 `umount` 全部子树挂载点（含业务挂载点盘，计划中醒目标注、需自行确认）→ `wipefs -a <整盘>` 清空文件系统/分区表签名 → `partprobe` 刷新，盘回到**空白状态**（无分区、无签名）；只清理、**不重建分区表**（重建用 mount `--rebuild`，见 §3.2）；
- **安全**：**系统盘与 U 盘永不清理**——默认范围只含非系统盘、非U盘，`--disks` 显式指定系统盘 / U 盘 / 不存在的盘会直接拒绝退出（退出码 1）；系统盘识别不可靠时非 dry-run 中止、零写操作；空白盘自动跳过；执行前必打印计划并要求 `y` 确认（`--yes` 跳过，供 oneclick 自动清理调用）；
- **不影响 SMART 数据**：`wipefs` 只清块设备上的文件系统/分区签名，**不读写 SMART 属性**——清理后盘的**通电时间、通电次数**等统计保持不变（SMART 属固件统计，与块设备内容无关）。
- **只想人工勾选清某几块盘**：用 `disk-wipe.sh`（清单 → 勾序号 → `YES` 双确认 → 释放链 `swapoff`/`vgchange -an`/`mdadm --stop`/`umount` → `wipefs -a`+`partprobe`；盘被占用（`umount` 报 busy、`wipefs` 报设备忙）时加 `--force` 或按提示输入 `FORCE` 强制释放），见 [§3.5](#35-人工勾选清盘disk-wipesh压测前清空指定盘)。

### 3.5 人工勾选清盘（disk-wipe.sh，压测前清空指定盘）

现场只想清空"某两块盘"时用这个最小向导：**列清单 → 勾序号 → 输入 YES → 校验 → 跑压测**。零依赖（只用 `lsblk`/`findmnt`/`blkid`/`umount`/`wipefs`/`partprobe`，以及释放链需要的 `swapon`/`swapoff`/`pvs`/`vgchange`/`dmsetup`/`mdadm`/`fuser`/`systemctl`——**这些命令缺失时只提示、不中断流程**），不 source 任何 `disk-mount-lib-*.sh`，也不做挂载。

**步骤**

1. **看清单**（先看不动手）：`bash disk-wipe.sh --dry-run`（不询问、零写操作）或直接 `sudo bash disk-wipe.sh`；
   表格列出全部物理盘的序号/盘名/容量/总线/分区数/型号/序列号/当前签名/挂载点，系统盘标 `系统盘，禁止`、U 盘标 `U 盘，禁止`，只有 `候选` 盘可勾选；
2. **勾选序号**：输入空格分隔的序号（如 `2 3`；也接受逗号）；勾到系统盘/U 盘会被拒绝且不计入，非法序号（`abc`/`0`/`99`）只提示忽略、不崩溃；序号前导 `0` 按十进制解释（`010` = 第 10 块、`08` = 第 8 块）；直接回车 = 取消（`已取消，未做任何操作`，退出码 2，零写操作）；
3. **输入 `YES` 二次确认**：脚本先回显"将被清空的盘（共 N 块）"，只有输入大写的 `YES` 才执行；其它任意输入 = 取消（`已取消，未做任何操作`，退出码 2，零写操作）；
4. **释放链 + 擦除 + 校验**：每块盘依次 `释放 swap → 释放 LVM → 停 RAID → 卸载挂载点 → （按需）强制释放 → wipefs → partprobe → blkid`：
   - **swap**：该盘或其分区在 swap 中（`swapon --show=NAME`，缺失时读 `/proc/swaps`）→ `swapoff <设备>`；
   - **LVM**：分区 `blkid` 为 `LVM2_member` → `pvs --noheadings -o pv_name,vg_name` 查所属 VG → **系统盘校验** → `vgchange -an <VG>`；若 `dmsetup` 有以该 VG 命名的映射残留（VG 名含 `-` 时按 `--` 转义匹配），逐个 `dmsetup remove`（`pvs`/`vgchange`/`dmsetup` 缺失只提示不失败）；
   - **RAID**：该盘分区是 md/raid 成员（`lsblk` 的 raid 类型或 `/proc/mdstat` 命中）→ **系统盘校验** → `mdadm --stop /dev/mdX`（`mdadm` 缺失只提示）；
   - **系统盘关联校验（整盘拒绝、退出码 1）**：VG 里只要有 PV 上溯到系统盘（如 `pvs` 显示 `/dev/sda2 vg00` + `/dev/sdb1 vg00`）、或根文件系统落在该 VG 的 `/dev/mapper/<vg>-*` 上 → **不 `vgchange -an`、不 `dmsetup remove`、不 `wipefs`**，判 `未清空：/dev/<盘>（VG <vg> 含系统盘 PV，请先 pvs -S vg_name=<vg> 人工确认）`；md 成员只要有**一个**在系统盘（或根文件系统依赖该 md）→ **不 `mdadm --stop`、不 `wipefs`**，同样整盘拒绝；依赖关系查不到时按不安全处理（fail-closed）；
   - **释放失败一律不擦盘（退出码 1）**：`vgchange -an` / `mdadm --stop` 返回非 0 → 该盘直接判失败，不擦除、不 `partprobe`；`wipefs` 前还会检查 `lsblk` 是否仍有 `lvm`/`raid*`/`crypt` 映射（holders），有则同样不擦除；
   - **卸载挂载点**：`findmnt` ∪ `lsblk` 收集，**按路径深度倒序（先子后父，同深度保持原序）**，路径含空格也整串处理；失败的挂载点再试 `umount -l` 懒卸载，仍失败即记录；
   - **擦除**：默认 `wipefs -a <整盘>`，强制释放过或 `wipefs` 报忙时才用 `wipefs -a -f`（内核仍认为设备在用也强制写）；随后 `partprobe`；最后 `blkid` 校验（退出码 `0`/`2` 且有输出 = `仍有签名：…`（未清空，退出码 1）、`0` 且无输出 = `已清空（无签名）`、`2` 且无输出 = 同样 `已清空（无签名）`（util-linux 用 2 表示"未找到任何签名"）、其它退出码或 `blkid` 报错（stderr 有错误文本）= `校验失败（未验证，请手工执行 blkid /dev/<盘> 确认）`，计为该盘失败）；
   - **fail-safe**：仍有挂载点未卸载时**不擦除**（跳过该盘 `wipefs`/`partprobe`），判 `未清空（仍有挂载点：…）` 并打印 `fuser -vm /dev/<盘>`、`lsof | grep <盘>` 占用排查命令、其它盘继续（退出码 1）；`wipefs` 失败判 `未清空（设备忙）`，同样打印排查命令、其它盘继续（退出码 1）；
5. **盘被占用时强制释放**（"盘被占用/设备忙就不擦了"的现场解法）：
   - **非交互**：加 `--force`，选中的盘不再逐盘询问 FORCE（`sudo bash disk-wipe.sh --force`、`sudo bash disk-wipe.sh --disks sda,sde --yes --force`）；**但强制动作只在该盘确有占用时才做**——干净盘加 `--force` 不会 `systemctl stop udisks2`、不会 `fuser -km`，只用 `wipefs -a`（`wipefs` 报忙后才升到 `-f` 并把强制动作补齐）；
   - **交互**：不加 `--force` 时，脚本卸载完挂载点后若仍有挂载点未卸载（或 `wipefs` 报设备忙），会打印占用清单（`fuser -vm`）并提示
     `/dev/sdb 仍被占用（挂载点：/run/media/root/xxx；进程见上）。输入 FORCE 强制处理该盘（会停止 udisks2、结束占用进程、懒卸载），其它输入跳过该盘：`；
     只有输入大写 `FORCE` 才继续强制，其它输入跳过该盘并计失败（退出码 1）；`--disks … --yes` 属非交互模式不会弹提示，盘被占用时请显式加 `--force`；
   - **强制释放会做的副作用**：`systemctl stop udisks2`（停桌面自动挂载，避免懒卸载后又被 udisks2 挂回 `/run/media/root/<uuid>`；**属全机副作用**——所有盘的桌面自动挂载都会暂停，包括被保护、不会被清空的 U 盘，需要时手工 `systemctl start udisks2` 恢复）、`fuser -km /dev/<盘>` **结束占用该盘的进程**（之前会先打印 `fuser -vm` 清单）、对仍失败的挂载点 `umount -l` 重试；
   - 强制后仍被占用 → 打印 `lsblk`（含 holders）/`findmnt`/`fuser -vm` 结果，该盘判 `未清空（仍有挂载点）`，**仍不擦除**（不破坏正在使用的盘）；
   - **安全边界不变**：系统盘（`findmnt /` 所在盘）与 U 盘（`TRAN=usb`）在任何入口（含 `--force`、`--disks`、分区名/大写/`/dev/` 前缀写法）都硬拒绝；系统盘识别不可靠时非 dry-run 中止；`--dry-run` 零写（只打印释放链，含会 stop udisks2、会 fuser -km）；
6. **跑压测**：全成功时脚本末尾直接给出可复制命令（`cd /root` + `sudo bash offline-stress-pkg/oneclick.sh full --timeout 10h`）；清空后盘为无分区空盘，压测会整盘 `mkfs.ext4` 后挂载，**无需再手工分区**。

**示例输出（节选）**

```text
==== 物理盘清单（含受保护盘；只有“候选”盘可清空） ====
序号 盘名             容量 总线   分区数 型号                   序列号             当前签名         挂载点             备注
1    /dev/sda        3.84T sas         3 H3C NVMe 3.84T         SN-SYS-0001        gpt,ext4,xfs     / /boot /boot/efi  系统盘，禁止
2    /dev/sdb       480.0G sata        2 H3C SSD 480G           SN-DATA-0002       gpt,ext4         /mnt/HDD01         候选
3    /dev/sdc       480.0G sata        1 H3C SSD 480G           SN-DATA-0003       gpt,LVM2_member  /data              候选

系统盘：/dev/sda（findmnt / → /dev/sda3，永不清理）

说明：输入要清空的序号（空格分隔，如 1 3；直接回车 = 取消）
序号：2 3
  [选中] 序号 2 → /dev/sdb（480.0G）
  [选中] 序号 3 → /dev/sdc（480.0G）

==== 将被清空的盘（共 2 块） ====
  /dev/sdb  480.0G  总线 sata  签名 gpt,ext4  挂载点 /mnt/HDD01
  /dev/sdc  480.0G  总线 sata  签名 gpt,LVM2_member  挂载点 /data

以上 2 块盘将被清空且不可恢复，输入 YES 确认（其它任意输入取消）：YES
----------------------------------------------------------------
== 清空 /dev/sdb（480.0G）
----------------------------------------------------------------
  [1/8] 释放 swap
        该盘未用于 swap
  [2/8] 释放 LVM（vgchange -an）
        无 LVM2_member 分区
  [3/8] 停 RAID（mdadm --stop）
        该盘不在任何 md/RAID 中
  [4/8] 卸载挂载点（先子后父，失败再懒卸载）
        卸载：/mnt/HDD01
        已卸载 /mnt/HDD01
  [5/8] 强制释放（停 udisks2 / 结束占用进程 / 懒卸载）
        无残留挂载点，无需强制释放
  [6/8] 擦除签名：wipefs -a /dev/sdb
        wipefs 完成
  [7/8] 刷新分区表：partprobe /dev/sdb
  [8/8] 校验：blkid /dev/sdb
        已清空（无签名）
  结论：/dev/sdb 已清空

==== 清空汇总 ====
  已清空 2 块，未清空/未验证 0 块
  全部清空成功

==== 下一步：直接跑压测 ====
清空后盘为无分区空盘，压测会整盘 mkfs.ext4 后挂载（无需再手工分区）。
可直接复制执行：
  cd /root
  sudo bash offline-stress-pkg/oneclick.sh full --timeout 10h
```

**非交互指定盘**（压测前批量清）与安全口径：

```bash
sudo bash disk-wipe.sh --disks sda,sde --yes   # 指定盘；--yes 跳过 YES 确认但仍打印清单
sudo bash disk-wipe.sh --force                 # 交互勾选，但选中的盘直接走强制释放（不逐盘询问 FORCE）
sudo bash disk-wipe.sh --disks sda,sde --yes --force   # 非交互 + 强制释放（现场"盘被占用"首选）
bash disk-wipe.sh --dry-run --force            # 只打印（含强制路径的）完整释放链，零写操作
bash disk-wipe.sh --help                       # 用法与退出码
```

- 释放链顺序固定（每步打印日志）：`swapoff` → 系统盘校验 → `vgchange -an`（+ `dmsetup remove` 残留映射）→ 系统盘校验 → `mdadm --stop` → `umount`（先子后父，失败再 `-l`）→ **强制释放（仅确有占用时：`--force` / 输入 `FORCE`）** → `wipefs -a`（强制释放过或报忙才 `-f`）→ `partprobe` → `blkid`；
- **系统盘关联校验（整盘拒绝、退出码 1）**：VG 里任一 PV 上溯到系统盘（如 `pvs` 显示 `/dev/sda2 vg00` + `/dev/sdb1 vg00`）、或根文件系统落在该 VG 的 `/dev/mapper/<vg>-*` 上 → 不 `vgchange`、不 `dmsetup remove`、不 `wipefs`；md 成员任一在系统盘（或根文件系统依赖该 md）→ 不 `mdadm --stop`、不 `wipefs`；`vgchange -an`/`mdadm --stop` 返回非 0 或 `wipefs` 前仍有 `lvm`/`raid*`/`crypt` 映射 → 该盘同样不擦除、计失败；
- **强制释放的副作用**（仅在本盘确有占用时执行）：`systemctl stop udisks2`（停桌面自动挂载；**全机副作用**，所有盘含被保护 U 盘的自动挂载都会暂停，可 `systemctl start udisks2` 恢复）、`fuser -km /dev/<盘>`（结束占用该盘的进程，之前先打印 `fuser -vm` 清单）、`umount -l` 重试；强制后仍被占用则打印 holders/`findmnt`/`fuser -vm` 并判 `未清空（仍有挂载点）`，**仍不擦除**；干净盘加 `--force` 不做上述全机副作用，只用 `wipefs -a`；
- 系统盘（`findmnt /` 所在盘）与 U 盘（`TRAN=usb`）**在任何路径下都拒绝**（交互勾选不计入、`--disks` 指定直接退出 1，零写操作，**加 `--force` 也不放行**）；支持 `sdd` / `/dev/sdd` / `/dev/SDD` / 分区名 `sda1`（自动归一为整盘）等写法；
- 退出码：`0` 全部成功、`1` 存在失败/被拒绝的盘或用法错误、`2` 用户取消（直接回车 / 空输入 / 输入非 `YES`，零写操作）；`--dry-run` 绝不调用 `swapoff`/`vgchange`/`mdadm`/`systemctl`/`fuser`/`umount`/`wipefs`/`partprobe`，未输入 `YES` 时零写操作；汇总区分"已清空"、"未清空（仍有挂载点）"、"未清空（设备忙）"、"未验证"；
- 与 §3.4 `disk-mount.sh clean` 的区别：本脚本是"人工勾选 + 双确认"的最小向导，不依赖 disk-mount 库，也不做 `wipefs -n` 空白盘探测与业务挂载点醒目标注。

## 4. 查看测试状态与日志

### 4.1 status：总览运行中任务

```bash
bash stress-test.sh status
```

对每个运行中压测输出：结果目录、stress 存活进程数（含 PID）、监控进程状态（运行中/已退出）、**剩余时长估算**（按开始时间+超时计算）、最近 5 行监控。无运行任务时输出"无运行中的压测"。

### 4.2 实时监控

```bash
tail -f /root/stress-test/<时间戳>-<类型>/monitor.csv
```

`monitor.csv` 每 **30 秒**一行（默认 `MONITOR_INTERVAL=30` 秒，可用环境变量调），表头：

```
时间,load1,cpu_usage%,mem_total,mem_used,mem_avail,swap_used,disk_read_MBps,disk_write_MBps
```

内存各字段单位为 kB；磁盘 IO 为全设备读写速率（MB/s）；纯文本 CSV，拷回后可直接用 Excel 打开。

当任务存在 `devices.txt` 目标盘（hdd/combo）时，会在上述 9 列之后**按设备追加** `<dev>_read_MBps,<dev>_write_MBps`（逐盘读写速率，MB/s）；**前 9 列顺序与含义不变**，无 `devices.txt` 时不追加、表头与上面完全一致。只有 `devices.txt` 中在 `/sys/block` 下存在的整盘设备名（自动排除分区）才生成对应列。

### 4.3 手动停止

```bash
bash stress-test.sh stop
```

优雅停止全部运行中的压测（先 TERM，3 秒内未退出再 KILL），并同步停止监控进程；写 operations.log。

### 4.4 结果目录与各日志说明

默认根目录 `/root/stress-test/`：

```
/root/stress-test/
├── <YYYYmmdd-HHMMSS>-<cpu|mem|hdd|combo>/   # 每次测试一个目录（时间戳命名，防覆盖）
│   ├── run-config.txt     # 本次机型、类型、参数、开始时间、超时、命令原文
│   ├── info-before.txt    # 测试前快照：lscpu / free -h / df -h / lsblk / stress --version
│   ├── monitor.csv        # 30 秒一条系统状态（原始数据，可 Excel 打开）
│   ├── runtime-snapshot.txt # 启动/60s/600s/每 600s 的进程快照（cmdline、cwd、VmRSS、Threads）
│   ├── actual-params.txt  # 最新实际参数（CPU/VM worker、vm-bytes、vm-keep、hdd 进程与 cwd）
│   ├── runtime-final.txt  # 结束时的最终状态、退出码与实际参数副本
│   ├── stress.log         # stress 原始输出（hdd 模式为 stress-HDDxx.log 每盘一份；combo 为 CPU+内存进程输出，各盘/系统盘另见 stress-HDDxx.log、stress-SYSDISK.log）
│   ├── stress.exitcode    # stress 退出码（hdd 模式为 stress-HDDxx.exitcode 每盘一份；combo 另含 stress-SYSDISK.exitcode）
│   ├── error.log / error-HDDxx.log / error-SYSDISK.log  # stress stderr 与内核 I/O/OOM 报错（空=无错误；I/O 报错带 `dmesg io:` 前缀）
│   ├── error-unattributed.log  # 无法归因到本盘的 I/O 报错条数来源（只计数，不计入本盘结论）
│   ├── devices.txt        # 本任务压测盘设备名（分区名 + 整盘名 + lsblk KNAME，用于 I/O 报错归因）
│   ├── disk-map.txt       # 全机数据盘定位表（每行 `设备名 | SN | 挂载点`，SN 经 sysfs 零依赖采集，供按 SN 定位物理盘）
│   ├── status.txt         # 运行状态（state=OK/FAILED/ABORTED/STOPPED、oom、io 等）
│   ├── stress.pids / monitor.pid   # 进程记录（脚本内部使用）
│   └── summary.txt        # review 生成的复盘总结（见第 5 节）
├── mount.log              # 挂载/格式化/卸载全步骤日志（disk-mount.sh 写，hdd 挂载问题看这个）
└── operations.log         # 主控脚本操作记录（每次 start/stop 一行，防误操作复盘）
```

## 5. 测完复盘

```bash
bash stress-test.sh review                                              # 自动选最新结果目录
bash stress-test.sh review --dir /root/stress-test/20261113-143000-cpu  # 指定目录
```

`review` 读取该目录的监控与配置，生成并打印 `summary.txt`，包含：`结论:`、类型、机型、开始时间、计划超时、预计结束时间（按监控覆盖时长估算）、监控数据行数、监控覆盖时长、**CPU 使用率均值/峰值、内存峰值（kB）、磁盘读/写峰值（MB/s）**、各 stress **退出码**（0 = 正常结束，非 0 = 异常或被中断）、**执行一致性**以及原始数据文件清单。

**执行一致性**：`review` 把 `run-config.txt` 的计划值与 `actual-params.txt` 的实际 CPU/VM worker、`--vm-keep`、hdd Hog 数（`--hdd N` 的 N，与计划 disk_streams 比较；进程总数含 stress 父进程，包装 shell 不计，仅展示）、cwd、RSS 逐项对拍，输出 `== 执行一致性 ==` 的 PASS/FAIL/UNKNOWN。UNKNOWN（旧目录、缺字段、只有 start/60s 快照）不改变结论；FAIL 只在原结论为“正常”时改为“异常（执行与计划不一致）”，I/O/ENOSPC/STOPPED 优先级不变。运行中可用 `bash stress-test.sh snapshot <结果目录>` 手动补抓一次快照，仅作展示。

**结果判定（结论优先级，后者不覆盖前者）**：

| 优先级 | 命中条件 | 结论 |
|---|---|---|
| 1 | 内核 I/O 错误：`error.log` 含 `dmesg io:`（如 `EXT4-fs error`、`I/O error`、`Buffer I/O error`、`blk_update_request`、`critical medium error`、`ata`/`nvme` 错误） | `异常（内核 I/O 错误，见 error.log）`——**`status.txt` 为 `OK` 也不改变** |
| 2 | `error.log` / `error-HDD*.log` / `error-SYSDISK.log` 命中 `No space left on device` | `异常（空间不足 ENOSPC，非磁盘故障）` |
| 3 | `error.log` 命中 `检测到 stress` / `dmesg` | `异常（压测进程/内核报错，见 error.log）` |
| 4 | 按 `status.txt` | `OK` → 正常；`FAILED` → 异常（退出码非 0）；`ABORTED` → 按原因；`STOPPED` → 已手动停止 |

- **I/O 错误即异常**：内核 I/O 报错优先于 `status=OK`；报错按设备归因，`devices.txt` 记录本任务的分区名与整盘名（如 `sdb1`、`sdb`、`dm-0`），只有本盘设备的报错写入 `error.log`；报错行带 SN 标注（`dmesg io: (dev=nvme2n1 SN=SH231801357) <原始行>`，SN 经 sysfs 零依赖采集）；
- **未归因条数含义**：无法归因到本盘（或 `devices.txt` 缺失，如同机其他盘报错）的 I/O 报错写入 `error-unattributed.log`，`summary.txt` 显示 `未归因内核 I/O 错误 N 条（error-unattributed.log，不计入本盘结论）`——不改变本盘结论，但说明整机存在其他 I/O 报错，需人工核查；
- **ENOSPC 与盘故障区分**：`No space left on device` 表示写入量超过可用空间（如该分区可用空间小于 `--hdd-bytes`），结论单独标注"非磁盘故障"，不要按坏盘处理；
- **系统盘口径**：系统盘任务的 `run-config.txt` 与 `summary.txt` 回显 `压测对象: 系统盘（根文件系统压测）` 与 `覆盖边界: 不覆盖 /boot、/boot/efi、swap、未分配空间；LVM/RAID 下写入可能跨多个物理盘`。

> 说明：结论基于上述证据（错误日志 + 状态文件）自动给出，最终判定仍建议结合业务影响与硬件巡检结果。

原始数据文件清单与含义：

| 文件 | 含义 |
|---|---|
| `run-config.txt` | 本次测试参数与命令原文（资源计划含 `smt=` SMT 状态字段，SMT 参与 CPU worker 分配；系统盘任务另含压测对象/覆盖边界） |
| `info-before.txt` | 测试前系统快照 |
| `monitor.csv` | 全程 30s 一条的系统状态原始数据 |
| `runtime-snapshot.txt` | 启动/60s/600s/每 600s 的进程快照（cmdline、cwd、VmRSS、Threads） |
| `actual-params.txt` | 最新实际参数（CPU/VM worker、vm-bytes、vm-keep、hdd 进程与 cwd） |
| `runtime-final.txt` | 结束时的最终状态、退出码与实际参数副本 |
| `stress.log` / `stress-HDDxx.log` / `stress-SYSDISK.log` | stress 原始输出（hdd 逐盘一份；combo 组合进程 + 系统盘） |
| `stress.exitcode` / `stress-HDDxx.exitcode` / `stress-SYSDISK.exitcode` | 退出码（0 正常 / 非 0 异常） |
| `error.log` / `error-HDDxx.log` / `error-SYSDISK.log` | stress stderr 与内核 I/O/OOM 报错（I/O 报错带 `dmesg io:` 前缀） |
| `error-unattributed.log` | 无法归因到本盘的 I/O 报错（只计数，不改本盘结论） |
| `devices.txt` | 本任务压测盘设备名（分区名 + 整盘名 + lsblk KNAME） |
| `disk-map.txt` | 全机数据盘定位表（设备名 \| SN \| 挂载点，SN 经 sysfs 零依赖采集） |
| `status.txt` | 运行状态（`state=`、`oom=`、`io=` 等） |
| `mount.log` | 挂载/格式化步骤日志（hdd 流程） |
| `operations.log` | start/stop 操作历史 |

> **需要生成正式报告用 `stress-report.sh`，见第 13 节**（自动产出单机报告 + 批次汇总，结论先行、可复核）。

## 6. 数据拷回 U 盘

测试完成后把结果拷回 U 盘（示例，`/mnt/usb` 为 U 盘挂载点，以实际为准）：

```bash
cp -r /root/stress-test/* /mnt/usb/
```

- 建议按测试**逐个目录**拷回，便于区分多轮测试；
- 也可打包拷回：`tar czf /mnt/usb/stress-test-$(date +%Y%m%d).tar.gz -C /root stress-test`

## 7. 常见问题

**--timeout 的单位是什么？**
纯数字为**秒**（`--timeout 60` = 60 秒，适合短时验证）；也支持 `12h` / `30m` / `45s` / `1d`。**默认 `--timeout 10h`**。例：`bash stress-test.sh start cpu --timeout 60`。注意只接受整数或整单位（如 `60`、`12h`、`30m`、`45s`、`1d`），**不支持小数后缀**（如 `1.5h`）。

**进程被杀 / 中断了怎么办？**
stress 被 kill 或系统重启导致中断时，退出码文件为非 0，`review` 会如实显示；若退出码文件缺失（例如被 `kill -9` 强杀、来不及写文件），也应视为**被强制中断**。监控进程在发现 stress 进程全部消失后（最多一个采样周期）自动退出。中断后原结果目录保留已写入的数据；系统重启后需重新 `start`。也可随时用 `bash stress-test.sh stop` 手动中断（退出码非 0）。

**结果目录已存在？**
结果目录按 `<时间戳>-<类型>` 命名，同一秒冲突会自动顺延 1 秒，**不会覆盖**旧结果；重复 start 会产生新的独立目录，多轮结果可对比。

**报"未发现 /mnt/HDD* 挂载点"？**
硬盘测试前必须先挂载：`bash disk-mount.sh mount`；或显式指定 `--dirs "/mnt/HDD01 …"`。显式 `--dirs` 的目录同样会校验是否为独立挂载点，不是则直接拒绝启动（退出码 1）。

**挂载时提示"因 blkid 失败跳过：sdb"？**
表示该盘/分区的文件系统探测连续 5 次失败（设备忙、未就绪、权限等），脚本**不会格式化该盘**、直接跳过，其他盘照常挂载，结束时退出码 1。请等设备就绪（`udevadm settle`）后重跑；若多块盘中只有部分失败，可先用已挂载成功的 `/mnt/HDD*` 开始压测。

**结论为"异常（空间不足 ENOSPC，非磁盘故障）"？**
压测写入量超过该盘可用空间（如 `--hdd-bytes` 默认 10G 大于该分区实际可用空间，或 `STRESS_MIN_PART_MIB` 被下调后选到较小的分区）。属空间不足、不是坏盘，可换大分区或调小 `--hdd-bytes` 后重测；`disk-mount.sh mount` 计划阶段已按"序号最小的容量达标（≥12G）分区"选盘，分区全 < 12G 的盘会直接跳过并提示用 `--rebuild`，挂载后还有 ≥10G 可用空间复核（不足立即卸载并计失败）。

**结论为"异常（内核 I/O 错误，见 error.log）"？**
`dmesg` 增量检测到该盘设备的 I/O 报错（`EXT4-fs error`、`I/O error`、`Buffer I/O error`、`blk_update_request`、`critical medium error`、`ata`/`nvme` 错误等），即使 `status.txt` 为 `OK` 也判异常。需结合 `error.log` 原始行与硬件巡检判断是否换盘；`summary.txt` 中"未归因内核 I/O 错误 N 条"表示另有报错无法归因到本盘（不计入本盘结论），也建议一并核查。

**监控进程什么时候退出？**
`monitor-loop` 在 `stress.pids` 中所有进程消失后自动结束（正常跑完或被停止后）。若压测还在跑但 status 显示"监控进程: 已退出"，属异常，请反馈。

**--model 有什么用？**
`--model` **只影响报告标注，不参与任何参数分配**：支持海光四位数字型号（如 5380/7380/7360/9800）、AMD EPYC（如 `EPYC-7763`）、Intel Xeon（如 `Xeon-6338`）。默认 `auto` 优先从 CPU 信息**智能识别多品牌型号**：从 `lscpu "Model name"`（或 `/proc/cpuinfo "model name"`）按品牌提取——海光 `C86-3G` 后型号数字（如 `Hygon C86-3G 9800` → 9800）、AMD `EPYC` 后型号（如 `AMD EPYC 7763` → `EPYC-7763`）、Intel `Xeon` 后型号（如 `Intel(R) Xeon(R) Gold 6338` → `Xeon-6338`），兼容中英文输出（Model name / 型号名称）、大小写与多空格；无品牌匹配返回空、不误报。识别成功时启动日志打印"检测到机型 X（来源: 智能识别 CPU 信息）"，识别值写入 `run-config.txt` 机型字段，复核可一眼看到型号来源；识别失败才回退**逻辑线程分界**：`逻辑线程 ≥ 120 → 7380`；`≥ 90 → 7360`；`≥ 64 → 5380`；线程不可用（n=0）时按内存兜底：`MemTotal ≥ 800G → 7380`、`≥ 450G → 7360`、否则 `5380`（来源标注"逻辑线程分界/内存兜底"）。识别结果还会与实测逻辑线程**交叉校验**：不一致（偏差 >10%）时明确提示"型号识别结果与实测线程不符"；**仅海光四位数字型号与实测矛盾时才按实测线程分界修正**并提示（如检测 5380 标称 64 线程、实测 128 线程 → 修正为 7380）；AMD/Intel 品牌型号（EPYC-xxxx / Xeon-xxxx）保留品牌标注、不做分界修正；型号标称未知（如 `EPYC-9999`）跳过标称校验、不误报。实测线程数与机型标称值（海光 5380=64 / 7360=96 / 7380=128；AMD EPYC-7763=128 / EPYC-7543=64；Intel Xeon-6338=64 / Xeon-8380=112，未知型号跳过交叉校验）偏差 >10% 时提示疑似单路 CPU，参数仍按实测推导。CPU/内存参数不需要 `--model`，也可手动指定：`bash stress-test.sh start mem --model EPYC-7763`。

**报"未找到 stress"？**
先运行 `sudo bash install.sh` 安装，再 `bash verify.sh` 验证。

**参数记不住？**
不带参数直接运行 `bash stress-test.sh` 或 `bash disk-mount.sh`，会打印完整用法。

## 8. 参数推导规则（按实测规格，不查机型预设）

`start cpu|mem|combo` 的 CPU/内存参数在启动时由本机实测值推导，**不再按机型查表**：

| 参数 | 推导规则 | 环境变量（默认值） |
|---|---|---|
| CPU worker 数 | `round(逻辑线程 × 25/32)`，下限 1；逻辑线程 = 物理核 × 每核线程数（SMT 探测：开=2、关=1、未知按架构兜底：ARM64 按 1、x86 默认开=2）；SMT 开启 5380/7360/7380 → 50/75/100，SMT 关闭 → 25/38/50 | 物理核识别失败时回退 `round(nproc × 78%)`：`CPU_MAX_PCT=78` |
| `--vm` 内存条根数 | 等于实际内存条根数：`dmidecode -t 17` 统计已安装槽位；失败回退 EDAC（`/sys/devices/system/edac/mc`） | `DMI_BIN=dmidecode`、`EDAC_ROOT=…` |
| 单 worker 字节 | `单条容量 − max(6G, 单条容量/8)`（32G→26G、64G→56G、128G→112G） | — |
| 兜底单 worker | 混合容量 / EDAC 无容量 / 显式 `--vm` ≠ DIMM 根数：`MemTotal × 82% ÷ 根数` | `MEM_TARGET_PCT=82`（仅兜底路径） |
| 分配上限 | `min(模块总容量 × 88%, MemTotal × 92%, MemTotal − (盘数 × hdd-bytes × 1.2 + 8G))`，超限逐 GiB 下调单 worker | `MEM_MAX_PCT=88`、`MEM_TOTAL_MAX_PCT=92`、`DISK_CACHE_FACTOR_PCT=120`、`DISK_CACHE_MIN_G=8` |
| `--vm-keep` | `mem` / `combo` 固定追加（内存常驻、压力持续），`cpu` / `hdd` 不加 | — |

- **SMT 状态参与 CPU worker 分配**：`smt_tpc`/`smt_status`（`lscpu` 中英文标签 `Thread(s) per core` / `每个核的线程数` → `/sys/devices/system/cpu/smt/active` → `control` → **物理核与逻辑线程比值兜底**（两者整除且商为 1/2 时采信，如 96 核/96 线程=1、48 核/96 线程=2）→ 未知）探测每核线程数，逻辑线程 = 物理核 × tpc（未知按架构兜底：ARM64 按 1、x86 默认按开 tpc=2），CPU worker = `round(逻辑线程 × 25/32)`；结果写入 run-config 的 `smt=` 字段，同时用于资源计划标注与机型交叉校验；SMT 关闭（每核1线程）时逻辑线程减半，worker 相应减半（5380→25、7360→38、7380→50）。
- **ARM64（aarch64）机型**：飞腾/鲲鹏为每核 1 线程（SMT 不支持，内核无 `/sys/devices/system/cpu/smt/*`），逻辑线程 = 物理核；`smt_tpc` 会用物理核与逻辑线程的比值兜底（96 核/96 线程 → 1），仍探测不到时 ARM64 默认按 1（x86 仍按开=2）；`oneclick.sh` 中高强度 full 模式与自动推导共用同一兜底口径（`smt_tpc_or_default`），避免 full 模式在 96 核 1 线程机上按 192 逻辑线程超配；若平台 `core_id` 不可信导致物理核数明显少于线程数的 1/4，脚本会打印"物理核探测结果异常"并回退按 nproc 推导（自动推导 `round(nproc × 78%)`、full 模式 `round(nproc × 70%)`），避免 CPU 压测 worker 过少导致负载不足。
- **三道上限取最小**：`cap_module`（模块总容量 × 88%，避免吃穿模块容量）、`cap_mem`（MemTotal × 92%，防 OOM）、`cap_disk`（MemTotal − 盘数 × hdd-bytes × 1.2 − 8G，给页缓存/脏页留空间）。盘越多、内存越小，自动压得越低。`combo` / `mem` 的"盘数"取 `max(实际盘目录数 + --sysdisk, --peer-disks N)`（未传 `--peer-disks` 时仅按实际盘数）。
- **多盘自动下调示例**（12 块数据盘、`--hdd-bytes 10G`，磁盘预留 12×10G×1.2+8G = 152G）：

  | 内存规格 | `cap_disk` | 单 worker | 实际下发总量 |
  |---|---|---|---|
  | 512G / 16×32G | 360G | 22G | 352G |
  | 768G / 24×32G | 616G | 25G | 600G |
  | 1024G / 16×64G | 872G | 54G | 864G |
  | 1152G / 18×64G | 1000G | 55G | 990G |

  > 上表按标称容量估算；实际 MemTotal 略低，脚本按 MemTotal 计算时单 worker 可能再低 1G（例如 512G 场景约 21G、1024G 场景约 53G）。

- **内存条根数探测失败**（dmidecode 结果无效（0 或超过 256）时自动回退 EDAC；dmidecode 与 EDAC 两路来源都无效才算探测失败）：本次 `start mem/combo` 直接中止（退出码 1，不建结果目录、不启动 stress），并直接给出**可复制执行的建议命令**——按本机 MemTotal 算好 16 个 worker 与单 worker 字节（兜底总量 = 82%，不超 92%），例如 `bash stress-test.sh start mem --vm 16 --vm-bytes <脚本推导值>G --timeout 10h`；若知道实际根数，推荐只填根数 `bash stress-test.sh start mem --vm <实际根数>`，单 worker 字节由脚本自动推导。MemTotal 也读不到时，建议命令改为同时给 `--vm` 与 `--vm-bytes`。根数可从开机 BIOS 内存信息、机箱/主板标签获取，或 `sudo lshw -class memory | grep -c 'bank:'`；离线包已内置 `rpms/dmidecode-3.2-10.el8.<arch>.rpm`，`sudo bash install.sh` 后即可恢复自动探测。`start cpu` 不受影响。
- **MemTotal 不可读**（`/proc/meminfo` 无 MemTotal）且走自动推导：同样中止（退出码 1）；若显式给了 `--vm-bytes`，则按显式值继续，并在 `run-config.txt` 标注"未做内存裁剪"。
- **单 worker 不足 1G**（如 MemTotal 4G / 16 根）：报错退出（退出码 1），提示"单 worker 内存不足 1G（MemTotal XG / N 根），无法压测"。
- **显式参数优先**：`--cpu` / `--vm` / `--vm-bytes` 给出即原样使用，自动推导只补未给出的参数；显式 `--vm-bytes` 不做分配上限裁剪（仅打印超限警告）。
- `--model` 仅用于 `run-config.txt` / `review` 的机型标注与"实测线程 vs 标称线程"交叉校验，**不参与参数分配**。

### 8.1 四组标定案例回算（v3 回归样本）

| 内存规格 | DIMM 根数 | 单根容量 | 推导 `--vm` | 单 worker | 实际下发总量 | 占模块总容量 |
|---|---|---|---|---|---|---|
| 512G | 16 | 32 GiB | 16 | 26G | 416G | 81.25% |
| 1024G | 16 | 64 GiB | 16 | 56G | 896G | 87.5% |
| 1152G | 18 | 64 GiB | 18 | 56G | 1008G | 87.5% |
| 768G | 24 | 32 GiB | 24 | 26G | 624G | 81.25% |

> 四组均为 64 物理核、SMT 开启（128 逻辑线程），CPU worker 统一推导为 `round(128 × 25/32) = 100`；单 worker 按单条容量规则推导，总量均落在模块总容量 88% 上限内。数据盘较多时再受 `cap_disk` 约束自动下调（见上表）。

默认 `--timeout 10h`。**显式参数可覆盖自动推导**：`--timeout`、`--cpu`、`--vm`、`--vm-bytes`、`--hdd-bytes`、`--dirs`、`--peer-disks`（仅 combo/mem）均可手动指定；hdd/combo 模式还可加 `--sysdisk`（压系统盘，见第 11 节），例如：

```bash
bash stress-test.sh start cpu --timeout 6h --cpu 64
bash stress-test.sh start mem --vm 12 --vm-bytes 60G
```

## 9. 安全提示

- **系统盘永不测试**：disk-mount.sh 按 `df /` 识别系统盘并在任何分支硬跳过，`list` 中标出；选择含系统盘的盘符会被直接拒绝。stress hdd 压测只跑在 `/mnt/HDD*` 挂载点（或 `--dirs` 指定的目录），不涉及系统盘。
- **默认复用、不整盘清空**：`disk-mount.sh mount` 默认只挂载已有文件系统，仅对"无文件系统的分区"或"空盘"执行 `mkfs.ext4 -m 0`；但请注意 `mkfs` 仍会覆盖该分区/整盘原有内容——执行前必打印计划并要求 `y` 确认，确认前务必核对盘符、容量、动作。
- **`--rebuild` 会清空数据盘分区表**：只有显式 `--rebuild`（或 oneclick 菜单输入 `y`）才卸载旧 `/mnt/HDD*`、清空分区表并重建 1 个分区；同盘存在非 `/mnt/HDD*` 挂载点（业务数据）时整盘跳过。正式执行前建议先 `bash disk-mount.sh mount --disks all --dry-run` 核对计划。
- **执行前确认计划**：mount 的挂载计划、umount 的卸载清单都要确认无误后再执行；start 启动后可在结果目录的 `run-config.txt` 核对实际机型与参数（`status` 只显示类型、进程数、剩余时长等概览）。
- **内存总量勿超物理内存**：`start mem/combo` 默认按本机实测推导——单 worker 按 `单条容量 − max(6G, 单条容量/8)`，总量受**三道上限取最小**约束（`模块总容量 × 88%`、`MemTotal × 92%`、`MemTotal − (盘数 × hdd-bytes × 1.2 + 8G)`，环境变量 `MEM_MAX_PCT` / `MEM_TOTAL_MAX_PCT` / `DISK_CACHE_FACTOR_PCT` / `DISK_CACHE_MIN_G`），超出时自动下调并在启动输出与 `run-config.txt` 中标注，无需手工换算；**分配上限不是验收达成阈值**，两者不可混用。显式 `--vm-bytes` 不受该机制约束（仅打印警告），手动调大时请自行核对，避免 OOM。
- 压测会显著提升 CPU 温度与功耗，请确认机房散热环境；10h 长测已 nohup 后台化，可脱离 ssh 会话，但**请勿在压测期间重启服务器**（结果目录会保留，但进程不会自动恢复）。

## 10. 组合测试（start combo）

一条命令同时压 **CPU + 内存 + 全部数据盘 hdd**（默认 10h，CPU/内存参数按实测推导，与 cpu/mem/hdd 单测相同）：

```bash
bash stress-test.sh start combo
```

要点：

- **数据盘需先挂载**（见第 3 节）：默认扫描 `/mnt/HDD*`，每盘一个 `stress --hdd 1 --hdd-bytes 10G` 后台进程，各自独立日志 `stress-HDD01.log`、`stress-HDD02.log` …；可用 `--dirs "/mnt/HDD01 /mnt/HDD02"` 指定。若未发现 `/mnt/HDD*` 挂载点，脚本会警告"未发现 /mnt/HDD* 挂载点，combo 模式无数据盘"，并**降级为仅 CPU/内存**（可配合 `--sysdisk` 只压系统盘），不会报错退出。
- **结果目录**为 `<时间戳>-combo/`：
  - `stress.log` —— CPU+内存组合进程（`stress --cpu N --vm M --vm-bytes X`）的原始输出；
  - `stress-HDD01.log`、`stress-HDD02.log` … —— 每数据盘一份；启用 `--sysdisk` 时另有 `stress-SYSDISK.log`；
  - `stress.exitcode` / `stress-HDDxx.exitcode` / `stress-SYSDISK.exitcode` —— 对应退出码（0 正常 / 非 0 异常）；
  - `monitor.csv`（30 秒一条系统状态）、`summary.txt`（review 生成）。
- **查看日志**（运行期间）：

  ```bash
  bash stress-test.sh status                                # 总览运行中任务
  tail -f /root/stress-test/<时间戳>-combo/monitor.csv      # 实时系统监控
  tail -f /root/stress-test/<时间戳>-combo/stress.log       # CPU+内存组合进程输出
  tail -f /root/stress-test/<时间戳>-combo/stress-HDD01.log # 某数据盘 hdd 输出
  ```

- **复盘**：与单测相同，`bash stress-test.sh review`（自动选最新结果目录）或 `bash stress-test.sh review --dir <结果目录>`；`summary.txt` 会列出各退出码文件。
- **高级：`--peer-disks N`**（仅 `combo` / `mem`）：声明"外部另有多少路并发 hdd 流"，只参与内存预留（`cap_disk` 取 `max(实际盘目录数+--sysdisk, N)`）与展示，不启动 hdd 进程；**出现该参数即不再自动扫描 `/mnt/HDD*`**，此时只有显式 `--dirs` 才会在 combo 内起 hdd，`--peer-disks 0` 表示纯 CPU+内存。oneclick `all` 会自动传（值 = 数据盘数+1），手工单测一般不用。
- 组合 `--dirs` 与 `--sysdisk` 的完整用法（与脚本 usage 示例一致）：

  ```bash
  bash stress-test.sh start combo --dirs "/mnt/HDD01 /mnt/HDD02" --sysdisk   # CPU+内存+每盘 hdd+系统盘
  ```

## 11. 系统盘测试（--sysdisk）

系统盘 hdd 压测默认**关闭**：普通 `start hdd` / `start combo` 只压数据盘，不碰系统盘（disk-mount.sh 按 `df /` 识别系统盘并永不测试）。需要压系统盘时，在命令后**显式加 `--sysdisk`**：

```bash
bash stress-test.sh start hdd --sysdisk --dirs "/mnt/HDD01 /mnt/HDD02"   # 数据盘 + 系统盘
bash stress-test.sh start hdd --sysdisk      # 无 /mnt/HDD* 时自动降级为"仅压系统盘"
bash stress-test.sh start hdd --sysdisk-only # 仅压系统盘（无论是否有数据盘）
bash stress-test.sh start combo --sysdisk    # CPU + 内存 + 数据盘 + 系统盘
```

要点：

- `--sysdisk-only`：**无论是否有数据盘都只压系统盘**，不扫描 `/mnt/HDD*`（即使存在也不压）；仅对 hdd 模式生效，`combo` 模式会提示改用 `start hdd --sysdisk-only` 并退出，`cpu`/`mem` 模式提示忽略；不能与 `--dirs` 同时使用。
- `--sysdisk` **仅对 hdd/combo 模式生效**；用于 cpu/mem 模式会被忽略并提示"`--sysdisk` 仅对 hdd/combo 模式生效，cpu/mem 模式忽略该选项"。
- **运行位置**：系统盘 hdd 进程在 `/stresstest-hdd` 目录下运行（脚本自动创建，需 root 权限，创建失败会提示"无法创建系统盘压测目录 /stresstest-hdd"）。stress 会在此目录写压测文件（大小约等于 `--hdd-bytes`），**测试结束后脚本不自动清理**，确认结果已拷回后请手动清理：`rm -f /stresstest-hdd/*`（压测运行期间请勿执行）。
- **压测对象与覆盖边界**：系统盘压测即**根文件系统压测**（不分区、不格式化、不挂载），`run-config.txt` 与 `summary.txt` 会写明 `压测对象: 系统盘（根文件系统压测）` 与 `覆盖边界: 不覆盖 /boot、/boot/efi、swap、未分配空间；LVM/RAID 下写入可能跨多个物理盘`——结论只代表根文件系统所在存储链路，不代表整块系统盘或全部物理盘。
- **空间预检**：启动前脚本先检查 `/` 可用空间，要求 ≥ `hdd-bytes × 1.2`（如默认 `--hdd-bytes 10G` 需 ≥ 12G），不足则整体退出、不启动任何进程、不建结果目录，并提示"系统盘 / 可用空间不足"。注意 `--sysdisk` 的空间预检要求 `--hdd-bytes` **以 G 为单位**（如 `10G`）。
- **`--dirs` 勿与系统盘重复**：`--dirs` 显式指定的目录请勿包含 `/stresstest-hdd` 或系统盘相关路径（默认 `/mnt/HDD*` 扫描不涉及系统盘）。
- **建议先冒烟**：正式 10h 前先做一次 60s 冒烟验证全链路，结束后确认结果目录出现 `stress-SYSDISK.log` 且退出码为 0：

  ```bash
  bash stress-test.sh start combo --timeout 60s --sysdisk
  ```

  （若有数据盘需先挂载或用 `--dirs` 指定；无数据盘时会按第 10 节降级为 CPU/内存 + 系统盘。）

## 12. U 盘挂载与本地 yum 源管理（mount-iso.sh）

无外网服务器安装依赖（如 stress 缺依赖）时，用 `mount-iso.sh` 一键管理本地 yum 源，四个子命令：

```bash
# 进入离线包目录（按实际位置调整）
cd /root/offline-stress-pkg

# 1) 构建 yum 源：createrepo 生成 repodata（需 root）
#    RPM 来源优先级：U盘内（已挂载且含 *.rpm） > --rpm-dir > 包内 rpms/
sudo bash mount-iso.sh build
sudo bash mount-iso.sh build --rpm-dir /root/my-rpms    # ← 换成你实际的 RPM 目录

# 2) 一键：U盘挂载 → 复制源目录到 /opt/kylin-repo → 配置本地 yum 源
sudo bash mount-iso.sh mount

# 3) 查看 U 盘挂载与本地源状态
bash mount-iso.sh status

# 4) 卸载 U 盘（不影响已复制的本地源）
sudo bash mount-iso.sh umount
```

> 注意：脚本必须在包目录内执行（或写脚本绝对路径）；`build`/`mount`/`umount` 需 root，`status` 无需；`--rpm-dir` 后必须填**实际目录**，不能照抄 `/path/to/rpms`。

要点：

- **build**：在 RPM 目录执行 `createrepo --update` 生成 `repodata/`；结果复制到 `/opt/kylin-repo`，U 盘已挂载时另写一份 `<U盘>/kylin-repo`（方便拷到其他机器）。U 盘内 RPM 识别范围为 `maxdepth 2`，优先 `<U盘>/rpms` 子目录，仅以实际含 `*.rpm` 的目录作为源（避免把整盘复制进去）。需已安装 `createrepo`（`yum install createrepo` 或 `dnf install createrepo_c`），缺失时脚本直接提示并退出。
- **mount**：自动检测首块 USB 盘（`TRAN=usb`，系统盘硬排除）→ 挂载到 `/mnt/usb` → 在 U 盘内查找含 `repodata` 的目录 → 复制到 `/opt/kylin-repo` → 写 `/etc/yum.repos.d/kylin-local.repo`（`baseurl=file:///opt/kylin-repo`）。**repo 文件已存在时不覆盖（会提示实际 baseurl）**。**复制完成后 U 盘可拔，源仍可用**。
- **umount**：仅卸载 U 盘，**不删除** `/opt/kylin-repo` 与 repo 文件；清理需手动：`rm -rf /opt/kylin-repo`、`rm -f /etc/yum.repos.d/kylin-local.repo`。
- **建议先演练**：`DRY_RUN=1 bash mount-iso.sh mount` 只打印计划不落盘，核对无误后再正式执行。
- 可覆盖路径：`USB_MOUNT_POINT`（默认 /mnt/usb）、`REPO_DEST`（默认 /opt/kylin-repo）、`YUM_REPO_FILE`（默认 /etc/yum.repos.d/kylin-local.repo）。
- **安全弹出 U 盘**：`sudo bash usb-eject.sh` 自动识别 U 盘并卸载其全部挂载点（含 `/run/media`），加 `--poweroff` 可断电。

## 13. 报告归档规范（批次汇总 + 单机报告）

### 13.1 目的与两层结构

现场验收要的不是"跑完了"，而是**可复核的结论**。报告固定分两层，结论先行、论据在后：

| 层 | 文件 | 回答的问题 | 读者 |
|---|---|---|---|
| 结论层 | `批次汇总-<N>机-<模式>-<时长>-<YYYYMMDD>.md` | 这一批能不能过？机器之间有没有差异？ | 项目负责人 / 验收方 |
| 证据层 | `服务器综合压力测试报告-<机型>-<设备标识>-<YYYYMMDD>.md` | 这台机器为什么过/不过？依据在哪？ | 测试执行 / 复核人员 |

两层都由 `stress-report.sh` 从结果目录**自动生成**（纯 bash + awk，不依赖 python、不依赖大模型），同一份原始数据重复生成的结果一致（仅"报告生成时间"一行不同）。

### 13.2 目录规范

```
docs/压测报告/
└── <批次标识>-<归档日期>/                     # 例：oneclick-20261217-191929_20261218-004014-20261218
    ├── 批次汇总-2机-full-10h-20261218.md      # 两台及以上才有
    ├── 服务器综合压力测试报告-Phytium-S5000C-A1-20261218.md
    └── 服务器综合压力测试报告-Phytium-S5000C-B1-20261218.md
```

- `<批次标识>`：优先用 oneclick 批次目录名（`oneclick-<YYYYMMDD>-<HHMMSS>`）；多机一批时用 `A机批次_B机批次`；
- `<归档日期>`：报告定稿日期（YYYYMMDD），与运行日期不同时以定稿日期为准；
- 单个批次的报告与原始数据**分开放**：报告进 `docs/压测报告/`，原始数据留在 `test-souce-data/` 或现场 `/root/stress-test/`（报告第六节给出绝对路径，便于回溯）。

### 13.3 文件命名（两类，脚本自动生成）

| 类型 | 命名规则 | 示例 |
|---|---|---|
| 单机报告 | `服务器综合压力测试报告-<机型>-<设备标识>-<YYYYMMDD>.md` | `服务器综合压力测试报告-Phytium-S5000C-sys-sde446G-4data-20261218.md` |
| 批次汇总 | `批次汇总-<N>机-<模式>-<时长>-<YYYYMMDD>.md` | `批次汇总-2机-full-10h-20261218.md` |

- **机型**：取 `run-config.txt` 的 `机型:`（空格转 `-`），如 `Phytium-S5000C`；
- **设备标识**：`info-before.txt` 里有 hostname 时用主机名；否则退化为「系统盘 + 数据盘」摘要 `sys-<系统盘设备><容量>-<数据盘数>data`（如 `sys-sde446G-4data`）；系统盘识别不出时写 `sys-unknown`，数据盘数未知时省略 `-Ndata`（不会出现 `unknownna` 这类拼接残渣）。两台机器撞名时脚本自动追加 `-2`、`-3`；
- **YYYYMMDD**：取该机器 `status.txt` 的 `end_time` 日期（跨零点跑批不会落到"开始日"）；`status.txt` 缺失时回退为 `monitor.csv` 末条采样时间，仍取不到才用当天日期。

### 13.4 单机报告的 8 个章节（顺序固定，结论先行）

| # | 章节 | 内容要点 |
|---|---|---|
| 1 | `# 服务器综合压力测试报告` | 标题 |
| 2 | `## 结论：通过 / 部分通过 / 不通过` | 一句加粗总判定（机型 + 时长 + 是否无异常 + 是否达标）+ 判定表（判定项/目标/实测/结论 5 行，稳定性行注明"实跑 X / 计划 Y"）+ 一句话结论（含内存余量）+ 引用块元信息（设备标识/机型/批次/时间窗/报告生成时间） |
| 3 | `## 一、支撑结论的关键数据` | `1.1 分时段表现（每 2 小时）` 7 列趋势表 + 一句趋势说明；`1.2 负载达成度`（CPU 理论忙线程/逻辑线程、内存 RSS 与计划偏差%、磁盘写区间与慢采样） |
| 4 | `## 二、异常与风险` | OOM / 内核 I/O 错误 / 进程异常退出 / 内存余量 / 复盘不一致项 逐项"有·无·未采集"，有则给出任务名与日志文件，无采集依据写"未采集" |
| 5 | `## 三、测试设计与资源分配` | **5 行 × 3 列**（维度 / 分配 / 推导依据），行 = CPU worker、内存 worker、内存上限、磁盘流、时长；末附压测命令原文。`run-config.txt` 缺失时分配列写"未采集" |
| 6 | `## 四、测试环境` | CPU / 内存 / 系统盘 / 数据盘 / 未参与盘 / 工具版本（全部取自 `info-before.txt` 与 `disk-map.txt`） |
| 7 | `## 五、执行明细` | 任务·目录·目标·采样数·起止·结束状态（`state=` `reason=`）+ 覆盖率与断档统计 + error 日志情况 |
| 8 | `## 六、数据位置与局限` | 原始数据绝对路径 + 三条固定局限 |

### 13.5 判定规则（脚本内实现，改口径先改 `stress-lib-report.sh` 头部注释）

判定优先级（从高到低）：**证据缺失 → 时长不足 → 覆盖不足 → 稳定性 → 关键文件缺失/未采集 → 负载项**。

| 判定项 | 通过条件 | 不通过/例外 |
|---|---|---|
| 证据（前置） | 每个任务都有 `status.txt`、`*.exitcode` | 全部任务缺 `status.txt` → **不通过（证据缺失：缺少 status.txt）**；部分任务缺 → 稳定性行标"部分通过"；缺 `*.exitcode` 时显示"未采集"，不得写成 `exitcode=0` |
| 时长（前置） | 实跑 ≥ **计划超时 × 95%** | 实跑 < 计划×95% → **不通过（时长不足：实跑 X / 计划 Y）**；计划时长取 `超时秒数:`，缺失时由 `超时: 10h` 换算 |
| 采样覆盖 | 采样数 ÷ (**计划时长**÷30s) ≥ **95%**，且无 >90s 断档 | 不足 → **不通过**，报告写 `未达标/风险项：覆盖不足（采样 x/y，覆盖率 z%，>90s 断档 n 次）` |
| 整机稳定性 | 所有任务 `state=OK` 且 exitcode 全 0 且 `oom=no` 且 `io=no` | 任一 `state!=OK`/非 0 退出码/OOM/IO → 不通过 |
| CPU 负载 | `actual-params.txt` 的 `main_cpu` ≥ `run-config` 的 CPU worker 数，且 CPU 均值 ≥ **75%** | worker 低于计划 → 部分通过（记"worker 未达计划"）；缺 `actual-params.txt` → **未采集** |
| 内存负载 | `rss_total_kb` 对 `内存需求` 的 GiB 值达成率 ≥ **80%** | < 80% → 不通过（内存不足）；RSS 或目标缺失 → **未采集** |
| 磁盘负载 | 每个 hdd 任务 `state=OK`，且写均值 ≥ **500 MB/s**、写 <1 GB/s 的采样占比 ≤ **5%** | 任一不满足 → 不通过 |
| 资源分配 | `内存需求` ≤ `内存分配上限`，且 abs(CPU worker − round(逻辑线程×70%)) ≤ 1 | 否则结论列写"偏离"；缺任一侧数据 → **未采集** |
| **总判定** | 全部通过 → **通过** | 证据缺失/时长不足/覆盖不足/稳定性不通过 → **不通过**；缺 `run-config.txt`/`actual-params.txt` 或任一项未采集、CPU/内存/磁盘任一不通过 → **部分通过** |

数值口径（同一份实现，勿另写一套）：

- **分时段**：`combo/monitor.csv` 剔除首尾各 3 行后每 240 行一桶（30s 采样 = 2h/桶，10h → 5 桶；桶数自适应），桶内取 CPU/load1/写带宽均值、可用内存最低、swap 峰值、写带宽最低；
- **时长**：实跑 = `status.txt` 的 `end_time` − `run-config.txt` 的 `开始时间`（输出"10 小时 0 分"）；计划 = `超时秒数:`（或 `超时:` 换算）；
- **覆盖率**：`monitor.csv` 数据行数 ÷ (**计划时长**÷30s)，短跑必然掉覆盖率，不会被自身时长掩盖；**断档**：相邻采样间隔 >90s 计一次；
- **内存 RSS**：combo `actual-params.txt` 的 `rss_total_kb`，目标 = `run-config.txt` 的 `内存需求`（如 `实际 416G`）；
- **忙线程数**：`main_cpu + main_vm`；**数值格式**：统一一位小数，KB 级大数加千分位，全部在 awk 内格式化（不用 bc）；
- **不编造数值**：任何缺采集依据的字段一律显示"未采集（缺少 xxx.txt）"，不用 0 值凑数，也不默认成"无异常"。

### 13.6 脚本用法

```bash
# 单机（只生成 1 份单机报告）
bash stress-report.sh --dir /root/stress-test --out ./压测报告-20261218

# 双机（生成 2 份单机报告 + 1 份批次汇总）
bash stress-report.sh --dir /mnt/usb/A1 --dir /mnt/usb/B1 --out /tmp/rpt --title full

# --dir 也可逗号分隔；--out 默认 ./压测报告-<YYYYMMDD> 并自动创建
bash stress-report.sh --dir /mnt/usb/A1,/mnt/usb/B1
```

| 参数 | 说明 |
|---|---|
| `--dir` | 一台机器的结果根目录（内含 `oneclick-*/` 与 `<YYYYMMDD-HHMMSS>-<type>/`）；可重复或逗号分隔，≥2 个时追加批次汇总 |
| `--out` | 输出目录，默认 `./压测报告-<YYYYMMDD>`，不存在自动 `mkdir -p` |
| `--title` | 批次名，默认取**本批第一台机器的模式**（如 `full`，不随 `--dir` 顺序末尾变化），只影响汇总文件名与标题 |

- **只读原始数据**：脚本不写入、不改名、不删 `--dir` 内任何文件（可对拷回的原始数据直接跑，跑完 mtime/哈希不变）；
- 缺 `stress-lib-report.sh` 时入口直接报"缺少模块文件"并退出（fail-fast），不会静默降级；
- `--dir` 下找不到任何 `*-combo` / `*-hdd` 任务目录时，入口打印 `错误: <dir> 下没有压测任务目录（*-combo / *-hdd），无法生成报告` 到 stderr 并 `exit 1`，**不产出任何 md**；
- 结果目录认不出的情况（缺 `status.txt` / `actual-params.txt` / `run-config.txt` / `disk-map.txt`）会在对应字段写**"未采集（缺少 xxx.txt）"**，不会编造 0 值或默认"无异常"。

### 13.7 验收要求（人工复核清单）

1. **结论先行**：打开文件第一屏必须能看到"通过 / 部分通过 / 不通过"与一句加粗总判定，不允许把结论放在文末；
2. **禁止只写"通过"无数据**：结论行必须有判定表支撑，判定表每个"实测"格必须能追溯到原始文件（`monitor.csv` / `status.txt` / `actual-params.txt` / `run-config.txt`）；
3. **数字对得上**：抽查 3 个数（CPU 均值、内存常驻、写均值）与 `monitor.csv` 用 awk 复算一致（允许 ±1 的四舍五入差）；
4. **异常项不能空口**：写"有"必须给出任务名与日志文件；写"无"必须有 `status.txt` / `error*.log` 依据；无依据只能写"未采集"；
5. **短跑不能算通过**：实跑时长 < 计划×95% 或覆盖不足的报告必须是不通过，验收时先看第一行判定再看明细；
6. **批次汇总**必须能点开每台机器的单机报告（相对链接可点），并能看到机器差异与共性改进项；
7. 报告定稿后按 13.2 归档进 `docs/压测报告/<批次标识>-<归档日期>/`，原始数据路径写进报告第六节。

### 13.8 局限说明（必须在报告里如实保留）

- **单盘速率可归属**：`monitor.csv` 在原 9 列（整机 `/proc/diskstats` 汇总）之后，按 `devices.txt` 目标盘**按设备追加** `<dev>_read_MBps,<dev>_write_MBps`；报告「七、每盘吞吐（按设备）」小节按设备列出读/写均值与峰值（前 9 列顺序与含义不变）；
- **设备标识已明确**：`info-before.txt` 已采集 `hostname` 与 `dmidecode -t 1` 整机序列号，设备标识优先用主机名（主机名采集不到时才退化为「系统盘 + 数据盘组合」指代）；
- **cwd 归属校验偏弱**：`每个 hdd cwd 在 dirs 集合内` 与同快照派生集合自比恒为 PASS，目前靠「hog 数 vs cwd 集合数」间接把关；
- 报告是**证据归纳**，不替代硬件巡检与业务验证；判定规则阈值（95%/75%/80%/500 MB/s/5%）是验收门槛，换项目口径需同步改脚本与本节表格。

