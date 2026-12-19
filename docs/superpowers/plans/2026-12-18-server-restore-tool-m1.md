# Server Restore Tool M1 实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 做出 Server Restore Tool 的 M1（只读版）：能探测能力、采集 P0 快照、与基线比对、输出四档结论与 Markdown 报告，并有可用的 GUI 与 CLI。

**Architecture:** 新增第四套工具 `server-restore/`，沿用仓库三件套结构（Core / WPF / Tests + pack 脚本）。Core 为 net8.0 纯 C#，自带最小 Redfish GET 客户端；品牌描述直接读取 `shared/powershell/brands/*.brand.json`（构建时复制，不复制源文件）；GUI 复用 `ServerTools.Gui.Wpf` 的 `ConnectionPanel` 与主题。M1 全程只读，不写设备。

**Tech Stack:** .NET 8（net8.0 / net8.0-windows）、WPF、System.Text.Json、xUnit 2.9.2、PowerShell 5.1 打包脚本。

**Spec:** `docs/superpowers/specs/2026-12-18-server-restore-tool-design.md`

## Global Constraints

- TargetFramework：`net8.0`（Core/CLI/Tests）、`net8.0-windows`（GUI）；`Nullable` 与 `ImplicitUsings` 均 `enable`。
- Core 不引第三方 NuGet；测试工程固定 `Microsoft.NET.Test.Sdk 17.11.1`、`xunit 2.9.2`、`xunit.runner.visualstudio 2.8.2`。
- 离线可用：不下载品牌描述、不联网取文档，`brands/*.brand.json` 随构建复制进输出目录。
- 凭据不落盘：M1 只接受命令行/界面输入的口令，不写配置、不写快照、不写报告。
- 不改 `shared/**` 语义：只读 `brands/*.brand.json`；不改 `ServerTools.Gui.Core/Wpf` 现有类型。
- 不触碰 `.worktrees/**`。
- M1 只读：任何代码路径不得发出 POST/PATCH/PUT/DELETE。
- 开发期不打包、不递增 VERSION；`server-restore/VERSION` 初始写 `0.1.0` 后保持不动，验收时才打包。
- 提交信息用 `feat:` / `test:` / `refactor:` + 中文描述。
- 每个任务结束必须跑通：`powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target restore -Test`。
- 采集失败一律写 `unknowns`，不得写空值，不得抛异常中断其他域。

## Review Focus

1. **品牌差异**：`Storage` 与 `Storages`、`Systems/1` 与 `Systems/System.Embedded.1` 两种形态都会被遇到，猜错路径会让采集全空却"看起来成功"——需有探测失败即 `unknown` 的测试。
2. **空集合与 404**：无 RAID 卡、无 `AccountService`、无 `Bios.Attributes` 时，正确结果是"空/未知"，不是抛异常也不是伪造空数组——需有 404 返回 `null` 的测试。
3. **JSON 值的类型漂移**：同一属性在不同固件下可能是 `"Enabled"`、`true`、`1`，扁平化后必须统一成字符串并稳定可 diff——需有混合类型扁平化测试。
4. **型号/序列号含中文或空格**：会出现在快照目录名里，必须做文件名净化且可反查——需有中文机型落盘测试。
5. **固件升级导致属性消失**：基线有、当前没有的项，必须判为"差异"而不是"一致"——需有 `MissingInActual` 测试。
6. **脱机可用**：首次登录后断网重启，程序必须直接进主窗口且列表/报告可读；凭据失效时不能卡在空白窗口——Task 16 的手工验收第 2、4 条覆盖。

---

### Task 1: 解决方案骨架与构建入口

**Files:**
- Create: `server-restore/VERSION`
- Create: `server-restore/gui/ServerRestore.sln`
- Create: `server-restore/gui/src/ServerRestore.Core/ServerRestore.Core.csproj`
- Create: `server-restore/gui/src/ServerRestore.Core/Result.cs`
- Create: `server-restore/gui/src/ServerRestore.Cli/ServerRestore.Cli.csproj`
- Create: `server-restore/gui/src/ServerRestore.Cli/Program.cs`
- Create: `server-restore/gui/src/ServerRestoreGui/ServerRestoreGui.csproj`
- Create: `server-restore/gui/tests/ServerRestore.Tests/ServerRestore.Tests.csproj`
- Create: `server-restore/gui/tests/ServerRestore.Tests/ResultTests.cs`
- Modify: `tools/dev/build.ps1:30-48`（增加 `restore` 的 build/test 映射）

**Interfaces:**
- Produces: `ServerRestore.Core.Result<T>`，含 `static Result<T> Ok(T)`, `static Result<T> Missing(string reason)`, `static Result<T> Fail(string error)`, `bool IsOk`, `bool IsMissing`, `T Value`, `string? Error`。

- [ ] **Step 1: 写失败测试**

