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
    private const double DefaultDpi = 96;

    /// <summary>
    /// 按 <paramref name="dpiScale"/> 渲染物理像素：150%/200% 缩放时位图仍是 1 设备像素对应 1 物理像素，
    /// 显示尺寸保持 <paramref name="pixelSize"/> DIP，避免二维码发虚扫不出。
    /// </summary>
    public static BitmapSource Render(string content, int pixelSize, double dpiScale = 1.0)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(content);

        if (pixelSize < MinimumPixelSize)
        {
            throw new ArgumentOutOfRangeException(nameof(pixelSize), pixelSize, "二维码边长至少 64 像素");
        }

        var scale = dpiScale > 0 ? dpiScale : 1.0;
        var devicePixels = Math.Max(MinimumPixelSize, (int)Math.Round(pixelSize * scale));

        var options = new QrCodeEncodingOptions
        {
            Width = devicePixels,
            Height = devicePixels,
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
            DefaultDpi * scale,
            DefaultDpi * scale,
            PixelFormats.Bgra32,
            null,
            pixels,
            data.Width * 4);
        bitmap.Freeze();
        return bitmap;
    }
}
