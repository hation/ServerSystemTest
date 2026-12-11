# FRU GUI 查看同步 / 备份去重 / 扫描对齐 实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 查看成功后切到修改页无需二次连接；登录时按内容去重自动生成快照备份；扫描 BMC 完整对齐配置 GUI（范围/密码/超时/scanned 明细）。

**Architecture:** 解析与备份逻辑下沉到 `H3CFruGui.Core`（纯函数、可单测），GUI 只做状态编排：主窗口保存"查看快照 + 发起时的连接上下文"，`TabMain` 切页时比较上下文并渲染；扫描对话框自持进程，结束后由主窗口回填。脚本侧零改动。

**Tech Stack:** .NET 8 WPF（net8.0-windows）、HandyControl 3.5.1、xunit、PowerShell 5.1 脚本（仅调用，不修改）。

**Spec:** `docs/superpowers/specs/2026-12-10-fru-gui-sync-backup-scan-design.md`

## Global Constraints

- 不修改 `scripts/*.ps1` 的 param 契约；只使用既有参数 `-User/-Pass/-TimeoutSec/-ScanRanges/-Json/-OutDir/-BackupFile`。
- 不改 `H3CConfigGui`；新增代码命名空间统一 `H3CFruGui.Core` / `H3CFruGui`。
- 不新增 NuGet 依赖；保持 net8.0-windows + HandyControl 3.5.1。
- 备份文件必须与脚本格式一致：单行 JSON、UTF-8 BOM、只含 `result.Writable` 键、跳过空值与 `N/A`、附 `sn`/`host`，可被 `H3C-FRU.ps1 -Action Set -JsonFile` 恢复。
- 不做全量回归；每个任务只跑列出的 `--filter` 定向用例与构建。
- 所有面向用户文案为简体中文；密码相关日志必须经 `LogRedactor` / `FruArgsBuilder.Redact` 打码。
- 执行方式固定 Subagent-driven development：每任务独立实现 → 新 reviewer 复查 → 下一任务，结尾整支复查。

## Review Focus

1. **同步上下文漏比 IPMI 配置**：查看时启用 IPMI、切页前关闭 IPMI，若仍自动同步，用户会以为编辑的是新通道读到的值。`SameIpmi` 必须比较 Enabled/Preferred/Port/Tool/User（不含 Pass），Task 3 手测覆盖。
2. **去重占位值口径不一致**：设备某可写字段为 `N/A`/空时，快照跳过该键、提交比较却带上它，会导致重复备份或错误跳过。`AreSameFields` 两端统一过滤，Task 2 用例覆盖。
3. **跳过备份后恢复入口消失**：不传 `-BackupFile` 时 `result.backupFile` 为空，若直接覆盖 `_lastBackupFile` 会清掉复用路径。Task 3 规定"空值不覆盖"。
4. **扫描取消/关闭竞态**：关闭对话框时进程未终止，或取消后返回的结果仍写入 UI。Task 4 关闭即杀进程树、`_cancelled` 后不解析结果。
5. **主机/账号比较口径**：`https://10.1.1.1/` 与 `10.1.1.1` 应视为同一台，用户名区分大小写。Task 2/3 用 `NormalizeHost` + `StringComparison.Ordinal`。

## File Structure

| 文件 | 动作 | 职责 |
|---|---|---|
| `gui/src/H3CFruGui.Core/ScanRangeParser.cs` | 新建（移植） | 扫描范围拆分/规范化 |
| `gui/src/H3CFruGui.Core/DiscoverParser.cs` | 重写（对齐配置 GUI） | 解析 `candidates[]` 与 `scanned[]` |
| `gui/src/H3CFruGui.Core/FruArgsBuilder.cs` | 修改 | `Discover` 新签名（密码/范围/超时） |
| `gui/src/H3CFruGui.Core/ScanRangesStore.cs` | 新建 | `scan-ranges.json` 读写（容错） |
| `gui/src/H3CFruGui.Core/BackupManager.cs` | 修改 | `Latest` / `EnsureSnapshot` / `TryReadFieldValues` / `AreSameFields` |
| `gui/src/H3CFruGui/MainWindow.xaml.cs` | 修改 | 查看快照、切页同步、提交去重、扫描接线 |
| `gui/src/H3CFruGui/MainWindow.xaml` | 修改 | 按钮/提示文案 |
| `gui/src/H3CFruGui/ScanRangeDialog.xaml(.cs)` | 新建 | 扫描范围/密码/超时/结果表格 |
| `gui/src/H3CFruGui/ScriptPaths.cs` | 修改 | `ScanRangesPath` |
| `gui/tests/H3CFruGui.Tests/*.cs` | 新建/追加 | 定向单测 |

---

### Task 1: Core 扫描解析、参数、范围持久化

**Files:**
- Create: `gui/src/H3CFruGui.Core/ScanRangeParser.cs`
- Create: `gui/src/H3CFruGui.Core/ScanRangesStore.cs`
- Modify: `gui/src/H3CFruGui.Core/DiscoverParser.cs`（整文件替换为 `H3CConfigGui.Core/DiscoverParser.cs` 内容，命名空间不变）
- Modify: `gui/src/H3CFruGui.Core/FruArgsBuilder.cs:77-85`
- Modify: `gui/src/H3CFruGui/MainWindow.xaml.cs:375-382`（仅改为新签名，对话框在 Task 4 接入）
- Test: `gui/tests/H3CFruGui.Tests/ScanRangeParserTests.cs`（新建）
- Test: `gui/tests/H3CFruGui.Tests/ScanRangesStoreTests.cs`（新建）
- Test: `gui/tests/H3CFruGui.Tests/DiscoverParserTests.cs`（追加）
- Test: `gui/tests/H3CFruGui.Tests/FruArgsBuilderTests.cs`（追加）

