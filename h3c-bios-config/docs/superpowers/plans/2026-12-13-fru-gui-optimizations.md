# FRU GUI 三处体验优化 实施计划（v1.15.0）

- 计划日期：2026-12-13
- 对应设计：[2026-12-13-fru-gui-optimizations-design.md](../specs/2026-12-13-fru-gui-optimizations-design.md)
- 执行方式：Subagent-Driven Development（每任务独立实现者 + 新 reviewer，结尾整支复查）

## 全局约束

- PowerShell 5.1：禁 `??` / 三元 / `-Parallel`；`.ps1` 含中文时文件必须 UTF-8 **带 BOM**（PS 5.1 无 BOM 会按 ANSI 解析）。
- XAML 不出现硬编码颜色，只用 `{DynamicResource ...}` / `{StaticResource ...}`。
- 不引入新 NuGet 包；不改 `H3C-FRU.ps1` / `H3C-Redfish-Lib.ps1` 的 CLI 契约与 result.json 结构。
- 工作树有大量并行计划的未提交改动：**只 `git add` 本任务列出的具体文件**，禁止 `git add -A` / `git commit -am`。
- 不 push 远程；不删除用户数据（`C:\h3c-fru-gui\backups`、`out` 保留）。
- 打包必须从**干净的 HEAD 临时 worktree** 构建，产物回拷 `dist/`（避免工作树并行改动混入）。

## 关键事实（已在设计文档核实）

- 修改页「状态」列：`MainWindow.xaml` 里 `TextBlock` 的本地 `Text="只读"` 压过 `Style` 触发器，导致全部显示只读。
- 提交成功：`ParseSetResult` 只刷新修改页（`RenderFields`）与快照记录，**没有重绘查看页** `FieldGrid`。
- `ethernetOnly` 能力已在工作树 `shared/gui/**` 实现但未提交；`aoto-dev-ops` 已用 `ethernetOnly: true`。

---

## Task 1：以太网过滤能力落库 + 两个壳传参（R3）

**Files:**
- Add（原样提交工作树内容）：`shared/gui/ServerTools.Gui.Core/LocalIpConfig.cs`、`shared/gui/ServerTools.Gui.Wpf/LocalIpDialog.xaml.cs`
- Modify：`h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml.cs`（`LocalIp_Click`）
- Modify：`h3c-bios-config/gui/src/H3CConfigGui/LoginWindow.xaml.cs`（`LocalIp_Click`）
- 禁止改动：`shared/gui/ServerTools.Gui.Core/LocalSubnetProvider.cs`、`aoto-dev-ops/**`、`h3c-bios-config/scripts/H3C-Config.ps1` 等其它脏文件

- [ ] **Step 1：确认共享能力可编译**
  `dotnet build h3c-bios-config/gui/src/H3CFruGui/H3CFruGui.csproj -c Debug` 与
  `dotnet build h3c-bios-config/gui/src/H3CConfigGui/H3CConfigGui.csproj -c Debug` 均 0 错误。

- [ ] **Step 2：FRU 壳传参**
  `LocalIp_Click` 中把调用改为 `LocalIpDialog.Show(this, HostBox.Text?.Trim() ?? "", ScriptPaths.AppDataDir, ethernetOnly: true)`，
  保留“应用成功且拿到新 IP 时回填 `HostBox.Text`”的现有行为。

- [ ] **Step 3：Config 壳传参**
  `LoginWindow.LocalIp_Click` 同样加 `ethernetOnly: true`，保留新 IP 回填。

- [ ] **Step 4：验证只有这两处调用缺省 false**
  `rg -n "LocalIpDialog\.Show" -g "*.cs"` 结果：`aoto-dev-ops` 为 `ethernetOnly: true`，本两处也为 `true`，无遗漏。

- [ ] **Step 5：提交（仅这四个文件）**
  `git add shared/gui/ServerTools.Gui.Core/LocalIpConfig.cs shared/gui/ServerTools.Gui.Wpf/LocalIpDialog.xaml.cs h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml.cs h3c-bios-config/gui/src/H3CConfigGui/LoginWindow.xaml.cs`
  提交信息：`feat(shared-gui): 设置本机IP 仅展示以太网卡并回填新地址（FRU/Config 多端一致）`

- [ ] **Step 6：测试**
  `dotnet test h3c-bios-config/gui/tests/H3CFruGui.Tests/H3CFruGui.Tests.csproj` 全绿；
  `dotnet test aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/AotoDevOpsGui.Tests.csproj` 全绿（共享组件回归）。

---

## Task 2：修改页「状态」列显示正确的只读/可改（R2）

**Files:**
- Modify：`h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml`（状态列，约 L242-260）

- [ ] **Step 1：改样式驱动**
  删除 `TextBlock` 上的本地 `Text="只读"`；在 `Style` 中加 `<Setter Property="Text" Value="只读"/>`；
  `DataTrigger Binding="{Binding IsEditable}" Value="True"` 内保留 `Text=可改` + `Foreground={DynamicResource SuccessBrush}`。
  默认前景色仍为 `{DynamicResource ThirdlyTextBrush}`。

- [ ] **Step 2：全仓排查同类本地值覆盖**
  `rg -n 'Text="只读"' h3c-bios-config/gui/src`：确认没有第二处同类写法（有则按同一方式修正）。

- [ ] **Step 3：编译**
  `dotnet build h3c-bios-config/gui/src/H3CFruGui/H3CFruGui.csproj -c Debug` 0 错误 0 警告新增。

