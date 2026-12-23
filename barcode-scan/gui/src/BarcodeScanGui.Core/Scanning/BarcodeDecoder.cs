using System.Diagnostics;
using System.Globalization;
using ZXing;
using ZXing.Common;
using ZXing.Multi;
using ZXing.Multi.QrCode;

namespace BarcodeScanGui.Core.Scanning;

public static class BarcodeDecoder
{
    private const long SlowThresholdMs = 15000;
    private const int DedupCellSize = 8;
    private const int MinimumTileSize = 24;
    private const int BytesPerPixel = 4;
    private const int GridFallbackTriggerHits = 4;
    private const double GridOverlapRatio = 0.15;
    private const int DedupTolerancePx = 16;

    private static readonly List<BarcodeFormat> SupportedFormats = new List<BarcodeFormat>
    {
        BarcodeFormat.QR_CODE,
        BarcodeFormat.DATA_MATRIX,
        BarcodeFormat.AZTEC,
        BarcodeFormat.PDF_417,
        BarcodeFormat.CODE_128,
        BarcodeFormat.CODE_39,
        BarcodeFormat.CODE_93,
        BarcodeFormat.ITF,
        BarcodeFormat.EAN_8,
        BarcodeFormat.EAN_13,
        BarcodeFormat.UPC_A,
        BarcodeFormat.CODABAR,
    };

    public static DecodeOutcome Decode(byte[] bgra32, int width, int height, int stride)
    {
        var stopwatch = Stopwatch.StartNew();

        if (!TryPackBuffer(bgra32, width, height, stride, out var packed))
        {
            return Failure(stopwatch);
        }

        try
        {
            var hints = CreateHints();
            var hits = new List<BarcodeHit>();
            var seen = new HashSet<string>(StringComparer.Ordinal);

            var luminance = new RGBLuminanceSource(packed, width, height, RGBLuminanceSource.BitmapFormat.BGRA32);
            var bitmap = new BinaryBitmap(new HybridBinarizer(luminance));

            Collect(TryDecodeGenericMultiple(bitmap, hints), 0, 0, width, height, hits, seen);

            if (hits.Count <= 1)
            {
                Collect(TryDecodeQrMultiple(bitmap, hints), 0, 0, width, height, hits, seen);
            }

            if (hits.Count < GridFallbackTriggerHits)
            {
                ScanGrid(packed, width, height, 2, 2, hints, hits, seen);
            }

            if (hits.Count < GridFallbackTriggerHits)
            {
                ScanGrid(packed, width, height, 3, 3, hints, hits, seen);
            }

            var elapsed = stopwatch.ElapsedMilliseconds;
            if (hits.Count == 0)
            {
                return new DecodeOutcome(ScanStatus.NoBarcode, Array.Empty<BarcodeHit>(), elapsed, elapsed > SlowThresholdMs);
            }

            var ordered = hits
                .OrderBy(hit => hit.Y)
                .ThenBy(hit => hit.X)
                .Select((hit, index) => hit with { IndexInImage = index + 1 })
                .ToList();

            return new DecodeOutcome(ScanStatus.Ok, ordered, elapsed, elapsed > SlowThresholdMs);
        }
        catch (Exception)
        {
            return Failure(stopwatch);
        }
    }

    private static bool TryPackBuffer(byte[]? bgra32, int width, int height, int stride, out byte[] packed)
    {
        packed = Array.Empty<byte>();

        if (bgra32 is null || width <= 0 || height <= 0 || stride <= 0)
        {
            return false;
        }

        var rowBytes = (long)width * BytesPerPixel;
        if (stride < rowBytes)
        {
            return false;
        }

        var required = (long)stride * (height - 1) + rowBytes;
        if (bgra32.Length < required)
        {
            return false;
        }

        if (stride == rowBytes)
        {
            if (bgra32.Length != rowBytes * height)
            {
                return false;
            }

            packed = bgra32;
            return true;
        }

        packed = new byte[rowBytes * height];
        for (var row = 0; row < height; row++)
        {
            Buffer.BlockCopy(bgra32, (int)(row * (long)stride), packed, (int)(row * rowBytes), (int)rowBytes);
        }

        return true;
    }

