# 批量 Redfish 自动化装系统（H3C / 中科可控）设计文档

- 日期：2026-12-09
- 状态：待评审
- 承载目录：`aoto-dev-ops/`
- 复用的现有能力：`h3c-bios-config/scripts/H3C-Redfish-Lib.ps1`（Redfish 会话、BMC 自动发现、多品牌识别、Power/Boot 基础封装）

## 1. 背景与目标

现场装系统目前靠逐台插 U 盘，效率低且容易漏配。目标是用 Redfish 在一台 Windows 控制机上批量完成：

1. 发现并筛选“符合条件”的服务器（H3C、优先中科可控）；
2. 自动配置 RAID（存在 RAID 卡时），否则单盘直装；
3. 通过 BMC 虚拟介质挂载安装 ISO 与无人值守应答盘，一次性启动安装；
4. 安装过程无人值守，自动创建系统用户；
5. 批量管理 BMC/HDM 账号（统一口令、专用运维账号）；
6. 全流程可观测：每台状态、日志、失败原因、可重试，最终产出结果汇总。

**主诉求：一次把符合条件的所有服务器成功装完系统。**

## 2. 非目标

- 不做 PXE/TFTP/DHCP 服务器，不修改现场交换机或 DHCP 配置。
- 不做多品牌全覆盖：本期只保证 H3C（HDM）可用，中科可控（XorcoreBMC）按“能力探测 + 明确报错”接入，能力不足时降级为人工确认。
- 不替代现有 `h3c-bios-config` 工具，也不修改其对外参数（仅复用其 lib，接口保持不变）。
- 不做系统安装后的业务部署（应用、域加入、监控代理等）。
- 不做跨网段/跨机房调度，控制机需能直达所有 BMC 管理网。

## 3. 关键约束与已确认事实

| 项 | 结论 | 依据 |
|---|---|---|
| 控制机 | Windows | 用户确认 |
| 文件服务 | 无现成 PXE/HTTP 文件服务器 | 用户确认 |
| H3C 虚拟介质接口 | 仅支持 **NFS / CIFS** URI，不支持 HTTP | `6W104-Redfish参考手册` 4.4.29：`Image: "cifs://user:pass@IP/share/x.iso"` |
| H3C 虚拟介质槽位 | **CD + HD 两个槽**，可同时连接 | `GET /redfish/v1/Managers/1/VirtualMedia` → `CD`、`HD` |
| 启动项 | `BootSourceOverrideTarget` 支持 `Cd`/`Hdd`/`Pxe`/`BiosSetup`，`Enabled=Once` | 同上 6.x 节 |
| 安装介质送达 | **Windows 原生 SMB 共享** + `cifs://` 挂载，无需 HTTP 文件服务器 | 上述两条组合 |
| 网络 | 新系统走内网 DHCP | 用户确认 |
| 控制机网络位置 | **只能访问 BMC 管理网，新系统业务网不可达** | 用户确认 |
| 装完的确定方式 | 无法用回调/端口验证，只能基于 BMC 电源与引导状态推断，结果标 `DONE_UNVERIFIED` | 由网络约束推导 |
| BMC 凭据 | **逐台不同，但有清单**；计划文件需按主机保存凭据引用 | 用户确认 |
| 磁盘 | 优先单盘直装；有 RAID 卡则先建卷再装 | 用户确认 |
| 清盘范围 | **部分机器有数据，需要排除清单/白名单** | 用户确认 |
| HDM 固件 | 不确定；允许先探测，必要时按确认升级 | 用户确认 |
| 操作系统 | Kylin-Server-V10-SP3-2403（x86_64）与 Windows Server 2022（2024-09 更新版） | 用户提供 ISO 名 |
| 规模 | 未明确，默认按 8 台并发、可配置 | 待现场确认 |

### 3.1 两种操作系统的无人值守机制

| OS | 应答文件 | 送达方式 |
|---|---|---|
| Kylin V10 SP3（Anaconda） | `ks.cfg` | HD 虚拟槽挂载 FAT 镜像，卷标 `OEMDRV`，根目录放 `ks.cfg`；Anaconda 自动加载 |
| Windows Server 2022 | `autounattend.xml` | HD 虚拟槽挂载 FAT 镜像（模拟 USB 可移动盘），Setup 启动时自动扫描根目录 |

> 两者都不需要改造原始 ISO，避免重建 10GB 级镜像与 UEFI 引导兼容风险。

## 4. 方案总览

