using System.Globalization;
using BarcodeScanGui.Core.Models;
using BarcodeScanGui.Core.Scanning;

namespace BarcodeScanGui.Core.Aggregation;

public static class ResultAggregator
{
    private const string Placeholder = "—";
    private const string SourceSeparator = "；";
    private const string SourceIndexMarker = "#";
    private const string RecognizedStatus = "已识别";

    public static IReadOnlyList<AggregatedRow> Aggregate(IReadOnlyList<ScanResult> results, DedupMode mode)
    {
        ArgumentNullException.ThrowIfNull(results);

        var drafts = new List<DraftRow>();
        var dedupIndex = mode == DedupMode.Deduplicate
            ? new Dictionary<string, DraftRow>(StringComparer.Ordinal)
            : null;

        foreach (var result in results.OrderBy(r => r.UploadOrder).ThenBy(FirstHitIndex))
        {
            if (result.Status != ScanStatus.Ok)
            {
                var failedRow = new DraftRow(Placeholder, string.Empty, 0, FailedStatusText(result.Status), 1);
                failedRow.AddSource(result.ImageName, 0);
                drafts.Add(failedRow);
                continue;
            }

            foreach (var hit in result.Hits.OrderBy(h => h.IndexInImage))
            {
                if (dedupIndex is null)
                {
                    var singleRow = new DraftRow(hit.Text, hit.Format, hit.IndexInImage, RecognizedStatus, 1);
                    singleRow.AddSource(result.ImageName, hit.IndexInImage);
                    drafts.Add(singleRow);
                }
                else if (dedupIndex.TryGetValue(hit.Text, out var mergedRow))
                {
                    mergedRow.Occurrences++;
                    mergedRow.AddSource(result.ImageName, hit.IndexInImage);
                }
                else
                {
                    var createdRow = new DraftRow(hit.Text, hit.Format, hit.IndexInImage, RecognizedStatus, 1);
                    createdRow.AddSource(result.ImageName, hit.IndexInImage);
                    dedupIndex.Add(hit.Text, createdRow);
                    drafts.Add(createdRow);
                }
            }
        }

        var rows = new List<AggregatedRow>(drafts.Count);
        for (var i = 0; i < drafts.Count; i++)
        {
            var draft = drafts[i];
            rows.Add(new AggregatedRow(
                i + 1,
                draft.Text,
                draft.Format,
                FormatSources(draft.Sources),
                draft.Sources.Select(source => source.Index).ToArray(),
                draft.IndexInImage,
                draft.Status,
                draft.Occurrences));
        }

        return rows;
    }

    /// <summary>
    /// 「来源图片」列文本：<c>图名#图内序号</c>，多张按出现（上传）顺序用「；」分隔；
    /// 未识别图没有图内序号（0），只写图名。
    /// </summary>
    private static string FormatSources(IReadOnlyList<(string Image, int Index)> sources)
    {
        var parts = new List<string>(sources.Count);
        foreach (var source in sources)
        {
            parts.Add(source.Index > 0
                ? source.Image + SourceIndexMarker + source.Index.ToString(CultureInfo.InvariantCulture)
                : source.Image);
        }

        return string.Join(SourceSeparator, parts);
    }

    private static int FirstHitIndex(ScanResult result) =>
        result.Hits.Count == 0 ? 0 : result.Hits.Min(h => h.IndexInImage);

    private static string FailedStatusText(ScanStatus status) => status switch
    {
        ScanStatus.NoBarcode => "未识别",
        ScanStatus.UnsupportedFormat => "格式不支持",
        ScanStatus.DecodeError => "解码错误",
        _ => RecognizedStatus,
    };

    private sealed class DraftRow
    {
        private HashSet<string>? _sourceSet;

        public DraftRow(string text, string format, int indexInImage, string status, int occurrences)
        {
            Text = text;
            Format = format;
            IndexInImage = indexInImage;
            Status = status;
            Occurrences = occurrences;
        }

        public string Text { get; }

        public string Format { get; }

        public int IndexInImage { get; }

        public string Status { get; }

        public int Occurrences { get; set; }

        public List<(string Image, int Index)> Sources { get; } = new();

        /// <summary>
        /// 记录一次来源：同一张图只登记一次（保留该图内首次命中的序号），避免合并行出现"同一张图两个序号"。
        /// </summary>
        public void AddSource(string imageName, int indexInImage)
        {
            _sourceSet ??= new HashSet<string>(StringComparer.Ordinal);
            if (_sourceSet.Add(imageName))
            {
                Sources.Add((imageName, indexInImage));
            }
        }
    }
}
