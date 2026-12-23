using BarcodeScanGui.Core.Export;

namespace BarcodeScanGui.Tests.Export;

public class AutoExportGateTests
{
    private static readonly DateTime T0 = new(2026, 12, 23, 14, 0, 0, DateTimeKind.Local);

    [Fact]
    public void ShouldAutoExport_WaitsFullSixtySecondWindow()
    {
        var gate = new AutoExportGate();
        gate.NotifyUpload(T0);

        Assert.False(gate.ShouldAutoExport(T0.AddSeconds(59)));
        Assert.True(gate.ShouldAutoExport(T0.AddSeconds(60)));
    }

    [Fact]
    public void ShouldAutoExport_NoUploadYet_NeverTriggers()
    {
        var gate = new AutoExportGate();

        Assert.False(gate.ShouldAutoExport(T0.AddMinutes(10)));
    }

    [Fact]
    public void ShouldAutoExport_DisabledSwitch_NeverTriggers()
    {
        var gate = new AutoExportGate { Enabled = false };
        gate.NotifyUpload(T0);

        Assert.False(gate.ShouldAutoExport(T0.AddMinutes(10)));
    }

    [Fact]
    public void NotifyUpload_DebouncesWindowForRapidUploads()
    {
        var gate = new AutoExportGate();

        gate.NotifyUpload(T0);
        gate.NotifyUpload(T0.AddSeconds(30));
        gate.NotifyUpload(T0.AddSeconds(45));

        Assert.False(gate.ShouldAutoExport(T0.AddSeconds(60)));
        Assert.True(gate.ShouldAutoExport(T0.AddSeconds(105)));
    }

    [Fact]
    public void TryBeginExport_ConcurrentClicks_OnlyFirstWins()
    {
        var gate = new AutoExportGate();
        gate.NotifyUpload(T0);

        Assert.True(gate.TryBeginExport(out _));
        Assert.False(gate.TryBeginExport(out _));
        Assert.True(gate.ExportInProgress);
        Assert.False(gate.ShouldAutoExport(T0.AddMinutes(10)));
    }

    [Fact]
    public void EndExport_Success_MarksBatchAsExportedOnlyOnce()
    {
        var gate = new AutoExportGate();
        gate.NotifyUpload(T0);
        Assert.True(gate.TryBeginExport(out var generation));

        gate.EndExport(true, T0.AddSeconds(60), generation);

        Assert.False(gate.ExportInProgress);
        Assert.True(gate.Exported);
        Assert.False(gate.ShouldAutoExport(T0.AddSeconds(300)));

        // 手动导出仍然允许（由界面按钮直接触发），但自动路径不再重复。
        Assert.True(gate.TryBeginExport(out _));
    }

    [Fact]
    public void EndExport_Failure_AllowsRetryAfterNextSilentWindow()
    {
        var gate = new AutoExportGate();
        gate.NotifyUpload(T0);
        Assert.True(gate.TryBeginExport(out var generation));

        gate.EndExport(false, T0.AddSeconds(61), generation);

        Assert.False(gate.Exported);
        Assert.False(gate.ShouldAutoExport(T0.AddSeconds(61)));
        Assert.True(gate.ShouldAutoExport(T0.AddSeconds(121)));
    }

    [Fact]
    public void EndExport_FailureWithoutUploads_DoesNotStartWindow()
    {
        var gate = new AutoExportGate();
        Assert.True(gate.TryBeginExport(out var generation));

        gate.EndExport(false, T0, generation);

        Assert.False(gate.ShouldAutoExport(T0.AddMinutes(10)));
    }

    [Fact]
    public void CancelExport_ReleasesGateWithoutMarkingExported()
    {
        var gate = new AutoExportGate();
        gate.NotifyUpload(T0);
        Assert.True(gate.TryBeginExport(out var generation));

        gate.CancelExport(generation);

        Assert.False(gate.ExportInProgress);
        Assert.False(gate.Exported);
        Assert.True(gate.TryBeginExport(out _));
    }

    [Fact]
    public void ResetBatch_ClearsUploadWindowAndExportedFlag()
    {
        var gate = new AutoExportGate();
        gate.NotifyUpload(T0);
        Assert.True(gate.TryBeginExport(out var generation));
        gate.EndExport(true, T0.AddSeconds(60), generation);

        Assert.True(gate.Exported);
        Assert.NotNull(gate.LastUploadAt);

        gate.ResetBatch();

        Assert.False(gate.Exported);
        Assert.Null(gate.LastUploadAt);
        Assert.False(gate.ExportInProgress);
        Assert.False(gate.ShouldAutoExport(T0.AddMinutes(30)));
    }

    [Fact]
    public void EndExport_SuccessWithStaleGeneration_DoesNotSuppressNewBatch()
    {
        var gate = new AutoExportGate();
        gate.NotifyUpload(T0);
        Assert.True(gate.TryBeginExport(out var staleGeneration));

        // 旧导出还在跑时开了新批次（旧导出的 EndExport 会晚于 ResetBatch 落到闸门上）。
        gate.ResetBatch();
        gate.NotifyUpload(T0.AddMinutes(5));

        gate.EndExport(true, T0.AddMinutes(6), staleGeneration);

        // 新批次不能被旧批次的成功收尾标记为「已导出」，否则自动导出被永久抑制。
        Assert.False(gate.Exported);
        Assert.False(gate.ExportInProgress);
        Assert.True(gate.ShouldAutoExport(T0.AddMinutes(6)));
        Assert.True(gate.TryBeginExport(out var newGeneration));
        Assert.Equal(gate.BatchGeneration, newGeneration);
    }

    [Fact]
    public void EndExport_FailureWithStaleGeneration_DoesNotResetNewBatchWindow()
    {
        var gate = new AutoExportGate();
        gate.NotifyUpload(T0);
        Assert.True(gate.TryBeginExport(out var staleGeneration));

        gate.ResetBatch();
        gate.NotifyUpload(T0.AddMinutes(10));

        gate.EndExport(false, T0.AddMinutes(11), staleGeneration);

        // 新批次的静默窗口必须保持原样（旧批次失败不得把窗口从失败时刻重算）。
        Assert.Equal(T0.AddMinutes(10), gate.LastUploadAt!.Value);
        Assert.False(gate.ShouldAutoExport(T0.AddMinutes(10).AddSeconds(59)));
        Assert.True(gate.ShouldAutoExport(T0.AddMinutes(10).AddSeconds(60)));
    }

    [Fact]
    public void CancelExport_StaleGeneration_DoesNotReleaseNewBatchGate()
    {
        var gate = new AutoExportGate();
        gate.NotifyUpload(T0);
        Assert.True(gate.TryBeginExport(out var staleGeneration));

        gate.ResetBatch();
        Assert.True(gate.TryBeginExport(out _));

        gate.CancelExport(staleGeneration);

        Assert.True(gate.ExportInProgress);
    }

    [Fact]
    public void Constructor_RejectsNonPositiveWindow()
    {
        Assert.Throws<ArgumentOutOfRangeException>(() => new AutoExportGate(TimeSpan.Zero));
        Assert.Throws<ArgumentOutOfRangeException>(() => new AutoExportGate(TimeSpan.FromSeconds(-1)));
    }
}
