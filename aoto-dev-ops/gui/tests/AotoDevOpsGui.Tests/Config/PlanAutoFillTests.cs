using AotoDevOpsGui.Core.Config;
using ServerTools.Gui.Core;

namespace AotoDevOpsGui.Tests.Config;

public sealed class PlanAutoFillTests
{
    [Fact]
    public void SelectShareAddress_MatchesEthernetInSameSubnet()
    {
        var adapters = new[]
        {
            // 与 BMC 同网段、有网关、但非以太网：名字按 Ordinal 序（'v' < '以'）排在以太网之前，
            // 若实现漏掉 IsEthernet 过滤会选中它。
            Adapter("vEthernet (Default Switch)", "10.0.0.5", 24, gateway: "10.0.0.1", isEthernet: false),
            Adapter("以太网", "10.0.0.110", 24, gateway: "10.0.0.1"),
            Adapter("WLAN", "192.168.110.36", 24, gateway: "192.168.110.1", isEthernet: false),
            Adapter("vEthernet (WSL)", "172.20.0.1", 20, isEthernet: false),
        };

        var choice = PlanAutoFill.SelectShareAddress("10.0.0.10", adapters);

        Assert.Equal("10.0.0.110", choice.Ip);
        Assert.False(choice.UsedFallback);
        Assert.Equal(string.Empty, choice.Reason);
    }

    [Fact]
    public void SelectShareAddress_MultiMatchPrefersGateway()
    {
        // 名字序故意让「无网关」排在前面，验证有网关优先。
        var adapters = new[]
        {
            Adapter("1-无网关", "10.0.0.120", 24),
            Adapter("2-有网关", "10.0.0.110", 24, gateway: "10.0.0.1"),
        };

        var choice = PlanAutoFill.SelectShareAddress("10.0.0.10", adapters);

        Assert.Equal("10.0.0.110", choice.Ip);
        Assert.False(choice.UsedFallback);
        Assert.Equal(string.Empty, choice.Reason);
    }

    [Fact]
    public void SelectShareAddress_MultiMatchWithoutGatewayPicksNameOrder()
    {
        var adapters = new[]
        {
            Adapter("B-网卡", "10.0.0.120", 24),
            Adapter("A-网卡", "10.0.0.110", 24),
        };

        var choice = PlanAutoFill.SelectShareAddress("10.0.0.10", adapters);

        Assert.Equal("10.0.0.110", choice.Ip);
        Assert.False(choice.UsedFallback);
        Assert.Equal(string.Empty, choice.Reason);
    }

    [Fact]
    public void SelectShareAddress_FallbackWhenNoMatch()
    {
        var adapters = new[]
        {
            Adapter("以太网", "192.168.110.36", 24, gateway: "192.168.110.1"),
        };

        var choice = PlanAutoFill.SelectShareAddress("10.0.0.10", adapters);

        Assert.Equal("192.168.110.36", choice.Ip);
        Assert.True(choice.UsedFallback);
        Assert.False(string.IsNullOrWhiteSpace(choice.Reason));
        Assert.Contains("高级设置", choice.Reason);
    }

    [Fact]
    public void SelectShareAddress_FallbackPrefersGatewayThenNameOrder()
    {
        var withGateway = new[]
        {
            Adapter("1-无网关", "192.168.110.37", 24),
            Adapter("2-有网关", "192.168.110.36", 24, gateway: "192.168.110.1"),
        };

        var choice = PlanAutoFill.SelectShareAddress("10.0.0.10", withGateway);

        Assert.Equal("192.168.110.36", choice.Ip);
        Assert.True(choice.UsedFallback);

        var noGateway = new[]
        {
            Adapter("B-网卡", "192.168.110.37", 24),
            Adapter("A-网卡", "192.168.110.36", 24),
        };

        var choice2 = PlanAutoFill.SelectShareAddress("10.0.0.10", noGateway);

        Assert.Equal("192.168.110.36", choice2.Ip);
        Assert.True(choice2.UsedFallback);
    }

    [Fact]
    public void SelectShareAddress_EmptyWhenNoCandidate()
    {
        var adapters = new[]
        {
            Adapter("APIPA", "169.254.10.20", 16, gateway: "169.254.0.1"),
            Adapter("vEthernet (WSL)", "172.20.0.1", 20, gateway: "172.20.0.1", isEthernet: false),
            Adapter("以太网 未连接", "10.0.0.110", 24, gateway: "10.0.0.1", isUp: false),
            Adapter("回环", "127.0.0.1", 8, isLoopback: true),
        };

        var choice = PlanAutoFill.SelectShareAddress("10.0.0.10", adapters);

        Assert.Equal(string.Empty, choice.Ip);
        Assert.True(choice.UsedFallback);
        Assert.False(string.IsNullOrWhiteSpace(choice.Reason));
        Assert.Contains("高级设置", choice.Reason);
    }

