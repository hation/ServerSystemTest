using System.Windows.Media;
using System.Windows.Media.Imaging;
using ZXing;
using ZXing.QrCode;

namespace BarcodeScanGui.Services;

/// <summary>
/// 把手机访问链接画成二维码（ZXing <c>BarcodeWriterPixelData</c> 出 BGRA 缓冲，WPF 直出 <see cref="BitmapSource"/>）。
/// 不落盘、不依赖图片资源；返回已 Freeze 的位图，可在任意线程绑定到 <c>Image.Source</c>。
/// </summary>
public static class QrCodeRenderer
{
    private const int MinimumPixelSize = 64;

    public static BitmapSource Render(string content, int pixelSize)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(content);

        if (pixelSize < MinimumPixelSize)
        {
            throw new ArgumentOutOfRangeException(nameof(pixelSize), pixelSize, "二维码边长至少 64 像素");
        }

        var options = new QrCodeEncodingOptions
        {
            Width = pixelSize,
            Height = pixelSize,
            Margin = 1,
            CharacterSet = "UTF-8",
        };

        var writer = new BarcodeWriterPixelData
        {
            Format = BarcodeFormat.QR_CODE,
            Options = options,
        };

        var data = writer.Write(content);

        // PixelData 为 32bpp BGRA32；ZXing 只写 RGB，alpha 字节显式置 255（不透明白底）。
        var pixels = data.Pixels;
        for (var i = 3; i < pixels.Length; i += 4)
        {
            pixels[i] = 255;
        }

        var bitmap = BitmapSource.Create(
            data.Width,
            data.Height,
            96,
            96,
            PixelFormats.Bgra32,
            null,
            pixels,
            data.Width * 4);
        bitmap.Freeze();
        return bitmap;
    }
}
