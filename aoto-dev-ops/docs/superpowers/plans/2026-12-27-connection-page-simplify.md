# 连接页精简与品牌迁移 实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 精简「连接」页为「BMC 凭据 + 一键环境处理」：只留 BMC 用户名/口令/记住密码与「自动探测/环境检查/保存设置」按钮；CLI 路径、PowerShell 路径、输出目录、凭据文件收进默认折叠的「高级设置」；品牌下拉从连接页移入「发现」页并真正参与 discover 的品牌过滤。

**Architecture:** 纯 GUI 层重组（ConnectionView/DiscoverView 的 XAML 与代码后置），不碰 Core、不改 CLI 契约——`CliArgBuilder.BuildDiscover` 与 `BatchCliClient.DiscoverAsync` 原样保留（`-Brands` 仍是可选参数，现有单测继续验证其语义）。连接页删除品牌相关代码；发现页新增品牌 ComboBox，选中值继续持久化到已有的 `AppSettings.LastSelectedBrand`（该字段现状是「只存不用」，本次接入发现扫描，给字段补上真实消费方，同时保持「所有品牌=不传 `-Brands`」的现有运行时行为）。

**Tech Stack:** WPF (.NET 8, net8.0-windows) + HandyControl；折叠区沿用 PlanView.xaml:140 现有的 `<Expander Header="高级设置" IsExpanded="False">` 模式。零新增依赖。

**Spec:** 无独立 spec 文档。需求来源＝2026-12-27 用户提问「连接页面为什么要搞这么多填的项目，是否一定要手动配置、是否可以精简」并经 AskUserQuestion 确认的方案：① 连接页只留 BMC 用户名/口令/记住密码 + 自动探测/环境检查按钮；② CLI 路径/PowerShell 路径/输出目录/凭据文件收进「高级」折叠区；③ 品牌下拉（BrandCombo）移入「发现」页。

## Global Constraints

- 不修改：`shared/gui/**`、`vendor/**`、`.worktrees/**`、`tools\dev\deploy.ps1`、`CliArgBuilder.cs`、`BatchCliClient.cs`、`AppSettings.cs`、`BrandRegistry.cs`。
- 零新增依赖（NuGet/程序），离线可交付。
- 不提交 git；开发期不递增 VERSION、不运行 `pack*.ps1` / `deploy.ps1`。
- 口令安全底线不变：口令只存在于 PasswordBox 与内存 `AppState.Secret`；`settings.json` 无口令字段；连接页口令相关逻辑（`FileCredentialStore` / `LoginPreferencesStore` / `SyncRememberedSecret`）原样保留，仅动布局。
- discover 的 `-Brands` 语义保留：`AllBrands`（不传）→ CLI 全品牌探测；指定品牌 → 传单个 id（`brands: new[]{id}`）。
- 保留的控件名与事件处理器名尽量不动（只移位置/归属）；新增代码注释用中文。

## Review Focus

1. **已存 `LastSelectedBrand` 的旧数据**（旧连接页 Initialize 曾把默认 H3C 回填并可能被持久化，AppSettingsStore 会 Clean 非空值）：发现页「品牌」下拉默认应为「所有品牌」；仅当 `LastSelectedBrand` 非空且 `state.Brands.Find(...)` 命中时才预选该品牌。若预选具体品牌，首次扫描只探测该品牌（比现状少），Review 时须确认此行为符合预期并在 UI 提示文案中可见。
2. **扫描中禁用品牌下拉**：`SetBusy` 的 enabled 控件组必须加入 `BrandCombo`（现状该组枚举了 Ranges/Ports/Timeout/各按钮，漏加会导致扫描中改品牌、扫描参数与显示不一致）。
3. **「自动探测」按钮在 CLI 路径折叠进高级区后仍可用**：`OnDetectCliClick` 只读写 `CliPathBox.Text`（控件在可视树即可，无需展开），行为不变。
4. **折叠区控件仍参与数据流**：`Initialize` 回填、`SyncSettingsFromInputs`、浏览按钮持久化逻辑全部保留，只改容器归属；环境检查（`RunCheck`）不受折叠影响。
5. **ConnectionView 删除 BrandCombo 后无孤儿引用**：XAML 中每个保留的 `x:Name` 都能在 `.xaml.cs` 找到对应事件处理器；`OnBrandSelectionChanged`、Initialize 的品牌块、`SyncSettingsFromInputs` 的 `LastSelectedBrand` 行必须一并删除（否则编译失败或不一致）。

---

### Task 1: 连接页精简

**Files:**
- Modify: `aoto-dev-ops\gui\src\AotoDevOpsGui\Views\ConnectionView.xaml`
- Modify: `aoto-dev-ops\gui\src\AotoDevOpsGui\Views\ConnectionView.xaml.cs`