```
┌──────────────────── 控制机（Windows，仅管理网） ─────────────┐
│  批量编排器 Batch-OSDeploy.ps1                               │
│   ├─ 发现/筛选（复用 H3C-Redfish-Lib 的自动发现）             │
│   ├─ 白名单校验（hosts.csv 之外的机器一律不碰）               │
│   ├─ 应答盘生成器（FAT 原始镜像：OEMDRV / ANSWER）            │
│   ├─ SMB 共享（ISO + 应答盘镜像，只读）                       │
│   └─ 状态台账（JSON journal）+ 每台日志 + 汇总报告            │
└───────────────┬───────────────────────────────┬──────────────┘
                │ Redfish (443)                 │ SMB (445)
        ┌───────▼────────┐              ┌────────▼─────────┐
        │ BMC/HDM        │◄── cifs:// ──┤ 共享：ISO/应答盘  │
        │ H3C HDM        │              └──────────────────┘
        │ 中科可控 BMC   │
        └───────┬────────┘
                │ 虚拟 CD / 虚拟 HD + BootOverride Once → Cd
        ┌───────▼────────┐
        │ 目标服务器     │── 安装完成后从硬盘启动（业务网与
        └────────────────┘    控制机不通，结果由 BMC 状态推断）
```

### 4.1 每台服务器的状态机

`DISCOVERED → PRECHECKED → RAID_READY → MEDIA_MOUNTED → BOOTING → INSTALLING → REBOOTED → DONE_UNVERIFIED`
失败进入 `FAILED(reason)`，可单独重试；台账记录每一步的时间戳与证据（HTTP 状态码、任务 ID、BMC 返回片段）。

| 状态 | 判定证据 |
|---|---|
| PRECHECKED | BMC 登录成功、品牌识别成功、VirtualMedia 集合含 CD/HD、电源状态可读 |
| RAID_READY | 无 RAID 卡（或已存在可用卷）直接通过；有卡则卷创建任务成功且卷状态 OK |
| MEDIA_MOUNTED | CD/HD 两个 `VmmControl Connect` 均返回 202 且任务完成，`Connected` 中可见镜像 |
| BOOTING | `BootSourceOverrideTarget=Cd`、`Enabled=Once` 写入成功，电源 On/Reset 成功 |
| INSTALLING | 未收到回调，但 BMC 电源状态为 On、无启动失败事件 |
| REBOOTED | 电源状态出现 Off→On 或 BootProgress 越过 OS 装载阶段 |
| VERIFIED | **控制机不可达业务网，默认无法做端口/回调验证**：以 BMC 连续观测（电源 Off→On、BootProgress 已越过介质引导、BootSourceOverride 已回落）作为“安装已完成”的证据 |
| DONE_UNVERIFIED | 达到 VERIFIED 的 BMC 证据后收尾完成（卸载介质、BootOverride 复位为 Hdd、归档）；需现场抽查确认系统可用。若后续业务网可达，可升级为真正的 VERIFIED |

## 5. 详细设计

### 5.1 入口与命令

单一入口 `Batch-OSDeploy.ps1`，子命令风格，与现有工具保持 PowerShell 习惯：

```powershell
# 1) 发现可装机器（复用自动发现：历史命中 → 上次 IP 邻近 → 常用默认 → 本机网段扫描）
.\Batch-OSDeploy.ps1 discover -User admin -Pass *** -Brands H3C,XorcoreBMC

# 2) 生成安装计划（仅 hosts.csv 白名单内的机器会成为目标）
.\Batch-OSDeploy.ps1 prepare -Os kylin -Iso D:\iso\Kylin-...iso -Hosts .\config\hosts.csv -Profile .\config\deploy.json
.\Batch-OSDeploy.ps1 prepare -Os windows -Iso D:\iso\zh-cn_windows_server_2022_...iso -Hosts .\config\hosts.csv -Profile .\config\deploy.json

# 3) 批量安装（可断点续跑）
.\Batch-OSDeploy.ps1 install -Plan .\outputs\plan-20261209-101500.json -Concurrency 8

# 4) 查看 / 重试 / 收尾
.\Batch-OSDeploy.ps1 status -Plan ...
.\Batch-OSDeploy.ps1 retry  -Plan ... -Only failed
.\Batch-OSDeploy.ps1 cleanup -Plan ...

# 5) BMC 账号批量管理
.\Batch-OSDeploy.ps1 bmc-account -Plan ... -Action EnsureOps -User opsadmin -NewPass *** -Role Administrator
```

