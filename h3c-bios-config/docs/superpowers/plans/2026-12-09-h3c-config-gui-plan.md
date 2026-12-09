# H3C 配置 GUI 实施计划（v1：单台配置 + Excel 导入 + 备份还原）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在不修改现有 FRU GUI 的前提下，新增一个独立配置 GUI：登录页 → 配置页，支持 GUI 填写 / Excel 一键导入、执行前完整 JSON 快照、一键还原、账号自动创建（默认 Administrator 可改角色）。

**Architecture:** 新增编排脚本 `scripts/H3C-Config.ps1`（`Preview` 只读预演 / `Apply` 写入），复用 `H3C-Redfish-Lib.ps1` 的连接、允许值、品牌钩子、账号能力；快照/还原复用 `H3C-Bios-Snapshot.ps1`（增量扩展账号角色/启用还原）。新 GUI 工程 `gui/H3CConfigGui.sln`（WPF .NET 8 + HandyControl）复制 FRU 的 Core 工具类（不改 FRU 工程），通过进程调用脚本。v1 单台串行，批量后续。

**Tech Stack:** PowerShell 5.1、WPF .NET 8、HandyControl 3.5.1、xUnit 2.9.2、ClosedXML（Excel）、Windows DPAPI（密码加密）。

**Spec:** `docs/superpowers/specs/2026-12-09-h3c-config-gui-design.md`

## Global Constraints

- 不改动 `gui/src/H3CFruGui` 与 `gui/src/H3CFruGui.Core` 任何文件；新 GUI 独立工程。
- 现有脚本仅做向后兼容增量：`Ensure-Account` 增加可选 `-RoleId`；`H3C-Bios-Snapshot.ps1` 增加 `-IncludeAccounts`。既有行为不变。
- `needs-confirm` 项永不写入；`unsupported`/不允许值只跳过并记录原因。
- 密码不落日志/CSV/结果 JSON/「完整当前配置」导出；GUI 状态中的密码用 DPAPI（CurrentUser）加密。
- 高风险项（重启、DHCP）默认不勾选；取值与勾选状态持久化并在下次回填。
- 版本从 `1.7.0` 递增到 `1.8.0`（主 `VERSION` 与 `gui/VERSION` 同步）。
- 打包产出两个 zip：使用版无版本号 + 留档版带版本号。
- 本计划不自动执行 `git commit`；每个任务以本地测试/构建通过收尾，提交由用户决定。
- 分支：执行开始时从 `feat/multi-brand-redfish` 新建 `feat/config-gui`。
- 无真机：脚本测试走 `tests/Mock-Redfish-Server.ps1`；GUI 以构建通过 + 手动冒烟清单验收。

## Review Focus

- **Excel 脏数据**：未知类型/未知字段/非法允许值/空目标值/账号缺密码 → 导入必须汇总报错并阻止执行，不能静默跳过或崩溃（Task 6 / Task 10）。
- **持久化默认值**：`是否重启`、DHCP 行必须默认 `false`；重开应用必须回填上次填写值与勾选状态（Task 5 / Task 9）。
- **密码泄露**：日志、结果 JSON、导出「完整当前配置」均不得出现明文密码；GUI 状态密码必须是密文（Task 5 / Task 7 / Task 10）。
- **DHCP 断连**：切换 DHCP 后连接断开属正常；工具不得假死，必须给出回连指引并支持扫描匹配新 IP（Task 10）。
- **品牌/SN 不匹配**：还原时品牌或 SN 不一致必须被护栏拦截；`needs-confirm` 写入必须被跳过（Task 1 / Task 3）。

---

### Task 0: 新建实施分支

**Files:** 无（git 操作）

**Interfaces:** 产出分支 `feat/config-gui`，后续任务都在此分支。

- [ ] **Step 1: 从当前基线新建并切换分支**

Run:
```bash
git checkout -b feat/config-gui
```
Expected: 输出 `Switched to a new branch 'feat/config-gui'`。

---

### Task 1: 账号角色与快照账号还原（脚本增量）

