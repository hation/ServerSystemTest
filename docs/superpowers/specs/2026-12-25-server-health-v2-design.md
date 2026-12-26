# 服务器健康巡检工具 server-health-pkg（设计）

日期：2026-12-25
状态：设计 / 待评审（批准后进入 plan）
输入材料：《服务器健康巡检V2.1-优化方案-20261225.docx》（下称"方案"）
一句话：**把"出问题后再找命令"变成"到场先一键取证、当场给结论、带外补齐后合并成一份可发人的报告"。**

---

## 0. 已确认决策（2026-12-25 评审）

| 项 | 决策 | 来源 |
|---|---|---|
| 工具定位 | **独立新包 `server-health-pkg`**，不并入 offline-stress-pkg / server-restore | 用户 |
| 首版采集深度 | 只读全量（OS 侧全部可得）+ 带外可选（本机 ipmitool + Redfish） | 用户 |
| 输出形态 | `summary.txt` + `health.json` + `raw/` + `tar.gz` + **自包含 HTML** | 用户 |
| Profile | 四个机型 Profile 全上（H620-G50 / R6240H0含GPU / R3215裸机 / R6240H0白牌12盘位）+ generic | 用户 |
| 入口形态 | 菜单为主 + 子命令 | 用户 |
| 无 OS / BMC-only | **首版就做**：Linux 侧从救援 U 盘跑；带外数据可在 Windows 侧用 ipmitool.exe / Redfish 采集，**双平台收集后合并汇总** | 用户 |
| 基线与 diff | 首版就做（T0/T2 对比、退化即 WARN） | 用户 |
| 耗时策略 | 优先快速体检并立即出结论，结束后自动继续全量取证 | 用户 |
| 无 OS 的 U 盘环境 | **两种都支持**：Linux Live 跑带内全量；FirPE/WinPE 只跑 BMC 带外 | 用户 |
| 发行版覆盖 | **覆盖 Kylin/rpm 系**（dpkg/rpm 双分支 + `generic-kylin-v10` Profile） | 用户 |
| 交付包 | **分两档**：内部全量包（含 raw）、对外精简包（summary+HTML+关键证据） | 用户 |
| 技术栈 | Linux 侧 bash 4+；Windows 侧 PowerShell 5.1；不引入 Python/Go/二进制依赖 | 本次设计 |
| 仓库归属 | 新目录 `server-health-pkg/`（本仓库独立包，遵守 AGENTS.md 的 `*.ps1`/文档/打包约定） | 本次设计 |

用户补充原话要点：**"无 os 的时候直接用挂载 U 盘执行脚本"**、**"带外的 bmc 数据获取，可以考虑 windows 的 ipmitool 或 redfish"**、**"搞成双平台搜集信息，然后汇总成一个完整的方案"**、**"你得做好标注提醒我搜集"**、**"可以并行混合跑吗，哪个出结果我就先分析哪个"**。

---

## 1. 意图与背景

昨天现场（H620-G50 / ConnectX-6 Dx / 2230 HBA）暴露的核心痛点不是"没有命令"，而是：

1. 关键证据在动手之后就永久消失（重装清掉旧 LVM/dm、重启清掉 dmesg、复位 BMC 清掉 SEL）；
2. 结论需要人工拼 dmesg + lspci + ip + ethtool + BMC 五个来源，现场拼不出来；
3. 带内视角只有一半事实（lspci 看不到卡，BMC 却显示卡在 RiserA_Slot2）；
4. 没有基线，"和上次比变了什么"无法回答。

因此本工具的第一价值是 **一次性把证据收齐**，第二价值是 **当场给可操作结论**，第三价值是 **前后可比**。

---

## 2. 目标 / 非目标 / 反目标

### 2.1 目标

- 一条命令完成一轮巡检，产出 `summary.txt` / `health.json` / `raw/` / `tar.gz` / `report.html`。
- 默认只读；不修改网络、驱动、BIOS、BMC、RAID 配置；不联网；不安装任何依赖。
- 缺工具、无权限、无数据源时输出 `SKIP` 并写明原因，不中断、不误报 FAIL。
- 每条 `FAIL`/`WARN` 必须带：实际值、期望值、证据文件（含行号）、影响、下一步命令、runbook 路径。
- 带内（Linux）与带外（Windows 连 BMC）两侧数据可在 Windows 侧合并成一份完整报告，且明确标注来源。
- 同一套核心逻辑通过 Profile 适配不同机型/发行版，不把 H620-G50 硬编码进公共逻辑。
- 支持基线保存与 diff，关键项退化直接标 WARN。

### 2.2 非目标（首版不做）

- 不做压力测试（不实现 `--stress`），与 offline-stress-pkg 保持解耦。
- 不做自动修复、自动装驱动、自动改 BIOS/BMC/网络、自动重启。
- 不做 Prometheus/Zabbix 导出、多机资产库、周期采集。
- 不做 Windows 原生 UI；Windows 侧只有两个 PowerShell 脚本。
- 不解析厂商私有 SEL（无法映射的事件保留原始文本 + hex，标"未解析"）。

### 2.3 反目标（做了即失败）

