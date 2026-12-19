using ServerRestore.Core.Diff;
using ServerRestore.Core.Model;

namespace ServerRestore.Tests;

/// <summary>
/// 差异引擎：扁平键为 <c>域.路径</c>（数组用下标、字典键原样），比较只认字符串原值（不做"1"=="1.0"式模糊归一），
/// 易变元数据不入 diff，空集合写 <c>&lt;none&gt;</c> 占位，输出先按域再按路径稳定排序。
/// </summary>
public class DiffEngineTests
{
    [Fact]
    public void Detects_changed_value()
    {
        var baseline = TestSnapshots.P0();
        var actual = baseline with { Bios = baseline.Bios with { BootMode = "Legacy" } };

        var diff = Assert.Single(DiffEngine.Compare(baseline, actual));

        Assert.Equal("bios", diff.Domain);
        Assert.Equal("boot_mode", diff.Path);
        Assert.Equal("UEFI", diff.Baseline);
        Assert.Equal("Legacy", diff.Actual);
        Assert.Equal(DiffKind.Changed, diff.Kind);
    }

    [Fact]
    public void Missing_in_actual_is_reported_not_ignored()
    {
        // 基线里有、当前采不到的项不能被静默跳过（那是"漏还原"最爱藏的地方）
        var baseline = TestSnapshots.P0();
        var actual = baseline with
        {
            Bios = baseline.Bios with
            {
                Attributes = new Dictionary<string, string> { ["BootMode"] = "UEFI" },
            },
        };

        var diff = Assert.Single(DiffEngine.Compare(baseline, actual));

        Assert.Equal("bios", diff.Domain);
        Assert.Equal("attributes.SecureBoot", diff.Path);
        Assert.Equal("Disabled", diff.Baseline);
        Assert.Null(diff.Actual);
        Assert.Equal(DiffKind.MissingInActual, diff.Kind);
    }

    [Fact]
    public void Ignores_stage_because_verify_always_compares_p0_with_a_later_stage()
    {
        // 验证场景固定是 "P0 基线 vs 当前阶段"，把 stage 计入差异会让零差异永远表达不出来
        var baseline = TestSnapshots.P0();
        var actual = baseline with { Meta = baseline.Meta with { Stage = "P2" } };

        Assert.Empty(DiffEngine.Compare(baseline, actual));
    }

    [Fact]
    public void Empty_boot_order_has_placeholder()
    {
        var baseline = TestSnapshots.P0();
        var emptyOrder = baseline with { Boot = baseline.Boot with { Order = [] } };

        Assert.Equal("<none>", SnapshotFlattener.Flatten(emptyOrder)["boot.order"]);
        // 清空启动顺序必须能被看见，而不是"键消失"后无从判断
        Assert.Contains(DiffEngine.Compare(emptyOrder, baseline), diff =>
            diff.Domain == "boot" && diff.Path == "order" &&
            diff.Baseline == "<none>" && diff.Actual is null && diff.Kind == DiffKind.MissingInActual);
    }

    [Fact]
    public void Ignores_volatile_keys()
    {
        var baseline = TestSnapshots.P0();
        var actual = baseline with
        {
            Meta = baseline.Meta with
            {
                SnapshotId = "snap-other",
                CollectedAt = baseline.Meta.CollectedAt.AddDays(1),
                CollectorVersion = "9.9.9",
                ChannelsUsed = ["redfish", "ipmi"],
                Warnings = ["另一台设备才有的告警"],
            },
        };

        Assert.Empty(DiffEngine.Compare(baseline, actual));
    }

