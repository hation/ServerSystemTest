using System.Text.Json.Nodes;
using ServerRestore.Core.Collect;
using ServerRestore.Core.Discovery;
using ServerRestore.Core.Model;
using ServerRestore.Core.Transport;

namespace ServerRestore.Tests;

/// <summary>
/// 采集编排：六个域并行，任一个域缺失/异常都不打断其它域，原因折进 <c>Meta.Unknowns</c>；
/// 模型无法表达的"未知"（内存 0 / CPU 核数 0 / 空 MAC）由编排层补写成 unknowns。
/// <para>
/// 另外锁定 <see cref="CachedRedfishClient"/> 的缓存语义：同一次采集内同一路径只发一次 GET，
/// 404 的 null 也缓存，失败一律不缓存。
/// </para>
/// </summary>
public class SnapshotCollectorTests
{
    private const string SystemPath = "/redfish/v1/Systems/1";
    private const string BiosPath = "/redfish/v1/Systems/1/Bios";
    private const string StoragePath = "/redfish/v1/Systems/1/Storage";
    private const string ControllerPath = "/redfish/v1/Systems/1/Storage/1";
    private const string VolumesPath = "/redfish/v1/Systems/1/Storage/1/Volumes";
    private const string NicCollectionPath = "/redfish/v1/Systems/1/EthernetInterfaces";
    private const string ManagerPath = "/redfish/v1/Managers/1";
    private const string ManagerNicCollectionPath = "/redfish/v1/Managers/1/EthernetInterfaces";
    private const string ManagerNicPath = "/redfish/v1/Managers/1/EthernetInterfaces/1";
    private const string NetworkProtocolPath = "/redfish/v1/Managers/1/NetworkProtocol";
    private const string AccountsPath = "/redfish/v1/AccountService/Accounts";
    private const string AccountAdmin = "/redfish/v1/AccountService/Accounts/1";

    private static readonly RedfishResources Resources = new(SystemPath, ManagerPath, StoragePath, BiosPath);

    [Fact]
    public async Task One_domain_missing_does_not_abort_others()
    {
        // 账号表 403（现场最常见的 BMC 域缺失）：整域 Missing，但其余五域照常采到
        var client = Healthy().Throw(
            AccountsPath,
            new RedfishException("Redfish GET " + AccountsPath + " 返回 HTTP 403 Forbidden", 403));

        var snapshot = await new SnapshotCollector().CollectAsync(client, Resources, "P0", CancellationToken.None);

        Assert.Equal("P0", snapshot.Meta.Stage);
        Assert.Equal("210235A1XXXX", snapshot.Identity.SerialNumber);
        Assert.Equal("UniServer R4970 G7", snapshot.Identity.Model);
        Assert.Equal("5.30", snapshot.Firmware.Bios);
        Assert.Equal("2.45", snapshot.Firmware.Bmc);
        Assert.Equal("UEFI", snapshot.Bios.BootMode);
        Assert.Equal("UEFI", snapshot.Boot.Mode);
        var controller = Assert.Single(snapshot.Raid.Controllers);
        Assert.Equal("H3C RAID PM8204", controller.Model);
        Assert.Empty(controller.Vds);
        Assert.Empty(snapshot.Bmc.Users);

        // 只有失败的那一域进 unknowns，且保留采集器给的"域名.字段 + 原因"
        var unknown = Assert.Single(snapshot.Meta.Unknowns);
        Assert.Contains("bmc.users", unknown);
        Assert.Contains("403", unknown);

        Assert.Equal(new[] { "redfish" }, snapshot.Meta.ChannelsUsed);
        Assert.Empty(snapshot.Meta.Warnings);
        Assert.False(string.IsNullOrWhiteSpace(snapshot.Meta.CollectorVersion));
        Assert.False(string.IsNullOrWhiteSpace(snapshot.Meta.SnapshotId));
        Assert.True((DateTimeOffset.Now - snapshot.Meta.CollectedAt).Duration() < TimeSpan.FromMinutes(1));
    }

    [Fact]
    public async Task Shared_system_and_bios_resources_are_fetched_once()
    {
        // 身份/固件/启动都要读 System，BIOS/启动都要读 Bios：编排层用缓存装饰器收敛成一次 GET
        var client = Healthy();

        await new SnapshotCollector().CollectAsync(client, Resources, "P0", CancellationToken.None);

        Assert.Equal(1, client.Requests.Count(path => path == SystemPath));
        Assert.Equal(1, client.Requests.Count(path => path == BiosPath));
    }

    [Fact]
    public async Task Unexpected_exception_in_one_domain_is_recorded_not_thrown()
    {
        // 采集器只把 RedfishException 折成 Missing；其它异常由编排层兜住，不能把整次采集带崩
        var client = Healthy().Throw(NetworkProtocolPath, new InvalidOperationException("boom"));

        var snapshot = await new SnapshotCollector().CollectAsync(client, Resources, "P0", CancellationToken.None);

        var unknown = Assert.Single(snapshot.Meta.Unknowns);
        Assert.Contains("bmc 采集异常", unknown);
        Assert.Contains("boom", unknown);
        Assert.Equal("210235A1XXXX", snapshot.Identity.SerialNumber);
    }