```csharp
public class ResultTests
{
    [Fact]
    public void Ok_exposes_value_and_flags() {
        var r = Result<int>.Ok(7);
        Assert.True(r.IsOk); Assert.False(r.IsMissing); Assert.Equal(7, r.Value);
    }

    [Fact]
    public void Missing_is_not_error() {
        var r = Result<int>.Missing("no raid card");
        Assert.False(r.IsOk); Assert.True(r.IsMissing); Assert.Equal("no raid card", r.Error);
    }

    [Fact]
    public void Fail_carries_error() {
        var r = Result<int>.Fail("http 500");
        Assert.False(r.IsOk); Assert.False(r.IsMissing); Assert.Equal("http 500", r.Error);
    }
}
```

- [ ] **Step 2: 跑测试确认失败**

Run: `dotnet test server-restore/gui/tests/ServerRestore.Tests/ServerRestore.Tests.csproj -v minimal`
Expected: 编译失败，提示 `Result<>` 不存在。

- [ ] **Step 3: 建工程与 `Result<T>`**

`Result.cs` 用 `readonly record struct Result<T>`，三个静态工厂 + `IsOk => Error is null && !IsMissing`。`ServerRestore.Cli/Program.cs` 先输出 `return 0;`。GUI 工程先给空 `App`（下一步补窗口）。

- [ ] **Step 4: 接入 build.ps1**

在 `$buildMap` 加 `restore = @('server-restore\gui\src\ServerRestore.Core\ServerRestore.Core.csproj','server-restore\gui\src\ServerRestore.Cli\ServerRestore.Cli.csproj','server-restore\gui\src\ServerRestoreGui\ServerRestoreGui.csproj')`；`$testMap` 加 `restore = @('server-restore\gui\tests\ServerRestore.Tests\ServerRestore.Tests.csproj')`；`Resolve-Targets` 的 `$valid` 与 `'all'` 展开处加入 `restore`。

