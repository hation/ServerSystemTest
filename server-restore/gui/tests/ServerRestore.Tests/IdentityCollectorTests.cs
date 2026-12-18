using System.Text.Json.Nodes;
using ServerRestore.Core.Collect;
using ServerRestore.Core.Discovery;
using ServerRestore.Core.Transport;

namespace ServerRestore.Tests;

/// <summary>
/// 身份与固件域采集：两个域都以"采不到就 Missing"为底线——绝不能返回 Ok + 空串冒充成功，
/// 也不能让一个域的通道异常打断别的域。
/// </summary>
public class IdentityCollectorTests
{
    private const string SystemPath = "/redfish/v1/Systems/1";
    private const string ManagerPath = "/redfish/v1/Managers/1";
    private const string BiosPath = "/redfish/v1/Systems/1/Bios";
    private const string NicCollectionPath = "/redfish/v1/Systems/1/EthernetInterfaces";

    private static readonly RedfishResources Resources = new(SystemPath, ManagerPath, null, BiosPath);

    [Fact]
    public async Task Reads_vendor_model_serial()
    {
        var client = new FakeClient()
            .Set(SystemPath, Fixture("system.json"))
            .Set(NicCollectionPath, Fixture("ethernet-interfaces.json"))
            .Set(NicCollectionPath + "/1", Fixture("network-interface-1.json"))
            .Set(NicCollectionPath + "/2", Fixture("network-interface-2.json"));

        var result = await new IdentityCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Equal("New H3C Technologies Co., Ltd.", result.Value.Vendor);
        Assert.Equal("UniServer R4970 G7", result.Value.Model);
        Assert.Equal("210235A1XXXX", result.Value.SerialNumber);
        // CPU/内存/网卡同属 R1 判据，一并锁定，避免只采三段身份就收工
        var cpu = Assert.Single(result.Value.Cpus);
        Assert.Equal("Intel(R) Xeon(R) Gold 6330 CPU @ 2.00GHz", cpu.Model);
        Assert.Equal(2, cpu.Count);
        Assert.Equal(512, result.Value.MemoryTotalGb);
        Assert.Equal(2, result.Value.Nics.Count);
        Assert.Equal("NIC.1", result.Value.Nics[0].Name);
        Assert.Equal("00:11:22:33:44:55", result.Value.Nics[0].Mac);
        Assert.Equal("00:11:22:33:44:66", result.Value.Nics[1].Mac);
    }

