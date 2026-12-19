using System.IO;
using System.Text.Json;
using ServerRestore.Core.Model;
using ServerRestore.Core.Store;
using ServerRestore.Core.Verify;

namespace ServerRestoreGui;

/// <summary>
/// 机器列表一行：SN 主键、机型、最近基线时间、最近结论，以及"读不了的快照份数"。
/// <para>
/// <see cref="UnreadableCount"/> 是硬要求：<see cref="SnapshotStore.ListBySerial"/> 对损坏/占用文件
/// 静默跳过，界面上必须区分"没采过"与"文件坏了"，否则用户会误判无基线。
/// </para>
/// </summary>
internal sealed record MachineRow(
    string Serial,
    string Model,
    int SnapshotCount,
    int UnreadableCount,
    DateTimeOffset? BaselineAt,
    string VerdictText)
{
    /// <summary>最近基线（P0）采集时间；没有基线时显示 <c>-</c>。</summary>
    public string BaselineText => BaselineAt?.ToString("yyyy-MM-dd HH:mm:ss") ?? "-";

    /// <summary>快照份数；有读不了的文件时一并写出，避免看起来像"没采过"。</summary>
    public string SnapshotText => UnreadableCount > 0
        ? $"{SnapshotCount} 份可读 / 有 {UnreadableCount} 份读不了"
        : $"{SnapshotCount} 份";
}

/// <param name="Rows">机器行（按 SN 排序）。</param>
/// <param name="UnreadableTotal">整库读不了的快照文件总数。</param>
/// <param name="Error">快照库整体读取失败时的原因；正常为 null。</param>
internal sealed record MachineListResult(IReadOnlyList<MachineRow> Rows, int UnreadableTotal, string? Error);

/// <summary>
/// 机器列表装载（纯本地、可脱机）：遍历 <c>&lt;根&gt;/&lt;机型&gt;/&lt;SN&gt;/*.json</c>，
/// 逐份 <see cref="SnapshotStore.Load(string)"/> 读入；读不了的计入 <see cref="MachineRow.UnreadableCount"/>，
/// 不让一条坏文件拖垮整台机器或整套列表。
/// </summary>
internal static class MachineListLoader
{
    /// <summary>基线阶段（与 CLI 的 <c>CommandLine.DefaultStage</c> 一致）：最近结论按"最新快照 vs 最新 P0"算。</summary>
    internal const string BaselineStage = "P0";

    public static MachineListResult Load(string rootDir, RuleSet? rules)
    {
        if (!Directory.Exists(rootDir))
        {
            return new MachineListResult(Array.Empty<MachineRow>(), 0, null);
        }

        var store = new SnapshotStore(rootDir);
        var groups = new Dictionary<string, Group>(StringComparer.OrdinalIgnoreCase);
        try
        {
            foreach (var modelDir in Directory.EnumerateDirectories(rootDir))
            {
                foreach (var serialDir in Directory.EnumerateDirectories(modelDir))
                {
                    var dirName = Path.GetFileName(serialDir);
                    if (!groups.TryGetValue(dirName, out var group))
                    {
                        group = new Group(dirName);
                        groups[dirName] = group;
                    }

                    foreach (var file in Directory.EnumerateFiles(serialDir, "*.json"))
                    {
                        try
                        {
                            group.Snapshots.Add(store.Load(file));
                        }
                        catch (Exception ex) when (IsUnreadable(ex))
                        {
                            group.Unreadable++;
                        }
                    }
                }
            }
        }
        catch (Exception ex) when (IsUnreadable(ex))
        {
            return new MachineListResult(Array.Empty<MachineRow>(), 0, $"快照库读取失败：{ex.Message}");
        }

        var rows = groups.Values
            .Select(group => Build(group, rules))
            .OrderBy(row => row.Serial, StringComparer.OrdinalIgnoreCase)
            .ToList();

        return new MachineListResult(rows, groups.Values.Sum(group => group.Unreadable), null);
    }

    /// <summary>结论的中文文本（列表与状态栏共用，避免两处口径不一致）。</summary>
    public static string VerdictText(Verdict verdict) => verdict switch
    {
        Verdict.Pass => "Pass（与基线一致）",
        Verdict.PassWithNotes => "PassWithNotes（通过·有备注）",
        Verdict.Fail => "Fail（与基线不一致）",
        Verdict.Unverified => "Unverified（未验证/无基线）",
        _ => verdict.ToString(),
    };

    private static MachineRow Build(Group group, RuleSet? rules)
    {
        // 与 SnapshotStore.ListBySerial 同一定序：采集时间 → SnapshotId → 文件路径
        var ordered = group.Snapshots
            .OrderBy(snapshot => snapshot.Meta.CollectedAt)
            .ThenBy(snapshot => snapshot.Meta.SnapshotId, StringComparer.Ordinal)
            .ToList();

        var latest = ordered.Count > 0 ? ordered[^1] : null;
        var serial = FirstNonEmpty(ordered.Select(snapshot => snapshot.Identity.SerialNumber)) ?? group.DirName;
        var model = FirstNonEmpty(ordered.Select(snapshot => snapshot.Identity.Model)) ?? "-";
        var baselineAt = ordered
            .Where(IsBaseline)
            .Select(snapshot => (DateTimeOffset?)snapshot.Meta.CollectedAt)
            .LastOrDefault();

        return new MachineRow(
            serial,
            model,
            ordered.Count,
            group.Unreadable,
            baselineAt,
            VerdictLabel(ordered, latest, rules, group.Unreadable));
    }

    /// <summary>最近结论：最新一份快照 vs 同 SN 最新 P0（排除自己），纯本地求值，不联网。</summary>
    private static string VerdictLabel(
        IReadOnlyList<Snapshot> ordered,
        Snapshot? latest,
        RuleSet? rules,
        int unreadable)
    {
        if (latest is null)
        {
            return unreadable > 0 ? "快照读不了" : "无快照";
        }

        if (rules is null)
        {
            return "规则缺失";
        }

        var baseline = ordered.LastOrDefault(snapshot =>
            IsBaseline(snapshot) &&
            !string.Equals(snapshot.Meta.SnapshotId, latest.Meta.SnapshotId, StringComparison.Ordinal));

        return VerdictText(RuleEvaluator.Evaluate(latest, baseline, rules).Overall);
    }

    private static bool IsBaseline(Snapshot snapshot) =>
        string.Equals(snapshot.Meta.Stage, BaselineStage, StringComparison.OrdinalIgnoreCase);

    private static string? FirstNonEmpty(IEnumerable<string?> values) =>
        values.FirstOrDefault(value => !string.IsNullOrWhiteSpace(value));

    private static bool IsUnreadable(Exception ex) =>
        ex is JsonException or IOException or UnauthorizedAccessException or System.Security.SecurityException;

    /// <summary>同一台机器（同名 SN 目录可能出现在多个机型目录下）跨目录合并。</summary>
    private sealed class Group
    {
        public Group(string dirName) => DirName = dirName;

        /// <summary>目录名（= 净化后的 SN）；快照全部读不了时用它兜底显示。</summary>
        public string DirName { get; }

        public List<Snapshot> Snapshots { get; } = new();

        public int Unreadable { get; set; }
    }
}
