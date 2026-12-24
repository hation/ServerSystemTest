using BarcodeScanGui.Core.Scanning;
using ZXing;
using ZXing.QrCode;

namespace BarcodeScanGui.Tests.Scanning;

/// <summary>v2 灰度入口、多尺度阶梯、命中阈值与诊断信息的测试。</summary>
public class BarcodeDecoderScaleLadderTests
{
    private const int QrSide = 300;
    private const string LeftText = "LEFT-TASK-00001";
    private const string RightText = "RIGHT-TASK-0002";
    private const int CanvasWidth = 1200;
    private const int CanvasHeight = 900;
    private const int CanvasQrSide = 240;

    [Fact]
    public void Decode_GrayEntry_MatchesBgra32EntryOnSameImage()
    {
        var pixels = TwoQrCanvas();
        var gray = GrayConverter.FromBgra32(pixels, CanvasWidth, CanvasHeight, CanvasWidth * 4);

        var bgraOutcome = BarcodeDecoder.Decode(pixels, CanvasWidth, CanvasHeight, CanvasWidth * 4);
        var grayOutcome = BarcodeDecoder.Decode(gray, CanvasWidth, CanvasHeight);

        Assert.Equal(bgraOutcome.Status, grayOutcome.Status);
        Assert.Equal(bgraOutcome.Hits.Count, grayOutcome.Hits.Count);
        Assert.Equal(
            bgraOutcome.Hits.Select(hit => (hit.Text, hit.IndexInImage)).ToArray(),
            grayOutcome.Hits.Select(hit => (hit.Text, hit.IndexInImage)).ToArray());
        Assert.Equal(
            bgraOutcome.Diagnostics!.Stages.Select(stage => stage.Name).ToArray(),
            grayOutcome.Diagnostics!.Stages.Select(stage => stage.Name).ToArray());
        Assert.Equal(bgraOutcome.Diagnostics!.DecodeWidth, grayOutcome.Diagnostics!.DecodeWidth);
    }

    [Fact]
    public void Decode_GrayEntry_SingleQr_ReturnsSameHitAsBgraEntry()
    {
        var pixels = EncodeQr(LeftText, QrSide, QrSide);
        var gray = GrayConverter.FromBgra32(pixels, QrSide, QrSide, QrSide * 4);

        var bgraOutcome = BarcodeDecoder.Decode(pixels, QrSide, QrSide, QrSide * 4);
        var grayOutcome = BarcodeDecoder.Decode(gray, QrSide, QrSide);

        Assert.Equal(ScanStatus.Ok, grayOutcome.Status);
        Assert.Single(grayOutcome.Hits);
        Assert.Equal(LeftText, grayOutcome.Hits[0].Text);
        Assert.Equal(bgraOutcome.Hits[0].Text, grayOutcome.Hits[0].Text);
        Assert.Equal(bgraOutcome.Hits[0].Format, grayOutcome.Hits[0].Format);
    }

    [Fact]
    public void GrayLuminanceSource_ExposesMatrixAndRows()
    {
        var gray = new byte[16];
        for (var i = 0; i < gray.Length; i++)
        {
            gray[i] = (byte)i;
        }

        var source = new GrayLuminanceSource(gray, 4, 4);

        Assert.Equal(4, source.Width);
        Assert.Equal(4, source.Height);
        Assert.Same(gray, source.Matrix);

        var row = source.getRow(2, null!);
        Assert.Equal(new byte[] { 8, 9, 10, 11 }, row);

        var reused = new byte[4];
        var returned = source.getRow(3, reused);
        Assert.Same(reused, returned);
        Assert.Equal(new byte[] { 12, 13, 14, 15 }, reused);
    }

