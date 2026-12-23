using System.IO;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace BarcodeScanGui.Imaging;

/// <summary>解码后的 BGRA32 像素缓冲，供 <c>BarcodeDecoder.Decode(byte[], width, height, stride)</c> 使用。</summary>
public sealed record PixelBuffer(byte[] Bgra32, int Width, int Height, int Stride);

/// <summary>
/// 用系统 WIC（WPF <see cref="BitmapDecoder"/>）把图片文件解码成 BGRA32 像素，不引入任何图片库。
/// 单文件同时支持 JPEG/PNG/BMP/GIF/TIFF；HEIC 需系统已装 HEIF 扩展，否则视为不支持。
/// </summary>
public static class ImagePixelLoader
{
    /// <summary>解码指定文件；文件缺失、损坏或格式不支持时返回 <c>null</c>，不抛异常。</summary>
    public static PixelBuffer? Load(string path)
    {
        if (string.IsNullOrWhiteSpace(path) || !File.Exists(path))
        {
            return null;
        }

        try
        {
            using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
            var decoder = BitmapDecoder.Create(
                stream,
                BitmapCreateOptions.PreservePixelFormat | BitmapCreateOptions.IgnoreColorProfile,
                BitmapCacheOption.OnLoad);

            return decoder.Frames.Count == 0 ? null : ConvertToBgra32(decoder.Frames[0]);
        }
        catch (Exception)
        {
            // 损坏文件、不支持格式、文件被占用等统一视为无法解码，由上层标记「格式不支持」。
            return null;
        }
    }

    private static PixelBuffer? ConvertToBgra32(BitmapSource frame)
    {
        var width = frame.PixelWidth;
        var height = frame.PixelHeight;
        if (width <= 0 || height <= 0)
        {
            return null;
        }

        var converted = frame.Format == PixelFormats.Bgra32
            ? frame
            : new FormatConvertedBitmap(frame, PixelFormats.Bgra32, null, 0);

        // Bgra32 = 32 位/像素，段步长按 4 字节对齐（width * 4）。
        var stride = width * 4;
        var buffer = new byte[stride * height];
        converted.CopyPixels(buffer, stride, 0);

        return new PixelBuffer(buffer, width, height, stride);
    }
}
