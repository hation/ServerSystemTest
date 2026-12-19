# 2026-12-12 FRU GUI 问题修复设计

## 1. 背景与意图

用户反馈 FRU GUI（`h3c-bios-config/gui/src/H3CFruGui`）共 7 个使用问题。经逐项静态通读 + 运行时复现排查，已定位根因；本文档确定修复方案，经用户评审后按 Subagent-driven 流程实施，防止越改越乱。

## 2. 目标 / 非目标 / 反目标

### 目标
- 修复问题 1（扫描回填 `https://` 前缀导致登录失败）
- 修复问题 2（每个修改项逐行显示剩余可写字节）
- 修复问题 3（字段状态写正确，可改的显示「可改」）
- 修复问题 4（修改/恢复/清除登录状态的二次确认全部简化）
- 修复问题 5（「从备份恢复」直接弹恢复确认，不再要求用户找「恢复」按钮）
- 修复问题 7（窗口启动居中）

### 非目标 / 反目标
- **问题 6（备份 tab 切换后消失）本次不修**：用户已确认「无法复现就暂时不修复」。本机按默认 1280x752、800~1100 四种缩放下、以及「备份/恢复→修改→备份/恢复」「最大化后切修改」「快速反复切换」序列均未复现；`TabMain_SelectionChanged` 仅做数据同步/刷新，无动态增删 TabItem。复现条件待用户提供（屏幕分辨率/DPI/主题/复现步骤）后单独处理。
- 不改脚本对外 CLI 契约（`-Base`/`-IpmiTool`/`-Yes`/`-JsonFile` 等参数行为不变）。
- 不引入新依赖、不重构 TabControl、不做与 7 项问题无关的 UI 重构。
- 不删除用户文件；任务自建临时产物（Temp 脚本、`gui/.trae/tmp-uia/` 截图、复制到 exe 旁的 scripts/out/backups）收尾时列清单确认后再清理。

## 3. 约束

- XAML 禁止硬编码颜色，一律 `{DynamicResource ...}`（遵循 `gui/.trae/rules/handycontrol-design-system.md`）。
- 脚本由 `shared/powershell` 经 Sync 生成到 `scripts/`（libs 为生成物，`H3C-FRU.ps1` 为源码）；发布包内脚本必须含 scheme 归一化逻辑（当前工作树已具备，随本次发布打包验证）。
- 重新打包并递增版本号；更新 README / operation-manual 等文档；交付记录写 `docs/superpowers/notes/`。
- 执行方式固定：Subagent-driven development（每任务独立 subagent 实现 + 新 reviewer 复查 + 结尾整支复查）。

## 4. 逐问题根因与方案

### 问题 1：`https://10.0.0.10` 不能登录，填 `10.0.0.10` 能登录

**根因（GUI 侧）**：`MainWindow.xaml.cs` `ScanBmc_Click`（L504）把 `dlg.SelectedBase`（= discovery 结果 `base` 字段 = `https://<ip>`）**原样**填入 `HostBox.Text`，用户扫描选中 IP 后地址栏就出现 `https://10.0.0.10`。
脚本侧当前工作树已对 scheme 健壮（`H3C-FRU.ps1` `Get-NormalizedHost` 去 scheme；`H3C-Redfish-Lib.ps1` `ConvertTo-HdmBaseUrl`/`Connect-FruSession` 归一化），但 GUI 展示与传参不归一，且用户部署的旧包脚本可能不健壮。

**方案**：
- `ScanBmc_Click`：`var host = FruArgsBuilder.NormalizeHost(dlg.SelectedBase); HostBox.Text = host; RememberHost(host);`（去 `https://`/`http://`、去尾斜杠、小写；`FruArgsBuilder.NormalizeHost` 为现有共享方法）。注意：原代码 `RememberHost(dlg.SelectedBase)`（L503）会把带 scheme 的原始地址存入 `HostsStore`（`HostsStore.Add` 仅大小写去重、不归一化，builder 复查已核实），会导致之后从下拉框**重新选中**该记忆项时 scheme 再次回填。
- 归一化收口在三处：
  1. `RememberHost`（L210-216）内部入口统一 `host = FruArgsBuilder.NormalizeHost(host);`——覆盖扫描选中、回车记忆（L201）、连接流程所有写记忆路径；
  2. `ScanBmc_Click` 回填地址栏用归一化结果（L504）；
  3. `LoadHostsAndIpmi`（L128）加载记忆列表时逐项 `Select(NormalizeHost)`——覆盖旧版本已存 scheme 条目的展示。
  `FillCredentials`/`CredTarget` 本就归一化，凭据匹配不受影响。
