using ServerRestore.Core.Diff;
using ServerRestore.Core.Model;
using ServerRestore.Core.Verify;

namespace ServerRestore.Tests;

/// <summary>
/// 规则引擎：取值一律走扁平键（<c>SnapshotFlattener.Flatten</c>），判定顺序 R2（清空）→ R1（身份）
/// → R3（基线）→ R4（只记录），四档结论的底线是"不得用 PASS 兜底没采到的项"。
/// </summary>
public class RuleEvaluatorTests
{
    private static RuleSet DefaultRules => RuleSet.LoadDefault();

    private static RuleVerdict Result(VerifyReport report, string ruleId) =>
        report.Results.Single(result => result.RuleId == ruleId);

    private static BmcSection EmptyBmc() => new(
        Array.Empty<BmcUser>(),
        new BmcNetwork(string.Empty, false),
        new Dictionary<string, bool>());

    /// <summary>H3C 把启动顺序放在 BIOS 属性 <c>BootOrder1..N</c> 里（同时也会被 bios.attributes 收录）。</summary>
    private static Dictionary<string, string> BootOrderAttributes(params string[] order)
    {
        var attributes = new Dictionary<string, string>
        {
            ["BootMode"] = "UEFI",
            ["SecureBoot"] = "Disabled",
        };
        for (var index = 0; index < order.Length; index++)
        {
            attributes[$"BootOrder{index + 1}"] = order[index];
        }

        return attributes;
    }

    private static Snapshot WithBootOrderAttributes(params string[] order) =>
        TestSnapshots.P0() with { Bios = TestSnapshots.P0().Bios with { Attributes = BootOrderAttributes(order) } };

    [Fact]
    public void Any_r2_failure_makes_overall_fail()
    {
        // 有 VD → R2（必须归零）不中 → 整体 FAIL
        var baseline = TestSnapshots.P0();
        var actual = baseline with { Raid = TestSnapshots.RaidWithOneVd() };

        var report = RuleEvaluator.Evaluate(actual, baseline, DefaultRules);

        Assert.Equal(RuleStatus.Fail, Result(report, "r2.raid.no-vd").Status);
        Assert.Equal(Verdict.Fail, report.Overall);
        // 判定顺序固定：R2 结论排在 R1/R3 之前
        Assert.Equal("r2.raid.no-vd", report.Results[0].RuleId);
    }

    [Fact]
    public void Raid_without_any_vd_passes_r2()
    {
        // 有 RAID 卡但没有逻辑盘：VD=0 成立，不能把"控制器"当成"逻辑盘"
        var baseline = TestSnapshots.P0();
        var actual = baseline with
        {
            Raid = new RaidSection([new RaidController(0, "H3C RAID PM8204", [], [], HasForeign: false)]),
        };

        var report = RuleEvaluator.Evaluate(actual, baseline, DefaultRules);

        Assert.Equal(RuleStatus.Pass, Result(report, "r2.raid.no-vd").Status);
        Assert.NotEqual(Verdict.Fail, report.Overall);
    }

    [Fact]
    public void Missing_baseline_yields_unverified_not_pass()
    {
        var report = RuleEvaluator.Evaluate(TestSnapshots.P0(), null, DefaultRules);

        Assert.Equal(Verdict.Unverified, report.Overall);
        Assert.Empty(report.Diffs);
    }

    [Fact]
    public void Missing_rule_target_downgrades_to_note()
    {
        // 基线有 ssh 开关、当前固件不报这一项（onMissing=Note）→ 只记备注
        var baseline = TestSnapshots.P0();
        var actual = baseline with
        {
            Bmc = baseline.Bmc with { Services = new Dictionary<string, bool> { ["ipmi"] = true } },
        };
        var rules = new RuleSet([
            new Rule("test.missing", "R3", "bmc.services.ssh", RuleOperator.Equals, null, RuleStatus.Fail, RuleStatus.Note, null),
        ]);

        var report = RuleEvaluator.Evaluate(actual, baseline, rules);

        Assert.Equal(RuleStatus.Note, Assert.Single(report.Results).Status);
        Assert.Equal(Verdict.PassWithNotes, report.Overall);
    }

