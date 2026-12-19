using System.Text.Json.Nodes;
using ServerRestore.Core.Brands;
using ServerRestore.Core.Discovery;
using ServerRestore.Core.Transport;

namespace ServerRestore.Tests;

/// <summary>
/// 建连 + 身份 + 品牌 + 资源定位的唯一入口：CLI 的 capture/verify 与能力探测必须走同一套顺序
/// （连通性 → 身份 → 品牌 → 定位），否则同一台机器在不同子命令上会给出不同的失败原因。
/// </summary>
public class RedfishSessionTests
{
    private const string ServiceRoot = "/redfish/v1";
    private const string SystemsCollection = "/redfish/v1/Systems";
    private const string SystemPath = "/redfish/v1/Systems/1";
    private const string ManagersCollection = "/redfish/v1/Managers";
    private const string ManagerPath = "/redfish/v1/Managers/1";

    [Fact]
    public async Task Open_reads_service_root_identity_and_resources()
    {
        var client = Healthy();

        var opened = await RedfishSession.OpenAsync(client, Brands(), CancellationToken.None);

        Assert.True(opened.IsOk);
        var session = opened.Value;
        Assert.Equal("H3C", session.Brand);
        Assert.Equal("New H3C Technologies Co., Ltd.", session.Manufacturer);
        Assert.Equal("UniServer R4970 G7", session.Model);
        Assert.Equal("210235A1XXXX", session.Serial);
        Assert.Equal(SystemPath, session.Resources.SystemPath);
        Assert.Equal(ManagerPath, session.Resources.ManagerPath);
        Assert.Equal(SystemPath + "/Bios", session.Resources.BiosPath);

        // 连通性探测必须排在身份读取之前：capture 不能跳过 probe 会做的 GET /redfish/v1
        Assert.Equal(ServiceRoot, client.Requests[0]);
    }

    [Fact]
    public async Task Identify_reports_unknown_brand_with_manufacturer_and_model()
    {
        var system = Fixture("system.json").AsObject();
        system["Manufacturer"] = "Acme";
        system["Model"] = "Mystery Rack 9000";
        var client = new StubClient(new Dictionary<string, JsonNode?>
        {
            [ServiceRoot] = new JsonObject { ["RedfishVersion"] = "1.11.0" },
            [SystemsCollection] = Members(SystemPath),
            [SystemPath] = system,
        });

        var identified = await RedfishSession.IdentifyAsync(client, Brands(), CancellationToken.None);

        Assert.False(identified.IsOk);
        Assert.Contains("未知品牌", identified.Error, StringComparison.Ordinal);
        Assert.Contains("Acme", identified.Error, StringComparison.Ordinal);
        Assert.Contains("Mystery Rack 9000", identified.Error, StringComparison.Ordinal);

        // 品牌没识别出来就不再往下走（不该读 Managers）
        Assert.DoesNotContain(client.Requests, path => path.Contains("/Managers", StringComparison.Ordinal));
    }

    [Fact]
    public async Task Try_identify_keeps_identity_when_brand_is_unknown()
    {
        var system = Fixture("system.json").AsObject();
        system["Manufacturer"] = "Acme";
        system["Model"] = "Mystery Rack 9000";
        var client = new StubClient(new Dictionary<string, JsonNode?>
        {
            [ServiceRoot] = new JsonObject { ["RedfishVersion"] = "1.11.0" },
            [SystemsCollection] = Members(SystemPath),
            [SystemPath] = system,
        });

        var outcome = await RedfishSession.TryIdentifyAsync(client, Brands(), CancellationToken.None);

        // 品牌不识只代表"没适配"，已读到的机型/序列号必须留给报告与 GUI
        Assert.False(outcome.Succeeded);
        Assert.Null(outcome.Machine);
        Assert.Contains("未知品牌", outcome.Reason, StringComparison.Ordinal);
        Assert.Equal("Acme", outcome.Manufacturer);
        Assert.Equal("Mystery Rack 9000", outcome.Model);
        Assert.Equal("210235A1XXXX", outcome.Serial);
    }

