namespace BarcodeScanGui.Core.Export;

/// <summary>
/// 导出前的静默等待：先等在途识别结束，再确认上传计数在静默窗口内不再变化，才算「上传与识别全部结束」。
/// 纯逻辑，可通过委托注入（便于 xUnit 覆盖“导出一刹那又有图片落盘”的场景）。
/// </summary>
public static class ExportSettle
{
    public static readonly TimeSpan DefaultSettleWindow = TimeSpan.FromMilliseconds(400);

    /// <summary>
    /// 反复「等待识别空闲 → 观察静默窗口」直到上传计数稳定且无在途识别；取消令牌用于兜底超时。
    /// </summary>
    public static async Task WaitAsync(
        Func<CancellationToken, Task> waitIdle,
        Func<int> uploadedCount,
        Func<int> inFlightCount,
        TimeSpan settleWindow,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(waitIdle);
        ArgumentNullException.ThrowIfNull(uploadedCount);
        ArgumentNullException.ThrowIfNull(inFlightCount);
        if (settleWindow < TimeSpan.Zero)
        {
            throw new ArgumentOutOfRangeException(nameof(settleWindow), settleWindow, "静默窗口不能为负数。");
        }

        while (true)
        {
            cancellationToken.ThrowIfCancellationRequested();
            await waitIdle(cancellationToken).ConfigureAwait(false);

            var uploaded = uploadedCount();
            if (settleWindow > TimeSpan.Zero)
            {
                await Task.Delay(settleWindow, cancellationToken).ConfigureAwait(false);
            }

            if (inFlightCount() <= 0 && uploadedCount() == uploaded)
            {
                return;
            }
        }
    }
}
