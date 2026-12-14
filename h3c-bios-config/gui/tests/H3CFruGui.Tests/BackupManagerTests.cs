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

    // ---------------- 设备号感知命名（FRU-<SN|NOSN>-dev<id>[-<name>]-<ts>.bin） ----------------

    [Fact]
    public void List_ParsesDeviceNamedImage()
    {
        var dir = NewTempDir();
        try
        {
            File.WriteAllBytes(Path.Combine(dir, "FRU-SN12345-dev9-RISERA-20261207120000.bin"), new byte[] { 1 });
            File.WriteAllBytes(Path.Combine(dir, "FRU-SN12345-dev9-20261207120000.bin"), new byte[] { 1 });   // 无名段
            var list = new BackupManager(dir).List();
            Assert.Equal(2, list.Count);

            var named = list.Single(e => e.FileName == "FRU-SN12345-dev9-RISERA-20261207120000.bin");
            Assert.Equal(BackupType.Image, named.Type);
            Assert.Equal("SN12345", named.Host);                 // Host 只取 ident，不能把 -dev9-RISERA 当 host
            Assert.Equal("RISERA(9)", named.DeviceLabel);
            Assert.Null(named.IdentityId);                        // 无 sidecar / 注册表

            var unnamed = list.Single(e => e.FileName == "FRU-SN12345-dev9-20261207120000.bin");
            Assert.Equal("SN12345", unnamed.Host);
            Assert.Equal("设备 9", unnamed.DeviceLabel);
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void List_DeviceLabelAndIdentity_ComeFromSidecarFirst()
    {
        var dir = NewTempDir();
        try
        {
            var bin = Path.Combine(dir, "FRU-SN12345-dev9-RISERA-20261207120000.bin");
            File.WriteAllBytes(bin, new byte[] { 1 });
            File.WriteAllText(bin + ".json",
                "{\"serialAtBackup\":\"SN12345\",\"deviceId\":9,\"deviceName\":\"RISERA\",\"identityId\":\"id-9\"}",
                new System.Text.UTF8Encoding(true));

            var entry = Assert.Single(new BackupManager(dir).List());
            Assert.Equal("id-9", entry.IdentityId);
            Assert.Equal("RISERA(9)", entry.DeviceLabel);
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void List_PlaceholderDeviceNameSystem_FallsBackToDeviceNumber()
    {
        var dir = NewTempDir();
        try
        {
            // sidecar 保留原始设备名 System（脚本只在文件名里省略该段）→ 标签与无名段口径一致
            var bin = Path.Combine(dir, "FRU-SN12345-dev9-20261207120000.bin");
            File.WriteAllBytes(bin, new byte[] { 1 });
            File.WriteAllText(bin + ".json",
                "{\"serialAtBackup\":\"SN12345\",\"deviceId\":9,\"deviceName\":\"System\",\"identityId\":\"id-9\"}",
                new System.Text.UTF8Encoding(true));

            var entry = Assert.Single(new BackupManager(dir).List());
            Assert.Equal("id-9", entry.IdentityId);
            Assert.Equal("设备 9", entry.DeviceLabel);
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void List_IdentityFallsBackToRegistry()
    {
        var dir = NewTempDir();
        try
        {
            const string name = "FRU-SN12345-dev9-RISERA-20261207120000.bin";
            File.WriteAllBytes(Path.Combine(dir, name), new byte[] { 1 });
            File.WriteAllText(Path.Combine(dir, FruIdentityStore.RegistryFileName),
                "{\"schemaVersion\":1,\"devices\":[],\"backups\":[{\"file\":\"" + name +
                "\",\"identityId\":\"id-9\",\"serialAtBackup\":\"SN12345\",\"deviceId\":9,\"deviceName\":\"RISERA\"}]}",
                new System.Text.UTF8Encoding(true));

            var entry = Assert.Single(new BackupManager(dir).List());
            Assert.Equal("id-9", entry.IdentityId);
            Assert.Equal("RISERA(9)", entry.DeviceLabel);
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void List_WithCurrentIdentity_PutsMatchedEntriesFirst()
    {
        var dir = NewTempDir();
        try
        {
            WriteImageWithIdentity(dir, "FRU-SN1-dev9-A-20261214120000.bin", "id-1");
            WriteImageWithIdentity(dir, "FRU-SN2-dev9-B-20261213120000.bin", "id-2");
            WriteImageWithIdentity(dir, "FRU-SN3-dev9-B-20261212120000.bin", "id-2");

            var all = new BackupManager(dir).List();
            Assert.Equal(3, all.Count);
            Assert.Equal("FRU-SN1-dev9-A-20261214120000.bin", all[0].FileName);   // 无当前身份 → 时间倒序

            var sorted = new BackupManager(dir).List("id-2");
            Assert.Equal(3, sorted.Count);                                        // 不丢条目
            Assert.Equal("FRU-SN2-dev9-B-20261213120000.bin", sorted[0].FileName); // 匹配身份优先（内部仍时间倒序）
            Assert.Equal("FRU-SN3-dev9-B-20261212120000.bin", sorted[1].FileName);
            Assert.Equal("FRU-SN1-dev9-A-20261214120000.bin", sorted[2].FileName);
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void List_LegacyNamesStillParse()
    {
        var dir = NewTempDir();
        try
        {
            File.WriteAllBytes(Path.Combine(dir, "FRU-10.1.1.1-20261207120000.bin"), new byte[] { 1 });
            File.WriteAllBytes(Path.Combine(dir, "10.1.1.1-20261207120000-backup.bin"), new byte[] { 1 });
            File.WriteAllText(Path.Combine(dir, "SN12345-20261207120000-backup.json"), "{\"sn\":\"SN12345\"}");

            var list = new BackupManager(dir).List();
            Assert.Equal(3, list.Count);
            Assert.Equal("SN12345", list.Single(e => e.Type == BackupType.Field).Host);
            Assert.All(list.Where(e => e.Type == BackupType.Image), e => Assert.Equal("10.1.1.1", e.Host));
            Assert.All(list, e => Assert.Equal("", e.DeviceLabel));     // 旧命名无设备号/设备名
            Assert.All(list, e => Assert.Null(e.IdentityId));
        }
        finally { Directory.Delete(dir, true); }
    }

    private static void WriteImageWithIdentity(string dir, string name, string identityId)
    {
        var bin = Path.Combine(dir, name);
        File.WriteAllBytes(bin, new byte[] { 1 });
        File.WriteAllText(bin + ".json", "{\"identityId\":\"" + identityId + "\"}",
            new System.Text.UTF8Encoding(true));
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