**Files:**
- Modify: `scripts/H3C-Redfish-Lib.ps1`（`Ensure-Account` 函数，约 2076 行）
- Modify: `scripts/H3C-Bios-Snapshot.ps1`（参数块约 30-46 行；Restore 分支约 504-693 行）
- Test: `tests/test-accounts.ps1`、`tests/test-bios-snapshot.ps1`

**Interfaces:**
- `Ensure-Account -Username <string> -Password <string> [-RoleId <string>]` → `'reset' | 'created' | 'manual'`；`-RoleId` 为空时保持原行为（已存在保留原角色、新建用 profile/Administrator）。
- `H3C-Bios-Snapshot.ps1 -Action Restore ... -IncludeAccounts`（必须同时 `-AllowIrreversible`，否则 exit 3）；对快照中存在且当前仍存在的账号还原 `RoleId` 与 `Enabled`，不写密码；快照有、当前无的账号记入 `skipped`，reason 含「需手动重建」。

- [ ] **Step 1: 写失败测试（角色覆盖 + 账号还原）**

在 `tests/test-accounts.ps1` 追加用例：已存在 admin 用 `-RoleId 'Operator'` 重置后，`Get-AccountList` 中 admin 的 `RoleId` 为 `Operator`；不传 `-RoleId` 时保持原角色。在 `tests/test-bios-snapshot.ps1` 追加用例：`Restore -IncludeAccounts -AllowIrreversible` 后账号 `RoleId/Enabled` 与快照一致，且日志中无密码字段。

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-all.ps1 -Filter test-accounts.ps1,test-bios-snapshot.ps1 -Serial`
Expected: FAIL（`Ensure-Account` 无 `-RoleId` / Restore 无 `-IncludeAccounts`）。

- [ ] **Step 3: 实现**

`Ensure-Account`：新增 `[string]$RoleId = ''`；解析出 `$roleId` 后，若传入 `$RoleId` 非空则用它覆盖（现有 `GetRoleId` 钩子之后）。重置分支用「传入角色 > 账号原角色 > 默认」的顺序；创建分支用「传入角色 > 默认」。
`H3C-Bios-Snapshot.ps1`：参数块加 `[switch]$IncludeAccounts`；Restore 中当 `$IncludeAccounts` 且非 `$AllowIrreversible` → `Stop-WithResult -Code 3`；对快照 `accounts` 逐项：当前存在同名账号则 PATCH `{RoleId, Enabled}`（不含 Password），不存在则 `skipped` 记「需手动重建（快照无密码）」。

- [ ] **Step 4: 运行确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-all.ps1 -Filter test-accounts.ps1,test-bios-snapshot.ps1 -Serial`
Expected: `PASS: 2/2 全部通过`。

---

### Task 2: `H3C-Config.ps1` — Catalog 与 Preview（只读）

**Files:**
- Create: `scripts/H3C-Config.ps1`
- Create: `tests/test-config-preview.ps1`
- Modify: `tests/run-all.ps1`（`$script:testFiles` 增加 `'test-config-preview.ps1'`）

**Interfaces:**
- 参数：`-Action Preview|Apply`、`-ConfigPath`、`-Base/-User/-Pass/-PasswordFile`、`-Brand/-MapPath`、`-Reboot`、`-Yes`、`-Json`、`-OutDir`、`-BackupPath`、`-RebootTimeoutSec 900`。
- Preview：`-ConfigPath` 可省略；连接后返回**全量 catalog 行**（含当前值）。输出 JSON：

```json
{ "success": true, "action": "Preview", "code": 0,
  "server": { "serialNumber": "", "model": "", "biosVersion": "" },
  "rows": [ { "type": "bios|network|protocol|account", "key": "", "label": "", "group": "",
              "field": "", "current": "", "target": "", "apply": true, "values": [],
              "default": "", "risky": false, "verdict": "", "note": "" } ],
  "warnings": [], "error": null }
```