    [Fact]
    public async Task Missing_serial_becomes_missing_result_not_empty_string()
    {
        var system = FixtureNode("system.json");
        system["SerialNumber"] = "";
        var client = new FakeClient().Set(SystemPath, system);

        var result = await new IdentityCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsMissing);
        Assert.False(result.IsOk);
        var error = result.Error ?? string.Empty;
        Assert.Contains("identity.serial_number", error);
        Assert.Contains("为空", error);
    }

    [Theory]
    [InlineData("Manufacturer", "identity.vendor")]
    [InlineData("Model", "identity.model")]
    public async Task Blank_or_whitespace_identity_field_is_missing(string field, string expected)
    {
        var system = FixtureNode("system.json");
        system[field] = "   ";
        var client = new FakeClient().Set(SystemPath, system);

        var result = await new IdentityCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsMissing);
        var error = result.Error ?? string.Empty;
        Assert.Contains(expected, error);
    }

    [Fact]
    public async Task Unreadable_system_resource_is_missing()
    {
        // System 404：整域缺失，而不是 Ok + 三个空串
        var client = new FakeClient();

        var result = await new IdentityCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsMissing);
        var error = result.Error ?? string.Empty;
        Assert.Contains("identity.vendor", error);
        Assert.Contains("404", error);
    }

    [Fact]
    public async Task Transport_failure_becomes_missing_instead_of_an_exception()
    {
        // 一个域 5xx 不能抛出去打断其它域的采集
        var client = new FakeClient().Throw(
            SystemPath,
            new RedfishException("Redfish GET /redfish/v1/Systems/1 返回 HTTP 500", 500));

        var result = await new IdentityCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsMissing);
        var error = result.Error ?? string.Empty;
        Assert.Contains("identity.vendor", error);
        Assert.Contains("HTTP 500", error);
    }

    [Fact]
    public async Task Cpu_memory_and_nics_absent_yields_empty_lists_not_nulls()
    {
        var system = FixtureNode("system.json");
        system.AsObject().Remove("ProcessorSummary");
        system.AsObject().Remove("MemorySummary");
        system.AsObject().Remove("EthernetInterfaces");
        var client = new FakeClient().Set(SystemPath, system);

        var result = await new IdentityCollector().CollectAsync(client, Resources, CancellationToken.None);

        // 采不到 CPU/内存/网卡不影响身份域成立：给空列表/0，而不是 null 或缺失
        Assert.True(result.IsOk, result.Error);
        Assert.Empty(result.Value.Cpus);
        Assert.Empty(result.Value.Nics);
        Assert.Equal(0, result.Value.MemoryTotalGb);
    }

    [Fact]
    public async Task Unreadable_nic_keeps_its_slot_in_the_nic_list()
    {
        // 集合列了两块网卡，第二块读失败：数量事实必须留住，否则 R1 按数量/下标比对会假一致或错位
        var client = new FakeClient()
            .Set(SystemPath, Fixture("system.json"))
            .Set(NicCollectionPath, Fixture("ethernet-interfaces.json"))
            .Set(NicCollectionPath + "/1", Fixture("network-interface-1.json"))
            .Throw(NicCollectionPath + "/2", new RedfishException("Redfish GET " + NicCollectionPath + "/2 返回 HTTP 500", 500));

        var result = await new IdentityCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Equal(2, result.Value.Nics.Count);
        Assert.Equal("NIC.1", result.Value.Nics[0].Name);
        // 读不到的那块以资源路径占位，MAC 留空串
        Assert.Equal(NicCollectionPath + "/2", result.Value.Nics[1].Name);
        Assert.Equal(string.Empty, result.Value.Nics[1].Mac);
    }

    [Fact]
    public async Task Firmware_reads_bios_and_bmc_versions()
    {
        var client = new FakeClient()
            .Set(SystemPath, Fixture("system.json"))
            .Set(ManagerPath, Fixture("manager.json"));

        var result = await new FirmwareCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Equal("5.30", result.Value.Bios);
        Assert.Equal("2.45", result.Value.Bmc);
        // M1 不采 RAID 卡型号，按模型约定留空串
        Assert.Equal(string.Empty, result.Value.RaidController);
        // System 里有 BiosVersion 就不该再多打一次 Bios 资源
        Assert.DoesNotContain(BiosPath, client.Requests);
    }

    [Fact]
    public async Task Firmware_falls_back_to_the_bios_resource_version()
    {
        var system = FixtureNode("system.json");
        system.AsObject().Remove("BiosVersion");
        var client = new FakeClient()
            .Set(SystemPath, system)
            .Set(BiosPath, Fixture("bios.json"))
            .Set(ManagerPath, Fixture("manager.json"));

        var result = await new FirmwareCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Equal("6.00", result.Value.Bios);
    }

    [Fact]
    public async Task Firmware_missing_manager_reads_as_missing_bmc()
    {
        var client = new FakeClient().Set(SystemPath, Fixture("system.json"));

        var result = await new FirmwareCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsMissing);
        var error = result.Error ?? string.Empty;
        Assert.Contains("firmware.bmc", error);
        Assert.Contains("404", error);
    }

    [Fact]
    public async Task Firmware_without_any_bios_version_is_missing()
    {
        var system = FixtureNode("system.json");
        system.AsObject().Remove("BiosVersion");
        // Bios 资源也没登记：System 与 Bios 两处都拿不到版本
        var client = new FakeClient()
            .Set(SystemPath, system)
            .Set(ManagerPath, Fixture("manager.json"));

        var result = await new FirmwareCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsMissing);
        var error = result.Error ?? string.Empty;
        Assert.Contains("firmware.bios", error);
    }

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    public async Task Blank_system_bios_version_without_bios_link_is_missing(string blank)
    {
        var system = FixtureNode("system.json");
        system["BiosVersion"] = blank;
        // 没有 Bios 链接：System 的空白版本号没有第二条路子兜底
        var resources = new RedfishResources(SystemPath, ManagerPath, null, null);
        var client = new FakeClient()
            .Set(SystemPath, system)
            .Set(ManagerPath, Fixture("manager.json"));

        var result = await new FirmwareCollector().CollectAsync(client, resources, CancellationToken.None);

        Assert.True(result.IsMissing);
        var error = result.Error ?? string.Empty;
        Assert.Contains("firmware.bios 为空", error);
    }

    [Fact]
    public async Task Blank_manager_firmware_version_is_missing_bmc()
    {
        var manager = FixtureNode("manager.json");
        manager["FirmwareVersion"] = "   ";
        var client = new FakeClient()
            .Set(SystemPath, Fixture("system.json"))
            .Set(ManagerPath, manager);

        var result = await new FirmwareCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsMissing);
        var error = result.Error ?? string.Empty;
        Assert.Contains("firmware.bmc 为空", error);
    }

    [Fact]
    public async Task Firmware_transport_failure_becomes_missing_instead_of_an_exception()
    {
        var client = new FakeClient()
            .Set(SystemPath, Fixture("system.json"))
            .Throw(ManagerPath, new RedfishException("Redfish GET " + ManagerPath + " 返回 HTTP 500", 500));

        var result = await new FirmwareCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsMissing);
        var error = result.Error ?? string.Empty;
        Assert.Contains("firmware.bmc", error);
        Assert.Contains("HTTP 500", error);
    }

    private static string Fixture(string name) =>
        File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "Fixtures", name));

    private static JsonNode FixtureNode(string name) => JsonNode.Parse(Fixture(name))!;

    /// <summary>
    /// 内存假客户端：按路径返回预置 JSON，未登记的路径按 <see cref="IRedfishClient"/> 的 404 语义返回 null；
    /// 只有显式登记异常时才抛。记录请求路径，用来断言"该 GET 的 GET 了、不该 GET 的没 GET"。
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
