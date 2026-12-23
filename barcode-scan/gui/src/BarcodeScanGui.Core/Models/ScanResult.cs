using BarcodeScanGui.Core.Scanning;

namespace BarcodeScanGui.Core.Models;

/// <summary>
/// 单张图片的识别结果。<paramref name="BatchId"/> 标记结果所属批次：切换批次后旧批次仍在途的识别结果必须丢弃，
/// 否则新批次里的同名文件（<c>IMG_xxx.jpg</c> / <c>image.jpg</c> 很常见）会被旧结果覆盖。
/// </summary>
public sealed record ScanResult(
    string ImageName,
    int UploadOrder,
    ScanStatus Status,
    IReadOnlyList<BarcodeHit> Hits,
    string? ErrorMessage,
    long ElapsedMs,
    string BatchId = "");