    [Fact]
    public void Unknown_domain_prevents_pass()
    {
        // RAID 域采不到（unknowns 有 raid.*）且域是空的：不能因为"看起来是 0 个 VD"就给 PASS
        var baseline = TestSnapshots.P0();
        var actual = baseline with
        {
            Raid = new RaidSection(Array.Empty<RaidController>()),
            Meta = baseline.Meta with { Unknowns = ["raid.storage 不可读：GET /redfish/v1/Storage 不存在（404）"] },
        };

        var report = RuleEvaluator.Evaluate(actual, baseline, DefaultRules);

        Assert.NotEqual(Verdict.Pass, report.Overall);
        Assert.Equal(RuleStatus.Unverified, Result(report, "r2.raid.no-vd").Status);
        Assert.Equal(Verdict.Unverified, report.Overall);
    }

    [Fact]
    public void Missing_bmc_domain_is_unverified_not_pass()
    {
        // BmcSection 不可拆：users 403 会让整域为空，此时 bmc.* 规则一律"未验证"
        var baseline = TestSnapshots.P0();
        var actual = baseline with
        {
            Bmc = EmptyBmc(),
            Meta = baseline.Meta with { Unknowns = ["bmc.users 不可读：HTTP 403"] },
        };

        var report = RuleEvaluator.Evaluate(actual, baseline, DefaultRules);

        Assert.Equal(Verdict.Unverified, report.Overall);
        Assert.All(
            report.Results.Where(result => result.RuleId.StartsWith("r3.bmc.", StringComparison.Ordinal)),
            result => Assert.Equal(RuleStatus.Unverified, result.Status));
    }

    [Fact]
    public void M1_has_no_os_rules_so_a_matching_snapshot_can_pass()
    {
        // M1 不采 OS 域：任何 os.* 规则都会恒缺项。留在规则文件里就会永久阻塞 PASS（Task 17 真机冒烟要看到 PASS）
        var osRules = DefaultRules.Rules
            .Where(rule => rule.Path.StartsWith("os.", StringComparison.Ordinal))
            .ToList();

        Assert.Empty(osRules);
        // 将来（M2）加回 os 规则时必须只降级为备注，不得造成 FAIL
        Assert.All(osRules, rule => Assert.Equal(RuleStatus.Note, rule.OnMissing));
    }

    [Fact]
    public void Raid_controller_firmware_placeholder_never_enters_rules()
    {
        // firmware.raid_controller 是占位空串（M1 不采），任何规则引用它都会恒判差异
        Assert.DoesNotContain(DefaultRules.Rules, rule =>
            rule.Path.Contains("raid_controller", StringComparison.Ordinal));
        Assert.DoesNotContain(DefaultRules.Rules, rule =>
            rule.Path.StartsWith("firmware.", StringComparison.Ordinal));
    }

    [Fact]
    public void Empty_string_on_both_sides_downgrades_to_note()
    {
        // 两侧都是空串说明都没采到：不能算"相等"，只能记备注
        var snapshot = TestSnapshots.P0() with
        {
            Bios = new BiosSection(string.Empty, "Disabled", new Dictionary<string, string>()),
            Boot = new BootSection(string.Empty, Array.Empty<string>(), Array.Empty<BootEntry>()),
        };

        var report = RuleEvaluator.Evaluate(snapshot, snapshot, DefaultRules);

        Assert.Equal(RuleStatus.Note, Result(report, "r3.bios.boot_mode").Status);
        Assert.Equal(RuleStatus.Note, Result(report, "r3.boot.mode").Status);
        Assert.NotEqual(Verdict.Fail, report.Overall);
    }

    [Fact]
    public void Changed_bios_value_is_fail_and_reported_in_diffs()
    {
        var baseline = TestSnapshots.P0();
        var actual = baseline with { Bios = baseline.Bios with { SecureBoot = "Enabled" } };

        var report = RuleEvaluator.Evaluate(actual, baseline, DefaultRules);

        Assert.Equal(RuleStatus.Fail, Result(report, "r3.bios.secure_boot").Status);
        Assert.Equal(Verdict.Fail, report.Overall);
        Assert.Contains(report.Diffs, diff =>
            diff.Domain == "bios" && diff.Path == "secure_boot" && diff.Baseline == "Disabled");
    }

