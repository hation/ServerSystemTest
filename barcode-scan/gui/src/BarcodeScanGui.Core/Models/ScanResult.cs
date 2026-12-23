using BarcodeScanGui.Core.Scanning;

namespace BarcodeScanGui.Core.Models;

public sealed record ScanResult(
    string ImageName,
    int UploadOrder,
    ScanStatus Status,
    IReadOnlyList<BarcodeHit> Hits,
    string? ErrorMessage,
    long ElapsedMs);