    private static Dictionary<DecodeHintType, object> CreateHints()
    {
        return new Dictionary<DecodeHintType, object>
        {
            { DecodeHintType.TRY_HARDER, true },
            { DecodeHintType.POSSIBLE_FORMATS, SupportedFormats },
        };
    }

    private static Result[] TryDecodeGenericMultiple(BinaryBitmap bitmap, IDictionary<DecodeHintType, object> hints)
    {
        try
        {
            var reader = new GenericMultipleBarcodeReader(new MultiFormatReader());
            return reader.decodeMultiple(bitmap, hints) ?? Array.Empty<Result>();
        }
        catch (ReaderException)
        {
            return Array.Empty<Result>();
        }
    }

    private static Result[] TryDecodeQrMultiple(BinaryBitmap bitmap, IDictionary<DecodeHintType, object> hints)
    {
        try
        {
            return new QRCodeMultiReader().decodeMultiple(bitmap, hints) ?? Array.Empty<Result>();
        }
        catch (ReaderException)
        {
            return Array.Empty<Result>();
        }
    }

    private static Result? TryDecodeSingle(BinaryBitmap bitmap, IDictionary<DecodeHintType, object> hints)
    {
        try
        {
            return new MultiFormatReader().decode(bitmap, hints);
        }
        catch (ReaderException)
        {
            return null;
        }
    }

    private static void ScanGrid(
        byte[] packed,
        int width,
        int height,
        int columns,
        int rows,
        IDictionary<DecodeHintType, object> hints,
        List<BarcodeHit> hits,
        HashSet<string> seen)
    {
        foreach (var vertical in ComputeTiles(height, rows))
        {
            foreach (var horizontal in ComputeTiles(width, columns))
            {
                var tile = CropBgra(packed, width, horizontal.Start, vertical.Start, horizontal.Length, vertical.Length);
                var luminance = new RGBLuminanceSource(tile, horizontal.Length, vertical.Length, RGBLuminanceSource.BitmapFormat.BGRA32);
                var bitmap = new BinaryBitmap(new HybridBinarizer(luminance));

                var result = TryDecodeSingle(bitmap, hints);
                if (result is null)
                {
                    continue;
                }

                Collect(new[] { result }, horizontal.Start, vertical.Start, width, height, hits, seen);
            }
        }
    }

    private static IEnumerable<(int Start, int Length)> ComputeTiles(int extent, int parts)
    {
        if (parts <= 0)
        {
            yield break;
        }

        var length = extent / parts;
        if (length < MinimumTileSize)
        {
            yield break;
        }

        var step = (int)Math.Floor(length * (1.0 - GridOverlapRatio));
        if (step < 1)
        {
            step = 1;
        }

        var last = extent - length;
        var start = 0;
        while (true)
        {
            if (start >= last)
            {
                yield return (last, length);
                yield break;
            }

            yield return (start, length);
            start += step;
        }
    }

    private static byte[] CropBgra(byte[] packed, int width, int left, int top, int tileWidth, int tileHeight)
    {
        var rowBytes = tileWidth * BytesPerPixel;
        var tile = new byte[rowBytes * tileHeight];
        for (var row = 0; row < tileHeight; row++)
        {
            var sourceIndex = ((top + row) * width + left) * BytesPerPixel;
            Buffer.BlockCopy(packed, sourceIndex, tile, row * rowBytes, rowBytes);
        }

        return tile;
    }