    [Fact]
    public void Identical_snapshot_passes()
    {
        var p0 = TestSnapshots.P0();

        var report = RuleEvaluator.Evaluate(p0, p0, DefaultRules);

        Assert.Empty(report.Diffs);
        Assert.DoesNotContain(report.Results, result => result.Status == RuleStatus.Fail);
        Assert.Equal(Verdict.Pass, report.Overall);
    }

    [Fact]
    public void Raid_absent_on_both_sides_is_not_applicable()
    {
        // 机器上根本没有 RAID 卡：R2/R3 的 RAID 规则是"不适用"，不能降级成备注把 PASS 挤掉
        var p0 = TestSnapshots.P0();

        var report = RuleEvaluator.Evaluate(p0, p0, DefaultRules);

        Assert.Equal(RuleStatus.Na, Result(report, "r3.raid.controller_model").Status);
        Assert.Equal(Verdict.Pass, report.Overall);
    }

    [Fact]
    public void Extra_controller_in_actual_is_not_silently_ignored()
    {
        // 基线 2 张 RAID 卡、当前 3 张：多出来的那张是真实差异，至少要记备注，不能被判成"不适用"后给 PASS
        var controller = new RaidController(0, "H3C RAID PM8204", [], [], HasForeign: false);
        var baseline = TestSnapshots.P0() with
        {
            Raid = new RaidSection([controller with { Index = 0 }, controller with { Index = 1 }]),
        };
        var actual = baseline with
        {
            Raid = new RaidSection([controller with { Index = 0 }, controller with { Index = 1 }, controller with { Index = 2 }]),
        };

        var report = RuleEvaluator.Evaluate(actual, baseline, DefaultRules);

        Assert.Equal(RuleStatus.Note, Result(report, "r3.raid.controller_model").Status);
        Assert.NotEqual(Verdict.Pass, report.Overall);
        Assert.Equal(Verdict.PassWithNotes, report.Overall);
    }

    [Fact]
    public void Identical_snapshot_with_raid_passes()
    {
        // 两侧键完全相同（含集合）时仍必须是 PASS：基线与当前都没有"多出项"
        var controller = new RaidController(0, "H3C RAID PM8204", [], [], HasForeign: false);
        var snapshot = TestSnapshots.P0() with
        {
            Raid = new RaidSection([controller with { Index = 0 }, controller with { Index = 1 }]),
        };

        var report = RuleEvaluator.Evaluate(snapshot, snapshot, DefaultRules);

        Assert.Equal(Verdict.Pass, report.Overall);
    }

    [Fact]
    public void Baseline_with_vd_makes_r2_unverified_not_fail()
    {
        // P0 基线本身带 VD 时"VD=0"这个清空判据不适用：只能给未验证，不能判失败
        var baseline = TestSnapshots.P0() with { Raid = TestSnapshots.RaidWithOneVd() };

        var report = RuleEvaluator.Evaluate(baseline, baseline, DefaultRules);

        Assert.Equal(RuleStatus.Unverified, Result(report, "r2.raid.no-vd").Status);
        Assert.Contains("清空判定不适用", Result(report, "r2.raid.no-vd").Message, StringComparison.Ordinal);
        Assert.Equal(Verdict.Unverified, report.Overall);
    }

    [Fact]
    public void Unknown_cpu_count_never_fails_when_the_value_was_not_collected()
    {
        // 采集器写的是 identity.cpu_count 为空，规则路径是 identity.cpus[0].count：必须归一命中
        var baseline = TestSnapshots.P0();
        var actual = baseline with
        {
            Identity = baseline.Identity with { Cpus = Array.Empty<CpuInfo>() },
            Meta = baseline.Meta with { Unknowns = ["identity.cpu_count 为空"] },
        };

        var report = RuleEvaluator.Evaluate(actual, baseline, DefaultRules);

        Assert.NotEqual(Verdict.Fail, report.Overall);
        Assert.Equal(RuleStatus.Unverified, Result(report, "r1.identity.cpu_count").Status);
    }

