using System;
using System.Collections.Generic;
using BarcodeScanGui.Core.Models;
using BarcodeScanGui.Core.Network;
using BarcodeScanGui.Core.Presentation;
using BarcodeScanGui.Core.Scanning;
using Xunit;

namespace BarcodeScanGui.Tests.Presentation;

public class ScanUiLogicTests
{
    [Fact]
    public void BuildUploadUrl_MergesAddressPortTokenAndEdge()
    {
        var url = ScanUiLogic.BuildUploadUrl("192.168.1.20", 8765, "Ab3xY9zQ", 4000);

        Assert.Equal("http://192.168.1.20:8765/?t=Ab3xY9zQ&maxEdge=4000", url);
    }

    [Fact]
    public void BuildUploadUrl_NormalizesUnsupportedEdgeToOriginal()
    {
        var url = ScanUiLogic.BuildUploadUrl("10.0.0.5", 8765, "token0123456", 1234);

        Assert.True(url.EndsWith("maxEdge=0", StringComparison.Ordinal));
    }

    [Fact]
    public void BuildUploadUrl_RejectsInvalidInputs()
    {
        Assert.Throws<ArgumentException>(() => ScanUiLogic.BuildUploadUrl(" ", 8765, "token0123456", 0));
        Assert.Throws<ArgumentException>(() => ScanUiLogic.BuildUploadUrl("10.0.0.5", 8765, "", 0));
        Assert.Throws<ArgumentOutOfRangeException>(() => ScanUiLogic.BuildUploadUrl("10.0.0.5", 0, "token0123456", 0));
        Assert.Throws<ArgumentOutOfRangeException>(() => ScanUiLogic.BuildUploadUrl("10.0.0.5", 70000, "token0123456", 0));
    }

    [Theory]
    [InlineData(0, 0)]
    [InlineData(-1, 0)]
    [InlineData(4000, 4000)]
    [InlineData(3000, 3000)]
    [InlineData(6000, 6000)]
    [InlineData(3999, 0)]
    [InlineData(12000, 0)]
    public void NormalizeMaxEdge_MapsOnlySupportedProfiles(int input, int expected)
    {
        Assert.Equal(expected, ScanUiLogic.NormalizeMaxEdge(input));
    }

    [Fact]
    public void QualityProfiles_DefaultIsOriginalThen6000And4000And3000()
    {
        // v2 规格：默认「原图」（桌面不额外缩放，手机端受 16MP 画布兜底），其余档位 6000 / 4000 / 3000。
        Assert.Equal(new[] { 0, 6000, 4000, 3000 }, ScanUiLogic.QualityProfiles.Select(p => p.MaxEdge));
        Assert.Equal(
            new[] { "原图（不缩放）（默认）", "最长边 6000", "最长边 4000", "最长边 3000" },
            ScanUiLogic.QualityProfiles.Select(p => p.Label));
        Assert.Equal(0, ScanUiLogic.DefaultMaxEdge);
        Assert.Equal(0, ScanUiLogic.QualityProfiles[0].MaxEdge);
        Assert.All(ScanUiLogic.QualityProfiles, p => Assert.False(string.IsNullOrWhiteSpace(p.Label)));
    }

    [Fact]
    public void PortOccupiedText_AsksToCloseTheOccupyingProgramThenRetry()
    {
        Assert.Equal("8765~8775 端口均被占用，请关闭占用程序后点新批次重试", ScanUiLogic.PortOccupiedText);
    }

    [Theory]
    [InlineData("上传服务启动失败（端口 8765~8775 均被占用？）")]
    [InlineData("端口被占用")]
    [InlineData("")]
    [InlineData(null)]
    public void DescribeStartFailure_MapsPortExhaustionToActionableHint(string? message)
    {
        Assert.Equal(ScanUiLogic.PortOccupiedText, ScanUiLogic.DescribeStartFailure(message));
    }

    [Fact]
    public void DescribeStartFailure_KeepsOtherErrorsUntouched()
    {
        const string noNetwork = "未检测到局域网地址，请连接 Wi-Fi 后重试。";

        Assert.Equal(noNetwork, ScanUiLogic.DescribeStartFailure(noNetwork));
    }