    [Fact]
    public async Task Canceled_token_is_rethrown()
    {
        using var cts = new CancellationTokenSource();
        cts.Cancel();

        await Assert.ThrowsAnyAsync<OperationCanceledException>(
            () => new SnapshotCollector().CollectAsync(Healthy(), Resources, "P0", cts.Token));
    }

    [Fact]
    public async Task Zero_memory_total_becomes_unknown()
    {
        // 模型 int 无法表达"未知"：0 GiB 必须补写成 unknowns，否则 R1 会把"没采到"当"真的没内存"
        var system = FixtureNode("system.json");
        system.AsObject().Remove("MemorySummary");

        var snapshot = await CollectAsync(Healthy().Set(SystemPath, system));

        Assert.Contains("identity.memory_total_gb 为空", snapshot.Meta.Unknowns);
    }

    [Fact]
    public async Task Zero_cpu_count_becomes_unknown()
    {
        var system = FixtureNode("system.json");
        system["ProcessorSummary"] = new JsonObject { ["Model"] = "Intel(R) Xeon(R) Gold 6330 CPU @ 2.00GHz" };

        var snapshot = await CollectAsync(Healthy().Set(SystemPath, system));

        Assert.Contains("identity.cpu_count 为空", snapshot.Meta.Unknowns);
    }

    [Fact]
    public async Task Nic_without_mac_becomes_unknown()
    {
        var nic = FixtureNode("network-interface-1.json");
        nic.AsObject().Remove("MACAddress");
        var client = Healthy()
            .Set(NicCollectionPath, Members(NicCollectionPath + "/1"))
            .Set(NicCollectionPath + "/1", nic);

        var snapshot = await CollectAsync(client);

        Assert.Contains("identity.nics 的 MAC 为空", snapshot.Meta.Unknowns);
    }

    [Fact]
    public async Task Zero_nics_becomes_unknown()
    {
        // 一张网卡都没采到不等于"这台机器没有网卡"：不写 unknowns，R1 会把空列表当成"一致"
        var system = FixtureNode("system.json");
        system.AsObject().Remove("EthernetInterfaces");

        var snapshot = await CollectAsync(Healthy().Set(SystemPath, system));

        Assert.Empty(snapshot.Identity.Nics);
        Assert.Contains("identity.nics 为空", snapshot.Meta.Unknowns);
    }

    [Fact]
    public async Task Unknowns_are_deduplicated_and_sorted()
    {
        // 同一原因被多个域/多条数据重复报出时只留一条，并按序排列，便于跨快照 diff
        var system = FixtureNode("system.json");
        system.AsObject().Remove("MemorySummary");
        system["ProcessorSummary"] = new JsonObject { ["Model"] = "Intel(R) Xeon(R) Gold 6330 CPU @ 2.00GHz" };
        var nic = FixtureNode("network-interface-1.json");
        nic.AsObject().Remove("MACAddress");
        var client = Healthy()
            .Set(SystemPath, system)
            .Set(NicCollectionPath, Members(NicCollectionPath + "/1", NicCollectionPath + "/2"))
            .Set(NicCollectionPath + "/1", nic)
            .Throw(AccountsPath, new RedfishException("Redfish GET " + AccountsPath + " 返回 HTTP 403 Forbidden", 403));

        var snapshot = await CollectAsync(client);

        Assert.Equal(snapshot.Meta.Unknowns.Distinct(StringComparer.Ordinal), snapshot.Meta.Unknowns);
        Assert.Equal(snapshot.Meta.Unknowns.OrderBy(text => text, StringComparer.Ordinal), snapshot.Meta.Unknowns);
        Assert.Equal(
            new[]
            {
                "bmc.users 不可读：Redfish GET " + AccountsPath + " 返回 HTTP 403 Forbidden",
                "identity.cpu_count 为空",
                "identity.memory_total_gb 为空",
                "identity.nics 的 MAC 为空",
            },
            snapshot.Meta.Unknowns);
    }

    [Fact]
    public async Task Cached_client_issues_one_get_per_path()
    {
        var inner = new FakeClient().Set(SystemPath, new JsonObject { ["Id"] = "1" });
        var client = new CachedRedfishClient(inner);

        var first = await client.GetAsync(SystemPath, CancellationToken.None);
        var second = await client.GetAsync(SystemPath, CancellationToken.None);

        Assert.Same(first, second);
        Assert.Equal(1, inner.Requests.Count(path => path == SystemPath));
    }

    [Fact]
    public async Task Cached_client_caches_404_as_null()
    {
        // 404 是"这台机器没有这块"的事实，同样只该问一次
        var inner = new FakeClient();
        var client = new CachedRedfishClient(inner);

        Assert.Null(await client.GetAsync("/missing", CancellationToken.None));
        Assert.Null(await client.GetAsync("/missing", CancellationToken.None));

        Assert.Equal(1, inner.Requests.Count(path => path == "/missing"));
    }

