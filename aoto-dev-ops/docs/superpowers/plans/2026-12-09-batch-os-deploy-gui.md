# 批量装系统 GUI Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use: superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 为 `aoto-dev-ops` 构建 WPF GUI，可视化 discover/prepare/install/status/retry/cleanup/bmc-account 全流程，并保持口令不落明文、多品牌可扩展、测试可自动运行。

**Architecture:** `AotoDevOpsGui`（WPF，薄 code-behind）→ `AotoDevOpsGui.Core`（纯 .NET 8，负责参数装配、子进程调用、JSON/plan/journal 解析、CSV/配置/凭据/品牌）；GUI 只通过 `Batch-OSDeploy.ps1 -Json` 与 CLI 交互。`Tests → Core`，集成测试调用真实 CLI 的 `-Mock`/`-MockRuntime`。

**Tech Stack:** .NET 8（`net8.0-windows` WPF + `net8.0` Core）、HandyControl 3.5.1、System.Text.Json、`System.Security.Cryptography.ProtectedData` 8.0.0、xUnit、PowerShell 5.1。

**Spec:** `aoto-dev-ops/docs/superpowers/specs/2026-12-09-batch-os-deploy-gui-design.md`

## Global Constraints

- 不修改 `aoto-dev-ops/Batch-OSDeploy.ps1`、`scripts/`、`vendor/`、`tests/` 的任何现有文件与行为。
- GUI 只通过 CLI 公开契约交互；不直接调用 Redfish，不重写 CLI 逻辑。
- 口令不得出现在参数列表、日志、`cmdlog.txt`、异常消息、计划文件中；统一经 `LogRedactor`。
- DPAPI 必须使用 `CurrentUser` 作用域且熵为 `$null`，与 CLI `Read-BatCredentials` / `Read-BatSystemSecrets` 兼容。
- `hosts.csv` 是唯一目标来源；GUI 不得自行扩大主机集合。
- 破坏性动作必须显式确认后才传 `-Yes`。
- Core 不引用 WPF；UI 不拼参数、不解析 JSON、不读写 CSV/凭据。
- 新增/更新文档：`gui/README.md`、`aoto-dev-ops/README.md`、`docs/operation-manual.md`。
- 打包递增共享 `VERSION` 到 1.2.0，产出两个 zip；不把 GUI 塞进 CLI 包。

## Review Focus

1. **口令泄漏**：进程命令行、`cmdlog.txt`、异常、UI 日志中不得出现测试哨兵；临时 `run.ps1` 执行后必须删除。
2. **DPAPI 兼容**：C# 加密结果必须能被 CLI 的 PowerShell 代码用 `$null` 熵解密；反之亦然。
3. **白名单**：GUI 任何路径都不得把 `hosts.csv` 之外的主机加入计划或执行。
4. **取消与进程树**：停止/关闭窗口必须 `Kill(entireProcessTree: true)`，不残留 PowerShell 子进程。
5. **journal 基线**：retry 时不得重放旧最终状态；只消费启动后新增行。
6. **编码**：所有 PowerShell 调用输出 UTF-8，中文 `reason` 不乱码。
7. **打包幂等**：连续两次打包 zip 条目一致，且不含 tests/docs/superpowers/凭据。

---

### Task 1: 工程骨架与最小可运行窗口

**Files:**
- Create: `aoto-dev-ops/gui/AotoDevOpsGui.sln`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/AotoDevOpsGui.Core.csproj`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui/AotoDevOpsGui.csproj`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui/Program.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui/App.xaml`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui/App.xaml.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui/app.manifest`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui/MainWindow.xaml`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui/MainWindow.xaml.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui/Themes/DesignSystem.xaml`
- Create: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/AotoDevOpsGui.Tests.csproj`
- Create: `aoto-dev-ops/gui/run-gui-tests.ps1`

**Interfaces:**
- Consumes: 无。
- Produces:
  - 可构建的三工程解决方案，命名空间 `AotoDevOpsGui` / `AotoDevOpsGui.Core` / `AotoDevOpsGui.Tests`。
  - `run-gui-tests.ps1 [-Integration]`：执行 `dotnet test`，`-Integration` 追加 `Category=Integration`。
  - 窗口含 6 个 Tab 占位：连接 / 发现 / 主机与计划 / 执行 / 账号 / 日志。

- [ ] **Step 1: 创建工程文件**

`AotoDevOpsGui.Core.csproj`：

```xml
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>net8.0</TargetFramework>
    <Nullable>enable</Nullable>
    <ImplicitUsings>enable</ImplicitUsings>
    <RootNamespace>AotoDevOpsGui.Core</RootNamespace>
  </PropertyGroup>
  <ItemGroup>
    <InternalsVisibleTo Include="AotoDevOpsGui.Tests" />
  </ItemGroup>
  <ItemGroup>
    <PackageReference Include="System.Security.Cryptography.ProtectedData" Version="8.0.0" />
  </ItemGroup>