- Catalog 规则：BIOS 取 `scripts/bios-targets.json` 的 `bios` 行按 `field` 去重（`BootOrder` 作为只读行 `risky=false` 且 `note` 说明 USB 归 Hard Disk，不参与写入）；network 取 `bmc_network[0]` 一项（`interface`/`addressOrigin`，`risky=true`）；protocol 取 `network_protocol`（IPMI/KVMIP）；account 行来自 `-ConfigPath`，catalog 不含固定账号。
- `verdict` 取值：`将修改` / `已满足` / `不写入` / `跳过-不允许值` / `跳过-待确认` / `跳过-不支持` / `错误`。

- [ ] **Step 1: 写失败测试**

`tests/test-config-preview.ps1`：Start-Mock（Basic）→ `H3C-Config.ps1 -Action Preview -Json -OutDir <tmp>`。断言：`success=true`；`rows` 含 BIOS/网络/协议行；BIOS 行 `current` 来自 mock 当前值；无 `-ConfigPath` 时 `target` 为空、`verdict=不写入`；带一个目标值等于当前值的 config 时 `verdict=已满足`；带非法允许值目标时 `verdict=跳过-不允许值`。

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-all.ps1 -Filter test-config-preview.ps1 -Serial`
Expected: FAIL（脚本不存在）。

- [ ] **Step 3: 实现**

创建脚本：dot-source `H3C-Redfish-Lib.ps1`（保存/恢复 `$Base`，与既有脚本一致）；`Connect-HDM`；读 `Bios.Attributes`、`Bios/Settings`、网络、协议、账号；构建 catalog；合并 `-ConfigPath` 的 `target/apply`；用 `Get-AllowedValues`/`Get-ReferenceAllowed` 校验；输出 JSON（`-Json` 时 stdout 纯 JSON，`-OutDir` 同时写 `result.json`）。

- [ ] **Step 4: 运行确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-all.ps1 -Filter test-config-preview.ps1 -Serial`
Expected: `PASS: 1/1 全部通过`。

---

### Task 3: `H3C-Config.ps1` — Apply（写入）

**Files:**
- Modify: `scripts/H3C-Config.ps1`
- Create: `tests/test-config-apply.ps1`
- Modify: `tests/run-all.ps1`

**Interfaces:**
- Apply：必须传 `-ConfigPath` 与 `-BackupPath`（由 GUI 先调用 `H3C-Bios-Snapshot.ps1 -Action Snapshot` 生成）；`-BackupPath` 不存在 → exit 1。
- 输出 JSON 在 Preview 字段基础上增加 `backupPath`、`patched[]`、`accounts[{username,action}]`、`reboot`。
- 写入顺序：BIOS（逐字段 PATCH `BiosSettings`，走品牌钩子）→ 网络（仅 `AddressOrigin`）→ 协议 → 账号（先 `Disable-PasswordComplexity`，再 `Ensure-Account [-RoleId]`）。
- `apply=false` 的行不写；`needs-confirm`/`unsupported`/不允许值不写并记录。

- [ ] **Step 1: 写失败测试**

`tests/test-config-apply.ps1`：Start-Mock（Basic）→ 先 `H3C-Bios-Snapshot.ps1 -Action Snapshot -Json -OutDir <tmp>` 生成备份 → 再 `H3C-Config.ps1 -Action Apply -ConfigPath <tmp config> -BackupPath <tmp snapshot> -Yes -Json -OutDir <tmp>`。断言：启用的 BIOS 行被 PATCH、`apply=false` 行未写；网络 AddressOrigin 被写；协议被写；新建账号存在且角色符合；结果 `accounts` 含 `created`；`BackupPath` 不存在时报错 exit 1。

- [ ] **Step 2: 运行确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-all.ps1 -Filter test-config-apply.ps1 -Serial`
Expected: FAIL（Apply 未实现）。

- [ ] **Step 3: 实现**

按 Interfaces 实现 Apply；网络 PATCH 只带 `AddressOrigin`（避免 400），切换前把目标网口 `MAC` 与整机 `SN` 写入结果字段 `dhcpSwitch`；账号密码长度不足记录失败但不中断；`-Reboot` 时 `ForceRestart` 并可选等待生效。

- [ ] **Step 4: 运行确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-all.ps1 -Filter test-config-apply.ps1 -Serial`
Expected: `PASS: 1/1 全部通过`。