原则：
- `discover` 只输出候选清单，**不写计划、不碰机器**；只有 `hosts.csv` 里的机器才会被 `prepare` 纳入计划。
- 不带 `-Plan` 时不允许执行破坏性动作，避免误操作。
- 所有破坏性动作（重建 RAID、清盘、改 BMC 账号）默认二次确认，`-Yes` 跳过。
- 兼容 `-Json` 输出供 GUI 调用。

### 5.2 安装计划（plan.json）

```json
{
  "planId": "20261209-101500",
  "os": "kylin",
  "iso": "D:\\iso\\Kylin-...iso",
  "share": { "path": "D:\\osdeploy\\share", "unc": "\\\\192.168.1.50\\OSDEPLOY", "user": "osdeploy", "credentialRef": "share" },
  "credentialsFile": "D:\\osdeploy\\creds.json",
  "raid": { "mode": "auto", "level": "RAID1", "createIfAbsent": true },
  "firmware": { "minHdm": "3.31", "onUnsupported": "gate" },
  "hosts": [
    {
      "ip": "192.168.1.12",
      "brand": "H3C",
      "hostname": "node-012",
      "bmcCredRef": "192.168.1.12",
      "diskIndex": 0,
      "allowed": true,
      "state": "DISCOVERED",
      "attempts": 0
    }
  ]
}
```

- `credentialsFile`：逐台 BMC 凭据库（JSON，按 `bmcCredRef` 索引，DPAPI 加密可选）；计划文件内**不出现明文口令**。
- `allowed: true` 是执行硬门槛：从 `hosts.csv` 读入时写死；未列入 `hosts.csv` 的机器不会出现在 `hosts` 中，排除清单中的机器即使被发现也不纳入。
- `hosts` 由 `prepare` 写入，`install` 只更新状态，不改名单——保证可审计、可重跑。

白名单文件 `hosts.csv`（唯一的目标来源）：

```csv
ip,brand,hostname,diskIndex,allowReinstall,note
192.168.1.12,H3C,node-012,0,false,机房A-01
192.168.1.13,H3C,node-013,0,true,可清空
```

未出现在该文件中的机器一律不触碰；有数据需要保留的机器不写入该文件即可。

### 5.3 预检（PRECHECK）

逐台只读检查：
1. 登录与品牌（H3C / XorcoreBMC / 其他→跳过并标注）。
2. `GET /redfish/v1/Managers/1`：读取 BMC/HDM 固件版本，低于基线时进入固件门槛（见 5.11）。
3. `GET /redfish/v1/Managers/1/VirtualMedia`：是否含 `CD`、`HD`；记录 `Connected` 现状。
4. `GET /redfish/v1/Systems/1`：PowerState、Boot 配置、Memory/Processor 概要。
5. `GET /redfish/v1/Systems/1/Storage`：RAID 控制器、现有卷、每块物理盘的**序号/WWN/容量/介质类型**。
6. 已装系统判定：Redfish 无标准字段，默认**不自动判定**；`hosts.csv` 未标记 `allowReinstall` 的机器在执行前单独提示确认。

### 5.4 RAID 决策

```
有 RAID 控制器？
 ├─ 已有可用卷（≥ 需求容量）→ 直接使用
 ├─ 无卷 & createIfAbsent → 建卷：默认 RAID1（≥2 盘）/ 单盘 JBOD；级别、条带、盘数可配
 └─ 建卷失败或接口不支持 → 该台 FAILED(RAID_UNSUPPORTED/RAID_CREATE_FAILED)，不继续装
无 RAID 控制器
 ├─ 只有 1 块可装盘 → 单盘直装
 └─ 多块可装盘 → 必须由 hosts.csv 的 diskIndex/diskSerial 指定；未指定则暂停该台并报错
```

- H3C：`POST /redfish/v1/Systems/1/Storage/<ctrl>/Volumes`，轮询卷/任务状态。
- 中科可控：接口差异大，先探测 `Storage` 结构与 `Volumes` 可用动作；不支持则按“已有卷可用/否则人工”处理并明确报错。
- 创建卷后必须等待任务完成并复核 `VolumeState=OK` 才进入下一步；不做“提交即认为成功”。
- 目标盘选择必须落在“去掉应答盘（HD 虚拟盘）后的逻辑盘”上；Kylin 用 `ignoredisk --only-use=<盘>`，Windows 用 `DiskID`，两者都由预检采集到的盘信息生成，不允许“猜第一块盘”。
  （Kylin 目标盘选择已由 2026-12-27 Xorcore 适配改为安装期 `%pre` 动态选盘：排除 OEMDRV 应答盘，优先 `diskIndex` 对应盘否则最大候选盘，见 `2026-12-27-xorcore-install-adaptation-design.md` §3.3。）

