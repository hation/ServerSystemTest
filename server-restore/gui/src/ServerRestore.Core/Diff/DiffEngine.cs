using ServerRestore.Core.Model;

namespace ServerRestore.Core.Diff;

/// <summary>
/// 两份快照的差异引擎：先摊平成路径字典（<see cref="SnapshotFlattener"/>），再逐键比字符串原值。
/// <para>
/// 三条约定：
/// 1. 易变键不参与比较：<c>meta.snapshot_id</c>/<c>stage</c>/<c>collected_at</c>/<c>collector_version</c>/
///    <c>channels_used</c>/<c>warnings</c>。它们每次采集都变（验证固定是"P0 基线 vs 当前阶段"，
///    stage 必然不同），计入差异会淹没真正的变化；
///    而 <c>meta.unknowns</c> <b>不忽略</b>——"哪一项没采到"变了是必须让人看见的差异。
/// 2. 值只按序数比较，不做模糊归一：<c>"1"</c> 与 <c>"1.0"</c> 算差异（类型归一已在采集器完成）。
/// 3. 输出先按域、再按路径（序数）排序，同一输入两次比较给出完全相同的顺序。
/// </para>
/// </summary>
public static class DiffEngine
{
    // 每次采集都会变、且不代表设备状态变化的键；清单类键带下标，按前缀匹配
    private static readonly string[] IgnoredKeys =
    [
        "meta.snapshot_id",
        "meta.stage",
        "meta.collected_at",
        "meta.collector_version",
        "meta.channels_used",
        "meta.warnings"
    ];

    public static IReadOnlyList<DiffItem> Compare(Snapshot baseline, Snapshot actual)
    {
        ArgumentNullException.ThrowIfNull(baseline);
        ArgumentNullException.ThrowIfNull(actual);

        var baselineFlat = SnapshotFlattener.Flatten(baseline);
        var actualFlat = SnapshotFlattener.Flatten(actual);

        // 先按完整键排序：同一域内前缀相同，等价于"先域后路径"的序数排序
        var keys = baselineFlat.Keys
            .Union(actualFlat.Keys, StringComparer.Ordinal)
            .Where(key => !IsIgnored(key))
            .OrderBy(key => key, StringComparer.Ordinal);

        var diffs = new List<DiffItem>();
        foreach (var key in keys)
        {
            var inBaseline = baselineFlat.TryGetValue(key, out var baselineValue);
            var inActual = actualFlat.TryGetValue(key, out var actualValue);

            if (inBaseline && inActual)
            {
                if (!string.Equals(baselineValue, actualValue, StringComparison.Ordinal))
                {
                    diffs.Add(Item(key, baselineValue, actualValue, DiffKind.Changed));
                }

                continue;
            }

            diffs.Add(inBaseline
                ? Item(key, baselineValue, null, DiffKind.MissingInActual)
                : Item(key, null, actualValue, DiffKind.MissingInBaseline));
        }

        return diffs;
    }

    private static bool IsIgnored(string key) => IgnoredKeys.Any(prefix =>
        key.Equals(prefix, StringComparison.Ordinal) ||
        key.StartsWith(prefix + "[", StringComparison.Ordinal));

    private static DiffItem Item(string key, string? baseline, string? actual, DiffKind kind)
    {
        var dot = key.IndexOf('.', StringComparison.Ordinal);
        return dot < 0
            ? new DiffItem(key, string.Empty, baseline, actual, kind)
            : new DiffItem(key[..dot], key[(dot + 1)..], baseline, actual, kind);
    }
}
