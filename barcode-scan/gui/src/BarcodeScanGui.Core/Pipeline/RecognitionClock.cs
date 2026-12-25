using System.Diagnostics;

namespace BarcodeScanGui.Core.Pipeline;

/// <summary>
/// 识别用时累加器：只统计从「开始解码」到全部收尾的时段（含每张图的 JPEG 载入与灰度转换），
/// 等待手机上传的空档不计入。
/// 多次 <see cref="NotifyDecodeStarted"/> 只结算一段（幂等），<see cref="NotifyIdle"/> 在未计时时忽略。
/// </summary>
public sealed class RecognitionClock
{
    private readonly Stopwatch _stopwatch = new();
    private readonly object _gate = new();

    /// <summary>累计识别活跃时间；已结束的时段不再变化，运行中按当前时刻结算。</summary>
    public TimeSpan Elapsed
    {
        get
        {
            lock (_gate)
            {
                return _stopwatch.Elapsed;
            }
        }
    }

    public bool IsRunning
    {
        get
        {
            lock (_gate)
            {
                return _stopwatch.IsRunning;
            }
        }
    }

    /// <summary>worker 开始解码时调用；已在计时则忽略，避免同一次解码重复累计。</summary>
    public void NotifyDecodeStarted()
    {
        lock (_gate)
        {
            if (_stopwatch.IsRunning)
            {
                return;
            }

            _stopwatch.Start();
        }
    }

    /// <summary>解码结束、回落到空闲时调用；未在计时则忽略。</summary>
    public void NotifyIdle()
    {
        lock (_gate)
        {
            if (!_stopwatch.IsRunning)
            {
                return;
            }

            _stopwatch.Stop();
        }
    }

    /// <summary>归零。仅测试/诊断用：生产流程不调用（每个会话各持有一个新实例，无需复位）。</summary>
    public void Reset()
    {
        lock (_gate)
        {
            _stopwatch.Reset();
        }
    }
}
