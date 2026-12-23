namespace BarcodeScanGui.Core.Server;

public sealed record UploadServerOptions(
    string Token,
    int StartPort,
    int PortAttempts,
    string ImagesDirectory,
    string UploadPageHtml,
    long MaxBodyBytes)
{
    /// <summary>监听地址，默认绑定全部网卡（0.0.0.0）。</summary>
    public string BindAddress { get; init; } = "0.0.0.0";
}
