using System.Diagnostics;
using System.Globalization;
using ZXing;
using ZXing.Common;
using ZXing.Multi;
using ZXing.Multi.QrCode;

namespace BarcodeScanGui.Core.Scanning;

/// <summary>
/// 解码入口。v2 主路径是 8bit 灰度（<see cref="Decode(ReadOnlySpan{byte}, int, int, DecodeOptions?)"/>），
/// 阶梯为 <c>1/2 长边 → 全图 → 2×2 网格 → 3×3 网格</c>，任一级新增命中数达到
/// <see cref="DecodeOptions.StopThresholdHits"/> 即停止后续重活；跨级命中用同一套去重键合并。
/// 保留 v1 的 BGRA32 入口（内部一次转灰度）供兼容与测试。
/// </summary>
public static class BarcodeDecoder
{
    private const long SlowThresholdMs = 15000;
    private const int DedupCellSize = 8;
    private const int DedupTolerancePx = 16;
    private const int BytesPerPixel = 4;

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

    /// <summary>v1 兼容入口：BGRA32 像素缓冲，内部一次性转灰度后走 v2 阶梯。</summary>
    public static DecodeOutcome Decode(byte[] bgra32, int width, int height, int stride)
    {
        var stopwatch = Stopwatch.StartNew();

        if (!TryPackBuffer(bgra32, width, height, stride, out var packed))
        {
            return Failure(stopwatch, null);
        }

        byte[] gray;
        try
        {
            gray = GrayConverter.FromBgra32(packed, width, height, width * BytesPerPixel);
        }
        catch (Exception)
        {
            return Failure(stopwatch, null);
        }

        return DecodeCore(gray, width, height, DecodeOptions.Default, stopwatch);
    }

    /// <summary>
    /// v2 主入口：8bit 灰度（<c>1 字节/像素</c>、行优先、无行尾填充）。缓冲不足或尺寸非法时返回
    /// <see cref="ScanStatus.DecodeError"/>，不抛异常。
    /// </summary>
    public static DecodeOutcome Decode(ReadOnlySpan<byte> gray, int width, int height, DecodeOptions? options = null)
    {
        var stopwatch = Stopwatch.StartNew();
        var effective = options ?? DecodeOptions.Default;

        if (width <= 0 || height <= 0 || gray.Length < (long)width * height)
        {
            return Failure(stopwatch, null);
        }

        byte[] source;

        // ZXing 的 LuminanceSource 只接受 byte[]，故 span 一律先拷成数组（长度恰好时仍是一次拷贝，16MP 约 16MB）。
        if (gray.Length == width * height)
        {
            source = gray.ToArray();
        }
        else
        {
            source = gray.Slice(0, width * height).ToArray();
        }

        return DecodeCore(source, width, height, effective, stopwatch);
    }

