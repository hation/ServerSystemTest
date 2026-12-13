using System.Net.NetworkInformation;
using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>
/// LocalIpConfig：掩码/前缀换算、输入校验、netsh 命令与提权脚本生成、结果解析、
/// 默认网卡选择与 BMC 预设。用例集对齐 h3c 迁移基线，并保留共享侧额外/边界断言。
/// </summary>
public sealed class LocalIpConfigTests
{
    private static NetworkAdapterInfo Adapter(
        string id = "adapter-id",
        string name = "Ethernet 2",
        string ipv4 = "",
        int prefix = 24,
        bool isUp = true,
        bool isLoopback = false,
        bool isDhcpEnabled = false,
        string gateway = "")
        => new(id, name, name + " 描述", "001122334455", isUp ? "已连接" : "未连接",
               isUp, isLoopback, isDhcpEnabled, ipv4, prefix, gateway);

    private static LocalIpRequest StaticRequest(
        string adapterName = "Ethernet 2",
        string ip = "192.168.1.100",
        int prefix = 24,
        string gateway = "192.168.1.1")
        => new("adapter-id", adapterName, LocalIpMode.Static, ip, prefix, gateway);

    // ────────────────────────── 掩码/前缀换算 ──────────────────────────

    [Fact]
    public void MaskToPrefix_RoundTrip()
    {
        Assert.Equal(24, LocalIpConfig.MaskToPrefix("255.255.255.0"));
        Assert.Equal(16, LocalIpConfig.MaskToPrefix("255.255.0.0"));
        Assert.Equal(26, LocalIpConfig.MaskToPrefix("255.255.255.192"));

        Assert.Equal("255.255.255.0", LocalIpConfig.PrefixToMask(24));
        Assert.Equal("255.255.0.0", LocalIpConfig.PrefixToMask(16));
        Assert.Equal("255.255.255.192", LocalIpConfig.PrefixToMask(26));
    }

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

    // ──────────────────────────── 输入校验 ────────────────────────────

    [Fact]
    public void Validate_AcceptsStaticInSubnet()
    {
        Assert.Null(LocalIpConfig.Validate(StaticRequest()));
        // 网关允许为空
        Assert.Null(LocalIpConfig.Validate(StaticRequest(gateway: "")));
        // /30 也是合法边界
        Assert.Null(LocalIpConfig.Validate(StaticRequest(ip: "192.168.1.2", prefix: 30, gateway: "192.168.1.1")));
    }

    [Fact]
    public void Validate_RejectsGatewayOutsideSubnet()
    {
        var message = LocalIpConfig.Validate(StaticRequest(ip: "192.168.1.100", prefix: 24, gateway: "192.168.2.1"));

        Assert.NotNull(message);
        Assert.Contains("同网段", message);
    }

    [Fact]
    public void Validate_RejectsBadMask()
    {
        Assert.Equal(-1, LocalIpConfig.MaskToPrefix("255.0.255.0"));
        Assert.Equal(-1, LocalIpConfig.MaskToPrefix("255.255.255.1"));
        Assert.Equal(-1, LocalIpConfig.MaskToPrefix("不是掩码"));

        Assert.NotNull(LocalIpConfig.Validate(StaticRequest(prefix: 0)));
        Assert.NotNull(LocalIpConfig.Validate(StaticRequest(prefix: 31)));
        Assert.NotNull(LocalIpConfig.Validate(StaticRequest(prefix: 32)));
        Assert.NotNull(LocalIpConfig.Validate(StaticRequest(ip: "999.1.1.1")));
    }

    [Theory]
    [InlineData("0.0.0.0")]
    [InlineData("127.0.0.1")]
    [InlineData("224.0.0.1")]
    [InlineData("239.255.255.255")]
    [InlineData("255.255.255.255")]
    public void Validate_RejectsLoopbackAndBroadcast(string ip)
    {
        Assert.NotNull(LocalIpConfig.Validate(StaticRequest(ip: ip, gateway: "")));
    }

