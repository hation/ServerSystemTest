using H3CFruGui.Core;

namespace H3CFruGui.Tests;

public class LocalIpMirrorTests
{
    [Fact]
    public void MaskToPrefix_RoundTrip()
    {
        Assert.Equal(24, LocalIpConfig.MaskToPrefix("255.255.255.0"));
        Assert.Equal(16, LocalIpConfig.MaskToPrefix("255.255.0.0"));
        Assert.Equal(26, LocalIpConfig.MaskToPrefix("255.255.255.192"));
        Assert.Equal("255.255.255.0", LocalIpConfig.PrefixToMask(24));
    }

    [Fact]
    public void Validate_RejectsGatewayOutsideSubnet()
    {
        var request = new LocalIpRequest(
            "adapter-id", "Ethernet", LocalIpMode.Static, "192.168.1.100", 24, "192.168.2.1");

        var error = LocalIpConfig.Validate(request);

        Assert.NotNull(error);
        Assert.Contains("同网段", error);
    }

    [Fact]
    public void BuildNetshCommands_Dhcp_UsesDhcp()
    {
        var request = new LocalIpRequest("adapter-id", "Ethernet 2", LocalIpMode.Dhcp, "", 0, "");

        var commands = LocalIpConfig.BuildNetshCommands(request);

        var command = Assert.Single(commands);
        Assert.Contains("set address name=\"Ethernet 2\" dhcp", command);
        Assert.DoesNotContain("static", command);
    }

    [Fact]
    public void LocalIpStore_DefaultPresets_ContainFourBrandNets()
    {
        var presets = LocalIpStore.DefaultPresets;

        Assert.Contains(presets, p => p.Ip == "192.168.1.100" && p.PrefixLength == 24);
        Assert.Contains(presets, p => p.Ip == "192.168.0.100" && p.PrefixLength == 24);
        Assert.Contains(presets, p => p.Ip == "192.168.2.100" && p.PrefixLength == 24);
        Assert.Contains(presets, p => p.Ip == "192.168.70.125" && p.PrefixLength == 24);
    }
}