    private static void Collect(
        Result[] results,
        int offsetX,
        int offsetY,
        int imageWidth,
        int imageHeight,
        List<BarcodeHit> hits,
        HashSet<string> seen)
    {
        foreach (var result in results)
        {
            var hit = ToHit(result, offsetX, offsetY, imageWidth, imageHeight);
            if (hit is null)
            {
                continue;
            }

            if (IsDuplicate(hit, hits, seen))
            {
                continue;
            }

            seen.Add(BuildDedupKey(hit));
            hits.Add(hit);
        }
    }

    private static bool IsDuplicate(BarcodeHit hit, List<BarcodeHit> hits, HashSet<string> seen)
    {
        if (seen.Contains(BuildDedupKey(hit)))
        {
            return true;
        }

        var centerX = hit.X + hit.Width / 2.0;
        var centerY = hit.Y + hit.Height / 2.0;

        foreach (var existing in hits)
        {
            if (!string.Equals(existing.Text, hit.Text, StringComparison.Ordinal))
            {
                continue;
            }

            var existingX = existing.X + existing.Width / 2.0;
            var existingY = existing.Y + existing.Height / 2.0;
            if (Math.Abs(existingX - centerX) <= DedupTolerancePx && Math.Abs(existingY - centerY) <= DedupTolerancePx)
            {
                return true;
            }
        }

        return false;
    }

    private static BarcodeHit? ToHit(Result result, int offsetX, int offsetY, int imageWidth, int imageHeight)
    {
        if (string.IsNullOrEmpty(result.Text))
        {
            return null;
        }

        var x = 0;
        var y = 0;
        var width = 0;
        var height = 0;

        var points = result.ResultPoints;
        if (points is { Length: > 0 })
        {
            var minX = float.MaxValue;
            var minY = float.MaxValue;
            var maxX = float.MinValue;
            var maxY = float.MinValue;
            var hasPoint = false;

            foreach (var point in points)
            {
                if (point is null)
                {
                    continue;
                }

                var px = point.X;
                var py = point.Y;
                if (float.IsNaN(px) || float.IsNaN(py) || float.IsInfinity(px) || float.IsInfinity(py))
                {
                    continue;
                }

                hasPoint = true;
                if (px < minX)
                {
                    minX = px;
                }

                if (py < minY)
                {
                    minY = py;
                }

                if (px > maxX)
                {
                    maxX = px;
                }

                if (py > maxY)
                {
                    maxY = py;
                }
            }

            if (hasPoint)
            {
                var left = Clamp((int)Math.Floor(minX) + offsetX, 0, imageWidth);
                var top = Clamp((int)Math.Floor(minY) + offsetY, 0, imageHeight);
                var right = Clamp((int)Math.Ceiling(maxX) + offsetX, 0, imageWidth);
                var bottom = Clamp((int)Math.Ceiling(maxY) + offsetY, 0, imageHeight);

                x = left;
                y = top;
                width = Math.Max(0, right - left);
                height = Math.Max(0, bottom - top);
            }
        }

        return new BarcodeHit(result.Text!, result.BarcodeFormat.ToString(), 0, x, y, width, height);
    }

    private static string BuildDedupKey(BarcodeHit hit)
    {
        var centerX = (long)Math.Round((hit.X + hit.Width / 2.0) / DedupCellSize, MidpointRounding.AwayFromZero);
        var centerY = (long)Math.Round((hit.Y + hit.Height / 2.0) / DedupCellSize, MidpointRounding.AwayFromZero);

        return string.Concat(
            hit.Text,
            "|",
            centerX.ToString(CultureInfo.InvariantCulture),
            "|",
            centerY.ToString(CultureInfo.InvariantCulture));
    }

    private static int Clamp(int value, int min, int max)
    {
        if (value < min)
        {
            return min;
        }

        return value > max ? max : value;
    }

    private static DecodeOutcome Failure(Stopwatch stopwatch)
    {
        stopwatch.Stop();
        return new DecodeOutcome(ScanStatus.DecodeError, Array.Empty<BarcodeHit>(), stopwatch.ElapsedMilliseconds, false);
    }
}
