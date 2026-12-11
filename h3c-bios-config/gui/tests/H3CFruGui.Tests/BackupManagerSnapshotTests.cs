using System.Text;
using H3CFruGui.Core;

namespace H3CFruGui.Tests;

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
            Assert.DoesNotContain("empty", text);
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
    public void AreSameFields_IgnoresEmptyAndNaValues_WrittenByScript()
    {
        var dir = NewTempDir();
        try
        {
            var file = Path.Combine(dir, "SN1-20261210120000-backup.json");
            File.WriteAllText(file,
                """{"asset_tag":"A1","empty":"","na":"N/A","sn":"SN1","host":"10.1.1.1"}""",
                new UTF8Encoding(false));
            var bm = new BackupManager(dir);
            Assert.True(bm.AreSameFields(file, new[] { new FruResultField("asset_tag", "资产标签", "A1") }));
            var values = bm.TryReadFieldValues(file);
            Assert.NotNull(values);
            Assert.Single(values!);
            Assert.Equal("A1", values!["asset_tag"]);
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
