using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>LocalIpStore：预设/备份持久化，基准照抄 h3c（默认四值、去重、上限 12、备份按 Id/名称查找）。</summary>
public sealed class LocalIpStoreTests
{
    private static string NewPath() => Path.Combine(
        Path.GetTempPath(), "ServerToolsGuiTests", Guid.NewGuid().ToString("N"), "local-ip.json");

    [Fact]
    public void DefaultPresets_Snapshot()
    {
        Assert.Equal(4, LocalIpStore.DefaultPresets.Count);
        Assert.Equal("192.168.1.100", LocalIpStore.DefaultPresets[0].Ip);
        Assert.All(LocalIpStore.DefaultPresets, p => Assert.Equal(24, p.PrefixLength));
    }

    [Fact]
    public void Preset_Text_OmitsPrefixWhenSlash24()
    {
        Assert.Equal("192.168.1.100", new LocalIpPreset("192.168.1.100", 24).Text);
        Assert.Equal("10.0.0.0/28", new LocalIpPreset("10.0.0.0", 28).Text);
    }

    [Fact]
    public void Load_MissingFile_ReturnsDefaults()
    {
        var state = new LocalIpStore(NewPath()).Load();

        Assert.Equal(LocalIpStore.DefaultPresets, state.Presets);
        Assert.Empty(state.Backups);
    }

    [Fact]
    public void AddPreset_DedupesAndCapsAtTwelve()
    {
        var presets = (IReadOnlyList<LocalIpPreset>)new List<LocalIpPreset>();
        for (var i = 0; i < 20; i++)
        {
            presets = LocalIpStore.AddPreset(presets, new LocalIpPreset($"10.0.0.{i}", 24));
        }

        // 全部唯一，最终上限 12，最新在前。
        Assert.Equal(12, presets.Count);
        Assert.Equal("10.0.0.19", presets[0].Ip);

        // 重复添加已存在项不改变数量。
        presets = LocalIpStore.AddPreset(presets, new LocalIpPreset("10.0.0.19", 24));
        Assert.Equal(12, presets.Count);
    }

    [Fact]
    public void SaveLoad_RoundTripsPresets()
    {
        var path = NewPath();
        var store = new LocalIpStore(path);
        var state = store.Load();
        state.Presets = LocalIpStore.AddPreset(state.Presets, new LocalIpPreset("172.16.0.10", 24)).ToList();
        store.Save(state);

        var reloaded = new LocalIpStore(path).Load();

        Assert.Equal("172.16.0.10", reloaded.Presets[0].Ip);
    }

    [Fact]
    public void FindBackup_ByIdThenName()
    {
        var state = new LocalIpState();
        state.Backups["id-1"] = new LocalIpBackup("id-1", "Eth0", LocalIpMode.Static, "10.0.0.5", 24, "", "now");
        state.Backups["id-2"] = new LocalIpBackup("id-2", "Eth1", LocalIpMode.Dhcp, "", 0, "", "now");

        Assert.Equal("id-1", LocalIpStore.FindBackup(state, "id-1", "whatever")!.AdapterId);
        Assert.Equal("id-2", LocalIpStore.FindBackup(state, "missing", "eth1")!.AdapterId);
        Assert.Null(LocalIpStore.FindBackup(state, "missing", "missing"));
    }

    [Fact]
    public void RemoveBackup_IsIdempotent()
    {
        var state = new LocalIpState();
        state.Backups["id-1"] = new LocalIpBackup("id-1", "Eth0", LocalIpMode.Static, "10.0.0.5", 24, "", "now");

        LocalIpStore.RemoveBackup(state, "id-1");
        LocalIpStore.RemoveBackup(state, "id-1");

        Assert.Empty(state.Backups);
    }
}
