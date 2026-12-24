namespace BarcodeScanGui.Core.Models;

public enum DedupMode
{
    Deduplicate,
    KeepAll
}

/// <summary>
/// 聚合后的一行（导出与界面共用）。<paramref name="SourceImages"/> 为「图名#图内序号」按出现顺序用「；」拼接的文本；
/// <paramref name="SourceIndexes"/> 与其中的图名一一对应（同一张图里出现多次只保留首次序号）；
/// <paramref name="IndexInImage"/> 为首个来源图的图内序号，<paramref name="Occurrences"/> 为命中总数。
/// </summary>
public sealed record AggregatedRow(
    int Seq,
    string Text,
    string Format,
    string SourceImages,
    IReadOnlyList<int> SourceIndexes,
    int IndexInImage,
    string Status,
    int Occurrences);
