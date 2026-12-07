using H3CFruGui.Core;

namespace H3CFruGui.Tests;

public class BackupManagerTests
{
    private static string NewTempDir()
    {
        var dir = Path.Combine(Path.GetTempPath(), $"backup_test_{Guid.NewGuid():N}");
        Directory.CreateDirectory(dir);
        return dir;
    }

    [Fact]
    public void FileName_ContainsHostTimestampAndTypeSuffix()
    {
        var bm = new BackupManager(@"Z:\unused");
        Assert.Equal("10.1.1.1-20261207120000-backup.json", bm.FileName("10.1.1.1", "20261207120000", BackupType.Field));
        Assert.Equal("10.1.1.1-20261207120000-backup.bin", bm.FileName("10.1.1.1", "20261207120000", BackupType.Image));
    }

    [Fact]
    public void List_EmptyDirectory_ReturnsEmpty()
    {
        var dir = NewTempDir();
        try
        {
            Assert.Empty(new BackupManager(dir).List());
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void List_SkipsCorruptJson()
    {
        var dir = NewTempDir();
        try
        {
            File.WriteAllText(Path.Combine(dir, "server1-20261207120000-backup.json"), "{not-json");
            File.WriteAllText(Path.Combine(dir, "server2-20261207120000-backup.json"), "{\"host\":\"server2\"}");
            var list = new BackupManager(dir).List();
            var file = Assert.Single(list);
            Assert.Equal("server2", file.Host);
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void List_ParsesHostTimeAndType_FromFileName()
    {
        var dir = NewTempDir();
        try
        {
            File.WriteAllText(Path.Combine(dir, "10.1.1.1-20261207120000-backup.json"), "{\"host\":\"10.1.1.1\"}");
            File.WriteAllBytes(Path.Combine(dir, "10.1.1.1-20261207120000-backup.bin"), new byte[] { 1, 2, 3 });
            var list = new BackupManager(dir).List();
            Assert.Equal(2, list.Count);

            var json = list.Single(e => e.Type == BackupType.Field);
            Assert.Equal("10.1.1.1", json.Host);
            Assert.Equal(new DateTime(2026, 12, 7, 12, 0, 0), json.Time);
            Assert.Equal("10.1.1.1-20261207120000-backup.json", json.FileName);
            Assert.True(File.Exists(json.Path));

            var bin = list.Single(e => e.Type == BackupType.Image);
            Assert.Equal("10.1.1.1", bin.Host);
            Assert.Equal(new DateTime(2026, 12, 7, 12, 0, 0), bin.Time);
            Assert.Equal("10.1.1.1-20261207120000-backup.bin", bin.FileName);
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void List_SkipsFilenamesNotMatchingPattern()
    {
        var dir = NewTempDir();
        try
        {
            File.WriteAllText(Path.Combine(dir, "random.json"), "{\"host\":\"x\"}");
            File.WriteAllText(Path.Combine(dir, "no-ts-backup.json"), "{\"host\":\"x\"}");
            File.WriteAllBytes(Path.Combine(dir, "20261207120000-backup.bin"), new byte[] { 1 });   // 缺 host 前缀
            Assert.Empty(new BackupManager(dir).List());
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void IsSameHost_FieldBackup_UsesNormalizedHostField()
    {
        var dir = NewTempDir();
        try
        {
            var file = Path.Combine(dir, "10.1.1.1-20261207120000-backup.json");
            File.WriteAllText(file, "{\"host\":\"https://10.1.1.1/\"}");
            var bm = new BackupManager(dir);
            Assert.True(bm.IsSameHost(file, "HTTP://10.1.1.1"));   // 协议/尾斜杠/大小写差异
            Assert.False(bm.IsSameHost(file, "10.1.1.2"));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void IsSameHost_Image_UsesFileNamePrefix()
    {
        var dir = NewTempDir();
        try
        {
            var file = Path.Combine(dir, "10.1.1.1-20261207120000-backup.bin");
            File.WriteAllBytes(file, new byte[] { 0, 1 });
            var bm = new BackupManager(dir);
            Assert.True(bm.IsSameHost(file, "https://10.1.1.1/"));
            Assert.False(bm.IsSameHost(file, "10.1.1.2"));
        }
        finally { Directory.Delete(dir, true); }
    }
}