    [Fact]
    public void Decode_Ladder_RunsHalfFullThenGridsOnLargeCanvas()
    {
        var pixels = TwoQrCanvas();
        var gray = GrayConverter.FromBgra32(pixels, CanvasWidth, CanvasHeight, CanvasWidth * 4);

        var outcome = BarcodeDecoder.Decode(gray, CanvasWidth, CanvasHeight);

        var diagnostics = outcome.Diagnostics!;
        Assert.Equal(
            new[] { "half", "full", "grid2x2", "grid3x3" },
            diagnostics.Stages.Select(stage => stage.Name).ToArray());
        Assert.Equal(CanvasWidth, diagnostics.DecodeWidth);
        Assert.Equal(CanvasHeight, diagnostics.DecodeHeight);
        Assert.True(diagnostics.GridUsed);
        Assert.True(diagnostics.GridTilesScanned > 0);

        // 1/2 预扫档：长边一半。
        Assert.Equal(CanvasWidth / 2, diagnostics.Stages[0].Width);
        Assert.Equal(CanvasHeight / 2, diagnostics.Stages[0].Height);
        Assert.Equal(CanvasWidth, diagnostics.Stages[1].Width);

        Assert.Equal(2, outcome.Hits.Count);
        Assert.Equal(LeftText, outcome.Hits[0].Text);
        Assert.Equal(RightText, outcome.Hits[1].Text);
    }

    [Fact]
    public void Decode_HalfScaleStage_StopsRemainingStagesWhenThresholdReached()
    {
        // 600×600 的小图整体降采样到 1/2（300×300）后即可解；阈值设为 1 时后续档位不再执行。
        var pixels = EncodeQr(LeftText, 600, 600);
        var gray = GrayConverter.FromBgra32(pixels, 600, 600, 600 * 4);
        var options = new DecodeOptions { StopThresholdHits = 1 };

        var outcome = BarcodeDecoder.Decode(gray, 600, 600, options);

        var diagnostics = outcome.Diagnostics!;
        var stage = Assert.Single(diagnostics.Stages);
        Assert.Equal("half", stage.Name);
        Assert.Equal(300, stage.Width);
        Assert.Equal(300, stage.Height);
        Assert.Equal(1, stage.Hits);

        Assert.Equal(ScanStatus.Ok, outcome.Status);
        Assert.Single(outcome.Hits);
        Assert.Equal(LeftText, outcome.Hits[0].Text);
        Assert.Equal(0, diagnostics.GridTilesScanned);
    }

    [Fact]
    public void Decode_GridTilesBelowMinimum_AreSkipped()
    {
        // 40×40：2×2 块只有 20px、3×3 块只有 13px，均小于默认 24px，不应切任何块。
        // 缩放档不受该门槛约束（否则 20×20 以下的码图会整张不解），故 half/full 仍会执行。
        var gray = new byte[40 * 40];
        Array.Fill(gray, (byte)0xFF);

        var outcome = BarcodeDecoder.Decode(gray, 40, 40);

        var diagnostics = outcome.Diagnostics!;
        Assert.Equal(
            new[] { "half", "full", "grid2x2", "grid3x3" },
            diagnostics.Stages.Select(stage => stage.Name).ToArray());
        Assert.Equal(20, diagnostics.Stages[0].Width);
        Assert.Equal(0, diagnostics.GridTilesScanned);
        Assert.False(diagnostics.GridUsed);
        Assert.Equal(ScanStatus.NoBarcode, outcome.Status);
    }

