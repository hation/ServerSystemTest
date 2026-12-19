using ServerRestore.Core.Model;
using ServerRestore.Core.Store;

namespace ServerRestore.Tests;

/// <summary>
/// "基线 / 当前"配对口径：最新一份是 P0 时不能再拿它去和旧 P0 互比（刚采完基线就显示 Fail 是误导），
/// 应把最新 P0 当基线、当前取最新非 P0；没有非 P0 就是"只有基线、未校验"。
/// </summary>
public sealed class SnapshotPairingTests
{
    private static readonly DateTimeOffset Base = new(2026, 12, 1, 10, 0, 0, TimeSpan.FromHours(8));

    [Fact]
    public void Select_returns_nulls_for_empty_list()
    {
        var pair = SnapshotPairing.Select(Array.Empty<Snapshot>());

        Assert.Null(pair.Baseline);
        Assert.Null(pair.Actual);
    }

    [Fact]
    public void Select_pairs_latest_non_baseline_with_latest_p0()
    {
        var p0 = Snap("P0-a", "P0", Base);
        var p1 = Snap("P1-a", "P1", Base.AddHours(1));

        var pair = SnapshotPairing.Select(new[] { p0, p1 });

        Assert.Equal("P0-a", pair.Baseline!.Meta.SnapshotId);
        Assert.Equal("P1-a", pair.Actual!.Meta.SnapshotId);
    }

    [Fact]
    public void Select_uses_that_baseline_when_latest_is_p0()
    {
        // 刚采完基线：最新一份是 P0，不能与旧 P0 互比（旧口径会给出误导性的 Fail）
        var oldP0 = Snap("P0-old", "P0", Base);
        var newP0 = Snap("P0-new", "P0", Base.AddHours(1));
        var olderP1 = Snap("P1-old", "P1", Base.AddMinutes(30));

        var pair = SnapshotPairing.Select(new[] { oldP0, olderP1, newP0 });

        Assert.Equal("P0-new", pair.Baseline!.Meta.SnapshotId);
        Assert.Equal("P1-old", pair.Actual!.Meta.SnapshotId);
    }

    [Fact]
    public void Select_returns_baseline_only_when_no_non_baseline_snapshot_exists()
    {
        var p0a = Snap("P0-a", "P0", Base);
        var p0b = Snap("P0-b", "P0", Base.AddHours(1));

        var pair = SnapshotPairing.Select(new[] { p0a, p0b });

        Assert.Equal("P0-b", pair.Baseline!.Meta.SnapshotId);
        Assert.Null(pair.Actual);
    }

    [Fact]
    public void Select_keeps_latest_as_actual_when_no_baseline_exists()
    {
        var p1 = Snap("P1-a", "P1", Base);

        var pair = SnapshotPairing.Select(new[] { p1 });

        Assert.Null(pair.Baseline);
        Assert.Equal("P1-a", pair.Actual!.Meta.SnapshotId);
    }

    [Fact]
    public void Select_orders_by_collected_at_not_by_input_order()
    {
        var newestP1 = Snap("P1-new", "P1", Base.AddHours(3));
        var p0 = Snap("P0-a", "P0", Base);
        var olderP1 = Snap("P1-old", "P1", Base.AddHours(1));

        var pair = SnapshotPairing.Select(new[] { newestP1, p0, olderP1 });

        Assert.Equal("P0-a", pair.Baseline!.Meta.SnapshotId);
        Assert.Equal("P1-new", pair.Actual!.Meta.SnapshotId);
    }

    private static Snapshot Snap(string id, string stage, DateTimeOffset collectedAt) =>
        TestSnapshots.P0() with
        {
            Meta = TestSnapshots.P0().Meta with
            {
                SnapshotId = id,
                Stage = stage,
                CollectedAt = collectedAt,
            },
        };
}