    [Fact]
    public void DescribeCandidate_AppendsInterfaceName()
    {
        var candidate = new NetworkCandidate("192.168.43.10", "WLAN", "Intel Wireless", InterfaceKind.Wireless);

        Assert.Equal("192.168.43.10（WLAN）", ScanUiLogic.DescribeCandidate(candidate));
    }

    [Fact]
    public void DescribeCandidate_FallsBackToDescriptionThenAddress()
    {
        var candidate = new NetworkCandidate("192.168.43.10", "", "Intel Wireless", InterfaceKind.Wireless);

        Assert.Equal("192.168.43.10（Intel Wireless）", ScanUiLogic.DescribeCandidate(candidate));
        Assert.Equal("192.168.43.10", ScanUiLogic.DescribeCandidate(candidate with { Description = "" }));
    }

    [Theory]
    [InlineData(ScanStatus.Ok, "已识别")]
    [InlineData(ScanStatus.NoBarcode, "未识别")]
    [InlineData(ScanStatus.UnsupportedFormat, "格式不支持")]
    [InlineData(ScanStatus.DecodeError, "识别失败")]
    public void DescribeResultStatus_UsesChineseLabels(ScanStatus status, string expected)
    {
        Assert.Equal(expected, ScanUiLogic.DescribeResultStatus(status));
    }

    [Theory]
    [InlineData(0, false, false, "等待手机连接")]
    [InlineData(2, true, false, "识别中")]
    [InlineData(0, true, false, "等待上传更多或点完成")]
    [InlineData(0, true, true, "已完成")]
    [InlineData(1, true, true, "识别中")]
    public void DescribeActivity_CoversWaitingScanningDone(int inFlight, bool received, bool done, string expected)
    {
        Assert.Equal(expected, ScanUiLogic.DescribeActivity(inFlight, received, done));
    }

    [Theory]
    [InlineData(0, "00:00")]
    [InlineData(65, "01:05")]
    [InlineData(3599, "59:59")]
    [InlineData(3665, "01:01:05")]
    public void FormatElapsed_UsesMinuteOrHourFormat(long seconds, string expected)
    {
        Assert.Equal(expected, ScanUiLogic.FormatElapsed(TimeSpan.FromSeconds(seconds)));
    }

    [Fact]
    public void BuildResultRows_ExpandsHitsOnePerRow()
    {
        var hits = new List<BarcodeHit>
        {
            new BarcodeHit("SN-001", "QR_CODE", 1, 0, 0, 10, 10),
            new BarcodeHit("SN-002", "DATA_MATRIX", 2, 0, 0, 10, 10),
        };
        var result = new ScanResult("image001.jpg", 1, ScanStatus.Ok, hits, null, 120, "20261223-140509");

        var rows = ScanUiLogic.BuildResultRows(result, 7);

        Assert.Equal(2, rows.Count);
        Assert.Equal(8, rows[0].Seq);
        Assert.Equal(9, rows[1].Seq);
        Assert.Equal("SN-001", rows[0].Text);
        Assert.Equal("DATA_MATRIX", rows[1].Format);
        Assert.All(rows, r => Assert.Equal("image001.jpg", r.SourceImage));
        Assert.All(rows, r => Assert.Equal(1, r.UploadOrder));
        Assert.Equal(new[] { 1, 2 }, rows.Select(r => r.IndexInImage));
    }

    [Fact]
    public void BuildResultRows_NoBarcodeProducesSinglePlaceholderRow()
    {
        var result = new ScanResult("image002.jpg", 2, ScanStatus.NoBarcode, Array.Empty<BarcodeHit>(), null, 50, "20261223-140509");

        var rows = ScanUiLogic.BuildResultRows(result, 0);

        var row = Assert.Single(rows);
        Assert.Equal(1, row.Seq);
        Assert.Equal("—", row.Text);
        Assert.Equal(ScanUiLogic.PlaceholderText, row.Text);
        Assert.Equal("未识别", row.Status);
        Assert.Equal("image002.jpg", row.SourceImage);
        Assert.Equal(2, row.UploadOrder);
    }

