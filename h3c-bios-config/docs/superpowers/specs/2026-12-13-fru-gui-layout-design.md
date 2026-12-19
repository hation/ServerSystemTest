# FRU GUI 消除嵌套滚动与操作栏常驻 设计

- 日期：2026-12-13
- 状态：待实施
- 工程：`h3c-bios-config/gui/src/H3CFruGui`
- 基线：1.15.1（已部署 `C:\h3c-fru-gui`）
- 用户已确认：方案=「固定布局，操作栏常驻」；修改页「改动明细/提交结果」=「底部合为一个可折叠区」。
- 用户附加要求（硬约束）：**不能有内容被遮盖**；若只是把内容藏起来，这个优化没有意义。

## 1. 现象与实测结构

三个 Tab 均为双层滚动：Tab 内是外层 `ScrollViewer`（整页滚动），卡片里的 `DataGrid` 各自定高并内部滚动。

- 查看页：外层 ScrollViewer + 卡片 `Height="420"` 包 `FieldGrid`。
- 修改页（自上而下，总高约 1000px）：动作卡（重新加载/提交修改/从备份恢复）→ 字段编辑卡（`EditGrid Height=340`）→ 改动明细卡（`DiffGrid Height=150`）→ 提交结果卡（`WrittenGrid Height=130`）。
- 备份/恢复页：备份列表卡（`BackupGrid Height=220`）→ 恢复动作卡 → 恢复结果卡（`RestoreGrid Height=150`）→ 凭据管理卡。

窗口 `Width=1180 Height=800`，无 `MinWidth/MinHeight`；用户机器实测窗口被工作区钳到约 `1180×704`。扣除标题栏、状态栏、连接参数卡、IPMI 卡、Tab 头与边距后，**Tab 内容区仅约 300px**。因此在修改页滚到字段表下方后，「提交修改」已滚出视野；且列表内滚动与整页滚动叠加，操作易错。

## 2. 目标与非目标

### 目标
1. 三个页面都**只有一层滚动**（仅列表内部滚动），整页不再滚动。
2. 主操作按钮（提交修改 / 重新加载 / 恢复 / 刷新列表）**始终可见**，不需要先滚回页顶。
3. 任何内容都**不被裁切、不被遮挡、不被静默隐藏**：所有卡片、按钮、表头完整可见；列表可滚动到最后一行；聚合区（改动明细/提交结果/恢复结果）通过**显式标题与计数**折叠，不藏信息。
4. 窗口缩小到允许的最小尺寸时依然成立（用 `MinWidth/MinHeight` + 列表 `MinHeight` 保证）。

### 非目标
- 不改业务逻辑、脚本、CLI、结果文件结构；不动共享弹窗。
- 不隐藏连接参数、IPMI 配置、凭据管理等设置项（保持可见，不做折叠）。
- 不改视觉主题/配色，不引入新依赖。

## 3. 设计

### 3.1 全局：去掉外层滚动，固定三段式

三个 Tab 的根元素由 `ScrollViewer → Grid` 改为 `Grid`：
- 行 0：操作/状态区（`Auto`）。
- 行 1：列表区（`*`，`MinHeight="120"`，内部 `DataGrid` 自带滚动）。
- 行 2：辅助/结果区（`Auto` 或可折叠，折叠时只留一行标题）。

窗口加 `MinWidth="1000" MinHeight="680"`（`FitToScreen` 已按 `MinWidth/MinHeight` 钳制，逻辑无需改）。
这样最低尺寸下：连接区 + Tab 头 + 操作区 + 列表 MinHeight(120) + 折叠标题 + 状态栏 ≈ 660px，仍能完整显示，不裁切。

### 3.2 查看页

单个 `hc:Card Header="FRU 字段"` 填满 Tab（去掉 `Height="420"` 与外层滚动）：
- 行 0（Auto）：状态徽章 + `MetaText`。
- 行 1（*）：`FieldGrid` + `EmptyFieldHint` 叠加。
字段多时只滚列表；卡片与徽章始终可见。

### 3.3 修改页

- 行 0（Auto）动作卡（常驻）：`重新加载` / `提交修改` / `从备份恢复` + 可编辑字段数 + **改动计数与明细开关**（`TextBlock x:Name="DiffSummaryText"` 显示「改动 N 项」，`ToggleButton x:Name="DiffToggleBtn"` 显示「展开明细/收起明细」）。
- 行 1（*，MinHeight=140）字段编辑卡：`EditGrid` 填满（去掉 `Height="340"`），`OverlongHint` 在其上方 Auto。
- 行 2（Auto）**可折叠明细区** `Expander x:Name="DiffExpander"`，`IsExpanded="False"`：
  - 头部文字动态显示「改动明细 / 提交结果（N 项）」；
  - 内容为一个两页签 `hc:TabControl x:Name="DiffTab"`：页签「改动明细」放 `DiffGrid`（`*`，MinHeight=110）；页签「提交结果」放 `WrittenGrid`（`*`，MinHeight=110）+ `SkippedTagHint`。
  - 行为：
    - 首次产生改动时，动作卡的「改动 N 项」即时更新，`Expander` 保持用户当前选择（不强制弹出，避免挤压编辑区）；
    - 用户点「展开明细」→ 展开并定位到「改动明细」页签；
    - **提交成功/失败/无改动**后自动展开并切到「提交结果」页签（让用户不用找结果）；用户可随时收起。
