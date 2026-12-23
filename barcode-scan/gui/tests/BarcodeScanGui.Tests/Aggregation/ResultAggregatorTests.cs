using BarcodeScanGui.Core.Aggregation;
using BarcodeScanGui.Core.Models;
using BarcodeScanGui.Core.Scanning;

namespace BarcodeScanGui.Tests.Aggregation;

public class ResultAggregatorTests
{
    private static BarcodeHit Hit(string text, int indexInImage = 0, string format = "QR_CODE") =>
        new(text, format, indexInImage, 0, 0, 0, 0);

    private static ScanResult Ok(string imageName, int uploadOrder, params BarcodeHit[] hits) =>
        new(imageName, uploadOrder, ScanStatus.Ok, hits, null, 10);

    private static ScanResult Failed(string imageName, int uploadOrder, ScanStatus status, string? errorMessage = null) =>
        new(imageName, uploadOrder, status, Array.Empty<BarcodeHit>(), errorMessage, 5);

    [Fact]
    public void Aggregate_Deduplicate_TwoImagesWithSameText_MergesIntoOneRow()
    {
        var results = new List<ScanResult>
        {
            Ok("a.jpg", 1, Hit("6901234567890")),
            Ok("b.jpg", 2, Hit("6901234567890")),
        };

        var rows = ResultAggregator.Aggregate(results, DedupMode.Deduplicate);

        var row = Assert.Single(rows);
        Assert.Equal(1, row.Seq);
        Assert.Equal("6901234567890", row.Text);
        Assert.Equal("QR_CODE", row.Format);
        Assert.Equal("a.jpg；b.jpg", row.SourceImages);
        Assert.Equal(0, row.IndexInImage);
        Assert.Equal("已识别", row.Status);
        Assert.Equal(2, row.Occurrences);
    }

    [Fact]
    public void Aggregate_KeepAll_SameTextInTwoImages_ProducesTwoRows()
    {
        var results = new List<ScanResult>
        {
            Ok("a.jpg", 1, Hit("6901234567890")),
            Ok("b.jpg", 2, Hit("6901234567890")),
        };

        var rows = ResultAggregator.Aggregate(results, DedupMode.KeepAll);

        Assert.Equal(2, rows.Count);
        Assert.Equal(1, rows[0].Seq);
        Assert.Equal("a.jpg", rows[0].SourceImages);
        Assert.Equal(1, rows[0].Occurrences);
        Assert.Equal(2, rows[1].Seq);
        Assert.Equal("b.jpg", rows[1].SourceImages);
        Assert.Equal(1, rows[1].Occurrences);
    }

    [Fact]
    public void Aggregate_ReversedUploadOrder_OutputFollowsUploadOrder()
    {
        var results = new List<ScanResult>
        {
            Ok("b.jpg", 2, Hit("second")),
            Ok("a.jpg", 1, Hit("first")),
        };

        var rows = ResultAggregator.Aggregate(results, DedupMode.Deduplicate);

        Assert.Equal(2, rows.Count);
        Assert.Equal(1, rows[0].Seq);
        Assert.Equal("first", rows[0].Text);
        Assert.Equal("a.jpg", rows[0].SourceImages);
        Assert.Equal(2, rows[1].Seq);
        Assert.Equal("second", rows[1].Text);
        Assert.Equal("b.jpg", rows[1].SourceImages);
    }

    [Fact]
    public void Aggregate_SameUploadOrder_OutputOrdersByIndexInImage()
    {
        var results = new List<ScanResult>
        {
            Ok("a.jpg", 1, Hit("higher-index", 5)),
            Ok("b.jpg", 1, Hit("lower-index", 1)),
        };

        var rows = ResultAggregator.Aggregate(results, DedupMode.KeepAll);

        Assert.Equal(2, rows.Count);
        Assert.Equal("lower-index", rows[0].Text);
        Assert.Equal("higher-index", rows[1].Text);
        Assert.Equal(new[] { 1, 2 }, rows.Select(r => r.Seq));
    }