    [Fact]
    public void Validate_Dhcp_IgnoresIpFields()
    {
        var request = new LocalIpRequest("adapter-id", "Ethernet 2", LocalIpMode.Dhcp, "not-an-ip", 99, "bad-gateway");

        Assert.Null(LocalIpConfig.Validate(request));
        // 但网卡名仍必须非空
        Assert.NotNull(LocalIpConfig.Validate(
            new LocalIpRequest("adapter-id", "", LocalIpMode.Dhcp, "", 0, "")));
    }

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

    // ──────────────────────────── netsh 命令 ────────────────────────────

    [Fact]
    public void BuildNetshCommands_Static_IncludesNameIpMaskGateway()
    {
        var commands = LocalIpConfig.BuildNetshCommands(StaticRequest());

        Assert.Contains(commands, c => c.Contains("name=\"Ethernet 2\""));
        Assert.Contains(commands, c => c.Contains("static 192.168.1.100 255.255.255.0 192.168.1.1"));

        var withoutGateway = LocalIpConfig.BuildNetshCommands(StaticRequest(gateway: ""));
        Assert.Contains(withoutGateway, c => c.EndsWith("static 192.168.1.100 255.255.255.0"));
    }

    [Fact]
    public void BuildNetshCommands_Dhcp_UsesDhcp()
    {
        var commands = LocalIpConfig.BuildNetshCommands(
            new LocalIpRequest("adapter-id", "Ethernet 2", LocalIpMode.Dhcp, "", 0, ""));

        Assert.Contains(commands, c => c.Contains("set address name=\"Ethernet 2\" dhcp"));
        Assert.DoesNotContain(commands, c => c.Contains("static"));
    }

    // ──────────────────────────── 提权脚本 ────────────────────────────

    [Fact]
    public void BuildElevationScript_EscapesSingleQuoteInAdapterName()
    {
        var script = LocalIpConfig.BuildElevationScript(
            StaticRequest(adapterName: "O'Brien 网卡"), @"C:\temp\local-ip-result.json");

        // 单引号翻倍转义后的 PS 字面量
        Assert.Contains("'O''Brien 网卡'", script);
        // 不能出现未转义的裸字面量
        Assert.DoesNotContain("'O'Brien 网卡'", script);
    }

    [Fact]
    public void BuildElevationScript_WritesResultJson()
    {
        var resultPath = Path.Combine(Path.GetTempPath(), "local-ip-result-" + Guid.NewGuid().ToString("N") + ".json");
        var script = LocalIpConfig.BuildElevationScript(StaticRequest(), resultPath);

        Assert.Contains(resultPath, script);
        Assert.Contains("ConvertTo-Json", script);
        Assert.Contains("netsh.exe", script);
        Assert.Contains("2>&1", script);
        Assert.Contains("$LASTEXITCODE", script);
    }

    // ──────────────────────────── 结果解析 ────────────────────────────

    [Fact]
    public void ParseElevationResult_SuccessAndFailure()
    {
        var ok = LocalIpConfig.ParseElevationResult("{\"Success\":true,\"Outputs\":[\"ok\"],\"Error\":\"\"}", 0);
        Assert.True(ok.Success);
        Assert.Contains("ok", ok.Outputs);

        var cancelled = LocalIpConfig.ParseElevationResult(null, 1223);
        Assert.False(cancelled.Success);
        Assert.Contains("取消", cancelled.Message);

        var broken = LocalIpConfig.ParseElevationResult("不是 JSON", 1);
        Assert.False(broken.Success);
        Assert.Contains("不是 JSON", broken.Message);

        var failed = LocalIpConfig.ParseElevationResult(
            "{\"Success\":false,\"Outputs\":[\"拒绝访问\"],\"Error\":\"拒绝访问\"}", 1);
        Assert.False(failed.Success);
        Assert.Contains("拒绝访问", failed.Message);
    }

    // ──────────────────────────── 默认网卡选择 ────────────────────────────