---

### Task 4: 新 GUI 解决方案骨架 + Core 工具类

**Files:**
- Create: `gui/H3CConfigGui.sln`
- Create: `gui/src/H3CConfigGui/H3CConfigGui.csproj`、`App.xaml`、`App.xaml.cs`、`Program.cs`、`app.manifest`
- Create: `gui/src/H3CConfigGui.Core/H3CConfigGui.Core.csproj`
- Create: `gui/tests/H3CConfigGui.Tests/H3CConfigGui.Tests.csproj`
- Create（从 FRU 复制并改命名空间）：`gui/src/H3CConfigGui.Core/` 下 `ScriptPaths.cs`、`HostsStore.cs`、`CredentialStore.cs`、`DiscoverParser.cs`、`ProcessRunner.cs`、`ArgsBuilder.cs`、`LogRedactor.cs`（ArgsBuilder 仅保留 `JoinArgs`；FRU 专用 `ResultParser` 不复制）
- Create（从 FRU 复制并改命名空间）：对应 6 个测试文件（不含 ResultParserTests）

**Interfaces:**
- 命名空间：`H3CConfigGui` / `H3CConfigGui.Core`。
- `ScriptPaths`：`ConfigScript`、`SnapshotScript`、`DiscoverScript`、`SessionCacheScript`、`OutRoot`、`BackupRoot`、`AppDataDir`、`CmdLogPath`。
- 其余类型签名保持与 FRU Core 一致。

- [ ] **Step 1: 创建工程并复制工具类**

`H3CConfigGui.csproj` 复制 FRU 的 WPF 设置（`net8.0-windows`、`UseWPF`、HandyControl 3.5.1、单文件自包含、`AssemblyName=H3C-Config-Gui`、`StartupObject`）。Core csproj 为 `net8.0`、`InternalsVisibleTo=H3CConfigGui.Tests`。测试 csproj 复制 FRU 的 xUnit 配置。

- [ ] **Step 2: 构建确认通过**

Run: `dotnet build gui/H3CConfigGui.sln -c Debug`
Expected: `Build succeeded`。

- [ ] **Step 3: 运行 Core 单测**

Run: `dotnet test gui/tests/H3CConfigGui.Tests/H3CConfigGui.Tests.csproj`
Expected: 全部通过（复制的工具类测试）。

---

### Task 5: 配置状态持久化（含 DPAPI 密码加密）

**Files:**
- Create: `gui/src/H3CConfigGui.Core/ConfigState.cs`
- Create: `gui/src/H3CConfigGui.Core/ConfigStateStore.cs`
- Create: `gui/src/H3CConfigGui.Core/SecretProtector.cs`
- Test: `gui/tests/H3CConfigGui.Tests/ConfigStateStoreTests.cs`、`SecretProtectorTests.cs`

**Interfaces:**
- `ConfigState`：`Hosts`、`LastHost`、`LastUser`、`LastScanRanges`、`LastExcelPath`、`Reboot`、`Items`（类型/键/目标值/是否启用/角色/模式/账号名）、`AccountPasswords`（密文）。
- `ConfigStateStore(string path)`：`Load() : ConfigState`（缺失/非法 → 默认值）、`Save(ConfigState)`。
- `SecretProtector.Protect(string) : string`、`Unprotect(string) : string`（DPAPI CurrentUser）。

- [ ] **Step 1: 写失败测试**

断言：空文件 `Load()` 得到 `Reboot=false`；DHCP 行未持久化时默认 `apply=false`；`Save` 后 `Load` 往返一致；`Protect("p")` 结果不等于 `"p"` 且 `Unprotect` 还原。

- [ ] **Step 2: 运行确认失败**

