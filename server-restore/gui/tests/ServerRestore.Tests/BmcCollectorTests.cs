using System.Text.Json;
using System.Text.Json.Nodes;
using ServerRestore.Core.Collect;
using ServerRestore.Core.Discovery;
using ServerRestore.Core.Transport;

namespace ServerRestore.Tests;

/// <summary>
/// BMC 域采集：账号只取 <c>UserName</c>/<c>RoleId</c>/<c>Enabled</c>（口令字段绝不进结果），
/// 网络只取管理口地址与 DHCP 标志，服务只记读得到 <c>ProtocolEnabled</c> 的开关。
/// 账号表不可读（现场常见 401/403）时整域 Missing，不抛异常打断其它域。
/// </summary>
public class BmcCollectorTests
{
    private const string SystemPath = "/redfish/v1/Systems/1";
    private const string ManagerPath = "/redfish/v1/Managers/1";
    private const string AccountsPath = "/redfish/v1/AccountService/Accounts";
    private const string AccountAdmin = AccountsPath + "/1";
    private const string AccountOperator = AccountsPath + "/2";
    private const string InterfaceCollectionPath = ManagerPath + "/EthernetInterfaces";
    private const string InterfacePath = InterfaceCollectionPath + "/1";
    private const string NetworkProtocolPath = ManagerPath + "/NetworkProtocol";

    private static readonly RedfishResources Resources = new(SystemPath, ManagerPath, null, null);

    [Fact]
    public async Task Reads_users_network_and_services()
    {
        var client = Healthy();

        var result = await new BmcCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Equal(2, result.Value.Users.Count);
        Assert.Equal("admin", result.Value.Users[0].Name);
        Assert.Equal("Administrator", result.Value.Users[0].Role);
        Assert.True(result.Value.Users[0].Enabled);
        Assert.Equal("operator", result.Value.Users[1].Name);
        Assert.Equal("Operator", result.Value.Users[1].Role);
        Assert.False(result.Value.Users[1].Enabled);

        Assert.Equal("192.168.1.10", result.Value.Network.Ip);
        Assert.False(result.Value.Network.Dhcp);

        Assert.Equal(4, result.Value.Services.Count);
        Assert.True(result.Value.Services["ssh"]);
        Assert.False(result.Value.Services["https"]);
        Assert.True(result.Value.Services["ipmi"]);
        Assert.True(result.Value.Services["snmp"]);
    }

