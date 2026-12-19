using System.Text.Json.Nodes;
using ServerRestore.Core.Collect;
using ServerRestore.Core.Discovery;
using ServerRestore.Core.Transport;

namespace ServerRestore.Tests;

/// <summary>
/// RAID 域采集：只锁定"有无 VD / VD 级别 / 成员盘槽位"三项事实（产品决策），容量、条带、缓存策略一概不采。
/// 槽位依次从物理盘 <c>Oem.*.Slot</c>、<c>Id</c> 尾号、<c>Location</c> 里的数字解析，解析不出时该 VD 仍记级别、
/// 槽位留空，绝不编造；没有 Storage 资源或资源不可读时整域 Missing，不抛异常。
/// </summary>
public class RaidCollectorTests
{
    private const string SystemPath = "/redfish/v1/Systems/1";
    private const string ManagerPath = "/redfish/v1/Managers/1";
    private const string StoragePath = "/redfish/v1/Systems/1/Storages";
    private const string ControllerPath = StoragePath + "/1";
    private const string VolumesPath = ControllerPath + "/Volumes";
    private const string VolumePath = VolumesPath + "/VD.0";
    private const string Drive0 = ControllerPath + "/Drives/0";
    private const string Drive1 = ControllerPath + "/Drives/1";
    private const string Drive2 = ControllerPath + "/Drives/2";

    private static readonly RedfishResources Resources = new(SystemPath, ManagerPath, StoragePath, null);

    [Fact]
    public async Task Reads_level_and_slots_only()
    {
        // 三个成员盘分别走三条槽位来源：Oem.*.Slot、Id 尾号、Location 里的数字
        var client = new FakeClient()
            .Set(StoragePath, Members(ControllerPath))
            .Set(ControllerPath, Controller(ControllerPath, "H3C RAID PM8204", VolumesPath, Drive0, Drive1, Drive2))
            .Set(VolumesPath, Members(VolumePath))
            .Set(VolumePath, Volume("VD.0", "RAID10", Drive0, Drive1, Drive2))
            .Set(Drive0, Drive("Disk.0", oemSlot: 0))
            .Set(Drive1, Drive("Disk.1"))
            .Set(Drive2, Drive("Disk", location: """[ { "PartLocation": { "LocationOrdinalValue": 2 } } ]"""));

        var result = await new RaidCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        var controller = Assert.Single(result.Value.Controllers);
        Assert.Equal(0, controller.Index);
        Assert.Equal("H3C RAID PM8204", controller.Model);
        Assert.False(controller.HasForeign);

        var vd = Assert.Single(controller.Vds);
        Assert.Equal("VD.0", vd.Id);
        Assert.Equal("RAID10", vd.Level);
        Assert.Equal(new[] { 0, 1, 2 }, vd.DriveSlots);

        // 物理盘只记槽位与状态，不采容量/条带/缓存
        Assert.Equal(new[] { 0, 1, 2 }, controller.Pds.Select(pd => pd.Slot));
    }

    [Fact]
    public async Task No_storage_resource_returns_missing_not_error()
    {
        var resources = new RedfishResources(SystemPath, ManagerPath, null, null);
        var client = new FakeClient();

        var result = await new RaidCollector().CollectAsync(client, resources, CancellationToken.None);

        Assert.True(result.IsMissing);
        Assert.False(result.IsOk);
        Assert.Contains("raid.storage", result.Error ?? string.Empty);
        Assert.Empty(client.Requests);
    }

