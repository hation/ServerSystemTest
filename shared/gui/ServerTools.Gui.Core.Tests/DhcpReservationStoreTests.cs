using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>
/// DhcpReservationStore：保留表 JSON 持久化。覆盖 Save→Load 往返、按 MAC 去重、
/// 坏行/非法内容容错不抛、默认路径。
/// </summary>
public sealed class DhcpReservationStoreTests
{
    private static string NewPath() => Path.Combine(
        Path.GetTempPath(), "ServerToolsGuiTests", Guid.NewGuid().ToString("N"), "dhcp-reservations.json");

    [Fact]
    public void SaveThenLoad_RoundTripsTwo()
    {
        var path = NewPath();
        var input = new[]
        {
            new DhcpReservation("7C:6A:D7:E3:6C:A4", "10.0.0.11"),
            new DhcpReservation("AA:BB:CC:DD:EE:01", "10.0.0.12"),
        };

        DhcpReservationStore.Save(path, input);
        var loaded = DhcpReservationStore.Load(path);

        Assert.Equal(2, loaded.Count);
        Assert.Equal("7C:6A:D7:E3:6C:A4", loaded[0].Mac);
        Assert.Equal("10.0.0.11", loaded[0].Ip);
        Assert.Equal("AA:BB:CC:DD:EE:01", loaded[1].Mac);
        Assert.Equal("10.0.0.12", loaded[1].Ip);
    }

    [Fact]
    public void Save_DedupesByMacCaseInsensitive()
    {
        var path = NewPath();
        var input = new[]
        {
            new DhcpReservation("7C:6A:D7:E3:6C:A4", "10.0.0.11"),
            new DhcpReservation("7c:6a:d7:e3:6c:a4", "10.0.0.99"), // 同 MAC、不同大小写
        };

        DhcpReservationStore.Save(path, input);
        var loaded = DhcpReservationStore.Load(path);

        Assert.Single(loaded);
        Assert.Equal("10.0.0.11", loaded[0].Ip); // 保留首条
    }

    [Fact]
    public void Load_SkipsBadRowsAndNeverThrows()
    {
        var path = NewPath();
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        File.WriteAllText(path,
            "{\"reservations\":[{\"mac\":\"AA:BB:CC:DD:EE:FF\",\"ip\":\"10.0.0.5\"},{\"bad\":1},\"garbage\",null,{\"mac\":\"\",\"ip\":\"10.0.0.6\"}]}");

        var loaded = DhcpReservationStore.Load(path);

        Assert.Single(loaded);
        Assert.Equal("AA:BB:CC:DD:EE:FF", loaded[0].Mac);
        Assert.Equal("10.0.0.5", loaded[0].Ip);
    }

    [Fact]
    public void Load_MissingInvalidOrEmpty_ReturnsEmpty()
    {
        Assert.Empty(DhcpReservationStore.Load(NewPath()));       // 文件不存在

        var path = NewPath();
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);

        File.WriteAllText(path, "{\"bad\":1}");
        Assert.Empty(DhcpReservationStore.Load(path));            // 无 reservations 键

        File.WriteAllText(path, "not json at all");
        Assert.Empty(DhcpReservationStore.Load(path));            // 非 JSON

        File.WriteAllText(path, "");
        Assert.Empty(DhcpReservationStore.Load(path));            // 空文件
    }

    [Fact]
    public void DefaultPath_IsUnderLocalAppDataServerTools()
    {
        var path = DhcpReservationStore.DefaultPath();

        Assert.True(Path.IsPathRooted(path));
        Assert.EndsWith(Path.Combine("ServerTools", "dhcp-reservations.json"), path);
    }
}
