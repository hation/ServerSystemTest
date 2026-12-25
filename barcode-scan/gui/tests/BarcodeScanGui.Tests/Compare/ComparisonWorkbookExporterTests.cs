using System.IO;
using BarcodeScanGui.Core.Compare;
using BarcodeScanGui.Core.Excel;

namespace BarcodeScanGui.Tests.Compare;

public class ComparisonWorkbookExporterTests
{
    private static readonly DateTime SampleTime = new(2026, 12, 25, 10, 30, 0, DateTimeKind.Local);

    private static ComparisonResult Sample() => new(
        ScannerTotal: 3,
        OursTotal: 3,
        MatchedCount: 2,
        MissingInOurs: new[] { new ComparisonItem("GHI789", "Sheet2!B3", Array.Empty<string>()) },
        ExtraInOurs: new[] { new ComparisonItem("ZZZ000", null, new[] { "z.jpg" }) },
        Matched: new[]
        {
            new ComparisonItem("ABC123", "Sheet1!A2", new[] { "a.jpg" }),
            new ComparisonItem("DEF456", "Sheet1!A3", new[] { "b.jpg", "c.jpg" }),
        });

    [Fact]
    public void Export_WritesFourSheetsReadableByXlsxReader()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var path = ComparisonWorkbookExporter.Export(directory, Sample(), "扫描枪.xlsx", SampleTime);

            Assert.Equal(Path.Combine(Path.GetFullPath(directory), "对比结果-20261225-103000.xlsx"), path);
            Assert.True(File.Exists(path));

            var cells = XlsxReader.Read(path);
            Assert.Equal(
                new[] { "汇总", "漏识别", "本工具多出", "已匹配" },
                cells.Select(cell => cell.SheetName).Distinct().ToArray());

            Assert.Equal("3", SummaryValue(cells, "扫描枪条码数"));
            Assert.Equal("66.7%", SummaryValue(cells, "匹配率"));
            Assert.Equal("1", SummaryValue(cells, "漏识别数"));
            Assert.Equal("1", SummaryValue(cells, "本工具多出数"));
            Assert.Equal("2026-12-25 10:30:00", SummaryValue(cells, "对比时间"));
            Assert.Equal("扫描枪.xlsx", SummaryValue(cells, "扫描枪文件名"));

            Assert.Equal(new[] { "码内容", "扫描枪位置", "来源图片" }, HeaderOf(cells, "漏识别"));
            Assert.Equal(new[] { "GHI789", "Sheet2!B3", "—" }, RowOf(cells, "漏识别", 2));
            Assert.Equal(new[] { "ZZZ000", "—", "z.jpg" }, RowOf(cells, "本工具多出", 2));
            Assert.Equal(new[] { "DEF456", "Sheet1!A3", "b.jpg；c.jpg" }, RowOf(cells, "已匹配", 3));
        });
    }

    [Fact]
    public void Export_ZeroScannerTotal_WritesZeroRateAndPlaceholderFileName()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var result = new ComparisonResult(
                0,
                1,
                0,
                Array.Empty<ComparisonItem>(),
                new[] { new ComparisonItem("ZZZ000", null, new[] { "z.jpg" }) },
                Array.Empty<ComparisonItem>());

            var path = ComparisonWorkbookExporter.Export(directory, result, null, SampleTime);
            var cells = XlsxReader.Read(path);

            Assert.Equal("0.0%", SummaryValue(cells, "匹配率"));
            Assert.Equal("（未提供）", SummaryValue(cells, "扫描枪文件名"));
            Assert.Equal(3, cells.Count(cell => cell.SheetName == "漏识别"));
            Assert.Equal(new[] { "ZZZ000", "—", "z.jpg" }, RowOf(cells, "本工具多出", 2));
        });
    }

    [Fact]
    public void Export_TwiceInSameSecond_KeepsFirstFileAndAppendsSuffixTwo()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var first = ComparisonWorkbookExporter.Export(directory, Sample(), "扫描枪.xlsx", SampleTime);
            var second = ComparisonWorkbookExporter.Export(directory, Sample(), "扫描枪.xlsx", SampleTime);

            Assert.Equal(Path.Combine(Path.GetFullPath(directory), "对比结果-20261225-103000.xlsx"), first);
            Assert.Equal(Path.Combine(Path.GetFullPath(directory), "对比结果-20261225-103000-2.xlsx"), second);
            Assert.True(File.Exists(first));
            Assert.True(File.Exists(second));

            var secondCells = XlsxReader.Read(second);
            Assert.Equal(
                new[] { "汇总", "漏识别", "本工具多出", "已匹配" },
                secondCells.Select(cell => cell.SheetName).Distinct().ToArray());
            Assert.Equal("GHI789", RowOf(secondCells, "漏识别", 2)[0]);
        });
    }

    private static string SummaryValue(IReadOnlyList<XlsxCell> cells, string label)
    {
        var row = cells.First(cell =>
            cell.SheetName == ComparisonWorkbookExporter.SummarySheetName && cell.ColumnIndex == 1 && cell.Text == label).RowIndex;
        return cells.First(cell => cell.SheetName == ComparisonWorkbookExporter.SummarySheetName && cell.RowIndex == row && cell.ColumnIndex == 2).Text;
    }

    private static string[] HeaderOf(IReadOnlyList<XlsxCell> cells, string sheetName) =>
        cells.Where(cell => cell.SheetName == sheetName && cell.RowIndex == 1).OrderBy(cell => cell.ColumnIndex).Select(cell => cell.Text).ToArray();

    private static string[] RowOf(IReadOnlyList<XlsxCell> cells, string sheetName, int rowIndex) =>
        cells.Where(cell => cell.SheetName == sheetName && cell.RowIndex == rowIndex).OrderBy(cell => cell.ColumnIndex).Select(cell => cell.Text).ToArray();
}