**Interfaces:**
- Produces: `ScanRangeParser.Parse(string?) -> IReadOnlyList<string>`、`SplitRaw(string?) -> IReadOnlyList<string>`、`LooksLikeRange(string?) -> bool`。
- Produces: `DiscoverResult.Scanned : IReadOnlyList<DiscoverScannedItem>`；`DiscoverScannedItem.Ip/Port/Status/Found/AuthRequired/Vendor/Product/Serial/Source`、`LoginBase`、`SourceText`。
- Produces: `FruArgsBuilder.Discover(string user, string? pass, IReadOnlyList<string>? scanRanges, int timeoutSec, string outDir)`。
- Produces: `ScanRangesStore.Load(string path) -> IReadOnlyList<string>`、`Save(string path, IEnumerable<string> ranges)`。

- [ ] **Step 1: 写失败用例（扫描范围）**

```csharp
public class ScanRangeParserTests
{
    [Fact]
    public void Parse_ThreeOctets_ExpandsToSlash24()
        => Assert.Equal(new[] { "192.168.1.0/24" }, ScanRangeParser.Parse("192.168.1"));

    [Fact]
    public void Parse_FourOctets_ExpandsToSlash32()
        => Assert.Equal(new[] { "10.0.0.10/32" }, ScanRangeParser.Parse("10.0.0.10"));

    [Fact]
    public void Parse_CidrKeptAndDuplicatesRemoved()
        => Assert.Equal(new[] { "10.0.0.0/24", "192.168.1.0/24" },
            ScanRangeParser.Parse("10.0.0.0/24, 10.0.0.0/24；192.168.1"));

    [Fact]
    public void SplitRaw_SplitsCommaChineseCommaSemicolon()
        => Assert.Equal(new[] { "192.168.1", "192.168.2", "10.0.0.0/24" },
            ScanRangeParser.SplitRaw("192.168.1,192.168.2；10.0.0.0/24"));

    [Fact]
    public void Parse_Empty_ReturnsEmpty()
        => Assert.Empty(ScanRangeParser.Parse("  "));
}
```

- [ ] **Step 2: 写失败用例（scanned / 参数 / 持久化）**

`DiscoverParserTests` 追加：

```csharp
[Fact]
public void Parse_ScannedItems_PopulatesRowsAndLoginBase()
{
    const string json = """
    {"success":true,"count":1,"candidates":[],"scanned":[
      {"ip":"10.0.0.10","port":443,"status":"ok","found":true,"authRequired":false,
       "vendor":"H3C","product":"HDM","serial":"SN1","source":"subnet"},
      {"ip":"10.0.0.11","port":80,"status":"timeout","found":false,"authRequired":false,
       "vendor":"","product":"","serial":"","source":"subnet"}]}
    """;
    var r = DiscoverParser.Parse(TempJson(json));
    Assert.Equal(2, r.Scanned.Count);
    Assert.Equal("https://10.0.0.10", r.Scanned[0].LoginBase);
    Assert.Equal("http://10.0.0.11:80", r.Scanned[1].LoginBase);
    Assert.Equal("网段", r.Scanned[0].SourceText);
    Assert.False(r.Scanned[1].Found);
}

[Fact]
public void Parse_WithoutScanned_ReturnsEmptyList()
    => Assert.Empty(DiscoverParser.Parse(TempJson("""{"success":true,"count":0,"candidates":[]}""")).Scanned);
```

`FruArgsBuilderTests` 追加：

```csharp
[Fact]
public void Discover_WithPassRangesTimeout_AssemblesFixedOrder()
    => Assert.Equal(@"-User admin -Pass pwd -TimeoutSec 30 -ScanRanges 10.0.0.0/24,10.0.0.0/25 -Json -OutDir C:\out",
        FruArgsBuilder.Discover("admin", "pwd", new[] { "10.0.0.0/24", "10.0.0.0/25" }, 30, @"C:\out"));

[Fact]
public void Discover_EmptyPassAndNullRanges_OmitsThemKeepsTimeout()
    => Assert.Equal(@"-TimeoutSec 15 -Json -OutDir C:\out",
        FruArgsBuilder.Discover("", null, null, 15, @"C:\out"));
```

`ScanRangesStoreTests`：

```csharp
public class ScanRangesStoreTests
{
    [Fact]
    public void SaveThenLoad_RoundTrips()
    {
        var path = Path.Combine(Path.GetTempPath(), $"ranges-{Guid.NewGuid():N}.json");
        try
        {
            ScanRangesStore.Save(path, new[] { "192.168.1", "10.0.0.0/24" });
            Assert.Equal(new[] { "192.168.1", "10.0.0.0/24" }, ScanRangesStore.Load(path));
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void Load_MissingOrCorrupt_ReturnsEmpty()
    {
        var path = Path.Combine(Path.GetTempPath(), $"ranges-{Guid.NewGuid():N}.json");
        Assert.Empty(ScanRangesStore.Load(path));
        File.WriteAllText(path, "{not json");
        try { Assert.Empty(ScanRangesStore.Load(path)); }
        finally { File.Delete(path); }
    }
}
```

- [ ] **Step 3: 运行用例确认失败**

Run: `dotnet test gui/tests/H3CFruGui.Tests/H3CFruGui.Tests.csproj --filter "FullyQualifiedName~ScanRangeParserTests|FullyQualifiedName~ScanRangesStoreTests|FullyQualifiedName~DiscoverParserTests|FullyQualifiedName~FruArgsBuilderTests"`
Expected: 编译失败（`ScanRangeParser`/`ScanRangesStore`/`Scanned`/新 `Discover` 不存在）。

