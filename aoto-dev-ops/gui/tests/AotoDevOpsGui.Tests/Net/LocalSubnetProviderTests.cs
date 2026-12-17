using System.Net;
using ServerTools.Gui.Core;

namespace AotoDevOpsGui.Tests.Net;

public sealed class LocalSubnetProviderTests
{
    [Theory]
    [InlineData("Hyper-V Virtual Ethernet Adapter", true)]
    [InlineData("VMware Network Adapter VMnet8", true)]
    [InlineData("VirtualBox Host-Only Network", true)]
    [InlineData("vEthernet (WSL)", true)]
    [InlineData("Bluetooth Network Connection", true)]
    [InlineData("以太网", false)]
    [InlineData("WLAN", false)]
    public void IsVirtualAdapter_MatchesExpected(string name, bool expected)
        => Assert.Equal(expected, LocalSubnetProvider.IsVirtualAdapter(name));

    [Fact]
    public void ToSlash24_MasksLastOctet()
        => Assert.Equal("192.168.1.0/24", LocalSubnetProvider.ToSlash24(IPAddress.Parse("192.168.1.77")));

    [Fact]
    public void OrderPreferringNoGateway_PutsNoGatewayFirstAndDedupes()
    {
        var input = new (string Subnet, bool HasGateway)[]
        {
            ("192.168.1.0/24", true),
            ("10.0.0.0/24", false),
            ("192.168.1.0/24", false), // 重复网段：以首次出现（有网关）为准
            ("172.16.0.0/24", true),
        };

        var result = LocalSubnetProvider.OrderPreferringNoGateway(input);

        Assert.Equal(
            new[] { "10.0.0.0/24", "192.168.1.0/24", "172.16.0.0/24" },
            result.ToArray());
    }
}