- [ ] **Step 5: 跑测试确认通过**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target restore -Test`
Expected: 4 个工程全部成功，3 个用例通过。

- [ ] **Step 6: 提交**

```bash
git add server-restore tools/dev/build.ps1
git commit -m "feat: 新增 server-restore 工程骨架与构建入口"
```

---

### Task 2: 快照模型与 JSON 往返

**Files:**
- Create: `server-restore/gui/src/ServerRestore.Core/Model/*.cs`（见下）
- Create: `server-restore/gui/src/ServerRestore.Core/Serialization/SnapshotJson.cs`
- Test: `server-restore/gui/tests/ServerRestore.Tests/SnapshotJsonTests.cs`
- Test: `server-restore/gui/tests/ServerRestore.Tests/TestSnapshots.cs`（测试辅助：`P0()` 工厂、`TestPaths.BrandsDir`、`TestPaths.TempDir()`）

**Interfaces:**
- Produces:
  - `Snapshot(SnapshotMeta Meta, IdentitySection Identity, FirmwareSection Firmware, BiosSection Bios, BootSection Boot, RaidSection Raid, BmcSection Bmc)`
  - `SnapshotMeta(string SnapshotId, string Stage, DateTimeOffset CollectedAt, string CollectorVersion, IReadOnlyList<string> ChannelsUsed, IReadOnlyList<string> Unknowns, IReadOnlyList<string> Warnings)`
  - `IdentitySection(string Vendor, string Model, string SerialNumber, IReadOnlyList<CpuInfo> Cpus, int MemoryTotalGb, IReadOnlyList<NicInfo> Nics)`、`CpuInfo(string Model, int Count)`、`NicInfo(string Name, string Mac)`
  - `FirmwareSection(string Bios, string Bmc, string RaidController)`
  - `BiosSection(string? BootMode, string? SecureBoot, IReadOnlyDictionary<string,string> Attributes)`
  - `BootSection(string? Mode, IReadOnlyList<string> Order, IReadOnlyList<BootEntry> Entries)`、`BootEntry(string Name, bool Active)`
  - `RaidSection(IReadOnlyList<RaidController> Controllers)`、`RaidController(int Index, string Model, IReadOnlyList<VirtualDrive> Vds, IReadOnlyList<PhysicalDrive> Pds, bool HasForeign)`、`VirtualDrive(string Id, string Level, IReadOnlyList<int> DriveSlots)`、`PhysicalDrive(int Slot, string State)`
  - `BmcSection(IReadOnlyList<BmcUser> Users, BmcNetwork Network, IReadOnlyDictionary<string,bool> Services)`、`BmcUser(string Name, string Role, bool Enabled)`、`BmcNetwork(string Ip, bool Dhcp)`
  - `SnapshotJson.Serialize(Snapshot)` / `SnapshotJson.Deserialize(string)`（`snake_case` 输出，`JsonSerializerOptions` 单一来源）

- [ ] **Step 1: 写失败测试**

```csharp
[Fact]
public void Roundtrip_preserves_unknowns_and_chinese_model()
{
    var s = TestSnapshots.P0() with { Identity = new IdentitySection("H3C","UniServer R4970 G7","210235A1XX",[],1024,[]),
        Meta = new SnapshotMeta("id1","P0",DateTimeOffset.UnixEpoch,"0.1.0",["redfish"],["bmc.ntp"],[]) };
    var back = SnapshotJson.Deserialize(SnapshotJson.Serialize(s));
    Assert.Equal("UniServer R4970 G7", back.Identity.Model);
    Assert.Contains("bmc.ntp", back.Meta.Unknowns);
    Assert.Empty(back.Raid.Controllers);
}
```

- [ ] **Step 2: 跑测试确认失败**
- [ ] **Step 3: 实现模型与 `SnapshotJson`**

约定：字典键原样输出；`VirtualDrive` 只保留 `Id/Level/DriveSlots`（对应"有无 VD/级别/成员盘"的决策），不序列化容量/条带/缓存。

- [ ] **Step 4: 跑测试确认通过**
- [ ] **Step 5: 提交** `feat: 新增快照模型与 JSON 序列化`

---

### Task 3: 品牌目录

**Files:**
- Create: `server-restore/gui/src/ServerRestore.Core/Brands/BrandProfile.cs`
- Create: `server-restore/gui/src/ServerRestore.Core/Brands/BrandCatalog.cs`
- Modify: `server-restore/gui/src/ServerRestore.Core/ServerRestore.Core.csproj`（复制 brand json 到输出 `brands\`）
- Test: `server-restore/gui/tests/ServerRestore.Tests/BrandCatalogTests.cs`

**Interfaces:**
- Produces:
  - `BrandProfile(string Brand, string DisplayName, IReadOnlyList<string> DefaultBmcIps, IReadOnlyList<string> ManufacturerPatterns, IReadOnlyList<string> ModelPatterns, IReadOnlyList<string> StorageLinks, IReadOnlyList<string> CheckItems)`
  - `BrandCatalog.LoadFrom(string dir) -> IReadOnlyList<BrandProfile>`
  - `BrandCatalog.Match(string manufacturer, string model, IReadOnlyList<BrandProfile>) -> BrandProfile?`
  - `BrandCatalog.DefaultBrandsDirectory`（`AppContext.BaseDirectory/brands`）

- [ ] **Step 1: 写失败测试**

```csharp
[Fact] public void Loads_h3c_and_dell() {
    var all = BrandCatalog.LoadFrom(TestPaths.BrandsDir);
    Assert.Contains(all, b => b.Brand == "H3C");
    Assert.Contains(all, b => b.Brand == "DELL");
}
[Fact] public void H3c_storage_links_put_plural_first() {
    var h3c = BrandCatalog.LoadFrom(TestPaths.BrandsDir).Single(b => b.Brand == "H3C");
    Assert.Equal(new[]{"Storages","Storage"}, h3c.StorageLinks);
}
[Fact] public void Match_by_manufacturer_pattern_ignores_case() {
    var all = BrandCatalog.LoadFrom(TestPaths.BrandsDir);
    var hit = BrandCatalog.Match("New H3C Technologies", "UniServer R4970 G7", all);
    Assert.Equal("H3C", hit!.Brand);
}
[Fact] public void Match_returns_null_for_unknown_brand() {
    var all = BrandCatalog.LoadFrom(TestPaths.BrandsDir);
    Assert.Null(BrandCatalog.Match("Acme", "X1", all));
}
```

- [ ] **Step 2: 跑测试确认失败**
- [ ] **Step 3: 实现目录与匹配**

csproj 用通配链接复制：`<Content Include="..\..\..\..\shared\powershell\brands\*.brand.json" Link="brands\%(Filename)%(Extension)" CopyToOutputDirectory="PreserveNewest" />`（Core 工程位于 `server-restore/gui/src/ServerRestore.Core/`，向上四层到仓库根）。`resources.storage.links` 缺失时默认 `["Storage"]`。

- [ ] **Step 4: 跑测试确认通过**
- [ ] **Step 5: 提交** `feat: 品牌目录读取 shared brands 描述`

---

### Task 4: 最小 Redfish 客户端（只读）

**Files:**
- Create: `server-restore/gui/src/ServerRestore.Core/Transport/IRedfishClient.cs`
- Create: `server-restore/gui/src/ServerRestore.Core/Transport/RedfishClient.cs`
- Test: `server-restore/gui/tests/ServerRestore.Tests/RedfishClientTests.cs`（含 `StubHttpHandler`）

**Interfaces:**
- Produces:
  - `IRedfishClient { Task<JsonNode?> GetAsync(string path, CancellationToken ct); }`（404 返回 `null`，其他非 2xx 抛 `RedfishException`）
  - `RedfishClient(Uri baseUri, string user, string password, bool skipTlsVerify, TimeSpan timeout, int retries)`
  - `RedfishException(string message, int? statusCode)`

- [ ] **Step 1: 写失败测试**

```csharp
[Fact] public async Task Sends_basic_auth_and_parses_json() { /* 断言 Authorization 头与返回值 */ }
[Fact] public async Task Returns_null_on_404() { /* handler 返回 404 → GetAsync 为 null */ }
[Fact] public async Task Retries_500_then_throws() { /* 两次 500 → RedfishException，调用次数 == retries+1 */ }
[Fact] public async Task Throws_on_timeout() { /* handler 延迟 > timeout → RedfishException */ }
```

- [ ] **Step 2: 跑测试确认失败**
- [ ] **Step 3: 实现客户端**

只用 `HttpClient` + `HttpClientHandler`；`skipTlsVerify` 时设置 `ServerCertificateCustomValidationCallback`。重试只针对 5xx 与超时，指数退避 200ms 起。

- [ ] **Step 4: 跑测试确认通过**
- [ ] **Step 5: 提交** `feat: 只读 Redfish 客户端`

---

### Task 5: 资源定位

**Files:**
- Create: `server-restore/gui/src/ServerRestore.Core/Discovery/RedfishResources.cs`
- Create: `server-restore/gui/src/ServerRestore.Core/Discovery/ResourceLocator.cs`
- Test: `server-restore/gui/tests/ServerRestore.Tests/ResourceLocatorTests.cs`

**Interfaces:**
- Produces:
  - `RedfishResources(string SystemPath, string ManagerPath, string? StoragePath, string? BiosPath)`
  - `ResourceLocator.LocateAsync(IRedfishClient, BrandProfile, CancellationToken) -> Result<RedfishResources>`

- [ ] **Step 1: 写失败测试**（四例：`Storages` 复数、`Storage` 单数、`Systems/1` 与 `System.Embedded.1`、无 `Bios` 时 `BiosPath == null`）
- [ ] **Step 2: 跑测试确认失败**
- [ ] **Step 3: 实现定位**

逻辑：GET `/redfish/v1/Systems` 取第一个成员 → 依次尝试 `brand.StorageLinks` 拼路径，取第一个 200 → GET `SystemPath` 取 `Bios` 链接；任一关键资源失败返回 `Result.Fail` 并保留已发现部分到异常消息。

- [ ] **Step 4: 跑测试确认通过**
- [ ] **Step 5: 提交** `feat: Redfish 资源定位（Storage/Storages 双形态）`

---

### Task 6: 身份与固件采集

**Files:**
- Create: `server-restore/gui/src/ServerRestore.Core/Collect/ISectionCollector.cs`
- Create: `server-restore/gui/src/ServerRestore.Core/Collect/IdentityCollector.cs`
- Create: `server-restore/gui/src/ServerRestore.Core/Collect/FirmwareCollector.cs`
- Create: `server-restore/gui/tests/ServerRestore.Tests/Fixtures/*.json`
- Test: `server-restore/gui/tests/ServerRestore.Tests/IdentityCollectorTests.cs`

**Interfaces:**
- Produces:
  - `ISectionCollector<T> { string Domain { get; } Task<Result<T>> CollectAsync(IRedfishClient c, RedfishResources r, CancellationToken ct); }`
  - `IdentityCollector`、`FirmwareCollector`

- [ ] **Step 1: 写失败测试**

```csharp
[Fact] public async Task Reads_vendor_model_serial() { /* 断言三段值 */ }
[Fact] public async Task Missing_serial_becomes_missing_result_not_empty_string() { /* Result.IsMissing */ }
[Fact] public async Task Firmware_reads_bios_and_bmc_versions() { /* Bios 与 Manager 固件 */ }
```

- [ ] **Step 2: 跑测试确认失败**
- [ ] **Step 3: 实现采集**

字段缺失或空串 → `Result<T>.Missing("<domain>.<field> 为空")`，由上层写入 `unknowns`；不返回空字符串冒充成功。

- [ ] **Step 4: 跑测试确认通过**
- [ ] **Step 5: 提交** `feat: 采集身份与固件域`

---

### Task 7: BIOS 与启动采集

**Files:**
- Create: `server-restore/gui/src/ServerRestore.Core/Collect/BiosCollector.cs`
- Create: `server-restore/gui/src/ServerRestore.Core/Collect/BootCollector.cs`
- Test: `server-restore/gui/tests/ServerRestore.Tests/BiosCollectorTests.cs`

**Interfaces:**
- Produces: `BiosCollector`、`BootCollector`（实现 `ISectionCollector<BiosSection>` / `<BootSection>`）

- [ ] **Step 1: 写失败测试**

```csharp
[Fact] public async Task Attributes_flatten_mixed_types_to_string() {
    // {"SecureBoot": true, "BootMode": "UEFI", "Num": 1}
    // 期望 attributes["SecureBoot"] == "true"
}
[Fact] public async Task Missing_attributes_yields_missing() { /* Bios 无 Attributes → IsMissing */ }
[Fact] public async Task Boot_mode_from_override() { /* BootSourceOverrideTarget 映射 */ }
```

- [ ] **Step 2: 跑测试确认失败**
- [ ] **Step 3: 实现采集**（`Attributes` 逐键 `JsonValue.ToString()`，统一成 `"true"/"false"/"1"`）
- [ ] **Step 4: 跑测试确认通过**
- [ ] **Step 5: 提交** `feat: 采集 BIOS 与启动域`

---

### Task 8: RAID 采集（范围收窄）

**Files:**
- Create: `server-restore/gui/src/ServerRestore.Core/Collect/RaidCollector.cs`
- Test: `server-restore/gui/tests/ServerRestore.Tests/RaidCollectorTests.cs`

**Interfaces:**
- Produces: `RaidCollector : ISectionCollector<RaidSection>`

**约束（来自决策）：** 只采 `有无 VD`、`VD 级别`、`VD 成员盘槽位`；不采容量、条带、缓存策略。

- [ ] **Step 1: 写失败测试**

```csharp
[Fact] public async Task Reads_level_and_slots_only() {
    // Volumes: RAID10, Links.Drives 含两个 Drives 成员
    Assert.Equal("RAID10", vd.Level);
    Assert.Equal(new[]{0,1}, vd.DriveSlots);
}
[Fact] public async Task No_storage_resource_returns_missing_not_error() { /* IsMissing */ }
[Fact] public async Task Empty_volumes_is_ok_with_zero_vds() { /* IsOk 且 Controllers[0].Vds 为空 */ }
```

- [ ] **Step 2: 跑测试确认失败**
- [ ] **Step 3: 实现采集**

槽位从 `Drives` 资源的 `Oem.*.Slot` 或 `Id` 尾号解析；解析不出时写 `unknowns` 且该 VD 仍记录 `Level`。

- [ ] **Step 4: 跑测试确认通过**
- [ ] **Step 5: 提交** `feat: 采集 RAID 拓扑（级别与成员盘）`

---

### Task 9: BMC 采集

**Files:**
- Create: `server-restore/gui/src/ServerRestore.Core/Collect/BmcCollector.cs`
- Test: `server-restore/gui/tests/ServerRestore.Tests/BmcCollectorTests.cs`

**Interfaces:**
- Produces: `BmcCollector : ISectionCollector<BmcSection>`

- [ ] **Step 1: 写失败测试**

```csharp
[Fact] public async Task Reads_users_and_network() { /* 用户数、DHCP 标志、IP */ }
[Fact] public async Task AccountService_forbidden_marks_domain_unknown() { /* 403 → IsMissing("bmc.users") */ }
[Fact] public async Task Services_default_false_when_absent() { /* 键缺失不报错 */ }
```

- [ ] **Step 2: 跑测试确认失败**
- [ ] **Step 3: 实现采集**（`AccountService/Accounts`、`Managers/{id}/EthernetInterfaces`、`Managers/{id}/NetworkProtocol`）
- [ ] **Step 4: 跑测试确认通过**
- [ ] **Step 5: 提交** `feat: 采集 BMC 用户与网络域`

---

### Task 10: 采集编排与快照落盘

**Files:**
- Create: `server-restore/gui/src/ServerRestore.Core/Collect/SnapshotCollector.cs`
- Create: `server-restore/gui/src/ServerRestore.Core/Store/SnapshotStore.cs`
- Create: `server-restore/gui/src/ServerRestore.Core/Store/PathSafe.cs`
- Test: `server-restore/gui/tests/ServerRestore.Tests/SnapshotCollectorTests.cs`
- Test: `server-restore/gui/tests/ServerRestore.Tests/SnapshotStoreTests.cs`

**Interfaces:**
- Produces:
  - `SnapshotCollector`（无参构造，内部持有七个域采集器）
  - `Task<Snapshot> CollectAsync(IRedfishClient, RedfishResources, string stage, CancellationToken)`
  - `SnapshotStore(string rootDir)`、`string Save(Snapshot)`、`Snapshot Load(string path)`、`IReadOnlyList<Snapshot> ListBySerial(string sn)`
  - `PathSafe.Sanitize(string) -> string`

- [ ] **Step 1: 写失败测试**

```csharp
[Fact] public async Task One_domain_missing_does_not_abort_others() {
    // 让 BMC 返回 Missing，其余正常 → Snapshot 完整且 Meta.Unknowns 含 "bmc.users"
}
[Fact] public void Save_uses_model_and_sn_and_never_overwrites() {
    // 同 SN 存两次 → P0.json 与 P0-2.json
}
[Fact] public void Chinese_model_is_sanitized_but_readable() {
    // "浪潮 英信 NF5180M6" → 目录名不含非法字符
}
```

- [ ] **Step 2: 跑测试确认失败**
- [ ] **Step 3: 实现编排与存储**（并行执行各域采集，聚合 unknowns，落盘 `<root>/<model>/<sn>/<stage>.json`）
- [ ] **Step 4: 跑测试确认通过**
- [ ] **Step 5: 提交** `feat: 采集编排与快照落盘`

---

### Task 11: 能力探测

**Files:**
- Create: `server-restore/gui/src/ServerRestore.Core/Probe/ProbeReport.cs`
- Create: `server-restore/gui/src/ServerRestore.Core/Probe/CapabilityProbe.cs`
- Test: `server-restore/gui/tests/ServerRestore.Tests/CapabilityProbeTests.cs`

**Interfaces:**
- Produces:
  - `CapabilityResult(string Name, CapabilityState State, string? Via, string? Reason)`、`enum CapabilityState { Native, Degraded, Unavailable }`
  - `ProbeReport(string Host, string Brand, string? Model, string? Serial, RedfishResources? Resources, IReadOnlyList<CapabilityResult> Capabilities)`
  - `CapabilityProbe.RunAsync(string host, string user, string password, bool skipTls, CancellationToken) -> Task<ProbeReport>`

- [ ] **Step 1: 写失败测试**

```csharp
[Fact] public async Task Reports_read_capabilities_and_never_write() { /* 断言无 POST/PATCH 记录 */ }
[Fact] public async Task Unknown_brand_still_reports_host_and_reason() { /* Brand="UNKNOWN" 且 Capabilities 全 Unavailable */ }
```

- [ ] **Step 2: 跑测试确认失败**
- [ ] **Step 3: 实现探测**（连通 → 品牌 → 资源 → 各域可读性；M1 只探测读能力，写能力一律 `Unavailable` 并注明"仅 M2 实现"）
- [ ] **Step 4: 跑测试确认通过**
- [ ] **Step 5: 提交** `feat: 能力探测（只读）`

---

### Task 12: 差异引擎

**Files:**
- Create: `server-restore/gui/src/ServerRestore.Core/Diff/SnapshotFlattener.cs`
- Create: `server-restore/gui/src/ServerRestore.Core/Diff/DiffItem.cs`
- Create: `server-restore/gui/src/ServerRestore.Core/Diff/DiffEngine.cs`
- Test: `server-restore/gui/tests/ServerRestore.Tests/DiffEngineTests.cs`

**Interfaces:**
- Produces:
  - `IReadOnlyDictionary<string,string> SnapshotFlattener.Flatten(Snapshot)`（键如 `bios.attributes.SecureBoot`、`raid.controllers[0].vds[0].level`）
  - `enum DiffKind { Changed, MissingInActual, MissingInBaseline }`
  - `DiffItem(string Domain, string Path, string? Baseline, string? Actual, DiffKind Kind)`
  - `DiffEngine.Compare(Snapshot baseline, Snapshot actual) -> IReadOnlyList<DiffItem>`

- [ ] **Step 1: 写失败测试**

```csharp
[Fact] public void Detects_changed_value() { /* bios.boot_mode Legacy→UEFI */ }
[Fact] public void Missing_in_actual_is_reported_not_ignored() { /* 基线项消失 */ }
[Fact] public void Ignores_volatile_keys() { /* meta.collected_at / meta.snapshot_id 不入 diff */ }
[Fact] public void Flatten_is_type_stable_across_bool_and_string() { /* "true" 与 true 等价 */ }
```

- [ ] **Step 2: 跑测试确认失败**
- [ ] **Step 3: 实现扁平化与比较**（数组用下标；空集合用 `<none>` 占位以避免"消失即无差异"）
- [ ] **Step 4: 跑测试确认通过**
- [ ] **Step 5: 提交** `feat: 快照差异引擎`

---

### Task 13: 规则引擎与四档结论

**Files:**
- Create: `server-restore/gui/src/ServerRestore.Core/Verify/RuleSet.cs`
- Create: `server-restore/gui/src/ServerRestore.Core/Verify/RuleEvaluator.cs`
- Create: `server-restore/gui/src/ServerRestore.Core/Verify/Verdict.cs`
- Create: `server-restore/gui/src/ServerRestore.Core/rules/default.rules.json`（随构建复制）
- Test: `server-restore/gui/tests/ServerRestore.Tests/RuleEvaluatorTests.cs`

**Interfaces:**
- Produces:
  - `enum Verdict { Pass, PassWithNotes, Fail, Unverified }`
  - `Rule(string Id, string Class, string Path, RuleOperator Op, string? Expected, string OnFail, string? Message)`
  - `enum RuleOperator { Equals, IsEmpty, CountIsZero, Exists }`
  - `RuleVerdict(string RuleId, string Status, string? Message)`
  - `VerifyReport(Verdict Overall, IReadOnlyList<RuleVerdict> Results, IReadOnlyList<DiffItem> Diffs)`
  - `RuleEvaluator.Evaluate(Snapshot actual, Snapshot? baseline, RuleSet rules) -> VerifyReport`

- [ ] **Step 1: 写失败测试**

```csharp
[Fact] public void Any_r2_failure_makes_overall_fail() { /* 有 VD → Fail */ }
[Fact] public void Missing_baseline_yields_unverified_not_pass() { /* baseline=null → Unverified */ }
[Fact] public void Missing_rule_target_downgrades_to_note() { /* onMissing=Note */ }
[Fact] public void Unknown_domain_prevents_pass() { /* unknowns 含 bmc.users → 至少 PassWithNotes */ }
```

- [ ] **Step 2: 跑测试确认失败**
- [ ] **Step 3: 实现规则集与求值**（先判 R2，再 R1，再 R3；R4 只记录）
- [ ] **Step 4: 跑测试确认通过**
- [ ] **Step 5: 提交** `feat: 规则引擎与四档结论`

---

### Task 14: Markdown 报告

**Files:**
- Create: `server-restore/gui/src/ServerRestore.Core/Report/MarkdownReportWriter.cs`
- Test: `server-restore/gui/tests/ServerRestore.Tests/MarkdownReportWriterTests.cs`

**Interfaces:**
- Produces: `MarkdownReportWriter.Write(VerifyReport report, Snapshot actual, Snapshot? baseline) -> string`

- [ ] **Step 1: 写失败测试**

```csharp
[Fact] public void Includes_verdict_and_check_table() { /* 含 "结论" 与 "| 规则 |" */ }
[Fact] public void Lists_unknowns_section() { /* names unknown domain */ }
[Fact] public void Escapes_pipe_in_values() { /* 值含 | 不破表 */ }
```

- [ ] **Step 2: 跑测试确认失败**
- [ ] **Step 3: 实现报告**（结论、阶段表、检查项表、差异与说明、未验证项、取证路径）
- [ ] **Step 4: 跑测试确认通过**
- [ ] **Step 5: 提交** `feat: Markdown 验收报告`

---

### Task 15: CLI 命令与退出码

**Files:**
- Create: `server-restore/gui/src/ServerRestore.Cli/CommandLine.cs`
- Create: `server-restore/gui/src/ServerRestore.Cli/ExitCodes.cs`
- Modify: `server-restore/gui/src/ServerRestore.Cli/Program.cs`
- Test: `server-restore/gui/tests/ServerRestore.Tests/CommandLineTests.cs`

**Interfaces:**
- Produces:
  - `CommandLine.Parse(string[] args) -> ParsedCommand`（`probe|capture|verify|report`）
  - `ExitCodes.Ok=0, ArgError=1, VerifyFailed=2, Guarded=3, Unverified=4, Interrupted=5`

- [ ] **Step 1: 写失败测试**

```csharp
[Fact] public void Parses_capture_with_host_and_out() { }
[Fact] public void Unknown_command_returns_arg_error() { }
[Fact] public void Verify_with_fail_verdict_maps_to_exit_2() { }
[Fact] public void Verify_with_unverified_maps_to_exit_4() { }
```

- [ ] **Step 2: 跑测试确认失败**
- [ ] **Step 3: 实现解析与命令分发**（`probe`/`capture`/`verify`/`report` 调 Core；口令从 `--password-file` 或交互读，不接受明文参数写入日志）
- [ ] **Step 4: 跑测试确认通过**
- [ ] **Step 5: 提交** `feat: CLI 四个子命令与退出码`

---

### Task 16: GUI 壳（登录一次后脱机可用）

**Files:**
- Create: `server-restore/gui/src/ServerRestoreGui/App.xaml`、`App.xaml.cs`
- Create: `server-restore/gui/src/ServerRestoreGui/LoginWindow.xaml`、`LoginWindow.xaml.cs`
- Create: `server-restore/gui/src/ServerRestoreGui/MainWindow.xaml`、`MainWindow.xaml.cs`
- Create: `server-restore/gui/src/ServerRestore.Core/Connect/ConnectionMemory.cs`（放 Core：net8.0，测试工程可直接覆盖；GUI 只消费）
- Create: `server-restore/gui/src/ServerRestoreGui/AppPaths.cs`
- Modify: `server-restore/gui/src/ServerRestoreGui/ServerRestoreGui.csproj`（引用 Core + `ServerTools.Gui.Wpf`）

**Interfaces:**
- Consumes: `ServerTools.Gui.Wpf.ConnectionPanel`、`ThemeLoader`；`ServerTools.Gui.Core.FileCredentialStore`、`LoginPreferencesStore`、`HostNormalizer`
- Produces:
  - `ConnectionProfile(string Host, string User, string Password)`
  - `ConnectionMemory`：`bool TryRestore(out ConnectionProfile? p)`、`void Remember(ConnectionProfile p)`、`void Forget()`
  - `LoginWindow.ShowDialog() -> bool`（真为已连接）

**行为要求（来自 2026-12-18 决策）：**

- 首启无记忆主机 → 强制登录；成功后 `Remember` 再进主窗口。
- 再次启动 → `TryRestore` 成功则**直接进主窗口，不联网**。
- 主窗口的列表/历史报告/离线校验不需要活动会话。
- 在线动作（采集/探测/在线校验）无会话时弹 `ConnectionPanel` 对话框补登录。

- [ ] **Step 1: 先写连接记忆的单元测试（可离线跑）**

```csharp
[Fact] public void Remember_then_TryRestore_returns_same_host() { /* 用临时目录隔离 FileCredentialStore */ }
[Fact] public void TryRestore_returns_false_when_no_preference() { }
[Fact] public void Forgot_clears_preference() { }
```

- [ ] **Step 2: 实现 `ConnectionMemory`（复用共享凭据存储），跑测试通过**

- [ ] **Step 3: 登录页 + 启动决策**

`App.OnStartup`：`TryRestore` 成功 → `MainWindow`；失败 → `LoginWindow` → 成功 `Remember` → `MainWindow`。登录页只放 `ConnectionPanel` + 一个"连接"按钮，窗口居中。

- [ ] **Step 4: 主窗口（脱机可用）**

三段：顶部连接状态条（当前主机 + `[切换/连接]`）、中部机器列表（`SnapshotStore.ListBySerial` 汇总）、底部按钮：`采集基线`、`在线校验`、`离线校验`、`查看报告`。
无活动会话时，`采集基线`/`在线校验` 先弹登录对话框；`离线校验`/`查看报告` 直接可用。

- [ ] **Step 5: 接 Core**

`采集基线` → `CapabilityProbe` → `SnapshotCollector` → `SnapshotStore.Save`；`校验` → 取 P0 与最新快照 → `DiffEngine` + `RuleEvaluator` → `MarkdownReportWriter` 写 `report-<ts>.md` 并打开。

- [ ] **Step 6: 构建 + 手工验收（必须包含脱机用例）**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File tools\dev\build.ps1 -Target restore -Test`
手工检查：
1. 首次启动出现登录页，登录成功进主窗口；
2. **拔网线后重启程序，直接进主窗口，机器列表与历史报告仍可看**；
3. 点"采集基线"在断网时应提示连接失败而不是崩溃；
4. 点"离线校验"在断网时应正常出结论。