- [ ] **Step 4: 移植 `ScanRangeParser` 与新版 `DiscoverParser`**

直接复制 `gui/src/H3CConfigGui.Core/ScanRangeParser.cs` 与 `DiscoverParser.cs` 到 `gui/src/H3CFruGui.Core/`，仅把文件内的 `namespace H3CConfigGui.Core;` 改为 `namespace H3CFruGui.Core;`，其余代码（含 BOM）原样保留。

- [ ] **Step 5: 扩展 `FruArgsBuilder.Discover`**

```csharp
/// <summary>BMC 自动嗅探：<c>[-User u] [-Pass p] -TimeoutSec n [-ScanRanges r1,r2] -Json -OutDir dir</c>。</summary>
public static string Discover(string user, string? pass, IReadOnlyList<string>? scanRanges, int timeoutSec, string outDir)
{
    var a = new List<string>();
    if (!string.IsNullOrEmpty(user)) { a.Add("-User"); a.Add(user); }
    if (!string.IsNullOrEmpty(pass)) { a.Add("-Pass"); a.Add(pass); }
    a.Add("-TimeoutSec"); a.Add(timeoutSec.ToString());
    if (scanRanges is { Count: > 0 }) { a.Add("-ScanRanges"); a.Add(string.Join(",", scanRanges)); }
    a.Add("-Json");
    a.Add("-OutDir"); a.Add(outDir);
    return ArgsBuilder.JoinArgs(a);
}
```

`MainWindow.ScanBmc_Click` 暂改调用：`FruArgsBuilder.Discover(user, null, null, 15, outDir)`（Task 4 再替换为对话框）。

- [ ] **Step 6: 新增 `ScanRangesStore`**

```csharp
/// <summary>上次扫描范围持久化：JSON 字符串数组；缺文件/损坏/非数组 → 空列表，绝不抛。</summary>
public static class ScanRangesStore
{
    public static IReadOnlyList<string> Load(string path) { /* 读文件→去 BOM→JsonSerializer.Deserialize<string[]>→过滤空值 */ }
    public static void Save(string path, IEnumerable<string> ranges) { /* Directory.CreateDirectory(dir)；UTF8(无 BOM) 写 string[]，失败静默 */ }
}
```

- [ ] **Step 7: 跑定向用例确认通过**

Run: 同 Step 3
Expected: 全部 PASS。

- [ ] **Step 8: 构建 GUI 确认无编译错误**

Run: `dotnet build gui/src/H3CFruGui/H3CFruGui.csproj -c Release`
Expected: Build succeeded。

- [ ] **Step 9: 提交**

```bash
git add gui/src/H3CFruGui.Core gui/src/H3CFruGui/MainWindow.xaml.cs gui/tests/H3CFruGui.Tests
git commit -m "feat(fru-gui): 移植扫描范围解析与新版 Discover 契约"
```

---

### Task 2: BackupManager 登录快照与内容去重

**Files:**
- Modify: `gui/src/H3CFruGui.Core/BackupManager.cs`（追加公共方法）
- Test: `gui/tests/H3CFruGui.Tests/BackupManagerSnapshotTests.cs`（新建）

**Interfaces:**
- Consumes: `FruResult` / `FruResultField`（`Key/Label/Value`）、`FileName`、`List`、`SnPart`。
- Produces:
  - `BackupEntry? Latest(string ident)`
  - `(string? Path, bool Created) EnsureSnapshot(string host, string sn, FruResult result, DateTime? now = null)`
  - `IReadOnlyDictionary<string, string>? TryReadFieldValues(string path)`
  - `bool AreSameFields(string path, IEnumerable<FruResultField> fields)`

- [ ] **Step 1: 写失败用例**