- 发布打包时确认 `scripts/` 内脚本为当前工作树（含 scheme 归一逻辑），避免旧包失效。

**测试**：`FruArgsBuilder.NormalizeHost` 已有单元测试覆盖 scheme/尾斜杠/大小写；GUI 冒烟：扫描对话框返回 `https://ip` 时地址栏显示 `ip`、记忆列表项无 scheme；下拉重选不再回填 scheme。

### 问题 2：每个修改项显示还能写几个字节

**根因**：当前仅在 `RefreshEditState`（L919-925）对**超长改动**做全局 `OverlongHint` 汇总提示（"以下字段值超过 32 字节…"），未逐项计算剩余容量，提示不友好。

**关键事实（builder 复查核实）——字节上限按写入通道不一致**：
- `result.json.mode` = `'Ipmi'` 时（问题 3 自动启用 IPMI 后为主写入通道）：`H3C-IpmiFru.ps1` `Test-IpmiFruValue`（L127-147）为**仅 ASCII 可见字符（0x20-0x7E）+ UTF-8 ≤ 63 字节**；
- `mode` = `'RedfishBmc'`（资产标签 PATCH）：UTF-8 ≤ 32 字节（`H3C-Redfish-Lib.ps1` L3256-3258）；
- `mode` = `'Legacy'`（H3C Web /api/setfru）：32 **字符**（L3314 `$v.Length -gt 32`，中文按 1 字符计）；
- GUI 现状门禁为统一 32 UTF-8 字节（`MaxFieldBytes`，L94），对 Ipmi 通道过严（40 个 ASCII 字符也拦），对 Legacy 通道中文显示会比脚本先拒绝。

**方案（分通道计算，避免"错误数字"误导）**：
- `FieldRow`（L1063-1096）增加：
  - `int ByteLimit`：渲染时按 `FruResult.Mode` 赋值——`Ipmi` → 63；其余 → 32；
  - `bool AsciiOnly`：`Mode == 'Ipmi'` 时为 true；
  - `int RemainingBytes => ByteLimit - Encoding.UTF8.GetByteCount(NewValue)`；`NewValue` setter 变更时一并 `PropertyChanged` 通知。
- `EditGrid` 增加一列「剩余字节」（`DataGridTemplateColumn`，`1*` 宽），列头 ToolTip「一个汉字按 3 字节计；IPMI 通道仅支持 ASCII、上限 63 字节」：
  - 只读行：显示「—」（`ThirdlyTextBrush`）；
  - 可改行：`RemainingBytes >= 0` 且无非法字符 →「还可写 N 字节」（主文本色）；`RemainingBytes < 0` →「已超 N 字节」（`DangerBrush`）；`AsciiOnly && NewValue 含非 0x20-0x7E 字符` →「含非 ASCII 字符」（`DangerBrush`，脚本将拒绝）。
- 提交门禁与汇总提示改为**逐行按各自 `ByteLimit`/`AsciiOnly`** 判定（`RefreshEditState` L919-927）：Ipmi 通道 40 个 ASCII 字符不再被 GUI 误拦（与脚本对齐）；非 ASCII 与超限行均计入禁提交并保留 `OverlongHint` 汇总。
- 卡头文案「字段编辑（值超 32 字节提交将被拒绝）」→「字段编辑（剩余容量逐行显示：普通通道每字段最多 32 字节；IPMI 通道最多 63 字节且仅支持 ASCII）」。

**测试**：`FieldRow.RemainingBytes` 单元测试（UTF-8 中文多字节边界、恰好 63/64、32/33、非 ASCII 判定）；GUI 冒烟：Ipmi 模式下行显示 63 上限与 ASCII 警告，普通模式下 32 上限。

### 问题 3：字段状态写正确（可改/只读）

**根因**：
1. **判定机制本身正确**：GUI 由 `result.json.writable` → `FruResult.Writable` → `FieldRow.IsEditable` 驱动，不硬编码字段。
2. **脚本侧缺口**：此前 `RedfishStandard`/`RedfishOem` 品牌（联想/浪潮等第三方 BMC）不自动启用 IPMI 写入通道，`Get-FruWritableKeys`（`H3C-Redfish-Lib.ps1` L2822）在非 Ipmi 模式下对这些模式只返回 `asset_tag` → GUI 大量字段显示「只读」，而实际 ipmitool 可改 12 个字段。
3. **文案**：状态列用「可编辑」，与用户预期「可改」不一致。

