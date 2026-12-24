using BarcodeScanGui.Core.Models;

namespace BarcodeScanGui.Core.Excel;

/// <summary>
/// Excel 列集（spec §11）：<c>序号 | 码内容 | 码类型 | 来源图片 | 图内序号 | 状态</c>，去重合并模式额外加 <c>出现次数</c>。
/// 「来源图片」列里每张来源图后跟 <c>#</c> + 该图内的序号（如 <c>IMG_4609.jpg#2；IMG_4602.jpg#4</c>），表头标注这一点以免误读。
/// </summary>
public static class ExcelColumns
{
    public const string Seq = "序号";
    public const string Text = "码内容";
    public const string Format = "码类型";
    public const string SourceImages = "来源图片（#图内序号）";
    public const string IndexInImage = "图内序号";
    public const string Status = "状态";
    public const string Occurrences = "出现次数";

    public static int CountFor(DedupMode mode) => mode == DedupMode.Deduplicate ? 7 : 6;

    /// <summary>按去重模式返回列集（每次返回新列表，调用方可安全持有）。</summary>
    public static IReadOnlyList<SheetColumn> For(DedupMode mode)
    {
        var columns = new List<SheetColumn>(CountFor(mode))
        {
            new(Seq, 8.5),
            new(Text, 30),
            new(Format, 14),
            new(SourceImages, 40),
            new(IndexInImage, 10),
            new(Status, 12),
        };

        if (mode == DedupMode.Deduplicate)
        {
            columns.Add(new SheetColumn(Occurrences, 10));
        }

        return columns;
    }
}
