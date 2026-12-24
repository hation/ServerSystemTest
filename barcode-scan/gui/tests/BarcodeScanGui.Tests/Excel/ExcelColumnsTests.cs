using BarcodeScanGui.Core.Excel;
using BarcodeScanGui.Core.Models;

namespace BarcodeScanGui.Tests.Excel;

public class ExcelColumnsTests
{
    [Fact]
    public void For_Deduplicate_ReturnsSpecColumnsInOrder()
    {
        var columns = ExcelColumns.For(DedupMode.Deduplicate);

        Assert.Equal(
            new[] { "序号", "码内容", "码类型", "来源图片（#图内序号）", "图内序号", "状态", "出现次数" },
            columns.Select(c => c.Header));
        Assert.Equal(7, columns.Count);
        Assert.All(columns, c => Assert.True(c.Width > 0));
    }

    [Fact]
    public void For_KeepAll_DropsOccurrencesColumnButKeepsSpecOrder()
    {
        var columns = ExcelColumns.For(DedupMode.KeepAll);

        Assert.Equal(
            new[] { "序号", "码内容", "码类型", "来源图片（#图内序号）", "图内序号", "状态" },
            columns.Select(c => c.Header));
        Assert.Equal(6, columns.Count);
    }

    [Fact]
    public void For_ReturnsFreshListEachCall()
    {
        var first = ExcelColumns.For(DedupMode.Deduplicate);
        var second = ExcelColumns.For(DedupMode.Deduplicate);

        Assert.NotSame(first, second);
        Assert.Equal(first.Select(c => c.Header), second.Select(c => c.Header));
    }
}