    [Fact]
    public async Task Unreadable_storage_resource_is_missing()
    {
        // Storage 资源 404：整域缺失，而不是 Ok + 空控制器列表
        var client = new FakeClient();

        var result = await new RaidCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsMissing);
        Assert.Contains("raid.storage", result.Error ?? string.Empty);
        Assert.Contains("404", result.Error ?? string.Empty);
    }

    [Fact]
    public async Task Empty_volumes_is_ok_with_zero_vds()
    {
        // 控制器在、Volumes 集合为空：这台机器没有逻辑盘，是正常事实，不是失败
        var client = new FakeClient()
            .Set(StoragePath, Members(ControllerPath))
            .Set(ControllerPath, Controller(ControllerPath, "H3C RAID PM8204", VolumesPath))
            .Set(VolumesPath, Members());

        var result = await new RaidCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        var controller = Assert.Single(result.Value.Controllers);
        Assert.Empty(controller.Vds);
        Assert.Empty(controller.Pds);
        Assert.Equal(new[] { StoragePath, ControllerPath, VolumesPath }, client.Requests);
    }

    [Fact]
    public async Task Unparsable_slot_keeps_the_vd_level_with_empty_slots()
    {
        // 成员盘的 Id 没有尾号、也没有 Oem.Slot / Location：解析不出槽位，但 VD 的级别事实必须留住
        const string drivePath = VolumesPath + "/drives/unknown";
        var client = new FakeClient()
            .Set(StoragePath, Members(ControllerPath))
            .Set(ControllerPath, Controller(ControllerPath, "H3C RAID PM8204", VolumesPath))
            .Set(VolumesPath, Members(VolumePath))
            .Set(VolumePath, Volume("VD.0", "RAID1", drivePath))
            .Set(drivePath, Drive("Disk"));

        var result = await new RaidCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        var vd = Assert.Single(Assert.Single(result.Value.Controllers).Vds);
        Assert.Equal("RAID1", vd.Level);
        Assert.Empty(vd.DriveSlots);
    }

    [Fact]
    public async Task Multiple_controllers_get_sequential_indexes()
    {
        const string secondController = StoragePath + "/2";
        const string secondVolumes = secondController + "/Volumes";
        const string secondVolume = secondVolumes + "/VD.0";
        var client = new FakeClient()
            .Set(StoragePath, Members(ControllerPath, secondController))
            .Set(ControllerPath, Controller(ControllerPath, "H3C RAID PM8204", VolumesPath))
            .Set(VolumesPath, Members(VolumePath))
            .Set(VolumePath, Volume("VD.0", "RAID10", Drive0))
            .Set(Drive0, Drive("Disk.0", oemSlot: 0))
            .Set(secondController, Controller(secondController, "H3C RAID PM8222", secondVolumes))
            .Set(secondVolumes, Members(secondVolume))
            .Set(secondVolume, Volume("VD.0", "RAID1", Drive1))
            .Set(Drive1, Drive("Disk.1"));

        var result = await new RaidCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Equal(2, result.Value.Controllers.Count);
        Assert.Equal(0, result.Value.Controllers[0].Index);
        Assert.Equal("H3C RAID PM8204", result.Value.Controllers[0].Model);
        Assert.Equal("RAID10", Assert.Single(result.Value.Controllers[0].Vds).Level);
        Assert.Equal(1, result.Value.Controllers[1].Index);
        Assert.Equal("H3C RAID PM8222", result.Value.Controllers[1].Model);
        Assert.Equal("RAID1", Assert.Single(result.Value.Controllers[1].Vds).Level);
    }

    [Fact]
    public async Task Foreign_configuration_marker_sets_has_foreign()
    {
        var controller = Controller(ControllerPath, "H3C RAID PM8204", VolumesPath);
        controller["Oem"] = JsonNode.Parse("""{ "H3C": { "ForeignConfig": "Present" } }""");
        var client = new FakeClient()
            .Set(StoragePath, Members(ControllerPath))
            .Set(ControllerPath, controller)
            .Set(VolumesPath, Members());

        var result = await new RaidCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.True(Assert.Single(result.Value.Controllers).HasForeign);
    }

    [Fact]
    public async Task Bay_id_keeps_the_bay_number_instead_of_the_trailing_number()
    {
        // 两个 Bay 的 Id 都以 :Enclosure.0 结尾，尾号相同也不是槽位：不能取 0，更不能因去重只剩一个成员盘
        const string bay10 = ControllerPath + "/Drives/bay10";
        const string bay11 = ControllerPath + "/Drives/bay11";
        var client = new FakeClient()
            .Set(StoragePath, Members(ControllerPath))
            .Set(ControllerPath, Controller(ControllerPath, "H3C RAID PM8204", VolumesPath))
            .Set(VolumesPath, Members(VolumePath))
            .Set(VolumePath, Volume("VD.0", "RAID1", bay10, bay11))
            .Set(bay10, Drive("Disk.Bay.10:Enclosure.0"))
            .Set(bay11, Drive("Disk.Bay.11:Enclosure.0"));

        var result = await new RaidCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        var vd = Assert.Single(Assert.Single(result.Value.Controllers).Vds);
        Assert.Equal(new[] { 10, 11 }, vd.DriveSlots);
    }

    [Fact]
    public async Task Long_physical_id_uses_its_bay_number()
    {
        // Dell 形态的长 Id：Bay.10 才是槽位，末尾的 1-1 不是
        const string drivePath = ControllerPath + "/Drives/long";
        var client = new FakeClient()
            .Set(StoragePath, Members(ControllerPath))
            .Set(ControllerPath, Controller(ControllerPath, "PERC H755", VolumesPath))
            .Set(VolumesPath, Members(VolumePath))
            .Set(VolumePath, Volume("VD.0", "RAID1", drivePath))
            .Set(drivePath, Drive("Disk.Bay.10:Enclosure.Internal.0-1:RAID.Integrated.1-1"));

        var result = await new RaidCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.Equal(new[] { 10 }, Assert.Single(Assert.Single(result.Value.Controllers).Vds).DriveSlots);
    }

    [Theory]
    [InlineData("Absent")]
    [InlineData("NotPresent")]
    [InlineData("Disabled")]
    [InlineData("Unknown")]
    public async Task Negative_foreign_marker_is_not_a_foreign_configuration(string marker)
    {
        // "Absent"/"NotPresent"/"Disabled" 都是"没有外部配置"，不能因为非空就判真
        var controller = Controller(ControllerPath, "H3C RAID PM8204", VolumesPath);
        controller["Oem"] = new JsonObject { ["H3C"] = new JsonObject { ["ForeignConfig"] = marker } };
        var client = new FakeClient()
            .Set(StoragePath, Members(ControllerPath))
            .Set(ControllerPath, controller)
            .Set(VolumesPath, Members());

        var result = await new RaidCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.False(Assert.Single(result.Value.Controllers).HasForeign);
    }

    [Fact]
    public async Task Foreign_support_capability_is_not_a_foreign_marker()
    {
        // SupportsForeignConfig 是能力位，不代表当前真的有外部配置
        var controller = Controller(ControllerPath, "H3C RAID PM8204", VolumesPath);
        controller["Oem"] = new JsonObject { ["H3C"] = new JsonObject { ["SupportsForeignConfig"] = true } };
        var client = new FakeClient()
            .Set(StoragePath, Members(ControllerPath))
            .Set(ControllerPath, controller)
            .Set(VolumesPath, Members());

        var result = await new RaidCollector().CollectAsync(client, Resources, CancellationToken.None);

        Assert.True(result.IsOk, result.Error);
        Assert.False(Assert.Single(result.Value.Controllers).HasForeign);
    }

    private static JsonNode Members(params string[] paths) => new JsonObject
    {
        ["Members@odata.count"] = paths.Length,
        ["Members"] = new JsonArray(paths
            .Select(path => (JsonNode)new JsonObject { ["@odata.id"] = path })
            .ToArray()),
    };

    private static JsonObject Controller(string path, string model, string volumesPath, params string[] drivePaths)
    {
        var controller = new JsonObject
        {
            ["@odata.id"] = path,
            ["Model"] = model,
            ["Volumes"] = new JsonObject { ["@odata.id"] = volumesPath },
        };

        if (drivePaths.Length > 0)
        {
            controller["Drives"] = new JsonArray(drivePaths
                .Select(path => (JsonNode)new JsonObject { ["@odata.id"] = path })
                .ToArray());
        }

        return controller;
    }

    private static JsonObject Volume(string id, string level, params string[] drivePaths) => new()
    {
        ["Id"] = id,
        ["RAIDType"] = level,
        ["Links"] = new JsonObject
        {
            ["Drives"] = new JsonArray(drivePaths
                .Select(path => (JsonNode)new JsonObject { ["@odata.id"] = path })
                .ToArray()),
        },
    };

    private static JsonObject Drive(string id, int? oemSlot = null, string? location = null)
    {
        var drive = new JsonObject
        {
            ["Id"] = id,
            ["Status"] = new JsonObject { ["State"] = "Enabled" },
        };

        if (oemSlot is { } slot)
        {
            drive["Oem"] = new JsonObject { ["H3C"] = new JsonObject { ["Slot"] = slot } };
        }

        if (location is not null)
        {
            drive["Location"] = JsonNode.Parse(location);
        }

        return drive;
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
