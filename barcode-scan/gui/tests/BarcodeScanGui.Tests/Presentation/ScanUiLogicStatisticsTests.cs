using System;
using System.Collections.Generic;
using BarcodeScanGui.Core.Models;
using BarcodeScanGui.Core.Presentation;
using BarcodeScanGui.Core.Scanning;
using Xunit;

namespace BarcodeScanGui.Tests.Presentation;

/// <summary>识别情况页统计新增项：「平均单张耗时」与「未识别图片数」（T9）。</summary>
public class ScanUiLogicStatisticsTests
{
    [Fact]
    public void AverageDecodeMs_AveragesEveryResult()
    {
        var results = new List<ScanResult>
        {
            Result("a.jpg", 1000),
            Result("b.jpg", 2000),
            Result("c.jpg", 3000),
        };

        Assert.Equal(2000d, ScanUiLogic.AverageDecodeMs(results).Value);
        Assert.Equal("2.0 s", ScanUiLogic.FormatAverageDecodeMs(results));
    }

    [Fact]
    public void FormatAverageDecodeMs_UsesMillisecondsUnderOneSecond()
    {
        var results = new List<ScanResult> { Result("a.jpg", 120), Result("b.jpg", 180) };

        Assert.Equal(150d, ScanUiLogic.AverageDecodeMs(results).Value);
        Assert.Equal("150 ms", ScanUiLogic.FormatAverageDecodeMs(results));
    }

    [Fact]
    public void FormatAverageDecodeMs_ZeroAndOneDecimalBoundaries()
    {
        Assert.Equal("0 ms", ScanUiLogic.FormatAverageDecodeMs(new List<ScanResult> { Result("a.jpg", 0) }));
        Assert.Equal("999 ms", ScanUiLogic.FormatAverageDecodeMs(new List<ScanResult> { Result("a.jpg", 999) }));
        Assert.Equal("1.0 s", ScanUiLogic.FormatAverageDecodeMs(new List<ScanResult> { Result("a.jpg", 1000) }));
        Assert.Equal("1.2 s", ScanUiLogic.FormatAverageDecodeMs(new List<ScanResult> { Result("a.jpg", 1234) }));
    }

    [Fact]
    public void AverageDecodeMs_NoResults_UsesPlaceholder()
    {
        Assert.Null(ScanUiLogic.AverageDecodeMs(null));
        Assert.Null(ScanUiLogic.AverageDecodeMs(Array.Empty<ScanResult>()));
        Assert.Equal(ScanUiLogic.AverageElapsedPlaceholder, ScanUiLogic.FormatAverageDecodeMs(null));
        Assert.Equal("—", ScanUiLogic.FormatAverageDecodeMs(Array.Empty<ScanResult>()));
    }

    [Fact]
    public void CountUnrecognizedImages_CountsEveryNonOkStatus()
    {
        var results = new List<ScanResult>
        {
            Result("no-barcode.jpg", 100, ScanStatus.NoBarcode),
            Result("unsupported.jpg", 100, ScanStatus.UnsupportedFormat),
            Result("decode-error.jpg", 100, ScanStatus.DecodeError),
            Result("ok.jpg", 100),
        };

        Assert.Equal(3, ScanUiLogic.CountUnrecognizedImages(results));
    }

    [Fact]
    public void CountUnrecognizedImages_DeduplicatesByNameIgnoringCase()
    {
        // 同一张图的多次识别结果（IMG_1.JPG / img_1.jpg）只算一张未识别。
        var results = new List<ScanResult>
        {
            Result("IMG_1.JPG", 100, ScanStatus.NoBarcode),
            Result("img_1.jpg", 200, ScanStatus.NoBarcode),
            Result("image.jpg", 100, ScanStatus.NoBarcode),
        };

        Assert.Equal(2, ScanUiLogic.CountUnrecognizedImages(results));
    }

    [Fact]
    public void CountUnrecognizedImages_ReidentifiedSuccessNoLongerCounts()
    {
        var results = new List<ScanResult>
        {
            Result("IMG_1.JPG", 100, ScanStatus.NoBarcode),
            Result("img_1.jpg", 200),
            Result("image.jpg", 100, ScanStatus.NoBarcode),
        };

        Assert.Equal(1, ScanUiLogic.CountUnrecognizedImages(results));
    }

    [Fact]
    public void CountUnrecognizedImages_EmptyOrNullIsZero()
    {
        Assert.Equal(0, ScanUiLogic.CountUnrecognizedImages(null));
        Assert.Equal(0, ScanUiLogic.CountUnrecognizedImages(Array.Empty<ScanResult>()));
    }

    private static ScanResult Result(string name, long elapsedMs, ScanStatus status = ScanStatus.Ok) =>
        new(
            name,
            1,
            status,
            status == ScanStatus.Ok
                ? new[] { new BarcodeHit("WFKCXN72", "QR_CODE", 1, 0, 0, 10, 10) }
                : Array.Empty<BarcodeHit>(),
            null,
            elapsedMs);
}
