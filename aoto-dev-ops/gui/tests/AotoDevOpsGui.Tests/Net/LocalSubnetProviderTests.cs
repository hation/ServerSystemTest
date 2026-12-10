using System.Net;
using AotoDevOpsGui.Core.Net;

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
}
