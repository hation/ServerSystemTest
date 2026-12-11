using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>HostsStore：JSON 数组存储，行为基准照抄 h3c（去重保序、大小写不敏感、非法文件回退空）。</summary>
public sealed class HostsStoreTests
{
    private static string NewPath() => Path.Combine(
        Path.GetTempPath(), "ServerToolsGuiTests", Guid.NewGuid().ToString("N"), "hosts.json");

    [Fact]
    public void Load_MissingFile_ReturnsEmpty()
    {
        var store = new HostsStore(NewPath());
        Assert.Empty(store.Load());
    }

    [Fact]
    public void Add_DedupesCaseInsensitive_AndPersistsAsJsonArray()
    {
        var path = NewPath();
        var store = new HostsStore(path);
        store.Add("10.0.0.1");
        var after = store.Add("10.0.0.1");
        store.Add("Server2");

        Assert.Equal(new[] { "10.0.0.1", "Server2" }, after);
        Assert.StartsWith("[", File.ReadAllText(path).Trim());
        Assert.Equal(new[] { "10.0.0.1", "Server2" }, new HostsStore(path).Load());
    }

    [Fact]
    public void Remove_RemovesCaseInsensitive()
    {
        var path = NewPath();
        var store = new HostsStore(path);
        store.Add("10.0.0.1");
        store.Add("Server2");

        var after = store.Remove("server2");

        Assert.Equal(new[] { "10.0.0.1" }, after);
    }

    [Fact]
    public void Load_InvalidJson_ReturnsEmpty()
    {
        var path = NewPath();
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        File.WriteAllText(path, "{ not a json array");

        Assert.Empty(new HostsStore(path).Load());
    }
}