```csharp
public class BackupManagerSnapshotTests
{
    private static string NewTempDir()
    {
        var dir = Path.Combine(Path.GetTempPath(), $"backup_snap_{Guid.NewGuid():N}");
        Directory.CreateDirectory(dir);
        return dir;
    }

    private static FruResult Result(params (string Key, string Value)[] fields) => new()
    {
        Success = true,
        Fields = fields.Select(f => new FruResultField(f.Key, f.Key, f.Value)).ToList(),
        Writable = fields.Select(f => f.Key).ToList(),
        Vendor = "H3C", Mode = "redfish",
    };

    [Fact]
    public void EnsureSnapshot_FirstTime_WritesBomJsonWithSnHost()
    {
        var dir = NewTempDir();
        try
        {
            var r = Result(("asset_tag", "A1"), ("product_serial_number", "SN1"), ("empty", "N/A"));
            var (path, created) = new BackupManager(dir)
                .EnsureSnapshot("https://10.1.1.1/", "SN1", r, new DateTime(2026, 12, 10, 12, 0, 0));
            Assert.True(created);
            Assert.Equal("SN1-20261210120000-backup.json", Path.GetFileName(path));
            var bytes = File.ReadAllBytes(path!);
            Assert.Equal(new byte[] { 0xEF, 0xBB, 0xBF }, bytes.Take(3));
            var text = File.ReadAllText(path!);
            Assert.Contains("\"asset_tag\":\"A1\"", text);
            Assert.Contains("\"sn\":\"SN1\"", text);
            Assert.Contains("\"host\":\"10.1.1.1\"", text);
            Assert.DoesNotContain("empty", text);      // N/A 跳过
            Assert.Single(new BackupManager(dir).List());
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void EnsureSnapshot_SameContent_DoesNotWriteAgain()
    {
        var dir = NewTempDir();
        try
        {
            var bm = new BackupManager(dir);
            var r = Result(("asset_tag", "A1"), ("product_serial_number", "SN1"));
            bm.EnsureSnapshot("10.1.1.1", "SN1", r, new DateTime(2026, 12, 10, 12, 0, 0));
            var (path, created) = bm.EnsureSnapshot("10.1.1.1", "SN1", r, new DateTime(2026, 12, 10, 12, 1, 0));
            Assert.False(created);
            Assert.Single(bm.List());
            Assert.Equal("SN1-20261210120000-backup.json", Path.GetFileName(path));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void EnsureSnapshot_ContentChanged_CreatesSecondSnapshot()
    {
        var dir = NewTempDir();
        try
        {
            var bm = new BackupManager(dir);
            bm.EnsureSnapshot("10.1.1.1", "SN1", Result(("asset_tag", "A1"), ("product_serial_number", "SN1")),
                new DateTime(2026, 12, 10, 12, 0, 0));
            var (_, created) = bm.EnsureSnapshot("10.1.1.1", "SN1", Result(("asset_tag", "A2"), ("product_serial_number", "SN1")),
                new DateTime(2026, 12, 10, 12, 1, 0));
            Assert.True(created);
            Assert.Equal(2, bm.List().Count);
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void EnsureSnapshot_EmptySn_UsesNormalizedHost()
    {
        var dir = NewTempDir();
        try
        {
            var (path, _) = new BackupManager(dir).EnsureSnapshot("https://10.1.1.1/", "", Result(("asset_tag", "A1")),
                new DateTime(2026, 12, 10, 12, 0, 0));
            Assert.StartsWith("10.1.1.1-20261210120000", Path.GetFileName(path));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void AreSameFields_IgnoresSnHostAndPlaceholders_ButIsCaseSensitive()
    {
        var dir = NewTempDir();
        try
        {
            var file = Path.Combine(dir, "SN1-20261210120000-backup.json");
            File.WriteAllText(file, """{"asset_tag":"A1","sn":"SN1","host":"10.1.1.1"}""");
            var bm = new BackupManager(dir);
            Assert.True(bm.AreSameFields(file, new[]
            {
                new FruResultField("asset_tag", "资产标签", "A1"),
                new FruResultField("product_serial_number", "SN", "SN1"),
            }));
            Assert.False(bm.AreSameFields(file, new[] { new FruResultField("asset_tag", "资产标签", "a1") }));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void Latest_ReturnsNewestFieldBackupForIdent_IgnoringImage()
    {
        var dir = NewTempDir();
        try
        {
            File.WriteAllText(Path.Combine(dir, "SN1-20261210120000-backup.json"), """{"asset_tag":"A1"}""");
            File.WriteAllText(Path.Combine(dir, "SN1-20261210130000-backup.json"), """{"asset_tag":"A2"}""");
            File.WriteAllBytes(Path.Combine(dir, "FRU-SN1-20261210140000.bin"), new byte[] { 1 });
            var latest = new BackupManager(dir).Latest("SN1");
            Assert.Equal("SN1-20261210130000-backup.json", latest!.FileName);
        }
        finally { Directory.Delete(dir, true); }
    }
}
```

- [ ] **Step 2: 运行确认失败**

Run: `dotnet test gui/tests/H3CFruGui.Tests/H3CFruGui.Tests.csproj --filter "FullyQualifiedName~BackupManagerSnapshotTests"`
Expected: 编译失败（方法不存在）。

- [ ] **Step 3: 实现四个公共方法**

要点（签名见 Interfaces）：

- `Latest(ident)`：`List().FirstOrDefault(e => e.Type == BackupType.Field && e.Host == SnPart(ident))`（`List` 已按时间倒序）。
- `EnsureSnapshot(host, sn, result, now)`：
  1. `ident = string.IsNullOrWhiteSpace(sn) ? FruArgsBuilder.NormalizeHost(host) : sn.Trim()`；
  2. 取 `SnapshotFields(result)`（只取 `result.Writable` 中的键；值 `Trim()` 后为空或等于 `N/A`（忽略大小写）跳过；用 `result.Fields` 的 `Key` 定位）；
  3. `var latest = Latest(ident); if (latest != null && AreSameFields(latest.Path, fields)) return (latest.Path, false);`
  4. `var path = Path.Combine(_backupRoot, FileName(ident, (now ?? DateTime.Now).ToString("yyyyMMddHHmmss"), BackupType.Field));`
  5. `Directory.CreateDirectory(_backupRoot)`；用 `Utf8JsonWriter`/`JsonSerializer` 写有序字典（字段键值 → `sn` → `host`），`new UTF8Encoding(true)`（BOM）、单行；
  6. 文件已存在（同一秒）→ 不覆盖，返回 `(path, false)`；写异常 → 返回 `(null, false)`，绝不抛。
- `TryReadFieldValues(path)`：去 BOM 解析对象；只收字符串值；排除 `sn`/`host`；键区分大小写；解析失败返回 `null`。
- `AreSameFields(path, fields)`：把 `fields` 排除 `sn`/`host`、空值/`N/A`（同 Step 3 规则）后与 `TryReadFieldValues(path)` 比较：键集合相同且每个键值 `StringComparison.Ordinal` 相等。

- [ ] **Step 4: 跑用例确认通过**

Run: 同 Step 2
Expected: 全部 PASS。

- [ ] **Step 5: 提交**

```bash
git add gui/src/H3CFruGui.Core/BackupManager.cs gui/tests/H3CFruGui.Tests/BackupManagerSnapshotTests.cs
git commit -m "feat(fru-gui-core): 登录快照备份与字段内容去重"
```

---

### Task 3: 查看→修改自动同步 + 提交备份去重

**Files:**
- Modify: `gui/src/H3CFruGui/MainWindow.xaml.cs`
- Modify: `gui/src/H3CFruGui/MainWindow.xaml:169,237`
- Consumes: Task 2 的 `Latest` / `EnsureSnapshot` / `AreSameFields`。