- 巡检过程写入目标系统盘、改动任何配置、或上传任何数据。
- 因缺少 `ethtool`/`ipmitool`/MFT 就整体失败或中止。
- 把"管理 down / 未配 IP"误判成硬件故障，或把"白牌 DMI 为空"判 FAIL。
- 把 BMC 密码、Token、私钥写进 `raw/`、`summary.txt`、`health.json`。
- 循环刷 BMC 接口导致 BMC 80/443 不可达（昨天现场真实发生过）。

---

## 3. 架构

### 3.1 双平台分工

```
┌──────────────── Linux 目标机 / 救援 U 盘（带内） ───────────────┐
│ health.sh  → detect → profile → 并行 collectors → 带内判定     │
│            → summary.txt + health.json + raw/ + tar.gz         │
│            → NEXT-STEPS.txt（提醒还需补采哪些带外数据）         │
└────────────────────────────────────────────────────────────────┘
                             │  （U 盘 / scp 拷回）
                             ▼
┌──────────────── Windows 运维机（带外 + 汇总） ─────────────────┐
│ Collect-Bmc.ps1   → Redfish 优先 / ipmitool.exe 回退           │
│                   → bmc-fragment.json（BMC 判定见 §3.1）       │
│ Merge-Health.ps1  → 合并所有 fragment → health.json            │
│                   → summary.txt + report.html + 交付 zip       │
└────────────────────────────────────────────────────────────────┘
```

**职责边界（关键设计决定）**：

- **带内判定在 bash 侧实现**（SYS/APP/PCI/RAS/STO/NET 各域，以及 BMC-001/002/003/004）。
- **带外判定在 PowerShell 侧实现**（BMC-002/003/004/005/006）。
- **同一现象两端用同一 id 与同一级别**：BMC-002/003/004 两侧都判，id 与状态/级别写死一致（见 §6 采集矩阵、§8.2）；
  **只有一侧能判的用专用 id**：BMC-001（带内 IPMI 不可用，INFO/P2）只由带内产出，BMC-005（带外采集降级，WARN/P2）
  与 BMC-006（带外资产缺失，WARN/P2）只由带外产出（带内的 BMC-006 只是恒 SKIP 的兜底行）。
- 因此不存在"同一现象两套判定漂移"：`Merge-Health.ps1` 只按 id 做**拼接**（同 id 取最严重状态并记 `sources[]`）+ 渲染 + 汇总计数，不改写任一侧的判定结果。

### 3.2 为什么不并进 offline-stress-pkg

（评审已确认，记录理由备查）使用时机冲突（巡检要在装任何 RPM 之前、OS 可能不存在时跑）、体积差两个量级（RPM 几十 MB vs 几百 KB）、压测包对外接口被 GUI 与并行开发依赖不能随意扩展、风险等级不同（只读 vs 挂载/清盘）。工程约定（VERSION、双 zip、入口+lib 拆分、菜单风格、中文文档）沿用，**代码不共享**。

### 3.3 目录结构

```
server-health-pkg/
├── VERSION                          # 语义化版本，打包时读取
├── health.sh                        # 唯一入口（菜单 + 子命令）
├── lib/
│   ├── common.sh                    # 日志/时间戳/超时执行/JSON 转义/工具探测/并行调度
│   ├── detect.sh                    # OS/内核/机型/SN/Secure Boot/taint/root/虚拟化/Live 判定
│   ├── profile.sh                   # Profile 加载、期望比对工具函数
│   ├── facts.sh                     # fact 写入接口（所有采集器唯一出口）
│   ├── collect-platform.sh          # L0 平台与固件
│   ├── collect-bmc.sh               # L1 带内 IPMI（本机 /dev/ipmi0）
│   ├── collect-ras.sh               # L2 内存/RAS/PCIe
│   ├── collect-storage.sh           # L3 存储与 HBA
│   ├── collect-network.sh           # L4 网络与链路（最重）
│   ├── collect-software.sh          # L5 软件与服务
│   ├── rules.sh                     # 带内声明式规则解释器
│   ├── report.sh                    # summary.txt / health.json / manifest / tar.gz / HTML
│   ├── baseline.sh                  # 基线保存、加载、diff
│   └── live.sh                      # 救援 U 盘 / 只读介质 / Live 模式处理
├── profiles/
│   ├── generic-linux.profile
│   ├── h620-g50-ubuntu2404.profile
│   ├── r6240h0-ubuntu2404-gpu.profile
│   ├── r3215-barebone.profile
│   └── r6240h0-whitelabel-barebone.profile
├── rules/
│   ├── 10-platform.rules
│   ├── 30-ras-pcie.rules
│   ├── 40-storage.rules
│   ├── 50-network.rules
│   └── 60-software.rules
├── share/
│   └── report.tpl                   # HTML 模板（自包含 CSS + 极简内联 JS），两端共用同一份
├── windows/
│   ├── Collect-Bmc.ps1              # 带外采集 + BMC 判定
│   └── Merge-Health.ps1             # 合并 + 渲染 + 打包
├── tests/
│   ├── fixtures/<case>/facts/*.tsv   # 归一化事实夹具
│   ├── fixtures/<case>/raw/*.txt     # 原始输出夹具
│   ├── expectations/<case>.expected  # 期望 findings（id/status）
│   ├── run-tests.sh                  # bash 侧回归（WSL 可跑）
│   └── run-tests.ps1                 # Windows 侧回归（合并/渲染/脱敏）
├── docs/
│   ├── README.md                     # 简介 + 5 分钟上手
│   ├── operation-manual.md           # 现场操作手册（含 U 盘救援流程）
│   └── runbook/*.md                  # 每个 FAIL id 的处置手册
└── pack.ps1                          # 打两个 zip 到 dist/（带/不带版本号，内容一致）
```