</Project>
```

`AotoDevOpsGui.csproj`（要点）：

```xml
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>WinExe</OutputType>
    <TargetFramework>net8.0-windows</TargetFramework>
    <UseWPF>true</UseWPF>
    <Nullable>enable</Nullable>
    <ImplicitUsings>enable</ImplicitUsings>
    <AssemblyName>Aoto-DevOps-Gui</AssemblyName>
    <RootNamespace>AotoDevOpsGui</RootNamespace>
    <StartupObject>AotoDevOpsGui.Program</StartupObject>
    <ApplicationManifest Condition="'$(Configuration)'=='Release'">app.manifest</ApplicationManifest>
    <PublishSingleFile>true</PublishSingleFile>
    <SelfContained>true</SelfContained>
    <RuntimeIdentifier>win-x64</RuntimeIdentifier>
    <IncludeNativeLibrariesForSelfExtract>true</IncludeNativeLibrariesForSelfExtract>
    <EnableCompressionInSingleFile>true</EnableCompressionInSingleFile>
    <DebugType>none</DebugType>
  </PropertyGroup>
  <ItemGroup><PackageReference Include="HandyControl" Version="3.5.1" /></ItemGroup>
  <ItemGroup><ProjectReference Include="..\AotoDevOpsGui.Core\AotoDevOpsGui.Core.csproj" /></ItemGroup>
</Project>
```

`AotoDevOpsGui.Tests.csproj`：`net8.0-windows`、`IsPackable=false`、xUnit + Microsoft.NET.Test.Sdk + xunit.runner.visualstudio，`ProjectReference` 指向 Core，`InternalsVisibleTo` 由 Core 提供。

- [ ] **Step 2: 最小窗口与入口**

`Program.cs` 设置 PerMonitorV2 DPI 与软件渲染后启动 `App`；`App.xaml.cs` 挂 `DispatcherUnhandledException` 写 `%AppData%\AotoDevOpsGui\app.log` 并 `MessageBox` 提示；`MainWindow` 用 `TabControl` 放 6 个占位 `TabItem`。`app.manifest` Release 用 `requireAdministrator` + PerMonitorV2，Debug 不存在（`asInvoker`）。

- [ ] **Step 3: 测试脚本**

`run-gui-tests.ps1`：

```powershell
param([switch]$Integration)
$root = Split-Path -Parent $PSScriptRoot
$filter = if ($Integration) { '' } else { 'Category!=Integration' }
$args = @('test', (Join-Path $root 'AotoDevOpsGui.sln'), '-c', 'Release', '--nologo')
if ($filter) { $args += @('--filter', $filter) }
& dotnet @args
exit $LASTEXITCODE
```

- [ ] **Step 4: 验证构建**

Run: `dotnet build aoto-dev-ops/gui/AotoDevOpsGui.sln -c Release`
Expected: 0 error。

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/gui/run-gui-tests.ps1`
Expected: 0 error（暂无测试，允许 0 个用例）。

- [ ] **Step 5: Commit**

```bash
git add aoto-dev-ops/gui
git commit -m "chore(aoto-dev-ops-gui): 三工程骨架与最小窗口"
```

---

### Task 2: 进程执行与日志脱敏

**Files:**
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Runtime/ProcessResult.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Runtime/ProcessRunner.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Runtime/ProcessRunnerOptions.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Logging/LogRedactor.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Logging/AppLogger.cs`
- Create: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Runtime/ProcessRunnerTests.cs`
- Create: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Logging/LogRedactorTests.cs`

**Interfaces:**
- Consumes: 无。
- Produces:
  - `Task<ProcessResult> ProcessRunner.RunAsync(string fileName, IReadOnlyList<string> arguments, ProcessRunnerOptions options, CancellationToken ct)`
  - `ProcessRunnerOptions { WorkingDirectory, Environment, Timeout, OnStdOut, OnStdErr }`
  - `ProcessResult { ExitCode, StdOut, StdErr, TimedOut, Canceled, Duration }`
  - `string LogRedactor.Redact(string text)`
  - `AppLogger`：`Info/Warn/Error`，滚动写 `%AppData%\AotoDevOpsGui\app.log`。

- [ ] **Step 1: 写失败测试**

`LogRedactorTests` 断言：

```csharp
[Theory]
[InlineData("-Pass 'secret'", "secret")]
[InlineData("-NewPass 'n3w'", "n3w")]
[InlineData("cifs://user:p%40ss@10.0.0.1/share/a.iso", "p%40ss")]
public void RedactsSecrets(string input, string secret)
{
    var output = LogRedactor.Redact(input);
    Assert.DoesNotContain(secret, output);
    Assert.Contains("***", output);
}
```

`ProcessRunnerTests`：用临时 `.ps1` 输出中文与退出码，断言 UTF-8、`ExitCode=3`、stderr 捕获；取消一个 `Start-Sleep 30` 脚本，断言 `Canceled=true` 且 5 秒内返回。

- [ ] **Step 2: 运行测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/gui/run-gui-tests.ps1`
Expected: FAIL（类型不存在）。

- [ ] **Step 3: 实现**

