using System;
using System.Collections.Generic;
using BarcodeScanGui.Core.Presentation;
using Xunit;

namespace BarcodeScanGui.Tests.Presentation;

/// <summary>识别情况页（v2 双 Tab）的搜索过滤、分组键与精简汇总。</summary>
public class ScanUiLogicRowViewTests
{
    [Fact]
    public void FilterRows_MatchesCodeContentIgnoringCase()
    {
        var rows = new List<ScanResultRow>
        {
            Row(1, 1, "WFKCXN72", "image001.jpg"),
            Row(2, 1, "SN0001", "image002.jpg"),
        };

        var filtered = ScanUiLogic.FilterRows(rows, "wfk");

        var row = Assert.Single(filtered);
        Assert.Equal("WFKCXN72", row.Text);
        Assert.Equal("image001.jpg", row.SourceImage);
    }

    [Fact]
    public void FilterRows_MatchesSourceImageIgnoringCase()
    {
        var rows = new List<ScanResultRow>
        {
            Row(1, 1, "AA11", "IMG_0001.JPG"),
            Row(2, 1, "BB22", "IMG_0002.JPG"),
        };

        var filtered = ScanUiLogic.FilterRows(rows, "img_0002");

        var row = Assert.Single(filtered);
        Assert.Equal("BB22", row.Text);
        Assert.Equal(2, row.UploadOrder);
    }

    [Fact]
    public void FilterRows_TwoKeywordsHitBothCodeAndImage()
    {
        var rows = new List<ScanResultRow>
        {
            Row(1, 1, "WFKCXN72", "image001.jpg"),
            Row(2, 1, "—", "image002.jpg", "未识别"),
        };

        // "image" 命中所有来源图片；"wfk" 只命中码内容。
        Assert.Equal(2, ScanUiLogic.FilterRows(rows, "image").Count);
        Assert.Equal(1, ScanUiLogic.FilterRows(rows, "WFK").Count);
    }

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    [InlineData(null)]
    public void FilterRows_BlankKeywordKeepsAllRowsUntouched(string? keyword)
    {
        var rows = new List<ScanResultRow>
        {
            Row(1, 1, "AA", "a.jpg"),
            Row(2, 1, "BB", "b.jpg"),
            Row(3, 1, "CC", "c.jpg"),
        };

        var filtered = ScanUiLogic.FilterRows(rows, keyword);

        Assert.Equal(3, filtered.Count);
        Assert.Same(rows, filtered);
    }

    [Fact]
    public void FilterRows_TrimsKeywordBeforeMatching()
    {
        var rows = new List<ScanResultRow> { Row(1, 1, "SN-9001", "image001.jpg") };

        Assert.Single(ScanUiLogic.FilterRows(rows, "  SN-90  "));
    }

    [Fact]
    public void FilterRows_NoMatchOrNullSourceReturnsEmpty()
    {
        var rows = new List<ScanResultRow> { Row(1, 1, "AA", "a.jpg") };

        Assert.Empty(ScanUiLogic.FilterRows(rows, "zzz"));
        Assert.Empty(ScanUiLogic.FilterRows(null, "AA"));
    }

    [Fact]
    public void GroupKey_UsesUploadOrderSoSameImageStaysTogether()
    {
        var first = Row(3, 1, "AA", "image003.jpg");
        var second = Row(3, 2, "BB", "image003.jpg");
        var other = Row(4, 1, "CC", "image004.jpg");

        Assert.Equal(3, ScanUiLogic.GroupKey(first));
        Assert.Equal(3, ScanUiLogic.GroupKey(second));
        Assert.Equal(3, first.GroupKey);
        Assert.NotEqual(ScanUiLogic.GroupKey(first), ScanUiLogic.GroupKey(other));
    }

    [Fact]
    public void GroupKey_IsUploadOrderNotImageName()
    {
        // 同名文件（不同上传次序）必须分到不同组，否则会重新出现「码与来源图片」错位的误读。
        var firstUpload = Row(1, 1, "AA", "image.jpg");
        var secondUpload = Row(2, 1, "BB", "image.jpg");

        Assert.NotEqual(ScanUiLogic.GroupKey(firstUpload), ScanUiLogic.GroupKey(secondUpload));
    }