    [Fact]
    public void Decode_TinyImageSmallerThanGridTile_StillAttemptsWholeImage()
    {
        // 20×20 图：小于 GridTileMinPixels(24)，网格必然跳过，但全图档仍要尝试解码（不再"图小就整张不解"）。
        // 20×20 请求会被 ZXing 抬到二维码最小模块尺寸，这里按实际产出尺寸做断言。
        var writer = new BarcodeWriterPixelData
        {
            Format = BarcodeFormat.QR_CODE,
            Options = new QrCodeEncodingOptions
            {
                Width = 20,
                Height = 20,
                Margin = 0,
                CharacterSet = "UTF-8",
            },
        };

        var pixelData = writer.Write(LeftText);
        var gray = GrayConverter.FromBgra32(pixelData.Pixels, pixelData.Width, pixelData.Height, pixelData.Width * 4);

        var outcome = BarcodeDecoder.Decode(gray, pixelData.Width, pixelData.Height);

        var diagnostics = outcome.Diagnostics!;
        Assert.Equal(new[] { "half", "full", "grid2x2", "grid3x3" }, diagnostics.Stages.Select(stage => stage.Name).ToArray());
        Assert.Equal(pixelData.Width, diagnostics.Stages[1].Width);
        Assert.Equal(pixelData.Height, diagnostics.Stages[1].Height);
        Assert.True(pixelData.Width < DecodeOptions.DefaultGridTileMinPixels * 2, "该图 2×2 块必须小于 24px 才符合用例前提");
        Assert.Equal(0, diagnostics.GridTilesScanned);
        Assert.False(diagnostics.GridUsed);

        // 二十几像素的码模块极细，是否真解出取决于 ZXing 容错；这里只要求"尝试过全图且不崩"。
        Assert.True(outcome.Status is ScanStatus.Ok or ScanStatus.NoBarcode, $"实际状态 {outcome.Status}");
    }

    [Theory]
    [InlineData(1, 1)]
    [InlineData(2, 2)]
    [InlineData(1, 4000)]
    [InlineData(2, 2000)]
    public async Task Decode_DegenerateDimensions_ReturnsWithoutHanging(int width, int height)
    {
        // 退化尺寸（1×1、2×2、1×4000、2×2000）最容易让阶梯/网格的切分与缩放循环不前进，
        // 这里用超时兜底断言"能返回"：不要求识别成功，只要求不卡死、不抛异常。
        var gray = new byte[width * height];
        Array.Fill(gray, (byte)0xFF);

        var task = Task.Run(() => BarcodeDecoder.Decode(gray, width, height));
        var outcome = await task.WaitAsync(TimeSpan.FromSeconds(10));

        Assert.NotEqual(ScanStatus.Ok, outcome.Status);
        Assert.Empty(outcome.Hits);

        var diagnostics = outcome.Diagnostics;
        if (diagnostics is not null)
        {
            Assert.Equal(width, diagnostics.SourceWidth);
            Assert.Equal(height, diagnostics.SourceHeight);
            Assert.Equal(0, diagnostics.GridTilesScanned);
        }
    }

    [Fact]
    public void Decode_SameRowHits_JitteredYStillOrdersLeftToRight()
    {
        // 回归 v2 排序 bug：两个并排码在 1/2 档解出，坐标乘 2 回全图后 Y 差 1px（右码 y=79、左码 y=80），
        // 若严格"先比 Y"会把右码排到前面。要求同一行内按 X 从左到右，IndexInImage 依此编号。
        const int side = 300;
        var left = EncodeQr(LeftText, side, side);
        var right = EncodeQr(RightText, side, side);
        var pixels = new byte[side * 2 * side * 4];
        var rowBytes = side * 4;
        for (var row = 0; row < side; row++)
        {
            Buffer.BlockCopy(left, row * rowBytes, pixels, row * rowBytes * 2, rowBytes);
            Buffer.BlockCopy(right, row * rowBytes, pixels, row * rowBytes * 2 + rowBytes, rowBytes);
        }

        var gray = GrayConverter.FromBgra32(pixels, side * 2, side, side * 2 * 4);
        var outcome = BarcodeDecoder.Decode(gray, side * 2, side);

        Assert.Equal(ScanStatus.Ok, outcome.Status);
        Assert.Equal(2, outcome.Hits.Count);
        Assert.Equal(LeftText, outcome.Hits[0].Text);
        Assert.Equal(RightText, outcome.Hits[1].Text);
        Assert.Equal(1, outcome.Hits[0].IndexInImage);
        Assert.Equal(2, outcome.Hits[1].IndexInImage);
        Assert.True(outcome.Hits[0].X < outcome.Hits[1].X, "同一行必须按 X 从左到右");
    }

