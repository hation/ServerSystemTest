# 设置本机 IP（两个 GUI 登录页）实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在 `H3CConfigGui` 登录页与 `H3CFruGui` 连接参数区各加一个「设置本机IP」弹窗，可查看/切换网卡、设置静态 IPv4 或 DHCP、应用前自动备份并支持一键恢复、非管理员自动 UAC 提权。

**Architecture:** 每个 GUI 的 Core 工程各放一份同构实现：`LocalIpConfig`（网卡读取/校验/命令与提权脚本生成/结果解析）、`LocalIpStore`（预设与备份持久化）、`LocalIpElevation`（管理员判断与提权执行）；GUI 侧各放一份 `LocalIpDialog` 并接入入口按钮。沿用现有 WPF + HandyControl + xUnit 结构，不新增共享工程或 NuGet 包。

**Tech Stack:** .NET 8 (`net8.0-windows`) / WPF / HandyControl 3.5.1 / xUnit 2.9.2 / `System.Net.NetworkInformation` / `netsh interface ipv4` / UAC `runas`。

**Spec:** `h3c-bios-config/docs/superpowers/specs/2026-12-09-local-ip-config-design.md`

## Global Constraints

- 两个 Core 工程：`gui/src/H3CConfigGui.Core`（命名空间 `H3CConfigGui.Core`）与 `gui/src/H3CFruGui.Core`（命名空间 `H3CFruGui.Core`）；同构文件仅命名空间不同。
- 两个 GUI 工程：`gui/src/H3CConfigGui`（命名空间 `H3CConfigGui`）与 `gui/src/H3CFruGui`（命名空间 `H3CFruGui`），均为 WPF + HandyControl。
- 不新增 NuGet 依赖；不改动现有 PowerShell 脚本（本功能纯 C#）。
- 所有面向用户的文案用简体中文；日志/结果不得包含密码（本功能无密码）。
- 版本以 `h3c-bios-config/VERSION` 与 `h3c-bios-config/gui/VERSION` 为准，两处必须一致；本次从 `1.11.1` 升到 `1.12.0`。
- 构建/测试命令固定在 `h3c-bios-config` 目录执行：
  - `dotnet build gui/H3CConfigGui.sln -c Debug --nologo -v m`
  - `dotnet test gui/tests/H3CConfigGui.Tests/H3CConfigGui.Tests.csproj -c Debug --no-build --nologo`
  - `dotnet test gui/tests/H3CFruGui.Tests/H3CFruGui.Tests.csproj -c Debug --no-build --nologo`

## Review Focus

1. 网卡连接名含中文/引号/空格时，提权脚本必须安全转义，netsh 才能找到网卡。
2. 用户取消 UAC 时必须返回「已取消授权、未做修改」，不能误报成功。
3. 网关非空但不在 IP 同子网、掩码非法时必须阻止应用并给中文提示。
4. 恢复为 DHCP 后 IPv4 可能变为空/自动地址，成功判定必须认「DHCP 已启用」而不是固定 IP。
5. 一块网卡有多个 IPv4、或存在回环/虚拟/已断开网卡时，读取与默认选中不得抛异常。

---

### Task 1: Config Core — LocalIpConfig（读取/校验/命令/结果解析）

**Files:**
- Create: `gui/src/H3CConfigGui.Core/LocalIpConfig.cs`
- Test: `gui/tests/H3CConfigGui.Tests/LocalIpConfigTests.cs`

