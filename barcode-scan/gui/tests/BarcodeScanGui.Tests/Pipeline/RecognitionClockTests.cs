using BarcodeScanGui.Core.Pipeline;

namespace BarcodeScanGui.Tests.Pipeline;

public class RecognitionClockTests
{
    private static readonly TimeSpan UpperBound = TimeSpan.FromSeconds(2);

    [Fact]
    public void NotifyDecodeStarted_Twice_KeepsRunningAndCountsSingleSegment()
    {
        var clock = new RecognitionClock();

        clock.NotifyDecodeStarted();
        Assert.True(clock.IsRunning);

        Thread.Sleep(50);
        var first = clock.Elapsed;
        Assert.True(first >= TimeSpan.FromMilliseconds(40), $"首段累计 {first}");

        // 同一次解码重复通知：不重启、不清零。
        clock.NotifyDecodeStarted();
        Assert.True(clock.IsRunning);
        Assert.True(clock.Elapsed >= first, $"重复通知后累计被清零：{clock.Elapsed} < {first}");

        Thread.Sleep(50);
        clock.NotifyIdle();

        Assert.False(clock.IsRunning);
        Assert.True(clock.Elapsed >= TimeSpan.FromMilliseconds(80), $"单段累计 {clock.Elapsed}");
        Assert.True(clock.Elapsed < UpperBound, $"单段累计异常放大 {clock.Elapsed}");
    }

    [Fact]
    public void NotifyIdle_WithoutStart_IsNoOp()
    {
        var clock = new RecognitionClock();

        clock.NotifyIdle();
        clock.NotifyIdle();
        Assert.False(clock.IsRunning);
        Assert.Equal(TimeSpan.Zero, clock.Elapsed);

        // 未启动的空档不应被计入。
        Thread.Sleep(30);
        Assert.False(clock.IsRunning);
        Assert.Equal(TimeSpan.Zero, clock.Elapsed);
    }

    [Fact]
    public void TwoSegments_AccumulateOnlyRunningSpans()
    {
        var clock = new RecognitionClock();

        clock.NotifyDecodeStarted();
        Thread.Sleep(40);
        clock.NotifyIdle();

        var first = clock.Elapsed;
        Assert.False(clock.IsRunning);
        Assert.True(first >= TimeSpan.FromMilliseconds(30), $"首段累计 {first}");

        // 两段之间的空档（等待下一张上传）保持原值不变。
        Thread.Sleep(60);
        Assert.Equal(first, clock.Elapsed);

        clock.NotifyDecodeStarted();
        Thread.Sleep(40);
        clock.NotifyIdle();

        var total = clock.Elapsed;
        Assert.True(total >= first + TimeSpan.FromMilliseconds(30), $"两段累计 {total}，首段 {first}");
        Assert.True(total >= TimeSpan.FromMilliseconds(60), $"两段累计 {total}");
        Assert.True(total < UpperBound, $"两段累计异常放大 {total}");
    }

    [Fact]
    public void Reset_ClearsElapsedAndStopsTracking()
    {
        var clock = new RecognitionClock();

        clock.NotifyDecodeStarted();
        Thread.Sleep(40);

        // 运行中归零：必须同时停表，否则空档会继续累计。
        clock.Reset();
        Assert.False(clock.IsRunning);
        Assert.Equal(TimeSpan.Zero, clock.Elapsed);

        Thread.Sleep(40);
        Assert.Equal(TimeSpan.Zero, clock.Elapsed);

        // 归零后可重新开始累计。
        clock.NotifyDecodeStarted();
        Thread.Sleep(40);
        clock.NotifyIdle();
        Assert.True(clock.Elapsed >= TimeSpan.FromMilliseconds(30), $"重启后累计 {clock.Elapsed}");
        Assert.True(clock.Elapsed < UpperBound, $"重启后累计异常放大 {clock.Elapsed}");
    }
}
