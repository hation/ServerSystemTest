using System.IO;
using BarcodeScanGui.Core.Excel;

namespace BarcodeScanGui.Tests.Compare;

public class XlsxReaderTests
{
    [Fact]
    public void Read_DualSheetWithSharedStrings_ReturnsCellsInWorkbookOrder()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var path = Path.Combine(directory, "scanner.xlsx");
            XlsxFixtureBuilder.CreateWorkbook(
                path,
                ("Sheet1", new[]
                {
                    new[] { "条码", "时间", "备注" },
                    new[] { "WFKD37BE", "2026-12-25 10:00:01", XlsxFixtureBuilder.RichText("一号", "机") },
                    new[] { "H3C-ABC123", "2026-12-25 10:00:02", "" },
                }),
                ("Sheet2", new[]
                {
                    new[] { "条码" },
                    new[] { "XYZ98765" },
                }));

            var cells = XlsxReader.Read(path);

            Assert.Equal(new XlsxCell("Sheet1", "A1", 1, 1, "条码"), cells[0]);
            Assert.Equal("Sheet1", cells[1].SheetName);
            Assert.Equal("B1", cells[1].Address);
            Assert.Equal(8, cells.Count(cell => cell.SheetName == "Sheet1"));
            Assert.Equal(new XlsxCell("Sheet1", "C2", 2, 3, "一号机"), cells.First(cell => cell.Address == "C2"));
            Assert.Equal(new XlsxCell("Sheet2", "A2", 2, 1, "XYZ98765"), cells[^1]);
            Assert.Equal(new[] { "Sheet1", "Sheet2" }, cells.Select(cell => cell.SheetName).Distinct().ToArray());
        });
    }

    [Fact]
    public void Read_XlsxWriterOutput_RoundTripsInlineStrings()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var path = Path.Combine(directory, "export.xlsx");
            XlsxWriter.Write(
                path,
                "扫码结果",
                new[] { new SheetColumn("码内容", 30), new SheetColumn("状态", 12) },
                new IReadOnlyList<string>[] { new[] { "WFKD37BE", "已识别" } });

            var cells = XlsxReader.Read(path);

            Assert.Equal("扫码结果", cells[0].SheetName);
            Assert.Equal(4, cells.Count);
            Assert.Equal(new[] { "码内容", "状态" }, cells.Where(cell => cell.RowIndex == 1).Select(cell => cell.Text).ToArray());
            Assert.Equal("WFKD37BE", cells.First(cell => cell.Address == "A2").Text);
        });
    }

    [Fact]
    public void Read_SharedStringWithPhoneticRun_ExcludesNoteText()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var path = Path.Combine(directory, "phonetic.xlsx");
            XlsxFixtureBuilder.CreateWorkbook(
                path,
                ("Sheet1", new[]
                {
                    new[] { "条码" },
                    new[] { XlsxFixtureBuilder.Phonetic("WFKD37BE", "注音文字") },
                }));

            var cells = XlsxReader.Read(path);

            Assert.Equal("WFKD37BE", cells.First(cell => cell.Address == "A2").Text);
            Assert.DoesNotContain(cells, cell => cell.Text.Contains("注音文字", StringComparison.Ordinal));
        });
    }

    [Fact]
    public void Read_SheetWithoutRelationshipId_ThrowsChineseInvalidDataException()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var path = Path.Combine(directory, "missing-rel.xlsx");
            XlsxFixtureBuilder.CreateWorkbookWithoutSheetRelationshipId(
                path,
                ("Sheet1", new[] { new[] { "条码" }, new[] { "WFKD37BE" } }),
                ("Sheet2", new[] { new[] { "条码" }, new[] { "XYZ98765" } }));

            var error = Assert.Throws<InvalidDataException>(() => XlsxReader.Read(path));

            Assert.Contains("缺少关系定义", error.Message);
            Assert.Contains("Sheet2", error.Message);
        });
    }

    [Fact]
    public void Read_XlsExtension_ThrowsHintToSaveAsXlsx()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var path = Path.Combine(directory, "legacy.xls");
            File.WriteAllText(path, "not really excel");

            var error = Assert.Throws<InvalidDataException>(() => XlsxReader.Read(path));

            Assert.Contains("另存为 .xlsx", error.Message);
            Assert.Contains("legacy.xls", error.Message);
        });
    }

    [Fact]
    public void Read_NonZipContent_ThrowsChineseInvalidDataException()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var path = Path.Combine(directory, "broken.xlsx");
            File.WriteAllText(path, "plain text, not a zip package");

            var error = Assert.Throws<InvalidDataException>(() => XlsxReader.Read(path));

            Assert.Contains("不是有效的 .xlsx", error.Message);
            Assert.Contains("broken.xlsx", error.Message);
        });
    }
}