**Interfaces:**
- Consumes: `AppState.Settings`（`CliPath` / `PowerShellPath` / `OutputDirectory` / `CredentialsFile` / `BmcUserName`）；不再使用 `AppState.Brands`。
- Produces: ConnectionView 中不再存在 `BrandCombo` 与 `OnBrandSelectionChanged`；`SyncSettingsFromInputs` 不再写 `LastSelectedBrand`（该字段改由 Task 2 的 DiscoverView 唯一读写）。其余公开/内部成员签名不变（`Initialize(AppState)` 保持）。

- [ ] **Step 1: 重排 ConnectionView.xaml**

  以现有文件为基线做纯布局改动：
  - 保留根 `ScrollViewer` + `StackPanel`、标题「连接与环境」。
  - 说明文案改为（含自动配置说明）：「填写 BMC 用户名与口令即可开始。CLI 路径、PowerShell、输出目录等已自动探测或使用默认值，可在「高级设置」中调整。勾选「记住密码」时口令以 Windows DPAPI 密文单独保存在本机，绝不明文写入设置或日志。」
  - 主 Grid（4 列：标签 140 / 输入框 `*` / 按钮 Auto / 按钮 Auto）只保留 2 行：
    - Row 0：BMC 用户名 → `UserNameBox`（保留 `OnSettingTextChanged`、`OnCredentialLostFocus`）。
    - Row 1：BMC 口令 → `SecretBox`（保留 `OnSecretChanged`、`OnCredentialLostFocus`）+ 第 2 列 `RememberPasswordCheck`（保留 `OnRememberPasswordChanged`）。
  - 删除品牌行（原 Row 6 的 `BrandCombo` 与标签）。
  - 主 Grid 之后插一个 `<Expander x:Name="AdvancedExpander" Header="高级设置" IsExpanded="False" Margin="0,8,0,0">`，内容为一个结构与主 Grid 相同的嵌套 Grid，4 行（原 4 列保留，第三列「浏览…」按钮保留）：
    - CLI 路径 → `CliPathBox` + `BrowseCliButton`（注意：原 CLI 行第 3 列 `DetectCliButton`「自动探测」移到下方按钮行，不放这里）。
    - PowerShell 路径 → `PowerShellBox` + `BrowsePowerShellButton`。
    - 输出目录 → `OutputDirBox` + `BrowseOutputButton`。
    - 凭据文件 → `CredentialsBox` + `BrowseCredentialsButton`。
  - Expander 之后的按钮行改为三个按钮：`DetectCliButton`（Content 保持「自动探测」）、`CheckButton`（「环境检查」）、`SaveButton`（「保存设置」），原有 `Click` 处理器与 `ButtonPrimary` 样式保留。
  - 「环境检查结果」标题与 `EnvironmentItems` 内容保持原样（位于 Expander 之外）。

- [ ] **Step 2: 清理 ConnectionView.xaml.cs**

  - 删除 `Initialize(AppState)` 中的品牌块（`BrandCombo.ItemsSource` / `SelectedItem` / `LastSelectedBrand` 回填 3 行左右）。
  - 删除 `OnBrandSelectionChanged` 整个方法。
  - 从 `SyncSettingsFromInputs()` 删除 `_state.Settings.LastSelectedBrand = ...` 一行。
  - 其余（`RestoreRememberedSecret` / `SyncRememberedSecret` / 各 `OnBrowse*` / `OnDetectCliClick` / `OnCheckClick` / `OnSaveClick` / `RunCheck` / `PersistSettings`）一字不动。

- [ ] **Step 3: 一致性核对（编译层验证）**

  XAML 与代码后置交叉核对：每个保留的 `x:Name`（`CliPathBox`/`PowerShellBox`/`OutputDirBox`/`CredentialsBox`/`UserNameBox`/`SecretBox`/`RememberPasswordCheck`/`EnvironmentItems` 及各按钮）都能在 `.cs` 中找到对应处理器；`BrandCombo`/`OnBrandSelectionChanged`/`LastSelectedBrand` 在 ConnectionView 下不再出现。

