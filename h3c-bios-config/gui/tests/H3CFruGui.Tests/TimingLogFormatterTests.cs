using H3CFruGui.Core;

namespace H3CFruGui.Tests;

/// <summary>
/// TimingLogFormatter：把 timer 行格式化为日志行（<c>[耗时] step 117ms</c>）并按已输出条数增量取新行。
/// 纯函数：同一行只输出一次；不参与进度条比例。
/// </summary>
public class TimingLogFormatterTests
{
    [Fact]
    public void Format_ProducesLogLine()
    {
        Assert.Equal("[耗时] http:GET /redfish/v1/ 117ms", TimingLogFormatter.Format(new TimingEntry("http:GET /redfish/v1/", 117)));
    }

    [Fact]
    public void TakeNew_FirstCall_ReturnsAllEntries()
    {
        var entries = new[] { new TimingEntry("login:redfish", 210), new TimingEntry("verify:readback", 80) };

        var (lines, shown) = TimingLogFormatter.TakeNew(entries, 0);

        Assert.Equal(new[] { "[耗时] login:redfish 210ms", "[耗时] verify:readback 80ms" }, lines);
        Assert.Equal(2, shown);
    }

    [Fact]
    public void TakeNew_SameEntries_AreNotPrintedTwice()
    {
        var entries = new[] { new TimingEntry("login:redfish", 210) };
        var (_, shown) = TimingLogFormatter.TakeNew(entries, 0);

        var second = TimingLogFormatter.TakeNew(entries, shown);

        Assert.Empty(second.Lines);
        Assert.Equal(1, second.ShownCount);
    }

    [Fact]
    public void TakeNew_NewEntries_ReturnOnlyTail()
    {
        var entries = new[]
        {
            new TimingEntry("login:redfish", 210),
            new TimingEntry("query:inventory", 320),
            new TimingEntry("verify:readback", 80),
        };

        var (lines, shown) = TimingLogFormatter.TakeNew(entries, 2);

        Assert.Equal(new[] { "[耗时] verify:readback 80ms" }, lines);
        Assert.Equal(3, shown);
    }

    [Fact]
    public void TakeNew_EmptyOrNull_KeepsShownCount()
    {
        // 空表（读盘瞬间 / IO 异常）不得把已输出条数复位为 0，否则下一 tick 会把已有 timer 行重打
        var (nullLines, nullShown) = TimingLogFormatter.TakeNew(null, 4);
        Assert.Empty(nullLines);
        Assert.Equal(4, nullShown);

        var (emptyLines, emptyShown) = TimingLogFormatter.TakeNew(Array.Empty<TimingEntry>(), 3);
        Assert.Empty(emptyLines);
        Assert.Equal(3, emptyShown);
    }

    [Fact]
    public void TakeNew_ShownCountBeyondEntries_ResetsToFileCount()
    {
        var entries = new[] { new TimingEntry("login:redfish", 210) };

        var (lines, shown) = TimingLogFormatter.TakeNew(entries, 99);

        Assert.Empty(lines);
        Assert.Equal(1, shown);
    }
}