---

## 4. 数据契约（并行开发的基础）

### 4.1 fact（采集器 → 判定层）

所有采集器**只做两件事**：写原始输出到 `raw/`，写归一化事实到 `facts/*.tsv`。判定层只读 `facts/`。这是并行开发与夹具回归的唯一切面。

`facts/<domain>.tsv` 每行 5 列，`\t` 分隔：

```
<key>\t<value>\t<source>\t<evidence_file>:<line_range>\t<raw_excerpt>
```

示例：

```
pci.15b3:101d.count	2	in-band	raw/lspci-nnk.txt:41-44	01:00.0 Ethernet controller [0200]: Mellanox ...
pci.15b3:101d.driver	mlx5_core	in-band	raw/lspci-nnk.txt:41-44	Kernel driver in use: mlx5_core
net.enp1s0f0np0.operstate	down	in-band	raw/ip-br-link.txt:7	enp1s0f0np0 DOWN
net.enp1s0f0np0.admin_up	no	in-band	raw/ip-br-link.txt:7	
nic.0000:01:00.0.netdev_count	0	in-band	raw/net-bdf-map.txt:3	
```

约束：
- key 用小写 + 点分层级，**同一 key 允许出现多行**（多网口/多盘/多传感器）。
- 任何字段读不到时不写该行；判定层遇到缺 key → 该规则 `SKIP`，不判 FAIL。
- `source` 取值固定：`in-band` / `oob-ipmi` / `redfish` / `os` / `vendor-cli` / `manual`。

### 4.2 finding（判定输出）

```json
{
  "id": "NET-008",
  "status": "FAIL",
  "severity": "P0",
  "title": "Mellanox 报告高温或固件致命错误",
  "actual": "dmesg 命中 'High temperature (synd 0x10)' 与 'Fatal error'",
  "expected": "无 High temperature / Fatal error",
  "evidence": [{"file": "raw/dmesg-mlx5.txt", "lines": "12-35"}],
  "impact": "固件进入 fatal，网口可能消失",
  "hint": "mget_temp -d 0000:01:00.0；检查散热片/风道；换槽交叉验证",
  "runbook": "docs/runbook/NET-008.md",
  "source": "in-band"
}
```

### 4.3 health.json 骨架

```json
{
  "schema_version": "1.0",
  "tool": {"name": "server-health", "version": "0.1.0"},
  "run": {
    "machine_id": "H620G50SNABC123", "id_quality": "sn|uuid|placeholder",
    "hostname": "h620g50", "phase": "pre|post", "mode": "inband|bmc-only|live",
    "started_at": "2026-12-25T14:00:00+08:00", "duration_s": 96,
    "collectors": [{"name": "network", "status": "ok|partial|skipped", "reason": ""}]
  },
  "env": {"model": "", "serial": "", "bios": "", "bmc": "", "os": "", "kernel": "",
          "arch": "", "secure_boot": "disabled", "tainted": ["unsigned module"]},
  "summary": {"PASS": 21, "WARN": 1, "FAIL": 0, "INFO": 5, "SKIP": 3},
  "findings": [],
  "assets": {"pci": [], "netdev": [], "disks": [], "cpus": [], "dimms": []},
  "metrics": {"temps": {}, "counters": {}, "smart": {}}
}
```

### 4.4 Profile 格式（不用 YAML，避免引入解析器）

INI 风格，`key = value`，段名固定。列表型用 `|` 分隔（与本仓库既有计划文件一致）。

```ini
[meta]
name = h620-g50-ubuntu2404
schema = 2

[target]
model = H620-G50
os = Ubuntu
kernel = 6.8.0-71-generic
kernel_lock = yes
secure_boot = disabled

[expected_pci]
#  id | count | driver | role
pci.1 = 15b3:101d | 2 | mlx5_core | 25g-data
pci.2 = 1ff2:20a2 | 2 | ps3stor | hba
pci.3 = 8086:1521 | 2 | igb | 1g-mgmt

[expected_absent]
pci.10 = 10de | 0

[modules]
ps3stor.version = 2.9.0.13
ps3stor.vermagic = 6.8.0-71-generic

[thresholds]
temp.mlx_asic_warn_c = 105
temp.mlx_asic_critical_c = 115
disk.usage_warn_pct = 85
disk.usage_fail_pct = 90

[ignore]
ignore.1 = ps3stor module verification failed
```

`[expected_absent]` 用于裸机 / 未装配 Profile：期望不存在的组件（无 CPU、无内存、无盘）命中后记 `INFO`，不产生 FAIL。

### 4.5 规则格式（声明式，10 列）

`rules/*.rules`，`|` 分隔 **10 列**（列数固定，解析器按位置取，末列可为空）：

