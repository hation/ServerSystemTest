namespace BarcodeScanGui.Core.Export;

/// <summary>
/// 导出前的静默等待：先等在途识别结束，再确认「没有在途 HTTP 上传」且上传计数在静默窗口内不再变化，
/// 才算「上传与识别全部结束」。
/// 纯逻辑，可通过委托注入（便于 xUnit 覆盖“导出一刹那又有图片落盘 / 慢速上传仍在传输”的场景）。
/// </summary>
public static class ExportSettle
{
    public static readonly TimeSpan DefaultSettleWindow = TimeSpan.FromMilliseconds(400);

    /// <summary>
    /// 反复「等待识别空闲 → 观察静默窗口」直到下列条件在窗口内持续成立：
    /// 已落盘计数不变、无在途识别、<paramref name="activeRequestCount"/> 为 0（没有未完成的 HTTP 请求）。
    /// 取消令牌用于兜底超时。
    /// </summary>
    public static async Task WaitAsync(
        Func<CancellationToken, Task> waitIdle,
        Func<int> uploadedCount,
        Func<int> inFlightCount,
        Func<int> activeRequestCount,
        TimeSpan settleWindow,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(waitIdle);
        ArgumentNullException.ThrowIfNull(uploadedCount);
        ArgumentNullException.ThrowIfNull(inFlightCount);
        ArgumentNullException.ThrowIfNull(activeRequestCount);
        if (settleWindow < TimeSpan.Zero)
        {
            throw new ArgumentOutOfRangeException(nameof(settleWindow), settleWindow, "静默窗口不能为负数。");
        }

        while (true)
        {
            cancellationToken.ThrowIfCancellationRequested();
            await waitIdle(cancellationToken).ConfigureAwait(false);

            // 静默窗口前后各采样一次：慢速上传（20MB / Wi-Fi 数秒）在两端都处于“在途”，因此不会被放行。
            var uploaded = uploadedCount();
            var activeBefore = activeRequestCount();
            if (settleWindow > TimeSpan.Zero)
            {
                await Task.Delay(settleWindow, cancellationToken).ConfigureAwait(false);
            }

            if (activeBefore == 0
                && activeRequestCount() == 0
                && inFlightCount() <= 0
                && uploadedCount() == uploaded)
            {
                return;
            }
        }
    }
}
