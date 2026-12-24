using System.Globalization;
using System.IO;
using BarcodeScanGui.Core.Models;
using BarcodeScanGui.Core.Network;
using BarcodeScanGui.Core.Scanning;
using BarcodeScanGui.Core.Storage;

namespace BarcodeScanGui.Core.Presentation;

/// <summary>上传画质档位（界面下拉项）：<see cref="MaxEdge"/> 为 0 表示原图不缩放。</summary>
public sealed record QualityProfile(string Label, int MaxEdge);

/// <summary>
/// 结果表一行（界面增量追加用；导出仍走 <c>ResultAggregator</c>）。
/// <see cref="UploadOrder"/> 是显示排序键（上传顺序），<see cref="Seq"/> 是显示序号（1..n）。
/// </summary>
public sealed record ScanResultRow(
    int Seq,
    string Text,
    string Format,
    string SourceImage,
    int IndexInImage,
    string Status,
    int UploadOrder = 0)
{
    /// <summary>「按图片分组」视图的分组键（同一张上传图片归为一组）：由 <see cref="UploadOrder"/> 派生。</summary>
    public int GroupKey => ScanUiLogic.GroupKey(this);
}

/// <summary>统计条数据。</summary>
public sealed record ScanStatistics(int UploadedImages, int RecognizedImages, int FailedImages, int CodeCount);

/// <summary>识别情况页顶部精简汇总（已收/已识别/未识别/码数 + 平均单张耗时文案）。</summary>
public sealed record ScanRowSummary(
    int UploadedImages,
    int RecognizedImages,
    int UnrecognizedImages,
    int CodeCount,
    string AveragePerImageText);

/// <summary>
/// 界面纯逻辑：链接拼装、画质档位归一、结果行展开、状态文案与统计汇总。
/// 放在 Core（不引用 WPF），由 net8.0 测试工程直接覆盖。
/// </summary>
public static class ScanUiLogic
{
    /// <summary>未识别/解码失败行在「码内容」列的占位文案（与导出一致）。</summary>
    public const string PlaceholderText = "—";

    /// <summary>上传服务不可用（端口未绑定成功）时的状态灯文案。</summary>
    public const string ServiceUnavailableText = "服务不可用，请点新批次重试";

    /// <summary>会话尚未创建时的状态灯文案。</summary>
    public const string ServiceStoppedText = "服务未启动";

    /// <summary>8765~8775 端口全部被占用时的恢复提示（与上传服务的自动选端口区间一致）。</summary>
    public const string PortOccupiedText = "8765~8775 端口均被占用，请关闭占用程序后点新批次重试";

    /// <summary>默认上传画质：原图（桌面不再缩放，手机端仍受 16MP 画布兜底）。</summary>
    public const int DefaultMaxEdge = 0;

    /// <summary>「平均单张耗时」占位文案：还没有结果时显示（有结果用 <see cref="FormatAverageDecodeMs"/> 的实测均值）。</summary>
    public const string AverageElapsedPlaceholder = "—";

    private const double MillisecondsPerSecond = 1000;

    /// <summary>上传画质档位（默认原图；手机端只做 16MP 画布兜底，桌面不再额外缩小）。</summary>
    public static IReadOnlyList<QualityProfile> QualityProfiles { get; } = new[]
    {
        new QualityProfile("原图（不缩放）（默认）", 0),
        new QualityProfile("最长边 6000", 6000),
        new QualityProfile("最长边 4000", 4000),
        new QualityProfile("最长边 3000", 3000),
    };

    /// <summary>「立即清理」弹窗的天数按钮组：清理多少天以前的记录。</summary>
    public static IReadOnlyList<int> RetentionDaysOptions { get; } = new[] { 7, 14, 30, 60, 180 };

    /// <summary>只接受页面支持的 0（原图）/3000/4000/6000；其它值（含负数）一律按原图处理。</summary>
    public static int NormalizeMaxEdge(int maxEdge) =>
        maxEdge is 0 or 3000 or 4000 or 6000 ? maxEdge : DefaultMaxEdge;

    /// <summary>上传服务启动失败提示：端口区间被占用统一换成可执行的恢复动作，其它错误（如未检测到局域网）原样返回。</summary>
    public static string DescribeStartFailure(string? message)
    {
        if (string.IsNullOrWhiteSpace(message))
        {
            return PortOccupiedText;
        }

        return message.Contains("端口", StringComparison.Ordinal)
            && message.Contains("占用", StringComparison.Ordinal)
                ? PortOccupiedText
                : message;
    }