    private static DecodeOutcome DecodeCore(byte[] gray, int sourceWidth, int sourceHeight, DecodeOptions options, Stopwatch stopwatch)
    {
        var stages = new List<DecodeStage>();
        var hits = new List<BarcodeHit>();
        var seen = new HashSet<string>(StringComparer.Ordinal);
        var gridTiles = 0;

        try
        {
            var hints = CreateHints();

            // MaxDecodeEdge 保护：异常大图先整体缩到长边上限（正常手机照片不会触发）。
            var maxEdge = options.MaxDecodeEdge > 0 ? options.MaxDecodeEdge : int.MaxValue;
            var width = sourceWidth;
            var height = sourceHeight;
            if (Math.Max(width, height) > maxEdge)
            {
                var ratio = (double)maxEdge / Math.Max(width, height);
                var clampedWidth = Math.Max(1, (int)Math.Round(width * ratio));
                var clampedHeight = Math.Max(1, (int)Math.Round(height * ratio));
                gray = GrayConverter.Downscale(gray, width, height, clampedWidth, clampedHeight);
                width = clampedWidth;
                height = clampedHeight;
            }

            var minimumSide = options.GridTileMinPixels > 0 ? options.GridTileMinPixels : DecodeOptions.DefaultGridTileMinPixels;
            var threshold = options.StopThresholdHits > 0 ? options.StopThresholdHits : DecodeOptions.DefaultStopThresholdHits;
            var stopped = false;

            // 阶梯 1：1/2 长边预扫 → 全图。重复档位（如长边已被 MaxDecodeEdge 缩小）跳过。
            var previousWidth = -1;
            var previousHeight = -1;
            foreach (var scale in SafeLadder(options.ScaleLadder))
            {
                if (stopped)
                {
                    break;
                }

                var stageWidth = Math.Max(1, (int)Math.Round(width * scale));
                var stageHeight = Math.Max(1, (int)Math.Round(height * scale));

                // 缩放档不设最小边长门槛：小图（如 20×20 的码图）也要尝试全图解码，
                // GridTileMinPixels 只约束网格切块，避免"图小就整张不解"。
                if (stageWidth == previousWidth && stageHeight == previousHeight)
                {
                    continue;
                }

                previousWidth = stageWidth;
                previousHeight = stageHeight;

                var view = stageWidth == width && stageHeight == height
                    ? gray
                    : GrayConverter.Downscale(gray, width, height, stageWidth, stageHeight);

                var stageWatch = Stopwatch.StartNew();
                var before = hits.Count;
                var bitmap = new BinaryBitmap(new HybridBinarizer(new GrayLuminanceSource(view, stageWidth, stageHeight)));

                // 缩放档的命中坐标要映回全图坐标，跨档去重键才能合并同一张码。
                var toFullScale = 1.0 / scale;
                Collect(TryDecodeGenericMultiple(bitmap, hints), 0, 0, width, height, hits, seen, toFullScale);
                if (hits.Count - before <= 1)
                {
                    Collect(TryDecodeQrMultiple(bitmap, hints), 0, 0, width, height, hits, seen, toFullScale);
                }

                stageWatch.Stop();
                stages.Add(new DecodeStage(StageName(scale), stageWidth, stageHeight, hits.Count - before, stageWatch.ElapsedMilliseconds));
                if (hits.Count >= threshold)
                {
                    stopped = true;
                }
            }

            // 阶梯 2：2×2 → 3×3 网格兜底（15% 重叠，块 < GridTileMinPixels 跳过）。
            foreach (var parts in SafeGridLadder(options.GridLadder))
            {
                if (stopped)
                {
                    break;
                }

                var stageWatch = Stopwatch.StartNew();
                var before = hits.Count;
                var tiles = 0;
                foreach (var vertical in ComputeTiles(height, parts, minimumSide, options.GridOverlapRatio))
                {
                    foreach (var horizontal in ComputeTiles(width, parts, minimumSide, options.GridOverlapRatio))
                    {
                        var tile = GrayConverter.Crop(gray, width, height, horizontal.Start, vertical.Start, horizontal.Length, vertical.Length);
                        tiles++;

                        var bitmap = new BinaryBitmap(new HybridBinarizer(new GrayLuminanceSource(tile, horizontal.Length, vertical.Length)));
                        var result = TryDecodeSingle(bitmap, hints);
                        if (result is null)
                        {
                            continue;
                        }

                        Collect(new[] { result }, horizontal.Start, vertical.Start, width, height, hits, seen);
                    }
                }

                gridTiles += tiles;
                stageWatch.Stop();
                stages.Add(new DecodeStage($"grid{parts}x{parts}", width, height, hits.Count - before, stageWatch.ElapsedMilliseconds));
                if (hits.Count >= threshold)
                {
                    stopped = true;
                }
            }

            stopwatch.Stop();
            var elapsed = stopwatch.ElapsedMilliseconds;
            var diagnostics = new DecodeDiagnostics(sourceWidth, sourceHeight, width, height, stages, gridTiles);

            if (hits.Count == 0)
            {
                return new DecodeOutcome(ScanStatus.NoBarcode, Array.Empty<BarcodeHit>(), elapsed, elapsed > SlowThresholdMs, diagnostics);
            }

            var ordered = OrderHits(hits);

            return new DecodeOutcome(ScanStatus.Ok, ordered, elapsed, elapsed > SlowThresholdMs, diagnostics);
        }
        catch (Exception)
        {
            stopwatch.Stop();
            return new DecodeOutcome(
                ScanStatus.DecodeError,
                Array.Empty<BarcodeHit>(),
                stopwatch.ElapsedMilliseconds,
                false,
                new DecodeDiagnostics(sourceWidth, sourceHeight, sourceWidth, sourceHeight, stages, gridTiles));
        }
    }