**Interfaces:**
- Produces（MainWindow 私有）：
  - `record PendingContext(string Host, string User, int DeviceId, IpmiOptions Ipmi)`
  - `record ViewSnapshot(FruResult Result, string Host, string User, int DeviceId, IpmiOptions Ipmi, string Sn, DateTime Time)`
  - `static string SnOf(FruResult)`、`static bool SameIpmi(IpmiOptions, IpmiOptions)`、`void TrySyncFromView()`、`void StoreViewSnapshot(FruResult)`、`void TryCreateLoginSnapshot()`、`void UpdateViewSnapshot(FruResult)`。
  - `IpmiOptions CurrentIpmi()`（从三个 IPMI 控件组装，无副作用）
  - `(string Host, string User, IpmiOptions Ipmi)? CurrentContext()`（只读比较用，不写记忆/凭据/IPMI 配置）

- [ ] **Step 1: 加状态字段与辅助方法**

在 `_lastBackupFile` 附近新增：

```csharp
private PendingContext? _pendingContext;   // 发起 Show 时冻结的连接上下文
private ViewSnapshot? _viewSnapshot;       // 最近一次成功 Show 的结果与上下文

private sealed record PendingContext(string Host, string User, int DeviceId, IpmiOptions Ipmi);
private sealed record ViewSnapshot(FruResult Result, string Host, string User, int DeviceId,
    IpmiOptions Ipmi, string Sn, DateTime Time);
```

`SnOf` 取 `product_serial_number` 并 `Trim()`；`N/A`（忽略大小写）视为空。`SameIpmi` 比较 `Enabled/Preferred/Port/Tool/User`（`Ordinal`，Tool/User null 归一为空串），**不比较 Pass**。

把 `TryCollectConnection`（L312-318）里 new `IpmiOptions` 的表达式原样抽成 `CurrentIpmi()`，`TryCollectConnection` 改为调用它。`CurrentContext()` 只读：

```csharp
var host = HostBox.Text?.Trim() ?? "";
if (string.IsNullOrEmpty(host)) { return null; }
var user = UserBox.Text?.Trim() ?? "";
if (string.IsNullOrEmpty(PassBox.Password))
{
    var cred = _credentials.Read(CredTarget(host));
    if (cred != null) { user = cred.User; }
}
return (host, user, CurrentIpmi());
```

`StoreViewSnapshot(result)`：`_pendingContext` 为空则直接返回；否则构造 `_viewSnapshot`、清空 `_pendingContext`、调用 `TryCreateLoginSnapshot()`。

`TryCreateLoginSnapshot()`：用 `_viewSnapshot` 的 `Host/Sn` 调 `_backupManager.EnsureSnapshot(...)`；`Created` 时 `Growl.Info($"已生成登录快照备份：{Path.GetFileName(path)}")`；异常仅 `AppendLog`，不弹错。

`UpdateViewSnapshot(result)`：`_viewSnapshot = _viewSnapshot is null ? null : _viewSnapshot with { Result = result, Sn = SnOf(result), Time = DateTime.Now };`

- [ ] **Step 2: 在两条 Show 路径记录上下文并落快照**

- `Connect_Click`（L325-343）：在 `RunTask` 前插入
  `_pendingContext = new(FruArgsBuilder.NormalizeHost(host), user, (int)DeviceIdBox.Value, ipmi);`
- `ParseShowResult` 成功分支（L350-360）末尾：`StoreViewSnapshot(result);`。
- `LoadCurrent_Click`（L435 起）：同样在 `RunTask` 前记录 `_pendingContext`（host 用 `_loadedHost` 同一套 `NormalizeHost`，deviceId 用 `(int)DeviceIdBox.Value`）。
- `ParseLoadResult` 成功分支（L467-470 之间）：`StoreViewSnapshot(result);`。

- [ ] **Step 3: 切页同步**

`TabMain_SelectionChanged`（L592）改为：

```csharp
if (TabMain.SelectedIndex == 1) { TrySyncFromView(); }
if (TabMain.SelectedIndex == 2) { RefreshBackupList(); }
```

`TrySyncFromView()` 条件全部满足才渲染，任一不满足直接返回：

```csharp
var s = _viewSnapshot;
if (s is null || _editRows.Count > 0 || IsRunning) { return; }
var conn = CurrentContext();
if (conn is null) { return; }
var (host, user, ipmi) = conn.Value;
if (FruArgsBuilder.NormalizeHost(host) != s.Host
    || !string.Equals(user, s.User, StringComparison.Ordinal)
    || (int)DeviceIdBox.Value != s.DeviceId
    || !SameIpmi(ipmi, s.Ipmi)) { return; }

RenderFields(s.Result);
_loadedHost = s.Host; _loadedSn = s.Sn; _loadedDeviceId = s.DeviceId;
EditStatus = "Success"; EditStatusBadge.Text = "已同步";
EditResultMeta.Text = $"已从查看页同步（{s.Time:HH:mm:ss}），可直接编辑；点「重新加载」可强制刷新。";
```

注意：这里必须用只读的 `CurrentContext()`，不能调 `TryCollectConnection()`（后者会写地址记忆/凭据/IPMI 配置并弹提示）。

- [ ] **Step 4: 提交侧备份去重**

`Submit_Click`（L501-513）替换为：

