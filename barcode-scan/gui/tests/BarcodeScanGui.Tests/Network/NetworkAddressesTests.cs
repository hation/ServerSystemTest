using System.Collections.Generic;
using System.Linq;
using BarcodeScanGui.Core.Network;

namespace BarcodeScanGui.Tests.Network;

public class NetworkAddressesTests
{
    private static NetworkSnapshot Snapshot(string name, InterfaceKind kind, params string[] addresses) =>
        new(name, name + " 适配器", kind, addresses);

    [Fact]
    public void Rank_MixedInterfaces_ExcludesLoopbackVirtualApipaAndIpv6()
    {
        var snapshots = new List<NetworkSnapshot>
        {
            Snapshot("Loopback", InterfaceKind.Loopback, "127.0.0.1"),
            Snapshot("vEthernet (WSL)", InterfaceKind.Virtual, "192.168.100.10"),
            Snapshot("APIPA", InterfaceKind.Other, "169.254.11.22"),
            Snapshot("IPv6", InterfaceKind.Wired, "fe80::1", "2001:db8::2"),
            Snapshot("Wi-Fi", InterfaceKind.Wireless, "192.168.43.1"),
            Snapshot("Ethernet", InterfaceKind.Wired, "10.0.0.5"),
            Snapshot("混杂", InterfaceKind.Other, "169.254.1.1", "172.20.0.9"),
        };

        var candidates = NetworkAddresses.Rank(snapshots);

        Assert.Equal(new[] { "192.168.43.1", "10.0.0.5", "172.20.0.9" }, candidates.Select(c => c.Address));
        Assert.DoesNotContain(candidates, c => c.Address.StartsWith("169.254.", StringComparison.Ordinal));
        Assert.DoesNotContain(candidates, c => c.Address.Contains(':'));
        Assert.DoesNotContain(candidates, c => c.Kind is InterfaceKind.Virtual or InterfaceKind.Loopback);
    }

    [Fact]
    public void Rank_WirelessPrivate_OutranksWiredPrivate()
    {
        var snapshots = new List<NetworkSnapshot>
        {
            Snapshot("Ethernet", InterfaceKind.Wired, "10.0.0.5"),
            Snapshot("Wi-Fi", InterfaceKind.Wireless, "192.168.43.1"),
        };

        var candidates = NetworkAddresses.Rank(snapshots);

        Assert.Equal(2, candidates.Count);
        Assert.Equal("192.168.43.1", candidates[0].Address);
        Assert.Equal(InterfaceKind.Wireless, candidates[0].Kind);
        Assert.Equal("Wi-Fi", candidates[0].InterfaceName);
        Assert.Equal("Wi-Fi 适配器", candidates[0].Description);
        Assert.Equal("10.0.0.5", candidates[1].Address);
    }

    [Fact]
    public void Rank_SameInterfaceMultipleAddresses_KeepsAll()
    {
        var snapshots = new List<NetworkSnapshot>
        {
            Snapshot("Wi-Fi", InterfaceKind.Wireless, "192.168.1.10", "10.1.2.3"),
        };

        var candidates = NetworkAddresses.Rank(snapshots);

        Assert.Equal(new[] { "192.168.1.10", "10.1.2.3" }, candidates.Select(c => c.Address));
        Assert.All(candidates, c => Assert.Equal("Wi-Fi", c.InterfaceName));
        Assert.All(candidates, c => Assert.Equal(InterfaceKind.Wireless, c.Kind));
    }

    [Fact]
    public void Rank_PublicAddress_RankedAfterPrivateAddress()
    {
        var snapshots = new List<NetworkSnapshot>
        {
            Snapshot("Wi-Fi", InterfaceKind.Wireless, "203.0.113.7"),
            Snapshot("Ethernet", InterfaceKind.Wired, "10.1.1.9"),
        };

        var candidates = NetworkAddresses.Rank(snapshots);

        Assert.Equal(new[] { "10.1.1.9", "203.0.113.7" }, candidates.Select(c => c.Address));
    }

    [Fact]
    public void Rank_EmptyOrNullInput_ReturnsEmptyList()
    {
        Assert.Empty(NetworkAddresses.Rank(Array.Empty<NetworkSnapshot>()));
        Assert.Empty(NetworkAddresses.Rank(null!));
    }

    [Fact]
    public void Rank_SnapshotWithoutUsableAddress_ContributesNothing()
    {
        var snapshots = new List<NetworkSnapshot>
        {
            Snapshot("Wi-Fi", InterfaceKind.Wireless),
            Snapshot("Ethernet", InterfaceKind.Wired, "not-an-ip"),
            Snapshot("AnotherEthernet", InterfaceKind.Wired, "127.0.0.1"),
            Snapshot("Empty", InterfaceKind.Other, "   "),
        };

        Assert.Empty(NetworkAddresses.Rank(snapshots));
    }

    [Fact]
    public void Rank_MixedWirelessWiredOther_UsesKindOrderForSamePrivacy()
    {
        var snapshots = new List<NetworkSnapshot>
        {
            Snapshot("Other", InterfaceKind.Other, "192.168.5.6"),
            Snapshot("Ethernet", InterfaceKind.Wired, "192.168.5.5"),
            Snapshot("Wi-Fi", InterfaceKind.Wireless, "192.168.5.4"),
        };

        var candidates = NetworkAddresses.Rank(snapshots);

        Assert.Equal(new[] { "192.168.5.4", "192.168.5.5", "192.168.5.6" }, candidates.Select(c => c.Address));
    }
}
