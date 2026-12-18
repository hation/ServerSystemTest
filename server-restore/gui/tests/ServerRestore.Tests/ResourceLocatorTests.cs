using System.Text.Json.Nodes;
using ServerRestore.Core.Brands;
using ServerRestore.Core.Discovery;
using ServerRestore.Core.Transport;

namespace ServerRestore.Tests;

public class ResourceLocatorTests
{
    private static readonly BrandProfile H3c = new(
        "H3C",
        "H3C",
        Array.Empty<string>(),
        Array.Empty<string>(),
        Array.Empty<string>(),
        new[] { "Storages", "Storage" },
        Array.Empty<string>());

    [Fact]
    public async Task Discovers_plural_storages_and_skips_the_singular_form()
    {
        var client = Device("1", BiosLink("1"))
            .Set("/redfish/v1/Systems/1/Storages", """{"Members":[]}""");

        var result = await ResourceLocator.LocateAsync(client, H3c, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Equal("/redfish/v1/Systems/1", result.Value.SystemPath);
        Assert.Equal("/redfish/v1/Managers/1", result.Value.ManagerPath);
        Assert.Equal("/redfish/v1/Systems/1/Storages", result.Value.StoragePath);
        Assert.Equal("/redfish/v1/Systems/1/Bios", result.Value.BiosPath);
        // 复数形态命中后不再探测单数（brand 里 Storages 排在 Storage 之前）
        Assert.DoesNotContain("/redfish/v1/Systems/1/Storage", client.Requests);
    }

    [Fact]
    public async Task Falls_back_to_singular_storage_when_plural_is_absent()
    {
        // 未登记 /Storages → 假客户端按 404 语义返回 null → 继续试 /Storage
        var client = Device("1", BiosLink("1"))
            .Set("/redfish/v1/Systems/1/Storage", """{"Members":[]}""");

        var result = await ResourceLocator.LocateAsync(client, H3c, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Equal("/redfish/v1/Systems/1/Storage", result.Value.StoragePath);
        Assert.Equal(
            new[] { "/redfish/v1/Systems/1/Storages", "/redfish/v1/Systems/1/Storage" },
            client.Requests.Where(p => p.Contains("/Storage", StringComparison.Ordinal)));
    }

    [Fact]
    public async Task Skips_a_storage_form_whose_probe_throws()
    {
        // Storage 是可选资源：单数形态 500 不能拖垮整体定位，复数形态仍应被采纳
        var brand = H3c with { StorageLinks = new[] { "Storage", "Storages" } };
        var client = Device("1", BiosLink("1"))
            .Throw("/redfish/v1/Systems/1/Storage", new RedfishException("Redfish GET /redfish/v1/Systems/1/Storage 返回 500", 500))
            .Set("/redfish/v1/Systems/1/Storages", """{"Members":[]}""");

        var result = await ResourceLocator.LocateAsync(client, brand, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Equal("/redfish/v1/Systems/1/Storages", result.Value.StoragePath);
    }

    [Fact]
    public async Task Skips_blank_storage_links_instead_of_treating_the_system_as_storage()
    {
        var brand = H3c with { StorageLinks = new[] { " ", "Storages" } };
        var client = Device("1", BiosLink("1")).Set("/redfish/v1/Systems/1/Storages", """{"Members":[]}""");

        var result = await ResourceLocator.LocateAsync(client, brand, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        // 空链接若被拼成 "SystemPath/" 会读到 System 资源本身，误判成 Storage 集合
        Assert.Equal("/redfish/v1/Systems/1/Storages", result.Value.StoragePath);
        Assert.Equal(
            new[]
            {
                "/redfish/v1/Systems",
                "/redfish/v1/Managers",
                "/redfish/v1/Systems/1",
                "/redfish/v1/Systems/1/Storages"
            },
            client.Requests);
    }

    [Theory]
    [InlineData("1")]
    [InlineData("System.Embedded.1")]
    public async Task Uses_the_system_id_from_the_collection_instead_of_a_hardcoded_one(string id)
    {
        var systemPath = "/redfish/v1/Systems/" + id;
        var client = Device(id, BiosLink(id)).Set(systemPath + "/Storages", """{"Members":[]}""");

        var result = await ResourceLocator.LocateAsync(client, H3c, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Equal(systemPath, result.Value.SystemPath);
        Assert.Equal(systemPath + "/Storages", result.Value.StoragePath);
        Assert.Equal(systemPath + "/Bios", result.Value.BiosPath);
    }

    [Fact]
    public async Task Missing_bios_link_is_not_a_failure()
    {
        // System 资源里没有 Bios 链接：BiosPath 为 null，但定位整体成功
        var client = Device("1", """{"PowerState":"On"}""");

        var result = await ResourceLocator.LocateAsync(client, H3c, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Null(result.Value.BiosPath);
        // 两种 Storage 形态都不存在时 StoragePath 也是 null，同样不算失败
        Assert.Null(result.Value.StoragePath);
    }

    [Fact]
    public async Task Empty_systems_collection_fails_and_stops_before_managers()
    {
        var client = new FakeClient().Set("/redfish/v1/Systems", """{"Members":[]}""");

        var result = await ResourceLocator.LocateAsync(client, H3c, CancellationToken.None);

        Assert.False(result.IsOk);
        var error = result.Error ?? string.Empty;
        Assert.Contains("Systems", error);
        Assert.Contains("缺少", error);
        Assert.Contains("已发现：无", error);
        // Systems 都拿不到时不再空跑 Managers
        Assert.DoesNotContain("/redfish/v1/Managers", client.Requests);
    }

    [Fact]
    public async Task Empty_managers_collection_fails_and_keeps_what_was_found()
    {
        var client = Device("1", BiosLink("1"))
            .Set("/redfish/v1/Managers", """{"Members":[]}""");

        var result = await ResourceLocator.LocateAsync(client, H3c, CancellationToken.None);

        Assert.False(result.IsOk);
        var error = result.Error ?? string.Empty;
        Assert.Contains("Managers", error);
        // 已发现的 Systems 路径保留在消息里，便于排障
        Assert.Contains("Systems=/redfish/v1/Systems/1", error);
    }

    [Fact]
    public async Task Unreadable_system_resource_fails()
    {
        // 集合里列了 Systems/1，但 GET 它返回 404：关键资源拿不到
        var client = new FakeClient()
            .Set("/redfish/v1/Systems", """{"Members":[{"@odata.id":"/redfish/v1/Systems/1"}]}""")
            .Set("/redfish/v1/Managers", """{"Members":[{"@odata.id":"/redfish/v1/Managers/1"}]}""");

        var result = await ResourceLocator.LocateAsync(client, H3c, CancellationToken.None);

        Assert.False(result.IsOk);
        var error = result.Error ?? string.Empty;
        Assert.Contains("/redfish/v1/Systems/1", error);
        Assert.Contains("Systems=/redfish/v1/Systems/1", error);
        Assert.Contains("Managers=/redfish/v1/Managers/1", error);
    }

    [Fact]
    public async Task Transport_failure_becomes_a_fail_result_instead_of_an_exception()
    {
        var client = new FakeClient().Throw(
            "/redfish/v1/Systems",
            new RedfishException("Redfish GET /redfish/v1/Systems 超时（5s，共尝试 3 次）", null));

        var result = await ResourceLocator.LocateAsync(client, H3c, CancellationToken.None);

        Assert.False(result.IsOk);
        var error = result.Error ?? string.Empty;
        Assert.Contains("超时", error);
        Assert.Contains("已发现", error);
    }

    /// <summary>Systems 只有一个成员 <paramref name="systemId"/>、Managers 只有 <c>Managers/1</c> 的设备。</summary>
    private static FakeClient Device(string systemId, string systemBody)
    {
        var systemPath = "/redfish/v1/Systems/" + systemId;
        return new FakeClient()
            .Set("/redfish/v1/Systems", $$$"""{"Members":[{"@odata.id":"{{{systemPath}}}"}]}""")
            .Set("/redfish/v1/Managers", """{"Members":[{"@odata.id":"/redfish/v1/Managers/1"}]}""")
            .Set(systemPath, systemBody);
    }

    private static string BiosLink(string systemId) =>
        $$$"""{"Bios":{"@odata.id":"/redfish/v1/Systems/{{{systemId}}}/Bios"}}""";

    /// <summary>
    /// 内存假客户端：按路径返回预置 JSON，未登记的路径按 <see cref="IRedfishClient"/> 的 404 语义返回 null；
    /// 只有显式登记异常时才抛。记录请求路径，用来断言"该 GET 的 GET 了、不该 GET 的没 GET"。
    /// </summary>
    private sealed class FakeClient : IRedfishClient
    {
        private readonly Dictionary<string, JsonNode?> _bodies = new(StringComparer.OrdinalIgnoreCase);
        private readonly Dictionary<string, Exception> _failures = new(StringComparer.OrdinalIgnoreCase);

        public List<string> Requests { get; } = new();

        public FakeClient Set(string path, string json)
        {
            _bodies[path] = JsonNode.Parse(json);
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
