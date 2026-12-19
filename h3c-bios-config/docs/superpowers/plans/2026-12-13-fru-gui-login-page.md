# FRU / Config 登录页拆分与复用 实施计划（1.16.0）

- 计划日期：2026-12-13
- 对应设计：[2026-12-13-fru-gui-login-page-design.md](../specs/2026-12-13-fru-gui-login-page-design.md)
- 执行方式：Subagent-Driven Development（每任务独立实现者 + 新 reviewer，结尾整支复查）
- 前置：布局改造已合入（修改页三页签、查看/备份页去嵌套滚动）

## 全局约束

- 只改计划列出的文件；工作树有并行脏文件，**只 `git add` 列出的文件**，禁止 `git add -A`；不 push。
- XAML 只用 `{DynamicResource}`/`{StaticResource}`，禁止硬编码颜色；不引入新 NuGet。
- 不改 ps1 脚本的 CLI 与结果结构；不改 `FitToScreen`。
- 含中文的 `.ps1`（UIA 脚本）必须 UTF-8 带 BOM。
- 用户硬约束：任何内容不得被裁切/遮挡/静默隐藏；内容页只有列表内部滚动。

## 已知现状

- FRU：`MainWindow.xaml` L30-L103 两张卡（连接/IPMI）、L500-L528 凭据行；`MainWindow.xaml.cs`：L20-L35 存储、L110-L132 OnLoaded、L195-L225 主机/凭据、L291-L349 连接收集、L424+ 查看流程、L479-L542 扫描/本机IP/清除登录。
- Config：`LoginWindow.xaml` L30-L78 连接卡；`LoginWindow.xaml.cs` 全套登录逻辑（Preview → `ConnectionContext` → `ConfigWindow`，`Hide()` 登录页）。
- 共享库已有 `ServerTools.Gui.Wpf`（HandyControl 依赖、`LocalIpDialog`、`ScanRangeDialog`、`LogViewerDialog`、`DesignSystem.xaml`），两个 app 均引用。
- 主窗口现有状态栏含 `LogBtn/ExportBtn/ThemeBtn`；`StopBtn` 现在连接卡里。

---

## Task L1：共享 `ConnectionPanel`

**Files：** `shared/gui/ServerTools.Gui.Wpf/ConnectionPanel.xaml`（新增）、`ConnectionPanel.xaml.cs`（新增）

- [ ] Step 1：XAML 为单个 `hc:Card Header="连接参数"`，三行：
  - 行1：`HDM 地址`（`hc:ComboBox x:Name="HostBox" IsEditable`）+ `扫描 BMC`（`ScanBmcBtn`）+ `设置本机IP`（`LocalIpBtn`）+ `HostHint`；
  - 行2：`用户名`（`UserBox`）+ `密码`（`PassBox`）+ `保存凭据`（`SaveCredCheck`）；
  - 行3：`ConnectBtn` + `ClearSessionBtn` + `LogBtn` + `SaveCredBtn` + `DeleteCredBtn`（后两者默认 Collapsed）。
- [ ] Step 2：代码实现契约（见设计 §3.2）：
  - 属性：`HostText`、`Hosts`、`UserName`、`Password`、`RememberCredential`、`ShowCredentialButtons`（控制两按钮 Visibility）、`ConnectButtonText`（写 `ConnectBtn.Content`）；
  - 方法：`SetBusy(bool)`（禁用所有输入与按钮；恢复时按 `ShowCredentialButtons` 保持）、`FocusHost()`；
  - 事件：`ConnectRequested`、`ScanRequested`、`LocalIpRequested`、`ClearSessionRequested`、`LogRequested`、`SaveCredentialRequested`、`DeleteCredentialRequested`、`HostCommitted(string)`、`HostSelectionChanged(string)`。
  - 不包含任何脚本执行、存储、日志逻辑；不引用 `H3CFruGui.*`/`H3CConfigGui.*`。