    [Fact]
    public void Unknown_cpu_count_on_both_sides_never_passes()
    {
        var p0 = TestSnapshots.P0();
        var blind = p0 with
        {
            Identity = p0.Identity with { Cpus = Array.Empty<CpuInfo>() },
            Meta = p0.Meta with { Unknowns = ["identity.cpu_count 为空"] },
        };

        var report = RuleEvaluator.Evaluate(blind, blind, DefaultRules);

        Assert.NotEqual(Verdict.Pass, report.Overall);
    }

    [Fact]
    public void Missing_nic_fails_when_the_baseline_has_one()
    {
        // 基线有网卡、当前一张都没有：这是"网卡全丢"，不是"固件不报这一项"
        var baseline = TestSnapshots.P0();
        var actual = baseline with
        {
            Identity = baseline.Identity with { Nics = Array.Empty<NicInfo>() },
        };

        var report = RuleEvaluator.Evaluate(actual, baseline, DefaultRules);

        Assert.Equal(RuleStatus.Fail, Result(report, "r1.identity.nic").Status);
        Assert.Equal(Verdict.Fail, report.Overall);
    }

    [Fact]
    public void Default_rule_paths_are_root_relative_flat_keys()
    {
        // 规则路径必须是根相对扁平键（bios.boot_mode），不是 DiffItem 的域内路径（boot_mode）
        var rich = TestSnapshots.P0() with
        {
            Raid = TestSnapshots.RaidWithOneVd(),
            Bmc = TestSnapshots.P0().Bmc with
            {
                Services = new Dictionary<string, bool>
                {
                    ["ssh"] = true,
                    ["https"] = true,
                    ["ipmi"] = true,
                    ["snmp"] = false,
                },
            },
        };
        var flat = SnapshotFlattener.Flatten(rich);

        foreach (var rule in DefaultRules.Rules)
        {
            if (rule.Path.StartsWith("os.", StringComparison.Ordinal))
            {
                continue; // M1 不采 OS 域
            }

            var path = rule.Path.Replace("[*]", "[0]", StringComparison.Ordinal);
            Assert.True(
                flat.Keys.Any(key =>
                    key.Equals(path, StringComparison.Ordinal) ||
                    key.StartsWith(path + ".", StringComparison.Ordinal) ||
                    key.StartsWith(path + "[", StringComparison.Ordinal)),
                $"{rule.Id} 的路径 {rule.Path} 不是根相对扁平键");
        }
    }

    [Fact]
    public void Changed_bios_attributes_are_fail()
    {
        // bios.attributes 是 R3 的覆盖点：属性值变了必须 FAIL，不能只在差异表里躺着
        var baseline = TestSnapshots.P0();
        var actual = baseline with
        {
            Bios = baseline.Bios with
            {
                Attributes = new Dictionary<string, string>
                {
                    ["BootMode"] = "UEFI",
                    ["SecureBoot"] = "Enabled",
                },
            },
        };

        var report = RuleEvaluator.Evaluate(actual, baseline, DefaultRules);

        Assert.Equal(RuleStatus.Fail, Result(report, "r3.bios.attributes").Status);
        Assert.Equal(Verdict.Fail, report.Overall);
    }

    [Fact]
    public void Changed_boot_order_is_note_not_fail()
    {
        // 启动顺序重排可能是合法的：只记备注（不给 PASS），也不判 FAIL
        var baseline = TestSnapshots.P0();
        var actual = baseline with { Boot = baseline.Boot with { Order = ["hdd.1", "nic.1"] } };

        var report = RuleEvaluator.Evaluate(actual, baseline, DefaultRules);

        Assert.Equal(RuleStatus.Note, Result(report, "r3.boot.order").Status);
        Assert.Equal(Verdict.PassWithNotes, report.Overall);
    }

    [Fact]
    public void Changed_raid_vd_level_is_fail()
    {
        // RAID 拓扑（逻辑盘级别）必须与基线一致，不能因为"VD 数量没变"就放过
        var baseline = TestSnapshots.P0() with { Raid = TestSnapshots.RaidWithOneVd() };
        var actual = baseline with
        {
            Raid = new RaidSection([
                new RaidController(
                    0,
                    "H3C RAID PM8204",
                    [new VirtualDrive("vd0", "RAID5", [0, 1])],
                    [new PhysicalDrive(0, "Online"), new PhysicalDrive(1, "Online")],
                    HasForeign: true),
            ]),
        };

        var report = RuleEvaluator.Evaluate(actual, baseline, DefaultRules);

        Assert.Equal(RuleStatus.Fail, Result(report, "r3.raid.vds_level").Status);
        Assert.Equal(Verdict.Fail, report.Overall);
    }

