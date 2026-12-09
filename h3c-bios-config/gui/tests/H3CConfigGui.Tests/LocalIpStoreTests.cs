using H3CConfigGui.Core;

namespace H3CConfigGui.Tests;

/// <summary>
/// LocalIpStore：本机 IP 预设与备份的持久化。覆盖内置预设、预设去重与上限、
/// 文件缺失/损坏容错、备份保存读回、按 Id/名称查找与移除。
/// </summary>
public class LocalIpStoreTests
{
    private static string NewTempFile()
        => Path.Combine(Path.GetTempPath(), $"local_ip_test_{Guid.NewGuid():N}.json");

    private static LocalIpBackup Backup(
        string adapterId = "adapter-id",
        string adapterName = "Ethernet 2",
        LocalIpMode mode = LocalIpMode.Static,
        string ip = "192.168.1.100",
        int prefix = 24,
        string gateway = "192.168.1.1",
        string savedAtUtc = "2026-12-09T00:00:00Z")
        => new(adapterId, adapterName, mode, ip, prefix, gateway, savedAtUtc);

    [Fact]
    public void DefaultPresets_ContainFourBrandNets()
    {
        var expected = new[]
        {
            new LocalIpPreset("192.168.1.100", 24),
            new LocalIpPreset("192.168.0.100", 24),
            new LocalIpPreset("192.168.2.100", 24),
            new LocalIpPreset("192.168.70.125", 24),
        };

        Assert.Equal(expected, LocalIpStore.DefaultPresets);
        // /24 时 Text 省略前缀，其余显示 ip/prefix
        Assert.Equal("192.168.1.100", new LocalIpPreset("192.168.1.100", 24).Text);
        Assert.Equal("192.168.1.100/26", new LocalIpPreset("192.168.1.100", 26).Text);
    }

    [Fact]
    public void AddPreset_DedupesAndPutsNewFirst()
    {
        var first = new LocalIpPreset("192.168.1.100", 24);
        var second = new LocalIpPreset("192.168.0.100", 24);
        var third = new LocalIpPreset("10.0.0.10", 24);
        IReadOnlyList<LocalIpPreset> presets = new[] { first, second };

        // 重复项不增加数量，但移到最前（最新在前）
        var afterDuplicate = LocalIpStore.AddPreset(presets, second);
        Assert.Equal(2, afterDuplicate.Count);
        Assert.Equal(second, afterDuplicate[0]);
        Assert.Contains(first, afterDuplicate);

        // 新项放在 index 0
        var afterNew = LocalIpStore.AddPreset(presets, third);
        Assert.Equal(3, afterNew.Count);
        Assert.Equal(third, afterNew[0]);
        Assert.Equal(first, afterNew[1]);
        Assert.Equal(second, afterNew[2]);
    }

    [Fact]
    public void AddPreset_CapsAt12()
    {
        IReadOnlyList<LocalIpPreset> presets = Array.Empty<LocalIpPreset>();
        for (var i = 1; i <= 15; i++)
        {
            presets = LocalIpStore.AddPreset(presets, new LocalIpPreset($"10.0.0.{i}", 24));
        }

        Assert.Equal(12, presets.Count);
        Assert.Equal(new LocalIpPreset("10.0.0.15", 24), presets[0]);
        Assert.DoesNotContain(new LocalIpPreset("10.0.0.1", 24), presets);
        Assert.DoesNotContain(new LocalIpPreset("10.0.0.2", 24), presets);
        Assert.DoesNotContain(new LocalIpPreset("10.0.0.3", 24), presets);
        Assert.Contains(new LocalIpPreset("10.0.0.4", 24), presets);
    }

    [Fact]
    public void Load_MissingFile_ReturnsDefaults()
    {
        var file = NewTempFile();
        try
        {
            var state = new LocalIpStore(file).Load();

            Assert.Equal(LocalIpStore.DefaultPresets, state.Presets);
            Assert.Empty(state.Backups);
        }
        finally { File.Delete(file); }
    }

    [Fact]
    public void Load_CorruptJson_ReturnsDefaults()
    {
        var file = NewTempFile();
        File.WriteAllText(file, "{not json");
        try
        {
            var state = new LocalIpStore(file).Load();

            Assert.Equal(LocalIpStore.DefaultPresets, state.Presets);
            Assert.Empty(state.Backups);
        }
        finally { File.Delete(file); }
    }

    [Fact]
    public void SaveThenLoad_RoundTripsBackup()
    {
        var file = NewTempFile();
        try
        {
            var backup = Backup();
            var state = new LocalIpState
            {
                Presets = new List<LocalIpPreset>(LocalIpStore.DefaultPresets),
                Backups = new Dictionary<string, LocalIpBackup> { [backup.AdapterId] = backup },
            };

            new LocalIpStore(file).Save(state);
            var loaded = new LocalIpStore(file).Load();

            Assert.Equal(LocalIpStore.DefaultPresets, loaded.Presets);
            var roundTripped = Assert.Single(loaded.Backups).Value;
            Assert.Equal(backup, roundTripped);

            // 枚举以字符串落盘，便于人工查看
            Assert.Contains("\"Static\"", File.ReadAllText(file));
        }
        finally { File.Delete(file); }
    }

    [Fact]
    public void FindBackup_ByIdThenName()
    {
        var byId = Backup(adapterId: "id-2", adapterName: "Ethernet B");
        var firstName = Backup(adapterId: "id-1", adapterName: "Ethernet A");
        var state = new LocalIpState
        {
            Backups = new Dictionary<string, LocalIpBackup>
            {
                [firstName.AdapterId] = firstName,
                [byId.AdapterId] = byId,
            },
        };

        // Id 命中优先于名称匹配
        Assert.Equal(byId, LocalIpStore.FindBackup(state, "id-2", "Ethernet A"));
        // Id 不命中时按名称（忽略大小写）匹配
        Assert.Equal(firstName, LocalIpStore.FindBackup(state, "id-missing", "ethernet a"));
        // 都未命中返回 null
        Assert.Null(LocalIpStore.FindBackup(state, "id-missing", "missing"));
    }

    [Fact]
    public void RemoveBackup_RemovesEntry()
    {
        var backup = Backup();
        var state = new LocalIpState
        {
            Backups = new Dictionary<string, LocalIpBackup> { [backup.AdapterId] = backup },
        };

        LocalIpStore.RemoveBackup(state, backup.AdapterId);

        Assert.Empty(state.Backups);
        Assert.Null(LocalIpStore.FindBackup(state, backup.AdapterId, backup.AdapterName));
    }
}
