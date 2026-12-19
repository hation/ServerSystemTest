# FRU GUI 消除嵌套滚动与操作栏常驻 实施计划（1.16.0）

- 计划日期：2026-12-13
- 对应设计：[2026-12-13-fru-gui-layout-design.md](../specs/2026-12-13-fru-gui-layout-design.md)
- 执行方式：Subagent-Driven Development（每任务独立实现者 + 新 reviewer，结尾整支复查）
- 硬约束：**不能有内容被裁切/遮挡/静默隐藏**；三个页面只剩列表内部滚动。

## 全局约束

- 只改 `h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml` 与 `MainWindow.xaml.cs`（Task 3 另含 VERSION/docs/notes）。
- XAML 只用 `{DynamicResource ...}` / `{StaticResource ...}`，不写硬编码颜色；不引入新 NuGet。
- 不改脚本 CLI、结果文件结构、业务逻辑；不改 `FitToScreen`。
- 工作树有并行脏文件：**只 `git add` 列出的文件**，禁止 `git add -A`；不 push。
- PS 5.1：`.ps1`（如 UIA 脚本）含中文必须 UTF-8 带 BOM。

## 已知现状（实施前先读）

- 三个 Tab 根元素都是 `ScrollViewer`；卡片内 `DataGrid` 定高：`FieldGrid` 在 `Height=420` 卡内、`EditGrid=340`、`DiffGrid=150`、`WrittenGrid=130`、`BackupGrid=220`、`RestoreGrid=150`。
- 窗口无 `MinWidth/MinHeight`；用户窗口实际约 1180×704，Tab 内容区约 300px。
- 1.15.1 的 UIA 验收脚本：`.superpowers/sdd/2026-12-13-fru-gui-optimizations/uia/drive-release.ps1` + `stub-H3C-FRU.ps1`（13 项断言，UTF-8 BOM）。

---

## Task 1：修改页重排（动作栏常驻 + 字段区自适应 + 底部可折叠明细）

**Files:** `MainWindow.xaml`、`MainWindow.xaml.cs`

- [ ] **Step 1**：把「修改」Tab 的根 `ScrollViewer` 换成 `Grid`，三行：动作卡（Auto）/ 字段编辑卡（`*`，`MinHeight="140"`）/ `Expander x:Name="DiffExpander"`（Auto，`IsExpanded="False"`）。
- [ ] **Step 2**：动作卡内新增 `TextBlock x:Name="DiffSummaryText"`（「改动 N 项」）与 `Button x:Name="DiffToggleBtn"`（「展开明细/收起明细」，`Click="DiffToggle_Click"`）；保留原三个按钮与提示文案。
- [ ] **Step 3**：`EditGrid` 去掉 `Height="340"`，在字段编辑卡内 `*` 行填满；`OverlongHint` 保持 Auto。
- [ ] **Step 4**：`DiffExpander` 内容 = `hc:TabControl x:Name="DiffTab"` 两个页签：「改动明细」放 `DiffGrid`（去掉定高，`*`，MinHeight 110）、「提交结果」放 `SkippedTagHint` + `WrittenGrid`（去掉定高，`*`，MinHeight 110）。`EmptyDiffHint` / `EmptyWrittenHint` 若存在需保留并随 ItemsSource 显隐。
- [ ] **Step 5**：代码：
  - `RefreshEditState()` 末尾同步 `DiffSummaryText.Text = $"改动 {_diffs.Count} 项"`、`DiffToggleBtn.IsEnabled = _diffs.Count > 0`、`DiffToggleBtn.Content = DiffExpander.IsExpanded ? "收起明细" : "展开明细"`；
  - 新增 `DiffToggle_Click(object, RoutedEventArgs)`：切换 `DiffExpander.IsExpanded`；展开时 `DiffTab.SelectedIndex = 0`；更新按钮文案；
  - `ParseSetResult` 的 passed / noop / 失败三个收尾处：`DiffExpander.IsExpanded = true; DiffTab.SelectedIndex = 1;`（失败分支若原逻辑不显示结果卡，仍展开并显示「提交结果」页签的实际内容，不伪造内容）。