```csharp
Directory.CreateDirectory(ScriptPaths.BackupRoot);
var backupIdent = string.IsNullOrEmpty(_loadedSn) ? FruArgsBuilder.NormalizeHost(host) : _loadedSn;
var latest = _backupManager.Latest(backupIdent);
var currentFields = _editRows.Where(r => r.IsEditable)
    .Select(r => new FruResultField(r.Key, r.Label, r.OldValue)).ToList();

string backupFile;
if (latest != null && _backupManager.AreSameFields(latest.Path, currentFields))
{
    backupFile = "";
    _lastBackupFile = latest.Path;
    AppendLog($"设备当前字段与最近备份 {latest.FileName} 一致，跳过重复备份。");
}
else
{
    backupFile = Path.Combine(ScriptPaths.BackupRoot,
        _backupManager.FileName(backupIdent, DateTime.Now.ToString("yyyyMMddHHmmss"), BackupType.Field));
    _lastBackupFile = "";
    AppendLog($"自动备份文件：{backupFile}");
}
var args = FruArgsBuilder.Set(host, user, pass, deviceId, setItems, jsonFile: null,
    force: true, yes: true, outDir, backupFile, ipmi,
    backupDir: ipmi.Enabled ? ScriptPaths.BackupRoot : null);
```

删除原有的 `_lastBackupFile = "";` 与 `AppendLog(...)` 两行；其余流程不变。

- [ ] **Step 5: 结果回调维护快照与备份路径**

- `ParseSetResult` L525 改为：`if (!string.IsNullOrEmpty(result.BackupFile)) { _lastBackupFile = result.BackupFile; }`
- `passed` 分支（L532-539）`RenderFields(result)` 后追加 `UpdateViewSnapshot(result);`。
- `ParseRestoreResult`（L690-724）的 `passed` 分支（L699-704）追加：

```csharp
_viewSnapshot = (_viewSnapshot is null || result.Fields.Count == 0)
    ? null
    : _viewSnapshot with { Result = result, Sn = SnOf(result), Time = DateTime.Now };
```

- [ ] **Step 6: 文案改名与备份列表说明**

- `MainWindow.xaml:169`：`Content="加载当前值"` → `Content="重新加载"`。
- `MainWindow.xaml:237`：`Text="点「加载当前值」连接 HDM 后显示可编辑字段"` → `Text="点「重新加载」连接 HDM 后显示可编辑字段"`。
- `MainWindow.xaml.cs` L477、L492 的提示同步把「加载当前值」改为「重新加载」。
- `RefreshBackupList`（L605-607）：

```csharp
BackupCountText.Text = entries.Count > 0
    ? $"共 {entries.Count} 个备份（登录快照 / 修改自动生成）"
    : "登录或修改 FRU 会自动生成备份；尚无备份";
```

- [ ] **Step 7: 构建**

Run: `dotnet build gui/src/H3CFruGui/H3CFruGui.csproj -c Release`
Expected: Build succeeded。

- [ ] **Step 8: 单点手测（有 BMC 时执行；无设备则记录"环境不可达"并跳过）**

1. 启动 GUI → 填地址/账号/密码 → 查看成功 → 切"修改"页：字段立即出现，徽章"已同步"，`cmdlog.txt` 只新增一条 `Show`。
2. 查看成功后把地址改成另一台 → 切"修改"页：不同步（仍为空提示）。
3. 首次登录后检查 `backups/` 只多 1 个 `<SN>-<ts>-backup.json`；连续再查看一次：不新增。
4. 修改一个字段提交：若设备当前值与最近备份一致 → 日志出现"跳过重复备份"，`result.backupFile` 为空但恢复入口仍可用。

- [ ] **Step 9: 提交**

```bash
git add gui/src/H3CFruGui/MainWindow.xaml.cs gui/src/H3CFruGui/MainWindow.xaml
git commit -m "feat(fru-gui): 查看字段同步到修改页并去重提交备份"
```

---

### Task 4: 扫描 BMC 对话框（范围/密码/超时/scanned 明细）

**Files:**
- Create: `gui/src/H3CFruGui/ScanRangeDialog.xaml`
- Create: `gui/src/H3CFruGui/ScanRangeDialog.xaml.cs`
- Modify: `gui/src/H3CFruGui/ScriptPaths.cs`（新增 `ScanRangesPath`）
- Modify: `gui/src/H3CFruGui/MainWindow.xaml.cs:375-411`（替换 `ScanBmc_Click`，删除 `ParseDiscoverResult`）
- Modify: `gui/src/H3CFruGui/MainWindow.xaml.cs:102-108`（`OnLoaded` 加载扫描范围）
- Consumes: Task 1 的 `ScanRangeParser` / `ScanRangesStore` / `DiscoverScannedItem` / 新 `FruArgsBuilder.Discover`。

**Interfaces:**
- Produces: `ScanRangeDialog.Show(Window owner, string user, string? pass, IReadOnlyList<string> ranges, int timeoutSec) -> ScanRangeDialog`
- Produces: `SelectedBase : string?`、`SelectedUser : string`、`ScanPassword : string`、`RawRangesText : string`
- Produces: `ScriptPaths.ScanRangesPath => Path.Combine(AppDataDir, "scan-ranges.json")`

- [ ] **Step 1: 新建对话框 XAML**

`ScanRangeDialog.xaml` 以配置 GUI 版本为基线，标题"扫描 BMC — 选择候选设备"，尺寸 820×620，`WindowStartupLocation="CenterOwner"`，`ResizeMode="NoResize"`，`Background="{DynamicResource BackgroundBrush}"`。行布局：