### 5.5 介质托管（SMB）

- 控制机创建只读 SMB 共享，目录内放：
  - 原始安装 ISO（原名）
  - `answer-<planId>-<host>.img`（每台一份应答盘，内含该台主机名/用户等差异项）
- H3C 的 `Image` 形如 `cifs://<user>:<urlencoded-pass>@<控制机IP>/<share>/<file>.iso`。
- 共享账号与口令来自 `credentialsFile` 的 `share` 条目（或执行时交互输入），不写入计划文件与日志。
- 要求：控制机与 BMC 管理网互通 445 端口；共享账号为专用低权账号，只读。
- 若 SMB 不可用，提供备选：控制机上的 NFS 服务（需用户另行安装），设计上把 URI 生成抽象成 provider。

### 5.6 应答盘镜像生成

用 `diskpart` 生成固定大小 VHD → FAT32 格式化 → 拷贝文件 → 卸载 → **去掉 VHD 尾部 512 字节 footer 得到裸盘镜像 `.img`**（HD 槽要求 Hard disk 镜像）。

- Kylin：卷标 `OEMDRV`，根目录 `ks.cfg`。
- Windows：卷标 `ANSWER`，根目录 `autounattend.xml`。
- 每台镜像 < 64MB，生成耗时秒级。
- 兼容性风险：HD 槽对镜像格式（MBR/FAT32/USB 呈现方式）的要求需真机验证；失败时回退方案见 8.2。

### 5.7 无人值守内容

**Kylin（ks.cfg）**
- `lang zh_CN.UTF-8`、`timezone Asia/Shanghai`、`keyboard us`
- `network --bootproto=dhcp --hostname=<hostname>`（业务网与控制机不通，只取 DHCP，不做回调上报）
- `rootpw --iscrypted <hash>`（口令配置化，不落明文日志）
- 普通用户 `<sysUser>`，加入 `wheel`，可选注入 SSH 公钥
- `autopart --type=lvm` 或按 RAID 卷 `ignoredisk --only-use=<盘>`；分区方案可配
- `reboot`、`selinux --enforcing`、`firewall --enabled --service=ssh`
- `%post`：仅做本地收尾（SSH 服务、时区、可选公钥），不依赖控制机可达

**Windows Server 2022（autounattend.xml）**
- `windowsPE`：中文语言包、磁盘配置（整盘清除后按 BIOS/UEFI 分区）、镜像索引（默认 `Windows Server 2022 SERVERSTANDARD`，可配 Standard/Datacenter、是否带桌面体验）
- `specialize`：`ComputerName=<hostname>`、`TimeZone=China Standard Time`
- `oobeSystem`：跳过 EULA/OOBE，创建本地管理员 `<sysUser>`，关闭自动登录
- 已知限制：镜像索引名随 ISO 版本可能不同，`prepare` 阶段从 `install.wim` 读取索引并校验，找不到就报错而不是装错版本

### 5.8 启动与安装监控

1. 两台虚拟介质 Connect 成功（202 + 任务完成）。
2. `PATCH /Systems/1`：`BootSourceOverrideTarget=Cd`、`Enabled=Once`、`Mode=UEFI`（可配 Legacy）。
3. 电源 `On` 或 `ForceRestart`。
4. 轮询（默认 30s/次）：PowerState、BootProgress、`BootSourceOverrideEnabled` 是否回落、相关 SEL 事件。
5. 完成判定：**控制机只能访问管理网，无法用回调或端口探测**，因此以 BMC 连续观测作为证据：
   - 介质引导已发生（BootProgress 越过 CD 阶段 / 电源发生一次重启）；
   - `BootSourceOverrideEnabled` 已回落到 `Disabled`；
   - 电源稳定为 On 且 BootProgress 进入 OS 运行阶段。
   三条同时满足判为 `DONE_UNVERIFIED`，并在汇总中标注“需现场抽查”。
6. 若后续提供业务网可达或 BMC 能暴露主机 IP，可增加 SSH/RDP 验证，把状态升级为 `VERIFIED`（本期不做硬门槛）。
7. 超时：默认单台 60 分钟（Windows 可配 90），超时标 `FAILED(TIMEOUT)` 并保留现场（不自动卸载介质）。

