# H3C 配置 GUI 设计文档（v1：单台配置 + Excel 导入 + 备份还原）

- 日期：2026-12-09
- 状态：设计待评审
- 关联基线：分支 `feat/multi-brand-redfish`（多品牌 Redfish 适配已交付，尚未合并）

## 1. 背景与目标

### 1.1 现状

目前给服务器改配置的流程是「先备份 → 在脚本里把待改项和目标值写死 → 执行」。核心落点：

- BIOS 目标值写死在 `scripts/bios-targets.json`（15 行左右，含 `mode=change/confirm`、`dieMode`、`fallback`、`prereq`）；
- 账号固定 admin/taobao，密码通过参数或交互输入（`scripts/H3C-Apply-All.ps1`）；
- BMC 网络/DHCP、协议开关也在同一清单里；
- 已有 `scripts/H3C-Bios-Snapshot.ps1`（Snapshot/Restore/Verify）、`scripts/H3C-Discover.ps1`（支持 `-ScanRanges`）、`scripts/H3C-SessionCache.ps1`、`scripts/H3C-CheckAll.ps1`；
- 已有 FRU GUI（`gui/src/H3CFruGui`）提供登录、凭据、发现、会话缓存、进程调用等规则，但它是 FRU 专用，本需求不改动它。

痛点：每次改配置都要改脚本/改清单，换机器或换值就要重来，不灵活。

### 1.2 目标（v1）

1. 新建一个**独立的配置 GUI**（不改现有 FRU GUI），先用「一次一台机器」跑通；批量后续再加（架构预留）。
2. 配置项不写死：可在 GUI 里填，也可用 **Excel 一键导入**，然后**一键设置**。
3. 登录/凭据/自动发现/会话缓存等**规则复用 FRU GUI**；新增「扫描 IP 网段」入口。
4. 执行前**自动导出完整的原始 JSON 快照**；支持**一键还原**该快照。
5. 账号支持自动创建/重置，默认最高权限（Administrator），可手动配置其他角色。
6. 高风险项（重启、DHCP 等）做成勾选项，默认不勾选；勾选状态与上次填写值持久化、下次自动回填。

### 1.3 非目标（v1）

- 不做多机批量/并发执行（后续版本，避免并行修改冲突）。
- 不修改 FRU GUI 工程与其脚本入口的既有行为。
- 不在 C# 中重写 Redfish 逻辑，GUI 只编排 ps1 脚本。
- 不还原密码（Redfish 读不到原密码）；不重建已删除的账号（无密码无法创建）。
- 不做 RAID/HBA 策略、BIOS 固件升级等仅 GUI 项。

### 1.4 反目标（这样算失败）

- 勾选/取值不持久化，每次重开都要重填。
- Excel 导入后无法预演、直接盲写。
- DHCP 切换后失联且工具无法辅助找回。
- 改动影响 FRU GUI 现有功能或既有脚本的既有行为。

## 2. 复用点与关键约束

### 2.1 脚本侧复用

| 能力 | 现有实现 | 复用方式 |
|---|---|---|
| 连接/认证/会话缓存 | `H3C-Redfish-Lib.ps1`（`Connect-HDM`、`Get-HdmSessionCache` 等） | 新脚本 dot-source 直接复用 |
| BIOS 允许值校验 | `Get-AllowedValues` / `Get-ReferenceAllowed` / `Test-ValueAllowed` | 直接复用 |
| 品牌能力/钩子 | `Invoke-RfBrandHook`、`Get-ActiveManifest`、`Resolve-RfActiveBrand` | 直接复用；`needs-confirm` 永不写 |
| 账号 | `Get-AccountList`、`Ensure-Account`、`Disable-PasswordComplexity`、`Get-PasswordMinLength` | 复用；`Ensure-Account` 新增可选 `-RoleId` |
| 快照/还原/校验 | `H3C-Bios-Snapshot.ps1`（Snapshot/Restore/Verify，version 2） | 复用；Restore 新增可选账号角色/启用还原 |
| 发现/扫描网段 | `H3C-Discover.ps1`（`-ScanRanges <cidr[]>`） | 直接复用 |
| 网络/DHCP | `H3C-SetBmcDhcp.ps1` 的思路与品牌钩子 | 新脚本内实现同等 PATCH 逻辑 |
| 会话缓存命令 | `H3C-SessionCache.ps1` | GUI 直接调用，与 FRU 一致 |

