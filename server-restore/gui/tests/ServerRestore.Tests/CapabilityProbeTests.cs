using System.Net;
using System.Text;
using System.Text.Json.Nodes;
using ServerRestore.Core.Brands;
using ServerRestore.Core.Probe;
using ServerRestore.Core.Transport;

namespace ServerRestore.Tests;

/// <summary>
/// 能力探测：给一个 BMC 地址与凭据，产出一份"这台机器能做什么"的报告。
/// <para>
/// 三条硬约定在这里锁死：M1 只读（整份报告只发 GET、不碰任何 Actions 路径）；
/// 写能力一律 <see cref="CapabilityState.Unavailable"/> 且注明"仅 M2 实现"；
/// 探测失败（未知品牌 / 资源定位失败）只降级报告，不抛异常。
/// </para>
/// </summary>
public class CapabilityProbeTests
{
    private const string Host = "192.0.2.10";
    private const string ServiceRoot = "/redfish/v1";
    private const string SystemsCollection = "/redfish/v1/Systems";
    private const string SystemPath = "/redfish/v1/Systems/1";
    private const string BiosPath = "/redfish/v1/Systems/1/Bios";
    private const string NicCollectionPath = "/redfish/v1/Systems/1/EthernetInterfaces";
    private const string StoragePath = "/redfish/v1/Systems/1/Storage";
    private const string ControllerPath = "/redfish/v1/Systems/1/Storage/1";
    private const string VolumesPath = "/redfish/v1/Systems/1/Storage/1/Volumes";
    private const string ManagersCollection = "/redfish/v1/Managers";
    private const string ManagerPath = "/redfish/v1/Managers/1";
    private const string AccountsPath = "/redfish/v1/AccountService/Accounts";
    private const string AccountAdminPath = "/redfish/v1/AccountService/Accounts/1";
    private const string ManagerNicCollectionPath = "/redfish/v1/Managers/1/EthernetInterfaces";
    private const string ManagerNicPath = "/redfish/v1/Managers/1/EthernetInterfaces/1";
    private const string NetworkProtocolPath = "/redfish/v1/Managers/1/NetworkProtocol";

    private static readonly string[] CapabilityNames =
    {
        "inventory.read",
        "bios.read",
        "bios.set_default",
        "raid.read",
        "raid.delete_vd",
        "raid.clear_config",
        "bmc.read",
        "bmc.set_default",
        "boot.read",
        "os.disk.read",
        "os.disk.wipe",
    };

    private static readonly string[] ReadCapabilityNames =
    {
        "inventory.read",
        "bios.read",
        "raid.read",
        "bmc.read",
        "boot.read",
    };

    private static readonly string[] WriteCapabilityNames =
    {
        "bios.set_default",
        "raid.delete_vd",
        "raid.clear_config",
        "bmc.set_default",
        "os.disk.wipe",
    };

    [Fact]
    public async Task Reports_read_capabilities_and_never_write()
    {
        var handler = Healthy();

        var report = await Probe(handler).RunAsync(Host, "admin", "Pa55w0rd", skipTls: true, CancellationToken.None);

        // 报告能落到"是哪台机器"：Host/品牌/机型/序列号 + 定位到的资源路径
        Assert.Equal(Host, report.Host);
        Assert.Equal("H3C", report.Brand);
        Assert.Equal("UniServer R4970 G7", report.Model);
        Assert.Equal("210235A1XXXX", report.Serial);
        Assert.NotNull(report.Resources);
        Assert.Equal(SystemPath, report.Resources!.SystemPath);
        Assert.Equal(ManagerPath, report.Resources.ManagerPath);
        Assert.Equal(BiosPath, report.Resources.BiosPath);
        Assert.Equal(StoragePath, report.Resources.StoragePath);
        Assert.True(report.Succeeded);

        // 能力名与顺序稳定（GUI/计划器按名字查）
        Assert.Equal(CapabilityNames, report.Capabilities.Select(capability => capability.Name));

        foreach (var name in ReadCapabilityNames)
        {
            var capability = Single(report, name);
            Assert.Equal(CapabilityState.Native, capability.State);
            Assert.Equal("redfish", capability.Via);
            Assert.Null(capability.Reason);
        }

        // M1 只读：写能力一律不可用，理由统一"仅 M2 实现"
        foreach (var name in WriteCapabilityNames)
        {
            var capability = Single(report, name);
            Assert.Equal(CapabilityState.Unavailable, capability.State);
            Assert.Null(capability.Via);
            Assert.Equal("仅 M2 实现", capability.Reason);
        }

        // OS 盘读要带内通道，M1 不做
        var osRead = Single(report, "os.disk.read");
        Assert.Equal(CapabilityState.Unavailable, osRead.State);
        Assert.Contains("仅 M2 实现", osRead.Reason);

        // 只读约束的验证：整个过程只出现 GET，且没有任何指向 Actions 的请求（Redfish Actions 即 POST）
        Assert.NotEmpty(handler.Requests);
        Assert.All(handler.Requests, request => Assert.Equal(HttpMethod.Get, request.Method));
        Assert.DoesNotContain(handler.Requests, request =>
            request.Url.Contains("/Actions", StringComparison.OrdinalIgnoreCase));
    }

