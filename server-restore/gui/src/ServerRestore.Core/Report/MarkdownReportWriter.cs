using System.Globalization;
using System.Text;
using ServerRestore.Core.Diff;
using ServerRestore.Core.Model;
using ServerRestore.Core.Store;
using ServerRestore.Core.Verify;

namespace ServerRestore.Core.Report;

/// <summary>
/// 把一次校验结果写成可外发的 Markdown 报告（纯字符串，不落盘——写哪个文件由调用方决定）。
/// <para>
/// 六节固定：结论（机型/SN/基线/执行时间/四档结论）、阶段执行、检查项表、差异（按域分组）、
/// 未验证项、取证路径。三条硬约定：
/// </para>
/// <para>
/// 1. 阶段从 <see cref="SnapshotMeta.Stage"/> 直接读并单独展示：<see cref="DiffEngine"/> 已忽略
///    <c>meta.stage</c>，只靠差异表看不出"基线是 P0、当前是 P3"；
/// 2. 表格单元里的 <c>|</c> 一律转义成 <c>\|</c>，否则一条带竖线的机型/属性值就把表拆了；
///    空值与空白都显示 <c>-</c>，不留下让人误读的空格；
/// 3. 不编造：本轮只有采集与校验，阶段表就只写这两件事；没有基线时明说"未做基线比对"，
///    而不是给一张空差异表。
/// </para>
/// </summary>
public static class MarkdownReportWriter
{
    private const string Dash = "-";

    /// <summary>没有基线时的统一说法：报告上必须一眼看出"没做基线比对"，不能让人以为"差异为零"。</summary>
    private const string NoBaseline = "无基线（未找到 P0 快照）";

    /// <summary>生成报告正文。只读：不访问设备、不读写文件。</summary>
    public static string Write(VerifyReport report, Snapshot actual, Snapshot? baseline)
    {
        ArgumentNullException.ThrowIfNull(report);
        ArgumentNullException.ThrowIfNull(actual);

        var markdown = new StringBuilder();
        WriteSummary(markdown, report, actual, baseline);
        WriteStages(markdown, actual, baseline);
        WriteChecks(markdown, report);
        WriteDiffs(markdown, report, baseline);
        WriteUnverified(markdown, report, actual, baseline);
        WriteEvidence(markdown, actual, baseline);
        return markdown.ToString();
    }

    private static void WriteSummary(
        StringBuilder markdown,
        VerifyReport report,
        Snapshot actual,
        Snapshot? baseline)
    {
        markdown.AppendLine("# 服务器还原验收报告");
        markdown.AppendLine();
        markdown.AppendLine("## 结论");
        markdown.AppendLine();
        markdown.AppendLine($"结论：**{VerdictText(report.Overall)}**");
        markdown.AppendLine();
        AppendNotice(markdown, report.Overall);
        Table(markdown, 2, "项", "值");
        Row(markdown, "机型", Cell(actual.Identity.Model));
        Row(markdown, "序列号", Cell(actual.Identity.SerialNumber));
        Row(markdown, "基线", baseline is null ? NoBaseline : SnapshotLabel(baseline));
        Row(markdown, "当前阶段", SnapshotLabel(actual));
        Row(markdown, "执行时间", Time(DateTimeOffset.Now));
        markdown.AppendLine();
    }

    /// <summary>
    /// Fail 与 Unverified 各给一行醒目说明：这两档最容易被误读成"跑完了就是好的"，
    /// 所以必须在结论正下方说清"未通过"与"未验证 ≠ 通过"，不留给读者自行推断。
    /// </summary>
    private static void AppendNotice(StringBuilder markdown, Verdict overall)
    {
        var notice = overall switch
        {
            Verdict.Fail => "> **未通过：存在未通过的检查项，本次还原不能判定为完成。**",
            Verdict.Unverified => "> **未验证 ≠ 通过：缺基线或缺数据，不能据此判定还原成功。**",
            _ => null,
        };

        if (notice is null)
        {
            return;
        }

        markdown.AppendLine(notice);
        markdown.AppendLine();
    }

