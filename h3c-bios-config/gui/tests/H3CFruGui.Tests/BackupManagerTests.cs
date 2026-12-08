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
    public void FileName_UsesSnAndTimestamp()
    {
        var bm = new BackupManager(@"Z:\unused");
        Assert.Equal("SN12345-20261207120000-backup.json", bm.FileName("SN12345", "20261207120000", BackupType.Field));
        Assert.Equal("FRU-SN12345-20261207120000.bin", bm.FileName("SN12345", "20261207120000", BackupType.Image));
        Assert.Equal("SN-AB-1-20261207120000-backup.json", bm.FileName("SN:AB 1", "20261207120000", BackupType.Field)); // 非法字符 → '-'
        Assert.Equal("FRU-SN-AB-1-20261207120000.bin", bm.FileName("SN:AB 1", "20261207120000", BackupType.Image));
        Assert.Equal("snLower-20261207120000-backup.json", bm.FileName("snLower", "20261207120000", BackupType.Field)); // 大小写保留
        Assert.Equal("unknown-20261207120000-backup.json", bm.FileName("", "20261207120000", BackupType.Field));      // 空 → unknown
        Assert.Equal("FRU-unknown-20261207120000.bin", bm.FileName("", "20261207120000", BackupType.Image));
        Assert.Equal("unknown-20261207120000-backup.json", bm.FileName("   ", "20261207120000", BackupType.Field)); // 全空白 → unknown（否则清洗成 '---'，文件名不合规、列表不可见）
    }

    [Fact]
    public void IsSameHost_FieldBackup_SnWinsOverHost()
    {
        var dir = NewTempDir();
        try
        {
            var file = Path.Combine(dir, "SN12345-20261207120000-backup.json");
            File.WriteAllText(file, "{\"sn\":\"SN12345\",\"host\":\"10.1.1.1\"}");
            // host 不同但 SN 相同 → 同一台设备（IP 变更/复用场景）
            Assert.True(new BackupManager(dir).IsSameHost(file, "10.1.1.2", "SN12345"));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void IsSameHost_FieldBackup_EmptySnFallsBackToHost()
    {
        var dir = NewTempDir();
        try
        {
            var file = Path.Combine(dir, "10.1.1.1-20261207120000-backup.json");
            File.WriteAllText(file, "{\"sn\":\"\",\"host\":\"10.1.1.1\"}");
            var bm = new BackupManager(dir);
            Assert.True(bm.IsSameHost(file, "10.1.1.1", "SN12345"));    // 备份 sn 为空串 → 回退 host
            Assert.False(bm.IsSameHost(file, "10.1.1.2", "SN12345"));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void IsSameHost_Image_SnIsCleanedBeforeCompare()
    {
        var dir = NewTempDir();
        try
        {
            var file = Path.Combine(dir, "FRU-SN-AB-1-20261207120000.bin");
            File.WriteAllBytes(file, new byte[] { 0, 1 });
            Assert.True(new BackupManager(dir).IsSameHost(file, "10.1.1.1", "SN:AB 1"));   // 与命名同款清洗后才命中
        }
        finally { Directory.Delete(dir, true); }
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
    public void List_ParsesScriptProducedFruImage()
    {
        var dir = NewTempDir();
        try
        {
            File.WriteAllBytes(Path.Combine(dir, "FRU-10.1.1.1-20261207120000.bin"), new byte[] { 1, 2, 3 });
            var list = new BackupManager(dir).List();
            var entry = Assert.Single(list);
            Assert.Equal(BackupType.Image, entry.Type);
            Assert.Equal("10.1.1.1", entry.Host);
            Assert.Equal(new DateTime(2026, 12, 7, 12, 0, 0), entry.Time);
            Assert.Equal("FRU-10.1.1.1-20261207120000.bin", entry.FileName);
            Assert.True(File.Exists(entry.Path));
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
    public void List_ParsesSnNamedBackups()
    {
        var dir = NewTempDir();
        try
        {
            File.WriteAllText(Path.Combine(dir, "SN12345-20261207120000-backup.json"), "{\"sn\":\"SN12345\"}");
            File.WriteAllBytes(Path.Combine(dir, "FRU-SN12345-20261207120000.bin"), new byte[] { 1, 2, 3 });
            var list = new BackupManager(dir).List();
            Assert.Equal(2, list.Count);
            Assert.All(list, e => Assert.Equal("SN12345", e.Host));
            Assert.Equal(BackupType.Field, list.Single(e => e.FileName.EndsWith(".json")).Type);
            Assert.Equal(BackupType.Image, list.Single(e => e.FileName.EndsWith(".bin")).Type);
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void IsSameHost_FieldBackup_UsesSnField()
    {
        var dir = NewTempDir();
        try
        {
            var file = Path.Combine(dir, "SN12345-20261207120000-backup.json");
            File.WriteAllText(file, "{\"sn\":\"SN12345\",\"host\":\"10.1.1.1\"}");
            var bm = new BackupManager(dir);
            Assert.True(bm.IsSameHost(file, "10.1.1.1", "SN12345"));
            Assert.False(bm.IsSameHost(file, "10.1.1.1", "SN99999"));   // 同 host 不同 SN（IP 复用）→ 拒绝
            Assert.False(bm.IsSameHost(file, "10.1.1.1", "sn12345"));   // 大小写敏感
            Assert.True(bm.IsSameHost(file, "10.1.1.1", ""));           // 当前 SN 未知 → 回退 host
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void IsSameHost_FieldBackup_NoSn_FallsBackToHost()
    {
        var dir = NewTempDir();
        try
        {
            var file = Path.Combine(dir, "10.1.1.1-20261207120000-backup.json");
            File.WriteAllText(file, "{\"host\":\"10.1.1.1\"}");
            var bm = new BackupManager(dir);
            Assert.True(bm.IsSameHost(file, "10.1.1.1", "SN12345"));    // 旧备份无 sn → host 一致即可
            Assert.False(bm.IsSameHost(file, "10.1.1.2", "SN12345"));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void IsSameHost_Image_MatchesSnOrLegacyHostPrefix()
    {
        var dir = NewTempDir();
        try
        {
            var snImage = Path.Combine(dir, "FRU-SN12345-20261207120000.bin");
            File.WriteAllBytes(snImage, new byte[] { 0, 1 });
            var legacyImage = Path.Combine(dir, "FRU-10.1.1.1-20261207120000.bin");
            File.WriteAllBytes(legacyImage, new byte[] { 0, 1 });
            var bm = new BackupManager(dir);
            Assert.True(bm.IsSameHost(snImage, "10.1.1.1", "SN12345"));
            Assert.False(bm.IsSameHost(snImage, "10.1.1.1", "SN99999"));
            Assert.False(bm.IsSameHost(snImage, "10.1.1.1", ""));            // SN 未知 → 回退 host 前缀比对，SN 名 ≠ host → false
            Assert.True(bm.IsSameHost(legacyImage, "10.1.1.1", "SN12345"));  // 旧 host 命名镜像仍可恢复
            Assert.True(bm.IsSameHost(legacyImage, "https://10.1.1.1/", "")); // 协议/尾斜杠归一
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
            Assert.True(bm.IsSameHost(file, "HTTP://10.1.1.1", ""));   // 协议/尾斜杠/大小写差异
            Assert.False(bm.IsSameHost(file, "10.1.1.2", ""));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void IsSameHost_FruImage_UsesFileNamePrefix()
    {
        var dir = NewTempDir();
        try
        {
            var file = Path.Combine(dir, "FRU-10.1.1.1-20261207120000.bin");
            File.WriteAllBytes(file, new byte[] { 0, 1 });
            var bm = new BackupManager(dir);
            Assert.True(bm.IsSameHost(file, "https://10.1.1.1/", ""));   // 协议/尾斜杠差异 → 同主机
            Assert.False(bm.IsSameHost(file, "10.1.1.2", ""));           // 异主机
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
            Assert.True(bm.IsSameHost(file, "https://10.1.1.1/", ""));
            Assert.False(bm.IsSameHost(file, "10.1.1.2", ""));
        }
        finally { Directory.Delete(dir, true); }
    }
}