    [Fact]
    public void GrayLuminanceSource_SupportsCropForMultiReader()
    {
        // ZXing 的 GenericMultipleBarcodeReader 找到码后会 crop 继续找；不支持 crop 会让整次解码抛
        // NotSupportedException（v2 首版即因此 4 个用例退化为 DecodeError）。
        var gray = new byte[8 * 8];
        for (var i = 0; i < gray.Length; i++)
        {
            gray[i] = (byte)(i % 4);
        }

        var source = new GrayLuminanceSource(gray, 8, 8);
        Assert.True(source.CropSupported);

        var cropped = source.crop(2, 1, 4, 4);
        Assert.Equal(4, cropped.Width);
        Assert.Equal(4, cropped.Height);
        Assert.IsType<GrayLuminanceSource>(cropped);
        Assert.Equal((byte)((1 * 8 + 2) % 4), cropped.Matrix[0]);
    }

    [Fact]
    public void Decode_MaxDecodeEdge_ClampsDecodeDimensions()
    {
        var pixels = TwoQrCanvas();
        var gray = GrayConverter.FromBgra32(pixels, CanvasWidth, CanvasHeight, CanvasWidth * 4);
        var options = new DecodeOptions { MaxDecodeEdge = 800 };

        var outcome = BarcodeDecoder.Decode(gray, CanvasWidth, CanvasHeight, options);

        var diagnostics = outcome.Diagnostics!;
        Assert.Equal(CanvasWidth, diagnostics.SourceWidth);
        Assert.Equal(CanvasHeight, diagnostics.SourceHeight);
        Assert.Equal(800, diagnostics.DecodeWidth);
        Assert.Equal(600, diagnostics.DecodeHeight);

        // 缩放后长边恰好等于上限，1/2 档与全图档都仍然执行。
        Assert.Equal(new[] { "half", "full", "grid2x2", "grid3x3" }, diagnostics.Stages.Select(stage => stage.Name).ToArray());
        Assert.Equal(400, diagnostics.Stages[0].Width);
        Assert.Equal(800, diagnostics.Stages[1].Width);
    }

    [Fact]
    public void Decode_SixteenMegapixelBlankImage_CompletesWithinLooseLimit()
    {
        const int side = 4000; // 16MP
        var gray = new byte[side * side];
        Array.Fill(gray, (byte)0xFF);

        var outcome = BarcodeDecoder.Decode(gray, side, side);

        Assert.Equal(ScanStatus.NoBarcode, outcome.Status);
        Assert.True(outcome.ElapsedMs < 60000, $"16MP 空白图耗时 {outcome.ElapsedMs}ms，超过宽松上限 60s");
    }

    private static byte[] TwoQrCanvas()
    {
        var pixels = new byte[CanvasWidth * CanvasHeight * 4];
        Array.Fill(pixels, (byte)0xFF);
        PlaceOnCanvas(pixels, EncodeQr(LeftText, CanvasQrSide, CanvasQrSide), CanvasQrSide, 60, 60);
        PlaceOnCanvas(pixels, EncodeQr(RightText, CanvasQrSide, CanvasQrSide), CanvasQrSide, 880, 560);
        return pixels;
    }

    private static void PlaceOnCanvas(byte[] canvas, byte[] qr, int qrSide, int left, int top)
    {
        var rowBytes = qrSide * 4;
        for (var row = 0; row < qrSide; row++)
        {
            Buffer.BlockCopy(qr, row * rowBytes, canvas, ((top + row) * CanvasWidth + left) * 4, rowBytes);
        }
    }

    private static byte[] EncodeQr(string text, int width, int height)
    {
        var writer = new BarcodeWriterPixelData
        {
            Format = BarcodeFormat.QR_CODE,
            Options = new QrCodeEncodingOptions
            {
                Width = width,
                Height = height,
                Margin = 4,
                CharacterSet = "UTF-8",
            },
        };

        var pixelData = writer.Write(text);
        Assert.Equal(width, pixelData.Width);
        Assert.Equal(height, pixelData.Height);
        Assert.Equal(width * height * 4, pixelData.Pixels.Length);
        return pixelData.Pixels;
    }
}