    /// <summary>
    /// 阶段表：基线阶段与当前阶段各自一行。差异引擎忽略 <c>meta.stage</c>，所以这里必须直接读
    /// <see cref="SnapshotMeta.Stage"/>，否则报告上看不出"P0 基线 vs P3 当前"。
    /// </summary>
    private static void WriteStages(StringBuilder markdown, Snapshot actual, Snapshot? baseline)
    {
        markdown.AppendLine("## 阶段执行");
        markdown.AppendLine();
        markdown.AppendLine("本轮为只读校验（M1）：只做了快照采集与规则比对，未执行任何写入设备的还原步骤。");
        markdown.AppendLine();
        Table(markdown, 6, "阶段", "标签", "快照号", "采集时间", "采集器版本", "通道");
        StageRow(markdown, "基线", baseline);
        StageRow(markdown, "当前", actual);
        markdown.AppendLine();
    }

    private static void StageRow(StringBuilder markdown, string label, Snapshot? snapshot)
    {
        if (snapshot is null)
        {
            Row(markdown, label, "无", Dash, Dash, Dash, Dash);
            return;
        }

        var meta = snapshot.Meta;
        Row(
            markdown,
            label,
            Cell(meta.Stage),
            Cell(meta.SnapshotId),
            Time(meta.CollectedAt),
            Cell(meta.CollectorVersion),
            Cell(string.Join("、", meta.ChannelsUsed)));
    }

    private static void WriteChecks(StringBuilder markdown, VerifyReport report)
    {
        markdown.AppendLine("## 检查项");
        markdown.AppendLine();
        if (report.Results.Count == 0)
        {
            markdown.AppendLine("没有可判定的规则。");
            markdown.AppendLine();
            return;
        }

        markdown.AppendLine("本表「期望」取自规则文件的 class / expected，「说明」为规则作者写的约束说明；逐项实际值以差异章与取证快照为准。");
        markdown.AppendLine();
        Table(markdown, 5, "规则", "期望", "说明", "实测", "结果");
        foreach (var result in report.Results)
        {
            Row(
                markdown,
                Cell(result.RuleId),
                Expectation(result),
                Cell(result.RuleMessage),
                Measured(result),
                Cell(result.Status));
        }

        markdown.AppendLine();
    }

    /// <summary>
    /// 差异按域分组：同一个域的差异聚在一起看才有意义（身份变了 vs 启动项重排是两回事）。
    /// 数组按下标比较，涉及下标路径的分组额外提示"也可能是顺序变化"，避免把重排误读成项丢失。
    /// </summary>
    private static void WriteDiffs(StringBuilder markdown, VerifyReport report, Snapshot? baseline)
    {
        markdown.AppendLine("## 差异");
        markdown.AppendLine();
        if (baseline is null)
        {
            markdown.AppendLine($"{NoBaseline}，本轮未做基线比对（不能据此判断还原是否到位）。");
            markdown.AppendLine();
            return;
        }

        if (report.Diffs.Count == 0)
        {
            markdown.AppendLine("未发现差异。");
            markdown.AppendLine();
            return;
        }

        markdown.AppendLine($"共 {report.Diffs.Count.ToString(CultureInfo.InvariantCulture)} 项差异，按域分组：");
        markdown.AppendLine();
        foreach (var group in report.Diffs.GroupBy(diff => diff.Domain, StringComparer.Ordinal))
        {
            markdown.AppendLine($"### {Cell(group.Key)}");
            markdown.AppendLine();
            Table(markdown, 4, "路径", "基线", "当前", "类型");

            var indexed = false;
            foreach (var diff in group)
            {
                indexed |= diff.Path.Contains('[', StringComparison.Ordinal);
                Row(markdown, Cell(diff.Path), Cell(diff.Baseline), Cell(diff.Actual), KindText(diff.Kind));
            }

            markdown.AppendLine();
            if (indexed)
            {
                markdown.AppendLine("> 该域有数组下标路径：数组按下标比较，出现差异也可能是顺序变化，不一定是项丢失或新增。");
                markdown.AppendLine();
            }
        }
    }