- `ProcessRunner`：`ProcessStartInfo` 设 `CreateNoWindow=true`、`UseShellExecute=false`、`RedirectStandardOutput/Error=true`、`StandardOutputEncoding=StandardErrorEncoding=UTF8`；逐行异步读取回调；`CancellationToken.Register(() => Kill(entireProcessTree:true))`；超时同样杀进程树并标记 `TimedOut`。
- `LogRedactor`：正则覆盖 `-Pass\s+'[^']*'`、`-NewPass\s+'[^']*'`、`pass(word)?=[^&;\s]+`、`cifs://[^:]+:[^@]+@`，替换为 `***`；先复制再替换，避免误伤。
- `AppLogger`：目录不存在则创建；单文件 5MB 滚动 3 份；写入前调用 `LogRedactor.Redact`。

- [ ] **Step 4: 运行测试确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/gui/run-gui-tests.ps1`
Expected: PASS。

- [ ] **Step 5: Commit**

```bash
git add aoto-dev-ops/gui
git commit -m "feat(aoto-dev-ops-gui): 进程执行与日志脱敏"
```

---

### Task 3: CLI 参数、口令注入与客户端

**Files:**
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Cli/ArgsBuilder.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Cli/CliArgBuilder.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Cli/CliExceptions.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Cli/PowerShellInvoker.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Cli/BatchCliClient.cs`
- Create: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Cli/ArgsBuilderTests.cs`
- Create: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Cli/CliArgBuilderTests.cs`
- Create: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Cli/PowerShellInvokerTests.cs`

**Interfaces:**
- Consumes: `ProcessRunner`。
- Produces:
  - `static string ArgsBuilder.Join(IEnumerable<string> args)`：单引号包裹、内部单引号翻倍。
  - `CliArgBuilder` 方法：
    - `BuildDiscover(string user, IEnumerable<string> brands)`
    - `BuildPrepare(string os, string iso, string hostsCsv, string outputDir, string? profile, string? credentialsFile)`
    - `BuildInstall(string plan, int concurrency, int timeoutSec, bool yes, bool onlyFailed, bool stopOnError)`
    - `BuildStatus(string plan)`
    - `BuildRetry(string plan, int concurrency, int timeoutSec, bool yes, bool stopOnError)`
    - `BuildCleanup(string plan, bool yes)`
    - `BuildBmcAccount(string plan, string action, string user, string role, bool yes)`
    - 全部附带 `-Json`；所有路径先 `Path.GetFullPath`。
  - `PowerShellInvoker.InvokeAsync(string cliPath, string command, IReadOnlyList<string> args, string? secret, string? newSecret, ProcessRunnerOptions options, CancellationToken ct)`
  - `BatchCliClient` 7 个强类型方法，返回 `ProcessResult`，退出码 2 抛 `CliCommandException`。

- [ ] **Step 1: 写失败测试**

```csharp
[Fact]
public void BrandsJoinedAsSingleValue()
{
    var args = new CliArgBuilder().BuildDiscover("admin", new[] { "H3C", "XorcoreBMC" });
    Assert.Contains("-Brands", args);
    Assert.Contains("H3C,XorcoreBMC", args);
    Assert.Single(args, a => a == "-Brands");
}

[Fact]
public void RetryForcesOnlyFailedAndTimeout()
{
    var args = new CliArgBuilder().BuildRetry(@"C:\p\plan.json", 4, 1800, yes: true, stopOnError: false);
    Assert.Contains("-OnlyFailed", args);
    Assert.Contains("-InstallTimeoutSec", args);
    Assert.Contains("1800", args);
}

[Fact]
public void PathsAreAbsolute()
{
    var args = new CliArgBuilder().BuildStatus("relative/plan.json");
    Assert.Contains(Path.GetFullPath("relative/plan.json"), args);
}

[Fact]
public void ConcurrencyMustBePositive()
{
    Assert.Throws<CliValidationException>(() => new CliArgBuilder().BuildInstall("p.json", 0, 3600, false, false, false));
}
```

`PowerShellInvokerTests`：临时 CLI 脚本把 `$env:AOTO_GUI_SECRET` 写入文件；断言 `run.ps1` 清理、返回内容正确、临时目录不存在；`cmdlog` 不含哨兵。

- [ ] **Step 2: 运行测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/gui/run-gui-tests.ps1`
Expected: FAIL。

- [ ] **Step 3: 实现**

`PowerShellInvoker`：

1. 在 `%TEMP%\AotoDevOpsGui\<guid>\run.ps1` 写：

```powershell
[Console]::OutputEncoding=[Text.Encoding]::UTF8
& '<cli>' -Command <cmd> <args> -Pass $env:AOTO_GUI_SECRET -NewPass $env:AOTO_GUI_NEW_SECRET
exit $LASTEXITCODE
```

