using BarcodeScanGui.Core.Export;

namespace BarcodeScanGui.Tests.Export;

public class ExportSettleTests
{
    [Fact]
    public async Task WaitAsync_StableCounts_ReturnsAfterSettleWindow()
    {
        var idleCalls = 0;

        await ExportSettle.WaitAsync(
            _ =>
            {
                idleCalls++;
                return Task.CompletedTask;
            },
            () => 3,
            () => 0,
            () => 0,
            TimeSpan.FromMilliseconds(10),
            CancellationToken.None);

        Assert.Equal(1, idleCalls);
    }

    [Fact]
    public async Task WaitAsync_UploadLandsDuringSettleWindow_KeepsWaiting()
    {
        var uploaded = 0;
        var idleCalls = 0;

        var lateUpload = Task.Run(async () =>
        {
            await Task.Delay(20);
            uploaded = 1;
        });

        await ExportSettle.WaitAsync(
            _ =>
            {
                idleCalls++;
                return Task.CompletedTask;
            },
            () => uploaded,
            () => 0,
            () => 0,
            TimeSpan.FromMilliseconds(100),
            CancellationToken.None);

        await lateUpload;
        Assert.Equal(1, uploaded);
        Assert.True(idleCalls >= 2, "上传在静默窗口内落盘时必须再等一轮");
    }

    [Fact]
    public async Task WaitAsync_RecognitionStillInFlight_KeepsWaiting()
    {
        var inFlightReads = 0;
        var idleCalls = 0;

        await ExportSettle.WaitAsync(
            _ =>
            {
                idleCalls++;
                return Task.CompletedTask;
            },
            () => 2,
            () =>
            {
                inFlightReads++;
                return inFlightReads < 3 ? 1 : 0;
            },
            () => 0,
            TimeSpan.FromMilliseconds(5),
            CancellationToken.None);

        Assert.Equal(3, idleCalls);
    }

    [Fact]
    public async Task WaitAsync_ActiveRequestStillTransferring_KeepsWaiting()
    {
        var activeReads = 0;
        var idleCalls = 0;

        await ExportSettle.WaitAsync(
            _ =>
            {
                idleCalls++;
                return Task.CompletedTask;
            },
            () => 1,
            () => 0,
            () => Interlocked.Increment(ref activeReads) <= 3 ? 1 : 0,
            TimeSpan.FromMilliseconds(5),
            CancellationToken.None);

        // 慢速上传（已落盘计数一直不变）仍处于在途时不能放行。
        Assert.True(idleCalls >= 2, "在途 HTTP 请求未结束时必须继续等");
    }

    [Fact]
    public async Task WaitAsync_ZeroWindow_StillChecksOnce()
    {
        var idleCalls = 0;
        var uploadedReads = 0;
        var inFlightReads = 0;
        var activeReads = 0;

        await ExportSettle.WaitAsync(
            _ =>
            {
                idleCalls++;
                return Task.CompletedTask;
            },
            () =>
            {
                uploadedReads++;
                return 2;
            },
            () =>
            {
                inFlightReads++;
                return 0;
            },
            () =>
            {
                activeReads++;
                return 0;
            },
            TimeSpan.Zero,
            CancellationToken.None);

        // 零静默窗口也不能跳过采样：窗口前后各读一次上传计数与在途请求，识别空闲只等一次。
        Assert.Equal(1, idleCalls);
        Assert.Equal(2, uploadedReads);
        Assert.Equal(2, activeReads);
        Assert.Equal(1, inFlightReads);
    }

    [Fact]
    public async Task WaitAsync_Cancelled_Throws()
    {
        using var cts = new CancellationTokenSource();
        cts.Cancel();

        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => ExportSettle.WaitAsync(
            _ => Task.CompletedTask,
            () => 0,
            () => 0,
            () => 0,
            TimeSpan.Zero,
            cts.Token));
    }

    [Fact]
    public async Task WaitAsync_NullDelegates_Throw()
    {
        await Assert.ThrowsAsync<ArgumentNullException>(() => ExportSettle.WaitAsync(
            null!,
            () => 0,
            () => 0,
            () => 0,
            TimeSpan.Zero,
            CancellationToken.None));

        await Assert.ThrowsAsync<ArgumentNullException>(() => ExportSettle.WaitAsync(
            _ => Task.CompletedTask,
            () => 0,
            () => 0,
            null!,
            TimeSpan.Zero,
            CancellationToken.None));
    }
}
