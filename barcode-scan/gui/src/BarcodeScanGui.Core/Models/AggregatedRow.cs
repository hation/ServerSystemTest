namespace BarcodeScanGui.Core.Models;

public enum DedupMode
{
    Deduplicate,
    KeepAll
}

public sealed record AggregatedRow(
    int Seq,
    string Text,
    string Format,
    string SourceImages,
    int IndexInImage,
    string Status,
    int Occurrences);