1. 输入行：`TextBlock x:Name="AccountText"`（代码里填"扫描账号：xxx"）、`hc:TextBox x:Name="RangesBox"`（占位"可填前三位 192.168.1，或 192.168.1.0/24；留空=本机"）、`hc:PasswordBox x:Name="ScanPassBox"`（占位"密码（可选）"）、`hc:ComboBox x:Name="TimeoutBox"`（项 `hc:ComboBoxItem Content="15" Tag="15"` / 30 / 60）、`Button x:Name="ScanBtn" Content="扫描"`。
2. `TextBlock x:Name="StatusText"`。
3. `DataGrid x:Name="CandidateGrid"`（`IsReadOnly="True"`、`MouseDoubleClick="CandidateGrid_MouseDoubleClick"`）列：IP(`Ip`)、端口(`Port`)、来源(`SourceText`)、品牌(`Vendor`)、型号(`Product`)、序列号(`Serial`)、状态(`Status`)；叠加 `TextBlock x:Name="EmptyHint"`（"未发现 BMC，检查范围/网络后重新扫描"）。
4. 按钮行：`取消`(`Cancel_Click`)、`Button x:Name="PickBtn" Content="使用该地址"`(`Pick_Click`)。

- [ ] **Step 2: 实现对话框代码后置**

构造函数 `(string user, string? pass, IReadOnlyList<string> ranges, int timeoutSec)`：保存 `_user`；`AccountText.Text = "扫描账号：" + user`；`RangesBox.Text = string.Join(",", ranges)`；`ScanPassBox.Password = pass ?? ""`；按 `timeoutSec` 选中 TimeoutBox 中 `Tag` 相等的项（默认 15）。

扫描（`async void Scan_Click`）：

```csharp
var ranges = ScanRangeParser.Parse(RangesBox.Text);
var timeout = int.TryParse((TimeoutBox.SelectedItem as FrameworkElement)?.Tag?.ToString(), out var t) ? t : 15;
var outDir = Path.Combine(ScriptPaths.OutRoot, "D" + DateTime.Now.ToString("yyyyMMdd_HHmmss"));
Directory.CreateDirectory(outDir);
var args = FruArgsBuilder.Discover(_user, ScanPassBox.Password, ranges, timeout, outDir);
WriteCmdLog(args);
_cancelled = false;
SetBusy(true);
StatusText.Text = "正在扫描 BMC…";
CandidateGrid.ItemsSource = null;
var tcs = new TaskCompletionSource<int>(TaskCreationOptions.RunContinuationsAsynchronously);
_proc = ProcessRunner.StartPs1(ScriptPaths.DiscoverScript, args, onExit: code => tcs.TrySetResult(code));
try
{
    await tcs.Task;
    if (_cancelled) { return; }
    var result = DiscoverParser.Parse(Path.Combine(outDir, "result.json"));
    if (!result.Success || result.Count == 0) { /* 红字：扫描未发现 BMC：error 或 "未发现"；EmptyHint 可见 */ return; }
    var rows = result.Scanned.Count > 0 ? result.Scanned : /* 候选映射为 DiscoverScannedItem，Found=true，Status=AuthRequired?需登录:已发现 */;
    CandidateGrid.ItemsSource = rows;
    EmptyHint.Visibility = rows.Count > 0 ? Visibility.Collapsed : Visibility.Visible;
    var found = rows.Count(r => r.Found);
    StatusText.Text = $"共 {rows.Count} 个 IP，发现 {found} 台；双击或点「使用该地址」回填。";
}
catch (Exception ex) { StatusText.Text = "扫描失败：" + LogRedactor.RedactLine(ex.Message); }
finally { _proc = null; SetBusy(false); }
```

`WriteCmdLog`：`Directory.CreateDirectory(ScriptPaths.AppDataDir)` 后追加 `LogRedactor.RedactLine(ScriptPaths.DiscoverScript + " " + args)`。

`PickSelected`：仅当 `CandidateGrid.SelectedItem is DiscoverScannedItem row && row.Found` 时 `SelectedBase = row.LoginBase; SelectedUser = _user; ScanPassword = ScanPassBox.Password; Close();`，否则红字提示先选"已发现/需登录"行。

`SetBusy(bool)`：禁用/启用 `RangesBox`、`ScanPassBox`、`TimeoutBox`、`ScanBtn`、`CandidateGrid`、`PickBtn`；`StatusText` 保持可读。

`OnClosing` 重写：

```csharp
if (_busy)
{
    _cancelled = true;      // 无论进程是否已退出，关闭后都不再解析/回填结果
    if (_proc is { HasExited: false })
    {
        if (MessageBox.Show("正在扫描，关闭将终止扫描。是否继续？", "确认关闭",
                MessageBoxButton.YesNo, MessageBoxImage.Warning) != MessageBoxResult.Yes)
        { _cancelled = false; e.Cancel = true; return; }
        try { _proc.Kill(entireProcessTree: true); } catch { }
    }
}
base.OnClosing(e);
```

- [ ] **Step 3: 主窗口接线**

`ScriptPaths` 新增：

```csharp
/// <summary>上次扫描范围：AppDataDir\scan-ranges.json（只存范围，不存密码）。</summary>
public static string ScanRangesPath => Path.Combine(AppDataDir, "scan-ranges.json");
```

`MainWindow` 字段与加载：

```csharp
private IReadOnlyList<string> _scanRanges = Array.Empty<string>();
// OnLoaded 中：_scanRanges = ScanRangesStore.Load(ScriptPaths.ScanRangesPath);
```

`ScanBmc_Click` 替换为：