**Interfaces:**
- Consumes: 无（仅 BCL）。
- Produces:
  - `enum LocalIpMode { Static, Dhcp }`
  - `sealed record NetworkAdapterInfo(string Id, string Name, string Description, string MacAddress, string StatusText, bool IsUp, bool IsLoopback, bool IsDhcpEnabled, string Ipv4, int PrefixLength, string Gateway)`
  - `sealed record LocalIpRequest(string AdapterId, string AdapterName, LocalIpMode Mode, string Ip, int PrefixLength, string Gateway)`
  - `sealed record LocalIpApplyResult(bool Success, string Message, IReadOnlyList<string> Outputs)`
  - `static class LocalIpConfig`：
    - `IReadOnlyList<string> KnownBmcIps`（`192.168.1.2, 192.168.0.120, 192.168.1.100, 192.168.0.100, 192.168.2.100, 192.168.2.101, 192.168.70.125`）
    - `IReadOnlyList<NetworkAdapterInfo> ReadAdapters()`
    - `NetworkAdapterInfo? FindAdapter(IReadOnlyList<NetworkAdapterInfo> adapters, string id)`
    - `string? Validate(LocalIpRequest request)`（null=通过）
    - `bool TryParseIpv4(string text, out uint value)`
    - `int MaskToPrefix(string mask)`（非法返回 -1）
    - `string PrefixToMask(int prefix)`
    - `string? SelectDefaultAdapterId(IReadOnlyList<NetworkAdapterInfo> adapters, string hdmHost)`
    - `IReadOnlyList<string> BuildNetshCommands(LocalIpRequest request)`
    - `string BuildElevationScript(LocalIpRequest request, string resultPath)`
    - `LocalIpApplyResult ParseElevationResult(string? json, int exitCode)`
    - `bool MatchesRequest(NetworkAdapterInfo adapter, LocalIpRequest request)`

- [ ] **Step 1: 写失败测试** `LocalIpConfigTests.cs`
  - `Validate_AcceptsStaticInSubnet`：`192.168.1.100/24`，网关 `192.168.1.1` → null。
  - `Validate_RejectsGatewayOutsideSubnet`：IP `192.168.1.100/24`，网关 `192.168.2.1` → 含「同网段」。
  - `Validate_RejectsBadMask`：`MaskToPrefix("255.0.255.0")` → -1；`Validate` 对 `PrefixLength=0`/`31` → 非 null。
  - `Validate_RejectsLoopbackAndBroadcast`：`127.0.0.1`、`224.0.0.1`、`255.255.255.255` → 非 null。
  - `Validate_Dhcp_IgnoresIpFields`：`Mode=Dhcp`、IP 非法 → null。
  - `MaskToPrefix_RoundTrip`：`255.255.255.0→24`、`255.255.0.0→16`、`255.255.255.192→26`，`PrefixToMask(24)=="255.255.255.0"`。
  - `BuildNetshCommands_Static_IncludesNameIpMaskGateway`：断言列表中含 `name="Ethernet 2"`、`static 192.168.1.100 255.255.255.0 192.168.1.1`。
  - `BuildNetshCommands_Dhcp_UsesDhcp`：断言含 `set address name="Ethernet 2" dhcp`，且不含 `static`。
  - `BuildElevationScript_EscapesSingleQuoteInAdapterName`：网卡名 `O'Brien 网卡` → 脚本含 `'O''Brien 网卡'`。
  - `BuildElevationScript_WritesResultJson`：脚本包含结果文件路径与 `ConvertTo-Json`。
  - `ParseElevationResult_SuccessAndFailure`：`{"Success":true,"Outputs":["ok"],"Error":""}` → Success；`exitCode=1223` → 失败且含「取消」。
  - `SelectDefaultAdapterId_PrefersHdmSubnet`：两条网卡（192.168.1.50、10.0.0.5），hdmHost `192.168.1.2` → 选前者。
  - `SelectDefaultAdapterId_FallsBackToKnownBmcSubnet`：hdmHost 空，网卡 192.168.2.30（匹配 `192.168.2.100`）与 10.0.0.5 → 选前者。
  - `SelectDefaultAdapterId_FallsBackToFirstUp`：都不匹配 → 第一块 `IsUp && Ipv4 != "" && !IsLoopback`。
  - `MatchesRequest_DhcpOnlyRequiresDhcpEnabled`：DHCP 请求 + `IsDhcpEnabled=true`、Ipv4 为空 → true。
  - `ReadAdapters_DoesNotThrow`：调用一次，断言返回非 null（环境相关，不校验数量）。

- [ ] **Step 2: 运行测试确认失败**
  `dotnet test gui/tests/H3CConfigGui.Tests/H3CConfigGui.Tests.csproj -c Debug --nologo`
  预期：编译失败（`LocalIpConfig` 不存在）。

