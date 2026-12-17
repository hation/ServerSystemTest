using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>DhcpDiscoverRequest / BatchMutationRequest：覆写 ToString 后口令恒脱敏，其余非敏感成员仍保留。</summary>
public sealed class RecordToStringMaskingTests
{
    [Fact]
    public void DhcpDiscoverRequest_ToString_MasksPassword()
    {
        var req = new DhcpDiscoverRequest(
            InterfaceIndex: 1, InterfaceAlias: "Ethernet", ServerIp: "192.168.1.1",
            PoolStart: "192.168.1.100", PoolEnd: "192.168.1.200", PrefixLength: 24, TimeoutSec: 30,
            KeepListening: true, User: "admin", Password: "pw-secret",
            ClientKeywords: new[] { "BMC" }, Reservations: new[] { new DhcpReservation("aa:bb:cc", "192.168.1.10") });

        var s = req.ToString();

        Assert.DoesNotContain("pw-secret", s);
        Assert.Contains("***", s);
        Assert.Contains("admin", s);
        Assert.Contains("Reservations", s);
    }

    [Fact]
    public void BatchMutationRequest_ToString_MasksPassword()
    {
        var req = new BatchMutationRequest(
            Hosts: new[] { "10.0.0.1" }, Kind: "bios", User: "admin", Password: "pw-secret",
            ConfigPath: "c:\\bios.ini", FruSet: null);

        var s = req.ToString();

        Assert.DoesNotContain("pw-secret", s);
        Assert.Contains("***", s);
        Assert.Contains("admin", s);
        Assert.Contains("Hosts", s);
    }
}