    [Fact]
    public void Flatten_is_type_stable_across_bool_and_string()
    {
        var snapshot = TestSnapshots.P0() with { Raid = TestSnapshots.RaidWithOneVd() };

        var flat = SnapshotFlattener.Flatten(snapshot);

        // 简报示例键：字典键原样保留、数组用下标
        Assert.Equal("UEFI", flat["bios.attributes.BootMode"]);
        Assert.Equal("RAID1", flat["raid.controllers[0].vds[0].level"]);
        // 模型里的 bool / int 统一成小写字符串与不变文化十进制，同一状态重采不会误判成"变了"
        Assert.Equal("true", flat["bmc.services.ssh"]);
        Assert.Equal("false", flat["bmc.network.dhcp"]);
        Assert.Equal("true", flat["boot.entries[0].active"]);
        Assert.Equal("0", flat["raid.controllers[0].pds[0].slot"]);

        // 不做模糊归一："1" 与 "1.0" 是差异（T7 已裁定对象/数组值不归一）
        var baseline = TestSnapshots.P0() with
        {
            Bios = TestSnapshots.P0().Bios with
            {
                Attributes = new Dictionary<string, string> { ["BootMode"] = "1", ["SecureBoot"] = "Disabled" },
            },
        };
        var actual = baseline with
        {
            Bios = baseline.Bios with
            {
                Attributes = new Dictionary<string, string> { ["BootMode"] = "1.0", ["SecureBoot"] = "Disabled" },
            },
        };

        var diff = Assert.Single(DiffEngine.Compare(baseline, actual));

        Assert.Equal("attributes.BootMode", diff.Path);
        Assert.Equal(DiffKind.Changed, diff.Kind);
    }

    [Fact]
    public void Empty_collection_placeholder_turns_into_difference()
    {
        var baseline = TestSnapshots.P0(); // raid.controllers 为空
        var actual = baseline with { Raid = TestSnapshots.RaidWithOneVd() };

        var diffs = DiffEngine.Compare(baseline, actual);

        // "基线空数组 → 当前有 VD" 必须是差异，不能因为基线没索引键就当成"无此项"
        Assert.Contains(diffs, diff =>
            diff.Domain == "raid" && diff.Path == "controllers" &&
            diff.Baseline == "<none>" && diff.Actual is null && diff.Kind == DiffKind.MissingInActual);
        Assert.Contains(diffs, diff =>
            diff.Domain == "raid" && diff.Path == "controllers[0].vds[0].level" &&
            diff.Actual == "RAID1" && diff.Kind == DiffKind.MissingInBaseline);
        // 反向同样成立：清空 VD 后要把"当前为空"表达出来
        Assert.Contains(DiffEngine.Compare(actual, baseline), diff =>
            diff.Path == "controllers" && diff.Actual == "<none>" && diff.Kind == DiffKind.MissingInBaseline);

        // 嵌套集合为空同样有占位
        var noVds = baseline with
        {
            Raid = new RaidSection([new RaidController(0, "H3C RAID PM8204", [], [], HasForeign: false)]),
        };
        Assert.Equal("<none>", SnapshotFlattener.Flatten(noVds)["raid.controllers[0].vds"]);
    }

    [Fact]
    public void Unknowns_change_is_a_real_difference()
    {
        var baseline = TestSnapshots.P0();
        var actual = baseline with
        {
            Meta = baseline.Meta with { Unknowns = ["bmc.users 不可读：403"] },
        };

        var diff = Assert.Single(DiffEngine.Compare(baseline, actual));

        Assert.Equal("meta", diff.Domain);
        Assert.Equal("unknowns[0]", diff.Path);
        Assert.Equal("bmc.users 不可读：403", diff.Actual);
        Assert.Equal(DiffKind.MissingInBaseline, diff.Kind);

        // 同样的 unknowns 重采不算差异
        Assert.Empty(DiffEngine.Compare(actual, actual));
    }

    [Fact]
    public void Ordering_is_stable_domain_then_path()
    {
        var baseline = TestSnapshots.P0();
        var actual = baseline with
        {
            Bios = baseline.Bios with { BootMode = "Legacy", SecureBoot = "Enabled" },
            Boot = baseline.Boot with { Entries = [new BootEntry("PXE IPv4", false)] },
            Bmc = baseline.Bmc with { Users = [new BmcUser("admin", "Administrator", true)] },
            Raid = TestSnapshots.RaidWithOneVd(),
        };

        var first = DiffEngine.Compare(baseline, actual);
        var second = DiffEngine.Compare(baseline, actual);

        Assert.NotEmpty(first);
        Assert.Equal(first, second);
        var order = first.Select(diff => (diff.Domain, diff.Path)).ToArray();
        var sorted = order
            .OrderBy(key => key.Domain, StringComparer.Ordinal)
            .ThenBy(key => key.Path, StringComparer.Ordinal)
            .ToArray();
        Assert.Equal(sorted, order);
    }
}
