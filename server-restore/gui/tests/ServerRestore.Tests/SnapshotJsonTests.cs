using ServerRestore.Core.Model;
using ServerRestore.Core.Serialization;

namespace ServerRestore.Tests;

public class SnapshotJsonTests
{
    [Fact]
    public void Roundtrip_preserves_unknowns_and_chinese_model()
    {
        var s = TestSnapshots.P0() with
        {
            Identity = new IdentitySection("H3C", "UniServer R4970 G7", "210235A1XX", [], 1024, []),
            Meta = new SnapshotMeta("id1", "P0", DateTimeOffset.UnixEpoch, "0.1.0", ["redfish"], ["bmc.ntp"], [])
        };
        var back = SnapshotJson.Deserialize(SnapshotJson.Serialize(s));
        Assert.Equal("UniServer R4970 G7", back.Identity.Model);
        Assert.Contains("bmc.ntp", back.Meta.Unknowns);
        Assert.Empty(back.Raid.Controllers);
    }

    [Fact]
    public void Serialize_uses_snake_case_and_keeps_dictionary_keys()
    {
        var json = SnapshotJson.Serialize(TestSnapshots.P0() with { Raid = TestSnapshots.RaidWithOneVd() });

        Assert.Contains("\"snapshot_id\"", json);
        Assert.Contains("\"collected_at\"", json);
        Assert.Contains("\"memory_total_gb\"", json);
        Assert.Contains("\"boot_mode\"", json);
        Assert.Contains("\"has_foreign\"", json);
        Assert.Contains("\"drive_slots\"", json);

        // 中文告警文案按原字符落盘，不变成 \uXXXX 噪音
        Assert.Contains("bios.attributes 中有 2 个键为只读", json);

        // 字典键是 BIOS 属性名 / BMC 服务名，必须原样保留，不能被命名策略改写
        Assert.Contains("\"BootMode\"", json);
        Assert.Contains("\"SecureBoot\"", json);
        Assert.Contains("\"ssh\"", json);

        var back = SnapshotJson.Deserialize(json);
        Assert.Equal("UEFI", back.Bios.Attributes["BootMode"]);
        Assert.True(back.Bmc.Services["ssh"]);
    }

    [Fact]
    public void Virtual_drive_carries_only_id_level_and_drive_slots()
    {
        var s = TestSnapshots.P0() with { Raid = TestSnapshots.RaidWithOneVd() };
        var json = SnapshotJson.Serialize(s);
        var back = SnapshotJson.Deserialize(json);

        var controller = Assert.Single(back.Raid.Controllers);
        var vd = Assert.Single(controller.Vds);
        Assert.Equal("vd0", vd.Id);
        Assert.Equal("RAID1", vd.Level);
        Assert.Equal(new[] { 0, 1 }, vd.DriveSlots);

        // 产品决策：只还原"有无 VD / 级别 / 成员盘"，不采容量、条带、缓存
        Assert.DoesNotContain("capacity", json, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("stripe", json, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("cache", json, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public void Roundtrip_keeps_every_section()
    {
        var s = TestSnapshots.P0() with { Raid = TestSnapshots.RaidWithOneVd() };
        var back = SnapshotJson.Deserialize(SnapshotJson.Serialize(s));

        Assert.Equal(s.Meta.SnapshotId, back.Meta.SnapshotId);
        Assert.Equal(s.Meta.Stage, back.Meta.Stage);
        Assert.Equal(s.Meta.CollectedAt, back.Meta.CollectedAt);
        Assert.Equal(s.Meta.CollectorVersion, back.Meta.CollectorVersion);
        Assert.Equal(s.Meta.ChannelsUsed, back.Meta.ChannelsUsed);
        Assert.Equal(s.Meta.Unknowns, back.Meta.Unknowns);
        Assert.Equal(s.Meta.Warnings, back.Meta.Warnings);

        Assert.Equal(s.Identity.Vendor, back.Identity.Vendor);
        Assert.Equal(s.Identity.Model, back.Identity.Model);
        Assert.Equal(s.Identity.SerialNumber, back.Identity.SerialNumber);
        Assert.Equal(s.Identity.MemoryTotalGb, back.Identity.MemoryTotalGb);
        Assert.Equal(s.Identity.Cpus, back.Identity.Cpus);
        Assert.Equal(s.Identity.Nics, back.Identity.Nics);

        Assert.Equal(s.Firmware.Bios, back.Firmware.Bios);
        Assert.Equal(s.Firmware.Bmc, back.Firmware.Bmc);
        Assert.Equal(s.Firmware.RaidController, back.Firmware.RaidController);

        Assert.Equal(s.Bios.BootMode, back.Bios.BootMode);
        Assert.Equal(s.Bios.SecureBoot, back.Bios.SecureBoot);
        Assert.Equal(s.Bios.Attributes, back.Bios.Attributes);

        Assert.Equal(s.Boot.Mode, back.Boot.Mode);
        Assert.Equal(s.Boot.Order, back.Boot.Order);
        Assert.Equal(s.Boot.Entries, back.Boot.Entries);

        var controller = Assert.Single(back.Raid.Controllers);
        Assert.Equal(0, controller.Index);
        Assert.Equal("H3C RAID PM8204", controller.Model);
        Assert.True(controller.HasForeign);
        Assert.Equal(new[] { "vd0" }, controller.Vds.Select(v => v.Id));
        Assert.Equal(new[] { "RAID1" }, controller.Vds.Select(v => v.Level));
        Assert.Equal(new[] { 0, 1 }, controller.Pds.Select(p => p.Slot));
        Assert.Equal(new[] { "Online", "Online" }, controller.Pds.Select(p => p.State));

        Assert.Equal(s.Bmc.Users, back.Bmc.Users);
        Assert.Equal(s.Bmc.Network, back.Bmc.Network);
        Assert.Equal(s.Bmc.Services, back.Bmc.Services);
    }

    [Fact]
    public void Deserialize_rejects_null_json()
    {
        Assert.Throws<System.Text.Json.JsonException>(() => SnapshotJson.Deserialize("null"));
    }

    [Fact]
    public void Deserialize_rejects_missing_sections()
    {
        const string json = """
            {
              "meta": {
                "snapshot_id": "id1",
                "stage": "P0",
                "collected_at": "2026-01-01T00:00:00+00:00",
                "collector_version": "0.1.0",
                "channels_used": ["redfish"],
                "unknowns": [],
                "warnings": []
              }
            }
            """;

        var ex = Assert.Throws<System.Text.Json.JsonException>(() => SnapshotJson.Deserialize(json));
        Assert.Contains("identity", ex.Message);
    }

    [Fact]
    public void Deserialize_rejects_missing_meta_lists()
    {
        const string json = """
            {
              "meta": {
                "snapshot_id": "id1",
                "stage": "P0",
                "collected_at": "2026-01-01T00:00:00+00:00",
                "collector_version": "0.1.0",
                "channels_used": ["redfish"],
                "warnings": []
              }
            }
            """;

        var ex = Assert.Throws<System.Text.Json.JsonException>(() => SnapshotJson.Deserialize(json));
        Assert.Contains("unknowns", ex.Message);
    }
}
