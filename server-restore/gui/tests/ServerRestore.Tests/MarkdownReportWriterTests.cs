using ServerRestore.Core.Diff;
using ServerRestore.Core.Model;
using ServerRestore.Core.Report;
using ServerRestore.Core.Verify;

namespace ServerRestore.Tests;

/// <summary>
/// Markdown 验收报告：六节固定（结论 / 阶段执行 / 检查项 / 差异 / 未验证项 / 取证路径），
/// 只产出字符串；表格值必须转义 <c>|</c> 才不破表，空值显示 <c>-</c>；
/// 基线阶段与当前阶段从 <see cref="SnapshotMeta.Stage"/> 直接读（差异引擎已忽略 <c>meta.stage</c>）。
/// </summary>
public class MarkdownReportWriterTests
{
    private static Snapshot P0() => TestSnapshots.P0();

    private static Snapshot Actual(string stage = "P3", string snapshotId = "snap-p3") =>
        TestSnapshots.P0() with
        {
            Meta = TestSnapshots.P0().Meta with
            {
                Stage = stage,
                SnapshotId = snapshotId,
                CollectedAt = new DateTimeOffset(2026, 3, 2, 9, 30, 0, TimeSpan.FromHours(8)),
            },
        };

    private static VerifyReport Report(
        Verdict overall,
        IReadOnlyList<RuleVerdict>? results = null,
        IReadOnlyList<DiffItem>? diffs = null) =>
        new(overall, results ?? [], diffs ?? []);

    [Fact]
    public void Includes_verdict_and_check_table()
    {
        var markdown = MarkdownReportWriter.Write(
            Report(Verdict.Pass, [new RuleVerdict("r1.identity.model", RuleStatus.Pass, null)]),
            Actual(),
            P0());

        Assert.Contains("## 结论", markdown, StringComparison.Ordinal);
        Assert.Contains("Pass（通过）", markdown, StringComparison.Ordinal);
        Assert.Contains("| 规则 | 期望 | 说明 | 实测 | 结果 |", markdown, StringComparison.Ordinal);
        // 标题块必须带机型/SN/基线/执行时间，报告外发后可自证是哪台机器
        Assert.Contains("UniServer R4970 G7", markdown, StringComparison.Ordinal);
        Assert.Contains("210235A1XX", markdown, StringComparison.Ordinal);
        Assert.Contains("| 基线 |", markdown, StringComparison.Ordinal);
        Assert.Contains("执行时间", markdown, StringComparison.Ordinal);

        var withResults = MarkdownReportWriter.Write(
            Report(Verdict.PassWithNotes, [new RuleVerdict("r1.identity.model", RuleStatus.Note, "机型相同但固件版本变了")]),
            Actual(),
            P0());

        Assert.Contains("r1.identity.model", withResults, StringComparison.Ordinal);
        Assert.Contains("机型相同但固件版本变了", withResults, StringComparison.Ordinal);
    }

    [Fact]
    public void Lists_unknowns_section()
    {
        var unknown = "bmc.users 不可读：HTTP 403";
        var actual = Actual() with
        {
            Meta = Actual().Meta with { Unknowns = [unknown] },
        };
        var report = Report(
            Verdict.Unverified,
            [new RuleVerdict("r3.bmc.users", RuleStatus.Unverified, "bmc 域没有采到数据（bmc.users 不可读：HTTP 403）")]);

        var markdown = MarkdownReportWriter.Write(report, actual, P0());

        Assert.Contains("## 未验证项", markdown, StringComparison.Ordinal);
        Assert.Contains(unknown, markdown, StringComparison.Ordinal);
        // 未验证的规则本身也要出现在未验证项里，而不只是 unknowns 原文
        Assert.Contains("r3.bmc.users", markdown, StringComparison.Ordinal);
        Assert.Contains("Unverified", markdown, StringComparison.Ordinal);
    }

