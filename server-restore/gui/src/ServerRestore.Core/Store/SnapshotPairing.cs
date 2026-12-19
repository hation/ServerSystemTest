using ServerRestore.Core.Model;

namespace ServerRestore.Core.Store;

/// <summary>
/// "基线 / 当前"配对：<see cref="Baseline"/> 为 P0 基线，<see cref="Actual"/> 为要判定的当前快照；
/// 两者都可能为 null（没有基线 / 只有基线还没采过后继快照）。
/// </summary>
public sealed record SnapshotPair(Snapshot? Baseline, Snapshot? Actual);

/// <summary>
/// 从同一台机器的快照列表里挑"基线 vs 当前"，GUI 列表与报告共用同一口径。
/// <para>
/// 硬约定：<b>最新一份是 P0 时，它就是基线</b>，当前快照取"不早于该基线"的最新非 P0；
/// 没有满足条件的非 P0 就返回 <see cref="SnapshotPair.Actual"/> = null（界面显示"只有基线、未校验"）。
/// 否则"刚采完基线"会变成"最新 P0 vs 上一份 P0"的互比，内容一变就显示误导性的 Fail；
/// 早于新基线的旧 P1（改配置之前的状态）同样不能当"当前"，否则重采基线后照样误判。
/// </para>
/// <para>
/// 定序与 <see cref="SnapshotStore.ListBySerial"/> 一致：采集时间 → SnapshotId（序数）→ 输入顺序兜底。
/// </para>
/// </summary>
public static class SnapshotPairing
{
    /// <summary>基线阶段标签（与 CLI 的 <c>CommandLine.DefaultStage</c> 一致）。</summary>
    public const string BaselineStage = "P0";

    public static SnapshotPair Select(IReadOnlyList<Snapshot> snapshots)
    {
        ArgumentNullException.ThrowIfNull(snapshots);

        var ordered = snapshots
            .OrderBy(snapshot => snapshot.Meta.CollectedAt)
            .ThenBy(snapshot => snapshot.Meta.SnapshotId, StringComparer.Ordinal)
            .ToList();
        if (ordered.Count == 0)
        {
            return new SnapshotPair(null, null);
        }

        var latest = ordered[^1];
        if (IsBaseline(latest))
        {
            // 守卫：早于新基线的非 P0 描述的是"改配置之前"的状态（采集基线→校验→改配置→重采基线），
            // 拿它跟新基线比会误判 Fail；只有不早于基线的非 P0 才算"当前"
            var actual = ordered.LastOrDefault(snapshot =>
                !IsBaseline(snapshot) &&
                snapshot.Meta.CollectedAt >= latest.Meta.CollectedAt);
            return new SnapshotPair(latest, actual);
        }

        var baseline = ordered.LastOrDefault(snapshot =>
            IsBaseline(snapshot) &&
            !string.Equals(snapshot.Meta.SnapshotId, latest.Meta.SnapshotId, StringComparison.Ordinal));
        return new SnapshotPair(baseline, latest);
    }

    private static bool IsBaseline(Snapshot snapshot) =>
        string.Equals(snapshot.Meta.Stage, BaselineStage, StringComparison.OrdinalIgnoreCase);
}
