using H3CFruGui.Core;

namespace H3CFruGui.Tests;

/// <summary>
/// FruMigrateResult：解析 H3C-Fru-Identity.ps1 -Action Migrate 的 result.json
/// （success/apply/scanned/registered/skipped/conflicts[].serial/unassigned[].file/reportPath/reason）。
/// 容错：缺字段给默认；数组缺失 → 空列表；文件缺失 / 非法 JSON / 非对象根 → 不抛且 Success=false。
/// </summary>
public class FruMigrateResultTests
{
    [Fact]
    public void Parse_ValidResult_MapsCountsAndLists()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, """
            {
              "success": true,
              "action": "Migrate",
              "scanned": 12,
              "registered": 8,
              "skipped": 2,
              "unassigned": [
                { "file": "C:\\bak\\a.json", "dir": "C:\\bak", "kind": "json", "reason": "无序列号" }
              ],
              "conflicts": [
                { "serial": "SN-1", "dirs": ["C:\\b1", "C:\\b2"], "files": ["a.json", "b.json"] }
              ],
              "reportPath": "C:\\bak\\fru-migration-report-20261214.md",
              "apply": true,
              "reason": ""
            }
            """);
        var r = FruMigrateResult.Parse(path);
        Assert.True(r.Success);
        Assert.True(r.Apply);
        Assert.Equal(12, r.Scanned);
        Assert.Equal(8, r.Registered);
        Assert.Equal(2, r.Skipped);
        Assert.Equal(1, r.ConflictCount);
        Assert.Equal(1, r.UnassignedCount);
        Assert.Equal(@"C:\bak\fru-migration-report-20261214.md", r.ReportPath);
        Assert.Equal(new[] { "SN-1" }, r.ConflictSerials);
        Assert.Equal(new[] { @"C:\bak\a.json" }, r.UnassignedFiles);
    }

    [Fact]
    public void Parse_MissingConflictsAndUnassigned_EmptyLists()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, """{ "success": true, "scanned": 3, "registered": 0, "skipped": 3 }""");
        var r = FruMigrateResult.Parse(path);
        Assert.True(r.Success);
        Assert.False(r.Apply);
        Assert.Equal(3, r.Scanned);
        Assert.Equal(0, r.Registered);
        Assert.Equal(3, r.Skipped);
        Assert.Equal(0, r.ConflictCount);
        Assert.Equal(0, r.UnassignedCount);
        Assert.Empty(r.ConflictSerials);
        Assert.Empty(r.UnassignedFiles);
        Assert.Equal("", r.ReportPath);
        Assert.Equal("", r.Reason);
    }

    [Fact]
    public void Parse_FailureBody_KeepsReasonAndSuccessFalse()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, """{ "success": false, "action": "Migrate", "reason": "备份目录不存在：C:\\x" }""");
        var r = FruMigrateResult.Parse(path);
        Assert.False(r.Success);
        Assert.Equal(@"备份目录不存在：C:\x", r.Reason);
    }

    [Fact]
    public void Parse_ArrayItemsTolerated_NonObjectAndMissingPropSkipped()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, """
            {
              "success": true,
              "conflicts": [ "bad", { "dirs": ["C:\\b1"] }, { "serial": "SN-2" } ],
              "unassigned": [ null, { "dir": "C:\\bak" }, { "file": "b.bin" } ]
            }
            """);
        var r = FruMigrateResult.Parse(path);
        Assert.True(r.Success);
        // 条目计数按数组里的对象项；列表只保留非空串
        Assert.Equal(2, r.ConflictCount);
        Assert.Equal(new[] { "SN-2" }, r.ConflictSerials);
        Assert.Equal(2, r.UnassignedCount);
        Assert.Equal(new[] { "b.bin" }, r.UnassignedFiles);
    }

    [Fact]
    public void Parse_ConflictsAndUnassignedNotArray_TreatedAsEmpty()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, """
            { "success": true, "conflicts": "oops", "unassigned": { "file": "a.bin" } }
            """);
        var r = FruMigrateResult.Parse(path);
        Assert.True(r.Success);
        Assert.Equal(0, r.ConflictCount);
        Assert.Equal(0, r.UnassignedCount);
        Assert.Empty(r.ConflictSerials);
        Assert.Empty(r.UnassignedFiles);
    }

    [Fact]
    public void Parse_ConflictWithoutSerial_CountedButListEmpty()
    {
        // 脚本对无 SN 的冲突用 file:<name> 作索引键，serial 为空串：计数保留、序列号列表为空
        using var dir = new TempDir();
        var path = WriteJson(dir, """
            {
              "success": true,
              "conflicts": [ { "serial": "", "dirs": ["C:\\b1"], "files": ["a.json", "b.json"] } ]
            }
            """);
        var r = FruMigrateResult.Parse(path);
        Assert.Equal(1, r.ConflictCount);
        Assert.Empty(r.ConflictSerials);
    }

    [Fact]
    public void Parse_ReportPathNotString_DefaultsToEmpty()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, """{ "success": true, "reportPath": 12345 }""");
        var r = FruMigrateResult.Parse(path);
        Assert.True(r.Success);
        Assert.Equal("", r.ReportPath);
    }

    [Fact]
    public void Parse_MissingFile_ReturnsDefault()
    {
        using var dir = new TempDir();
        var r = FruMigrateResult.Parse(Path.Combine(dir.Path, "result.json"));
        Assert.False(r.Success);
        Assert.Equal(0, r.Scanned);
        Assert.Empty(r.ConflictSerials);
        Assert.Empty(r.UnassignedFiles);
    }

    [Fact]
    public void Parse_InvalidJson_DoesNotThrow()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, "not json {{{");
        var r = FruMigrateResult.Parse(path);
        Assert.False(r.Success);
        Assert.Equal("", r.Reason);
    }

    [Fact]
    public void Parse_NonObjectRoot_ReturnsDefault()
    {
        using var dir = new TempDir();
        var path = WriteJson(dir, "[1, 2, 3]");
        Assert.False(FruMigrateResult.Parse(path).Success);
    }

    [Fact]
    public void Parse_BomPrefixedJson_ParsedOk()
    {
        // PowerShell 5.1 Set-Content -Encoding UTF8 写出的文件带 \uFEFF
        using var dir = new TempDir();
        var path = Path.Combine(dir.Path, "result.json");
        File.WriteAllText(path, "\uFEFF{ \"success\": true, \"scanned\": 1, \"registered\": 1 }");
        var r = FruMigrateResult.Parse(path);
        Assert.True(r.Success);
        Assert.Equal(1, r.Scanned);
        Assert.Equal(1, r.Registered);
    }

    // ---- helpers ----
    private static string WriteJson(TempDir dir, string content)
    {
        var path = Path.Combine(dir.Path, "result.json");
        File.WriteAllText(path, content);
        return path;
    }

    private sealed class TempDir : IDisposable
    {
        public string Path { get; } = System.IO.Path.Combine(System.IO.Path.GetTempPath(), "h3cfrugui-migrate-" + Guid.NewGuid().ToString("N"));

        public TempDir() => Directory.CreateDirectory(Path);

        public void Dispose()
        {
            try { Directory.Delete(Path, true); }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
    }
}