### 5.9 收尾

- 卸载 CD/HD 虚拟介质（`VmmControlType=Disconnect`）。
- `BootSourceOverrideEnabled=Disabled`（或 Target=Hdd）。
- 记录主机名、BMC IP、安装耗时、BMC 侧证据；**新系统 IP 不在控制机可见范围，汇总里留空并提示到 DHCP 服务器/交换机查询**。
- 生成 `summary.md` + `summary.csv`，失败项附原因与建议动作。

### 5.10 BMC/HDM 账号批量管理

- `EnsureOps`：存在则更新口令/权限，不存在则创建；角色默认 Administrator，账号名默认 `opsadmin`。
- 仅对计划内主机执行；失败逐台记录，不中断其他机器（除非 `-StopOnError`）。
- 默认**不删除/不禁用**原有管理员账号，避免把自己锁在门外；禁用动作需显式 `-DisableLegacy admin` 且二次确认。
- 凭据来源：`credentialsFile` 中逐台条目（`bmcCredRef`）或 `hosts.csv` 的加密列；支持 DPAPI 加密；禁止写入日志与计划文件明文。

### 5.11 HDM 固件基线

- 预检读取 HDM 固件版本，与 `firmware.minHdm`（默认 3.31，HD 虚拟介质所需）比较。
- 低于基线时**不静默跳过**：
  - `onUnsupported=gate`（默认）：该台标记 `FAILED(FIRMWARE_TOO_OLD)`，汇总列出待升级清单，人工在 HDM Web 升级后重跑；
  - `onUnsupported=fallback`：改用回退方案（定制 ISO / 人工），需用户显式选择。
- 自动化固件升级仅作为可选实验项（HDM Web 上传接口或 Redfish `UpdateService`），本期不纳入验收；固件升级可能导致 BMC 重启、配置变化，必须单独确认。

## 6. 代码结构（aoto-dev-ops）

```
aoto-dev-ops/
  Batch-OSDeploy.ps1              # 入口：子命令分发
  VERSION
  scripts/
    Bat-Deploy-Lib.ps1            # 编排、状态机、台账、日志、汇总
    Bat-Precheck.ps1              # 发现筛选 + 预检 + 能力探测
    Bat-Raid.ps1                  # RAID 探测与建卷（品牌适配）
    Bat-Media.ps1                 # SMB 共享 + 虚拟介质挂载/卸载
    Bat-AnswerMedia.ps1           # FAT 原始镜像生成 + ks/autounattend 渲染
    Bat-Install-Monitor.ps1       # 启动、轮询、回调监听、完成判定
    Bat-BmcAccount.ps1            # BMC 账号批量管理
  vendor/
    H3C-Redfish-Lib.ps1           # 打包时从 h3c-bios-config 复制，单一事实来源
  templates/
    kylin-ks.template
    windows-autounattend.template
  config/
    deploy.sample.json
    hosts.sample.csv
  tests/
    run-tests.ps1
    mock/                         # 扩展 HDM Mock：VirtualMedia/Storage/Boot
  docs/
    README.md
    operation-manual.md
    superpowers/specs|plans|notes
  pack.ps1
```

约定：
- 入口只做参数解析与分发，逻辑在 `scripts/*.ps1`，沿用现有项目“入口 + lib”风格。
- `vendor/H3C-Redfish-Lib.ps1` 由 `pack.ps1` 与开发脚本从 `..\h3c-bios-config\scripts\` 同步；缺失时 fail-fast 并提示。
- 不修改 `h3c-bios-config` 的现有脚本与接口。

## 7. 失败处理与可观测性

- 单台失败不阻断整批（可配 `-StopOnError`）；整批结束输出失败清单。
- 台账 `journal.jsonl` 追加写，进程中断可续跑。
- 日志分级：控制台摘要 + 每台独立日志 `logs/<ip>-<phase>.log`。
- 任何“无法自动完成”的场景必须给出：主机 IP、阶段、BMC 原始返回摘要、建议的人工命令。
- 并发默认 8，SMB/Redfish 各自限速，避免把 BMC 打挂。

## 8. 风险与验证点

### 8.1 必须真机验证（P0）

1. H3C HD 槽接受 FAT32 原始镜像并被 Windows Setup 识别为可移动盘。
2. Kylin Anaconda 能自动加载 `OEMDRV` 卷上的 `ks.cfg`（不同固件/版本可能有差异）。
3. `cifs://` URI 对中文/特殊字符口令的转义，以及只读共享的兼容性。
4. H3C 建卷 API 的字段随固件版本差异。
5. 中科可控 VirtualMedia / BootOverride / Storage 的实际支持度。
6. 双虚拟介质同时挂载时，安装程序是否都能看到。

