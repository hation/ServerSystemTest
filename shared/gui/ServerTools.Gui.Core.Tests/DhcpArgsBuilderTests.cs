using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>
/// DhcpArgsBuilder：把请求拼成 Invoke-HdmDhcpDiscovery.ps1 的扁平参数列表。
/// 断言覆盖：开关/取值分离、路径绝对化、MAC 大写冒号归一、可选参数为空时不传。
/// </summary>
public sealed class DhcpArgsBuilderTests
{
    [Fact]
    public void Build_IncludesServerIpAndReservations()
    {
        var req = new DhcpDiscoverRequest(17, "以太网", "10.0.0.254", "10.0.0.10", "10.0.0.250", 24, 60,
            KeepListening: true, User: "admin", Password: null, ClientKeywords: ["H3C"],
            Reservations: [new DhcpReservation("7c:6a:d7:e3:6c:a4", "10.0.0.11")]);

        var args = DhcpArgsBuilder.Build(req, @"C:\o", @"C:\o\stop.flag", @"C:\o\dhcp-state.json", @"C:\r.json", @"C:\lib");

        Assert.Contains("-ServerIp", args);
        Assert.Contains("10.0.0.254", args);
        Assert.Contains("-KeepListening", args);
        Assert.Contains("-ReservationsFile", args);
        Assert.Contains("7C:6A:D7:E3:6C:A4=10.0.0.11", args);   // MAC 归一大写冒号
        Assert.Contains("-ClientKeywords", args);
    }

    [Fact]
    public void Build_OmitsOptionalWhenEmpty()
    {
        var req = new DhcpDiscoverRequest(17, "eth", "", "", "", 24, 60, false, "admin", null, [], []);

        var args = DhcpArgsBuilder.Build(req, @"C:\o", @"C:\o\stop.flag", @"C:\o\dhcp-state.json", null, @"C:\lib");

        Assert.DoesNotContain("-ServerIp", args);
        Assert.DoesNotContain("-ReservationsFile", args);
        Assert.DoesNotContain("-KeepListening", args);
    }

    [Fact]
    public void Build_EmitsFlatTokenListWithAbsolutePaths()
    {
        var req = new DhcpDiscoverRequest(17, "eth", "10.0.0.254", "10.0.0.10", "10.0.0.250", 24, 60,
            false, "admin", null, ["H3C", "HPE"], [new DhcpReservation("aa-bb-cc-dd-ee-01", "10.0.0.12")]);

        var args = DhcpArgsBuilder.Build(req, @"C:\o", @"C:\o\stop.flag", @"C:\o\dhcp-state.json", null, @"C:\lib");

        // 每个开关与取值各占一个元素（扁平列表）
        Assert.Equal("-InterfaceIndex", args[0]);
        Assert.Equal("17", args[1]);

        // 路径参数一律绝对化
        Assert.Contains(Path.GetFullPath(@"C:\o"), args);
        Assert.Contains(Path.GetFullPath(@"C:\o\stop.flag"), args);
        Assert.Contains(Path.GetFullPath(@"C:\o\dhcp-state.json"), args);
        Assert.Contains(Path.GetFullPath(@"C:\lib"), args);

        // 多关键字逐个入列；MAC 中的 '-' 归一为冒号并大写
        Assert.Contains("H3C", args);
        Assert.Contains("HPE", args);
        Assert.Contains("AA:BB:CC:DD:EE:01=10.0.0.12", args);

        // 不落任何明文口令
        Assert.DoesNotContain("-Password", args);
    }
}