- [ ] **Step 4: 构建与测试**

  Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target aoto -Test`
  Expected: 构建成功；AotoDevOpsGui.Tests 与 AotoDevOpsGui.Core.Tests 全部通过（不含 WPF 单测，本项目无）。

---

### Task 2: 品牌下拉迁入发现页并接入 discover

**Files:**
- Modify: `aoto-dev-ops\gui\src\AotoDevOpsGui\Views\DiscoverView.xaml`
- Modify: `aoto-dev-ops\gui\src\AotoDevOpsGui\Views\DiscoverView.xaml.cs`

**Interfaces:**
- Consumes: `AppState.Brands.All`（`IReadOnlyList<IBrandProvider>`，每项有 `Id` / `DisplayName`）、`AppState.Settings.LastSelectedBrand`、`AppState.SaveSettings()`、`BatchCliClient.DiscoverAsync(user, IEnumerable<string>? brands, …, subnets, ports, timeoutSec)`。
- Produces: 发现页新增 `BrandCombo`（`ComboBox`，`DisplayMemberPath="DisplayName"`、`SelectedValuePath="Id"`）；私有 `sealed class BrandOption { string Id; string DisplayName; }`（`Id=""` 表示「所有品牌」）；`OnBrandSelectionChanged` 同步并持久化 `LastSelectedBrand`；`OnDiscoverClick` 按选中品牌决定 `brands` 参数。

- [ ] **Step 1: DiscoverView.xaml 增加品牌控件**

  - 在顶部输入 `WrapPanel` 的最前面加一组：`TextBlock Text="品牌"` + `ComboBox x:Name="BrandCombo" Width="140" DisplayMemberPath="DisplayName" SelectedValuePath="Id" SelectionChanged="OnBrandSelectionChanged"`（Margin 与现有控件一致，`ToolTip="所有品牌=完整探测；指定品牌=只探测该品牌，更快"`）。
  - 提示文案（现有 24–28 行）改为：「品牌筛选默认「所有品牌」。H3C 与中科可控（XorcoreBMC）候选默认勾选；其他品牌需手动勾选，安装链路尚未验证。」

- [ ] **Step 2: DiscoverView.xaml.cs 品牌初始化与持久化**

  - 新增私有 `sealed class BrandOption`（`Id`、`DisplayName` 两个公开属性）。
  - `Initialize(AppState state)`：`BrandCombo.ItemsSource = new[] { new BrandOption { Id = "", DisplayName = "所有品牌" } }.Concat(state.Brands.All)`；`BrandCombo.SelectedValue = state.Brands.Find(state.Settings.LastSelectedBrand) is null ? "" : state.Settings.LastSelectedBrand`（据此实现「所有品牌」为默认，仅已存品牌命中时预选——见 Review Focus 1）。
  - 新增 `OnBrandSelectionChanged`：`_state.Settings.LastSelectedBrand = BrandCombo.SelectedValue as string ?? string.Empty; _state.SaveSettings();`（与旧连接页「品牌即改即存」一致；`SaveSettings` 只写 settings.json，无口令风险）。
  - `SetBusy(bool busy)` 的 enabled 控件组加入 `BrandCombo.IsEnabled = enabled;`（Review Focus 2）。

- [ ] **Step 3: discover 调用携带品牌**

  - 新增私有 `string[]? ResolveBrands()`：`var id = BrandCombo.SelectedValue as string; return string.IsNullOrEmpty(id) ? null : new[] { id };`。
  - `OnDiscoverClick` 中 `client.DiscoverAsync(user, brands: null, ...)` 改为 `brands: ResolveBrands()`，其余参数不动。（`CliArgBuilder.BuildDiscover` 对 null 不传 `-Brands`、对非空数组拼 `-Brands`，已有单测覆盖，见 `tests\AotoDevOpsGui.Tests\Cli\CliArgBuilderTests.cs`。）

- [ ] **Step 4: 一致性核对**

  核对 XAML 新增控件的 `SelectionChanged` 处理器存在；`BrandCombo` 在 `Initialize` / `SetBusy` / `OnDiscoverClick` 中引用齐全；未引入新 `using`（LINQ 已有）。

- [ ] **Step 5: 构建与测试**

  Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target aoto -Test`
  Expected: 构建成功；全部测试通过。

---

### Task 3: 整支复查

**Files:** 两个任务涉及的全部文件（ConnectionView.xaml/.cs、DiscoverView.xaml/.cs）

- [ ] **Step 1: 独立 reviewer 全量复查**

  按上方 Review Focus 五点逐条核对两任务改动的最终落地状态；特别确认：品牌默认「所有品牌」行为、`SetBusy` 禁用 BrandCombo、连接页无 `LastSelectedBrand` 残留引用、折叠区控件全部仍可读写且数据流完整。

- [ ] **Step 2: 全量回归**

  Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target aoto -Test`
  Expected: 全部通过；无 `shared/**` 改动（`build.ps1 -Target all` 无需跑）。

## 验收（人工 UI 目检，交付后由用户执行）

1. 连接页只显示：说明文案、BMC 用户名、BMC 口令+记住密码、「自动探测/环境检查/保存设置」按钮、环境检查结果；「高级设置」默认折叠，展开含 CLI/PowerShell/输出目录/凭据文件 4 项及浏览按钮。
2. 自动探测按钮点击后 CLI 路径被填入（即使高级区处于折叠），环境检查结果刷新。
3. 发现页顶部有「品牌」下拉，默认「所有品牌」，含已注册品牌（含 H3C）；改动后重启应用记住选择。
4. 品牌选「所有品牌」扫描行为与 1.6.0 完全一致（CLI 不传 -Brands）；选具体品牌时仅探测该品牌。
5. 扫描过程中品牌下拉与其它输入控件一并被禁用。