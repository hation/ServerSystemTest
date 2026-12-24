namespace BarcodeScanGui.Core.Scanning;

/// <summary>
/// 解码参数。默认值即 v2 口径：长边上限 12000、阶梯 <c>1/2 → 全图 → 2×2 → 3×3</c>（网格 15% 重叠、块 &lt; 24px 跳过）。
/// </summary>
public sealed class DecodeOptions
{
    /// <summary>解码长边上限：异常大图先整体缩小到该长边，避免内存与耗时失控（正常手机照片远小于此值）。</summary>
    public const int DefaultMaxDecodeEdge = 12000;

    /// <summary>网格兜底的最小块边长（像素）。块小于该值时不再切分，避免对极小图做无意义的网格扫描。</summary>
    public const int DefaultGridTileMinPixels = 24;

    /// <summary>网格切分的相邻块重叠比例（0.15 = 15%），保证跨块边界的码仍有完整落入某一块的机会。</summary>
    public const double DefaultGridOverlapRatio = 0.15;

    /// <summary>
    /// 命中数停止阈值：某一级阶梯已识别到该数量的码即停止后续重活（全图/网格），
    /// 避免"已经认够了还去逐块重扫"。取 4 是 v1 网格兜底的触发口径（&lt; 4 时才做网格）。
    /// </summary>
    public const int DefaultStopThresholdHits = 4;

    public static DecodeOptions Default { get; } = new DecodeOptions();

    /// <summary>长边上限（像素）；<c>&lt;= 0</c> 表示不限制。</summary>
    public int MaxDecodeEdge { get; init; } = DefaultMaxDecodeEdge;

    /// <summary>缩放阶梯（相对原图的比例），默认 1/2 预扫后看全图。</summary>
    public IReadOnlyList<double> ScaleLadder { get; init; } = new[] { 0.5, 1.0 };

    /// <summary>网格阶梯（每边切分数），默认 2×2 后 3×3。</summary>
    public IReadOnlyList<int> GridLadder { get; init; } = new[] { 2, 3 };

    /// <summary>网格相邻块重叠比例。</summary>
    public double GridOverlapRatio { get; init; } = DefaultGridOverlapRatio;

    /// <summary>网格最小块边长；小于该值的切分直接跳过。</summary>
    public int GridTileMinPixels { get; init; } = DefaultGridTileMinPixels;

    /// <summary>命中数停止阈值，默认 <see cref="DefaultStopThresholdHits"/>。</summary>
    public int StopThresholdHits { get; init; } = DefaultStopThresholdHits;
}
