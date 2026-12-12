namespace H3CConfigGui.Core;

/// <summary>
/// 窗口尺寸收敛：把首选宽高各自独立收敛到 [最小值, 工作区-2×边距]，不做等比缩放。
/// 工作区减去边距后小于最小值时退化为最小值，保证窗口不低于可用下限。
/// </summary>
public static class WindowSizing
{
    /// <summary>默认边距（DIP）：窗口在水平/垂直方向各边预留的量。</summary>
    public const double DefaultMargin = 40d;

    public static (double Width, double Height) Fit(
        double preferredWidth, double preferredHeight,
        double workAreaWidth, double workAreaHeight,
        double margin, double minWidth, double minHeight)
        => (ClampAxis(preferredWidth, workAreaWidth, margin, minWidth),
            ClampAxis(preferredHeight, workAreaHeight, margin, minHeight));

    private static double ClampAxis(double preferred, double workArea, double margin, double minimum)
    {
        var max = Math.Max(minimum, workArea - 2 * margin);
        return Math.Min(Math.Max(preferred, minimum), max);
    }
}
