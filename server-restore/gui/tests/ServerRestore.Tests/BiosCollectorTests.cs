using System.Text.Json.Nodes;
using ServerRestore.Core.Collect;
using ServerRestore.Core.Discovery;
using ServerRestore.Core.Transport;

namespace ServerRestore.Tests;

/// <summary>
/// BIOS 与启动域采集：BIOS 属性必须扁平化成稳定字符串（同一属性在不同固件下类型不同也要一致，
/// 这是 T12 diff 的前提）；采不到一律 Missing 且不抛异常。启动模式优先取 BIOS 属性，其次 Redfish 的
/// Boot 覆盖项，都取不到时为 null（允许，不算失败）。
/// </summary>
public class BiosCollectorTests
{
    private const string SystemPath = "/redfish/v1/Systems/1";
    private const string ManagerPath = "/redfish/v1/Managers/1";
    private const string BiosPath = "/redfish/v1/Systems/1/Bios";
    private const string BootOptionsPath = "/redfish/v1/Systems/1/BootOptions";

    private static readonly RedfishResources Resources = new(SystemPath, ManagerPath, null, BiosPath);

    [Fact]
    public async Task Attributes_flatten_mixed_types_to_string()
    {
        var client = new FakeClient().Set(
            BiosPath,
            Bios("""{ "SecureBoot": true, "BootMode": "UEFI", "Num": 1 }"""));

        var result = await new BiosCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        // 布尔统一小写成 "true"/"false"，数字统一成 "1"，字符串原样
        Assert.Equal("true", result.Value.Attributes["SecureBoot"]);
        Assert.Equal("UEFI", result.Value.Attributes["BootMode"]);
        Assert.Equal("1", result.Value.Attributes["Num"]);
        Assert.Equal("UEFI", result.Value.BootMode);
        Assert.Equal("true", result.Value.SecureBoot);
        // 只读：只碰 Bios 资源
        Assert.Equal(new[] { BiosPath }, client.Requests);
    }

    [Fact]
    public async Task Same_attribute_with_different_json_types_flattens_identically()
    {
        // 同一属性在不同固件下可能是 true / "true"、1 / 1.0 / "1"：扁平化后必须一模一样
        var typedClient = new FakeClient().Set(
            BiosPath,
            Bios("""{ "SecureBoot": true, "BootMode": "UEFI", "Num": 1, "Ratio": 1.0, "Fraction": 1.5 }"""));
        var textualClient = new FakeClient().Set(
            BiosPath,
            Bios("""{ "SecureBoot": "true", "BootMode": "UEFI", "Num": "1", "Ratio": 1, "Fraction": "1.5" }"""));

        var typed = await new BiosCollector().CollectAsync(typedClient, Resources, CancellationToken.None);
        var textual = await new BiosCollector().CollectAsync(textualClient, Resources, CancellationToken.None);

        Assert.True(typed.IsOk, typed.Error);
        Assert.True(textual.IsOk, textual.Error);
        Assert.Equal("true", typed.Value.Attributes["SecureBoot"]);
        Assert.Equal("true", textual.Value.Attributes["SecureBoot"]);
        Assert.Equal("1", typed.Value.Attributes["Num"]);
        Assert.Equal("1", textual.Value.Attributes["Num"]);
        // 1.0 与 1 是同一个数，扁平化后不能出现 "1.0"
        Assert.Equal("1", typed.Value.Attributes["Ratio"]);
        Assert.Equal("1", textual.Value.Attributes["Ratio"]);
        // 小数按不变文化输出，不受机器区域设置影响
        Assert.Equal("1.5", typed.Value.Attributes["Fraction"]);
        Assert.Equal("1.5", textual.Value.Attributes["Fraction"]);
    }