Run: `dotnet test gui/tests/H3CConfigGui.Tests/H3CConfigGui.Tests.csproj --filter FullyQualifiedName~ConfigStateStore|FullyQualifiedName~SecretProtector`
Expected: FAIL（类型不存在）。

- [ ] **Step 3: 实现**

默认值：`Reboot=false`；DHCP/网络风险行默认 `apply=false`；其余 `apply=true`。JSON 落盘 UTF-8；密码字段经 `SecretProtector`。

- [ ] **Step 4: 运行确认通过**

Run: `dotnet test gui/tests/H3CConfigGui.Tests/H3CConfigGui.Tests.csproj --filter FullyQualifiedName~ConfigStateStore|FullyQualifiedName~SecretProtector`
Expected: PASS。

---

### Task 6: Excel 导入/导出/模板（ClosedXML）

**Files:**
- Modify: `gui/src/H3CConfigGui.Core/H3CConfigGui.Core.csproj`（`ClosedXML`）
- Create: `gui/src/H3CConfigGui.Core/ExcelConfigService.cs`
- Test: `gui/tests/H3CConfigGui.Tests/ExcelConfigServiceTests.cs`

**Interfaces:**
- `ExcelConfigService.Import(string path, IReadOnlyList<ConfigItemDescriptor> catalog) : ExcelImportResult`（`Rows` + `Errors`）
- `ExportModified(string path, IEnumerable<ConfigStateItem> rows)`
- `ExportFull(string path, IEnumerable<ConfigStateItem> modifiedRows, IEnumerable<ConfigStateItem> fullRows)`
- `WriteTemplate(string path, IEnumerable<ConfigItemDescriptor> catalog)`
- 列：`类型 | 配置项 | 目标值 | 角色 | 是否启用 | 备注`。

- [ ] **Step 1: 加依赖并确认可还原**

`dotnet add gui/src/H3CConfigGui.Core/H3CConfigGui.Core.csproj package ClosedXML --version 0.104.2`；若离线无法还原，改用 `DocumentFormat.OpenXml` 并保持 `ExcelConfigService` 接口不变。

- [ ] **Step 2: 写失败测试**

断言：单 sheet 六列可导入为行；未知类型/未知字段/非法值/账号缺密码进入 `Errors`；`ExportFull` 生成两个 sheet（`本次修改项`、`完整当前配置`）且完整表不含密码列；模板含示例行。

- [ ] **Step 3: 运行确认失败**

Run: `dotnet test gui/tests/H3CConfigGui.Tests/H3CConfigGui.Tests.csproj --filter FullyQualifiedName~ExcelConfigService`
Expected: FAIL。

- [ ] **Step 4: 实现并通过**

Run: 同 Step 3，Expected: PASS。

---

### Task 7: 参数装配与结果解析

**Files:**
- Create: `gui/src/H3CConfigGui.Core/ConfigArgsBuilder.cs`
- Create: `gui/src/H3CConfigGui.Core/ConfigResultParser.cs`
- Test: `ConfigArgsBuilderTests.cs`、`ConfigResultParserTests.cs`

**Interfaces:**
- `ConfigArgsBuilder.Preview(baseUrl,user,pass,configPath,outDir)`、`Apply(baseUrl,user,pass,configPath,backupPath,outDir,reboot)`、`Snapshot(...)`、`Restore(...)`（`includeAccounts`/`allowIrreversible` 默认 false，UI 还原时显式传 true）、`Discover(user,scanRanges,outDir)`（另提供 `Discover(user,pass,scanRanges,outDir)` 重载）。
- `ConfigResultParser.Parse(string path) : ConfigResult`（`Success/Server/Rows/Patched/Accounts/Warnings/Error`）。
- `ConfigArgsBuilder.Redact(line)` 复用 `-Pass` 打码。

- [ ] **Step 1: 写失败测试**

断言：参数按固定顺序装配、含空格/引号的值被单引号转义、`-Pass` 在 `Redact` 后为 `***`；解析含 `rows/verdict` 的 result.json 得到正确类型。

- [ ] **Step 2: 运行确认失败**