    [Fact]
    public async Task Unknown_brand_still_reports_host_and_reason()
    {
        var system = Fixture("system.json").AsObject();
        system["Manufacturer"] = "Acme";
        system["Model"] = "Mystery Rack 9000";
        var handler = new RouteHandler()
            .Json(ServiceRoot, new JsonObject { ["RedfishVersion"] = "1.11.0" })
            .Json(SystemsCollection, Members(SystemPath))
            .Json(SystemPath, system);

        var report = await Probe(handler).RunAsync(Host, "admin", "Pa55w0rd", skipTls: true, CancellationToken.None);

        Assert.Equal(Host, report.Host);
        Assert.Equal("UNKNOWN", report.Brand);
        Assert.Null(report.Resources);

        // 品牌不识不能连"是哪台机器"一起丢：机型/序列号仍然要上报（GUI 靠它显示机器）
        Assert.Equal("Mystery Rack 9000", report.Model);
        Assert.Equal("210235A1XXXX", report.Serial);
        Assert.False(report.Succeeded);

        // 全部能力不可用，且每条都带原因（不能只有空壳状态）
        Assert.Equal(CapabilityNames, report.Capabilities.Select(capability => capability.Name));
        Assert.All(report.Capabilities, capability => Assert.Equal(CapabilityState.Unavailable, capability.State));
        Assert.All(report.Capabilities, capability => Assert.False(string.IsNullOrWhiteSpace(capability.Reason)));

        var inventory = Single(report, "inventory.read");
        Assert.Contains("未知品牌", inventory.Reason);
        Assert.Contains("Acme", inventory.Reason);
        Assert.Contains("Mystery Rack 9000", inventory.Reason);

        // 品牌没识别出来就不该继续往下探测（Managers 都没读过）
        Assert.DoesNotContain(handler.Requests, request =>
            request.Url.Contains("/Managers", StringComparison.OrdinalIgnoreCase));
    }

    [Fact]
    public async Task Location_failure_returns_report_without_resources()
    {
        // 品牌识别成功但 Managers 缺失：资源定位失败不该抛异常，报告照常返回
        var handler = Healthy().Missing(ManagersCollection);

        var report = await Probe(handler).RunAsync(Host, "admin", "Pa55w0rd", skipTls: true, CancellationToken.None);

        Assert.Equal("H3C", report.Brand);
        Assert.Equal("UniServer R4970 G7", report.Model);
        Assert.Equal("210235A1XXXX", report.Serial);
        Assert.Null(report.Resources);
        Assert.False(report.Succeeded);
        Assert.Equal(CapabilityNames, report.Capabilities.Select(capability => capability.Name));

        var inventory = Single(report, "inventory.read");
        Assert.Equal(CapabilityState.Unavailable, inventory.State);
        Assert.Contains("资源定位失败", inventory.Reason);

        // 定位失败只影响读能力；写能力的口径不因定位失败而变
        Assert.Equal("仅 M2 实现", Single(report, "bios.set_default").Reason);
    }

    [Fact]
    public async Task Bios_set_default_stays_unavailable_on_h3c()
    {
        // H3C 实测有 biosSetDefault 通道，但 M1 只读，仍必须是"仅 M2 实现"
        var report = await Probe(Healthy()).RunAsync(Host, "admin", "Pa55w0rd", skipTls: true, CancellationToken.None);

        var capability = Single(report, "bios.set_default");
        Assert.Equal(CapabilityState.Unavailable, capability.State);
        Assert.Null(capability.Via);
        Assert.Equal("仅 M2 实现", capability.Reason);
    }

    [Fact]
    public async Task Unreachable_bmc_still_returns_report()
    {
        // 现场最高频的失败：BMC 不可达（或 401）。探测必须降级成报告，不能把异常抛给界面
        var handler = new OfflineHandler();

        var report = await Probe(handler).RunAsync(Host, "admin", "Pa55w0rd", skipTls: true, CancellationToken.None);

        Assert.Equal(Host, report.Host);
        Assert.Equal("UNKNOWN", report.Brand);
        Assert.Null(report.Model);
        Assert.Null(report.Serial);
        Assert.Null(report.Resources);
        Assert.False(report.Succeeded);
        Assert.Equal(CapabilityNames, report.Capabilities.Select(capability => capability.Name));
        Assert.All(report.Capabilities, capability => Assert.Equal(CapabilityState.Unavailable, capability.State));
        Assert.All(report.Capabilities, capability => Assert.False(string.IsNullOrWhiteSpace(capability.Reason)));

        // 原因要能看出是通道问题，而不是"这台机器什么都不支持"
        Assert.Contains("连接失败", Single(report, "inventory.read").Reason);
        Assert.Equal("仅 M2 实现", Single(report, "bios.set_default").Reason);
    }