### 2.2 GUI 侧复用（规则而非工程）

新 Core 复制/适配以下既有实现（不改 FRU 工程）：

- `HostsStore`（已记忆主机）、`CredentialStore`（凭据契约 + 存储策略）、`DiscoverParser`、`ProcessRunner`、`ArgsBuilder`、`LogRedactor`、`ProgressScanner`、`ResultParser`。

### 2.3 硬约束

- 现有脚本与清单「先保留」，新方案稳定后再归档；新脚本以**新增**为主，既有脚本只做向后兼容的增量扩展。
- `needs-confirm` 项无论 `-IncludeConfirm` 均不写。
- 密码不落清单、不落日志；写日志前经 `LogRedactor` 打码。

## 3. 总体方案

新增两部分：

1. **新编排脚本 `scripts/H3C-Config.ps1`**：机器可读契约，提供 `Preview`（只读预演）与 `Apply`（执行前自动快照 + 写入 + 可选重启），接收 GUI/Excel 产出的「目标配置 JSON」。
2. **新 GUI 工程 `gui/src/H3CConfigGui` + `H3CConfigGui.Core` + `H3CConfigGui.Tests`**：登录页 → 配置页；调用上述脚本。

数据流：

```
GUI/Excel 填写  →  目标配置 JSON  →  H3C-Config.ps1 -Action Preview（预演，只读）
                                          ↓ 用户确认
                                     Snapshot（完整原始 JSON，按 SN）
                                          ↓
                                     H3C-Config.ps1 -Action Apply（写 BIOS/网络/协议/账号 + 可选重启）
                                          ↓
                                     结果 JSON + 日志；必要时扫描网段回连 DHCP 新 IP
```

## 4. 详细设计

### 4.1 新 GUI 工程结构

```
gui/
├── H3CConfigGui.sln
├── VERSION                         # 与主 VERSION 同步（本次 1.8.0）
├── pack-config-gui.ps1             # 打包：h3c-config-gui.zip + h3c-config-gui-v<ver>.zip
├── src/
│   ├── H3CConfigGui/               # WPF .NET 8 + HandyControl（UI）
│   ├── H3CConfigGui.Core/          # 逻辑：配置模型、Excel、状态持久化、参数装配、结果解析
│   └── ...
└── tests/H3CConfigGui.Tests/       # xUnit
```

- 技术栈与 FRU GUI 保持一致（WPF .NET 8 + HandyControl），复用其 `DesignSystem.xaml` 风格资源（复制到新工程，不改 FRU）。
- 部署形态：exe 与 `scripts/`、`backups/`、`out/` 旁挂（同 FRU 的 `AppContext.BaseDirectory` 约定）。

### 4.2 页面与交互

**登录页（LoginWindow）**

- 主机下拉（`HostsStore` 记忆列表，可编辑回车加入）。
- 「扫描 BMC」按钮：弹窗输入 `-ScanRanges`（CIDR，可逗号分隔多个；留空=本机网段），调用 `H3C-Discover.ps1`，候选列表可选。
- 用户名 / 密码（`PasswordBox`）、「保存凭据」、 「清除登录状态」（`H3C-SessionCache.ps1`）。
- 「连接」：调用 `H3C-Config.ps1 -Action Preview`（所有行 `apply=false`）完成一次只读连接校验并加载当前值；成功后关闭登录页、打开配置页；失败在登录页提示。不额外新增 Inspect 动作。
- 记住上次的主机/用户名/扫描网段。

**配置页（ConfigWindow）**

- 顶部状态：SN、型号、BIOS 版本、认证方式、当前地址。
- 分区（类型）：
  - BIOS 项：每行 `配置项 | 当前值（只读） | 目标值（输入） | 是否启用（勾选） | 备注`。
  - 网络/DHCP：`网口 | 当前来源/地址 | 目标来源（Static/DHCP） | 是否启用（默认否）`。
  - 协议：`协议 | 当前 | 目标（启用/停用） | 是否启用`。
  - 账号：`用户名 | 角色（默认 Administrator） | 密码 | 模式（新建/重置） | 是否启用 | 备注`。
- 全局选项：`是否重启`（默认否）。
- 操作按钮：`导入 Excel`、`导出 Excel`、`下载模板`、`预演`、`一键设置`、`备份`、`还原`、`查看日志`。

**勾选与取值持久化**