    [Fact]
    public void SelectShareAddress_InvalidBmcIpFallsBack()
    {
        var adapters = new[]
        {
            Adapter("以太网", "10.0.0.110", 24, gateway: "10.0.0.1"),
        };

        var choice = PlanAutoFill.SelectShareAddress("x", adapters);

        Assert.Equal("10.0.0.110", choice.Ip);
        Assert.True(choice.UsedFallback);
        Assert.False(string.IsNullOrWhiteSpace(choice.Reason));
    }

    [Fact]
    public void SelectShareAddress_NullAdaptersReturnsEmpty()
    {
        var choice = PlanAutoFill.SelectShareAddress("10.0.0.10", null!);

        Assert.Equal(string.Empty, choice.Ip);
        Assert.True(choice.UsedFallback);
        Assert.False(string.IsNullOrWhiteSpace(choice.Reason));
    }

    [Theory]
    [InlineData("10.0.0.10", "10.0.0.110", 24, true)]
    // /25 掩码 255.255.255.128：.10 与 .110 同属 10.0.0.0/25；.130 属 10.0.0.128/25。
    [InlineData("10.0.0.10", "10.0.0.110", 25, true)]
    [InlineData("10.0.0.10", "10.0.0.130", 25, false)]
    [InlineData("10.0.0.10", "10.0.0.110", 0, false)]
    [InlineData("10.0.0.10", "10.0.0.10", 32, true)]
    [InlineData("10.0.0.10", "10.0.0.110", 32, false)]
    [InlineData("10.0.0.10", "10.0.0.110", 33, false)]
    [InlineData("10.0.0.10", "10.0.0.110", -1, false)]
    [InlineData("10.0.0.10", "10.0.1.10", 16, true)]
    [InlineData("192.168.110.36", "192.168.110.10", 24, true)]
    [InlineData("10.0.0.10", "not-an-ip", 24, false)]
    [InlineData("", "10.0.0.10", 24, false)]
    [InlineData("10.0.0.10", "", 24, false)]
    public void IsSameSubnet_Boundaries(string ipA, string ipB, int prefixLength, bool expected)
    {
        Assert.Equal(expected, PlanAutoFill.IsSameSubnet(ipA, ipB, prefixLength));
    }

    [Theory]
    [InlineData(0, "run-20261226-180000")]
    [InlineData(1, "run-20261226-180000-2")]
    [InlineData(2, "run-20261226-180000-3")]
    public void DeriveRunFolderName_AppendsIndexSuffix(int duplicateIndex, string expected)
    {
        var now = new DateTime(2026, 12, 26, 18, 0, 0);

        Assert.Equal(expected, PlanAutoFill.DeriveRunFolderName(now, duplicateIndex));
    }

    [Fact]
    public void DeriveRunFolderName_NegativeIndexTreatedAsFirst()
    {
        var now = new DateTime(2026, 12, 26, 18, 0, 0);

        Assert.Equal("run-20261226-180000", PlanAutoFill.DeriveRunFolderName(now, -1));
    }

    [Fact]
    public void BuildShareUnc_UsesDefaultShareName()
    {
        Assert.Equal(@"\\10.0.0.110\OSDEPLOY", PlanAutoFill.BuildShareUnc("10.0.0.110"));
    }

    [Fact]
    public void BuildShareUnc_UsesCustomShareName()
    {
        Assert.Equal(@"\\10.0.0.110\MYSHARE", PlanAutoFill.BuildShareUnc("10.0.0.110", "MYSHARE"));
    }

    [Fact]
    public void Defaults_AreKylinAndOsDeploy()
    {
        Assert.Equal("kylin", PlanAutoFill.DefaultSysUser);
        Assert.Equal("OSDEPLOY", PlanAutoFill.DefaultShareName);
    }

    private static NetworkAdapterInfo Adapter(
        string name,
        string ipv4,
        int prefixLength,
        string gateway = "",
        bool isEthernet = true,
        bool isUp = true,
        bool isLoopback = false)
        => new(
            Id: $"id-{name}",
            Name: name,
            Description: name,
            MacAddress: string.Empty,
            StatusText: isUp ? "Up" : "Disconnected",
            IsUp: isUp,
            IsLoopback: isLoopback,
            IsDhcpEnabled: false,
            Ipv4: ipv4,
            PrefixLength: prefixLength,
            Gateway: gateway)
        {
            IsEthernet = isEthernet,
        };
}