```csharp
private void ScanBmc_Click(object sender, RoutedEventArgs e)
{
    if (_proc != null) { Growl.Warning("已有任务运行中，请先等待结束或停止。"); return; }
    var host = HostBox.Text?.Trim() ?? "";
    var user = UserBox.Text?.Trim() ?? "";
    var pass = PassBox.Password;
    if (string.IsNullOrEmpty(pass)) { pass = _credentials.Read(CredTarget(host))?.Pass ?? ""; }

    var dlg = ScanRangeDialog.Show(this, user, pass, _scanRanges, 15);
    _scanRanges = ScanRangeParser.SplitRaw(dlg.RawRangesText);
    ScanRangesStore.Save(ScriptPaths.ScanRangesPath, _scanRanges);
    if (dlg.SelectedBase is null) { return; }

    RememberHost(dlg.SelectedBase);
    HostBox.Text = dlg.SelectedBase;
    UserBox.Text = dlg.SelectedUser;
    if (!string.IsNullOrEmpty(dlg.ScanPassword)) { PassBox.Password = dlg.ScanPassword; }
    else if (_credentials.Read(CredTarget(dlg.SelectedBase)) == null)
    {
        PassBox.Password = "";
        Growl.Warning("已填充地址与账号；该主机未保存密码，请手动输入。");
    }
}
```

删除 `ParseDiscoverResult`（不再被引用）。

- [ ] **Step 4: 构建**

Run: `dotnet build gui/src/H3CFruGui/H3CFruGui.csproj -c Release`
Expected: Build succeeded。

- [ ] **Step 5: 单点手测**

1. 点"扫描 BMC"：对话框打开，范围带入上次值；密码带入当前密码框。
2. 填 `192.168.1` 扫描：表格出现 IP/端口/来源/品牌/型号/序列号/状态（含未响应行）；双击"已发现"行 → 地址回填主窗口。
3. 关闭再打开：范围记忆生效；`cmdlog.txt` 中密码为 `***`。
4. 扫描中关闭窗口：弹确认，选"是"后进程树被终止（任务管理器无残留 powershell）。

- [ ] **Step 6: 提交**

```bash
git add gui/src/H3CFruGui/ScanRangeDialog.xaml gui/src/H3CFruGui/ScanRangeDialog.xaml.cs gui/src/H3CFruGui/ScriptPaths.cs gui/src/H3CFruGui/MainWindow.xaml.cs
git commit -m "feat(fru-gui): 扫描 BMC 支持范围/密码/超时与 scanned 明细"
```

---

### Task 5: 版本、打包与部署

**Files:**
- Modify: `gui/VERSION`（`1.12.0` → `1.13.0`，新增功能次版本号 +1）
- Verify: `dist/h3c-fru-gui.zip`（仓库根 `dist/`，pack 脚本输出目录）

- [ ] **Step 1: 全量构建与定向用例复查（仅涉及模块）**

Run:
```powershell
dotnet build gui/src/H3CFruGui/H3CFruGui.csproj -c Release
dotnet test gui/tests/H3CFruGui.Tests/H3CFruGui.Tests.csproj --filter "FullyQualifiedName~BackupManagerSnapshotTests|FullyQualifiedName~ScanRangeParserTests|FullyQualifiedName~ScanRangesStoreTests|FullyQualifiedName~DiscoverParserTests|FullyQualifiedName~FruArgsBuilderTests"
```
Expected: Build succeeded + 全部 PASS。

- [ ] **Step 2: 打包**

先确认 `H3C-FRU-Gui` 进程未运行，再执行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File gui/pack-gui.ps1
```
Expected: 产出仓库根 `dist/h3c-fru-gui.zip` 与 `dist/h3c-fru-gui-v1.13.0.zip`；包内 `scripts/` 为仓库最新（含 `H3C-Discover.ps1` / `H3C-Redfish-Lib.ps1`）。

- [ ] **Step 3: 部署到现场目录（保留 out/backups）**

```powershell
$stage = Join-Path $env:TEMP ('fru-deploy-' + [guid]::NewGuid().ToString('N'))
Expand-Archive dist/h3c-fru-gui.zip -DestinationPath $stage -Force
$inner = Join-Path $stage 'h3c-fru-gui'
Copy-Item (Join-Path $inner 'H3C-FRU-Gui.exe') C:\h3c-fru-gui -Force
Copy-Item (Join-Path $inner 'scripts') C:\h3c-fru-gui -Recurse -Force
Copy-Item (Join-Path $inner 'tools') C:\h3c-fru-gui -Recurse -Force
Copy-Item (Join-Path $inner 'VERSION') C:\h3c-fru-gui -Force
Remove-Item $stage -Recurse -Force
```
Expected: `C:\h3c-fru-gui\VERSION` 为 `1.13.0`，`out/`、`backups/` 未被删除。

- [ ] **Step 4: 启动验证**

双击 `C:\h3c-fru-gui\H3C-FRU-Gui.exe`：窗口正常打开、版本/主题正常、查看页可连接（有设备时）。随后关闭，留待用户现场验收。

- [ ] **Step 5: 提交**

```bash
git add gui/VERSION
git commit -m "chore(fru-gui): 版本 1.13.0"
```

---

## Self-Review 记录

- **Spec coverage**：A → Task 3；B → Task 2 + Task 3 Step 4/5；C → Task 1 + Task 4；打包/验收 → Task 5。
- **Step scan**：每个 Step 只含一个可验证动作（写用例/跑失败/实现/跑通过/构建/手测/提交）。
- **Type consistency**：`EnsureSnapshot` 返回 `(string? Path, bool Created)`；`Latest` 返回 `BackupEntry?`；`AreSameFields` 入参 `IEnumerable<FruResultField>`；`Discover` 参数顺序 `(user, pass, scanRanges, timeoutSec, outDir)` 在 Task 1 定义、Task 4 使用一致。
- **Review Focus**：1 → Task 3 Step 1/3；2 → Task 2 Step 1/3；3 → Task 3 Step 5；4 → Task 4 Step 2；5 → Task 2 `AreSameFields` 用例 + Task 3 `NormalizeHost` 比较。
- **Proportion**：测试代码给出断言与关键数据；实现只给签名与决策点，未转录方法体。