    [Fact]
    public void BuildResultRows_DecodeFailureAlsoUsesPlaceholderText()
    {
        var result = new ScanResult("image003.jpg", 3, ScanStatus.DecodeError, Array.Empty<BarcodeHit>(), "boom", 0, "20261223-140509");

        var rows = ScanUiLogic.BuildResultRows(result, 0);

        var row = Assert.Single(rows);
        Assert.Equal("—", row.Text);
        Assert.Equal("识别失败", row.Status);
    }

    [Fact]
    public void FindInsertIndex_OrdersByUploadOrderThenIndexInImage()
    {
        var rows = new List<ScanResultRow>
        {
            Row(1, 1),
            Row(1, 2),
            Row(2, 1),
        };

        Assert.Equal(0, ScanUiLogic.FindInsertIndex(rows, 1, 0));
        Assert.Equal(1, ScanUiLogic.FindInsertIndex(rows, 1, 1));
        Assert.Equal(2, ScanUiLogic.FindInsertIndex(rows, 1, 3));
        Assert.Equal(2, ScanUiLogic.FindInsertIndex(rows, 2, 0));
        Assert.Equal(3, ScanUiLogic.FindInsertIndex(rows, 2, 2));
        Assert.Equal(3, ScanUiLogic.FindInsertIndex(rows, 3, 0));
    }

    [Fact]
    public void FindInsertIndex_EmptyTableInsertsAtZero()
    {
        Assert.Equal(0, ScanUiLogic.FindInsertIndex(Array.Empty<ScanResultRow>(), 5, 1));
    }

    [Theory]
    [InlineData(0)]
    [InlineData(-1)]
    public void DescribeServiceState_PortNotBoundAsksForNewBatch(int port)
    {
        Assert.Equal("服务不可用，请点新批次重试", ScanUiLogic.DescribeServiceState(port, 0, false, false));
        Assert.Equal(ScanUiLogic.ServiceUnavailableText, ScanUiLogic.DescribeServiceState(port, 2, true, true));
    }

    [Theory]
    [InlineData(0, false, false, 8765, "等待手机连接")]
    [InlineData(2, true, false, 8765, "识别中")]
    [InlineData(0, true, true, 8765, "已完成")]
    public void DescribeServiceState_DelegatesToActivityWhenPortBound(
        int inFlight,
        bool received,
        bool done,
        int port,
        string expected)
    {
        Assert.Equal(expected, ScanUiLogic.DescribeServiceState(port, inFlight, received, done));
    }

    [Fact]
    public void ServiceStoppedText_IsChineseHint()
    {
        Assert.Equal("服务未启动", ScanUiLogic.ServiceStoppedText);
    }

    [Fact]
    public void Summarize_CountsImagesCodesAndFailures()
    {
        var results = new List<ScanResult>
        {
            new("a.jpg", 1, ScanStatus.Ok, new[]
            {
                new BarcodeHit("X", "QR_CODE", 1, 0, 0, 1, 1),
                new BarcodeHit("Y", "QR_CODE", 2, 0, 0, 1, 1),
            }, null, 10),
            new("b.jpg", 2, ScanStatus.NoBarcode, Array.Empty<BarcodeHit>(), null, 10),
            new("c.jpg", 3, ScanStatus.DecodeError, Array.Empty<BarcodeHit>(), "boom", 0),
        };

        var stats = ScanUiLogic.Summarize(results, 2);

        Assert.Equal(3, stats.UploadedImages);
        Assert.Equal(1, stats.RecognizedImages);
        Assert.Equal(2, stats.FailedImages);
        Assert.Equal(2, stats.CodeCount);
    }

    [Fact]
    public void Summarize_EmptyBatchKeepsUploadedCount()
    {
        var stats = ScanUiLogic.Summarize(null, 5);

        Assert.Equal(5, stats.UploadedImages);
        Assert.Equal(0, stats.RecognizedImages);
        Assert.Equal(0, stats.FailedImages);
        Assert.Equal(0, stats.CodeCount);
    }

    private static ScanResultRow Row(int uploadOrder, int indexInImage) =>
        new(0, "code", "QR_CODE", $"img{uploadOrder}.jpg", indexInImage, "已识别", uploadOrder);
}