- [ ] Step 3：`dotnet build h3c-bios-config/gui/H3CFruGui.sln -c Debug` 0 error（共享库先编译通过）。
- [ ] Step 4：提交 `feat(gui-shared): 新增可复用连接面板 ConnectionPanel`。

---

## Task L2：FRU 登录窗口 + 主窗口瘦身

**Files：** `H3CFruGui/LoginWindow.xaml(.cs)`（新增）、`H3CFruGui/FruSession.cs`（新增）、`H3CFruGui/App.xaml.cs`、`H3CFruGui/MainWindow.xaml(.cs)`、`H3CFruGui/H3CFruGui.csproj`（仅当需要 `Page` 自动包含，通常不需要）

- [ ] Step 1：`FruSession`：`record FruSession(string Host, string User, string Pass, int DeviceId, IpmiOptions Ipmi)`。
- [ ] Step 2：`LoginWindow`（`hc:Window`，`Width=780`、`SizeToContent=Height`、`MinWidth=760`）：
  - 标题 + `ConnectionPanel`（`ShowCredentialButtons=True`、`ConnectButtonText="连接并查看"`）+ `IPMI 配置` 卡（启用/优先/工具路径/浏览/清除/端口）+ `目标设备` 行（`DeviceIdBox`，0=第一台；-1=全部）+ `StatusText` + 简要说明。
  - 逻辑：`OnLoaded` 加载主机记忆与 IPMI 配置、回填上次主机/用户名；`HostCommitted` → 记忆并回填凭据；`HostSelectionChanged` → 回填凭据；`ScanRequested` → 现有 FRU 扫描参数；`LocalIpRequested` → `LocalIpDialog(ethernetOnly:true)`；`ClearSessionRequested` → 确认后跑 `H3C-SessionCache.ps1`；`LogRequested` → `LogViewerDialog`（会话日志 + `ScriptPaths.CmdLogPath`）；`SaveCredentialRequested/DeleteCredentialRequested` → `ICredentialStore`。
  - `ConnectRequested`：校验地址/用户名（密码可空，空则回退已存凭据/会话缓存）→ 持久化 IPMI → 生成 `V<ts>` 目录 → **在登录页运行 `H3C-FRU.ps1 Show`**（进度条 + 停止按钮 + 日志实时收集）→ 成功解析 `result.json` 后打开主窗口并 `Hide()`；失败留在登录页、`StatusText` 红色显示原因。
  - 关闭登录页且未进入主窗口 → 应用退出。
- [ ] Step 3：`MainWindow` 接收 `FruSession` + 初始 `FruResult`：
  - 构造函数 `MainWindow(FruSession session, FruResult initial)`；无参构造函数如需保留则仅用于主题重建（同样传会话）。
  - `OnLoaded`：`FitToScreen`、主题、`RefreshBackupList`；用 initial 渲染查看页 + `StoreViewSnapshot`；无 initial 时兜底发起 Show。
  - 删除连接/IPMI/凭据 UI 与相关 handler；`TryCollectConnection()` 返回 `_session`；`CurrentContext()`、`DeviceIdBox.Value` 改读会话。
  - 顶部细条：`SessionText`（地址 + 设备号）、`SnText`（Show 成功后填 SN）、`SwitchConnBtn`（触发 `SwitchConnectionRequested`）；`StopBtn` 移入状态栏。
  - 提交前一致性校验（host/deviceId 与加载时一致）逻辑保持不变。
- [ ] Step 4：`App`：
  - 启动 `LoginWindow`；
  - 登录成功 → `Hide()` 登录页、`new MainWindow(session, result)`、`MainWindow = main`、`main.SwitchConnectionRequested` → 关闭 main、重新 `Show()` 登录页并回填上次输入；
  - `ApplyTheme`：重建「可见窗口」与登录页（保留尺寸与会话/输入）。
- [ ] Step 5：构建 + 单测全绿；桩脚本 UIA 冒烟（登录→主窗口→查看页有数据→切换连接回登录）；提交 `feat(fru-gui): 登录页独立，主窗口只保留内容与顶部设备条`。