```
id | status | severity | key | op | value | title | hint | runbook | impact
```

- `key`：fact key，支持两种占位符：
  - `{inst}`：**实例作用域**，如 `nic.{inst}.netdev_count`。同一个规则 id 的多行若共用 `{inst}`，则仅在**同一个实例**上同时成立才触发（解决"四口坏一口"的误判）。
  - `*`：仅用于单行规则的聚合匹配（如 `net.*.operstate`），不参与 `{inst}` 绑定。
- `op`：`lt` `gt` `eq` `ne` `contains` `missing` `regex` `count_lt` `count_gt` `delta_gt`
- 同一 id 的多行 = AND；任一行为 `SKIP` 级前置（如 key 缺失）则该 id 整体 `SKIP`。
- `expected` 由 `op + value` 机械生成（如 `eq 0` → "期望：0"）；`impact` 由第 10 列给出，空则按 `severity` 映射默认文案。
- 判定输出（finding）里 `evidence` 由触发行的 `<evidence_file>:<line_range>` 直接带入。

示例：

```
NET-003 | FAIL | P0 | nic.{inst}.driver | eq | mlx5_core | 驱动已绑定但没有生成网口 | 查看 dmesg mlx5 health/fatal；再核 lspci -vv | docs/runbook/NET-003.md | 网口不可用，业务网络中断
NET-003 | FAIL | P0 | nic.{inst}.netdev_count | eq | 0 | 驱动已绑定但没有生成网口 | 查看 dmesg mlx5 health/fatal；再核 lspci -vv | docs/runbook/NET-003.md | 网口不可用，业务网络中断
NET-008 | FAIL | P0 | dmesg.mlx5.health_fatal | eq | 1 | Mellanox 报告高温或固件致命错误 | 检查 ASIC 温度/风扇/风道；换槽交叉验证 | docs/runbook/NET-008.md | 固件进入 fatal，网口可能消失
```

规则文件是**唯一事实源**，bash 与（将来的）其它实现都必须通过同一组夹具回归。

---

## 5. 入口与菜单

`health.sh` 无参数进菜单；同时提供子命令给自动化调用。

```
服务器健康巡检  v0.1.0          机型：H620-G50   SN：xxxx   身份可信度：sn
──────────────────────────────────────────────────────────────
 1) 一键巡检（快检先出结论 → 自动继续全量取证）
 2) 只做快速体检（T0，目标 ≤90 秒）
 3) 只做全量取证（T1，逐盘 SMART / 全量 lspci -vv / 全部传感器）
 4) 修复后验收（T2 + 与上次基线对比）
 5) 查看上次结论
 6) 生成 Windows 侧 BMC 采集指令（带外补采提醒）
 7) 按故障域深采（nic / storage / ras / gpu / software / bmc）
 8) 基线管理（列出 / 清理 / 指定目录）
 9) 重新生成报告包（不重新采集）
 0) 退出
```

子命令：

```
health.sh snapshot  [--phase pre|post] [--profile X] [--fast|--full] [--out DIR]
health.sh diagnose  --focus nic|storage|ras|gpu|software|bmc
health.sh diff      --base <dir|json> --target <dir|json>
health.sh report    [--in DIR] [--format txt,json,html] 
health.sh bmc-only  --bmc-url URL [--out DIR]     # 无 OS 场景：只采带外
health.sh verify-pre --snapshot-dir DIR           # T0 门禁：0=完整，非0=缺失项
```

`verify-pre` 供重装/清盘前的脚本调用（方案 §13.5）。**本轮不修改 install-ps3stor.sh 等既有脚本**，只提供命令。

---

## 6. 采集矩阵（首版范围）

| 域 | 采集项（只读） | 关键判定 |
|---|---|---|
| L0 平台 | DMI(product_name/serial/board)、/etc/os-release、uname、cmdline、mokutil/efivars、tainted、虚拟化、dmidecode 内存槽位 | SYS-001..006：机型/固件/内核/Secure Boot/taint/启动参数 |
| L1 带内 BMC | `ipmitool mc info`、`fru print`、`sel elist`、`sdr elist`、`sensor list`（仅 /dev/ipmi0 可用时） | BMC-001 带内 IPMI 不可用（INFO/P2，仅带内）、BMC-002 传感器非 ok（WARN/P2）、BMC-003 PSU 冗余 degraded（WARN/P1，单 PSU 两端都 SKIP）、BMC-004 SEL Critical（FAIL/P0，分页未全量判 → SKIP）、BMC-006 带内恒 SKIP 兜底 |
| L2 RAS/PCIe | dmesg 错误签名（mce/edac/aer/hardware error）、EDAC ce/ue、`lspci -Dnnk`、`lspci -tv`、关键设备 `-vv`（LnkCap/LnkSta/DevSta/SltSta）、AER sysfs | RAS-001/002、PCI-001..005（含空桥 PresDet+、BAR no space） |
| L3 存储 | `lsblk -o ...`、`lsscsi -g`、`df -hP/-iP`、LVM/mdadm/multipath、smartctl（快检只取 `-H`，全量 `-a`/`-x`）、nvme smart-log/error-log、根盘是否在 HBA 后 | STO-001..007 |
| L4 网络 | `ip -br link/addr/route`、sysfs operstate/carrier/speed、netdev→BDF 映射、`ethtool`、`ethtool -i`、`-m`、`-S`、`--show-fec`、`devlink health`、dmesg mlx5、netplan/nmcli 配置、DNS（`/etc/resolv.conf` 的 nameserver 计数） | NET-001..010（分层：枚举→绑定→netdev→链路→IP/路由→光模块→DNS；`net.dns.count=0` 即 NET-010 WARN，DNS 层不留在"采集了但没人判"的状态） |
| L5 软件 | `systemctl --failed`、`journalctl -p err -b`（截取）、df/inode、timedatectl/chrony、resolvectl、**apt/dpkg 与 dnf/rpm 双分支**（`dpkg --audit` / `rpm -Va --nofiles --nodigest`）、内核 taint | APP-001..005 |
| L6 带外（Windows） | Redfish：ServiceRoot→Systems/Chassis/Managers/FirmwareInventory/LogServices/Thermal/Power/Storage/Ethernet；回退 `ipmitool.exe -I lanplus` | BMC-002 传感器非 ok、BMC-003 PSU 冗余、BMC-004 SEL Critical（分页未全量判 → SKIP）、BMC-005 带外采集降级（WARN/P2，仅带外）、BMC-006 资产缺失（WARN/P2，仅带外）；BMC-001 只属带内 |