    [Fact]
    public async Task Missing_attributes_yields_missing()
    {
        var bios = new JsonObject { ["@odata.id"] = BiosPath, ["Version"] = "6.00" };
        var client = new FakeClient().Set(BiosPath, bios);

        var result = await new BiosCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsMissing);
        Assert.False(result.IsOk);
        var error = result.Error ?? string.Empty;
        Assert.Contains("bios.attributes", error);
        Assert.Contains("为空", error);
    }

    [Fact]
    public async Task Empty_attributes_object_yields_missing()
    {
        var client = new FakeClient().Set(BiosPath, Bios("{}"));

        var result = await new BiosCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsMissing);
        Assert.Contains("bios.attributes", result.Error ?? string.Empty);
    }

    [Fact]
    public async Task Unreadable_bios_resource_is_missing_not_an_exception()
    {
        // Bios 资源 404：整域缺失，不是 Ok + 空字典
        var client = new FakeClient();

        var result = await new BiosCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsMissing);
        var error = result.Error ?? string.Empty;
        Assert.Contains("bios.attributes", error);
        Assert.Contains("404", error);
    }

    [Fact]
    public async Task Bios_transport_failure_becomes_missing_instead_of_an_exception()
    {
        var client = new FakeClient().Throw(
            BiosPath,
            new RedfishException("Redfish GET " + BiosPath + " 返回 HTTP 500", 500));

        var result = await new BiosCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsMissing);
        var error = result.Error ?? string.Empty;
        Assert.Contains("bios.attributes", error);
        Assert.Contains("HTTP 500", error);
    }

    [Fact]
    public async Task Bios_falls_back_to_the_boot_override_mode_when_attributes_lack_it()
    {
        // 属性里没有启动模式键：退回 System 的 Boot 覆盖项，避免与 boot.mode 互相矛盾
        var client = new FakeClient()
            .Set(SystemPath, SystemWithBoot("""{ "BootSourceOverrideMode": "Legacy" }"""))
            .Set(BiosPath, Bios("""{ "SecureBoot": "Disabled" }"""));

        var result = await new BiosCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Equal("Legacy", result.Value.BootMode);
        Assert.Equal("Disabled", result.Value.SecureBoot);
    }

    [Fact]
    public async Task Boot_mode_from_override()
    {
        // 没有 Bios 链接（属性取不到启动模式）时，启动模式仍可从 System 的 Boot 覆盖项拿到
        var resources = new RedfishResources(SystemPath, ManagerPath, null, null);
        var client = new FakeClient().Set(
            SystemPath,
            SystemWithBoot("""{ "BootSourceOverrideMode": "UEFI", "BootSourceOverrideTarget": "Pxe" }"""));

        var result = await new BootCollector().CollectAsync(client, resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Equal("UEFI", result.Value.Mode);
    }

    [Theory]
    [InlineData("""{ "BootOrder": [ "Boot0001" ], "BootSourceOverrideTarget": "UefiShell" }""", "UEFI")]
    [InlineData("""{ "BootOrder": [ "Boot0001" ], "BootSourceOverrideTarget": "UefiHttp" }""", "UEFI")]
    // 覆盖项是 Pxe/Cd/Hdd 这类设备选择，推不出启动模式：Mode 留 null（允许）
    [InlineData("""{ "BootOrder": [ "Boot0001" ], "BootSourceOverrideTarget": "Pxe" }""", null)]
    public async Task Boot_mode_from_override_target(string bootJson, string? expected)
    {
        var resources = new RedfishResources(SystemPath, ManagerPath, null, null);
        var client = new FakeClient().Set(SystemPath, SystemWithBoot(bootJson));

        var result = await new BootCollector().CollectAsync(client, resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Equal(expected, result.Value.Mode);
    }

    [Fact]
    public async Task Boot_prefers_the_bios_attribute_mode_over_the_override()
    {
        // BIOS 属性是权威来源：覆盖项只是"下一次启动从哪起"，不该盖掉属性里的启动模式
        var client = new FakeClient()
            .Set(SystemPath, SystemWithBoot("""{ "BootSourceOverrideMode": "UEFI" }"""))
            .Set(BiosPath, Bios("""{ "BootMode": "Legacy" }"""));

        var result = await new BootCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Equal("Legacy", result.Value.Mode);
    }

    [Fact]
    public async Task Boot_reads_order_and_entries()
    {
        var system = SystemWithBoot("""{ "BootOrder": [ "Boot0001", "Boot0002" ] }""");
        system["BootOptions"] = new JsonObject { ["@odata.id"] = BootOptionsPath };
        var client = new FakeClient()
            .Set(SystemPath, system)
            .Set(BiosPath, Bios("""{ "BootMode": "UEFI" }"""))
            .Set(BootOptionsPath, Members("Boot0001", "Boot0002"))
            .Set($"{BootOptionsPath}/Boot0001", Option("Boot0001", "Hard Disk", true))
            .Set($"{BootOptionsPath}/Boot0002", Option("Boot0002", "Network", false));

        var result = await new BootCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Equal(new[] { "Boot0001", "Boot0002" }, result.Value.Order);
        Assert.Equal(2, result.Value.Entries.Count);
        Assert.Equal("Hard Disk", result.Value.Entries[0].Name);
        Assert.True(result.Value.Entries[0].Active);
        Assert.Equal("Network", result.Value.Entries[1].Name);
        Assert.False(result.Value.Entries[1].Active);
    }

    [Fact]
    public async Task Boot_order_prefers_the_standard_boot_order_field()
    {
        // 标准字段有值就用标准值，不再回退到属性，避免顺序口径在两处漂移
        var client = new FakeClient()
            .Set(SystemPath, SystemWithBoot("""{ "BootOrder": [ "Boot0001", "Boot0002" ] }"""))
            .Set(BiosPath, Bios("""{ "BootMode": "UEFI", "BootOrder1": "Network", "BootOrder2": "CD/DVD" }"""));

        var result = await new BootCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Equal(new[] { "Boot0001", "Boot0002" }, result.Value.Order);
    }

    [Fact]
    public async Task Boot_order_falls_back_to_the_bios_attribute_indices_in_numeric_order()
    {
        // H3C 实测把启动顺序放在属性 BootOrder1..N：乱序给出、含空值，也要按序号排序并跳过空值
        var client = new FakeClient()
            .Set(SystemPath, SystemWithBoot("""{ "BootSourceOverrideMode": "UEFI" }"""))
            .Set(
                BiosPath,
                Bios("""{ "BootOrder3": "CD/DVD", "BootOrder1": "Hard Disk", "BootOrder2": "Network", "BootOrder4": "  ", "BootOrder10": "Other Device" }"""));

        var result = await new BootCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        // 按数字序号排序（10 排在 3 之后），空值跳过
        Assert.Equal(new[] { "Hard Disk", "Network", "CD/DVD", "Other Device" }, result.Value.Order);
    }

    [Fact]
    public async Task Boot_order_stays_empty_when_neither_source_has_it()
    {
        var client = new FakeClient()
            .Set(SystemPath, SystemWithBoot("{}"))
            .Set(BiosPath, Bios("""{ "BootMode": "UEFI" }"""));

        var result = await new BootCollector().CollectAsync(client, Resources, CancellationToken.None);

        // 两处都没有顺序：给空列表，不报错（启动域靠启动模式成立）
        Assert.True(result.IsOk, result.Error);
        Assert.Equal("UEFI", result.Value.Mode);
        Assert.Empty(result.Value.Order);
    }

    [Fact]
    public async Task Missing_bios_still_leaves_the_boot_domain_ok()
    {
        // BiosPath == null：BIOS 域 Missing，但启动域靠 System 里的信息仍可 Ok
        var resources = new RedfishResources(SystemPath, ManagerPath, null, null);
        var client = new FakeClient()
            .Set(SystemPath, SystemWithBoot("""{ "BootOrder": [ "Boot0001" ], "BootSourceOverrideMode": "UEFI" }"""));

        var bios = await new BiosCollector().CollectAsync(client, resources, CancellationToken.None);
        var boot = await new BootCollector().CollectAsync(client, resources, CancellationToken.None);

        Assert.True(bios.IsMissing);
        Assert.Contains("bios.attributes", bios.Error ?? string.Empty);
        Assert.True(boot.IsOk, boot.Error);
        Assert.Equal("UEFI", boot.Value.Mode);
        Assert.Equal(new[] { "Boot0001" }, boot.Value.Order);
        Assert.Empty(boot.Value.Entries);
    }

    [Fact]
    public async Task Boot_mode_null_is_allowed_when_order_exists()
    {
        // 启动模式取不到不算失败；但启动域本身要有内容（这里有 BootOrder）
        var resources = new RedfishResources(SystemPath, ManagerPath, null, null);
        var client = new FakeClient().Set(
            SystemPath,
            SystemWithBoot("""{ "BootOrder": [ "Boot0001" ] }"""));

        var result = await new BootCollector().CollectAsync(client, resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Null(result.Value.Mode);
        Assert.Equal(new[] { "Boot0001" }, result.Value.Order);
        Assert.Empty(result.Value.Entries);
    }

    [Fact]
    public async Task Empty_boot_domain_is_missing_not_a_fake_success()
    {
        // 既没有启动模式、也没有顺序和启动项：整域缺失，不能给一个"看起来成功"的空壳
        var resources = new RedfishResources(SystemPath, ManagerPath, null, null);
        var client = new FakeClient().Set(SystemPath, SystemWithBoot("{}"));

        var result = await new BootCollector().CollectAsync(client, resources, CancellationToken.None);

        Assert.True(result.IsMissing);
        Assert.Contains("boot.order", result.Error ?? string.Empty);
        Assert.Contains("为空", result.Error ?? string.Empty);
    }

    [Fact]
    public async Task Unreadable_system_makes_the_boot_domain_missing()
    {
        var client = new FakeClient();

        var result = await new BootCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsMissing);
        Assert.Contains("boot.order", result.Error ?? string.Empty);
        Assert.Contains("404", result.Error ?? string.Empty);
    }

    private static JsonNode Bios(string attributesJson) => new JsonObject
    {
        ["@odata.id"] = BiosPath,
        ["Attributes"] = JsonNode.Parse(attributesJson),
    };

    private static JsonObject SystemWithBoot(string bootJson) => new()
    {
        ["@odata.id"] = SystemPath,
        ["Boot"] = JsonNode.Parse(bootJson),
        ["Bios"] = new JsonObject { ["@odata.id"] = BiosPath },
    };

    private static JsonNode Members(params string[] ids) => new JsonObject
    {
        ["Members@odata.count"] = ids.Length,
        ["Members"] = new JsonArray(ids
            .Select(id => (JsonNode)new JsonObject { ["@odata.id"] = $"{BootOptionsPath}/{id}" })
            .ToArray()),
    };

    private static JsonNode Option(string reference, string displayName, bool enabled) => new JsonObject
    {
        ["@odata.id"] = $"{BootOptionsPath}/{reference}",
        ["BootOptionReference"] = reference,
        ["DisplayName"] = displayName,
        ["BootOptionEnabled"] = enabled,
    };

    /// <summary>
    /// 内存假客户端：按路径返回预置 JSON，未登记的路径按 <see cref="IRedfishClient"/> 的 404 语义返回 null；
    /// 只有显式登记异常时才抛。记录请求路径，用来断言"该 GET 的 GET 了、不该 GET 的没 GET"。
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