- [ ] **Step 3: 实现 `LocalIpConfig.cs`**
  - `ReadAdapters`：`NetworkInterface.GetAllNetworkInterfaces()`；取 `GetIPProperties()`，IPv4 用 `UnicastAddresses` 中第一个 `AddressFamily.InterNetwork`；前缀取 `IPv4Mask` 经 `MaskToPrefix`；网关取 `GatewayAddresses` 第一个 IPv4（无则空）；`IsDhcpEnabled` 包 try/catch；状态用 `OperationalStatus` 中文映射；`IsLoopback` 用 `NetworkInterfaceType.Loopback` 或 `127.*`。任何单网卡异常跳过，不影响整体。
  - `MaskToPrefix`：点分掩码转 32 位，校验「连续 1 后全 0」，否则 -1。
  - `Validate` 规则按 Spec「校验规则」；DHCP 模式下只校验网卡名非空。
  - `BuildNetshCommands`：静态 `netsh interface ipv4 set address name="<Name>" static <ip> <mask> [<gateway>]`；DHCP `netsh interface ipv4 set address name="<Name>" dhcp`。
  - `BuildElevationScript`：PowerShell 5.1 脚本，变量用单引号字面量（`'` 翻倍转义），逐条 `& netsh.exe ...` 收集 `2>&1` 输出与 `$LASTEXITCODE`，最终写 `@{ Success = ...; Outputs = ...; Error = ... } | ConvertTo-Json` 到 `resultPath`（UTF-8）。
  - `ParseElevationResult`：`exitCode == 1223` → 失败「已取消管理员授权，未做任何修改」；JSON 解析失败 → 失败并带原始输出；否则按 `Success` 返回。
  - `MatchesRequest`：Static → IP 与前缀一致；Dhcp → `IsDhcpEnabled` 为 true。

- [ ] **Step 4: 运行测试确认通过**
  同 Step 2，预期全部 PASS。

- [ ] **Step 5: 提交**
  `git add gui/src/H3CConfigGui.Core/LocalIpConfig.cs gui/tests/H3CConfigGui.Tests/LocalIpConfigTests.cs`

---

### Task 2: Config Core — LocalIpStore（预设/备份持久化）

**Files:**
- Create: `gui/src/H3CConfigGui.Core/LocalIpStore.cs`
- Test: `gui/tests/H3CConfigGui.Tests/LocalIpStoreTests.cs`

**Interfaces:**
- Consumes: `LocalIpMode`（Task 1）。
- Produces:
  - `sealed record LocalIpPreset(string Ip, int PrefixLength)`，`Text` 计算属性（`/24` 省略前缀），`[JsonIgnore]`。
  - `sealed record LocalIpBackup(string AdapterId, string AdapterName, LocalIpMode Mode, string Ip, int PrefixLength, string Gateway, string SavedAtUtc)`。
  - `sealed class LocalIpState { List<LocalIpPreset> Presets; Dictionary<string, LocalIpBackup> Backups; }`
  - `sealed class LocalIpStore`：`LocalIpStore(string path)`、`LocalIpState Load()`、`void Save(LocalIpState state)`、`static IReadOnlyList<LocalIpPreset> DefaultPresets { get; }`、`static IReadOnlyList<LocalIpPreset> AddPreset(IReadOnlyList<LocalIpPreset>, LocalIpPreset)`、`static LocalIpBackup? FindBackup(LocalIpState, string adapterId, string adapterName)`、`static void RemoveBackup(LocalIpState, string adapterId)`。

- [ ] **Step 1: 写失败测试**
  - `DefaultPresets_ContainFourBrandNets`：包含 `192.168.1.100/24`、`192.168.0.100/24`、`192.168.2.100/24`、`192.168.70.125/24`。
  - `AddPreset_DedupesAndPutsNewFirst`：重复项不新增，新项在 index 0。
  - `AddPreset_CapsAt12`：连续加入 15 个不同项 → 数量 12，保留最新。
  - `Load_MissingFile_ReturnsDefaults`：临时不存在路径 → `Presets` 等于默认、`Backups` 空。
  - `Load_CorruptJson_ReturnsDefaults`：写入 `{not json` → 默认值，不抛异常。
  - `SaveThenLoad_RoundTripsBackup`：保存一条 backup → 读回字段一致。
  - `FindBackup_ByIdThenName`：Id 命中优先；Id 不命中时按 `AdapterName` 命中。
  - `RemoveBackup_RemovesEntry`：移除后为空。

