using System.IO.Compression;
using BarcodeScanGui.Core.Excel;
using BarcodeScanGui.Core.Models;
using BarcodeScanGui.Core.Scanning;

namespace BarcodeScanGui.Tests.Excel;

public class ExcelExporterTests
{
    private static readonly DateTime SampleTime = new(2026, 12, 23, 16, 20, 30, DateTimeKind.Local);

    private static BarcodeHit Hit(string text, int indexInImage = 0, string format = "QR_CODE") =>
        new(text, format, indexInImage, 0, 0, 0, 0);

    private static ScanResult Ok(string imageName, int uploadOrder, params BarcodeHit[] hits) =>
        new(imageName, uploadOrder, ScanStatus.Ok, hits, null, 10);

    private static ScanResult Failed(string imageName, int uploadOrder, ScanStatus status) =>
        new(imageName, uploadOrder, status, Array.Empty<BarcodeHit>(), null, 5);

    [Fact]
    public void Export_Deduplicate_WritesSpecColumnsAndOccurrences()
    {
        WithTempBatch(batch =>
        {
            var results = new List<ScanResult>
            {
                Ok("IMG_4602.jpg", 2, Hit("WFKD37BE", 4)),
                Ok("IMG_4609.jpg", 1, Hit("WFKD37BE", 2)),
            };

            var path = ExcelExporter.Export(batch, results, DedupMode.Deduplicate, SampleTime, out var error);

            Assert.Null(error);
            Assert.Equal(Path.Combine(batch, "扫码结果-20261223-162030.xlsx"), path);
            Assert.True(File.Exists(path));

            var sheet = ReadEntry(path!, "xl/worksheets/sheet1.xml");
            Assert.Contains("码内容", sheet);
            Assert.Contains("来源图片（#图内序号）", sheet);
            Assert.Contains("出现次数", sheet);
            Assert.Contains("IMG_4609.jpg#2；IMG_4602.jpg#4", sheet);
            Assert.Contains("#2；", sheet);
            Assert.Contains("#4", sheet);
            Assert.Contains("<t>2</t>", sheet);
        });
    }

    [Fact]
    public void Export_Deduplicate_MergedRowNeverRepeatsOneImageWithTwoIndexes()
    {
        WithTempBatch(batch =>
        {
            var results = new List<ScanResult>
            {
                Ok("a.jpg", 1, Hit("shared", 1), Hit("shared", 3)),
                Ok("b.jpg", 2, Hit("shared", 2)),
            };

            var path = ExcelExporter.Export(batch, results, DedupMode.Deduplicate, SampleTime, out var error);

            Assert.Null(error);
            var sheet = ReadEntry(path!, "xl/worksheets/sheet1.xml");
            Assert.Contains("a.jpg#1；b.jpg#2", sheet);
            Assert.DoesNotContain("a.jpg#3", sheet);
        });
    }

    [Fact]
    public void Export_KeepAll_HasNoOccurrencesColumnAndKeepsTwoRows()
    {
        WithTempBatch(batch =>
        {
            var results = new List<ScanResult>
            {
                Ok("a.jpg", 1, Hit("dup", 1)),
                Ok("b.jpg", 2, Hit("dup", 3)),
            };

            var path = ExcelExporter.Export(batch, results, DedupMode.KeepAll, SampleTime, out var error);

            Assert.Null(error);
            var sheet = ReadEntry(path!, "xl/worksheets/sheet1.xml");
            Assert.DoesNotContain("出现次数", sheet);
            Assert.Contains("a.jpg#1", sheet);
            Assert.Contains("b.jpg#3", sheet);
            Assert.Contains("r=\"A3\"", sheet);
        });
    }

    [Fact]
    public void Export_UnrecognizedImage_WritesMarkedPlaceholderRow()
    {
        WithTempBatch(batch =>
        {
            var results = new List<ScanResult>
            {
                Failed("bad.jpg", 1, ScanStatus.NoBarcode),
            };

            var path = ExcelExporter.Export(batch, results, DedupMode.Deduplicate, SampleTime, out var error);

            Assert.Null(error);
            var sheet = ReadEntry(path!, "xl/worksheets/sheet1.xml");
            Assert.Contains("未识别", sheet);
            Assert.Contains("bad.jpg", sheet);
            Assert.DoesNotContain("bad.jpg#", sheet);
        });
    }

    [Fact]
    public void Export_SameTimestamp_OverwritesSingleFileAndLeavesNoTempFile()
    {
        WithTempBatch(batch =>
        {
            var results = new List<ScanResult> { Ok("a.jpg", 1, Hit("first")) };

            var first = ExcelExporter.Export(batch, results, DedupMode.Deduplicate, SampleTime, out _);
            var second = ExcelExporter.Export(
                batch,
                new List<ScanResult> { Ok("a.jpg", 1, Hit("second")) },
                DedupMode.Deduplicate,
                SampleTime,
                out _);

            Assert.Equal(first, second);
            Assert.Single(Directory.GetFiles(batch, "*.xlsx"));
            Assert.Empty(Directory.GetFiles(batch, "*.tmp-*"));
            Assert.Contains("second", ReadEntry(second!, "xl/worksheets/sheet1.xml"));
        });
    }

    [Fact]
    public void Export_EmptyResults_StillWritesHeaderOnlySheet()
    {
        WithTempBatch(batch =>
        {
            var path = ExcelExporter.Export(batch, Array.Empty<ScanResult>(), DedupMode.Deduplicate, SampleTime, out var error);

            Assert.Null(error);
            Assert.True(File.Exists(path));
            Assert.DoesNotContain("r=\"A2\"", ReadEntry(path!, "xl/worksheets/sheet1.xml"));
        });
    }

    [Fact]
    public void Export_UnwritableBatchDirectory_ReturnsErrorWithoutThrowing()
    {
        var directory = Path.Combine(Path.GetTempPath(), "barcode-scan-export-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(directory);
        var blocker = Path.Combine(directory, "blocked");
        File.WriteAllText(blocker, "not-a-directory");

        try
        {
            var path = ExcelExporter.Export(blocker, Array.Empty<ScanResult>(), DedupMode.Deduplicate, out var error);

            Assert.Null(path);
            Assert.NotNull(error);
        }
        finally
        {
            Directory.Delete(directory, recursive: true);
        }
    }

    private static string ReadEntry(string path, string entryName)
    {
        using var archive = ZipFile.OpenRead(path);
        var entry = archive.GetEntry(entryName);
        Assert.NotNull(entry);
        using var reader = new StreamReader(entry!.Open());
        return reader.ReadToEnd();
    }

    private static void WithTempBatch(Action<string> action)
    {
        var directory = Path.Combine(Path.GetTempPath(), "barcode-scan-export-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(directory);
        try
        {
            action(directory);
        }
        finally
        {
            Directory.Delete(directory, recursive: true);
        }
    }
}