---

## Task L3：Config 登录页迁移到共享面板

**Files：** `H3CConfigGui/LoginWindow.xaml(.cs)`

- [ ] Step 1：连接卡替换为 `ConnectionPanel`（`ShowCredentialButtons=False`、`ConnectButtonText="连接"`）；保留「登录示例与说明」卡、`StatusText`。
- [ ] Step 2：事件接线：`HostCommitted`（保存主机记忆 + 状态提示）、`HostSelectionChanged`（无操作或回填）、`ScanRequested`（原 Config 扫描参数）、`LocalIpRequested`、`ConnectRequested`（原 `Connect_Click`：Preview → `ConnectionContext` → `ConfigWindow` → `Hide()`）、`ClearSessionRequested`、`LogRequested`。`OnLoaded` 把合并后的主机列表赋给 `Conn.Hosts`、回填 `Conn.HostText/UserName`。
- [ ] Step 3：构建 + 单测全绿；桩 `H3C-Config.ps1` UIA 冒烟（登录页可见 → 连接成功进配置页 → 设备信息来自 Preview）；提交 `refactor(config-gui): 登录页改用共享连接面板`。

---

## Task L4：双端验收 + 1.16.0 打包部署 + 文档

**Files：** `h3c-bios-config/gui/VERSION`、`h3c-bios-config/docs/使用手册-命令版.md`、`h3c-bios-config/docs/superpowers/notes/2026-12-13-fru-gui-login-page.md`（新增）、UIA 脚本（SDD 工作区，不入库）

- [ ] Step 1：**不做 UIA 自动化验收**（2026-12-14 用户决定停用）。改为静态自检清单，由实现者逐条核对并写进 notes：
  - FRU：启动只显示登录窗口；登录页含连接参数/IPMI/凭据/设备号且默认高度下无裁切；主窗口顶部细条（地址/设备号/SN）与三个内容页签；连接成功后查看页直接有数据；「切换连接」往返。
  - Config：登录页控件与原版一致；`ConnectRequested` 仍走 Preview → 配置页。
- [ ] Step 2：`dotnet build` 两个 sln + `dotnet test` 全绿；代码层面核对「两 app 均使用 ConnectionPanel、无重复连接卡 XAML、无外层 ScrollViewer、无硬编码颜色」。界面视觉效果留给用户手动确认。
- [ ] Step 3：`VERSION` → 1.16.0；更新使用手册（登录页/内容页分离、切换连接、IPMI 与凭据在登录页）；写 notes（记录与「登录页沿用 Config 模式」的决策、登录页跑 Show 的理由）。
- [ ] Step 4：提交 `release(gui): v1.16.0 —— 登录页独立与共享连接面板`；干净 HEAD worktree 打包 FRU 与 Config，回拷 dist。
- [ ] Step 5：部署 `C:\h3c-fru-gui`、`C:\h3c-config-gui`（保留 `backups\`、`out\`）；对打包产物复跑关键 UIA 断言。

---

## 验收总表

| 要求 | 断言 | 证据 |
| --- | --- | --- |
| 登录页独立 | 启动只见登录窗口；成功后才出现主窗口 | 代码 + 用户手动确认 |
| 内容空间变大 | 连接/IPMI/凭据移出主窗口，Tab 占据整窗 | 代码结构核对 |
| 不裁切 | 登录页与主窗口均无外层滚动、内容在界内 | 用户手动确认 |
| 复用 | 两 app 均使用 `ConnectionPanel`，无重复连接卡 XAML | 代码检查 |
| 功能不回归 | FRU 查看/修改/备份流程、Config Preview→配置页 | 构建 + 单测 + 用户手动确认 |
| 可返回 | 「切换连接」回登录页且输入保留 | 代码 + 用户手动确认 |
| 交付 | 1.16.0 双端打包部署 | VERSION/时间戳 |
