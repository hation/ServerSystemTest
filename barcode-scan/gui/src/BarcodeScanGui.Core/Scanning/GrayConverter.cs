namespace BarcodeScanGui.Core.Scanning;

/// <summary>
/// BGRA32 ↔ 8bit 灰度互转、灰度缩放与裁剪。纯托管整数运算，Core 不依赖任何图像库。
/// 灰度公式取 BT.601（<c>0.299R + 0.587G + 0.114B</c>），解码入口与 GUI 加载入口共用同一套转换，
/// 保证「BGRA32 入口」与「灰度入口」结果一致。
/// </summary>
public static class GrayConverter
{
    private const int BytesPerPixel = 4;

    /// <summary>把 BGRA32 像素缓冲（可带行尾填充）转成无填充的 8bit 灰度数组。</summary>
    public static byte[] FromBgra32(byte[] bgra32, int width, int height, int stride)
    {
        ArgumentNullException.ThrowIfNull(bgra32);

        if (width <= 0 || height <= 0)
        {
            throw new ArgumentOutOfRangeException(nameof(width), "宽高必须大于 0。");
        }

        var rowBytes = (long)width * BytesPerPixel;
        if (stride < rowBytes)
        {
            throw new ArgumentOutOfRangeException(nameof(stride), stride, "步长小于一行像素字节数。");
        }

        var required = (long)stride * (height - 1) + rowBytes;
        if (bgra32.Length < required)
        {
            throw new ArgumentException("BGRA32 缓冲长度不足。", nameof(bgra32));
        }

        var gray = new byte[width * height];
        for (var row = 0; row < height; row++)
        {
            var source = (int)(row * (long)stride);
            var target = row * width;
            for (var column = 0; column < width; column++)
            {
                var blue = bgra32[source];
                var green = bgra32[source + 1];
                var red = bgra32[source + 2];
                gray[target + column] = Luma(red, green, blue);
                source += BytesPerPixel;
            }
        }

        return gray;
    }

    /// <summary>8bit 灰度数组按区域平均（box filter）缩放到目标尺寸；目标尺寸与原尺寸相同则直接返回原数组。</summary>
    public static byte[] Downscale(ReadOnlySpan<byte> gray, int width, int height, int targetWidth, int targetHeight)
    {
        Validate(gray, width, height);

        if (targetWidth <= 0 || targetHeight <= 0)
        {
            throw new ArgumentOutOfRangeException(nameof(targetWidth), "目标尺寸必须大于 0。");
        }

        if (targetWidth == width && targetHeight == height)
        {
            return EnsureArray(gray, width * height);
        }

        var target = new byte[targetWidth * targetHeight];
        for (var y = 0; y < targetHeight; y++)
        {
            var sourceTop = (int)((long)y * height / targetHeight);
            var sourceBottom = (int)(((long)y + 1) * height / targetHeight);
            if (sourceBottom <= sourceTop)
            {
                sourceBottom = sourceTop + 1;
            }

            var targetRow = y * targetWidth;
            for (var x = 0; x < targetWidth; x++)
            {
                var sourceLeft = (int)((long)x * width / targetWidth);
                var sourceRight = (int)(((long)x + 1) * width / targetWidth);
                if (sourceRight <= sourceLeft)
                {
                    sourceRight = sourceLeft + 1;
                }

                var sum = 0;
                for (var sy = sourceTop; sy < sourceBottom && sy < height; sy++)
                {
                    var sourceRow = sy * width;
                    for (var sx = sourceLeft; sx < sourceRight && sx < width; sx++)
                    {
                        sum += gray[sourceRow + sx];
                    }
                }

                var count = (sourceBottom - sourceTop) * (sourceRight - sourceLeft);
                target[targetRow + x] = (byte)(sum / count);
            }
        }

        return target;
    }

    /// <summary>从灰度数组裁出矩形块（无行尾填充）。</summary>
    public static byte[] Crop(ReadOnlySpan<byte> gray, int width, int height, int left, int top, int cropWidth, int cropHeight)
    {
        Validate(gray, width, height);

        if (left < 0 || top < 0 || cropWidth <= 0 || cropHeight <= 0
            || left + cropWidth > width || top + cropHeight > height)
        {
            throw new ArgumentOutOfRangeException(nameof(cropWidth), "裁剪矩形超出源图像范围。");
        }

        var crop = new byte[cropWidth * cropHeight];
        for (var row = 0; row < cropHeight; row++)
        {
            gray.Slice((top + row) * width + left, cropWidth).CopyTo(crop.AsSpan(row * cropWidth, cropWidth));
        }

        return crop;
    }

    private static byte Luma(int red, int green, int blue)
    {
        var value = (299 * red + 587 * green + 114 * blue) / 1000;
        return (byte)value;
    }

    private static void Validate(ReadOnlySpan<byte> gray, int width, int height)
    {
        if (width <= 0 || height <= 0)
        {
            throw new ArgumentOutOfRangeException(nameof(width), "宽高必须大于 0。");
        }

        if (gray.Length < width * height)
        {
            throw new ArgumentException("灰度缓冲长度不足 width*height。", nameof(gray));
        }
    }

    private static byte[] EnsureArray(ReadOnlySpan<byte> gray, int length)
    {
        return gray.Slice(0, length).ToArray();
    }
}
