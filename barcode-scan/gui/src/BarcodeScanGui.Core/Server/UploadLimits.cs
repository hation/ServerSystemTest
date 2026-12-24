namespace BarcodeScanGui.Core.Server;

/// <summary>
/// 上传服务的硬性上限（v2：单张 80MB、同时在途 8）。集中定义，避免常量散落在 GUI 与 Core 两边。
/// 单请求体积上限仍由 <see cref="UploadServerOptions.MaxBodyBytes"/> 传入服务，这里给出默认值。
/// </summary>
public static class UploadLimits
{
    /// <summary>单个请求体上限：80MB（高分辨率照片原图通常 10～40MB，留足余量）。</summary>
    public const long MaxBodyBytes = 80L * 1024 * 1024;

    /// <summary>同时在途上传数上限（供集成任务引用）。</summary>
    public const int MaxRequestsInFlight = 8;
}