    [Fact]
    public async Task Try_identify_has_no_identity_when_system_is_unreadable()
    {
        var outcome = await RedfishSession.TryIdentifyAsync(
            new OfflineClient(), Brands(), CancellationToken.None);

        Assert.False(outcome.Succeeded);
        Assert.Null(outcome.Machine);
        Assert.Null(outcome.Model);
        Assert.Null(outcome.Serial);
        Assert.Contains("身份读取失败", outcome.Reason, StringComparison.Ordinal);
    }

    [Fact]
    public async Task Identify_folds_transport_failure_into_reason()
    {
        var identified = await RedfishSession.IdentifyAsync(
            new OfflineClient(), Brands(), CancellationToken.None);

        Assert.False(identified.IsOk);
        Assert.Contains("身份读取失败", identified.Error, StringComparison.Ordinal);
        Assert.Contains("连接失败", identified.Error, StringComparison.Ordinal);
    }

    [Fact]
    public async Task Open_reports_location_failure_without_throwing()
    {
        var client = Healthy();
        client.Remove(ManagersCollection);

        var opened = await RedfishSession.OpenAsync(client, Brands(), CancellationToken.None);

        Assert.False(opened.IsOk);
        Assert.Contains("资源定位失败", opened.Error, StringComparison.Ordinal);
    }

    [Fact]
    public void Base_uri_defaults_to_https_and_keeps_explicit_scheme()
    {
        Assert.Equal(new Uri("https://192.0.2.10/"), RedfishSession.BaseUri(" 192.0.2.10 "));
        Assert.Equal(new Uri("http://10.0.0.1:8080/"), RedfishSession.BaseUri("http://10.0.0.1:8080"));
        Assert.Equal(new Uri("https://bmc.example.com/"), RedfishSession.BaseUri("https://bmc.example.com"));
    }

    private static IReadOnlyList<BrandProfile> Brands() => BrandCatalog.LoadFrom(TestPaths.BrandsDir);

    private static StubClient Healthy() => new(new Dictionary<string, JsonNode?>
    {
        [ServiceRoot] = new JsonObject { ["RedfishVersion"] = "1.11.0" },
        [SystemsCollection] = Members(SystemPath),
        [SystemPath] = Fixture("system.json"),
        [ManagersCollection] = Members(ManagerPath),
        [ManagerPath] = Fixture("manager.json"),
    });

    private static JsonObject Members(params string[] paths) => new()
    {
        ["Members@odata.count"] = paths.Length,
        ["Members"] = new JsonArray(paths
            .Select(path => (JsonNode)new JsonObject { ["@odata.id"] = path })
            .ToArray()),
    };

    private static JsonNode Fixture(string name) =>
        JsonNode.Parse(File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "Fixtures", name)))!;

    /// <summary>按路径返回预置响应的只读通道桩；未登记的路径返回 null（等同 404）。</summary>
    private sealed class StubClient : IRedfishClient
    {
        private readonly Dictionary<string, JsonNode?> _routes;

        public StubClient(Dictionary<string, JsonNode?> routes) => _routes = routes;

        public List<string> Requests { get; } = new();

        public void Remove(string path) => _routes.Remove(path);

        public Task<JsonNode?> GetAsync(string path, CancellationToken ct)
        {
            Requests.Add(path);
            return Task.FromResult(_routes.GetValueOrDefault(path));
        }

        public void Dispose()
        {
        }
    }

    /// <summary>传输层直接失败（无路由/拒绝连接），用来验证失败被折成原因而不是抛出。</summary>
    private sealed class OfflineClient : IRedfishClient
    {
        public Task<JsonNode?> GetAsync(string path, CancellationToken ct) =>
            throw new RedfishException($"Redfish GET {path} 连接失败：No route to host", null);

        public void Dispose()
        {
        }
    }
}