    [Fact]
    public void Summarize_CountsImagesCodesAndFailures()
    {
        var rows = new List<ScanResultRow>
        {
            Row(1, 1, "WFKCXN72", "image001.jpg"),
            Row(1, 2, "SN0001", "image001.jpg"),
            Row(2, 1, ScanUiLogic.PlaceholderText, "image002.jpg", "未识别"),
            Row(3, 1, "A123", "image003.jpg"),
        };

        var summary = ScanUiLogic.Summarize(rows);

        Assert.Equal(3, summary.UploadedImages);
        Assert.Equal(2, summary.RecognizedImages);
        Assert.Equal(1, summary.UnrecognizedImages);
        Assert.Equal(3, summary.CodeCount);
        Assert.Equal(ScanUiLogic.AverageElapsedPlaceholder, summary.AveragePerImageText);
        Assert.Equal("—", summary.AveragePerImageText);
    }

    [Fact]
    public void Summarize_UsesProvidedAverageTextInsteadOfPlaceholder()
    {
        // 界面把实测解码耗时传进来时，汇总条必须显示真实值而不是占位「—」。
        var rows = new List<ScanResultRow> { Row(1, 1, "AA", "a.jpg") };

        var summary = ScanUiLogic.Summarize(rows, "150 ms");

        Assert.Equal("150 ms", summary.AveragePerImageText);
        Assert.Equal(1, summary.CodeCount);
    }

    [Fact]
    public void Summarize_GroupsSameImageIgnoringCase()
    {
        var rows = new List<ScanResultRow>
        {
            Row(1, 1, "AA", "IMG_1.JPG"),
            Row(1, 2, "BB", "img_1.jpg"),
        };

        var summary = ScanUiLogic.Summarize(rows);

        Assert.Equal(1, summary.UploadedImages);
        Assert.Equal(1, summary.RecognizedImages);
        Assert.Equal(0, summary.UnrecognizedImages);
        Assert.Equal(2, summary.CodeCount);
    }

    [Fact]
    public void Summarize_RealCodeWinsOverPlaceholderOfSameImage()
    {
        // 重新识别后同一张图既有旧的占位行、也有新的真实码：按已识别统计，不重复计入未识别。
        var rows = new List<ScanResultRow>
        {
            Row(1, 1, ScanUiLogic.PlaceholderText, "image001.jpg", "未识别"),
            Row(1, 1, "WFKCXN72", "image001.jpg"),
        };

        var summary = ScanUiLogic.Summarize(rows);

        Assert.Equal(1, summary.UploadedImages);
        Assert.Equal(1, summary.RecognizedImages);
        Assert.Equal(0, summary.UnrecognizedImages);
        Assert.Equal(1, summary.CodeCount);
    }

    [Fact]
    public void Summarize_EmptyOrNullRowsReturnZerosAndPlaceholder()
    {
        var empty = ScanUiLogic.Summarize(Array.Empty<ScanResultRow>());
        Assert.Equal(0, empty.UploadedImages);
        Assert.Equal(0, empty.RecognizedImages);
        Assert.Equal(0, empty.UnrecognizedImages);
        Assert.Equal(0, empty.CodeCount);
        Assert.Equal(ScanUiLogic.AverageElapsedPlaceholder, empty.AveragePerImageText);

        var none = ScanUiLogic.Summarize(null);
        Assert.Equal(0, none.UploadedImages);
        Assert.Equal(ScanUiLogic.AverageElapsedPlaceholder, none.AveragePerImageText);
    }

    private static ScanResultRow Row(
        int uploadOrder,
        int indexInImage,
        string text,
        string sourceImage,
        string status = "已识别") =>
        new(1, text, "QR_CODE", sourceImage, indexInImage, status, uploadOrder);
}
