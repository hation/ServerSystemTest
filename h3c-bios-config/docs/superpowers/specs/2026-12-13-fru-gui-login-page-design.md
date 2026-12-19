# FRU / Config 登录页拆分与复用 设计

- 日期：2026-12-13
- 状态：待实施
- 工程：`h3c-bios-config/gui/src/H3CFruGui`、`h3c-bios-config/gui/src/H3CConfigGui`、`shared/gui/ServerTools.Gui.Wpf`
- 基线：1.15.1 已部署；本轮已完成的布局改造（修改页三页签、查看/备份页去嵌套滚动）在 `af07250`/`35394b4`/`7ac4dde`/`2cc4c66`
- 用户已确认：
  1. 复用范围：**FRU + Config 本轮一起迁移**到同一套登录组件。
  2. 登录页承载：**连接参数 + IPMI 配置 + 凭据管理**。
  3. 主界面：**顶部细条**显示设备地址/SN + 「切换连接」。

## 1. 背景与实测

1180×704（用户真实窗口）下，主窗口顶部常驻的「连接参数」卡 + 「IPMI 配置」卡 + 备份页「凭据管理」行，合计占用约 230 DIP；TabMain 内容区实测仅 360 DIP，导致：

- 备份列表/恢复结果只完整显示 2 行（680 高度时 1 行）；
- 修改页字段表 2 行、提交结果表 2 行；
- 连接参数在长会话中很少改动，却永久挤占内容空间。

H3C-Config-Gui 的模式已验证：`App` 先显示 `LoginWindow`，连接成功后 `Hide()` 登录页并打开 `ConfigWindow`，内容页获得整窗空间。本轮把该模式推广到 FRU，并把登录 UI 抽成共享组件供两个工具复用。

## 2. 目标与非目标

### 目标
1. FRU 启动先显示独立登录窗口；连接成功后进入主窗口，主窗口只保留：顶部细条（设备/SN/切换连接）+ 三个内容页签 + 状态栏。
2. 登录页承载：HDM 地址（记忆下拉）、用户名、密码、保存凭据、扫描 BMC、设置本机IP、清除登录状态、日志、**IPMI 配置**、**凭据管理（保存/删除当前 HDM 密码）**；FRU 另有设备号。
3. 登录 UI 抽为共享 `ConnectionPanel`（`ServerTools.Gui.Wpf`），FRU 与 Config 都使用；两个工具的行为差异（Preview / Show、扫描服务、主机记忆来源、凭据存储）通过事件与属性注入，不复制 XAML。
4. 主窗口在 1180×704 下 Tab 内容区由约 360 DIP 增至约 560 DIP：三个页面列表至少 4 行可视，仍只有列表内部滚动、无裁切。
5. 保留现有设置文件与格式（`hosts.json`、`ipmi.json`、`scan-ranges.json`、`config-state.json`），已有记忆/凭据不丢。

### 非目标
- 不改任何 ps1 脚本的 CLI、结果文件结构、业务逻辑。
- 不改会话缓存/凭据的实际存储后端（FRU 仍是进程内存实现）。
- 不引入新 NuGet；不重做视觉主题。
- Config 的 Preview→配置页业务不变，只替换登录页的连接 UI 与接线。

## 3. 共享组件 `ConnectionPanel`

位置：`shared/gui/ServerTools.Gui.Wpf/ConnectionPanel.xaml(.cs)`，命名空间 `ServerTools.Gui.Wpf`。

### 3.1 组成（单个 `hc:Card Header="连接参数"`）
- 行1：`HDM 地址`（可编辑 `hc:ComboBox x:Name="HostBox"`）+ `扫描 BMC` + `设置本机IP` + 空态提示 `HostHint`。
- 行2：`用户名`（`UserBox`）+ `密码`（`PassBox`）+ `保存凭据`（`SaveCredCheck`）。
- 行3：`连接`（`ConnectBtn`，文案可配）+ `清除登录状态`（`ClearSessionBtn`）+ `日志`（`LogBtn`）+ 可选 `保存当前 HDM 密码`（`SaveCredBtn`）/`删除已存密码`（`DeleteCredBtn`）。