    [Fact]
    public void Escapes_pipe_in_values()
    {
        // 值里带 | 不能破表：表格单元里的竖线必须写成 \|
        var report = Report(
            Verdict.Fail,
            [new RuleVerdict("r3.bios.secure_boot", RuleStatus.Fail, "期望 “Enabled|Disabled”，实际 “Disabled”")],
            [new DiffItem("bios", "secure_boot", "Enabled|Disabled", "Disabled", DiffKind.Changed)]);

        var markdown = MarkdownReportWriter.Write(report, Actual(), P0());

        Assert.Contains(@"Enabled\|Disabled", markdown, StringComparison.Ordinal);
        Assert.DoesNotContain("Enabled|Disabled |", markdown, StringComparison.Ordinal);
    }

    [Fact]
    public void Shows_baseline_and_current_stage_labels()
    {
        var markdown = MarkdownReportWriter.Write(Report(Verdict.Pass), Actual(), P0());

        // 差异引擎忽略 meta.stage，两个阶段只能从 Snapshot.Meta.Stage 单独展示
        Assert.Contains("| 基线 | P0 |", markdown, StringComparison.Ordinal);
        Assert.Contains("| 当前 | P3 |", markdown, StringComparison.Ordinal);
    }

    [Fact]
    public void Groups_diffs_by_domain()
    {
        var report = Report(
            Verdict.Fail,
            diffs:
            [
                new DiffItem("bios", "boot_mode", "UEFI", "Legacy", DiffKind.Changed),
                new DiffItem("boot", "mode", "UEFI", "Legacy", DiffKind.Changed),
                new DiffItem("bios", "secure_boot", "Enabled", "Disabled", DiffKind.Changed),
            ]);

        var markdown = MarkdownReportWriter.Write(report, Actual(), P0());

        Assert.Contains("### bios", markdown, StringComparison.Ordinal);
        Assert.Contains("### boot", markdown, StringComparison.Ordinal);
        Assert.Contains("| 路径 | 基线 | 当前 | 类型 |", markdown, StringComparison.Ordinal);
        // 同域的差异聚在同一组里：bios 的第二条不能跑到 boot 分组之后
        Assert.True(
            markdown.IndexOf("secure_boot", StringComparison.Ordinal) <
            markdown.IndexOf("### boot", StringComparison.Ordinal),
            "bios 分组未聚合");
        // 没有数组下标路径时不出现"顺序变化"提示
        Assert.DoesNotContain("也可能是顺序变化", markdown, StringComparison.Ordinal);
    }

    [Fact]
    public void Array_index_diffs_warn_about_order_change()
    {
        var report = Report(
            Verdict.PassWithNotes,
            diffs: [new DiffItem("boot", "order[1]", "hdd.1", "nic.1", DiffKind.Changed)]);

        var markdown = MarkdownReportWriter.Write(report, Actual(), P0());

        Assert.Contains("也可能是顺序变化", markdown, StringComparison.Ordinal);
    }

    [Fact]
    public void Pass_checks_point_to_evidence_for_actual_values()
    {
        // 全绿报告最需要能复核：Pass 且规则无说明时不能只写"一致"，必须指向可取实际值的快照
        var markdown = MarkdownReportWriter.Write(
            Report(Verdict.Pass, [new RuleVerdict("r1.identity.model", RuleStatus.Pass, null)]),
            Actual(),
            P0());

        Assert.Contains("一致（实际值见「取证路径」快照 JSON）", markdown, StringComparison.Ordinal);
        Assert.Contains("本表「期望」取自规则文件的 class / expected", markdown, StringComparison.Ordinal);
    }

    [Fact]
    public void Check_table_uses_rule_class_expected_and_message()
    {
        // 规则表已带 class / expected / message：期望列不能再按 id 前缀猜，规则作者的说明要能显示
        var markdown = MarkdownReportWriter.Write(
            Report(
                Verdict.Pass,
                [
                    new RuleVerdict(
                        "r3.bios.secure_boot",
                        RuleStatus.Pass,
                        null,
                        RuleClass: "R3",
                        RuleMessage: "安全启动必须与 P0 基线一致"),
                    new RuleVerdict("r2.raid.no-vd", RuleStatus.Pass, null, RuleClass: "R2", RuleExpected: "0"),
                ]),
            Actual(),
            P0());

        Assert.Contains("安全启动必须与 P0 基线一致", markdown, StringComparison.Ordinal);
        Assert.Contains("| 与基线一致 |", markdown, StringComparison.Ordinal);
        // 规则给了字面量期望值时直接显示，而不是只写类别要求
        Assert.Contains("expected：0", markdown, StringComparison.Ordinal);
    }

