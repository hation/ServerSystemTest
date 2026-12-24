namespace BarcodeScanGui.Core.Scanning;

/// <summary>解码阶梯中的一级（如 <c>half</c> / <c>full</c> / <c>grid2x2</c>）的执行结果。<paramref name="Hits"/> 为该级新增命中数（已跨级去重）。</summary>
public sealed record DecodeStage(string Name, int Width, int Height, int Hits, long ElapsedMs);

/// <summary>
/// 单张图的解码诊断信息：原尺寸、实际解码尺寸、逐级命中数、网格块数。
/// 用于证明「没裁剪 / 没缩过头」，也便于以后定位漏码（不参与合成与导出）。
/// </summary>
public sealed record DecodeDiagnostics(
    int SourceWidth,
    int SourceHeight,
    int DecodeWidth,
    int DecodeHeight,
    IReadOnlyList<DecodeStage> Stages,
    int GridTilesScanned)
{
    /// <summary>是否走过网格兜底（任一网格级有实际扫描的块）。</summary>
    public bool GridUsed => GridTilesScanned > 0;
}