- 位置：`%AppData%\H3CConfigGui\config-state.json`。
- 内容：上次填写的 BIOS 目标值、网络/协议/账号行、各 `是否启用` 勾选、`是否重启`、主机/用户名/扫描网段、最近 Excel 路径。
- 默认：`是否重启=false`；网络 AddressOrigin 变更（如 DHCP）行默认 `false`；其余默认 `true`。
- 打开配置页时按当前机器加载配置项，并回填上次值/勾选（仅回填，不自动写机器）。

### 4.3 目标配置模型与 Excel 格式

**Excel：单 sheet + 类型列**

| 类型 | 配置项 | 目标值 | 角色 | 是否启用 | 备注 |
|---|---|---|---|---|---|
| BIOS | IOMMU | Enabled | | 是 | |
| 网络 | bmc_ip_source | DHCP | | 否 | 切换后断连 |
| 协议 | IPMI | Enabled | | 是 | |
| 账号 | ops | Passw0rd! | Administrator | 是 | 新建 |

- 类型固定四类：`BIOS` / `网络` / `协议` / `账号`。
- `配置项`：BIOS 用 Redfish 字段名；网络用 `bmc_ip_source`；协议用 `IPMI`/`KVMIP`；账号用用户名。
- `角色` 仅账号使用，留空按 `Administrator`。
- `是否启用`：`是/否`；空按该类型默认值处理。
- 导入时校验：未知类型/字段、非法允许值、账号缺密码 → 汇总为错误清单，阻止执行并提示修正。
- 导出：
  - sheet1「本次修改项」：仅 `是否启用=是` 且当前值≠目标值的行；
  - sheet2「完整当前配置」：从机器读取的完整当前配置。
- 「下载模板」：生成带示例行的单 sheet 模板。

**目标配置 JSON**（GUI 内部契约，也是 `H3C-Config.ps1 -ConfigPath` 的入参）

```json
{
  "version": 1,
  "reboot": false,
  "bios":    [ { "field": "IOMMU", "target": "Enabled", "apply": true } ],
  "network": [ { "interface": "eth1", "addressOrigin": "DHCP", "apply": false } ],
  "protocol":[ { "protocol": "IPMI", "target": true, "apply": true } ],
  "accounts":[ { "username": "ops", "password": "***", "roleId": "Administrator", "mode": "create-or-reset", "enabled": true, "apply": true } ]
}
```

### 4.4 新脚本 `scripts/H3C-Config.ps1`

**参数**

```
-Action Preview|Apply
-ConfigPath <json>
-Base -User -Pass -PasswordFile
[-Brand] [-MapPath]
[-Reboot]              # 覆盖 config.reboot
[-Yes]                 # 非交互
[-Json]                # stdout 仅 JSON
[-OutDir]              # 写 result.json
[-BackupPath]          # Apply 前快照路径；缺省 backups/config-backup-<SN>-<ts>.json
[-RebootTimeoutSec 900]
```

**Preview（只读）**

1. 连接、读取 BIOS 当前值/待生效值、网络、协议、账号列表。
2. 对每行做：字段存在性、允许值校验、品牌 `needs-confirm`/`unsupported` 判定、当前值比较。
3. 输出 `rows[]`（`type/item/field/current/target/apply/verdict/note`），`verdict` 取值：`将修改`/`已满足`/`跳过-不允许值`/`跳过-待确认`/`跳过-不支持`/`错误`。

**Apply**

1. 连接；要求 GUI 已先调用 `H3C-Bios-Snapshot.ps1 -Action Snapshot` 生成完整快照并通过 `-BackupPath` 传入（GUI 的「一键设置」= Snapshot → Apply）；`-BackupPath` 不存在则报错、不写。
2. 构建计划（同 Preview），内存中保留写入集合。
3. 未 `-Yes` 时打印清单并确认；`-Yes` 直接执行。
4. 逐项写：
   - BIOS：逐字段 PATCH `BiosSettings`，走品牌钩子；单项失败记录并继续。
   - 网络：仅 `apply=true` 的行；DHCP 变更前记录目标网口 `MAC` 与整机 `SN`；PATCH 只带 `AddressOrigin`（避免 400）。
   - 协议：按行 PATCH `NetworkProtocol`。
   - 账号：先 `Disable-PasswordComplexity`；再按 `Ensure-Account -Username -Password [-RoleId]` 建号/重置；长度不足直接记录失败。