    [Fact]
    public void SelectDefaultAdapterId_PrefersHdmSubnet()
    {
        var adapters = new[]
        {
            Adapter(id: "a", ipv4: "192.168.1.50", prefix: 24),
            Adapter(id: "b", ipv4: "10.0.0.5", prefix: 24),
        };

        Assert.Equal("a", LocalIpConfig.SelectDefaultAdapterId(adapters, "192.168.1.2"));
    }

    [Fact]
    public void SelectDefaultAdapterId_FallsBackToKnownBmcSubnet()
    {
        var adapters = new[]
        {
            Adapter(id: "a", ipv4: "192.168.2.30", prefix: 24),
            Adapter(id: "b", ipv4: "10.0.0.5", prefix: 24),
        };

        Assert.Equal("a", LocalIpConfig.SelectDefaultAdapterId(adapters, ""));
    }

    [Fact]
    public void SelectDefaultAdapterId_FallsBackToFirstUp()
    {
        var adapters = new[]
        {
            Adapter(id: "down", ipv4: "172.16.0.5", isUp: false),
            Adapter(id: "loop", ipv4: "127.0.0.1", isLoopback: true),
            Adapter(id: "up", ipv4: "10.9.8.7", isUp: true),
        };

        Assert.Equal("up", LocalIpConfig.SelectDefaultAdapterId(adapters, ""));
        Assert.Null(LocalIpConfig.SelectDefaultAdapterId(Array.Empty<NetworkAdapterInfo>(), "192.168.1.2"));
    }

    // ──────────────────────────── 生效判定 ────────────────────────────

    [Fact]
    public void MatchesRequest_DhcpOnlyRequiresDhcpEnabled()
    {
        var dhcpRequest = new LocalIpRequest("adapter-id", "Ethernet 2", LocalIpMode.Dhcp, "192.168.1.100", 24, "");
        Assert.True(LocalIpConfig.MatchesRequest(Adapter(isDhcpEnabled: true, ipv4: ""), dhcpRequest));
        Assert.False(LocalIpConfig.MatchesRequest(Adapter(isDhcpEnabled: false, ipv4: ""), dhcpRequest));

        var staticRequest = StaticRequest();
        Assert.True(LocalIpConfig.MatchesRequest(Adapter(ipv4: "192.168.1.100", prefix: 24), staticRequest));
        Assert.False(LocalIpConfig.MatchesRequest(Adapter(ipv4: "192.168.1.101", prefix: 24), staticRequest));
        Assert.False(LocalIpConfig.MatchesRequest(Adapter(ipv4: "192.168.1.100", prefix: 16), staticRequest));
    }

    [Fact]
    public void MatchesRequest_Static_ComparesIpAndPrefix()
    {
        var request = new LocalIpRequest("id", "Eth0", LocalIpMode.Static, "192.168.1.10", 24, "");
        Assert.True(LocalIpConfig.MatchesRequest(Adapter(id: "id", ipv4: "192.168.1.10", prefix: 24), request));
        Assert.False(LocalIpConfig.MatchesRequest(Adapter(id: "id", ipv4: "192.168.1.11", prefix: 24), request));
        Assert.False(LocalIpConfig.MatchesRequest(Adapter(id: "id", ipv4: "192.168.1.10", prefix: 25), request));
    }

    [Fact]
    public void MatchesRequest_Dhcp_RequiresDhcpEnabled()
    {
        var request = new LocalIpRequest("id", "Eth0", LocalIpMode.Dhcp, "", 0, "");
        Assert.True(LocalIpConfig.MatchesRequest(Adapter(id: "id", ipv4: "192.168.1.10", prefix: 24, isDhcpEnabled: true), request));
        Assert.False(LocalIpConfig.MatchesRequest(Adapter(id: "id", ipv4: "192.168.1.10", prefix: 24, isDhcpEnabled: false), request));
    }

    // ──────────────────────── 网卡读取 / BMC 预设 ────────────────────────

    [Fact]
    public void ReadAdapters_DoesNotThrow()
    {
        // 环境相关：只验证不抛、返回非 null，不校验数量/内容
        var adapters = LocalIpConfig.ReadAdapters();
        Assert.NotNull(adapters);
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
        var adapters = new[] { Adapter(id: "Eth0", ipv4: "10.0.0.5", prefix: 24) };
        Assert.NotNull(LocalIpConfig.FindAdapter(adapters, "eth0"));
        Assert.Null(LocalIpConfig.FindAdapter(adapters, "missing"));
    }

