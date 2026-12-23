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

        Assert.True(gate.TryBeginExport());
        Assert.False(gate.TryBeginExport());
        Assert.True(gate.ExportInProgress);
        Assert.False(gate.ShouldAutoExport(T0.AddMinutes(10)));
    }

    [Fact]
    public void EndExport_Success_MarksBatchAsExportedOnlyOnce()
    {
        var gate = new AutoExportGate();
        gate.NotifyUpload(T0);
        Assert.True(gate.TryBeginExport());

        gate.EndExport(true, T0.AddSeconds(60));

        Assert.False(gate.ExportInProgress);
        Assert.True(gate.Exported);
        Assert.False(gate.ShouldAutoExport(T0.AddSeconds(300)));

        // 手动导出仍然允许（由界面按钮直接触发），但自动路径不再重复。
        Assert.True(gate.TryBeginExport());
    }

    [Fact]
    public void EndExport_Failure_AllowsRetryAfterNextSilentWindow()
    {
        var gate = new AutoExportGate();
        gate.NotifyUpload(T0);
        Assert.True(gate.TryBeginExport());

        gate.EndExport(false, T0.AddSeconds(61));

        Assert.False(gate.Exported);
        Assert.False(gate.ShouldAutoExport(T0.AddSeconds(61)));
        Assert.True(gate.ShouldAutoExport(T0.AddSeconds(121)));
    }

    [Fact]
    public void EndExport_FailureWithoutUploads_DoesNotStartWindow()
    {
        var gate = new AutoExportGate();
        Assert.True(gate.TryBeginExport());

        gate.EndExport(false, T0);

        Assert.False(gate.ShouldAutoExport(T0.AddMinutes(10)));
    }

    [Fact]
    public void CancelExport_ReleasesGateWithoutMarkingExported()
    {
        var gate = new AutoExportGate();
        gate.NotifyUpload(T0);
        Assert.True(gate.TryBeginExport());

        gate.CancelExport();

        Assert.False(gate.ExportInProgress);
        Assert.False(gate.Exported);
        Assert.True(gate.TryBeginExport());
    }

    [Fact]
    public void ResetBatch_ClearsUploadWindowAndExportedFlag()
    {
        var gate = new AutoExportGate();
        gate.NotifyUpload(T0);
        Assert.True(gate.TryBeginExport());
        gate.EndExport(true, T0.AddSeconds(60));

        Assert.True(gate.Exported);
        Assert.NotNull(gate.LastUploadAt);

        gate.ResetBatch();

        Assert.False(gate.Exported);
        Assert.Null(gate.LastUploadAt);
        Assert.False(gate.ExportInProgress);
        Assert.False(gate.ShouldAutoExport(T0.AddMinutes(30)));
    }

    [Fact]
    public void Constructor_RejectsNonPositiveWindow()
    {
        Assert.Throws<ArgumentOutOfRangeException>(() => new AutoExportGate(TimeSpan.Zero));
        Assert.Throws<ArgumentOutOfRangeException>(() => new AutoExportGate(TimeSpan.FromSeconds(-1)));
    }
}