5. 可选重启：`config.reboot` 或 `-Reboot`；重启后可选等待生效（`-RebootTimeoutSec`）。
6. 输出结果 JSON（`rows/patched/accounts/snapshotPath/server/warnings/error`）与人类可读摘要。

**退出码**：`0` 成功；`1` 参数/连接/读写错误；`3` 安全护栏拦截（品牌/SN 不匹配等）。

### 4.5 一键还原（扩展现有快照脚本）

- GUI 的「还原」流程：先 `H3C-Bios-Snapshot.ps1 -Action Snapshot`（再次快照当前，兜底）→ 再 `-Action Restore -SnapshotPath <原快照>`。
- 现有 Restore 已支持 BIOS/Settings 差异回写、可选 `-IncludeNetwork -AllowIrreversible` 恢复 eth1 来源。
- **新增** `-IncludeAccounts`（需同时 `-AllowIrreversible`）：对快照中存在、当前仍存在的账号，还原 `RoleId` 与 `Enabled`；**不写密码**。
  - 已删除账号无法重建（快照无密码）→ 结果中列「需手动重建」。
- 还原前自动再快照一份当前状态，防止误还原。

### 4.6 备份文件（完整原始 JSON）

- Apply 前自动生成，**一次执行一份文件**，文件名 `config-backup-<SN>-<yyyyMMdd-HHmmss>.json`，内容复用快照 v2 schema（`server.serialNumber`、`brand`、`resources`、`bios.attributes`、`settings`、`network`、`accounts`、`passwordPolicy`）。
- 以 `server.serialNumber` 作唯一标识；后续批量版本在同一文件内按 SN 归档各台。
- 存放：exe 同级 `backups/`；结果 JSON 记录 `snapshotPath`。

### 4.7 DHCP 失联与回连

- 变更前记录目标网口 MAC 与整机 SN。
- 变更后连接会断；GUI 提示并提供「扫描网段找回」：
  1. 用户输入 DHCP 所在网段（`-ScanRanges`）；
  2. `H3C-Discover.ps1` 扫描，按 **MAC/SN** 匹配原机器；
  3. 匹配成功后更新主机地址并提示重新连接。
- 说明：登录只认 IP + 凭据，MAC 变化不影响登录；MAC 仅用于自动识别与 DHCP 保留。
- 推荐做法仍是 DHCP 服务器按 MAC 做地址保留。

### 4.8 账号角色

- 新建账号默认 `RoleId=Administrator`（最高权限）；Excel「角色」列 / GUI 角色下拉可改（具体可选取值以机器 `AccountService` 角色列表为准）。
- `Ensure-Account` 增加可选 `-RoleId`：不传时保持现有行为（profile `accountRole` → Administrator），传了则用它（仍交品牌 `GetRoleId` 钩子做品牌值映射）。

### 4.9 安全与校验

- 执行前必须预演确认；「一键设置」在预演结果未查看时给出提示。
- 高风险项（重启、DHCP）默认不勾选；勾选才写。
- 允许值校验失败 / 品牌 `needs-confirm` / `unsupported` 一律不写并列出原因。
- 密码：不落日志（`LogRedactor`）、不写清单；Excel 导出「完整当前配置」不含密码。
- 品牌/SN 不一致时还原被护栏拦截（`-Force` 才继续）。

### 4.10 评审补充：v1 边界与定论

1. **配置项来源（v1 固定，不枚举全部 Attributes）**：沿用现有清单——`bios-targets.json` 的 BIOS 行、`bmc_network`、`network_protocol`、`accounts`；当前值从对应 Redfish 资源按这些字段读取。枚举全部 BIOS Attributes 属于后续版本。登录「连接」用 `-Action Preview`（全行 `apply=false`）完成，不新增 Inspect。
2. **品牌范围**：v1 以 **H3C 为主**；非 H3C 按现有 brand profile 能力展示，未声明 `accountsWrite` 等能力的项置灰/跳过；测试矩阵以 H3C + Mock 为主，其他品牌仅保证不误写。
3. **密码持久化（安全）**：
   - Excel 含账号明文密码是用户指定的输入方式，导入后弹窗提示「该文件含明文密码，请妥善保管」。
   - GUI 状态 `config-state.json` 中的账号密码用 **Windows DPAPI（CurrentUser）加密**后保存；HDM 登录密码优先复用会话缓存，勾选「保存凭据」时才用 DPAPI 保存。
   - 任何日志/CSV/结果 JSON 均不含密码；「导出完整当前配置」不含密码，「导出本次修改项」保留用户填写的账号行。