- [ ] **Step 4：提交**
  提交信息：`fix(fru-gui): 修改页状态列按可写能力显示可改/只读`

---

## Task 3：提交成功后同步查看页 + 修改页刷新加固（R1）

**Files:**
- Modify：`h3c-bios-config/gui/src/H3CFruGui/MainWindow.xaml.cs`（`ParseShowResult` / `ParseSetResult`）

- [ ] **Step 1：抽出查看页渲染**
  新增 `private void RenderViewPage(FruResult result)`：设置 `FieldGrid.ItemsSource = result.Fields`、
  `EmptyFieldHint.Visibility`、`MetaText`（品牌/认证模式/修改工具/设备号，文案与 `ParseShowResult` 现有拼法一致）、
  `Status = "Success"`、`StatusBadge.Text = "已连接"`。

- [ ] **Step 2：`ParseShowResult` 复用**
  成功分支改为 `RenderViewPage(result); Growl.Success(...); StoreViewSnapshot(result);`，行为与文案不变。

- [ ] **Step 3：`ParseSetResult` 成功分支同步查看页**
  - `RenderFields(result)` 加前置条件 `result.Fields.Count > 0`；否则保留现有行，并在 `EditResultMeta` 文本后追加
    `（回读未返回字段，可点「重新加载」刷新）`。
  - `UpdateViewSnapshot(result);` 之后调用 `RenderViewPage(result);`。
  - `AppendLog("修改页与查看页已同步为写入后的最新值。");`（放在两页刷新之后）。
  - `failed` / `noop` 分支保持原样，不碰查看页。

- [ ] **Step 4：编译 + 单测**
  `dotnet build` 0 错误；`dotnet test h3c-bios-config/gui/tests/H3CFruGui.Tests/H3CFruGui.Tests.csproj` 全绿。

- [ ] **Step 5：提交**
  提交信息：`fix(fru-gui): 提交成功后同步刷新查看页，并在回读缺字段时保留编辑行`

---

## Task 4：版本、UIA 验收、打包、部署、文档（收尾）

**Files:**
- Modify：`h3c-bios-config/VERSION`（1.14.0 → 1.15.0）
- Modify：`h3c-bios-config/docs/使用手册-详细讲解版.md`（若其中描述「设置本机IP」网卡列表/提交后刷新，则更新）
- Add：`h3c-bios-config/docs/superpowers/notes/2026-12-13-fru-gui-optimizations.md`
- 产物：`h3c-bios-config/dist/h3c-fru-gui-v1.15.0.zip`、`h3c-bios-config/dist/h3c-fru-gui/`

- [ ] **Step 1：UIA 受控验收（桩脚本，不连真机）**
  以现有复现脚本为蓝本（`_nm_test/fru-repro/drive.ps1`，已含 5 项断言），把新构建产物放进临时复现目录，
  用桩 `scripts/H3C-FRU.ps1` 跑「查看页连接 → 修改页加载 → 改值 → 提交 → 确认 → 回看两页」。
  期望 5/5 通过（状态列=可改、修改页当前值=新值、查看页值=新值、徽章=校验通过、连接基线）。
  脚本与输出截图存 `.superpowers/sdd/2026-12-13-fru-gui-optimizations/uia/`。

- [ ] **Step 2：「设置本机IP」以太网过滤冒烟**
  在本机（有无线网卡时）打开弹窗，UIA 读取 `AdapterBox` 下拉项文本，断言不含 `Wi-Fi` / `WLAN` / `vEthernet` / `Hyper-V`。
  若本机无无线/虚拟网卡，记录“无法区分”并保留 Code Review 证据（`LocalIpConfig.IsEthernetAdapter` 逻辑）。

- [ ] **Step 3：版本与打包**
  `VERSION` 改 `1.15.0`；按 `gui/pack-gui.ps1` 从干净 HEAD worktree 构建，
  产出 `dist/h3c-fru-gui-v1.15.0.zip` 与 `dist/h3c-fru-gui/`，校验 zip 内 `VERSION` 与 exe 时间戳。

- [ ] **Step 4：部署覆盖 `C:\h3c-fru-gui`**
  覆盖 `H3C-FRU-Gui.exe`、`VERSION`、`scripts\*`、`tools\*`；**保留** `backups\`、`out\`；
  记录部署前后 exe 版本、时间戳与保留目录清单。

- [ ] **Step 5：文档**
  更新使用手册相关段落（状态列语义、提交后两页自动同步、设置本机IP 仅以太网卡）；
  写 notes（证据、根因、改动、验收输出、遗留）。

- [ ] **Step 6：提交**
  提交信息：`release(fru-gui): v1.15.0 —— 提交后双页同步、状态列修正、本机IP仅以太网卡`

---

## 验收总表

| 需求 | 断言 | 证据 |
| --- | --- | --- |
| R1 | 提交成功后查看页与修改页均为写入后值 | UIA 5/5 + 运行日志“已同步” |
| R1 | 回读缺字段时不清空修改页 | 代码走查 + 单测/评审 |
| R2 | 可写字段状态列=可改，只读字段=只读 | UIA + 截图 |
| R3 | 三端「设置本机IP」仅以太网卡 | UIA 下拉项断言 + 代码走查 |
| 构建 | 两个 GUI 与共享组件、单测全绿 | dotnet build/test 输出 |
| 交付 | 1.15.0 已打包并部署到 `C:\h3c-fru-gui` | 版本/时间戳/清单 |