    private static void WriteUnverified(
        StringBuilder markdown,
        VerifyReport report,
        Snapshot actual,
        Snapshot? baseline)
    {
        markdown.AppendLine("## 未验证项");
        markdown.AppendLine();
        markdown.AppendLine("**当前快照未采到的项（Meta.Unknowns）**");
        markdown.AppendLine();
        WriteList(markdown, actual.Meta.Unknowns);
        markdown.AppendLine();
        markdown.AppendLine("**基线快照未采到的项（基线本身可能不准，仅作提示）**");
        markdown.AppendLine();
        WriteList(markdown, baseline is null ? [] : baseline.Meta.Unknowns);
        markdown.AppendLine();
        markdown.AppendLine("**未能判定的规则（Unverified / Na）**");
        markdown.AppendLine();

        var unjudged = report.Results
            .Where(result => result.Status is RuleStatus.Unverified or RuleStatus.Na)
            .ToList();
        if (unjudged.Count == 0)
        {
            markdown.AppendLine("无。");
        }
        else
        {
            Table(markdown, 3, "规则", "状态", "说明");
            foreach (var result in unjudged)
            {
                Row(markdown, Cell(result.RuleId), Cell(result.Status), Measured(result));
            }
        }

        markdown.AppendLine();
    }

    /// <summary>
    /// 取证路径：原始快照按 <c>&lt;快照根&gt;\&lt;机型&gt;\&lt;SN&gt;\&lt;阶段&gt;.json</c> 存放
    /// （<see cref="SnapshotStore"/> 的约定），这里按同一规则推算相对路径，方便报告外发后回查原始 JSON。
    /// </summary>
    private static void WriteEvidence(StringBuilder markdown, Snapshot actual, Snapshot? baseline)
    {
        markdown.AppendLine("## 取证路径");
        markdown.AppendLine();
        markdown.AppendLine(
            "原始快照为只读 JSON，按快照库约定 `<快照根>\\<机型>\\<SN>\\<阶段>.json` 存放" +
            "（同名文件自动加序号，不覆盖上一份）：");
        markdown.AppendLine();
        Table(markdown, 4, "快照", "标签", "快照号", "相对路径");
        EvidenceRow(markdown, "基线", baseline);
        EvidenceRow(markdown, "当前", actual);
        markdown.AppendLine();
        markdown.AppendLine("相对路径按机型/序列号与阶段标签推算，实际文件名可能带序号后缀。");
    }

    private static void EvidenceRow(StringBuilder markdown, string label, Snapshot? snapshot)
    {
        if (snapshot is null)
        {
            Row(markdown, label, "无", Dash, Dash);
            return;
        }

        var relative = Path.Combine(
            PathSafe.Sanitize(snapshot.Identity.Model),
            PathSafe.Sanitize(snapshot.Identity.SerialNumber),
            PathSafe.Sanitize(snapshot.Meta.Stage) + ".json");
        Row(markdown, label, Cell(snapshot.Meta.Stage), Cell(snapshot.Meta.SnapshotId), Cell(relative));
    }

    /// <summary>
    /// 列表项：换行折成空格再 Trim。unknowns 是采集器/异常原文（HTTP 错误体常带换行），
    /// 不压平会让后续行脱离列表项，以 <c>#</c>/<c>&gt;</c> 开头的行还会被当成 Markdown 结构。
    /// </summary>
    private static void WriteList(StringBuilder markdown, IReadOnlyList<string> items)
    {
        if (items.Count == 0)
        {
            markdown.AppendLine("无。");
            return;
        }

        foreach (var item in items)
        {
            var text = item.ReplaceLineEndings(" ").Trim();
            markdown.AppendLine($"- {(text.Length == 0 ? Dash : text)}");
        }
    }