4. **网络行范围**：v1 仅支持 `AddressOrigin` 的 **DHCP 切换**（与现有 `H3C-SetBmcDhcp.ps1` 能力一致），默认不勾选；写入配置不填静态 IP/掩码/网关（静态地址通过快照还原恢复）。DHCP 回连：切换前记录目标网口 MAC 与整机 SN；扫描候选后由 Core 侧对每个候选二次读取 `EthernetInterfaces` 的 MAC 与 `Systems` 的 SN 做匹配，**不修改 `H3C-Discover.ps1` 现有契约字段**。
5. **账号语义**：`mode=create-or-reset`；新建默认 `RoleId=Administrator`；已存在账号重置密码时，角色留空则**保留原角色**、显式填写则覆盖；`enabled` 由「是否启用」控制；修改当前登录账号密码后按现有 Basic 逻辑自动用新密码重连。

## 5. 打包与版本

- 版本：主 `VERSION` 与 `gui/VERSION` 从 `1.7.0` 递增到 **`1.8.0`**（新增功能，次版本 +1）。
- 新增 `gui/pack-config-gui.ps1`：`dotnet publish` 自包含单文件 → 组包 exe + `scripts/`（`H3C-Config.ps1`、`H3C-Redfish-Lib.ps1`、`H3C-Bios-Snapshot.ps1`、`H3C-Discover.ps1`、`H3C-SessionCache.ps1`、`H3C-Brand-Lib.ps1`）+ `brands/` + `bios-profiles/` + `VERSION` → 产出 `dist/h3c-config-gui.zip` 与 `dist/h3c-config-gui-v1.8.0.zip`（两个 zip 内容一致，先删旧再建）。
- 主 `pack.ps1` 同步递增版本并按既有规则产出两个 zip。

## 6. 测试与验收

**脚本测试（Mock-Redfish-Server）**

- Preview：BIOS/网络/协议/账号四类行判定正确；不允许值、`needs-confirm`、`unsupported` 列为跳过。
- Apply：写入集合正确；`apply=false` 不写；备份文件生成且含 SN；账号建号/重置 + 角色生效；密码过短被拦。
- 还原：BIOS 差异回写；`-IncludeAccounts` 还原角色/启用但不写密码；已删除账号列「需手动重建」。

**Core 测试**

- Excel 导入/导出往返一致（含类型列、角色、是否启用、空值默认）。
- 状态持久化：写入后重载能回填勾选与目标值；默认值正确。
- 参数装配与结果解析的单测。

**GUI 冒烟**

- 登录页连接成功进入配置页；扫描网段可用；导入 Excel 回填；预演展示；一键设置走 Mock 成功；备份/还原入口可用。
- 无真机，全部 Mock 验证。

**验收标准**

- 不改 FRU GUI 仍可正常打包运行。
- 单台从「登录 → 填写/导入 → 预演 → 一键设置 → 结果」全流程可走通。
- 勾选与取值下次打开自动回填；重启/DHCP 默认不勾选。
- 执行前自动生成一份按 SN 命名的完整 JSON 快照；可据其还原（密码除外，账号角色/启用可还原）。

## 7. 已定的技术决策（我的判断，评审可推翻）

1. 技术栈沿用 WPF .NET 8 + HandyControl；新建独立 sln，不复用 FRU 工程代码，只复制需要的 Core 文件。
2. Excel 读写使用 ClosedXML；打包前验证离线 NuGet 可用性，若不可用改用官方 OpenXML SDK。
3. 新增编排脚本 `H3C-Config.ps1`，既有脚本仅做增量扩展（`Ensure-Account -RoleId`、快照 Restore `-IncludeAccounts`）。
4. 从 `feat/multi-brand-redfish` 新开分支 `feat/config-gui` 实施（依赖该分支的多品牌能力）。
5. 版本 1.8.0；新 GUI 单独打包两个 zip，主包同步递增。

## 8. 留给实施计划的部分

- 具体任务拆分、文件级改动、测试顺序。
- 主机列表/凭据/会话缓存与新 Core 的对齐细节。
- Excel 模板示例值与列宽/校验提示等呈现细节。
- 扫描网段弹窗的输入校验与候选排序展示。