仅在 `secret` 非空时拼 `-Pass`，`newSecret` 同理。
2. `File.SetAccessControl` 使用 `WindowsIdentity.GetCurrent().User` 仅授 `Read/Write`，移除继承；非 Windows 跳过。
3. 以 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File run.ps1` 调用 `ProcessRunner`，环境变量注入口令；工作目录为 CLI 目录。
4. `finally` 删除临时目录；捕获删除失败只记日志。
5. 记录 `cmdlog.txt` 时用 `LogRedactor.Redact`。

`BatchCliClient`：封装 `InvokeAsync`，`ExitCode==2` 抛 `CliCommandException(command, exitCode, stderr)`，其余原样返回。

- [ ] **Step 4: 运行测试确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/gui/run-gui-tests.ps1`
Expected: PASS。

- [ ] **Step 5: Commit**

```bash
git add aoto-dev-ops/gui
git commit -m "feat(aoto-dev-ops-gui): CLI 参数与安全口令注入"
```

---

### Task 4: 结果解析、计划与 journal

**Files:**
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Models/*.cs`（按命令的结果模型）
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Parsing/JsonResultParser.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Parsing/PlanReader.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Parsing/JournalTailer.cs`
- Create: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Fixtures/*.json`
- Create: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Parsing/JsonResultParserTests.cs`
- Create: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Parsing/PlanReaderTests.cs`
- Create: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Parsing/JournalTailerTests.cs`

**Interfaces:**
- Consumes: `CliArgBuilder` 产出的命令约定。
- Produces:
  - `DiscoverResult { Candidates }`、`PrepareResult { PlanId, PlanPath, Hosts, Allowed }`、`InstallBatchResult { PlanId, PlanPath, Total, Done, Failed, Skipped, Resumed, Results, SummaryCsv, SummaryMd }`、`StatusResult { PlanId, PlanPath, Total, Done, Failed, Skipped, JournalCount, Hosts }`、`CleanupResult { PlanId, Cleaned, Failed, Results }`、`BmcAccountResult { PlanId, Action, Role, Total, Ok, Failed, Results }`
  - `PlanFile`、`PlanHost`
  - `JournalEntry { Ts, Ip, State, Reason, Attempt, StartedAt, FinishedAt, Evidence }`
  - `JournalTailer(string path)`：`IReadOnlyList<JournalEntry> ReadNew()`；`Reset()`。

- [ ] **Step 1: 准备金样并写失败测试**

用真实 CLI 生成（提交到 `Fixtures/`，删除 `outputs/` 内临时文件）：

```powershell
$tmp = Join-Path $env:TEMP ("gui-fixtures-" + [guid]::NewGuid())
New-Item -ItemType Directory $tmp | Out-Null
& powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/Batch-OSDeploy.ps1 discover -User u -Pass p -Json -Mock > "$tmp/discover.json"
```

断言：精确字段名；额外字段容忍；BOM 与前置日志行；坏 JSON 抛 `CliResultParseException` 且消息含 4KB 截断。

`JournalTailerTests`：

```csharp
[Fact]
public void IgnoresLinesBeforeBaseline()
{
    var path = TempFile();
    File.WriteAllText(path, OldFinalLine);          // 模拟 retry 前的旧行
    var tailer = new JournalTailer(path);           // 构造时记录基线
    File.AppendAllText(path, NewStageLine);
    var entries = tailer.ReadNew();
    Assert.Single(entries);
    Assert.Equal("PRECHECK", entries[0].State);
}

[Fact]
public void KeepsPartialLineForNextRead()
{
    File.WriteAllText(path, "{\"ts\":\"t\",\"ip\":\"1.1.1.1\"");
    var tailer = new JournalTailer(path);
    Assert.Empty(tailer.ReadNew());
    File.AppendAllText(path, ",\"state\":\"START\"}\n");
    Assert.Single(tailer.ReadNew());
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/gui/run-gui-tests.ps1`
Expected: FAIL。

- [ ] **Step 3: 实现**

- `JsonResultParser`：`FindLastJsonObject` 从末尾做括号配对（忽略字符串内括号），提取后 `JsonSerializer.Deserialize`，`PropertyNameCaseInsensitive=true`；字段缺失给默认值；坏 JSON 抛 `CliResultParseException`。
- `PlanReader`：`JsonNode` 读取，容忍未知字段；`Share`、`Raid`、`Firmware`、`Windows` 可为空但保留原始节点。
- `JournalTailer`：构造时 `FileInfo.Length` 作为基线；`ReadNew` 用 `FileStream(FileShare.ReadWrite)` 定位偏移，只消费 `\n` 结尾行；长度小于偏移则归零重读；`JsonSerializer` 失败写 `Debug.WriteLine` 并跳过。

- [ ] **Step 4: 运行测试确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/gui/run-gui-tests.ps1`
Expected: PASS。

- [ ] **Step 5: Commit**

```bash
git add aoto-dev-ops/gui
git commit -m "feat(aoto-dev-ops-gui): 结果解析、计划与 journal 增量读取"
```

---

### Task 5: hosts.csv、deploy.json 与品牌注册表

**Files:**
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Models/HostEntry.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Models/DeployProfile.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Config/HostsCsvService.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Config/DeployProfileService.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Brands/IBrandProvider.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Brands/BrandRegistry.cs`
- Create: `aoto-dev-ops/gui/brands/h3c.brand.json`
- Create: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Config/HostsCsvServiceTests.cs`
- Create: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Config/DeployProfileServiceTests.cs`
- Create: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Brands/BrandRegistryTests.cs`

**Interfaces:**
- Consumes: `JsonResultParser`（不直接依赖）。
- Produces:
  - `IReadOnlyList<HostEntry> HostsCsvService.Load(string path)`；`void Save(string path, IEnumerable<HostEntry>)`；`IReadOnlyList<string> Validate(IEnumerable<HostEntry>)`；`void WriteTemplate(string path)`。
  - `DeployProfile DeployProfileService.Load(string path)`；`void Save(string path, DeployProfile profile)`（保留未知字段）；`IReadOnlyList<string> Validate(DeployProfile, string os, string iso)`。
  - `BrandRegistry(string brandsDir)`：`All`、`Find(string idOrAlias)`、`ValidateHost(HostEntry)`。
  - `IBrandProvider { Id, DisplayName, Aliases, SupportsDiscover, DefaultFirmwareMin, CredentialRefMode, VendorLibRelativePath, ValidateHost }`。

- [ ] **Step 1: 写失败测试**

- CSV：空文件、仅表头、重复 IP、非法 IP、中文备注含逗号、BOM、未知列保留。
- deploy.json：读取后保存必须保留未知字段 `callback`；ISO 父目录等于 `share.path` 通过，父目录为子目录时校验失败。
- 品牌：内置 H3C 兜底；加载 `h3c.brand.json`；重复 id 跳过并诊断；别名匹配 `HDM`。

- [ ] **Step 2: 运行测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/gui/run-gui-tests.ps1`
Expected: FAIL。

- [ ] **Step 3: 实现**

- `HostsCsvService` 用 `CsvHelper` 或手写解析（含引号字段）；保存 UTF-8 BOM；`ip` 校验正则 + 每段 0–255；写入临时文件后 `File.Replace` 保留备份。
- `DeployProfileService` 用 `JsonNode` 读改写，保留未知字段；`Validate` 用 `Path.GetFullPath` 后 `string.Equals(isoDir, sharePath, OrdinalIgnoreCase)`。
- `BrandRegistry` 扫描 `brandsDir/*.brand.json`，非法项跳过并记录；始终合并内置 H3C；`CredentialRefMode` 固定 `hostIp`。

- [ ] **Step 4: 运行测试确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/gui/run-gui-tests.ps1`
Expected: PASS。

- [ ] **Step 5: Commit**

```bash
git add aoto-dev-ops/gui
git commit -m "feat(aoto-dev-ops-gui): CSV、配置与品牌注册表"
```

---

### Task 6: DPAPI 凭据服务与 CLI 兼容性验证

**Files:**
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Security/CredentialsFileService.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Security/DpapiProtector.cs`
- Create: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Security/CredentialsFileServiceTests.cs`
- Create: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Security/DpapiCompatibilityTests.cs`

**Interfaces:**
- Consumes: `ProcessRunner`。
- Produces:
  - `DpapiProtector.Protect(string plain)` / `Unprotect(string dpapi)`
  - `CredentialsFileService.Load(path)` → `CredentialsDocument`（`Hosts: Dictionary<string, CredentialEntry>`、`Share`、`System`）
  - `Save(path, doc)`、`ValidateForPrepare(os)`、`ValidateForInstall(plan)`
  - `CredentialEntry { User, Pass, HasPass }`；`SystemCredential { SysUser, SysPassword, RootPassword, SshPublicKey }`

- [ ] **Step 1: 写失败测试**

- 明文保存后读回，`pass` 以 `dpapi:` 开头；
- `DpapiProtector` 往返；
- 备份文件存在；
- `system` 缺 `sysPassword` 时 `ValidateForPrepare("windows")` 报错，Kylin 缺 `rootPassword` 报错；
- 非 Windows 平台跳过 DPAPI 用例。

`DpapiCompatibilityTests`（必须有）：

```csharp
[Fact]
public void CliCanDecryptGuiEncryptedHostCredential()
{
    var file = WriteCreds(new() { ["10.0.0.1"] = new("admin", DpapiProtector.Protect("p@ss")) });
    var script = $@"
. '{CliPath("scripts/Bat-Plan.ps1")}'
$c = Read-BatCredentials -Path '{file}'
$c['10.0.0.1'].pass
";
    var result = RunPowerShell(script);
    Assert.Equal(0, result.ExitCode);
    Assert.Contains("p@ss", result.StdOut);
}

[Fact]
public void CliCanDecryptGuiEncryptedSystemCredential()
{
    // 同上，调用 Read-BatSystemSecrets，断言 sysPassword
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/gui/run-gui-tests.ps1`
Expected: FAIL。

- [ ] **Step 3: 实现**

- `DpapiProtector` 必须：

```csharp
ProtectedData.Protect(Encoding.UTF8.GetBytes(plain), null, DataProtectionScope.CurrentUser);
```

- `CredentialsFileService`：读 `JsonNode` 保留未知键；写时先 `.tmp` 再替换；更新前备份；空密码表示“不修改”；`HasPass` 判断 `pass` 非空。
- 预校验：`share` 在 prepare/install/cleanup 必填；`system.sysUser/sysPassword` 必填；Kylin `rootPassword` 必填；`bmc-account` 不要求 `system/share`。

- [ ] **Step 4: 运行测试确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/gui/run-gui-tests.ps1`
Expected: PASS，且 `DpapiCompatibilityTests` 未跳过（Windows）。

- [ ] **Step 5: Commit**

```bash
git add aoto-dev-ops/gui
git commit -m "feat(aoto-dev-ops-gui): DPAPI 凭据服务与 CLI 解密兼容测试"
```

---

### Task 7: UI 外壳、环境检查与发现页

**Files:**
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Runtime/ScriptLocator.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Runtime/EnvironmentChecker.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Config/AppSettingsStore.cs`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui/Views/ConnectionView.xaml(.cs)`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui/Views/DiscoverView.xaml(.cs)`
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui/MainWindow.xaml(.cs)`
- Create: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Runtime/ScriptLocatorTests.cs`
- Create: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Runtime/EnvironmentCheckerTests.cs`

**Interfaces:**
- Consumes: `BatchCliClient`、`JsonResultParser`、`AppSettingsStore`。
- Produces:
  - `ScriptLocator.FindCli(string exeDir)`：exe 同目录 → 逐级向上查找 `Batch-OSDeploy.ps1`。
  - `EnvironmentChecker.Check(AppSettings)` → `EnvironmentReport { Items[] }`，每项 `{ Name, Ok, Detail }`。
  - `AppSettingsStore.Load/Save` → `%AppData%\AotoDevOpsGui\settings.json`（不含口令）。
  - `ConnectionView`：CLI/PowerShell/输出目录/用户名/口令/凭据文件/品牌/环境检查。
  - `DiscoverView`：执行 discover、结果表、加入 `hosts.csv`。

- [ ] **Step 1: 写失败测试**

`ScriptLocatorTests`：构造 `bin/Debug/net8.0-windows/` 多层临时目录，把 `Batch-OSDeploy.ps1` 放上层，断言找到；找不到返回 null。
`EnvironmentCheckerTests`：CLI 缺失、PowerShell 路径不存在、输出目录不可写分别产生失败项；正常路径全 Ok。
`AppSettingsStoreTests`（可并入）：保存后不包含 `Pass` 字段。

- [ ] **Step 2: 运行测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/gui/run-gui-tests.ps1`
Expected: FAIL。

- [ ] **Step 3: 实现 UI**

- `MainWindow` 注入共享 `AppState`（`BatchCliClient`、`AppSettings`、`BrandRegistry`），6 个 Tab 指向 6 个 `UserControl`。
- `ConnectionView`：启动时自动探测并检查；口令 `PasswordBox` 不写设置；环境检查结果用 `ItemsControl` 显示红/绿。
- `DiscoverView`：调用 `BuildDiscover` + `PowerShellInvoker`，结果绑定 `DataGrid`；加入 CSV 时调用 `HostsCsvService`，已存在 IP 跳过并提示；退出码 1/2 显示 stderr 摘要。
- 运行中禁用相关按钮；错误统一走 `AppLogger` + Growl。

- [ ] **Step 4: 验证构建与测试**

Run: `dotnet build aoto-dev-ops/gui/AotoDevOpsGui.sln -c Release`
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/gui/run-gui-tests.ps1`
Expected: 均通过（UI 不启动进程的测试仍需通过）。

- [ ] **Step 5: Commit**

```bash
git add aoto-dev-ops/gui
git commit -m "feat(aoto-dev-ops-gui): 连接、环境检查与发现页"
```

---

### Task 8: 主机与计划页

**Files:**
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui/Views/PlanView.xaml(.cs)`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui/Dialogs/CredentialsDialog.xaml(.cs)`
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui/MainWindow.xaml(.cs)`
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Config/AppSettingsStore.cs`（记住最近 plan/output）

**Interfaces:**
- Consumes: `HostsCsvService`、`DeployProfileService`、`CredentialsFileService`、`CliArgBuilder`、`BatchCliClient`。
- Produces:
  - 主机表格增删改、导入/导出、模板；保存前全表校验。
  - `deploy.json` 表单（share/raid/firmware/windows/callback/OS/ISO），保持未知字段。
  - “生成计划”：要求输出目录为空或不存在；调用 prepare；显示不确定进度并可取消；成功切执行页并填 `planPath`。
  - `CredentialsDialog`：主机 / `share` / `system` 三区，DPAPI 保存与预校验。

- [ ] **Step 1: 写失败测试（Core 侧）**

补充 `HostsCsvServiceTests`/`DeployProfileServiceTests` 覆盖：保存后重新加载一致、未知字段保留、空输出目录检查（`PlanOutputValidator.IsUsable` 新增到 Core）。

- [ ] **Step 2: 运行测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/gui/run-gui-tests.ps1`
Expected: FAIL。

- [ ] **Step 3: 实现 UI**

- 主机表用 `DataGrid` + `ObservableCollection<HostEntry>`；单元格校验用 `IDataErrorInfo`，保存时再全表校验。
- 配置表单与 `DeployProfile` 双向绑定；ISO 选择用 `OpenFileDialog`。
- prepare 时禁用按钮、显示进度条、`CancellationToken`；取消后提示“计划可能已生成”。
- 计划生成后记录 `LastPlanPath`；主机/配置修改后 `IsPlanStale=true`，执行页顶部黄条提示。
- 凭据对话框密码框留空表示不修改；保存成功后只显示“已加密保存”。

- [ ] **Step 4: 验证构建与测试**

Run: `dotnet build aoto-dev-ops/gui/AotoDevOpsGui.sln -c Release`
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/gui/run-gui-tests.ps1`
Expected: 通过。

- [ ] **Step 5: Commit**

```bash
git add aoto-dev-ops/gui
git commit -m "feat(aoto-dev-ops-gui): 主机清单、安装配置与凭据编辑"
```

---

### Task 9: 执行、BMC 账号与日志页

**Files:**
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui/Views/ExecuteView.xaml(.cs)`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui/Views/BmcAccountView.xaml(.cs)`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui/Views/LogView.xaml(.cs)`
- Create: `aoto-dev-ops/gui/src/AotoDevOpsGui.Core/Runtime/SleepGuard.cs`
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui/MainWindow.xaml(.cs)`
- Modify: `aoto-dev-ops/gui/src/AotoDevOpsGui/Views/PlanView.xaml(.cs)`（切换后刷新）

**Interfaces:**
- Consumes: `BatchCliClient`、`JsonResultParser`、`JournalTailer`、`PlanReader`、`CredentialsFileService`。
- Produces:
  - `ExecuteView`：install/retry/status/cleanup；并发/超时/StopOnError/危险确认；实时 journal 阶段；结果表；停止；结束后自动 status 刷新；`DONE_UNVERIFIED` 提示；失败高亮重试。
  - `BmcAccountView`：读取 `plan.credentialsFile` 预校验；执行 `bmc-account`；结果表；执行后清空口令框。
  - `LogView`：合并日志、级别过滤、搜索、复制、打开目录。
  - `SleepGuard`：`SetThreadExecutionState`，`IDisposable`。

- [ ] **Step 1: 写失败测试（Core 侧）**

- `status` 合并：`StatusHost` 缺 `startedAt/evidence` 时 UI 视图模型返回 `-`（新增 `HostRunView.From(...)` 并单测）。
- `CredentialsFileService.ValidateForInstall` 在缺少某台 `bmcCredRef` 时返回该 IP 列表。
- `SleepGuard` 在非 Windows 不抛异常。

- [ ] **Step 2: 运行测试确认失败**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/gui/run-gui-tests.ps1`
Expected: FAIL。

- [ ] **Step 3: 实现 UI**

- 执行前校验：计划存在、`allowed` 主机数 > 0、危险操作确认（列出 `allowReinstall=false` 主机）、`system`/`share` 凭据预校验。
- 运行期间：禁用 install/retry/cleanup/bmc-account；`status` 与日志可用；`DispatcherTimer` 500ms 驱动 `JournalTailer.ReadNew()`；阶段映射到中文；更新结果表与日志。
- 结束后：调用 `status`，按 plan 刷新；展示 summary 路径；失败主机高亮并启用“重试失败”。
- 停止：取消 `CancellationToken`，杀进程树，提示执行 `cleanup`。
- 关闭窗口：若有任务，确认后取消并杀进程树。
- `BmcAccountView` 新口令只存内存，执行后清空；日志中不出现。
- `LogView` 数据源为内存环形缓冲 + 追加文件读取；所有文本经 `LogRedactor`。

- [ ] **Step 4: 验证构建与测试**

Run: `dotnet build aoto-dev-ops/gui/AotoDevOpsGui.sln -c Release`
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/gui/run-gui-tests.ps1`
Expected: 通过。

- [ ] **Step 5: Commit**

```bash
git add aoto-dev-ops/gui
git commit -m "feat(aoto-dev-ops-gui): 执行监控、BMC 账号与日志页"
```

---

### Task 10: 集成测试（真实 CLI + Mock）

**Files:**
- Create: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Integration/CliIntegrationTests.cs`
- Create: `aoto-dev-ops/gui/tests/AotoDevOpsGui.Tests/Integration/CliTestContext.cs`
- Modify: `aoto-dev-ops/gui/run-gui-tests.ps1`（`-Integration` 加 `Category=Integration`）

**Interfaces:**
- Consumes: `BatchCliClient`、`JsonResultParser`、`JournalTailer`。
- Produces: 可重复、无网络的端到端契约测试；找不到 CLI/PS 时 `Skip` 并输出原因。

- [ ] **Step 1: 写集成测试**

`[Trait("Category","Integration")]`，临时目录建 `hosts.csv`/`credentials.json`/`deploy.json`，按顺序执行：

1. `help` → 0；
2. 非法参数 → 2；
3. `discover -Mock -Json` → 2 候选；
4. `prepare -Mock` → plan 文件与主机数；
5. `install -MockRuntime` 用 `JournalTailer` 采集阶段，断言 `DONE_UNVERIFIED`；旧行不重放；
6. `status -Json` → 计数一致；
7. 手动把一台改 `FAILED` 后 `retry -MockRuntime` → 只重跑该台；
8. `cleanup -Mock -Yes`；
9. `bmc-account -Mock -Yes` → `created`；
10. 哨兵 `GUI_SENTINEL_...` 通过 `AOTO_GUI_SECRET` 注入，断言 `cmdlog`/日志/异常均不含；
11. 启动 `install -MockRuntime` 后 2 秒取消 → `Canceled`，无残留 `powershell` 子进程。

- [ ] **Step 2: 运行集成测试**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/gui/run-gui-tests.ps1 -Integration`
Expected: PASS；若 CLI 不存在则明确 Skip。

- [ ] **Step 3: Commit**

```bash
git add aoto-dev-ops/gui
git commit -m "test(aoto-dev-ops-gui): 真实 CLI Mock 全流程集成测试"
```

---

### Task 11: 打包、版本与文档

**Files:**
- Create: `aoto-dev-ops/gui/pack-gui.ps1`
- Modify: `aoto-dev-ops/VERSION`（1.1.0 → 1.2.0）
- Create: `aoto-dev-ops/gui/README.md`
- Modify: `aoto-dev-ops/README.md`
- Modify: `aoto-dev-ops/docs/operation-manual.md`

**Interfaces:**
- Consumes: `dotnet publish` 产物。
- Produces:
  - `dist/aoto-dev-ops-gui.zip`
  - `dist/aoto-dev-ops-gui-v<version>.zip`
  - 两个 zip 条目一致，含：exe、VERSION、`Batch-OSDeploy.ps1`、`scripts/`、`templates/`、`config/*.sample.*`、`vendor/`、`gui/brands/h3c.brand.json`、`docs/operation-manual.md`、`README.md`。

- [ ] **Step 1: 实现打包脚本**

- 读 `aoto-dev-ops/VERSION`，校验 `^\d+\.\d+\.\d+$`；
- `dotnet publish gui/src/AotoDevOpsGui -c Release -r win-x64 --self-contained true`；
- staging 目录复制产物与 CLI 运行文件；
- 生成两个 zip（无版本号/带版本号）；
- `Compare-Object` 条目清单，不一致则抛错；
- 排除 `tests/`、`docs/superpowers/`、`.superpowers/`、`dist/`、`outputs/`、`*.bak*`、`credentials.json`。

- [ ] **Step 2: 更新文档**

- `gui/README.md`：构建、运行、测试、打包、目录说明、DPAPI 限制。
- `README.md`：GUI 章节（安装包、首次配置、环境检查）。
- `operation-manual.md`：GUI 全流程、停止/清理、`DONE_UNVERIFIED` 抽查、凭据维护。

- [ ] **Step 3: 连续两次打包验证**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/gui/pack-gui.ps1`
Run: 再次执行同一命令
Expected: 两次均成功，zip 条目一致；`VERSION` 为 1.2.0。

- [ ] **Step 4: Commit**

```bash
git add aoto-dev-ops/gui aoto-dev-ops/VERSION aoto-dev-ops/README.md aoto-dev-ops/docs/operation-manual.md
git commit -m "build(aoto-dev-ops-gui): 单文件打包、版本 1.2.0 与文档"
```

---

### Task 12: 最终验证与整支复查

**Files:**
- 无新增；仅修复复查发现的问题。

**Interfaces:**
- Consumes: 前 11 个任务产物。
- Produces: 可交付结论。

- [ ] **Step 1: 全量构建与测试**

Run: `dotnet build aoto-dev-ops/gui/AotoDevOpsGui.sln -c Release`
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/gui/run-gui-tests.ps1`
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/gui/run-gui-tests.ps1 -Integration`
Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/tests/run-tests.ps1`（确认未破坏 CLI）
Expected: 全部通过。

- [ ] **Step 2: 打包与条目核对**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File aoto-dev-ops/gui/pack-gui.ps1`
Expected: 两个 zip 生成，条目一致，无测试/文档敏感目录。

- [ ] **Step 3: 手工冒烟（Mock）**

按 `gui/README.md` 启动 exe：环境检查 → discover -Mock → 加入 CSV → prepare -Mock → install -MockRuntime → 观察阶段 → status → retry → cleanup → bmc-account -Mock。核对 GUI 与 `status -Json` 一致。

- [ ] **Step 4: 整支复查**

新 reviewer 复查全部改动，重点：口令泄漏、DPAPI 兼容、取消/进程树、白名单、journal 基线、打包排除项。发现问题按小步修复并重跑对应测试。

- [ ] **Step 5: Commit（如有修复）**

```bash
git add aoto-dev-ops/gui aoto-dev-ops/VERSION
git commit -m "fix(aoto-dev-ops-gui): 复查修复"
```
