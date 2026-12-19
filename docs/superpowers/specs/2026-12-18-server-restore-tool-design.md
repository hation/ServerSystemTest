# Server Restore Tool —— 服务器状态还原工具（产品设计）

日期：2026-12-18
状态：产品设计 / 待评审（暂不开发）
一句话：**压测完、系统已删，用它把任意品牌服务器还原成"装机前那一刻"的状态。**

---

## 目录

- [1. 产品定位](#1-产品定位)
- [2. 核心洞察：还原 ≠ 恢复出厂](#2-核心洞察还原--恢复出厂)
- [3. 三段式还原模型 Reset → Replay → Verify](#3-三段式还原模型-reset--replay--verify)
- [4. 用户流程](#4-用户流程)
- [5. 工程结构（贴合本仓库三件套）](#5-工程结构贴合本仓库三件套)
- [6. 分层与模块](#6-分层与模块)
- [7. 核心对象：Plan（还原计划）](#7-核心对象plan还原计划)
- [8. 数据模型与本地库](#8-数据模型与本地库)
- [9. 品牌适配层与能力矩阵](#9-品牌适配层与能力矩阵)
- [10. 执行引擎](#10-执行引擎)
- [11. 校验引擎](#11-校验引擎)
- [12. GUI 交互设计](#12-gui-交互设计)
- [13. CLI 契约](#13-cli-契约)
- [14. 失败、半成品与失联处理](#14-失败半成品与失联处理)
- [15. 与现有工具的边界](#15-与现有工具的边界)
- [16. 非功能要求](#16-非功能要求)
- [17. 测试策略](#17-测试策略)
- [18. 分阶段路线](#18-分阶段路线)
- [19. 我的判断](#19-我的判断)
- [20. 评审时要定的问题](#20-评审时要定的问题)
- [附录 A：品牌能力与命令（适配层数据源）](#附录-a品牌能力与命令适配层数据源)
- [附录 B：计划文件示例](#附录-b计划文件示例)
- [附录 C：参考资料](#附录-c参考资料)

---

## 1. 产品定位

### 1.1 它解决什么

典型场景：一台服务器做完压测，系统已经删了（分区表清空、起不来）。现在要把它交出去或还回去，要求是**跟压测前一模一样**：

- BIOS 启动模式、Secure Boot、各项开关回到原样
- RAID 拓扑回到原样（有没有 VD、什么级别、哪些盘）
- BMC 的 IP/用户/服务开关回到原样
- 日志、时间这类允许不同的项，明确列出来

现在这件事靠人记、靠人去点，且不同品牌做法完全不同。

### 1.2 它不是

- 不是"一键恢复出厂"按钮：出厂默认 ≠ 你装机前的状态
- 不是清盘工具：清盘是它调用的一个步骤（复用 `server-wipe-pkg`）
- 不是装机工具、不是压测工具、不是监控平台
- 不是"写命令清单给人照着敲"的文档（本设计是产品，命令只是适配层的实现细节）

### 1.3 产品形态

**一个独立桌面工具 + 一个可脚本化的 CLI**，与仓库现有三件套（FRU / BIOS Config / 批量装机）同构：

| 形态 | 用途 |
| --- | --- |
| GUI | 现场工程师用：选机器 → 看计划 → 点执行 → 拿报告 |
| CLI / Core | 批处理、CI、以及被其他工具调用 |

---

## 1.1 已确认决策（2026-12-18，评审通过）

| 项 | 决策 |
| --- | --- |
| 还原目标 | **P0 快照**；无 P0 时才降级到机型出厂模板 |
| RAID 还原范围 | 仅 **有无 VD / 级别 / 成员盘**；不还原条带、缓存、读写策略 |
| BMC 还原方式 | **只做增量 PATCH**；不采用"恢复出厂"，避免失联 |
| GUI 形态 | 复用 `ServerTools.Gui.Wpf`（ConnectionPanel、主题），做成第四套工具 |
| 连接入口 | **首次登录后脱机可用**：首启必须登录并记住主机；之后直接进主窗口，在线动作再按需补登录 |
| 真机 | 有，可用于 M1/M2 验收 |

对前文的修正：

- §3.1 中 `BMC 恢复出厂` 一行**不采用**；BMC 一律走 REPLAY 增量写入，不做 RESET。
- §9.2 能力表中的 `bmcSetDefault` 在本产品 M1~M3 中**不实现**。
- §14.3 失联重连向导仍保留（改 IP 也会短暂失联），但不再有"恢复出厂后失联"这一场景。

---

## 2. 核心洞察：还原 ≠ 恢复出厂

这是整个产品最容易做错的地方，必须先说清。

| | 恢复出厂设置 | 还原到装机前 |
| --- | --- | --- |
| 目标值来源 | 厂商默认值 | **P0 快照**（你装机前采的那份） |
| BIOS | 回到厂商默认 | 默认 + 回灌你改过的项 |
| RAID | 通常删光 | **按 P0 的拓扑重建**（可能本来就没 VD） |
| BMC | 网络/用户全重置（常失联） | 回到 P0 的 IP/用户/服务 |
| 结果 | 机器能开机，但不是你的配置 | 与压测前逐项一致 |

结论：**工具的核心不是"按按钮"，而是"用快照驱动还原"**。

也因此，工具必须具备三件事：

1. 能采到一份**足够完整且可回灌**的 P0 快照；
2. 能把"当前状态 → P0"算成一份**可审查的计划**；
3. 能**证明**还原后的状态等于 P0（否则等于没做）。

没有 P0 快照时，工具退化为"按机型出厂模板还原"，并在报告里明确标 `NO_BASELINE`，**不假装等价**。

---

## 3. 三段式还原模型 Reset → Replay → Verify

每一次还原作业由三段组成，顺序固定：

```
┌──────────┐    ┌──────────┐    ┌──────────┐
│  RESET   │ →  │  REPLAY  │ →  │  VERIFY  │
│ 清到已知 │    │ 回灌 P0  │    │ 与 P0 比 │
│ 的干净态 │    │ 差异项   │    │ 出结论   │
└──────────┘    └──────────┘    └──────────┘
```

### 3.1 RESET（清到已知干净态）

目的：把不可控的历史状态变成一个**确定的起点**。

| 域 | RESET 动作 | 是否可跳过 |
| --- | --- | --- |
| OS/磁盘 | 清分区表与签名（`server-wipe-pkg`） | 若已清可跳过（幂等） |
| RAID | 删光 VD + Clear Configuration + 清 Foreign + PD 置 Unconfigured Good | 若 P0 本来就是无 VD，这一步就是终态 |
| BIOS | 恢复默认/出厂 | 可跳过（直接逐项 PATCH 到 P0） |
| BMC | 恢复出厂 | **谨慎**：会重置网络，可能失联 |

设计决策：**RESET 只做"P0 无法通过增量 PATCH 达成"的部分**。

- 例：RAID 拓扑如果要变（P0 有 RAID5，现在被清成裸盘），必须 RESET 后按 P0 重建；增量改不了。
- 例：BIOS 大部分项可以直接 PATCH 到 P0，不需要先恢复默认；但**存在"无法通过属性回写达成"的项**（隐藏项、密码相关、启动模式切换需要重启且可能清空其他项），这部分才需要 RESET。
- 例：BMC 用户/网络都可以 PATCH，**通常不需要**恢复出厂；只有在 P0 就是初次状态、且历史改动不可枚举时才 RESET。

这条决策直接决定"安全度"：**能增量就不重置**，因为重置是唯一可能把机器弄失联的动作。

### 3.2 REPLAY（按 P0 回灌）

把 P0 与"RESET 后状态"的差异逐项写回，顺序有依赖：

```
1. BMC 网络（先保证可达，否则后面全断）
2. BMC 用户 / 服务开关 / NTP
3. BIOS 属性（写 pending，标记需重启）
4. RAID 拓扑（建 VD、设热备、PD 状态）
5. 启动项 / 启动顺序
6. 重启使 BIOS 生效
7. 复读校验
```

规则：

- 只写差异项（diff），不整表覆盖。
- 每写完一项**立即回读**，失败即记该步失败，不假设成功。
- 有依赖的项（如"先建 VD 再设启动盘"）由计划排序保证，不靠执行时猜。

### 3.3 VERIFY（与 P0 比对）

用规则引擎输出四档结论：`PASS / PASS_WITH_NOTES / FAIL / UNVERIFIED`（详见 §11）。

**没有 VERIFY 的还原不算完成**，这是产品的一条硬约束。

---

## 4. 用户流程

### 4.1 装机前（一次性）

```
接入机器 → [Capture P0] → 生成基线 → 入库
```

- GUI：点"采集基线"
- CLI：`serverrestore capture --host <ip> --out <baseline.json>`

要求：**这一步必须在装机前做**。没做的话后面只能走"出厂模板"降级模式。

### 4.2 压测后（每次）

```
选择机器(SN) → 探测能力 → 生成计划 → 预览差异 → 确认 → 执行 → 报告
```

- GUI：一个向导，4 屏
- CLI：`serverrestore restore --sn <SN> [--plan-only] [--yes]`

### 4.3 现场最短路径

```
1. 机器已删系统（或工具自动调用清盘）
2. 接管理网 / 直连
3. 打开工具 → 选中这台机器 → 点"还原"
4. 看计划（几项要改、哪些要走人工）→ 确认
5. 等进度条走完 → 拿报告
```

---

## 5. 工程结构（贴合本仓库三件套）

按 `AGENTS.md` 的既有约定新增第四套工具：

| 模块 | 路径 | 框架 |
| --- | --- | --- |
| Core（跨平台逻辑） | `server-restore/src/ServerRestore.Core/ServerRestore.Core.csproj` | net8.0 |
| GUI（WPF） | `server-restore/src/ServerRestoreGui/ServerRestoreGui.csproj` | net8.0-windows |
| CLI | `server-restore/src/ServerRestore.Cli/ServerRestore.Cli.csproj` | net8.0 |
| 测试 | `server-restore/tests/ServerRestore.Tests/ServerRestore.Tests.csproj` | xUnit |
| 打包 | `server-restore/pack-gui.ps1` | → `server-restore/dist/server-restore-gui.zip` |
| 版本 | `server-restore/VERSION` | 独立于 `h3c-bios-config` |

运行目录：`C:\server-restore`（进程名 `Server-Restore`）。

### 5.1 与现有共享层的关系

**复用**：

- `shared/gui/ServerTools.Gui.Core`：凭据存储（`SecretProtector` + `FileCredentialStore`）、HTTP/Redfish 基础、日志
- `shared/gui/ServerTools.Gui.Wpf`：主题、窗口布局、公共控件
- `shared/powershell/brands/*.brand.json`：**作为数据文件被 C# 读取**（声明式，跨语言可读），不重写一套品牌描述
- `shared/powershell/H3C-Bios-Snapshot.ps1` 的 BIOS 属性快照结构：作为 `bios.attributes` 的格式约定

**不依赖**：

- 不 dot-source PowerShell 脚本（避免带上 PS 运行时依赖）；需要时以"调用外部脚本"的方式由 CLI 桥接（用于调用 `server-wipe-pkg`）。

### 5.2 为什么 Core 用 C# 而不是继续 PowerShell

| 因素 | 说明 |
| --- | --- |
| 与三件套一致 | 现有 GUI 都是 C# + Core 分层，测试用 xUnit |
| 状态机与计划引擎 | 强类型、可单测，比 PS 稳 |
| 打包 | 可产出单文件 exe，现场不装运行时 |
| 品牌描述 | brand json 是数据，C# 直接读，不冲突 |

---

## 6. 分层与模块

```
┌───────────────────────────────────────────────┐
│ Presentation   GUI 向导 / CLI 命令             │
├───────────────────────────────────────────────┤
│ Orchestration  Run 状态机 / Step 调度 / 续跑    │
├───────────────────────────────────────────────┤
│ Planning       diff → Plan（有序 Step 列表）    │
├───────────────────────────────────────────────┤
│ Domain         Snapshot / Baseline / Capability │
├───────────────────────────────────────────────┤
│ Adapter        BrandAdapter（读 brand json）    │
├───────────────────────────────────────────────┤
│ Transport      Redfish / IPMI / SSH / InBand    │
└───────────────────────────────────────────────┘
```

各层职责与禁止事项：

| 层 | 职责 | 禁止 |
| --- | --- | --- |
| Transport | 连得上、发得出、收得到；超时与重试 | 不认识业务语义，不拼业务 URI |
| Adapter | 把品牌差异翻译成统一能力调用 | 不写业务流程 |
| Domain | 快照模型、能力矩阵、差异计算 | 不做 IO |
| Planning | 生成 Plan，含前置条件与回读方式 | 不执行 |
| Orchestration | 按 Plan 执行、记录、断点 | 不自己发明步骤 |
| Presentation | 展示与确认 | 不直连设备 |

### 6.1 关键接口（决定后续可测性）

```csharp
public interface ITransport {
    Task<Result<T>> ReadAsync<T>(ResourceRef r, CancellationToken ct);
    Task<Result> WriteAsync(ResourceRef r, object payload, CancellationToken ct);
    Task<Result> InvokeAsync(ActionRef a, object payload, CancellationToken ct);
}

public interface IBrandAdapter {
    string Brand { get; }
    CapabilitySet Capabilities { get; }
    Task<Snapshot> CaptureAsync(IDeviceSession s, CaptureScope scope, CancellationToken ct);
    IReadOnlyList<PlanStep> BuildResetSteps(TargetState target);
    IReadOnlyList<PlanStep> BuildReplaySteps(Diff diff);
}

public interface IPlanner {
    Plan Create(Snapshot current, Snapshot target, CapabilitySet caps);
}
```

`Result<T>` 三态：`Ok` / `Unavailable`（能力不支持）/ `Error`（执行失败）。**能力不支持不能当成失败**，否则计划会全红。

---

## 7. 核心对象：Plan（还原计划）

Plan 是本产品的心脏：**先出计划、人工可审、可存可重放**。

### 7.1 结构

```jsonc
{
  "plan_version": 1,
  "run_id": "uuid",
  "machine": { "sn": "210235A1XXXX", "brand": "H3C", "model": "R4970 G7" },
  "mode": "restore-to-baseline",          // 或 factory-template
  "baseline_ref": "baselines/R4970G7/BIOS5.30/baseline.json",
  "created_at": "2026-12-18T10:00:00+08:00",
  "risk": "medium",
  "steps": [
    {
      "id": "S010",
      "phase": "reset",
      "domain": "raid",
      "action": "raid.clear_config",
      "target": { "controller": 0 },
      "route": "inband-storcli",
      "preconditions": ["inband.available", "raid.controller[0].exists"],
      "readback": "raid.vds == 0 && raid.pds.all == UnconfiguredGood",
      "on_fail": "stop",
      "requires_reboot": false,
      "risk": "high",
      "notes": "会删除该卡全部逻辑盘"
    },
    {
      "id": "S020",
      "phase": "reset",
      "domain": "os",
      "action": "os.wipe",
      "target": { "disks": "internal" },
      "route": "inband-script",
      "preconditions": ["inband.available"],
      "readback": "os.partitions == 0 && os.blkid empty",
      "on_fail": "stop",
      "risk": "high"
    },
    {
      "id": "S030",
      "phase": "replay",
      "domain": "raid",
      "action": "raid.create_vd",
      "target": { "controller": 0, "level": "RAID10", "drives": [0,1,2,3], "name": "SYS" },
      "route": "inband-storcli",
      "readback": "raid.vds[0].level == RAID10 && members match",
      "on_fail": "stop"
    },
    {
      "id": "S040",
      "phase": "replay",
      "domain": "bios",
      "action": "bios.apply_diff",
      "target": { "attributes": { "SecureBoot": "Disabled" } },
      "route": "redfish-settings",
      "readback": "bios.attributes match after reboot",
      "requires_reboot": true,
      "risk": "medium"
    },
    {
      "id": "S050",
      "phase": "replay",
      "domain": "bmc",
      "action": "bmc.apply_diff",
      "target": { "network": { "ip": "192.168.1.2", "dhcp": false } },
      "route": "redfish",
      "readback": "bmc.network match && reachable",
      "risk": "high",
      "notes": "改 IP 后会短暂失联"
    }
  ]
}
```

### 7.2 Plan 的四个约束

1. **每步必须有 `readback`**。没有回读方式的动作不允许进 Plan。
2. **每步必须有 `route`**，且 route 来自能力探测结果，不是猜的。
3. **顺序由依赖决定**，不按域硬拼：`bmc.network` 必须在所有网络相关动作之前；`bios` 生效需要重启，重启步骤自动插入。
4. **Plan 可编辑**：高级用户可以删步、改目标；工具对删掉的高风险步在报告里标 `SKIPPED_BY_USER`。

### 7.3 计划的三种来源

| 来源 | 触发 | 说明 |
| --- | --- | --- |
| baseline-diff | 有 P0 快照 | 主路径：当前态 → P0 |
| factory-template | 无 P0 | 降级：当前态 → 机型出厂模板（模板由 M0 采集） |
| repair | 上次 Run 未完成 | 只补未完成步 |

---

## 8. 数据模型与本地库

### 8.1 存储选型

建议**本地文件 + SQLite 索引**，不引入服务端：

| 数据 | 形态 | 位置 |
| --- | --- | --- |
| 快照 | JSON 文件 | `%ProgramData%\ServerRestore\machines\<SN>\snapshots\` |
| 基线 | JSON 文件 | `...\machines\<SN>\baseline.json` |
| 出厂模板 | JSON（按 机型+固件） | `...\templates\` |
| 作业记录 | SQLite | `...\index.db` |
| 计划 | JSON 文件 | `...\runs\<run_id>\plan.json` |
| 证据（原始输出） | JSON/文本 | `...\runs\<run_id>\evidence\` |
| 凭据 | DPAPI 加密 | 复用 `FileCredentialStore` |

### 8.2 实体

```
Machine(SN, brand, model, last_seen, baseline_state)
Snapshot(id, SN, stage P0|PRE|POST, ts, path, unknowns[])
Baseline(SN, source snapshot, template_ref, firmware fingerprint)
Run(id, SN, mode, started, finished, result, plan_path, report_path)
Step(run_id, step_id, phase, action, status, started, finished, evidence_path)
```

### 8.3 快照内容（域划分）

| 域 | 关键字段 | 用途 |
| --- | --- | --- |
| identity | vendor/model/sn/cpu/mem/nic | R1 判据 |
| firmware | bios/bmc/raid | 基线匹配 |
| bios | boot_mode、secure_boot、attributes{} | REPLAY 主体 |
| boot | order、entries | 启动项还原 |
| raid | controllers[]{vds[],pds[],foreign[],bbu} | RESET + REPLAY |
| bmc | users[]、network、services、ntp | REPLAY |
| os | disks[]{table,partitions,filesystems} | 清盘校验 |
| meta | unknowns[]、warnings[]、raw refs | 判定与取证 |

三条硬规则（沿用）：

1. 采集失败写 `unknowns`，不写空值。
2. 保留原始输出，报告可展开。
3. 快照只读，重采写新文件。

---

## 9. 品牌适配层与能力矩阵

### 9.1 品牌描述沿用现有文件

`shared/powershell/brands/*.brand.json` 作为**唯一品牌真值**，C# 读取。建议增补字段：

```jsonc
{
  "capabilities": {
    "biosSetDefault": "action|oem|cli|unsupported",
    "biosWrite": "settings|direct|unsupported",
    "raidDeleteVd": "redfish|cli|unsupported",
    "raidClearConfig": "ipmi-oem|redfish-oem|cli|unsupported",
    "raidCreateVd": "redfish|cli|unsupported",
    "raidPdStateSet": "ipmi-oem|cli|unsupported",
    "bmcSetDefault": "redfish|cli|unsupported",
    "bmcNetworkWrite": "patch|unsupported",
    "requiresRebootForBios": true
  },
  "oemActions": {
    "biosReset":    { "method": "POST", "path": "", "body": {}, "verifiedOn": "" },
    "storageReset": { "method": "POST", "path": "", "body": {}, "verifiedOn": "" }
  },
  "ipmiRaw": {
    "raidClearConfig": { "bytes": "0x36 0x24 ... {ctrl}", "verifiedOn": "HDM2/HDM3" },
    "raidDeleteVd":    { "bytes": "0x36 0x24 ... {ctrl} {ld}", "verifiedOn": "HDM2" }
  },
  "inband": {
    "raidTool": "storcli|perccli|ssacli|arcconf|none",
    "toolPaths": ["/opt/MegaRAID/storcli/storcli64"]
  }
}
```

`verifiedOn` 为空 → 视为 `unsupported`，计划里降级为人工步。

### 9.2 能力三态

| 态 | 含义 | 计划里的表现 |
| --- | --- | --- |
| native | 有可执行通道且已实测 | 自动执行 |
| degraded | 有通道但覆盖不全（如只能删 VD、不能清配置） | 执行 + 报告标"部分完成" |
| manual | 无通道或未实测 | 生成人工步骤，GUI 暂停等确认 |

**manual 是合法结果**，不是失败。这条决定了工具能否在国产小品牌上 "优雅退化" 而不是 "直接报错"。

### 9.3 路由优先级

```
redfish(国标路径) → brand oem action → vendor cli → ipmi-oem → inband(卡级) → manual
```

三个"不假设"（来自实测教训）：

1. 不假设 URI：`Storage` vs `Storages`、`Systems/1` vs `System.Embedded.1`。
2. 不假设动作名：`Bios.ResetBios` 要 GET `Bios.Actions` 确认。
3. 不假设 raw 字节：OEM raw 只在 brand json，带 `verifiedOn`。

---

## 10. 执行引擎

### 10.1 执行循环

```
for step in plan.steps:
    if step.preconditions not satisfied: mark BLOCKED, 按 on_fail 处理
    if step.risk == high and not confirmed: 暂停等确认（GUI）/ 需 --yes（CLI）
    evidence = execute(step)
    ok = readback(step)
    record(step, ok, evidence)
    if not ok:
        if step.on_fail == stop: break
        if step.on_fail == continue: continue
        if step.on_fail == retry(n): backoff 重试
```

### 10.2 幂等

每个 step 有幂等键（`action + target` 的规范哈希）。重跑时：

- 已 `done` 且 `readback` 仍成立 → 跳过
- 已 `done` 但 `readback` 不成立 → 重做
- `failed` → 重做

### 10.3 重启处理

涉及 `requires_reboot` 的步骤：

1. 写入 journal：`pending_stage`、`resume_token`
2. 触发重启（`ComputerSystem.Reset` / `ForceRestart`）
3. 轮询可达性（BMC 可达 → 主机 POST 完成 → 属性可读）
4. 超时（默认 15 分钟）→ `UNVERIFIED`

### 10.4 超时与重试默认值

| 动作 | 超时 | 重试 |
| --- | --- | --- |
| Redfish 读 | 30s | 2 |
| Redfish 写 | 60s | 1 |
| 清 RAID | 300s | 0（不重试，先查状态） |
| BIOS 生效等待 | 900s | 0 |
| 清盘脚本 | 1800s | 0 |
| BMC 恢复出厂后的重连 | 300s | 轮询 |

---

## 11. 校验引擎

### 11.1 规则四类

| 类 | 含义 | 例 |
| --- | --- | --- |
| R1 不应变 | 身份类 | 机型、SN、CPU、内存容量、网卡数 |
| R2 必须归零 | 清空类 | VD=0、分区=0、blkid 空、无系统启动项 |
| R3 必须等于基线 | 还原类 | BIOS 项、RAID 拓扑、BMC 用户/网络 |
| R4 允许差异 | 自然变化 | 时间、SEL 条数、BMC IP（若 P0 是 DHCP）、通电时长 |

### 11.2 与"两段式"的配合

因为本工具的目标是 **P0**，所以 R3 的比较对象是 P0 而不是"厂商默认"。为此需要保留两类基线：

| 基线 | 用途 |
| --- | --- |
| 机器基线（P0） | 主判据：还原是否到位 |
| 机型出厂模板 | 无 P0 时的降级目标；以及判断"哪些项其实没被改过" |

### 11.3 结论四档

- **PASS**：R1/R2/R3 全中，无关键 unknown
- **PASS_WITH_NOTES**：R2 全中；R3 差异可归因（版本无此项、模板与出厂冲突已解释）
- **FAIL**：任一 R2 不中 / R1 变 / R3 不可归因
- **UNVERIFIED**：采不到（BMC 失联、通道全断）

**禁止用 PASS 兜底 UNVERIFIED**，这是产品可信度的底线。

---

## 12. GUI 交互设计

### 12.1 页面流

**入口：首次登录后脱机可用**（2026-12-18 决策）

```
首次启动
  └─ 登录页（ConnectionPanel：主机 / 账号 / 口令）
        └─ 成功后记住主机 + 凭据 → 进入主窗口

再次启动
  └─ 检测到已记住的主机且凭据可用 → 直接进主窗口（无需联网）
        └─ 顶部显示当前主机；[切换/连接] 可重新登录

主窗口（机器列表，脱机可用）
   │ 双击/选中
   ▼
[① 探测]  需要活动会话；未连接则先弹登录
[② 计划]  离线可看（基于本地快照生成）
[③ 执行]  需要活动会话
[④ 报告]  离线可看/导出
```

规则：

- **门禁只在首次**：没有记住的主机时必须登录一次；之后打开即用。
- 主窗口的机器列表、历史报告、离线校验**不依赖活动会话**。
- 在线动作（采集 / 探测 / 在线校验 / M2 还原）在无活动会话时，弹 `ConnectionPanel` 对话框补登录。
- 凭据按主机记忆（复用 `FileCredentialStore`），不落明文。

### 12.2 机器列表字段

| 列 | 说明 |
| --- | --- |
| SN | 主键 |
| 机型 | brand + model |
| 最近采集 | P0 时间 |
| 基线 | 有/无/不匹配（固件指纹变了） |
| 最近还原 | 时间 + 结论 |
| 可达性 | 在线 / 离线 / 未知 |

### 12.3 计划预览（最关键的一屏）

分组展示，每组可折叠：

```
BIOS     3 项将修改   ▸
  boot_mode    Legacy → UEFI        [中风险]
  secure_boot  Enabled → Disabled   [中风险]
  ...

RAID     2 步
  清除控制器 0 全部逻辑盘            [高风险]
  重建 RAID10 (盘 0-3)               [高风险]

BMC      1 项
  网络 192.168.1.9 → 192.168.1.2    [高风险·会短暂失联]

人工     1 步
  请在 BIOS 中关闭 XXX（该机型无接口）
```

风险色：高=红、中=黄、低=灰。高风险步默认不勾选？——**不**，默认勾选但必须二次确认，避免漏做。

### 12.4 二次确认

- 清 RAID / 恢复 BMC 出厂 / 清盘：弹窗列出**具体目标**（卡号、盘符、IP），要求输入 SN 后 4 位确认。
- 与仓库现有习惯一致（FRU 的"取消 / 确认××"两键布局）。

### 12.5 人工步骤的呈现

```
⏸ 等待人工操作
请在目标机 BIOS 中将 "Power Performance Tuning" 设为 Performance
（该机型通过 Redfish 不可写）
[已完成，继续]  [跳过，记入报告]
```

---

## 13. CLI 契约

供批处理与 CI 使用，命令与 GUI 一一对应：

```bash
serverrestore probe   --host <ip> [-u user] [--password-file f]
serverrestore capture --host <ip> [--stage P0] [--out dir]
serverrestore plan    --sn <SN> [--target baseline|factory] [--out plan.json]
serverrestore run     --plan plan.json [--yes] [--resume]
serverrestore verify  --sn <SN> [--baseline file] [--out report.md]
serverrestore report  --run <id> --format html|md|pdf
```

退出码：

| 码 | 含义 |
| --- | --- |
| 0 | 成功 / 校验一致 |
| 1 | 参数或连接错误 |
| 2 | 校验发现差异（FAIL） |
| 3 | 被安全护栏拦截 |
| 4 | 执行完成但存在 UNVERIFIED / 人工步未完成 |
| 5 | 执行中断（可 `--resume`） |

---

## 14. 失败、半成品与失联处理

这是产品在现场能不能用的关键，单独成章。

### 14.1 三类失败

| 类型 | 例 | 处理 |
| --- | --- | --- |
| 能力缺失 | 该品牌无 clear_config | 降级 manual，不算失败 |
| 执行失败 | wipefs 失败、PATCH 被拒 | 按 `on_fail`，默认 stop |
| 通道丢失 | 改 IP 后连不上、BMC 恢复出厂后失联 | 进入 `UNREACHABLE` 子状态，走重连向导 |

### 14.2 半成品状态

每个 Run 结束时必须回答："现在这台机器处于什么状态？"

输出 `Residual State`：

```jsonc
{
  "result": "PARTIAL",
  "completed": ["raid.clear_config", "os.wipe", "raid.create_vd"],
  "not_completed": ["bios.apply_diff", "bmc.apply_diff"],
  "machine_state": "无系统、RAID 已按 P0 重建、BIOS 未还原",
  "next_action": "重新执行 run --resume，或人工完成剩余 2 步",
  "risk_note": "RAID 已重建但无系统，符合压测前状态；BIOS 差异仍在"
}
```

这条要求来自真实事故：**清到一半卡死又抓不到日志**。工具必须能自己说清"我现在到哪了"。

### 14.3 失联重连向导

```
检测到失联（最后动作：bmc.set_default）
→ 尝试默认地址扫描（192.168.1.2 / DHCP 租约 / ARP 邻居）
→ 仍失败：提示三种恢复路径
   1) 前面板 KVM 查看 BMC IP
   2) BIOS 内 BMC 配置页查看
   3) 直连管理口 + 默认地址
→ 用户填入新地址 → 恢复会话 → 续跑
```

### 14.4 护栏

| 护栏 | 规则 |
| --- | --- |
| 单实例锁 | 同一 SN 同时只允许一个 Run |
| 清 RAID 前置 | 必须打印控制器数与每个 VD 的卷标/容量，确认后执行 |
| 多卡 | 默认只处理探测到的第一块卡，多卡需显式 `--controller all` |
| 清盘前置 | 必须确认无挂载、非系统盘（若系统还在） |
| 禁止项 | 不允许对 SAN/iSCSI/远端盘操作 |
| 凭据 | 不落明文；报告不含口令 |

---

## 15. 与现有工具的边界

| 工具 | 职责 | 与本工具关系 |
| --- | --- | --- |
| `server-wipe-pkg` | 清分区表/签名，让系统起不来 | 本工具的一个 step（`os.wipe`），带 `--snapshot-out` |
| `offline-stress-pkg` | 压测 | 上游：压测完触发还原；报告目录可作为 P 阶段的输入 |
| `h3c-bios-config` | 配 BIOS/批量装机 | 下游：还原到 P0 后可重新装机 |
| FRU 工具 | 改 FRU 字段 | 无关（但共用凭据与连接组件） |
| `shared/powershell/brands` | 品牌描述 | 本工具读取，不修改语义（只增字段） |

**不做的事**：不把清盘逻辑抄进本工具；不把品牌描述再写一份。

---

## 16. 非功能要求

| 项 | 要求 |
| --- | --- |
| 离线 | 无外网可用；带内工具（storcli 等）随包 |
| 性能 | 单机还原 ≤ 15 分钟（不含 RAID 初始化） |
| 可观测 | 每步写证据；日志可导出 |
| 可恢复 | 中断后 `--resume`，不重复破坏 |
| 安全 | 凭据 DPAPI；高危动作二次确认 |
| 可移植 | Core 为 net8.0，可跑 Linux（现场跳板机） |
| 兼容 | 支持 ARM64 / x86_64 服务器；Windows / Linux 客户端 |
| 可测 | 所有 Adapter 走接口，Mock 可注入 |

---

## 17. 测试策略

### 17.1 单元

- 规则引擎：给定快照对，断言四档结论。
- 计划器：给定 diff + 能力集，断言步序、依赖、`manual` 降级。
- 幂等键：同参数同键。

### 17.2 Mock 设备

扩展现有 `Mock-Redfish-Server.ps1`（或 C# 版）：

- `Storage|Storages` 双形态
- `Volumes` GET/POST/DELETE
- `Bios.Actions` 有/无 `ResetBios`
- 故障注入：某域 500 → 产生 `unknowns`
- 失联模拟：改网络后拒绝连接

### 17.3 录制回放

真机采一次响应存为 fixture，CI 回放。这样"品牌行为"可以在无真机时回归。

### 17.4 真机验收清单

| 用例 | 期望 |
| --- | --- |
| P0 采集两次 | 差异为空（采集稳定） |
| 改 3 项 BIOS → 还原 | 3 项回 P0 |
| 建 VD → 还原到"无 VD" | VD=0，PD Unconfigured Good |
| 建 VD → 还原到"有 VD" | 拓扑与 P0 一致 |
| 改 BMC IP → 还原 | 回到 P0 IP 且可达 |
| 中途拔网线 | 可 resume，不重复破坏 |
| 人工步跳过 | 报告标 SKIPPED_BY_USER |

### 17.5 不可自动化

- BIOS 生效需等 POST
- BMC 恢复出厂后失联重连
- RAID 初始化耗时

---

## 18. 分阶段路线

### M1 「能证明」（只读，先做）

- `probe` + `capture` + `verify`
- 基线库、规则引擎、报告
- 目标：**任何一台机器，采两次快照、比对、出报告**

价值：先把"我们怎么知道它回到原样"这件事做扎实。没有这一步，后面全自动都是空中楼阁。

### M2 「能还原」（写，单机）

- RESET：`raid.clear_config`、`os.wipe`（调 `server-wipe-pkg`）
- REPLAY：`bios.apply_diff`、`raid.create_vd`、`bmc.apply_diff`
- Plan 预览 + 二次确认 + 断点续跑
- 目标：H3C 全链路跑通

### M3 「能跨品牌」

- Dell / HPE 适配（Redfish 为主）
- 华为（Redfish 同构 + PowerShell 模块参考）
- 浪潮 / 曙光：能力探测 + manual 降级
- 通用卡级 `storcli` 路由

### M4 「能批量」

- 状态机编排、并发、失败隔离、汇总报告
- 与 `aoto-dev-ops` 的批量装机衔接

---

## 19. 我的判断

1. **目标状态是 P0 快照，不是"出厂默认"**。出厂默认只是没有 P0 时的降级目标。
2. **能增量就不重置**：BMC 尽量 PATCH，不轻易恢复出厂，因为那是唯一会把机器弄失联的动作。
3. **Plan 必须是独立产物**，可导出、可 review、可重放；不把计划藏在代码里。
4. **manual 是合法结果**，不是失败；否则国产小品牌无法优雅退化。
5. **`UNVERIFIED` 独立成档**，不允许用 PASS 兜底。
6. **Core 用 C#**，与三件套一致；brand json 作为跨语言数据文件被读取，不重写。
7. **清盘继续由 `server-wipe-pkg` 负责**，本工具只调用，不复制。
8. **M1 只读先做**，因为"证明"比"执行"更难也更重要。
9. 报告要能外发（脱敏），否则验收环节会卡住。
10. **Residual State 是必备输出**：任何中断都必须能说清"现在到哪了"。

---

## 20. 评审时要定的问题

1. 目标默认是 P0 还是"出厂默认"？我现在按 P0，出厂模板作降级——对吗？
2. RAID 还原的范围：只还原"有没有 VD + 级别 + 成员盘"，还是要还原条带/读写策略/缓存策略等全部参数？
3. BMC 是否允许"恢复出厂"这条路？还是只做增量 PATCH（更安全但可能漏项）？
4. 首批品牌：H3C 全链路 + Dell/HPE 只读，还是三家都要写通？
5. 是否有可反复折腾的真机（可多次重启、可接受 BMC 失联）？
6. GUI 是否复用现有三件套的窗口框架（`ServerTools.Gui.Wpf`），做成第四套？
7. 快照/基线存本地还是放共享目录（多台现场机协同）？
8. 报告要不要支持 PDF（需要引入渲染依赖），还是 HTML 即可？

---

## 附录 A：品牌能力与命令（适配层数据源）

> 「核」= 已联网核实命令存在；「待」= 需按机型/固件实测。

### H3C（主实现目标）

| 能力 | 路由 | 入口 | 状态 |
| --- | --- | --- | --- |
| biosSetDefault | hrest | `hREST ... setbiosdefault -T factory` | 核 |
| biosWrite | redfish-settings | `PATCH .../Bios/Settings` | 核 |
| raidDeleteVd | redfish / hrest | `DELETE .../Storages/{id}/LogicalDrives/{ld}`；`hREST ... delldisk -CI -LI` | 核 |
| raidClearConfig | ipmi-oem | `raw 0x36 0x24 0xa2 0x63 0x00 0x23 0x00 0x00 0x01 0x00 0x00` | 核 |
| raidPdStateSet | ipmi-oem | 同族 raw，末字节 `0x00/0x01/0x40` | 核 |
| bmcSetDefault | hrest | `hREST ... setbmcdefault -T factory` | 命令核，行为待实测 |
| 一路通 | iFIST | 安全数据清除 | 核（仅 H3C） |

### Dell

| 能力 | 路由 | 入口 | 状态 |
| --- | --- | --- | --- |
| biosSetDefault | racadm | `racadm systemerase bios` | 核 |
| raidDeleteVd | redfish | `DELETE .../Systems/System.Embedded.1/Storage/{ctrl}/Volumes/{vd}` | 核 |
| bmcSetDefault | racadm | `racadm systemerase idrac` | 核 |
| 带内 | perccli | `perccli /c0/vall del force` | 核（同族语法） |

### HPE

| 能力 | 路由 | 入口 | 状态 |
| --- | --- | --- | --- |
| biosSetDefault | ilorest / oem | `ilorest biosdefaults`；`PATCH BIOS {RestoreManufacturingDefaults:"yes"}` | 核 |
| raidDeleteVd | ilorest | `ilorest deletevolume --controller=N --all` | 核 |
| raidClearConfig | ilorest | 控制器恢复出厂 `--reset_type resetall`（仅 iLO6） | 核 |
| bmcSetDefault | ilorest | `ilorest factorydefaults` | 核 |
| 带内 | ssacli | `ssacli ctrl slot=0 ld all delete` | 待（语法按文档核对） |

### Lenovo

| 能力 | 路由 | 入口 | 状态 |
| --- | --- | --- | --- |
| biosSetDefault | onecli / redfish | `OneCli config loaddefault`（UEFI） | 核 |
| raidDeleteVd | xcc-cli / redfish | `storage -list volumes`；`Volumes` DELETE | 部分核（删卷子命令待核） |
| bmcSetDefault | onecli | `OneCli config loaddefault all` | 核 |
| 基线 | onecli | `OneCli config showdefault`（可做模板来源） | 核 |

### 华为

| 能力 | 路由 | 入口 | 状态 |
| --- | --- | --- | --- |
| biosSetDefault | ssh-inband | `ipmcset -d clearcmos` | 核 |
| raidDeleteVd | redfish | `DELETE .../Systems/{sys}/Storages/{st}/Volumes/{vd}` | 核 |
| bmcSetDefault | powershell | `Restore-iBMCFactorySetting` | 核 |
| 采集 | powershell | `Get-iBMCRAIDControllers` / `Get-iBMCVolume` | 核 |

### 浪潮 / 曙光

| 品牌 | 状态 | 说明 |
| --- | --- | --- |
| 浪潮 ISBMC | 工具核、字段待 | 支持 IPMI2.0 + Redfish1.8；存储管理有逻辑盘页面；Redfish 字段需下载手册正文确认 |
| 曙光/擎天 | 手册有、未实测 | BMC 有 RAID Management（常见 9560 卡）；无公开字段表 |

### 通用

| 能力 | 入口 |
| --- | --- |
| 卡级清配置 | `storcli /c0/vall del force`、`delete config force`、`set factory defaults`、`delete NVRAM` |
| 国标路径 | `/redfish/v1/Systems/{sys}/Storages/{st}/Volumes`（T/CESA 1220-2022） |

---

## 附录 B：计划文件示例

见 §7.1。补充一个"降级 + 人工"的最小示例：

```jsonc
{
  "plan_version": 1,
  "mode": "factory-template",
  "machine": { "sn": "UNKNOWN", "brand": "Inspur", "model": "" },
  "risk": "high",
  "steps": [
    { "id": "S010", "phase": "reset", "domain": "raid",
      "action": "raid.clear_config", "route": "manual",
      "precondition_note": "未探测到可用的 Redfish 存储接口",
      "manual": "在 BMC「存储管理 → 逻辑盘」中删除全部逻辑盘并清除配置",
      "readback": "人工确认后由 probe 复采 raid 域" },
    { "id": "S020", "phase": "reset", "domain": "os",
      "action": "os.wipe", "route": "inband-script",
      "preconditions": ["inband.available"] },
    { "id": "S030", "phase": "replay", "domain": "bios",
      "action": "bios.apply_diff", "route": "manual",
      "manual": "BIOS 中恢复默认后按清单回设 3 项" }
  ]
}
```

---

## 附录 C：参考资料

**H3C**

- [hREST 使用指导书（setbiosdefault / delldisk / setbmcdefault）](https://m.natachou.com/cn/Service/Document_Software/Document_Center/Home/Public/00-Public/Developer_Guides/API_Reference/H3C_hREST-8187/?CHID=1106875)
- [HDM2 IPMI（清除存储卡配置 / 删除逻辑盘）](https://wwwsg.h3c.com/cn/Service/Document_Software/Document_Center/Home/Public/00-Public/Developer_Guides/API_Reference/H3C_HDM2_IPMI_CR-13920/?CHID=999699)
- [HDM3 IPMI（G7）](https://www.h3c.com/cn/Service/Document_Software/Document_Center/Home/Public/00-Public/Developer_Guides/API_Reference/H3C_HDM3_IPMI_CR-22862/)
- [HDM 清除RAID配置（Web 路径）](https://www.h3c.com/cn/d_202412/2325191_30005_0.htm)
- [HDM Redfish API（删除逻辑盘）](https://www.h3c.com/en/Support/Resource_Center/EN/Home/Public/00-Public/Technical_Documents/Developer_Documents/API_References/H3C_HDM_Re-13774/)
- [iFIST 安全数据清除](https://www.h3c.com/en/d_202505/2458945_294551_0.htm)

**Dell**

- [iDRAC9 racadm systemerase](https://www.dell.com/support/kbdoc/en-tc/000460243/power-edge)
- [Redfish 存储管理（VD DELETE）](https://dl.dell.com/manuals/all-products/esuprt_software/esuprt_it_ops_datcentr_mgmt/dell-management-solution-resources_white-papers10_en-us.pdf)

**HPE**

- [iLOrest 存储命令](https://servermanagementportal.ext.hpe.com/docs/redfishclients/ilorest-userguide/smartarraycommands/)
- [iLOrest factorydefaults](https://servermanagementportal.ext.hpe.com/docs/redfishclients/ilorest-userguide/ilocommands)
- [BIOS RestoreManufacturingDefaults](https://servermanagementportal.ext.hpe.com/docs/redfishservices/ilos/supplementdocuments/biosdoc/)
- [iLOrest biosdefaults](https://hewlettpackard.github.io/python-redfish-utility/)

**Lenovo**

- [XCC3 storage 命令](https://pubs.lenovo.com/xcc3/zh-CN/nn1iv_r_storagecommand)
- [OneCLI loaddefault](https://pubs.lenovo.com/lxce-onecli/multiconfig_loaddefault_command)
- [OneCLI showdefault](https://pubs.lenovo.com/lxce-onecli/onecli_r_showdefault_command)

**华为**

- [iBMC Redfish 资源树（Storages/Volumes）](https://info.support.huawei.com/enterprise/zh/doc/EDOC1000126991/d46f1548)
- [Huawei-iBMC-Cmdlets](https://www.powershellgallery.com/packages/Huawei-iBMC-Cmdlets/1.3.0/Content/scripts%5CiBMC-Setting.ps1)
- [iBMC ipmcset clearcmos](https://forum.huawei.com/enterprise/ru/%D1%81%D0%B1%D0%BE%D1%80-%D0%BB%D0%BE%D0%B3%D0%BE%D0%B2-hmm-%D0%BC%D0%BE%D0%B4%D1%83%D0%BB%D1%8F-%D0%BD%D0%B0-%D1%81%D0%B5%D1%80%D0%B2%D0%B5%D1%80%D0%B0%D1%85-x6000-x6800/thread/667481566345052160-667481107802763264)

**浪潮 / 曙光 / 国标**

- [浪潮 Redfish 手册 V1.1](https://www.inspur.com/eportal/fileDir/active_download/platformBookZh/6762/%E6%B5%AA%E6%BD%AE%E8%8B%B1%E4%BF%A1%E6%9C%8D%E5%8A%A1%E5%99%A8%20Redfish%E7%94%A8%E6%88%B7%E6%89%8B%E5%86%8C%20V1.1.pdf)
- [浪潮 BMC 配置手册（存储管理）](https://www.inspur.com/eportal/fileDir/active_download/platformBookZh/6620/%E6%B5%AA%E6%BD%AE%E8%8B%B1%E4%BF%A1%E6%9C%8D%E5%8A%A1%E5%99%A8%20BMC%E9%85%8D%E7%BD%AE%E6%89%8B%E5%86%8C%20V2.6.pdf)
- [擎天 RI6260 V5 BMC 手册（RAID Management）](https://static2.17youhui.com.cn/uploads/sites/36/2025/12/c6c07fa25768abae1a9df90766ac5c5a.pdf)
- [T/CESA 1220-2022 服务器管理北向接口技术要求](https://qxb-img-osscache.qixin.com/standards/114b16a3b3ad798f75d036a31b26f16f.pdf)

**Supermicro / 通用**

- [Supermicro Redfish Bios.ResetBios](https://www.supermicro.org.cn/manuals/other/RedfishUserGuide.pdf)
- [Broadcom StorCLI 删除虚拟磁盘](https://techdocs.broadcom.com/us/en/storage-and-ethernet-connectivity/enterprise-storage-solutions/storcli-12gbs-megaraid-tri-mode/1-0/v11869215/v11673749/v11676358/v11676704.html)