### 8.2 回退方案

| 风险 | 回退 |
|---|---|
| HD 槽不认 FAT 原始镜像 | 把应答文件注入 ISO（Windows 需 ADK/oscdimg 或第三方 ISO 工具；Kylin 用 Linux 侧 xorriso），或验证 H3C `CD` 资源 `MediaIndex=1` 是否能同时挂第二个应答 ISO（需真机确认） |
| Kylin 不自动加载 OEMDRV | 2026-12-27 Xorcore 适配真机已确认该风险发生（`XorcoreBMC` 3.30，安装停在语言选择页），采用补丁 ISO 副本注入 `inst.ks=hd:LABEL=OEMDRV:/ks.cfg`，见 `2026-12-27-xorcore-install-adaptation-design.md` §3.7。原回退：生成定制 ISO 注入 `inst.ks=cdrom:/ks.cfg`；或在 HDM HTML5 控制台一次性设置引导参数（半自动，需人工确认） |
| SMB 不可用 | 控制机装 NFS 服务，或用现有 NAS 提供 CIFS 共享 |
| 中科可控能力不足 | 该品牌先只做发现/预检/账号管理，装系统标记为“需人工确认” |
| Windows 索引名不匹配 | `prepare` 阶段读取 wim 索引并让用户选择，不猜 |
| 控制机无法验证业务网 | 以 BMC 证据判定 `DONE_UNVERIFIED`，汇总标注需现场抽查；用户提供业务网可达后再补验证 |
| HDM 固件低于 3.31 | 预检拦截并列出清单，人工升级后重跑；或显式选择回退方案 |

## 9. 验收标准

1. 一次命令对 ≥5 台 H3C 服务器完成 Kylin 安装，全部达到 `DONE_UNVERIFIED`，现场抽查可用配置的账号登录。
2. 同一流程对 ≥3 台 H3C 服务器完成 Windows Server 2022 安装，结果同上。
3. 有 RAID 卡的机器先建卷再装；无卡机器单盘直装；两者都无需人工介入。
4. 任一台失败可在汇总中定位到阶段与原因，并支持只重试失败项。
5. `hosts.csv` 之外的机器（含有数据需排除的机器）在任何阶段都不被触碰。
6. 批量 BMC 账号操作可重复执行（幂等），不影响现有管理员登录。
7. 全流程日志、台账、汇总可归档；不改动 `h3c-bios-config` 现有行为。

## 10. 分阶段交付

| 阶段 | 内容 | 退出条件 |
|---|---|---|
| P0 | H3C + Kylin 单台真机打通（含 HD 槽、OEMDRV、固件门槛验证） | 1 台自动装完，BMC 证据齐全，现场抽查可登录 |
| P1 | H3C + Kylin 批量（≥5 台）+ RAID 自适应 + 白名单/排除 + 汇总/重试 | 验收标准 1/3/4/5 |
| P2 | H3C + Windows Server 2022（autounattend） | 验收标准 2 |
| P3 | 中科可控能力探测与可支持部分接入 | 探测报告 + 明确支持矩阵 |
| P4 | BMC 账号批量管理、打包与文档 | 验收标准 6/7 |

## 11. 待用户确认的默认值（我的建议）

| 项 | 默认值 |
|---|---|
| 系统用户 | `deploy`；Windows 为本地管理员，Kylin 加入 `wheel` 并允许 sudo |
| BMC 运维账号 | `opsadmin`，角色 Administrator，不删除旧账号 |
| 主机名 | `node-<BMC IP 末两位>`，可在 `hosts.csv` 覆盖 |
| RAID 级别 | 2 盘 RAID1；≥3 盘默认 RAID5，可在 profile 中改 |
| 安装镜像索引 | `Windows Server 2022 SERVERSTANDARD`（带桌面体验需配置） |
| 并发 | 8 |
| 单台超时 | Kylin 60 分钟，Windows 90 分钟 |
| 已装系统的机器 | 不自动判定；`hosts.csv` 未标 `allowReinstall` 的机器执行前单独确认 |
| 结果判定 | 默认 `DONE_UNVERIFIED`，以 BMC 证据为准，现场抽查 |
