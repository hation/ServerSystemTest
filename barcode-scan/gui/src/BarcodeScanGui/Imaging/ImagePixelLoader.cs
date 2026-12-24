using System.IO;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using BarcodeScanGui.Core.Scanning;

namespace BarcodeScanGui.Imaging;

/// <summary>解码后的 BGRA32 像素缓冲，供 <c>BarcodeDecoder.Decode(byte[], width, height, stride)</c> 使用。</summary>
public sealed record PixelBuffer(byte[] Bgra32, int Width, int Height, int Stride);

/// <summary>解码用的 8bit 灰度缓冲（无行尾填充），供 <c>BarcodeDecoder.Decode(ReadOnlySpan&lt;byte&gt;, width, height, options)</code> 使用。</summary>
public sealed record DecodeBuffer(byte[] Gray8, int Width, int Height);

/// <summary>
/// 用系统 WIC（WPF <see cref="BitmapDecoder"/>）把图片文件解码成像素，不引入任何图片库。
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

    /// <summary>
    /// 解码为 8bit 灰度用于识别：WIC 解码后按 <paramref name="maxEdge"/> 对长边做一次缩放（<c>&lt;= 0</c> 或已小于上限则不缩放），
    /// 再一次性转灰度；转完即弃 BGRA 缓冲，16MP 图常驻内存约 16MB 而不是 64MB。
    /// 文件缺失、损坏或格式不支持时返回 <c>null</c>，不抛异常。
    /// </summary>
    public static DecodeBuffer? LoadForDecode(string path, int maxEdge)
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

            if (decoder.Frames.Count == 0)
            {
                return null;
            }

            // BitmapFrame 赋给 BitmapSource 变量：缩放后的 TransformedBitmap 也是 BitmapSource，
            // 不能回填到 BitmapFrame 变量（FormatConvertedBitmap / CopyPixels 都接受 BitmapSource）。
            BitmapSource frame = decoder.Frames[0];
            var width = frame.PixelWidth;
            var height = frame.PixelHeight;
            if (width <= 0 || height <= 0)
            {
                return null;
            }

            var longEdge = Math.Max(width, height);
            if (maxEdge > 0 && longEdge > maxEdge)
            {
                var ratio = (double)maxEdge / longEdge;
                frame = Scale(frame, width * ratio, height * ratio);
            }

            var bgra = ConvertToBgra32(frame);
            if (bgra is null)
            {
                return null;
            }

            // BGRA 只在这一次转换里用，转完立即失去引用，交给 GC 回收。
            var gray = GrayConverter.FromBgra32(bgra.Bgra32, bgra.Width, bgra.Height, bgra.Stride);
            return new DecodeBuffer(gray, bgra.Width, bgra.Height);
        }
        catch (Exception)
        {
            return null;
        }
    }

    /// <summary>按目标尺寸缩放；索引色帧无法直接缩放，先转 BGRA32 再缩。</summary>
    private static BitmapSource Scale(BitmapSource frame, double targetWidth, double targetHeight)
    {
        var width = Math.Max(1, (int)Math.Round(targetWidth));
        var height = Math.Max(1, (int)Math.Round(targetHeight));
        var scalable = IsIndexed(frame.Format)
            ? new FormatConvertedBitmap(frame, PixelFormats.Bgra32, null, 0)
            : frame;

        var scaled = new TransformedBitmap(
            scalable,
            new ScaleTransform((double)width / scalable.PixelWidth, (double)height / scalable.PixelHeight));
        scaled.Freeze();
        return scaled;
    }

    private static bool IsIndexed(PixelFormat format) =>
        format == PixelFormats.Indexed1
        || format == PixelFormats.Indexed2
        || format == PixelFormats.Indexed4
        || format == PixelFormats.Indexed8;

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