### 3.2 契约（面板只做 UI，不含业务）
属性/方法：
- `string HostText { get; set; }`、`IReadOnlyList<string> Hosts { get; set; }`
- `string UserName { get; set; }`、`string Password { get; set; }`
- `bool RememberCredential { get; set; }`
- `bool ShowCredentialButtons { get; set; }`（FRU=true，Config=false）
- `string ConnectButtonText { get; set; }`（FRU「连接并查看」/ Config「连接」）
- `void SetBusy(bool)`：禁用/启用全部输入与按钮
- `void FocusHost()`

事件：
- `ConnectRequested`
- `ScanRequested`
- `LocalIpRequested`
- `ClearSessionRequested`
- `LogRequested`
- `SaveCredentialRequested` / `DeleteCredentialRequested`
- `HostCommitted(string host)`（回车）/ `HostSelectionChanged(string host)`

状态文案（`StatusText`）与脚本执行、日志采集留在各 app，保证两个工具的错误语义与日志源不变。

## 4. FRU 改造

### 4.1 启动与生命周期
- `App.OnStartup`：创建并显示 `LoginWindow`（`Application.Current.MainWindow`）。
- 登录成功：`LoginWindow` 隐藏，创建 `MainWindow(FruSession session, FruResult initial)` 并显示。
- 主窗口「切换连接」：`MainWindow` 触发 `SwitchConnectionRequested`；登录页关闭主窗口、清空会话、显示自己（输入保持上次值）。
- 主窗口被用户直接关闭：应用退出（`ShutdownMode=OnLastWindowClose` 保持）。
- 主题切换：`App.ApplyTheme` 同时重建「当前可见窗口」与隐藏的登录页，避免登录页停留在旧皮肤。

### 4.2 登录页（`H3CFruGui/LoginWindow.xaml(.cs)`）
- 布局：标题 + `ConnectionPanel` + `IPMI 配置` 卡（启用 IPMI/优先 ipmitool/工具路径/浏览/清除/端口）+ `目标设备` 行（设备号 0/-1 说明）+ `StatusText` + 简要说明。
- 连接流程：校验地址/用户名 → 组装 `IpmiOptions` 并持久化 → 运行 `H3C-FRU.ps1 Show`（进度条 + 停止 + 日志可用）→ 解析 `result.json`：
  - 成功：记忆主机、按勾选保存凭据、生成 `FruSession` 与 `FruResult`，打开主窗口并隐藏登录页；
  - 失败：停留在登录页，`StatusText` 红色显示原因，日志按钮可查完整输出。
- 扫描 BMC：沿用现有 `ScanRangeDialog` 参数（FRU 专有 `ShowPasswordBox/TimeoutSec/ShowLoginButtonColumn=false`、`FruDiscoverScanService`），选中回填地址/账号/密码。
- 设置本机IP：`LocalIpDialog.Show(..., ethernetOnly: true)`，应用成功回填 IP。
- 清除登录状态：两键确认（确认按钮「确认清除」）→ `H3C-SessionCache.ps1` → Growl/状态提示。
- 凭据管理：`ICredentialStore`（`MemoryCredentialStore`）由登录页持有；保存/删除当前 HDM；选择主机时自动回填。

### 4.3 主窗口（`MainWindow.xaml(.cs)`）
- 删除：连接参数卡、IPMI 配置卡、备份页凭据管理行、`StopBtn`（移入状态栏）。
- 新增顶部细条（约 36 DIP）：`当前设备：<host> · 设备号 <n>`、`SN：<sn>`（Show 成功后填充）、`切换连接`按钮。
- `TabMain` 占据剩余全部高度；三个 Tab 结构不变（修改页三页签、备份页两页签）。
- 会话：新增 `FruSession` 记录（Host/User/Pass/DeviceId/Ipmi），`TryCollectConnection()` → 直接返回会话；`CurrentContext()`、`DeviceIdBox.Value` 全部改读会话。
- 初始数据：主窗口构造时接收登录页已完成 Show 的 `FruResult`，`OnLoaded` 直接渲染查看页并落登录快照；若没有 initial（如异常路径），自动发起一次 Show 作为兜底。
- 运行态（`_proc`/`RunTask`/日志/进度/停止）仍全部留在主窗口；`StopBtn` 放状态栏，行为不变。
- `FitToScreen` 保留。

## 5. Config 改造（最小行为变更）