- [ ] **Step 7: 提交** `feat: GUI 登录一次后脱机可用`

---

### Task 17: 打包、文档与真机冒烟

**Files:**
- Create: `server-restore/gui/pack-gui.ps1`
- Create: `server-restore/README.md`
- Create: `server-restore/docs/使用手册-命令版.md`
- Modify: `tools/dev/deploy.ps1`（增加 `-Target restore`）

**Interfaces:**
- Produces: `server-restore/dist/server-restore-gui.zip`

- [ ] **Step 1: 写打包脚本**（参照 `h3c-bios-config/gui/pack-config-gui.ps1`：publish → 复制 `brands\`、`rules\`、`VERSION` → 打 zip）
- [ ] **Step 2: 打一次包核对内容**

Run: `powershell -NoProfile -ExecutionPolicy Bypass -File server-restore\gui\pack-gui.ps1`
Expected: zip 内含 exe、`brands\*.brand.json`（≥7 个）、`rules\default.rules.json`、`VERSION`。

- [ ] **Step 3: 真机冒烟（有真机，必做）**

对一台 H3C 机器执行：`probe` → `capture --stage P0` → 再 `capture --stage P0`（第二份）→ `verify`。
Expected: 两份快照 diff 为空（除 `meta` 易变项）；`verify` 结论 `Pass`。

- [ ] **Step 4: 提交** `docs: server-restore M1 打包与使用手册`

---

## 自检（写完后执行）

- 规格覆盖：M1 的 probe / capture / verify / report / GUI / 打包均有对应任务；OS 域在 M1 明确不采（P0 在装机前，无系统可采），符合设计。
- 类型一致性：`Result<T>`、`RedfishResources`、`Snapshot`、`VerifyReport`、`Verdict` 在前后任务中命名一致。
- Review Focus 六条均已落到具体任务（Task 5 / 8 / 7 / 10 / 12 / 16）。
- 比例：本计划以"签名 + 断言 + 命令"为主，未抄写实现体。