    // ──────────────────────── 以太网判定（纯函数） ────────────────────────

    [Fact]
    public void IsEthernetType_OnlyEthernetAndGigabitEthernet()
    {
        Assert.True(LocalIpConfig.IsEthernetType(NetworkInterfaceType.Ethernet));
        Assert.True(LocalIpConfig.IsEthernetType(NetworkInterfaceType.GigabitEthernet));
        Assert.False(LocalIpConfig.IsEthernetType(NetworkInterfaceType.Wireless80211));
        Assert.False(LocalIpConfig.IsEthernetType(NetworkInterfaceType.Loopback));
        Assert.False(LocalIpConfig.IsEthernetType(NetworkInterfaceType.Tunnel));
        Assert.False(LocalIpConfig.IsEthernetType(NetworkInterfaceType.Ppp));
    }

    /// <summary>物理有线卡（含 USB 网卡）：描述无虚拟网卡标记 → 视为有线以太网卡。</summary>
    [Theory]
    [InlineData("Ethernet", "Intel(R) I210 Gigabit Network Connection")]
    [InlineData("以太网 2", "Intel(R) I210 Gigabit Network Connection")]
    [InlineData("以太网", "ASIX AX88179 USB 3.0 to Gigabit Ethernet Adapter")]
    [InlineData("Ethernet 3", "Realtek PCIe GbE Family Controller")]
    public void IsEthernetName_PhysicalAndUsbAdapters_ReturnsTrue(string name, string description)
        => Assert.True(LocalIpConfig.IsEthernetName(name, description));

    /// <summary>虚拟/软件网卡：即便类型是 Ethernet，连接名或描述命中标记也必须排除。</summary>
    [Theory]
    [InlineData("vEthernet (Default Switch)", "Hyper-V Virtual Ethernet Adapter")]
    [InlineData("TAP-Windows Adapter V9", "TAP-Windows Adapter V9")]
    [InlineData("Ethernet", "Microsoft Network Adapter Multiplexor Driver")]
    [InlineData("Loopback Pseudo-Interface 1", "Loopback")]
    [InlineData("WireGuard Tunnel", "WireGuard Tunnel")]
    [InlineData("Tailscale", "Tailscale Tunnel")]
    [InlineData("ZeroTier One [123]", "ZeroTier Virtual Port")]
    [InlineData("vEthernet (WSL)", "WSL")]
    [InlineData("VMware Network Adapter VMnet8", "VMware Virtual Ethernet Adapter")]
    [InlineData("VirtualBox Host-Only Network", "VirtualBox Host-Only Ethernet Adapter")]
    [InlineData("Wi-Fi Direct Virtual Adapter", "Wi-Fi Direct")]
    [InlineData("以太网 4", "虚拟网卡测试")]
    [InlineData("蓝牙网络连接", "Bluetooth Device (PAN)")]
    [InlineData("Ethernet 5", "Sangfor SSL VPN CS Support System VNIC")]
    [InlineData("Ethernet 6", "Cisco AnyConnect Secure Mobility Client Virtual Miniport Adapter for Windows x64")]
    [InlineData("Ethernet 7", "PANGP Virtual Ethernet Adapter")]
    [InlineData("Juniper Network Connect Virtual Adapter", "Juniper Network Connect Virtual Adapter")]
    [InlineData("Pulse Secure", "Pulse Secure Virtual Adapter")]
    public void IsEthernetName_VirtualAdapters_ReturnsFalse(string name, string description)
        => Assert.False(LocalIpConfig.IsEthernetName(name, description));

    [Fact]
    public void IsEthernetName_EmptyInputs_TreatedAsNonVirtual()
    {
        Assert.True(LocalIpConfig.IsEthernetName("", ""));
        Assert.True(LocalIpConfig.IsEthernetName(null, null));
    }
}