- `LoginWindow.xaml`：连接卡替换为 `ConnectionPanel`（`ShowCredentialButtons=false`、`ConnectButtonText="连接"`）；保留「登录示例与说明」卡与 `StatusText`。
- `LoginWindow.xaml.cs`：
  - `OnLoaded` 的主机合并逻辑改为给 `Conn.Hosts` 赋值；
  - `ScanRequested` → 原 `ScanBmc_Click`（Config 专有扫描选项）；
  - `ConnectRequested` → 原 `Connect_Click`（Preview→`ConnectionContext`→`ConfigWindow`，`Hide()` 登录页）；
  - `ClearSessionRequested` / `LogRequested` / `HostCommitted` / `HostSelectionChanged` 按原逻辑迁移。
- 不改 `ConfigWindow`、`ConnectionContext`、`ConfigStateStore`。
- 不新增 Config 的「切换连接」入口（保持现有生命周期）。

## 6. 受影响的关键代码点（实施清单）

| 位置 | 变化 |
| --- | --- |
| `MainWindow.xaml` L30-L103 | 两张连接/IPMI 卡删除 |
| `MainWindow.xaml` L500-L528 | 凭据管理行删除 |
| `MainWindow.xaml.cs` L20-L35 | `_hostsStore/_ipmiStore/_credentials` 移到登录页；新增 `_session` |
| `MainWindow.xaml.cs` L110-L132 | `OnLoaded` 不再加载主机/IPMI；改为渲染 initial / 兜底 Show |
| `MainWindow.xaml.cs` L195-L225 | 地址记忆/凭据填充整体移到登录页 |
| `MainWindow.xaml.cs` L291-L349 | `TryCollectConnection/CurrentIpmi/CurrentContext` 改读 `_session` |
| `MainWindow.xaml.cs` L424-L443 / 547-L564 / 599-L640 | `DeviceIdBox.Value` → `_session.DeviceId`；提交前一致性校验不变 |
| `MainWindow.xaml.cs` L479-L542 | 扫描/本机IP/清除登录移登录页；`LocalIp` 移登录页 |
| `App.xaml.cs` L23-L35 / L59-L101 | 启动窗口改登录页；主题重建同时处理两个窗口 |

## 7. 验收

### FRU（桩脚本，不连真机）
1. 启动即出现登录窗口；连接参数/IPMI/凭据/设备号全部可见；窗口高度不超过 704 时无裁切。
2. 用桩 `H3C-FRU.ps1` 连接：登录页显示进度并成功进入主窗口；主窗口顶部细条显示地址/设备号/SN；查看页已有字段数据（无需二次连接）。
3. 1180×704 与 1180×800：主窗口 Tab 内容区 ≥ 520 / 620 DIP；`FieldGrid/EditGrid/BackupGrid/RestoreGrid` 至少 4 行可视；所有按钮/卡片矩形在客户区内；只有列表内部滚动。
4. 修改页：改值 → 提交（桩）→ 自动跳提交结果；查看页同步更新（沿用上一轮断言）。
5. 「切换连接」→ 回到登录页（输入保留）→ 再连接成功进入主窗口。
6. 连接失败（桩返回失败）：停留登录页、状态为红色失败、日志可打开。

### Config（桩脚本）
7. 启动登录页外观与之前一致（Host/User/Pass/扫描/本机IP/清除/日志）；连接成功后进入配置页，`ConnectionContext` 的 `Preview` 数据正常展示。
8. 登录失败停留在登录页并给出原因；示例卡与说明文案不丢失。

### 交付
9. `VERSION` → 1.16.0，FRU 与 Config 均打包、部署 `C:\h3c-fru-gui`、`C:\h3c-config-gui`（保留 `backups\`、`out\`）。
10. 更新使用手册：登录页与内容页分离、切换连接入口、IPMI/凭据在登录页。

## 8. 风险与对策

- **登录页跑 Show 失败后用户找不到返回入口**：失败必须留在登录页（本次验收第 6 条），不允许先开主窗口再失败。
- **主题切换重建两个窗口导致登录页状态丢失**：重建时保留 `FruSession` 与输入值（Host/User/Pass/IPMI/DeviceId），并在新登录页回填。
- **Config 登录流程回归**：只替换 UI 接线，`Connect_Click` 主体与 `ConnectionContext` 不改；用桩脚本跑通 Preview。
- **共享组件与两个 app 的 x:Name 冲突**：面板内部控件只通过自有属性/事件暴露，app 代码不再直接引用 `HostBox/PassBox` 等名字。
- **打包**：共享库为 `ProjectReference`，单文件发布已包含；打包脚本无需改动，但需确认 `ServerTools.Gui.Wpf` 的新 XAML 已编入资源。