- [ ] **Step 2: 运行测试确认失败**（同 Task 1 命令）。
- [ ] **Step 3: 实现 `LocalIpStore.cs`**
  - JSON 用 `System.Text.Json`，`WriteIndented = true`；读取容错（缺失/空/非法 → 默认）。
  - 默认预设即四个内置值。
  - `AddPreset`：按 `Ip + PrefixLength` 去重，最新在前，最多 12。
  - 保存时 `Directory.CreateDirectory`。
- [ ] **Step 4: 运行测试确认通过。**
- [ ] **Step 5: 提交** `gui/src/H3CConfigGui.Core/LocalIpStore.cs`、测试文件。

---

### Task 3: Config Core — LocalIpElevation（管理员判断/提权执行/回读校验）

**Files:**
- Create: `gui/src/H3CConfigGui.Core/LocalIpElevation.cs`
- Test: `gui/tests/H3CConfigGui.Tests/LocalIpElevationTests.cs`

**Interfaces:**
- Consumes: `LocalIpConfig`（Task 1）、`LocalIpRequest`/`LocalIpApplyResult`。
- Produces:
  - `static class LocalIpElevation`：
    - `bool IsAdministrator()`
    - `LocalIpApplyResult Apply(LocalIpRequest request)`（阻塞；内部提权/直接执行/回读校验）
    - `internal static ProcessStartInfo BuildElevatedStartInfo(string scriptPath)`（供单测）

- [ ] **Step 1: 写失败测试**
  - `BuildElevatedStartInfo_UsesRunasAndHidden`：`Verb=="runas"`、`UseShellExecute==true`、`CreateNoWindow==true`、`Arguments` 含 `-NoProfile` 与脚本路径。
  - `IsAdministrator_DoesNotThrow`：只断言可调用。
  - `Apply_InvalidRequest_ReturnsFailureWithoutLaunch`：非法 IP → `Success=false` 且 Message 含校验错误（确保不会启动提权）。
  - `Apply_UacCancel_NotEasyToTest` 不写（用 `ParseElevationResult(exitCode=1223)` 已在 Task 1 覆盖）。

- [ ] **Step 2: 运行测试确认失败。**
- [ ] **Step 3: 实现**
  - `Apply`：先 `LocalIpConfig.Validate`，不通过直接返回失败；生成临时目录 `%TEMP%\H3CConfigGui\local-ip-<guid>`，写入 `apply.ps1` 与结果路径。
  - 已是管理员：`ProcessStartInfo("powershell.exe")` + `-NoProfile -ExecutionPolicy Bypass -File`，`UseShellExecute=false`、重定向输出、`WaitForExit`。
  - 非管理员：`UseShellExecute=true` + `Verb="runas"`；捕获 `Win32Exception.NativeErrorCode==1223` → 失败「已取消管理员授权，未做任何修改」。
  - 执行后读结果 JSON → `ParseElevationResult`；成功后 5×300ms 轮询 `ReadAdapters` + `FindAdapter` + `MatchesRequest`，匹配则成功，否则失败「命令已执行但回读校验未通过」。
  - 清理临时目录（`try/finally`）。
- [ ] **Step 4: 运行测试确认通过。**
- [ ] **Step 5: 提交。**

---

### Task 4: Config GUI — LocalIpDialog + 登录页入口

**Files:**
- Create: `gui/src/H3CConfigGui/LocalIpDialog.xaml`
- Create: `gui/src/H3CConfigGui/LocalIpDialog.xaml.cs`
- Modify: `gui/src/H3CConfigGui/LoginWindow.xaml`（第 43-45 行 `ScanBmcBtn` 之后加按钮）
- Modify: `gui/src/H3CConfigGui/LoginWindow.xaml.cs`（新增点击处理）

**Interfaces:**
- Consumes: Task 1-3 全部公开接口；`ScriptPaths.AppDataDir`。
- Produces: `partial class LocalIpDialog : HandyControl.Controls.Window`，`static void Show(Window owner, string hdmHost)`（内部自建 `LocalIpStore(Path.Combine(ScriptPaths.AppDataDir, "local-ip.json"))`）。