窗口细节：
- 快检（T0）：不含逐盘 SMART 全量、不含 `lspci -vv` 全设备、不含 Redfish 全资源；目标 ≤90 秒。
- 全量（T1）：补齐上述，逐盘 SMART/NVMe 串行并带单盘超时（默认 30s/盘）。

---

## 7. 判定、退出码、报告

### 7.1 状态

`PASS` / `WARN` / `FAIL` / `INFO` / `SKIP`，语义同方案 §6.1。`SKIP` 必须写原因（缺工具 / 非 root / 平台不支持 / BMC 不可达）。

### 7.2 退出码

`0` 无 FAIL（含 WARN）；`1` 存在 FAIL；`2` 参数或运行错误；`3` 保留（压测中止，首版不用）。

### 7.3 产物

**一次运行 = 一个目录**（快检与全量落在同一个 run 目录，全量完成后覆盖正式产物，快检快照保留在 `history/fast/`）：

```
<out>/server-health-<machine_id>-<YYYYmmdd-HHMMSS>/
├── phase-pre/                （或 phase-post）
│   ├── summary.txt           # 全量完成前 = 快检结论；全量完成后 = 全量结论
│   ├── health.json
│   ├── NEXT-STEPS.txt        （带外补采提醒；无缺失时写"无需补采"）
│   ├── facts/*.tsv
│   └── raw/*.txt
├── history/fast/             # 快检那一版 summary/health.json（全量完成后仍可追溯）
├── baseline/<ts>.json        # 本次写入的基线副本
├── diff.txt                  （与上次基线比时生成）
├── pack/internal/            # 内部全量包内容清单
└── server-health-<id>-<ts>.tar.gz        # 内部全量包（含 raw）
    server-health-summary-<id>-<ts>.zip   # 对外精简包（summary + health.json + HTML + 关键证据）
```

- 默认 `<out>` = `./server-health-out/`；`--out` 可指向 U 盘。
- 退出码以**最后一次判定**（全量）为准；快检单独运行时以快检为准。
- **两档交付包**：
  - `tar.gz`（内部）：`summary.txt` + `health.json` + `raw/` 全量 + `facts/`；
  - `zip`（对外）：`summary.txt` + `health.json` + `report.html` + `evidence/`（只含 FAIL/WARN 引用的那几个 raw 文件）；
  - `raw/` 总量默认上限 200MB，超出时按"非关键文件先截断（保留头尾各 200 行）"处理并在 `summary.txt` 注明裁剪清单。
- 报告语言中文；`summary.txt` 固定三段：**总判定 → 关键 FAIL/WARN（带证据与下一步） → 其余统计与资产**。
- HTML：自包含（内联 CSS，极小内联 JS 做状态筛选），无外链、无字体请求；两端共用 `share/report.tpl`，只做占位符替换。

### 7.4 基线

- 目录优先级：`--baseline-dir` > `$BASELINE_DIR` > `<out>/_baseline/` > `<pkg>/../server-health-baseline/`（前两级都不可写时降级到 `./server-health-baseline/` 并提示）。
- 重装场景**基线必须外置**：每次运行结束在 `NEXT-STEPS.txt` 里写明"如需重装/清盘，请把本 run 目录与 `_baseline/` 一起拷到 U 盘"；T2 用 `--baseline-dir /mnt/usb/...` 指回外置基线。
- `machine_id` 优先级：`--machine-id` > DMI product_serial > product_uuid > BMC ServiceTag > 占位（hostname+时间）并标 `id_quality=placeholder`。
- 占位识别：`To be filled by O.E.M.`、`Default string`、`Not Specified`、全 0、空。
- diff 只比较归一化项（方案 §13.5）：findings id/status、固件/内核/驱动版本、PCI 清单、netdev 清单、存储清单、温度/风扇/错误计数/SMART delta；dmesg 只比错误签名计数与新增行摘要。
- diff 只在 Linux 侧做；`Merge-Health.ps1` 不参与 diff（避免基线职责分裂到两端）。