    [Fact]
    public async Task Account_service_forbidden_marks_the_domain_missing()
    {
        // 普通管理员账号读 AccountService 常被拒（401/403）：这是"账号域采不到"，不是异常
        var client = new FakeClient().Throw(
            AccountsPath,
            new RedfishException("Redfish GET " + AccountsPath + " 返回 HTTP 403 Forbidden", 403));

        var result = await new BmcCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsMissing);
        Assert.False(result.IsOk);
        var error = result.Error ?? string.Empty;
        Assert.Contains("bmc.users", error);
        Assert.Contains("403", error);
        // 账号表读不到时整域已缺失，不该再去探测网络/服务（白打 GET，还可能触发额外锁定）
        Assert.DoesNotContain(InterfaceCollectionPath, client.Requests);
        Assert.DoesNotContain(NetworkProtocolPath, client.Requests);
    }

    [Fact]
    public async Task Services_without_protocol_flags_are_not_recorded()
    {
        // 导出的 JSON 里没有的键就当作"这台机器不提供/没读到"，不能补 false 冒充真实值
        var client = Healthy().Set(NetworkProtocolPath, new JsonObject
        {
            ["SSH"] = new JsonObject { ["ProtocolEnabled"] = true },
            ["SNMP"] = new JsonObject(),
        });

        var result = await new BmcCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        var service = Assert.Single(result.Value.Services);
        Assert.Equal("ssh", service.Key);
        Assert.True(service.Value);
        Assert.False(result.Value.Services.ContainsKey("https"));
        Assert.False(result.Value.Services.ContainsKey("ipmi"));
        Assert.False(result.Value.Services.ContainsKey("snmp"));
    }

    [Fact]
    public async Task Dhcp_enabled_without_lease_keeps_empty_ip()
    {
        // DHCP 开了但还没拿到租约：地址为空是正常现象，DHCP 标志必须留住
        var client = Healthy().Set(InterfacePath, new JsonObject
        {
            ["IPv4Addresses"] = new JsonArray(),
            ["DHCPv4"] = new JsonObject { ["Enabled"] = true },
        });

        var result = await new BmcCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Equal(string.Empty, result.Value.Network.Ip);
        Assert.True(result.Value.Network.Dhcp);
    }

    [Fact]
    public async Task Boolean_dhcpv4_is_read_as_the_dhcp_flag()
    {
        // 个别固件把 DHCPv4 直接写成布尔，而不是 {"Enabled": ...}
        var client = Healthy().Set(InterfacePath, new JsonObject
        {
            ["IPv4Addresses"] = new JsonArray(),
            ["DHCPv4"] = true,
        });

        var result = await new BmcCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Equal(string.Empty, result.Value.Network.Ip);
        Assert.True(result.Value.Network.Dhcp);
    }

    [Fact]
    public async Task Accounts_with_blank_user_name_are_skipped()
    {
        // 隐藏账号/占位账号的 UserName 为空：跳过而不是记一条空名字的账号
        var client = Healthy()
            .Set(AccountsPath, new JsonObject
            {
                ["Members"] = new JsonArray(
                    new JsonObject { ["@odata.id"] = AccountAdmin },
                    new JsonObject { ["@odata.id"] = AccountOperator },
                    new JsonObject { ["@odata.id"] = AccountsPath + "/3" },
                    new JsonObject { ["UserName"] = "   ", ["RoleId"] = "Operator", ["Enabled"] = true }),
            })
            .Set(AccountsPath + "/3", new JsonObject
            {
                ["UserName"] = " ",
                ["RoleId"] = "Operator",
                ["Enabled"] = true,
            });

        var result = await new BmcCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Equal(2, result.Value.Users.Count);
        Assert.Equal("admin", result.Value.Users[0].Name);
        Assert.Equal("operator", result.Value.Users[1].Name);
    }

    [Fact]
    public async Task Account_password_never_enters_the_section()
    {
        // 设备即使把口令字段放进账号资源，也不允许进快照（不读、不记、不落盘）
        var client = Healthy().Set(AccountAdmin, new JsonObject
        {
            ["UserName"] = "admin",
            ["RoleId"] = "Administrator",
            ["Enabled"] = true,
            ["Password"] = "Sup3rSecret!",
            ["Oem"] = new JsonObject { ["H3C"] = new JsonObject { ["PasswordHash"] = "deadbeef" } },
        });

        var result = await new BmcCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        var json = JsonSerializer.Serialize(result.Value);
        Assert.DoesNotContain("password", json, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("Sup3rSecret!", json);
        Assert.DoesNotContain("deadbeef", json);
    }

    [Fact]
    public async Task Empty_interface_collection_is_ok_with_empty_ip()
    {
        // 管理器没有管理口（或集合为空）：网络事实是"没有地址"，域仍然成立
        var client = Healthy().Set(InterfaceCollectionPath, Members());

        var result = await new BmcCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Equal(string.Empty, result.Value.Network.Ip);
        Assert.False(result.Value.Network.Dhcp);
    }

    [Fact]
    public async Task Unreadable_interface_collection_is_missing()
    {
        var client = Healthy().Throw(
            InterfaceCollectionPath,
            new RedfishException("Redfish GET " + InterfaceCollectionPath + " 返回 HTTP 500", 500));

        var result = await new BmcCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsMissing);
        var error = result.Error ?? string.Empty;
        Assert.Contains("bmc.network", error);
        Assert.Contains("500", error);
    }

    private static FakeClient Healthy() => new FakeClient()
        .Set(AccountsPath, Members(AccountAdmin, AccountOperator))
        .Set(AccountAdmin, Account("admin", "Administrator", enabled: true))
        .Set(AccountOperator, Account("operator", "Operator", enabled: false))
        .Set(InterfaceCollectionPath, Members(InterfacePath))
        .Set(InterfacePath, new JsonObject
        {
            ["IPv4Addresses"] = new JsonArray(new JsonObject { ["Address"] = "192.168.1.10" }),
            ["DHCPv4"] = new JsonObject { ["Enabled"] = false },
        })
        .Set(NetworkProtocolPath, Protocols(("SSH", true), ("HTTPS", false), ("IPMI", true), ("SNMP", true)));

    private static JsonObject Members(params string[] paths) => new()
    {
        ["Members@odata.count"] = paths.Length,
        ["Members"] = new JsonArray(paths
            .Select(path => (JsonNode)new JsonObject { ["@odata.id"] = path })
            .ToArray()),
    };

    private static JsonObject Account(string name, string role, bool enabled) => new()
    {
        ["UserName"] = name,
        ["RoleId"] = role,
        ["Enabled"] = enabled,
    };

    private static JsonObject Protocols(params (string Name, bool Enabled)[] protocols)
    {
        var protocolsObject = new JsonObject();
        foreach (var (name, enabled) in protocols)
        {
            protocolsObject[name] = new JsonObject { ["ProtocolEnabled"] = enabled };
        }

        return protocolsObject;
    }

    /// <summary>
    /// 内存假客户端：按路径返回预置 JSON，未登记的路径按 <see cref="IRedfishClient"/> 的 404 语义返回 null；
    /// 只有显式登记异常时才抛。记录请求路径，用来断言采集只发 GET、且没有多余的资源探测。
    /// </summary>
    private sealed class FakeClient : IRedfishClient
    {
        private readonly Dictionary<string, JsonNode?> _bodies = new(StringComparer.OrdinalIgnoreCase);
        private readonly Dictionary<string, Exception> _failures = new(StringComparer.OrdinalIgnoreCase);

        public List<string> Requests { get; } = new();

        public FakeClient Set(string path, JsonNode? body)
        {
            _bodies[path] = body;
            return this;
        }

        public FakeClient Throw(string path, Exception exception)
        {
            _failures[path] = exception;
            return this;
        }

        public Task<JsonNode?> GetAsync(string path, CancellationToken ct)
        {
            Requests.Add(path);
            if (_failures.TryGetValue(path, out var failure))
            {
                throw failure;
            }

            return Task.FromResult(_bodies.GetValueOrDefault(path));
        }

        public void Dispose()
        {
        }
    }
}