- [ ] **Step 1: XAML 弹窗**
  - 标题「设置本机IP」，`Width=720 Height=560`，`WindowStartupLocation=CenterOwner`，`ResizeMode=NoResize`。
  - 行：网卡下拉（`IsEditable=false`，显示 `Name — Description`，`SelectionChanged`）。
  - 信息区（只读 TextBlock）：当前 IPv4 / 掩码 / 网关 / DHCP / MAC / 状态。
  - 模式：`RadioButton` 「静态 IP」「自动获取 (DHCP)」。
  - 输入：`IpBox`、`MaskBox`（`hc:ComboBox IsEditable=True`，项为四个常用掩码）、`GatewayBox`；DHCP 时禁用。
  - 预设：`WrapPanel x:Name="PresetPanel"`，按钮点击只回填。
  - 底部：`StatusText` + 「恢复上次设置」「刷新」「应用」「取消」。
- [ ] **Step 2: 代码后置**
  - 构造：`LoadAdapters()` 填充下拉；`SelectDefaultAdapterId(adapters, hdmHost)`；`LoadPresets()`；`UpdateInfo()`；`LoadBackupState()`。
  - 切换网卡：回填该网卡当前值（静态模式；DHCP 网卡默认选 DHCP），并在无自定义值时刷新掩码。
  - 「应用」：组 `LocalIpRequest` → `LocalIpConfig.Validate` → 失败显示并返回；成功则先 `SaveBackup`（失败只提示不阻断）；`await Task.Run(() => LocalIpElevation.Apply(request))`；成功且静态时 `AddPreset` 并保存；刷新展示与状态；`_busy` 防重入。
  - 「恢复上次设置」：`FindBackup` 无记录则禁用；点击后以备份构造请求并走同一 `Apply` 流程，成功后 `RemoveBackup`。
  - 「刷新」：重新读取网卡并保持当前选中 Id（丢失则回退默认）。
  - 所有异常用 `try/catch` 显示中文错误，不得崩 UI。
- [ ] **Step 3: 登录页入口**
  - `LoginWindow.xaml` `ScanBmcBtn` 后加：
    `<Button x:Name="LocalIpBtn" Content="设置本机IP" Style="{StaticResource ButtonDefault}" Width="110" Height="34" Click="LocalIp_Click" Margin="{StaticResource Spacing.S}"/>`
  - `LoginWindow.xaml.cs`：
    `private void LocalIp_Click(object sender, RoutedEventArgs e) => LocalIpDialog.Show(this, HostBox.Text?.Trim() ?? "");`
  - 同步更新登录页说明卡片，补一句「扫描前可用『设置本机IP』把本机改到 BMC 同网段，改错可一键恢复」。
- [ ] **Step 4: 构建**
  `dotnet build gui/H3CConfigGui.sln -c Debug --nologo -v m`，预期 0 error。
- [ ] **Step 5: 提交。**

---

### Task 5: FRU Core — 镜像三个 Core 文件 + 测试

**Files:**
- Create: `gui/src/H3CFruGui.Core/LocalIpConfig.cs`（复制 Task 1，命名空间改 `H3CFruGui.Core`）
- Create: `gui/src/H3CFruGui.Core/LocalIpStore.cs`（复制 Task 2）
- Create: `gui/src/H3CFruGui.Core/LocalIpElevation.cs`（复制 Task 3）
- Test: `gui/tests/H3CFruGui.Tests/LocalIpMirrorTests.cs`

**Interfaces:**
- Produces: 与 Task 1-3 完全同名同签名的类型，位于 `H3CFruGui.Core`。

- [ ] **Step 1: 写失败测试**（`LocalIpMirrorTests.cs`）
  - `MaskToPrefix_RoundTrip`、`Validate_RejectsGatewayOutsideSubnet`、`BuildNetshCommands_Dhcp_UsesDhcp`、`LocalIpStore_DefaultPresets_ContainFourBrandNets`。
- [ ] **Step 2: 运行测试确认失败**（`H3CFruGui.Tests` 命令）。
- [ ] **Step 3: 复制三个文件并仅改命名空间。**
- [ ] **Step 4: 运行测试确认通过。**
- [ ] **Step 5: 提交。**

---

### Task 6: FRU GUI — LocalIpDialog + 连接参数区入口