---

## 8. 双平台与"提醒我搜集"

### 8.1 提醒机制（硬性）

Linux 侧每次运行结束都必须做两件事：

1. 终端打印醒目块：

```
================ 还需补采（带外） ================
 未采集：BMC SEL / 传感器 / 风扇 / PSU / 固件
 请在一台 Windows 上执行（命令可直接复制）：
   powershell -ExecutionPolicy Bypass -File .\windows\Collect-Bmc.ps1 -BmcUrl https://<BMC-IP> -Out .\out
 采集完成后合并出正式报告：
   powershell -ExecutionPolicy Bypass -File .\windows\Merge-Health.ps1 -In .\out -Out .\report
 本机已尝试带内 IPMI：失败（/dev/ipmi0 不存在）
==================================================
```

2. 写入 `NEXT-STEPS.txt`（内容同上 + 具体缺失项清单 + 需要的信息：BMC 地址、账号）。

若带内 IPMI 已成功采到 SEL/SDR，则提醒降级为"可选：Redfish 可补固件清单与 Thermal/Power 明细"。

### 8.2 Windows 侧脚本

`Collect-Bmc.ps1`：
- 参数：`-BmcUrl`、`-User`、`-Password`（不给则交互读入，**不落盘不打印**）、`-Out`、`-MaxRequests`（默认 40）、`-TimeoutSec`（默认 5）、`-SkipCertCheck`（PS5.1 用 `ServerCertificateValidationCallback` 实现）。
- 顺序：Redfish 只读 → 失败则 `ipmitool.exe -I lanplus`（存在则用）→ 都不可用则输出 `SKIP` 并写明原因。
- 限流硬约束：单次运行最多 40 个请求、每资源只取一次、失败重试 1 次后停止。
- 产出：`bmc-fragment.json`（与 health.json 同 schema 的 finding 数组 + `source=redfish|oob-ipmi`）+ `raw-redfish/*.json` 原文。
- 判定 id 契约（两侧口径，改需评审）：`BMC-001` 带内 IPMI 不可用（INFO/P2，**仅带内**）；`BMC-002` 传感器非 ok（WARN/P2，两端）；`BMC-003` PSU 冗余 degraded 或单 PSU（WARN/P1；单 PSU 两端都 SKIP）；`BMC-004` SEL Critical（FAIL/P0，两端；分页未全量判 → SKIP）；`BMC-005` 带外采集降级（WARN/P2，**仅带外**）；`BMC-006` 带外资产缺失（WARN/P2，**仅带外**；带内恒 SKIP 兜底）。

`Merge-Health.ps1`：
- 输入：一个目录（可含多份 fragment / tar 解包结果），输出：`health.json`（合并）、`summary.txt`、`report.html`、`server-health-merged-<id>-<ts>.zip`。
- 合并规则：按 `machine_id` 分组；同一 finding id 多来源时保留最严重状态并记录 `sources[]`；冲突在 summary 里显式列出。
- **多机 / 占位身份**：目录里出现多个 `machine_id`，或 `id_quality=placeholder` 且存在多份 fragment 时，**必须显式指定配对**（`-Pair inband.json,bmc-fragment.json` 或 `-MachineId X`），否则直接报错退出（退出码 2），绝不静默合并两台机器的数据。
- 输出数量跟随分组：每次调用只产出**一台机器**的一套报告；多机需多次调用（避免 zip 命名与报告混淆）。
- 不重新判定，只做拼接/计数/渲染。

### 8.3 WinPE / FirPE 场景

- WinPE 里**没有 lspci/dmidecode/bash**，带内采集不可用，只做带外：`Collect-Bmc.ps1 -Mode bmc-only`。
- WinPE 的 PowerShell 可能只是可选组件：脚本启动先探测 `$PSVersionTable`；不可用则回退 `ipmitool.exe`（原生 exe，WinPE 可直接跑）走 IPMI；两者都不可用则打印手工清单（在 BMC Web 导出 SEL / 截图）并退出码 0（不算失败）。
- WinPE 下 Redfish 走 `Invoke-RestMethod`，自签证书用 `ServerCertificateValidationCallback` 放行（PS5.1 兼容），并使用 `-TimeoutSec`。
- WinPE 产出与正常 Windows 完全一致的 `bmc-fragment.json`，后续在任意 Windows 上用 `Merge-Health.ps1` 合并。

### 8.4 BMC-only（无 OS）

- Linux 侧：`health.sh bmc-only --bmc-url https://x` 用于"救援 U 盘里的 Linux 直连 BMC"；无 curl 则 SKIP 并提示走 Windows。
- 从救援 U 盘运行时自动进入 `mode=live`：输出目录强制落到可写位置（`--out` 必填或自动选 `/tmp`+提示），并记录 `rootfs=readonly/squashfs`。
- 标注：`run.mode=bmc-only`、每条 finding 的 `source` 明确为 `redfish` / `oob-ipmi` / `manual`；`summary.txt` 首行注明"本次为带外模式，OS 侧数据缺失不代表硬件故障"。

---

## 9. 安全与红线