**现状**：工作树已有未提交改动（`scripts/H3C-FRU.ps1` L261-295：`$assetOnlyFru = RedfishBmc/Standard/Oem` → 自动 `$needIpmi` 启用 ipmitool 通道；`Get-FruWritableKeys` Ipmi 模式返回除 `configuration_model` 外全部 12 字段）。该改动属 v1.13.4 开发中，**纳入本次发布一并验证交付**。

**方案**：
- `MainWindow.xaml` L226 状态列 DataTrigger：文本「可编辑」→「可改」（其余「只读」不变）。
- 保留 `result.writable` 驱动的 `IsEditable` 判定，不改判定逻辑。
- `RenderFields`（L893-896）「仅资产标签可写」提示文案改为与脚本自动启用 IPMI 逻辑一致：「当前仅资产标签可改：请确认设备已开启 IPMI over LAN、账号具备 IPMI 权限，并已指定 ipmitool（脚本会按能力自动启用 IPMI 写入通道）」。
- 脚本侧未提交改动补齐测试并随包发布（见测试策略）。

**测试**：`tests/test-fru-ipmi.ps1`、`tests/test-multibrand-fru.ps1` 已有/新增用例验证 Standard/Oem 自动启用 IPMI 后 `writable` 含 12 字段；GUI 侧按 mock `writable` 断言状态列显示「可改」。

### 问题 4：二次确认简化（全部）

**根因**：`ConfirmDialog.Show(prompt, "确认XX")` 强确认需要手输确认词（提交 L609、恢复 L796、清除登录状态 L524），用户觉得太复杂。

**决策（用户已确认）**：三处全部简化。

**方案**：
- `ConfirmDialog` 改造：删除输入框与确认词校验（`InputBox`/`RequiredText`/`_required`），改为「取消 / 确认」两按钮；**保留** `Show(string prompt, string confirmText)` 签名，`confirmText` 现用作确认按钮文本（调用处传「确认修改」「确认恢复」「确认清除」），返回 `Confirmed` 语义不变。
- 三个调用点不改代码（仅语义变化）。
- 恢复/清除虽为不可撤销操作，但按用户决策一并简化；跨主机恢复硬校验（`RestoreExec_Click` L775-783 的 `MessageBox.Show` 拦截）**保留**，那是安全护栏不是二次确认。

**测试**：对话框组件冒烟（确认/取消两键）；静态确认三处调用点仍编译通过。

### 问题 5：「从备份恢复」入口

**根因**：`RestoreEntry_Click`（L694-712）点击后切到备份/恢复页并选中条目，Growl 提示「确认无误后点「恢复」」——「恢复」按钮在页面下方 `RestoreExecBtn`，用户看不到。

**决策（用户已确认）**：直接弹恢复确认。

**方案**：
- 从 `RestoreExec_Click`（L764-813）抽出恢复执行核心为 `private void ExecuteRestore(BackupEntry entry)`：`TryCollectConnection` → 跨主机校验（保留硬拦截）→ 镜像需 IPMI 校验 → `ConfirmDialog.Show`（恢复确认）→ 构造 args 并 `RunTask`。`RestoreExec_Click` 保留「未选中则提示」+ 调 `ExecuteRestore(_selectedBackup)`。
- `RestoreEntry_Click`：切页（`TabMain.SelectedIndex = 2`）→ 定位 `_lastBackupFile` 条目 → 选中 + `ScrollIntoView` → 直接调 `ExecuteRestore(entry)`（唯一一次确认来自 `ExecuteRestore` 内）。定位失败时仍 Growl 提示。
- 备份/恢复页「恢复」按钮 `RestoreExecBtn` 保留，点选条目后仍可手动恢复（行为不变）。

**测试**：GUI 冒烟：修改页点「从备份恢复」→ 自动切页 + 直接弹恢复确认；确认后执行恢复。

### 问题 6：备份 tab 切换后消失 —— 本次不修

按用户指示暂不修复（复现条件不足）。记录在案：本机多种窗口尺寸与切换序列均未复现；`TabMain_SelectionChanged` 仅同步数据。待用户提供运行环境（分辨率/DPI/主题/是否最大化/复现步骤）后另立任务。

### 问题 7：窗口启动居中