**Files:**
- Create: `gui/src/H3CFruGui/LocalIpDialog.xaml`
- Create: `gui/src/H3CFruGui/LocalIpDialog.xaml.cs`
- Modify: `gui/src/H3CFruGui/MainWindow.xaml`（连接参数第 1 行 `ScanBmcBtn` 之后）
- Modify: `gui/src/H3CFruGui/MainWindow.xaml.cs`（新增点击处理）

**Interfaces:**
- Consumes: `H3CFruGui.Core` 的 Task 5 类型。
- Produces: 与 Task 4 同构的弹窗；入口 `static void Show(Window owner, string hdmHost)`，存储路径 `%AppData%\H3CFruGui\local-ip.json`。

- [ ] **Step 1: 复制 Task 4 的 XAML/代码后置，命名空间改 `H3CFruGui`，`LocalIpStore` 路径改 `Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "H3CFruGui", "local-ip.json")`。**
- [ ] **Step 2: `MainWindow.xaml` 加按钮**（`ButtonDefault`，`Content="设置本机IP"`，`Width=110`），`Click="LocalIp_Click"`。
- [ ] **Step 3: `MainWindow.xaml.cs` 加处理：`LocalIpDialog.Show(this, HostBox.Text?.Trim() ?? "");`**
- [ ] **Step 4: 构建 + 测试**
  `dotnet build gui/H3CConfigGui.sln -c Debug --nologo -v m`；
  `dotnet test gui/tests/H3CFruGui.Tests/H3CFruGui.Tests.csproj -c Debug --no-build --nologo`，预期全 PASS。
- [ ] **Step 5: 提交。**

---

### Task 7: 版本 1.12.0、需求①回归、打包与部署

**Files:**
- Modify: `h3c-bios-config/VERSION`、`h3c-bios-config/gui/VERSION`（`1.11.1` → `1.12.0`）
- Modify: `ServerSystemTest/.superpowers/sdd/2026-12-09-h3c-config-gui-plan/progress.md`（追加 Follow-up 8）

**Interfaces:**
- Consumes: 全部前序任务；需求①的 `Get-HdmDefaultCommonTargets`（已实现）。

- [ ] **Step 1: 需求①回归**
  `powershell -NoProfile -ExecutionPolicy Bypass -File .\h3c-bios-config\tests\run-all.ps1 -Filter "test-discover.ps1,test-discover-script.ps1,test-auto-discover-e2e.ps1,test-discover-vendors.ps1" -Serial`
  预期：全部 PASS。
- [ ] **Step 2: 全量构建与单测**
  依次运行 Global Constraints 中三条命令，预期 0 error、两个测试工程全 PASS。
- [ ] **Step 3: 升版本** 两处 `VERSION` 写 `1.12.0`。
- [ ] **Step 4: 打包**
  `powershell -NoProfile -ExecutionPolicy Bypass -File .\h3c-bios-config\gui\pack-config-gui.ps1`
  `powershell -NoProfile -ExecutionPolicy Bypass -File .\h3c-bios-config\pack.ps1`
  预期各产出 2 个 zip，共 4 个文件。
- [ ] **Step 5: 部署覆盖**
  复制单文件 exe、`gui/VERSION`、`scripts/*` 到 `C:\h3c-config-gui\`（沿用既有部署命令）。
- [ ] **Step 6: 冒烟**
  启动 `C:\h3c-config-gui\H3C-Config-GUI.exe`，确认登录页出现「设置本机IP」且能打开弹窗；启动 FRU GUI 确认连接参数区按钮存在。关闭窗口。
- [ ] **Step 7: 记录 progress.md 并提交。**

---

## 手工验收清单（Task 4/6 完成后）

- 非管理员双击 exe：点「应用」弹 UAC；取消后提示「已取消管理员授权，未做任何修改」，网卡未被改。
- 允许 UAC 后设置静态 `192.168.1.100/24`：`ipconfig` 立即生效；弹窗刷新显示新值；预设出现 `192.168.1.100/24`。
- 点「恢复上次设置」：网卡回到原配置；备份按钮变禁用。
- 切到 DHCP 并应用：网卡变为自动获取；回读校验通过。
- 网卡名含中文/空格时应用成功（转义正确）。