    /// <summary>手机访问链接：<c>http://&lt;ip&gt;:&lt;port&gt;/?t=&lt;token&gt;&amp;maxEdge=&lt;edge&gt;</c>。</summary>
    public static string BuildUploadUrl(string address, int port, string token, int maxEdge)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(address);
        ArgumentException.ThrowIfNullOrWhiteSpace(token);

        if (port is < 1 or > 65535)
        {
            throw new ArgumentOutOfRangeException(nameof(port), port, "端口必须在 1~65535 之间");
        }

        var edge = NormalizeMaxEdge(maxEdge);
        var host = address.Trim();
        return string.Format(
            CultureInfo.InvariantCulture,
            "http://{0}:{1}/?t={2}&maxEdge={3}",
            host,
            port,
            Uri.EscapeDataString(token),
            edge);
    }

    /// <summary>网卡下拉显示文案：<c>地址（网卡名）</c>。</summary>
    public static string DescribeCandidate(NetworkCandidate candidate)
    {
        ArgumentNullException.ThrowIfNull(candidate);

        var name = string.IsNullOrWhiteSpace(candidate.InterfaceName)
            ? candidate.Description
            : candidate.InterfaceName;
        return string.IsNullOrWhiteSpace(name)
            ? candidate.Address
            : string.Format(CultureInfo.InvariantCulture, "{0}（{1}）", candidate.Address, name);
    }

    /// <summary>单张图片的识别状态文案（结果表「状态」列）。</summary>
    public static string DescribeResultStatus(ScanStatus status) => status switch
    {
        ScanStatus.Ok => "已识别",
        ScanStatus.NoBarcode => "未识别",
        ScanStatus.UnsupportedFormat => "格式不支持",
        _ => "识别失败",
    };

    /// <summary>状态灯文案。已点「完成」且无在途识别时为「已完成」。</summary>
    public static string DescribeActivity(int inFlight, bool receivedAnything, bool done)
    {
        if (done && inFlight <= 0)
        {
            return "已完成";
        }

        if (inFlight > 0)
        {
            return "识别中";
        }

        return receivedAnything ? "等待上传更多或点完成" : "等待手机连接";
    }

    /// <summary>状态灯文案：端口未绑定成功（服务不可用）优先提示恢复动作，否则按上传/识别状态推导。</summary>
    public static string DescribeServiceState(int port, int inFlight, bool receivedAnything, bool done) =>
        port <= 0
            ? ServiceUnavailableText
            : DescribeActivity(inFlight, receivedAnything, done);

    /// <summary>用时文案：不足 1 小时为 <c>mm:ss</c>，否则 <c>hh:mm:ss</c>。</summary>
    public static string FormatElapsed(TimeSpan elapsed)
    {
        if (elapsed < TimeSpan.Zero)
        {
            elapsed = TimeSpan.Zero;
        }

        var totalHours = (int)elapsed.TotalHours;
        return totalHours > 0
            ? string.Format(CultureInfo.InvariantCulture, "{0:00}:{1:00}:{2:00}", totalHours, elapsed.Minutes, elapsed.Seconds)
            : string.Format(CultureInfo.InvariantCulture, "{0:00}:{1:00}", elapsed.Minutes, elapsed.Seconds);
    }

    /// <summary>把一张图片的识别结果展开成结果表行：有码按码一行，无码/失败一行状态占位。</summary>
    public static IReadOnlyList<ScanResultRow> BuildResultRows(ScanResult result, int startSeq)
    {
        ArgumentNullException.ThrowIfNull(result);

        var status = DescribeResultStatus(result.Status);
        var rows = new List<ScanResultRow>();
        if (result.Status == ScanStatus.Ok && result.Hits is { Count: > 0 })
        {
            foreach (var hit in result.Hits)
            {
                rows.Add(new ScanResultRow(
                    ++startSeq,
                    hit.Text,
                    hit.Format,
                    result.ImageName,
                    hit.IndexInImage,
                    status,
                    result.UploadOrder));
            }
        }
        else
        {
            rows.Add(new ScanResultRow(
                ++startSeq,
                PlaceholderText,
                string.Empty,
                result.ImageName,
                0,
                status,
                result.UploadOrder));
        }

        return rows;
    }

    /// <summary>
    /// 结果表插入位置：按 <see cref="ScanResultRow.UploadOrder"/> 升序、同序按
    /// <see cref="ScanResultRow.IndexInImage"/> 升序（与导出的行顺序一致）。
    /// </summary>
    public static int FindInsertIndex(IReadOnlyList<ScanResultRow> rows, int uploadOrder, int indexInImage)
    {
        ArgumentNullException.ThrowIfNull(rows);

        for (var i = 0; i < rows.Count; i++)
        {
            var row = rows[i];
            if (row.UploadOrder > uploadOrder)
            {
                return i;
            }

            if (row.UploadOrder == uploadOrder && row.IndexInImage > indexInImage)
            {
                return i;
            }
        }

        return rows.Count;
    }

    /// <summary>统计条汇总：已收图片取上传计数与结果数的较大值（重新识别不重复计图）。</summary>
    public static ScanStatistics Summarize(IReadOnlyList<ScanResult>? results, int uploadedImages)
    {
        var uploaded = Math.Max(0, uploadedImages);
        var recognized = 0;
        var failed = 0;
        var codes = 0;

        if (results is not null)
        {
            uploaded = Math.Max(uploaded, results.Count);
            foreach (var result in results)
            {
                if (result.Status == ScanStatus.Ok)
                {
                    recognized++;
                }
                else
                {
                    failed++;
                }

                codes += result.Hits?.Count ?? 0;
            }
        }

        return new ScanStatistics(uploaded, recognized, failed, codes);
    }

    /// <summary>未识别图片数：状态不是 <see cref="ScanStatus.Ok"/> 的图片数（同名只算一次，重新识别成功后不再计入）。</summary>
    public static int CountUnrecognizedImages(IReadOnlyList<ScanResult>? results)
    {
        var recognized = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var unrecognized = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

        if (results is not null)
        {
            foreach (var result in results)
            {
                if (result.Status == ScanStatus.Ok)
                {
                    recognized.Add(result.ImageName);
                }
                else
                {
                    unrecognized.Add(result.ImageName);
                }
            }
        }

        unrecognized.ExceptWith(recognized);
        return unrecognized.Count;
    }

    /// <summary>平均单张解码耗时（毫秒）：按结果集里每张图的实测耗时取均值；没有结果返回 <c>null</c>。</summary>
    public static double? AverageDecodeMs(IReadOnlyList<ScanResult>? results)
    {
        if (results is null || results.Count == 0)
        {
            return null;
        }

        var total = 0L;
        foreach (var result in results)
        {
            total += result.ElapsedMs;
        }

        return (double)total / results.Count;
    }

    /// <summary>「平均单张耗时」文案：不足 1 秒显示 <c>150 ms</c>，否则保留一位小数显示 <c>1.5 s</c>；没有结果用占位值。</summary>
    public static string FormatAverageDecodeMs(IReadOnlyList<ScanResult>? results)
    {
        var average = AverageDecodeMs(results);
        if (average is null)
        {
            return AverageElapsedPlaceholder;
        }

        var value = average.Value;
        return value < MillisecondsPerSecond
            ? string.Format(
                CultureInfo.InvariantCulture,
                "{0} ms",
                (long)Math.Round(value, MidpointRounding.AwayFromZero))
            : string.Format(CultureInfo.InvariantCulture, "{0:0.0} s", value / MillisecondsPerSecond);
    }

    /// <summary>
    /// 「按图片分组」视图的分组键：同一张上传图片（<see cref="ScanResultRow.UploadOrder"/>）归为一组。
    /// 用上传顺序而不是文件名，避免同名文件（<c>image.jpg</c> / <c>IMG_xxx.jpg</c>）被并到一组。
    /// </summary>
    public static int GroupKey(ScanResultRow row)
    {
        ArgumentNullException.ThrowIfNull(row);
        return row.UploadOrder;
    }

    /// <summary>单行是否命中搜索关键字（匹配码内容或来源图片，忽略大小写；空关键字一律命中）。</summary>
    public static bool MatchesRow(ScanResultRow row, string? keyword)
    {
        ArgumentNullException.ThrowIfNull(row);

        var trimmed = keyword?.Trim();
        if (string.IsNullOrEmpty(trimmed))
        {
            return true;
        }

        return row.Text.Contains(trimmed, StringComparison.OrdinalIgnoreCase)
            || row.SourceImage.Contains(trimmed, StringComparison.OrdinalIgnoreCase);
    }

    /// <summary>
    /// 搜索过滤（界面用 <c>ICollectionView.Filter + Refresh</c> 增量过滤；这里给测试与导出复用）：
    /// 按 <see cref="MatchesRow"/> 匹配码内容或来源图片，忽略大小写；关键字为空/空白时原样返回全部行。
    /// </summary>
    public static IReadOnlyList<ScanResultRow> FilterRows(IReadOnlyList<ScanResultRow>? rows, string? keyword)
    {
        if (rows is null)
        {
            return Array.Empty<ScanResultRow>();
        }

        if (string.IsNullOrWhiteSpace(keyword))
        {
            return rows;
        }

        var matched = new List<ScanResultRow>();
        foreach (var row in rows)
        {
            if (MatchesRow(row, keyword))
            {
                matched.Add(row);
            }
        }

        return matched;
    }

    /// <summary>
    /// 识别情况页的精简汇总：已收 = 结果表里出现过的图片数（按来源图片去重）；
    /// 已识别 = 至少有一行真实码内容的图片数；未识别 = 只有占位行的图片数；
    /// 码数 = 非占位行数；平均单张耗时由调用方传入（见 <see cref="FormatAverageDecodeMs"/>），缺省为占位值。
    /// </summary>
    public static ScanRowSummary Summarize(IReadOnlyList<ScanResultRow>? rows, string? averagePerImageText = null)
    {
        var recognized = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var unrecognized = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var codes = 0;

        if (rows is not null)
        {
            foreach (var row in rows)
            {
                if (string.Equals(row.Text, PlaceholderText, StringComparison.Ordinal))
                {
                    unrecognized.Add(row.SourceImage);
                    continue;
                }

                codes++;
                recognized.Add(row.SourceImage);
            }
        }

        // 同一张图既可能已被判为未识别、又在重新识别后出现真实码（以出现真实码为准）。
        foreach (var name in recognized)
        {
            unrecognized.Remove(name);
        }

        return new ScanRowSummary(
            recognized.Count + unrecognized.Count,
            recognized.Count,
            unrecognized.Count,
            codes,
            averagePerImageText ?? AverageElapsedPlaceholder);
    }

    // ==================== 设置与清理（Task 6 / Task 7 的可测逻辑） ====================

    /// <summary>
    /// 偏好 → 控件值的归一映射（概览页加载时回填）：天数以文本喂给文本框、画质给下拉索引。
    /// 传入的偏好先按 <see cref="AppPreferences.Normalize"/> 归一，界面不会显示越界值。
    /// </summary>
    public static PreferencesControls ToControls(AppPreferences preferences)
    {
        ArgumentNullException.ThrowIfNull(preferences);

        var normalized = preferences.Normalize();
        return new PreferencesControls(
            normalized.ImageRetentionDays.ToString(CultureInfo.InvariantCulture),
            normalized.BatchRetentionDays.ToString(CultureInfo.InvariantCulture),
            normalized.AutoCleanupEnabled,
            normalized.MaxEdge,
            QualityIndexOf(normalized.MaxEdge),
            normalized.SaveOriginals,
            normalized.AutoExport);
    }

    /// <summary>控件值 → 偏好（修改即保存用）：天数按 <see cref="ParseDays"/> 归一，画质按 <see cref="NormalizeMaxEdge"/> 归一。</summary>
    public static AppPreferences FromControls(
        string? imageDaysText,
        string? batchDaysText,
        bool autoCleanupEnabled,
        int maxEdge,
        bool saveOriginals,
        bool autoExport,
        AppPreferences? fallback = null)
    {
        var basis = (fallback ?? AppPreferences.Default).Normalize();
        return new AppPreferences(
            ParseDays(imageDaysText, basis.ImageRetentionDays),
            ParseDays(batchDaysText, basis.BatchRetentionDays),
            autoCleanupEnabled,
            NormalizeMaxEdge(maxEdge),
            saveOriginals,
            autoExport).Normalize();
    }

    /// <summary>画质档位在 <see cref="QualityProfiles"/> 里的索引（非法值按原图，即索引 0）。</summary>
    public static int QualityIndexOf(int maxEdge)
    {
        var edge = NormalizeMaxEdge(maxEdge);
        for (var i = 0; i < QualityProfiles.Count; i++)
        {
            if (QualityProfiles[i].MaxEdge == edge)
            {
                return i;
            }
        }

        return 0;
    }

    /// <summary>
    /// 天数文本框解析：空白或非数字回退 <paramref name="fallback"/>；
    /// 数字按 <see cref="AppPreferences.MaxRetentionDays"/> 归一（负数为 0 = 关闭该条规则）。
    /// </summary>
    public static int ParseDays(string? text, int fallback)
    {
        var safeFallback = Math.Clamp(fallback, 0, AppPreferences.MaxRetentionDays);
        if (string.IsNullOrWhiteSpace(text))
        {
            return safeFallback;
        }

        return int.TryParse(text.Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out var days)
            ? Math.Clamp(days, 0, AppPreferences.MaxRetentionDays)
            : safeFallback;
    }

    /// <summary>
    /// 天数输入框归一化回填（只在失焦/回车时调用，避免 500ms 防抖保存期间回填打断键入）：
    /// 空白视为「还在输入」，返回 <c>null</c> 表示不回填；其它值按 <see cref="ParseDays"/> 归一（非法/越界/负数收敛到合法值）。
    /// </summary>
    public static string? NormalizeDaysText(string? text, int fallback)
    {
        if (string.IsNullOrWhiteSpace(text))
        {
            return null;
        }

        return ParseDays(text, fallback).ToString(CultureInfo.InvariantCulture);
    }

    /// <summary>「立即清理」预览文案：一个批次目录算一份记录（负数按 0）。</summary>
    public static string CleanupDescription(int count) => string.Format(
        CultureInfo.InvariantCulture,
        "将清理 {0} 份记录（整批目录）",
        Math.Max(0, count));

    /// <summary>概览页「上次清理结果」文案：时间 + 移入回收站的数量（有失败项时单列）。</summary>
    public static string DescribeLastCleanup(DateTime at, int deletedRecords, int failedRecords)
    {
        var deleted = Math.Max(0, deletedRecords);
        var failed = Math.Max(0, failedRecords);
        var text = string.Format(
            CultureInfo.InvariantCulture,
            "上次清理：{0} · 移入回收站 {1} 份记录",
            at.ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture),
            deleted);

        return failed > 0
            ? text + string.Format(CultureInfo.InvariantCulture, "（{0} 份失败）", failed)
            : text;
    }

    /// <summary>
    /// 手动清理计划：按「N 天以前」一次性算清，整批目录删除优先（一个批次目录 = 一份记录）。
    /// 当天批次与当前批次由 <see cref="RetentionPolicy"/> 保护，永不进计划。
    /// </summary>
    public static RetentionPlan PlanCleanup(
        IReadOnlyList<BatchFolder> batches,
        DateTime now,
        int days,
        string? currentBatchPath)
    {
        var normalized = Math.Clamp(days, 0, AppPreferences.MaxRetentionDays);
        return RetentionPolicy.Plan(batches, now, normalized, normalized, currentBatchPath);
    }

    /// <summary>计划里的记录数（批次目录数）：预览数字与实际删除条数同一口径。</summary>
    public static int CountCleanupRecords(RetentionPlan plan)
    {
        ArgumentNullException.ThrowIfNull(plan);
        return plan.BatchesToDelete.Count + plan.ImagesToClear.Count;
    }

    /// <summary>
    /// 计划里真正还存在的记录数：批次目录或 images 目录已不存在的一律不计入，
    /// 避免预览把「早就没了」的目录也算成「将清理」。
    /// </summary>
    public static int CountExistingCleanupRecords(RetentionPlan plan)
    {
        ArgumentNullException.ThrowIfNull(plan);

        var count = 0;
        foreach (var path in plan.BatchesToDelete)
        {
            if (Directory.Exists(path))
            {
                count++;
            }
        }

        foreach (var path in plan.ImagesToClear)
        {
            if (Directory.Exists(path))
            {
                count++;
            }
        }

        return count;
    }

    /// <summary>
    /// 清理结果文案：计划数与实际清理数（移入回收站）一起给出；两者不一致时写明差异原因
    /// （失败或被占用 / 目录已不存在），避免只报一个数字让人误判成全部清完。
    /// </summary>
    public static string DescribeCleanupOutcome(int planned, int deleted, int failedRecords)
    {
        var plannedRecords = Math.Max(0, planned);
        var deletedRecords = Math.Max(0, deleted);
        var failed = Math.Max(0, failedRecords);

        var text = string.Format(
            CultureInfo.InvariantCulture,
            "计划 {0} 份记录，实际清理 {1} 份",
            plannedRecords,
            deletedRecords);

        if (failed > 0)
        {
            return text + string.Format(CultureInfo.InvariantCulture, "（{0} 份失败）", failed);
        }

        return deletedRecords < plannedRecords
            ? text + string.Format(CultureInfo.InvariantCulture, "（{0} 份已不存在）", plannedRecords - deletedRecords)
            : text;
    }
}

/// <summary>概览页设置控件值（由 <see cref="ScanUiLogic.ToControls"/> 生成，加载时回填界面）。</summary>
public sealed record PreferencesControls(
    string ImageDaysText,
    string BatchDaysText,
    bool AutoCleanupEnabled,
    int MaxEdge,
    int QualityIndex,
    bool SaveOriginals,
    bool AutoExport);