    [Fact]
    public void Identical_snapshot_still_passes_with_the_extra_r3_rules()
    {
        // 新增 R3 规则后，一致快照仍必须是 PASS：不能被新的 onMissing 或 Note 挤成 PassWithNotes
        var controller = new RaidController(0, "H3C RAID PM8204", [], [], HasForeign: false);
        var snapshot = TestSnapshots.P0() with { Raid = new RaidSection([controller]) };

        var report = RuleEvaluator.Evaluate(snapshot, snapshot, DefaultRules);

        Assert.Equal(RuleStatus.Pass, Result(report, "r3.bios.attributes").Status);
        Assert.Equal(RuleStatus.Pass, Result(report, "r3.boot.order").Status);
        // 没有逻辑盘：这条"不适用"，同样不能把 PASS 挤成 PassWithNotes
        Assert.Equal(RuleStatus.Na, Result(report, "r3.raid.vds_level").Status);
        Assert.Equal(Verdict.Pass, report.Overall);
    }

    [Fact]
    public void Rule_class_expected_and_message_reach_the_verdict()
    {
        // 报告要显示规则作者写的说明，不能让报告层按 id 前缀猜
        var report = RuleEvaluator.Evaluate(TestSnapshots.P0(), TestSnapshots.P0(), DefaultRules);

        var secureBoot = Result(report, "r3.bios.secure_boot");
        Assert.Equal("R3", secureBoot.RuleClass);
        Assert.Contains("安全启动", secureBoot.RuleMessage, StringComparison.Ordinal);

        var noVd = Result(report, "r2.raid.no-vd");
        Assert.Equal("R2", noVd.RuleClass);
        Assert.Equal("0", noVd.RuleExpected);
    }

    [Fact]
    public void Baseline_unknown_makes_the_rule_unverified_not_failed()
    {
        // 基线本身没采到 CPU 核数：不能拿"当前有值"去和"基线没采到"比出 FAIL
        var baseline = TestSnapshots.P0();
        var blindBaseline = baseline with
        {
            Identity = baseline.Identity with { Cpus = [] },
            Meta = baseline.Meta with { Unknowns = ["identity.cpu_count 为空"] },
        };
        var actual = baseline with
        {
            Meta = baseline.Meta with { SnapshotId = "snap-p3", Stage = "P3" },
        };

        var report = RuleEvaluator.Evaluate(actual, blindBaseline, DefaultRules);

        var verdict = Result(report, "r1.identity.cpu_count");
        Assert.Equal(RuleStatus.Unverified, verdict.Status);
        Assert.Contains("基线没有采到这项，无法比较", verdict.Message, StringComparison.Ordinal);
        Assert.Equal(Verdict.Unverified, report.Overall);
    }

    [Fact]
    public void Baseline_unknown_domain_makes_the_rule_unverified()
    {
        // 基线整域没采到（如 BMC 账号表 403）同样不能判 FAIL
        var baseline = TestSnapshots.P0();
        var blindBaseline = baseline with
        {
            Bmc = EmptyBmc(),
            Meta = baseline.Meta with { Unknowns = ["bmc.users 不可读：HTTP 403"] },
        };

        var report = RuleEvaluator.Evaluate(baseline, blindBaseline, DefaultRules);

        Assert.Equal(RuleStatus.Unverified, Result(report, "r3.bmc.users").Status);
        Assert.NotEqual(Verdict.Fail, report.Overall);
    }

    [Fact]
    public void Empty_rule_file_is_rejected()
    {
        // 空规则文件不能当成"没有规则 = 通过"
        var ex = Assert.Throws<InvalidDataException>(() => RuleSet.Parse("""{"version":1,"rules":[]}"""));

        Assert.Contains("没有任何规则", ex.Message, StringComparison.Ordinal);
    }