    [Fact]
    public void Aggregate_Deduplicate_SameTextTwiceInOneImage_CountsTwiceButListsImageOnce()
    {
        var results = new List<ScanResult>
        {
            Ok("a.jpg", 1, Hit("dup", 1), Hit("dup", 0)),
        };

        var rows = ResultAggregator.Aggregate(results, DedupMode.Deduplicate);

        var row = Assert.Single(rows);
        Assert.Equal("a.jpg", row.SourceImages);
        Assert.Equal(2, row.Occurrences);
        Assert.Equal(0, row.IndexInImage);
    }

    [Fact]
    public void Aggregate_Deduplicate_UsesFirstOccurrenceIndexAndFormat()
    {
        var results = new List<ScanResult>
        {
            Ok("a.jpg", 1, Hit("shared", 3, "QR_CODE")),
            Ok("b.jpg", 2, Hit("shared", 0, "CODE_128")),
        };

        var rows = ResultAggregator.Aggregate(results, DedupMode.Deduplicate);

        var row = Assert.Single(rows);
        Assert.Equal(3, row.IndexInImage);
        Assert.Equal("QR_CODE", row.Format);
        Assert.Equal("a.jpg；b.jpg", row.SourceImages);
    }

    [Fact]
    public void Aggregate_HitsWithinImage_AreOrderedByIndexInImage()
    {
        var results = new List<ScanResult>
        {
            Ok("a.jpg", 1, Hit("later", 2), Hit("earlier", 0)),
        };

        var rows = ResultAggregator.Aggregate(results, DedupMode.KeepAll);

        Assert.Equal(2, rows.Count);
        Assert.Equal("earlier", rows[0].Text);
        Assert.Equal(1, rows[0].Seq);
        Assert.Equal("later", rows[1].Text);
        Assert.Equal(2, rows[1].Seq);
    }

    [Fact]
    public void Aggregate_UnrecognizedImages_AppendPlaceholderRowsWithContinuousSeq()
    {
        var results = new List<ScanResult>
        {
            Ok("a.jpg", 1, Hit("code-1")),
            Failed("b.jpg", 2, ScanStatus.NoBarcode),
            Failed("c.jpg", 3, ScanStatus.UnsupportedFormat),
            Failed("d.jpg", 4, ScanStatus.DecodeError, "boom-detail"),
            Ok("e.jpg", 5, Hit("code-2")),
        };

        var rows = ResultAggregator.Aggregate(results, DedupMode.Deduplicate);

        Assert.Equal(5, rows.Count);
        Assert.Equal(new[] { 1, 2, 3, 4, 5 }, rows.Select(r => r.Seq));

        AssertPlaceholder(rows[1], "b.jpg", "未识别");
        AssertPlaceholder(rows[2], "c.jpg", "格式不支持");
        AssertPlaceholder(rows[3], "d.jpg", "解码错误");

        Assert.Equal("code-1", rows[0].Text);
        Assert.Equal("code-2", rows[4].Text);
        Assert.Equal("已识别", rows[4].Status);

        Assert.DoesNotContain(rows, r => (r.Text + r.Format + r.SourceImages + r.Status).Contains("boom-detail"));
    }

    [Fact]
    public void Aggregate_UnrecognizedImages_KeepAllMode_AlsoAppendPlaceholderRows()
    {
        var results = new List<ScanResult>
        {
            Failed("only.jpg", 1, ScanStatus.NoBarcode),
        };

        var rows = ResultAggregator.Aggregate(results, DedupMode.KeepAll);

        var row = Assert.Single(rows);
        AssertPlaceholder(row, "only.jpg", "未识别");
        Assert.Equal(1, row.Seq);
    }

    [Fact]
    public void Aggregate_EmptyInput_ReturnsEmptyList()
    {
        var rows = ResultAggregator.Aggregate(Array.Empty<ScanResult>(), DedupMode.Deduplicate);
        Assert.Empty(rows);

        var keepAllRows = ResultAggregator.Aggregate(Array.Empty<ScanResult>(), DedupMode.KeepAll);
        Assert.Empty(keepAllRows);
    }

    private static void AssertPlaceholder(AggregatedRow row, string imageName, string expectedStatus)
    {
        Assert.Equal("—", row.Text);
        Assert.Equal(0, row.IndexInImage);
        Assert.Equal(imageName, row.SourceImages);
        Assert.Equal(expectedStatus, row.Status);
        Assert.Equal(1, row.Occurrences);
    }
}