- 行高竞争处理：明细区展开时，字段编辑区按 `MinHeight=140` 让位，其余空间由 `*` 分配；窗口过矮时由 `MinHeight` 与窗口 `MinHeight` 保证不裁切。

> 与用户所选项的差异（Ruling，需在 notes 记录）：明细区**默认收起**而非默认展开。原因：用户实际窗口约 704px，Tab 内容区约 300px，默认展开会把字段表压到 2-3 行，反而更难编辑；收起后动作卡上始终有「改动 N 项」与「展开明细」两个显式入口，信息没有被藏起来。提交后自动展开，符合“结果要看得到”。

### 3.4 备份/恢复页

- 行 0（*，MinHeight=140）备份列表卡：`BackupGrid` 填满（去掉 `Height="220"`）+ `RefreshBackupBtn` + `BackupCountText` + `EmptyBackupHint`。
- 行 1（Auto）恢复动作卡：选中说明 `RestoreSelText` + `RestoreExecBtn`。
- 行 2（Auto）可折叠 `Expander x:Name="RestoreResultExpander"`（默认收起）：头部「恢复结果（回读校验）」，内容 = 徽章 + `RestoreResultMeta` + `RestoreGrid`（`*`，MinHeight=110）+ `EmptyRestoreHint`；恢复结束（成功/失败/无改动）自动展开。
- 行 3（Auto）凭据管理卡：保持可见，压缩为单行 + 说明（不改功能）。

### 3.5 代码改动（MainWindow.xaml.cs）

- `RefreshEditState()` 末尾更新 `DiffSummaryText.Text = $"改动 {_diffs.Count} 项"` 与 `DiffToggleBtn` 可用性/文案；
- 新增 `DiffToggle_Click`：切换 `DiffExpander.IsExpanded`，展开时 `DiffTab.SelectedIndex = 0`；
- `ParseSetResult` 三个分支（passed/noop/失败）末尾：`DiffExpander.IsExpanded = true; DiffTab.SelectedIndex = 1;`；
- `ParseRestoreResult` 各结束分支：`RestoreResultExpander.IsExpanded = true;`；
- 恢复/提交后 `DiffSummaryText` 依据 `_diffs` 归零自动变「改动 0 项」。
- 不改 `FitToScreen`（已按 MinWidth/MinHeight 钳制）。

## 4. 验收（必须可量化，防止“看起来没被遮住”）

UIA（桩脚本，不连真机）在 **1180×704** 与 **1180×800** 两种窗口高度下，对三个 Tab 逐项断言：

1. **无整页滚动**：每个 Tab 内不存在可用的外层 `ScrollViewer`（UIA 的 ScrollPattern 只应出现在 `DataGrid`/`TextBox` 上）。
2. **操作可见**：`LoadEditBtn`、`SubmitEditBtn`、`RestoreExecBtn`、`RefreshBackupBtn`、`DiffToggleBtn` 的 `IsOffscreen == false`，且其 `BoundingRectangle` 完全落在窗口客户区内（不越过状态栏上沿、不超出左右边界）。
3. **无裁切**：三个 Tab 中每个 `hc:Card` / 表头的 `BoundingRectangle` 都完整位于客户区内；不存在“底部被窗口截断”的卡片。
4. **列表可达末行**：`FieldGrid` / `EditGrid` / `BackupGrid` / `DiffGrid` / `WrittenGrid` / `RestoreGrid` 用 ScrollPattern 能滚到 `VerticalScrollPercent=100`；滚动后首行与末行值可读（桩数据 ≥ 13 行）。
5. **聚合区行为**：改一个值 → 「改动 1 项」出现；展开明细 → 「改动明细」页签可见；提交成功 → 自动展开且停在「提交结果」页签；收起后动作卡与字段表仍完整可见。
6. **原有功能不回归**：沿用上一轮 13 项断言（状态列=可改、提交后修改页/查看页=新值、本机IP 仅以太网卡等）。

打包发布：版本 1.16.0，干净 HEAD 打包，部署 `C:\h3c-fru-gui`（保留 `backups\`、`out\`），更新使用手册与 notes。

## 5. 风险

- **矮窗口下的空间竞争**：用 `MinHeight`（窗口 680 / 列表 120 / 明细 110）与“明细默认收起”控制；验收用 704 高度实测覆盖。
- **HandyControl `Expander`/`TabControl` 的 UIA 可达性**：若 UIA 读不到折叠内容，改用 `ToggleButton + Grid.Visibility`（等价实现），验收标准不变。
- **布局重构触及三个页面**：UIA 断言覆盖按钮可见、列表末行可达、聚合区行为，避免“改完更难用”。