    [Fact]
    public void No_rules_at_all_is_unverified_not_pass()
    {
        var report = RuleEvaluator.Evaluate(TestSnapshots.P0(), TestSnapshots.P0(), new RuleSet([]));

        Assert.Empty(report.Results);
        Assert.Equal(Verdict.Unverified, report.Overall);
    }

    [Fact]
    public void Boot_order_attributes_are_excluded_from_bios_attributes()
    {
        // H3C 的启动顺序存在 BIOS 属性 BootOrder1..N 里：只改这两项不许把 r3.bios.attributes 判成 FAIL，
        // 否则 r3.boot.order 的 onFail=Note 会被全等规则吞掉
        var baseline = WithBootOrderAttributes("nic.1", "hdd.1");
        var actual = baseline with
        {
            Bios = baseline.Bios with { Attributes = BootOrderAttributes("hdd.1", "nic.1") },
        };

        var report = RuleEvaluator.Evaluate(actual, baseline, DefaultRules);

        Assert.Equal(RuleStatus.Pass, Result(report, "r3.bios.attributes").Status);
        Assert.NotEqual(Verdict.Fail, report.Overall);
    }

    [Fact]
    public void Boot_order_reorder_is_note_when_attributes_and_order_both_move()
    {
        // 真机形态：BootOrder1..N 与 boot.order 一起变 → 只有 Note，最多 PassWithNotes
        var baseline = WithBootOrderAttributes("nic.1", "hdd.1");
        var actual = baseline with
        {
            Bios = baseline.Bios with { Attributes = BootOrderAttributes("hdd.1", "nic.1") },
            Boot = baseline.Boot with { Order = ["hdd.1", "nic.1"] },
        };

        var report = RuleEvaluator.Evaluate(actual, baseline, DefaultRules);

        Assert.Equal(RuleStatus.Pass, Result(report, "r3.bios.attributes").Status);
        Assert.Equal(RuleStatus.Note, Result(report, "r3.boot.order").Status);
        Assert.Equal(Verdict.PassWithNotes, report.Overall);
    }

    [Fact]
    public void Identical_snapshot_with_boot_order_attributes_still_passes()
    {
        // 一致快照（含 BootOrder* 属性）仍必须是 PASS：排除机制不能把两列表都变成"不适用"以外的结论
        var snapshot = WithBootOrderAttributes("nic.1", "hdd.1");

        var report = RuleEvaluator.Evaluate(snapshot, snapshot, DefaultRules);

        Assert.Equal(RuleStatus.Pass, Result(report, "r3.bios.attributes").Status);
        Assert.Equal(Verdict.Pass, report.Overall);
    }

    [Fact]
    public void Exclude_list_only_skips_matching_attribute_keys()
    {
        // 排除表只跳 BootOrder*：其它属性变了照样 FAIL
        var baseline = WithBootOrderAttributes("nic.1", "hdd.1");
        var attributes = BootOrderAttributes("nic.1", "hdd.1");
        attributes["SecureBoot"] = "Enabled";
        var actual = baseline with { Bios = baseline.Bios with { Attributes = attributes } };

        var report = RuleEvaluator.Evaluate(actual, baseline, DefaultRules);

        Assert.Equal(RuleStatus.Fail, Result(report, "r3.bios.attributes").Status);
        Assert.Equal(Verdict.Fail, report.Overall);
    }

    [Fact]
    public void Rule_file_is_loaded_from_the_build_output()
    {
        var rules = DefaultRules;

        Assert.NotEmpty(rules.Rules);
        Assert.Contains(rules.Rules, rule => rule.Class == "R1");
        Assert.Contains(rules.Rules, rule => rule.Class == "R2");
        Assert.Contains(rules.Rules, rule => rule.Class == "R3");
        Assert.All(rules.Rules, rule => Assert.True(rule.Id.Length > 0 && rule.Path.Length > 0));
        Assert.All(rules.Rules, rule => Assert.True(
            rule.OnMissing is RuleStatus.Fail or RuleStatus.Note or RuleStatus.Na));

        // 启动顺序存在 BIOS 属性 BootOrder1..N：这条规则必须排除它们，否则重排会被判 FAIL
        var attributes = rules.Rules.Single(rule => rule.Id == "r3.bios.attributes");
        Assert.Equal(["BootOrder*"], attributes.Exclude ?? []);
    }
}
