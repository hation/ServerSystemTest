using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>LocalIpConfig：掩码/前缀换算、输入校验、生效判定、默认网卡选择与 BMC 预设，基准照抄 h3c。</summary>
public sealed class LocalIpConfigTests
{
    private static NetworkAdapterInfo Adapter(
        string id, string ipv4, int prefix, bool isDhcp = false, bool isLoopback = false, bool isUp = true)
        => new(id, id, id, "001122334455", "已连接", isUp, isLoopback, isDhcp, ipv4, prefix, "");

    [Theory]
    [InlineData("255.255.255.0", 24)]
    [InlineData("255.255.0.0", 16)]
    [InlineData("255.255.255.255", 32)]
    [InlineData("0.0.0.0", 0)]
    [InlineData("255.0.255.0", -1)]
    [InlineData("abc", -1)]
    public void MaskToPrefix_ReturnsPrefixOrMinusOne(string mask, int expected)
        => Assert.Equal(expected, LocalIpConfig.MaskToPrefix(mask));

    [Theory]
    [InlineData(0, "0.0.0.0")]
    [InlineData(24, "255.255.255.0")]
    [InlineData(16, "255.255.0.0")]
    [InlineData(32, "255.255.255.255")]
    [InlineData(-5, "0.0.0.0")]
    [InlineData(40, "255.255.255.255")]
    public void PrefixToMask_ReturnsDottedMask(int prefix, string expected)
        => Assert.Equal(expected, LocalIpConfig.PrefixToMask(prefix));

    [Fact]
    public void Validate_ValidStaticRequest_ReturnsNull()
        => Assert.Null(LocalIpConfig.Validate(
            new LocalIpRequest("id", "Eth0", LocalIpMode.Static, "192.168.1.10", 24, "192.168.1.1")));

    [Fact]
    public void Validate_Dhcp_IgnoresStaticFields()
        => Assert.Null(LocalIpConfig.Validate(
            new LocalIpRequest("id", "Eth0", LocalIpMode.Dhcp, "", 0, "")));

    [Fact]
    public void Validate_MissingAdapterName_ReturnsError()
        => Assert.Equal("请选择要设置的网卡", LocalIpConfig.Validate(
            new LocalIpRequest("id", "", LocalIpMode.Static, "192.168.1.10", 24, "")));

    [Theory]
    [InlineData("999.1.1.1")]
    [InlineData("0.0.0.0")]
    [InlineData("127.0.0.1")]
    public void Validate_IllegalIp_ReturnsError(string ip)
        => Assert.NotNull(LocalIpConfig.Validate(
            new LocalIpRequest("id", "Eth0", LocalIpMode.Static, ip, 24, "")));

    [Fact]
    public void Validate_GatewayOutOfSubnet_ReturnsError()
        => Assert.Equal("网关必须与本机 IP 位于同网段", LocalIpConfig.Validate(
            new LocalIpRequest("id", "Eth0", LocalIpMode.Static, "192.168.1.10", 24, "10.0.0.1")));

    [Theory]
    [InlineData(31)]
    [InlineData(0)]
    public void Validate_OutOfRangePrefix_ReturnsError(int prefix)
        => Assert.NotNull(LocalIpConfig.Validate(
            new LocalIpRequest("id", "Eth0", LocalIpMode.Static, "192.168.1.10", prefix, "")));

    [Fact]
    public void MatchesRequest_Static_ComparesIpAndPrefix()
    {
        var request = new LocalIpRequest("id", "Eth0", LocalIpMode.Static, "192.168.1.10", 24, "");
        Assert.True(LocalIpConfig.MatchesRequest(Adapter("id", "192.168.1.10", 24), request));
        Assert.False(LocalIpConfig.MatchesRequest(Adapter("id", "192.168.1.11", 24), request));
        Assert.False(LocalIpConfig.MatchesRequest(Adapter("id", "192.168.1.10", 25), request));
    }

    [Fact]
    public void MatchesRequest_Dhcp_RequiresDhcpEnabled()
    {
        var request = new LocalIpRequest("id", "Eth0", LocalIpMode.Dhcp, "", 0, "");
        Assert.True(LocalIpConfig.MatchesRequest(Adapter("id", "192.168.1.10", 24, isDhcp: true), request));
        Assert.False(LocalIpConfig.MatchesRequest(Adapter("id", "192.168.1.10", 24, isDhcp: false), request));
    }

    [Fact]
    public void KnownBmcIps_ContainsExpectedSnapshot()
    {
        Assert.Equal(
            new[]
            {
                "192.168.1.2", "192.168.0.120", "192.168.1.100", "192.168.0.100",
                "192.168.2.100", "192.168.2.101", "192.168.70.125",
            },
            LocalIpConfig.KnownBmcIps);
    }

    [Fact]
    public void FindAdapter_MatchesIdCaseInsensitive()
    {
        var adapters = new[] { Adapter("Eth0", "10.0.0.5", 24) };
        Assert.NotNull(LocalIpConfig.FindAdapter(adapters, "eth0"));
        Assert.Null(LocalIpConfig.FindAdapter(adapters, "missing"));
    }
}
