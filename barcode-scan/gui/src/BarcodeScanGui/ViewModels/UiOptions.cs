namespace BarcodeScanGui.ViewModels;

/// <summary>网卡下拉项：显示文案 + 实际 IP。</summary>
public sealed record AddressOption(string Display, string Address);

/// <summary>画质下拉项：显示文案 + 最长边上限（0 = 原图）。</summary>
public sealed record QualityOption(string Label, int MaxEdge);