- [ ] **Step 6**：构建 `dotnet build h3c-bios-config/gui/src/H3CFruGui/H3CFruGui.csproj -c Debug`（0 错误）+ 单测全绿；提交 `feat(fru-gui): 修改页操作栏常驻并合并底部明细区`。

---

## Task 2：查看页与备份/恢复页重排 + 窗口最小尺寸

**Files:** `MainWindow.xaml`

- [ ] **Step 1**：`hc:Window` 增加 `MinWidth="1000" MinHeight="680"`。
- [ ] **Step 2**：查看页：去掉外层 `ScrollViewer` 与卡片 `Height="420"`；`FieldGrid` 在卡片内 `*` 填满，`EmptyFieldHint` 叠加不变。
- [ ] **Step 3**：备份/恢复页：去掉外层 `ScrollViewer`，`Grid` 四行：备份列表卡（`*`，`MinHeight="140"`，`BackupGrid` 去掉定高）/ 恢复动作卡（Auto）/ `Expander x:Name="RestoreResultExpander"`（Auto，默认收起；内容 = 徽章 + `RestoreResultMeta` + `RestoreGrid`（`*`，MinHeight 110）+ `EmptyRestoreHint`）/ 凭据管理卡（Auto，文案保持）。
- [ ] **Step 4**：代码：`ParseRestoreResult` 各结束分支末尾 `RestoreResultExpander.IsExpanded = true;`（成功/失败/无改动都展开，让结果可见）。
- [ ] **Step 5**：构建 + 单测全绿；提交 `feat(fru-gui): 查看与备份页去嵌套滚动，恢复结果可折叠`。

---

## Task 3：UIA 多尺寸验收 + 1.16.0 打包部署 + 文档

**Files:** `h3c-bios-config/gui/VERSION`、`h3c-bios-config/docs/使用手册-命令版.md`、`h3c-bios-config/docs/superpowers/notes/2026-12-13-fru-gui-layout.md`（新增）、UIA 脚本（放 SDD 工作区，不入库）

- [ ] **Step 1**：把上一轮 `drive-release.ps1` 复制到本计划 SDD 工作区 `uia/`，扩展断言：
  - 窗口高度分别设为 704 与 800（`SetWindowPos`）；
  - 逐 Tab 断言：无外层 ScrollViewer；`LoadEditBtn/SubmitEditBtn/DiffToggleBtn/RestoreExecBtn/RefreshBackupBtn` 的 `IsOffscreen=false` 且 `BoundingRectangle` 完全在客户区内；每个 Card/表头矩形完整可见；
  - 每个 `DataGrid` 用 ScrollPattern 滚到 100% 后末行可读；
  - 聚合区：改动计数出现 → 展开明细 → 提交后自动展开并停在「提交结果」页签；
  - 沿用原 13 项功能断言。
- [ ] **Step 2**：用 Debug 构建跑上述验收，保存 `uia/layout-acceptance.log` 与截图（含 704 高度下修改页整页截图）。失败则修布局后重跑。
- [ ] **Step 3**：`VERSION` → 1.16.0；更新使用手册（三个页面不再整页滚动、操作栏常驻、改动明细/恢复结果可折叠）；写 notes（含“明细默认收起”的 Ruling 与理由）。
- [ ] **Step 4**：提交 `release(fru-gui): v1.16.0 —— 去嵌套滚动与操作栏常驻`；从干净 HEAD worktree 打包 FRU 与 Config，回拷 dist。
- [ ] **Step 5**：对打包产物再跑一次 UIA（两种高度）；部署 `C:\h3c-fru-gui`（保留 `backups\`、`out\`），记录前后版本/时间戳。

---

## 验收总表

| 要求 | 断言 | 证据 |
| --- | --- | --- |
| 只有一层滚动 | 每个 Tab 无外层 ScrollViewer；列表可滚到 100% | UIA + 截图 |
| 操作栏常驻 | 提交/加载/恢复/明细开关始终可见且不越界 | UIA 矩形断言 |
| 无内容被遮/裁 | 所有卡片、表头矩形完整在客户区内（704/800 两档） | UIA |
| 聚合区不藏信息 | 改动 N 项可见；提交后自动展开到提交结果 | UIA |
| 不回归 | 上一轮 13 项功能断言 | UIA |
| 交付 | 1.16.0 已打包部署 | VERSION/时间戳 |
