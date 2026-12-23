using System.Globalization;
using BarcodeScanGui.Core.Models;
using BarcodeScanGui.Core.Network;
using BarcodeScanGui.Core.Scanning;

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
    int UploadOrder = 0);

/// <summary>统计条数据。</summary>
public sealed record ScanStatistics(int UploadedImages, int RecognizedImages, int FailedImages, int CodeCount);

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

    /// <summary>默认上传画质：保持原分辨率，仅最长边超过 4000px 时由手机端等比缩小。</summary>
    public const int DefaultMaxEdge = 4000;

    public static IReadOnlyList<QualityProfile> QualityProfiles { get; } = new[]
    {
        new QualityProfile("原图优先（超过 4000px 自动缩小）（默认）", DefaultMaxEdge),
        new QualityProfile("原图（不缩放）", 0),
        new QualityProfile("最长边 3000", 3000),
    };

    /// <summary>只接受页面支持的 4000/3000；其它值（含负数、0）一律按原图处理。</summary>
    public static int NormalizeMaxEdge(int maxEdge) => maxEdge is 3000 or 4000 ? maxEdge : 0;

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
}