- 默认只读；不写目标系统盘（输出目录必须非 `/`、非目标数据盘；写前校验可写性）。
- 脱敏：`password|passwd|token|Authorization|secret|private key|Wi-Fi psk` 一律过滤；`ipmitool lan print` 不采集密码字段；BMC 账号只从交互/环境变量进入，不写入任何文件。
- BMC 访问：低频、一次取全、有限重试、绝不循环；记录请求次数与耗时。
- 非 root：可读项照常，受限项 `SKIP/WARN`，报告首部提示"建议 sudo 重跑"。
- 单命令超时：默认 20 秒（逐盘 SMART 30 秒），超时记 `partial` 并继续。
- 并行：各域采集在后台子 shell 并行，互不阻塞；任一域失败不影响其它域。

---

## 10. Profile 内容要点（四个 + generic）

| Profile | 关键期望 | 特殊项 |
|---|---|---|
| `generic-linux` | 不设机型预期，只做通用阈值与软件健康 | 白牌/未知机型走这个，不得因品牌未知 FAIL |
| `generic-kylin-v10` | 不锁内核；网卡管理方式接受 NetworkManager/nmcli 或 ifcfg；包审计走 rpm | 麒麟现场默认 Profile；机型期望由用户在 `--profile` 覆盖或后续新增 |
| `h620-g50-ubuntu2404` | 15b3:101d×2(mlx5_core)、1ff2:20a2×2(ps3stor)、8086:1521×2(igb)、内核 6.8.0-71-generic、ps3stor 2.9.0.13、MLX 温度 105/115/130 | 根盘若在 HBA 后提示禁止 rmmod |
| `r6240h0-ubuntu2404-gpu` | 单路 Hygon 7390、4×32G DDR4、10de GPU 类 0300、25G×2、板载 1G×2 | GPU 驱动缺失 → FAIL 提示；nouveau 黑名单检查 |
| `r3215-barebone` | expected_absent：无 CPU/无内存、1×480G SSD、板载 1G×2 | 裸机未装配项一律 INFO/SKIP，禁止假 FAIL |
| `r6240h0-whitelabel-barebone` | vendor=unknown、expected_absent：无 CPU/无内存/无盘、Riser×2 空槽、12 盘位背板 | 资产字段占位标"资产不完整 WARN"，不误判故障 |

Profile 切换必须不改代码：`--profile` 指定文件名（不带 `.profile`）。

---

## 11. 测试与验收

### 11.1 夹具回归（bash，可在 WSL 跑）

`tests/fixtures/<case>/` 提供 `facts/*.tsv` + `raw/*.txt`，`expectations/<case>.expected` 声明期望（`NET-003=FAIL` 等）。`run-tests.sh` 只跑"判定 + 报告"链路，不真采集。

首版必测用例（来自方案 §9.1 / §13.3）：

1. 旧内核无 15b3 但 BMC 有设备 → `NET-001=FAIL`，提示交叉核对
2. dmesg 高温 fatal → `NET-008=FAIL`
3. 驱动绑定但 netdev=0 → `NET-003=FAIL`
4. 四口全 DOWN 无 IP → `NET-005=WARN`、`NET-009=WARN`（不得 FAIL）
5. 光模块 RX 低/告警 → `NET-006=WARN`
6. HBA 无驱动 / vermagic 不符 → `STO-001/002=FAIL`
7. Secure Boot 开启 → `SYS-004=FAIL`
8. 缺 ethtool/ipmitool → 对应 `SKIP`，其余正常，退出码 0
9. 非 root → 受限项 SKIP/WARN，仍产出报告
10. 正常机 → 无 FAIL（WARN 仅管理 down/无 IP）
11. 白牌 DMI 占位 → 不 FAIL，标资产不完整
12. 裸机无 CPU/内存/盘 → 全部 INFO/SKIP，无假 FAIL
13. Kylin/rpm 系：`rpm -Va` 路径生效、`dnf` 缺失时 SKIP、Profile 不锁内核通过
14. 单位置/多实例：四口只坏一口 → `NET-003` 只在坏的那个实例上 FAIL（验证 `{inst}` 作用域）
15. 交付包两档：内部 tar.gz 含 raw 全量；对外 zip 只含 FAIL/WARN 引用的证据文件

### 11.2 Windows 侧回归（PowerShell）

`tests/run-tests.ps1`：
- 合并：两份 fragment（带内 + 带外）合并后 findings 计数正确、冲突项被标记；
- 渲染：HTML 生成成功、自包含（无 `http://`/`https://` 外链）、包含所有 FAIL id；
- 脱敏：构造含 `password=xxx` 的 raw 夹具，断言输出中不含该串。

### 11.3 交付验收

- `bash tests/run-tests.sh` 全绿；`powershell tests/run-tests.ps1` 全绿。
- 在 WSL/Linux 上真机跑一次 `health.sh snapshot --fast`，产物四件套齐全、可解压、无外链。
- 包内容核对：无本机运行数据、无凭据、无绝对路径；`VERSION` 正确。
- 打包产出 `dist/server-health-pkg.zip` 与 `dist/server-health-pkg-vX.Y.Z.zip`，两者内容一致。

---

## 12. 我在设计上做的判断（评审时请顺带看）

