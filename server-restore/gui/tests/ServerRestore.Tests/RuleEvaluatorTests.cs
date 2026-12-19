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
        var rules = new RuleSet([
            new Rule("test.missing", "R3", "bmc.services.snmp", RuleOperator.Equals, null, RuleStatus.Fail, RuleStatus.Note, null),
        ]);

        var report = RuleEvaluator.Evaluate(TestSnapshots.P0(), TestSnapshots.P0(), rules);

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
    public void Os_rules_are_notes_because_m1_does_not_collect_os()
    {
        var osRules = DefaultRules.Rules
            .Where(rule => rule.Path.StartsWith("os.", StringComparison.Ordinal))
            .ToList();

        Assert.NotEmpty(osRules);
        Assert.All(osRules, rule => Assert.Equal(RuleStatus.Note, rule.OnMissing));

        var p0 = TestSnapshots.P0();
        var report = RuleEvaluator.Evaluate(p0, p0, DefaultRules);

        Assert.All(
            report.Results.Where(result => result.RuleId.StartsWith("r2.os.", StringComparison.Ordinal)),
            result => Assert.Equal(RuleStatus.Note, result.Status));
        Assert.NotEqual(Verdict.Fail, report.Overall);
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
    public void Identical_snapshot_has_no_failures()
    {
        var p0 = TestSnapshots.P0();

        var report = RuleEvaluator.Evaluate(p0, p0, DefaultRules);

        Assert.Empty(report.Diffs);
        Assert.DoesNotContain(report.Results, result => result.Status == RuleStatus.Fail);
        // M1 不采 OS 域、且部分 BMC 服务开关可能不被固件报出，所以一致时也只能是"通过但带备注"
        Assert.Equal(Verdict.PassWithNotes, report.Overall);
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
    }
}