    private static void Table(StringBuilder markdown, int columns, params string[] headers)
    {
        Row(markdown, headers);
        markdown.Append("|");
        for (var i = 0; i < columns; i++)
        {
            markdown.Append(" --- |");
        }

        markdown.AppendLine();
    }

    private static void Row(StringBuilder markdown, params string[] cells) =>
        markdown.AppendLine("| " + string.Join(" | ", cells) + " |");

    /// <summary>表格单元：空值显示 <c>-</c>；竖线转义成 <c>\|</c>，换行折成空格，避免破表。</summary>
    private static string Cell(string? value)
    {
        if (string.IsNullOrWhiteSpace(value))
        {
            return Dash;
        }

        return value
            .Replace("\r", " ", StringComparison.Ordinal)
            .Replace("\n", " ", StringComparison.Ordinal)
            .Replace("|", "\\|", StringComparison.Ordinal);
    }

    /// <summary>
    /// 检查项表的"期望"列：优先用规则自带的 <see cref="RuleVerdict.RuleClass"/>（有字面量
    /// <see cref="RuleVerdict.RuleExpected"/> 时一并写出），只有拿不到 class 的旧调用（手工构造的结论）
    /// 才退回按 id 前缀猜；逐项实际值写在"实测"列与差异章。
    /// </summary>
    private static string Expectation(RuleVerdict verdict)
    {
        var text = ClassText(verdict.RuleClass) ?? ClassText(ClassPrefix(verdict.RuleId)) ?? Dash;
        return verdict.RuleExpected is { Length: > 0 } expected
            ? Cell($"{text}（expected：{expected}）")
            : Cell(text);
    }

    /// <summary>规则类别要求的中文说法；<see langword="null"/> 表示不认识该类别。</summary>
    private static string? ClassText(string? ruleClass) => ruleClass?.ToUpperInvariant() switch
    {
        "R1" => "与基线一致（不应变化）",
        "R2" => "归零（清空类）",
        "R3" => "与基线一致",
        "R4" => "允许差异（只记录）",
        _ => null,
    };

    /// <summary>从规则 id 前缀（<c>r1.</c> / <c>r2.</c> …）取类别，仅作为老数据的兜底。</summary>
    private static string? ClassPrefix(string ruleId)
    {
        var dot = ruleId.IndexOf('.', StringComparison.Ordinal);
        return dot < 0 ? ruleId : ruleId[..dot];
    }

    /// <summary>
    /// "实测"列：优先显示规则判定的说明（失败时形如"期望 X，实际 Y"）。判为通过时规则本身不带说明，
    /// 只写"一致"会让最需要外发的全绿报告无法复核，所以必须指向可取实际值的快照。
    /// </summary>
    private static string Measured(RuleVerdict verdict)
    {
        if (!string.IsNullOrWhiteSpace(verdict.Message))
        {
            return Cell(verdict.Message);
        }

        return verdict.Status == RuleStatus.Pass ? "一致（实际值见「取证路径」快照 JSON）" : Dash;
    }

    private static string VerdictText(Verdict verdict) => verdict switch
    {
        Verdict.Pass => "Pass（通过）",
        Verdict.PassWithNotes => "PassWithNotes（通过但带备注）",
        Verdict.Fail => "Fail（未通过）",
        Verdict.Unverified => "Unverified（未验证）",
        _ => verdict.ToString(),
    };

    private static string KindText(DiffKind kind) => kind switch
    {
        DiffKind.Changed => "值变化",
        DiffKind.MissingInActual => "基线有、当前缺失",
        DiffKind.MissingInBaseline => "当前多出",
        _ => kind.ToString(),
    };

    private static string SnapshotLabel(Snapshot snapshot) =>
        $"{Cell(snapshot.Meta.Stage)} / {Cell(snapshot.Meta.SnapshotId)}（采集于 {Time(snapshot.Meta.CollectedAt)}）";

    private static string Time(DateTimeOffset value) =>
        value.ToString("yyyy-MM-dd HH:mm:ss zzz", CultureInfo.InvariantCulture);
}