Run: `dotnet test gui/tests/H3CConfigGui.Tests/H3CConfigGui.Tests.csproj --filter FullyQualifiedName~ConfigArgsBuilder|FullyQualifiedName~ConfigResultParser`
Expected: FAIL。

- [ ] **Step 3: 实现并通过**

Run: 同 Step 2，Expected: PASS。

---

### Task 8: 登录页

**Files:**
- Create: `gui/src/H3CConfigGui/LoginWindow.xaml`、`LoginWindow.xaml.cs`
- Create: `gui/src/H3CConfigGui/ScanRangeDialog.xaml`、`ScanRangeDialog.xaml.cs`
- Modify: `App.xaml`、`Program.cs`

**Interfaces:**
- 登录页控件：主机下拉（`HostsStore`）、`扫描 BMC`（`Discover` + `-ScanRanges`）、用户名、密码（`PasswordBox`）、`保存凭据`、`清除登录状态`（`SessionCache`）、`连接`。
- 连接：调用 `H3C-Config.ps1 -Action Preview -Json -OutDir <tmp>` 校验并拿到 server/rows；成功打开 `ConfigWindow` 并传递连接参数与 Preview 结果。
- 记住上次主机/用户名/扫描网段（`ConfigStateStore`）。

- [ ] **Step 1: 实现页面与连接流程**

按 Interfaces 接线；失败在登录页状态栏显示错误（用 `LogRedactor` 打码）。

- [ ] **Step 2: 构建确认通过**

Run: `dotnet build gui/H3CConfigGui.sln -c Debug`
Expected: `Build succeeded`。

- [ ] **Step 3: 手动冒烟**

启动 `dotnet run --project gui/src/H3CConfigGui`（或运行 exe），确认登录页显示主机下拉、扫描按钮、凭据输入；对 Mock 地址连接成功后进入配置页。记录结果。

---

### Task 9: 配置页（表格 + 状态回填）

**Files:**
- Create: `gui/src/H3CConfigGui/ConfigWindow.xaml`、`ConfigWindow.xaml.cs`
- Create: `gui/src/H3CConfigGui/ViewModels/ConfigRowViewModel.cs`

**Interfaces:**
- 分区：BIOS / 网络 / 协议 / 账号；列：`配置项 | 当前值 | 目标值 | 是否启用 | 备注`（账号多一列 `角色`）。
- 打开时用 Preview 的 `rows` 填充，并从 `ConfigStateStore` 回填上次目标值与勾选（只回填，不写机器）。
- 变更即更新内存状态；关闭/切换页面时保存 `ConfigStateStore`。
- 全局 `是否重启` 勾选（默认 false，持久化）。

- [ ] **Step 1: 实现表格与回填**

按 Interfaces 实现数据绑定；网络/DHCP 行与重启默认不勾选。

- [ ] **Step 2: 构建确认通过**

Run: `dotnet build gui/H3CConfigGui.sln -c Debug`
Expected: `Build succeeded`。

- [ ] **Step 3: 手动冒烟**

连接 Mock → 配置页显示四类行、当前值正确；修改目标值并勾选后关闭重开，值/勾选被回填。

---

### Task 10: 配置页动作（导入/导出/预演/执行/备份还原/回连）

**Files:**
- Modify: `gui/src/H3CConfigGui/ConfigWindow.xaml.cs`
- Create: `gui/src/H3CConfigGui/PreviewDialog.xaml`、`PreviewDialog.xaml.cs`

**Interfaces:**
- `导入 Excel`：`ExcelConfigService.Import`；有 `Errors` 时汇总弹窗并阻止后续执行。
- `导出 Excel` / `下载模板`：调用 `ExcelConfigService`。
- `预演`：先把页面状态写成临时 config JSON → `H3C-Config.ps1 -Action Preview` → 弹窗显示 `current→target/verdict/note`。
- `一键设置`：`Snapshot（H3C-Bios-Snapshot.ps1 -Action Snapshot）` → `H3C-Config.ps1 -Action Apply -BackupPath <snapshot>`；成功后提示，DHCP 行给出回连指引。
- `还原`：`Snapshot（兜底）` → `H3C-Bios-Snapshot.ps1 -Action Restore -SnapshotPath <选定> -IncludeAccounts -AllowIrreversible -Yes`。
- `扫描找回`：以记录的 MAC/SN 匹配 `Discover` 候选（对候选二次读取 MAC/SN）。
- 日志面板：`ProcessRunner` 逐行输出，落 `CmdLogPath` 前经 `LogRedactor`。