    [Fact]
    public async Task Cached_client_does_not_cache_failures()
    {
        // 通道故障/超时不是"没有这块"，下一次读取必须重新发 GET
        var inner = new FakeClient().Throw(SystemPath, new RedfishException("Redfish GET " + SystemPath + " 返回 HTTP 500", 500));
        var client = new CachedRedfishClient(inner);

        await Assert.ThrowsAsync<RedfishException>(() => client.GetAsync(SystemPath, CancellationToken.None));
        await Assert.ThrowsAsync<RedfishException>(() => client.GetAsync(SystemPath, CancellationToken.None));

        Assert.Equal(2, inner.Requests.Count(path => path == SystemPath));
    }

    [Fact]
    public async Task Cached_client_coalesces_concurrent_reads_of_the_same_path()
    {
        // 六域并行时会同时读 System：并发调用也必须合并成一次 GET
        var inner = new GatedClient();
        var client = new CachedRedfishClient(inner);

        var first = client.GetAsync(SystemPath, CancellationToken.None);
        var second = client.GetAsync(SystemPath, CancellationToken.None);
        inner.Release(new JsonObject { ["Id"] = "1" });

        var results = await Task.WhenAll(first, second);

        Assert.Equal(1, inner.Requests);
        Assert.Same(results[0], results[1]);
    }

    private static Task<Snapshot> CollectAsync(FakeClient client) =>
        new SnapshotCollector().CollectAsync(client, Resources, "P0", CancellationToken.None);

    private static FakeClient Healthy() => new FakeClient()
        .Set(SystemPath, Fixture("system.json"))
        .Set(BiosPath, Fixture("bios.json"))
        .Set(NicCollectionPath, Fixture("ethernet-interfaces.json"))
        .Set(NicCollectionPath + "/1", Fixture("network-interface-1.json"))
        .Set(NicCollectionPath + "/2", Fixture("network-interface-2.json"))
        .Set(ManagerPath, Fixture("manager.json"))
        .Set(AccountsPath, Members(AccountAdmin))
        .Set(AccountAdmin, new JsonObject
        {
            ["UserName"] = "admin",
            ["RoleId"] = "Administrator",
            ["Enabled"] = true,
        })
        .Set(ManagerNicCollectionPath, Members(ManagerNicPath))
        .Set(ManagerNicPath, new JsonObject
        {
            ["IPv4Addresses"] = new JsonArray(new JsonObject { ["Address"] = "192.168.1.10" }),
            ["DHCPv4"] = new JsonObject { ["Enabled"] = false },
        })
        .Set(NetworkProtocolPath, new JsonObject { ["SSH"] = new JsonObject { ["ProtocolEnabled"] = true } })
        .Set(StoragePath, Members(ControllerPath))
        .Set(ControllerPath, new JsonObject
        {
            ["Model"] = "H3C RAID PM8204",
            ["Volumes"] = new JsonObject { ["@odata.id"] = VolumesPath },
        })
        .Set(VolumesPath, Members());

    private static JsonObject Members(params string[] paths) => new()
    {
        ["Members@odata.count"] = paths.Length,
        ["Members"] = new JsonArray(paths
            .Select(path => (JsonNode)new JsonObject { ["@odata.id"] = path })
            .ToArray()),
    };

    private static string Fixture(string name) =>
        File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "Fixtures", name));

    private static JsonNode FixtureNode(string name) => JsonNode.Parse(Fixture(name))!;

    /// <summary>
    /// 内存假客户端：按路径返回预置 JSON，未登记的路径按 <see cref="IRedfishClient"/> 的 404 语义返回 null；
    /// 只有显式登记异常时才抛。记录请求路径，用来断言"只发该发的 GET"。
    /// </summary>
    private sealed class FakeClient : IRedfishClient
    {
        private readonly Dictionary<string, JsonNode?> _bodies = new(StringComparer.OrdinalIgnoreCase);
        private readonly Dictionary<string, Exception> _failures = new(StringComparer.OrdinalIgnoreCase);

        public List<string> Requests { get; } = new();

        public FakeClient Set(string path, string json) => Set(path, JsonNode.Parse(json));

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
            ct.ThrowIfCancellationRequested();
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

    /// <summary>可挂起的假客户端：用来制造"两个调用同时在路上"，验证并发读被合并成一次 GET。</summary>
    private sealed class GatedClient : IRedfishClient
    {
        private readonly TaskCompletionSource<JsonNode?> _response =
            new(TaskCreationOptions.RunContinuationsAsynchronously);

        private int _requests;

        public int Requests => Volatile.Read(ref _requests);

        public Task<JsonNode?> GetAsync(string path, CancellationToken ct)
        {
            Interlocked.Increment(ref _requests);
            return _response.Task;
        }

        public void Release(JsonNode? body) => _response.TrySetResult(body);

        public void Dispose()
        {
        }
    }
}
