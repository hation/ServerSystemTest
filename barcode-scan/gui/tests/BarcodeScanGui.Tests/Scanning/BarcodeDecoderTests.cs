using BarcodeScanGui.Core.Scanning;
using ZXing;
using ZXing.QrCode;

namespace BarcodeScanGui.Tests.Scanning;

public class BarcodeDecoderTests
{
    private const int QrSide = 300;
    private const string LeftText = "LEFT-TASK-00001";
    private const string RightText = "RIGHT-TASK-0002";

    [Fact]
    public void Decode_SingleQr_ReturnsOkWithOneHit()
    {
        var pixels = EncodeQr(LeftText, QrSide, QrSide);

        var outcome = BarcodeDecoder.Decode(pixels, QrSide, QrSide, QrSide * 4);

        Assert.Equal(ScanStatus.Ok, outcome.Status);
        Assert.Single(outcome.Hits);
        Assert.Equal(LeftText, outcome.Hits[0].Text);
        Assert.Equal("QR_CODE", outcome.Hits[0].Format);
        Assert.Equal(1, outcome.Hits[0].IndexInImage);
        Assert.False(outcome.Slow);
        Assert.True(outcome.ElapsedMs >= 0);
    }

    [Fact]
    public void Decode_TwoHorizontallyAdjacentQr_OrdersHitsLeftToRight()
    {
        var left = EncodeQr(LeftText, QrSide, QrSide);
        var right = EncodeQr(RightText, QrSide, QrSide);
        var pixels = CombineHorizontally(left, right, QrSide, QrSide);

        var outcome = BarcodeDecoder.Decode(pixels, QrSide * 2, QrSide, QrSide * 2 * 4);

        Assert.Equal(ScanStatus.Ok, outcome.Status);
        Assert.Equal(2, outcome.Hits.Count);
        Assert.Equal(LeftText, outcome.Hits[0].Text);
        Assert.Equal(RightText, outcome.Hits[1].Text);
        Assert.Equal(1, outcome.Hits[0].IndexInImage);
        Assert.Equal(2, outcome.Hits[1].IndexInImage);
        Assert.True(outcome.Hits[0].X < outcome.Hits[1].X);
    }

    [Fact]
    public void Decode_BlankWhiteImage_ReturnsNoBarcode()
    {
        var pixels = WhitePixels(600, 600);

        var outcome = BarcodeDecoder.Decode(pixels, 600, 600, 600 * 4);

        Assert.Equal(ScanStatus.NoBarcode, outcome.Status);
        Assert.Empty(outcome.Hits);
    }

    [Fact]
    public void Decode_BufferLengthMismatch_ReturnsDecodeErrorWithoutThrowing()
    {
        var pixels = EncodeQr(LeftText, QrSide, QrSide);
        var truncated = new byte[pixels.Length - 4];

        var outcome = BarcodeDecoder.Decode(truncated, QrSide, QrSide, QrSide * 4);

        Assert.Equal(ScanStatus.DecodeError, outcome.Status);
        Assert.Empty(outcome.Hits);
    }

    [Fact]
    public void Decode_NullBuffer_ReturnsDecodeErrorWithoutThrowing()
    {
        var outcome = BarcodeDecoder.Decode(null!, QrSide, QrSide, QrSide * 4);

        Assert.Equal(ScanStatus.DecodeError, outcome.Status);
        Assert.Empty(outcome.Hits);
    }

    [Fact]
    public void Decode_StrideSmallerThanRowBytes_ReturnsDecodeError()
    {
        var pixels = WhitePixels(100, 100);

        var outcome = BarcodeDecoder.Decode(pixels, 100, 100, 100 * 4 - 4);

        Assert.Equal(ScanStatus.DecodeError, outcome.Status);
        Assert.Empty(outcome.Hits);
    }

    [Fact]
    public void Decode_ZeroWidth_ReturnsDecodeError()
    {
        var outcome = BarcodeDecoder.Decode(Array.Empty<byte>(), 0, 10, 0);

        Assert.Equal(ScanStatus.DecodeError, outcome.Status);
        Assert.Empty(outcome.Hits);
    }

    [Fact]
    public void Decode_PaddedStride_StillDecodesSingleQr()
    {
        var qr = EncodeQr(LeftText, QrSide, QrSide);
        var stride = QrSide * 4 + 16;
        var pixels = new byte[stride * QrSide];
        for (var row = 0; row < QrSide; row++)
        {
            Buffer.BlockCopy(qr, row * QrSide * 4, pixels, row * stride, QrSide * 4);
        }

        var outcome = BarcodeDecoder.Decode(pixels, QrSide, QrSide, stride);

        Assert.Equal(ScanStatus.Ok, outcome.Status);
        Assert.Single(outcome.Hits);
        Assert.Equal(LeftText, outcome.Hits[0].Text);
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

    private static byte[] CombineHorizontally(byte[] left, byte[] right, int width, int height)
    {
        var combined = new byte[width * 2 * height * 4];
        var rowBytes = width * 4;
        for (var row = 0; row < height; row++)
        {
            Buffer.BlockCopy(left, row * rowBytes, combined, row * rowBytes * 2, rowBytes);
            Buffer.BlockCopy(right, row * rowBytes, combined, row * rowBytes * 2 + rowBytes, rowBytes);
        }

        return combined;
    }

    private static byte[] WhitePixels(int width, int height)
    {
        var pixels = new byte[width * height * 4];
        Array.Fill(pixels, (byte)0xFF);
        return pixels;
    }
}