**根因**：`OnLoaded`（L115-117）→ `FitToScreen`（L1041-1055）在 `GetDpiForWindow(hwnd)` 返回 0 时直接 `return`（不设置 `Left/Top`）；`MainWindow.xaml` 根元素未设 `WindowStartupLocation`。运行时实测：主窗口启动 `rect=(0,0)` 1280x752（左上角），证明问题存在。

**方案**：
- `MainWindow.xaml` 根 `hc:Window` 增加 `WindowStartupLocation="CenterScreen"`。
- `FitToScreen` 保留（屏幕过大时按 WorkArea 收窄 + 居中），`dpi==0` 分支不再处理（`CenterScreen` 兜底）。

**测试**：启动后主窗口 `Left/Top` 不再为 0，位于屏幕中央区域（UIA 断言窗口 rect 中心点接近屏幕中心）。

## 5. 测试策略

- **脚本侧**：运行既有 Pester 用例集（`tests/test-fru-ipmi.ps1`、`tests/test-multibrand-fru.ps1` 等，含工作树未提交的 Standard/Oem 自动启用 IPMI 用例），全部通过。
- **GUI 侧**：`dotnet build`（0 警告 0 错误）+ 手动/UIA 冒烟覆盖 6 项修复点（扫描回填去前缀、剩余字节列、可改状态、确认简化、恢复直连确认、窗口居中）。
- 不触碰真实 BMC 写入；涉及写入的验证全部走 mock/离线（无真机写 FRU）。

## 6. 交付

- 版本：`gui/VERSION` 当前工作树为 `1.13.4`（未提交）→ **本次发布 `1.14.0`**（决策：作为独立修复批次，避免与 v1.13.4 半成品混淆）。
- 重新打包（win-x64 自包含单文件），产出两个 zip（不带版本号 + 带版本号），更新 README.md / operation-manual.md 中版本与行为描述。
- 交付记录写 `docs/superpowers/notes/2026-12-12-fru-gui-fixes.md`。

## 7. 实施拆分（Subagent-driven）

按「独立任务 + 新 reviewer 复查 + 结尾整支复查」执行；每任务含实现 + 测试验证：

1. **T1 问题 1 + 7**：扫描回填去 scheme；窗口启动居中（均为 GUI 小改，构建 + UIA 冒烟）。
2. **T2 问题 2**：`FieldRow.RemainingBytes` + EditGrid 新列（含字节计算单测 + GUI 冒烟）。
3. **T3 问题 3**：状态列「可改」文案 + 仅资产标签提示文案；脚本侧未提交改动（Standard/Oem 自动启用 IPMI）随包验证（跑 tests 用例）。
4. **T4 问题 4**：ConfirmDialog 简化为是/否两键（组件冒烟 + 调用点静态检查）。
5. **T5 问题 5**：抽出 `ExecuteRestore` + `RestoreEntry_Click` 直连确认（GUI 冒烟）。
6. **T6 收尾整支复查 + 打包发布**：整支 reviewer 复查全部 diff；打包 1.14.0 两个 zip；更新文档；交付记录。

## 8. 留给执行者的决定

- 剩余字节列在「状态」列内合并显示 vs 独立新增列：本文档定**独立新增列**（信息密度更高、改动局部化）。
- 确认按钮文本沿用调用点现有参数（「确认修改」「确认恢复」「确认清除」），不改调用代码。
- 问题 6 的后续复现信息采集入口保留（不在本次实施）。

## 9. Builder 复查记录与裁定

设计稿经独立 builder 复查（对照源码），确认其余描述与工作树一致，仅两处需补强，已裁定并入设计：

1. **字节上限按通道不一致**（见 §4 问题 2「关键事实」）——裁定：`FieldRow` 接收 `FruResult.Mode` 做分通道计算（Ipmi 63 字节 + ASCII 判定 / 其余 32 字节），提交门禁同步改为逐行判定。理由：问题 3 已把 IPMI 变为主要写入通道，统一 32 会交付错误数字（ASCII 可写 63、中文脚本拒绝但列上显示有剩余）。
2. **记忆列表存了带 scheme 的原始地址**（`HostsStore.Add` 仅大小写去重）——裁定：`RememberHost` 入口归一化 + `LoadHostsAndIpmi` 加载时归一化 + 扫描回填用归一化值，三处收口（见 §4 问题 1）。理由：仅改回填一行会导致下拉重选时 scheme 复现，旧包场景登录仍失败。

其余 builder 未提出的问题均为执行细节，由执行者按本设计自行处理。
