using H3CConfigGui.Core;

namespace H3CConfigGui.Tests;

/// <summary>
/// LocalIpConfig：本机 IP 配置核心逻辑（网卡读取、输入校验、前缀换算、netsh 命令生成、
/// 提权脚本生成、执行结果解析、默认网卡选择）。全部为纯逻辑，不触碰真实网卡即可断言。
/// </summary>
public class LocalIpConfigTests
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
    public void MaskToPrefix_RoundTrip()
    {
        Assert.Equal(24, LocalIpConfig.MaskToPrefix("255.255.255.0"));
        Assert.Equal(16, LocalIpConfig.MaskToPrefix("255.255.0.0"));
        Assert.Equal(26, LocalIpConfig.MaskToPrefix("255.255.255.192"));

        Assert.Equal("255.255.255.0", LocalIpConfig.PrefixToMask(24));
        Assert.Equal("255.255.0.0", LocalIpConfig.PrefixToMask(16));
        Assert.Equal("255.255.255.192", LocalIpConfig.PrefixToMask(26));
    }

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
    public void ReadAdapters_DoesNotThrow()
    {
        // 环境相关：只验证不抛、返回非 null，不校验数量/内容
        var adapters = LocalIpConfig.ReadAdapters();
        Assert.NotNull(adapters);
    }
}