    [Fact]
    public void Default_rules_show_up_in_the_report_with_their_messages()
    {
        // 端到端：规则文件里的说明要真的出现在报告里（RuleSet → RuleEvaluator → 报告）
        var p0 = TestSnapshots.P0();
        var report = RuleEvaluator.Evaluate(p0, p0, RuleSet.LoadDefault());

        var markdown = MarkdownReportWriter.Write(report, p0, p0);

        Assert.Contains("安全启动必须与 P0 基线一致", markdown, StringComparison.Ordinal);
        Assert.Contains("BIOS 属性", markdown, StringComparison.Ordinal);
        Assert.Contains("启动顺序", markdown, StringComparison.Ordinal);
    }

    [Fact]
    public void Multiline_unknown_does_not_break_list()
    {
        // unknowns 来自采集器/异常文本，多行（HTTP 错误体）很常见：折成一行，否则后续行会脱离列表项
        var unknown = "bmc.users 不可读：HTTP 403\n# 不是标题\n> 不是引用";
        var actual = Actual() with
        {
            Meta = Actual().Meta with { Unknowns = [unknown] },
        };

        var markdown = MarkdownReportWriter.Write(Report(Verdict.PassWithNotes), actual, P0());

        Assert.Contains("- bmc.users 不可读：HTTP 403 # 不是标题 > 不是引用", markdown, StringComparison.Ordinal);
        Assert.DoesNotContain("\n# 不是标题", markdown.Replace("\r\n", "\n", StringComparison.Ordinal), StringComparison.Ordinal);
        Assert.DoesNotContain("\n> 不是引用", markdown.Replace("\r\n", "\n", StringComparison.Ordinal), StringComparison.Ordinal);
    }

    [Fact]
    public void Empty_unknowns_lists_none()
    {
        var markdown = MarkdownReportWriter.Write(Report(Verdict.Pass), Actual(), P0());

        var normalized = markdown.Replace("\r\n", "\n", StringComparison.Ordinal);
        Assert.Contains("Meta.Unknowns）**\n\n无。", normalized, StringComparison.Ordinal);
    }

    [Fact]
    public void Empty_diffs_says_no_difference_not_an_empty_table()
    {
        var markdown = MarkdownReportWriter.Write(Report(Verdict.Pass), Actual(), P0());

        Assert.Contains("未发现差异", markdown, StringComparison.Ordinal);
        Assert.DoesNotContain("| 类型 |", markdown, StringComparison.Ordinal);
    }

    [Fact]
    public void Without_baseline_marks_compare_as_not_performed()
    {
        var markdown = MarkdownReportWriter.Write(Report(Verdict.Unverified), Actual(), baseline: null);

        Assert.Contains("无基线", markdown, StringComparison.Ordinal);
        Assert.Contains("未做基线比对", markdown, StringComparison.Ordinal);
        Assert.DoesNotContain("| 类型 |", markdown, StringComparison.Ordinal);
        Assert.DoesNotContain("### ", markdown, StringComparison.Ordinal);
    }

    [Fact]
    public void Marks_fail_and_unverified_prominently()
    {
        var fail = MarkdownReportWriter.Write(Report(Verdict.Fail), Actual(), P0());
        Assert.Contains("**Fail（未通过）**", fail, StringComparison.Ordinal);

        // 未验证 ≠ 通过：采不到数据时必须在结论下方明说，不能让人当成通过
        var unverified = MarkdownReportWriter.Write(Report(Verdict.Unverified), Actual(), P0());
        Assert.Contains("**未验证 ≠ 通过", unverified, StringComparison.Ordinal);
    }
}
