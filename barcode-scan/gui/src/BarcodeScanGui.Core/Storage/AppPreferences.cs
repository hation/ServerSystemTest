namespace BarcodeScanGui.Core.Storage;

/// <summary>
/// 界面偏好（非凭据，明文 JSON 持久化）：图片保留天数、整批保留天数、自动清理开关、
/// 上传画质长边、保存原图、自动导出。<c>0</c> 表示关闭对应规则（画质 <c>0</c> 表示原图不缩放）。
/// </summary>
public sealed record AppPreferences(
    int ImageRetentionDays,
    int BatchRetentionDays,
    bool AutoCleanupEnabled,
    int MaxEdge,
    bool SaveOriginals,
    bool AutoExport)
{
    public const int DefaultImageRetentionDays = 30;
    public const int DefaultBatchRetentionDays = 90;
    public const int DefaultMaxEdge = 0;
    public const int MaxRetentionDays = 3650;

    /// <summary>允许的画质长边档位：0（原图）/ 3000 / 4000 / 6000。</summary>
    public static IReadOnlyList<int> AllowedMaxEdges { get; } = new[] { 0, 3000, 4000, 6000 };

    /// <summary>默认偏好：图片 30 天 / 整批 90 天 / 自动清理开 / 原图 / 保存原图 / 自动导出。</summary>
    public static AppPreferences Default { get; } = new(
        DefaultImageRetentionDays,
        DefaultBatchRetentionDays,
        true,
        DefaultMaxEdge,
        true,
        true);

    /// <summary>把非法值动到合法范围：天数负数归 0、超过 3650 归 3650；画质非法归 0（原图）。</summary>
    public AppPreferences Normalize() => new(
        NormalizeDays(ImageRetentionDays),
        NormalizeDays(BatchRetentionDays),
        AutoCleanupEnabled,
        NormalizeMaxEdge(MaxEdge),
        SaveOriginals,
        AutoExport);

    private static int NormalizeDays(int days) => Math.Clamp(days, 0, MaxRetentionDays);

    private static int NormalizeMaxEdge(int maxEdge) => maxEdge switch
    {
        0 or 3000 or 4000 or 6000 => maxEdge,
        _ => DefaultMaxEdge,
    };
}
