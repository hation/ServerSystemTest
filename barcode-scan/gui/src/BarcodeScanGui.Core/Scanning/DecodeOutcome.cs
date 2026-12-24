namespace BarcodeScanGui.Core.Scanning;

public record DecodeOutcome(
    ScanStatus Status,
    IReadOnlyList<BarcodeHit> Hits,
    long ElapsedMs,
    bool Slow,
    DecodeDiagnostics? Diagnostics = null);
