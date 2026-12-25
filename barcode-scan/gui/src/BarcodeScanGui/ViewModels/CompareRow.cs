namespace BarcodeScanGui.ViewModels;

/// <summary>
/// 对比页签三个清单共用的一行：用不到的列留空（例如「本工具多出」没有扫描枪位置），
/// <see cref="Hint"/> 是该清单的处理建议文案。
/// </summary>
public sealed record CompareRow(
    string Text,
    string ScannerLocation,
    string Sources,
    string Hint);