    [Fact]
    public void Missing_probe_status_falls_back_to_unavailable()
    {
        // 能力清单与试读结果靠人工同步：漏一处也不能抛 KeyNotFoundException，只降级成"未探测该域"
        var capability = CapabilityProbe.Capability(
            "bios.read",
            new Dictionary<string, (bool Ok, string? Reason)>(StringComparer.Ordinal));

        Assert.Equal(CapabilityState.Unavailable, capability.State);
        Assert.Null(capability.Via);
        Assert.Equal("未探测该域", capability.Reason);
    }

    private static CapabilityResult Single(ProbeReport report, string name) =>
        Assert.Single(report.Capabilities, capability => capability.Name == name);

    private static CapabilityProbe Probe(HttpMessageHandler handler) => new(
        (baseUri, user, password, skipTlsVerify) =>
            new RedfishClient(handler, baseUri, user, password, TimeSpan.FromSeconds(5), retries: 0),
        BrandCatalog.LoadFrom(TestPaths.BrandsDir));

    /// <summary>一台字段齐全、六域都可读的 H3C 机器（响应样例与采集器用例共用 Fixtures）。</summary>
    private static RouteHandler Healthy() => new RouteHandler()
        .Json(ServiceRoot, new JsonObject { ["RedfishVersion"] = "1.11.0" })
        .Json(SystemsCollection, Members(SystemPath))
        .Json(SystemPath, Fixture("system.json"))
        .Json(BiosPath, Fixture("bios.json"))
        .Json(NicCollectionPath, Fixture("ethernet-interfaces.json"))
        .Json(NicCollectionPath + "/1", Fixture("network-interface-1.json"))
        .Json(NicCollectionPath + "/2", Fixture("network-interface-2.json"))
        // H3C 品牌先试复数 Storages 形态，404 后再试单数 Storage
        .Missing("/redfish/v1/Systems/1/Storages")
        .Json(StoragePath, Members(ControllerPath))
        .Json(ControllerPath, new JsonObject
        {
            ["Model"] = "H3C RAID PM8204",
            ["Volumes"] = new JsonObject { ["@odata.id"] = VolumesPath },
        })
        .Json(VolumesPath, Members())
        .Json(ManagersCollection, Members(ManagerPath))
        .Json(ManagerPath, Fixture("manager.json"))
        .Json(AccountsPath, Members(AccountAdminPath))
        .Json(AccountAdminPath, new JsonObject
        {
            ["UserName"] = "admin",
            ["RoleId"] = "Administrator",
            ["Enabled"] = true,
        })
        .Json(ManagerNicCollectionPath, Members(ManagerNicPath))
        .Json(ManagerNicPath, new JsonObject
        {
            ["IPv4Addresses"] = new JsonArray(new JsonObject { ["Address"] = "192.168.1.10" }),
            ["DHCPv4"] = new JsonObject { ["Enabled"] = false },
        })
        .Json(NetworkProtocolPath, new JsonObject
        {
            ["SSH"] = new JsonObject { ["ProtocolEnabled"] = true },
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

    /// <summary>
    /// 按路径返回预置响应的 HTTP 桩：未登记的路径一律 404（等同设备没这块），并记录每个请求的方法与 URL，
    /// 用来断言"整个过程只出现 GET"。
    /// </summary>
    private sealed class RouteHandler : HttpMessageHandler
    {
        private readonly Dictionary<string, (HttpStatusCode Status, JsonNode? Body)> _routes =
            new(StringComparer.OrdinalIgnoreCase);

        public List<(HttpMethod Method, string Url)> Requests { get; } = new();

        public RouteHandler Json(string path, JsonNode body) => Set(path, HttpStatusCode.OK, body);

        public RouteHandler Missing(string path) => Set(path, HttpStatusCode.NotFound, null);

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
        {
            Requests.Add((request.Method, request.RequestUri?.AbsoluteUri ?? string.Empty));

            var route = _routes.GetValueOrDefault(request.RequestUri?.AbsolutePath ?? string.Empty);
            var response = new HttpResponseMessage(route.Status == 0 ? HttpStatusCode.NotFound : route.Status);
            if (route.Body is not null)
            {
                response.Content = new StringContent(route.Body.ToJsonString(), Encoding.UTF8, "application/json");
            }

            return Task.FromResult(response);
        }

        private RouteHandler Set(string path, HttpStatusCode status, JsonNode? body)
        {
            _routes[path] = (status, body);
            return this;
        }
    }

    /// <summary>不可达的 BMC：所有请求都在传输层失败（无路由/拒绝连接），用来验证"探测失败只降级不抛"。</summary>
    private sealed class OfflineHandler : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct) =>
            throw new HttpRequestException("No route to host");
    }
}
