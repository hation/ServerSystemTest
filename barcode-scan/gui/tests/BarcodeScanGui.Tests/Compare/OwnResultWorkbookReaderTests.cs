using System.IO;
using BarcodeScanGui.Core.Compare;
using BarcodeScanGui.Core.Excel;
using BarcodeScanGui.Core.Models;
using BarcodeScanGui.Core.Scanning;

namespace BarcodeScanGui.Tests.Compare;

public class OwnResultWorkbookReaderTests
{
    private static readonly DateTime SampleTime = new(2026, 12, 25, 9, 30, 0, DateTimeKind.Local);

    private static BarcodeHit Hit(string text, int indexInImage = 0) =>
        new(text, "QR_CODE", indexInImage, 0, 0, 0, 0);

    private static ScanResult Ok(string imageName, int uploadOrder, params BarcodeHit[] hits) =>
        new(imageName, uploadOrder, ScanStatus.Ok, hits, null, 10);

    [Fact]
    public void Read_DeduplicateExport_KeepsTextAndImageIndexSuffixInSources()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var results = new List<ScanResult>
            {
                Ok("IMG_4609.jpg", 1, Hit("WFKD37BE", 2)),
                Ok("IMG_4602.jpg", 2, Hit("WFKD37BE", 4)),
                new("bad.jpg", 3, ScanStatus.NoBarcode, Array.Empty<BarcodeHit>(), null, 5),
            };

            var path = ExcelExporter.Export(directory, results, DedupMode.Deduplicate, SampleTime, out var error);

            Assert.Null(error);
            var codes = OwnResultWorkbookReader.Read(path!);

            var code = Assert.Single(codes);
            Assert.Equal("WFKD37BE", code.Text);
            Assert.Equal(new[] { "IMG_4609.jpg#2", "IMG_4602.jpg#4" }, code.Sources);
        });
    }

    [Fact]
    public void Read_TwoSheetsWithHeaders_PicksHeaderFromFirstSheetEvenIfItsRowIsLater()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var path = Path.Combine(directory, "scan-result.xlsx");
            XlsxFixtureBuilder.CreateWorkbook(
                path,
                ("Sheet1", new[]
                {
                    new[] { "", "" },
                    new[] { "序号", "码内容", "来源图片（#图内序号）", "状态" },
                    new[] { "1", "SHEET1CODE", "s1.jpg#3", "已识别" },
                }),
                ("Sheet2", new[]
                {
                    new[] { "序号", "码内容", "来源图片（#图内序号）", "状态" },
                    new[] { "1", "SHEET2CODE", "s2.jpg#1", "已识别" },
                }));

            var codes = OwnResultWorkbookReader.Read(path);

            var code = Assert.Single(codes);
            Assert.Equal("SHEET1CODE", code.Text);
            Assert.Equal(new[] { "s1.jpg#3" }, code.Sources);
        });
    }

    [Fact]
    public void Read_KeepAllExport_ReturnsEveryRecognizedRowWithItsOwnSource()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var results = new List<ScanResult>
            {
                Ok("a.jpg", 1, Hit("AAA111")),
                Ok("b.jpg", 2, Hit("BBB222")),
                new("c.jpg", 3, ScanStatus.DecodeError, Array.Empty<BarcodeHit>(), null, 5),
            };

            var path = ExcelExporter.Export(directory, results, DedupMode.KeepAll, SampleTime, out var error);

            Assert.Null(error);
            var codes = OwnResultWorkbookReader.Read(path!);

            Assert.Equal(2, codes.Count);
            Assert.Equal(new[] { "AAA111", "BBB222" }, codes.Select(code => code.Text).ToArray());
            Assert.Equal(new[] { "a.jpg" }, codes[0].Sources);
            Assert.Equal(new[] { "b.jpg" }, codes[1].Sources);
        });
    }

    [Fact]
    public void Read_WorkbookWithoutTextHeader_ThrowsChineseHint()
    {
        XlsxFixtureBuilder.WithTempDirectory(directory =>
        {
            var path = Path.Combine(directory, "other.xlsx");
            XlsxFixtureBuilder.CreateWorkbook(
                path,
                ("Sheet1", new[]
                {
                    new[] { "编号", "备注" },
                    new[] { "X1", "中文备注" },
                }));

            var error = Assert.Throws<InvalidDataException>(() => OwnResultWorkbookReader.Read(path));

            Assert.Equal("这不是本工具导出的结果文件（未找到『码内容』列）", error.Message);
        });
    }
}