    /// <summary>
    /// 命中排序：先按行（Y 从上到下），同一行内按列（X 从左到右），并依此编号 <c>IndexInImage</c>
    /// （Excel「图内序号」依赖该语义，故不能改成按 X、Y 字典序硬比）。
    /// <para>
    /// 同一行的判定用纵向区间重叠比例，而不是精确的 Y 比较：缩放档的命中坐标要乘 <c>1/scale</c> 再取整，
    /// 同一行左右两个码的 Y 会差 1~2px；若严格按 Y 先比，右码会因 Y 小 1px 被排到左码前面。
    /// </para>
    /// </summary>
    private static List<BarcodeHit> OrderHits(List<BarcodeHit> hits)
    {
        var rows = new List<List<BarcodeHit>>();
        foreach (var hit in hits.OrderBy(h => h.Y).ThenBy(h => h.X))
        {
            var row = rows.FirstOrDefault(existing => existing.Any(member => IsSameRow(member, hit)));
            if (row is null)
            {
                rows.Add(new List<BarcodeHit> { hit });
            }
            else
            {
                row.Add(hit);
            }
        }

        var ordered = new List<BarcodeHit>(hits.Count);
        foreach (var row in rows.OrderBy(row => row.Min(hit => hit.Y)))
        {
            ordered.AddRange(row.OrderBy(hit => hit.X).ThenBy(hit => hit.Y));
        }

        return ordered.Select((hit, index) => hit with { IndexInImage = index + 1 }).ToList();
    }

    /// <summary>同一行判定：纵向区间重叠 ≥ 较矮者的 50%；高度缺失时退化为 Y 相差不超过一个去重网格。</summary>
    private static bool IsSameRow(BarcodeHit first, BarcodeHit second)
    {
        if (first.Height <= 0 || second.Height <= 0)
        {
            return Math.Abs(first.Y - second.Y) <= DedupCellSize;
        }

        var overlap = Math.Min(first.Y + first.Height, second.Y + second.Height) - Math.Max(first.Y, second.Y);
        return overlap >= Math.Min(first.Height, second.Height) / 2.0;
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

    private static IEnumerable<double> SafeLadder(IReadOnlyList<double>? ladder)
    {
        var used = new List<double>();
        if (ladder is not null)
        {
            foreach (var scale in ladder)
            {
                if (scale <= 0 || double.IsNaN(scale) || double.IsInfinity(scale) || scale > 1.0)
                {
                    continue;
                }

                used.Add(scale);
            }
        }

        // 阶梯必须以全图为兜底：调用方给定的档位全部无效时回到全图，避免"只看半图"漏码。
        if (used.Count == 0 || used[used.Count - 1] < 1.0)
        {
            used.Add(1.0);
        }

        return used;
    }

    private static IEnumerable<int> SafeGridLadder(IReadOnlyList<int>? ladder)
    {
        if (ladder is null)
        {
            yield break;
        }

        foreach (var parts in ladder)
        {
            if (parts >= 2)
            {
                yield return parts;
            }
        }
    }

    private static string StageName(double scale)
    {
        if (Math.Abs(scale - 0.5) < 1e-9)
        {
            return "half";
        }

        if (Math.Abs(scale - 1.0) < 1e-9)
        {
            return "full";
        }

        return "scale" + scale.ToString("0.##", CultureInfo.InvariantCulture);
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

    private static IEnumerable<(int Start, int Length)> ComputeTiles(int extent, int parts, int minimumTilePixels, double overlapRatio)
    {
        if (parts <= 0)
        {
            yield break;
        }

        var length = extent / parts;
        if (length < minimumTilePixels)
        {
            yield break;
        }

        var ratio = overlapRatio is > 0 and < 1 ? overlapRatio : DecodeOptions.DefaultGridOverlapRatio;
        var step = (int)Math.Floor(length * (1.0 - ratio));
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

    private static void Collect(
        Result[] results,
        int offsetX,
        int offsetY,
        int imageWidth,
        int imageHeight,
        List<BarcodeHit> hits,
        HashSet<string> seen,
        double coordinateScale = 1.0)
    {
        foreach (var result in results)
        {
            var hit = ToHit(result, offsetX, offsetY, imageWidth, imageHeight, coordinateScale);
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

    private static BarcodeHit? ToHit(Result result, int offsetX, int offsetY, int imageWidth, int imageHeight, double coordinateScale = 1.0)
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
                var left = Clamp((int)Math.Floor(minX * coordinateScale) + offsetX, 0, imageWidth);
                var top = Clamp((int)Math.Floor(minY * coordinateScale) + offsetY, 0, imageHeight);
                var right = Clamp((int)Math.Ceiling(maxX * coordinateScale) + offsetX, 0, imageWidth);
                var bottom = Clamp((int)Math.Ceiling(maxY * coordinateScale) + offsetY, 0, imageHeight);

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

    private static DecodeOutcome Failure(Stopwatch stopwatch, DecodeDiagnostics? diagnostics)
    {
        stopwatch.Stop();
        return new DecodeOutcome(ScanStatus.DecodeError, Array.Empty<BarcodeHit>(), stopwatch.ElapsedMilliseconds, false, diagnostics);
    }
}