1. **不引 YAML/jq/python**：Profile 与规则都用 `|`/INI 纯文本，bash 直接读；避免为了解析 YAML 引依赖。
2. **判定不跨端重复**：带内 bash、带外 PowerShell，各判各的；合并脚本只拼接渲染。
3. **HTML 由 Windows 合并端产出正式版**；Linux 侧也产出同名 HTML（同一模板 + 带内 findings），保证纯 Linux 流程也能拿到 HTML。两端只做占位符替换，不各自维护模板。
4. **默认输出 `./server-health-out/`**，不写 `/tmp`（重装会丢），也不写 `/var/lib`（非 root 不可写）。
5. **不修改任何既有脚本**（含 install-ps3stor.sh），只提供 `verify-pre` 供后续接入。
6. **快检/全量分两档**，一键模式先出快检结论再自动补全量，匹配"哪个先出结果先分析哪个"。
7. **Windows 侧只用 PowerShell 5.1 内置能力**（Invoke-RestMethod/Invoke-WebRequest/ConvertFrom-Json/Compress-Archive），`ipmitool.exe` 为可选增强。
8. **不建跨包共享库**：`usb-eject.sh` 等能力若需要，在包内自带最小实现（只做卸载与安全弹出提示），不与 offline-stress-pkg 耦合。
9. **快检与全量同一个 run 目录**：正式产物被全量覆盖，快检版本存 `history/fast/`，既满足"先出结论先分析"，又不丢留痕。
10. **规则用 10 列定长 + `{inst}` 实例作用域**：解决"四口坏一口"必须按实例判定的问题；`expected` 机械生成，`impact` 单独一列，保证报告里的"影响"不靠猜。
11. **WinPE 只做带外**：WinPE 没有 lspci/dmidecode/bash，强行做带内只会假数据；带内交给 Linux Live。
12. **对外包脱敏前置到采集写入时**：不在打包阶段回溯清洗，避免并行采集管道里漏掉某一处。

---

## 13. 留给 builder 的

- 各采集器内部具体命令与字段抽取方式（按 §4.1 fact 契约命名即可）。
- 规则 op 的具体实现细节（awk 实现，需处理通配与多行聚合）。
- HTML 模板的具体排版与配色。
- runbook 每篇的具体步骤文本（按 FAIL id 一篇，先覆盖案例涉及的 8 个 id）。
- 打包脚本实现（沿用本仓库 `pack*.ps1` 的 `Compress-Archive` 风格）。

---

## 14. 分期与任务拆分（批准后由 writing-plans 细化）

**串行前置（必须先做，确定契约）**：骨架 + `health.sh` 入口 + `common.sh` + `facts.sh` + fact 契约 + health.json 写入 + 空采集器桩。此步完成前不并行。

**并行批次（契约冻结后）**：

| 批次 | 任务 | 依赖 |
|---|---|---|
| A | 平台/固件采集 + RAS/PCIe 采集 | 前置 |
| B | 存储采集 + 网络采集 | 前置 |
| C | 软件采集 + 带内 IPMI 采集 | 前置 |
| D | 规则引擎 + 5 份规则文件 | A/B/C 的 fact key 冻结（可与 A/B/C 并行开发，靠夹具联调） |
| E | 报告层（summary/health.json/manifest/tar/HTML）+ 基线 diff | 前置 |
| F | Windows Collect-Bmc + Merge-Health + 模板 | 前置 + §4.2 契约 |
| G | WinPE 模式（PowerShell 探测 / ipmitool.exe 回退 / 手工清单）+ Live/U 盘模式 + 脱敏 + 超时 + verify-pre | F 完成后 |
| H | 夹具与回归用例（15 例，含 Kylin 与多实例） | D/E 完成后收口 |
| I | 打包（内部 tar.gz + 对外 zip + 双版本 zip）+ README/操作手册/runbook | 全部完成后 |

**收口复查**：全量回归 + 包内容核对 + 真机（WSL/Linux）跑一次快检。

---

## 15. 风险

| 风险 | 处理 |
|---|---|
| 各机型现场命令输出差异大（Kylin vs Ubuntu） | fact 层做容错：解析不到就不写 key，规则退 SKIP |
| `lspci -vv` 在部分内核字段缺失 | LnkSta/PresDet 解析失败标 `partial`，不给 FAIL |
| Redfish 各品牌 OEM 差异 | 只用 DMTF 标准路径；OEM 扩展不做，缺失字段标 SKIP |
| WSL 的 /proc /sys 不完整，本地验证不充分 | 夹具回归为主，真机验证列为验收项（需用户在目标机跑一次） |
| WinPE 里既无 PowerShell 也无 ipmitool.exe | 打印手工清单（BMC Web 导出 SEL/截图）并退出码 0，不算失败；手册给出离线摆放 ipmitool.exe 的位置 |
| 对外精简包仍可能带出主机名/内网 IP | 脱敏在**写 raw 时**就做，不在打包时补；对外包只挑 FAIL/WARN 引用的证据文件，并在 HTML 页脚标注"已脱敏" |
| 双平台合并冲突 | 同一 finding id 取最严重，冲突显式列出；不静默覆盖；多机必须显式配对 |