- [ ] **Step 1: 实现动作与流程**

按 Interfaces 接线；所有脚本调用传 `-Yes`/`-Json`，不落到交互提示。

- [ ] **Step 2: 构建确认通过**

Run: `dotnet build gui/H3CConfigGui.sln -c Debug`
Expected: `Build succeeded`。

- [ ] **Step 3: 手动冒烟（Mock）**

对 Mock：导入 Excel 回填 → 预演显示 verdict → 一键设置成功并生成 backups 下 JSON → 还原入口可执行；日志无明文密码。记录结果。

---

### Task 11: 打包与版本

**Files:**
- Create: `gui/pack-config-gui.ps1`
- Modify: `VERSION`（1.7.0 → 1.8.0）
- Modify: `gui/VERSION`（1.7.0 → 1.8.0）
- Modify: `pack.ps1`（如需要，纳入新脚本）

**Interfaces:**
- `pack-config-gui.ps1`：`dotnet publish` 自包含单文件 → 组包 `h3c-config-gui/{H3C-Config-Gui.exe, VERSION, scripts/(H3C-Config.ps1, H3C-Redfish-Lib.ps1, H3C-Bios-Snapshot.ps1, H3C-Discover.ps1, H3C-SessionCache.ps1, H3C-Brand-Lib.ps1), scripts/brands/, scripts/bios-profiles/}` → 产出 `dist/h3c-config-gui.zip` 与 `dist/h3c-config-gui-v1.8.0.zip`。
- 两个 zip 内容一致；先删旧再建；exe 冲突时中止。

- [ ] **Step 1: 实现打包脚本**

参照 `gui/pack-gui.ps1`，替换工程名、脚本清单与 zip 名；加入「必备文件齐全」断言。

- [ ] **Step 2: 打包并校验**

Run:
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File gui/pack-config-gui.ps1
```
Expected: 生成两个 zip；脚本内断言通过（exe、VERSION、6 个 ps1、brands/、bios-profiles/ 齐全）。

- [ ] **Step 3: 全量回归**

Run:
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-all.ps1 -Workers 4
```
Expected: 全部测试通过（含新增 `test-config-preview.ps1`、`test-config-apply.ps1`）。

- [ ] **Step 4: 构建与单测**

Run:
```powershell
dotnet test gui/tests/H3CConfigGui.Tests/H3CConfigGui.Tests.csproj
```
Expected: 全部通过。

---

## Self-Review

- **Spec 覆盖**：登录/扫描网段（Task 8）、配置页与勾选记忆（Task 9）、Excel/模板/双 sheet 导出（Task 6/10）、预览确认（Task 2/10）、自动快照与还原（Task 3/10 + Task 1）、账号默认 Administrator 可改角色（Task 1/3）、DHCP 回连（Task 3/10）、打包版本（Task 11）均有对应任务。
- **步骤粒度**：每个任务以「写测试 → 失败 → 实现 → 通过」或「实现 → 构建 → 冒烟」收尾；无空泛步骤。
- **类型一致性**：`ConfigStateItem`/`ConfigItemDescriptor`/`ConfigResult` 在 Task 5-7 与 UI 任务间命名一致。
- **Review Focus**：五类风险分别落在 Task 6（脏数据）、Task 5/9（默认值/回填）、Task 5/7/10（密码）、Task 10（DHCP 断连）、Task 1/3（品牌/SN/needs-confirm）。
- **比例**：计划以接口、测试断言和命令为主，未转录实现代码。
