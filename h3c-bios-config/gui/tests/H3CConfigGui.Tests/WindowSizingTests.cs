using H3CConfigGui.Core;

namespace H3CConfigGui.Tests;

public class WindowSizingTests
{
    [Fact]
    public void Fit_1080pAt125_HeightClampedToWorkArea()
    {
        // 1536×824 工作区（1080p@125%）→ 高收敛到 824-2×40=744，宽不超上限保持首选
        var (w, h) = WindowSizing.Fit(1100, 920, 1536, 824, 40, 900, 600);
        Assert.Equal(1100, w);
        Assert.Equal(744, h);
        Assert.True(h <= 824 - 2 * 40);
    }

    [Fact]
    public void Fit_LargeWorkArea_KeepsPreferred()
    {
        var (w, h) = WindowSizing.Fit(1100, 920, 3840, 2000, 40, 900, 600);
        Assert.Equal(1100, w);
        Assert.Equal(920, h);
    }

    [Fact]
    public void Fit_TinyWorkArea_NotBelowMinimum()
    {
        // 工作区减去边距后小于最小尺寸 → 退化为最小宽高，不得更小
        var (w, h) = WindowSizing.Fit(1100, 920, 400, 400, 40, 900, 600);
        Assert.Equal(900, w);
        Assert.Equal(600, h);
    }

    [Fact]
    public void Fit_PreferredBelowMinimum_ClampsUp()
    {
        // 首选小于最小 → 向上收敛到最小
        var (w, h) = WindowSizing.Fit(500, 300, 1920, 1040, 40, 900, 600);
        Assert.Equal(900, w);
        Assert.Equal(600, h);
    }

    [Fact]
    public void Fit_AxesIndependent_NoAspectPreservation()
    {
        // 宽很富余、高不足：宽保持首选、仅高压到工作区（验证不是等比缩放）
        var (w, h) = WindowSizing.Fit(2000, 920, 1920, 700, 40, 900, 600);
        Assert.Equal(1840, w); // 1920-2×40
        Assert.Equal(620, h);  // 700-2×40
    }
}
