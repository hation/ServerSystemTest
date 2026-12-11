using ServerTools.Gui.Core;

namespace ServerTools.Gui.Wpf;

/// <summary>
/// 共享扫描弹窗的适配选项：两个壳（Config/Fru）通过本选项控制口令框、超时框、
/// 运行中是否允许取消关闭、「登录」按钮列等差异化 UI，并注入各自的扫描执行器，
/// 从而复用同一套 <see cref="ScanRangeDialog"/> UI。
/// </summary>
public sealed class ScanRangeDialogOptions
{
    /// <summary>扫描账号（必填）：Config 与 Fru 均取当前登录账号。</summary>
    public required string User { get; init; }

    /// <summary>默认口令（可选）：Config 恒为 <c>null</c>，Fru 为上次记忆的扫描口令。</summary>
    public string? Password { get; init; }

    /// <summary>初始扫描范围（原始输入项），以逗号拼接回填输入框；默认空。</summary>
    public IReadOnlyList<string> Ranges { get; init; } = Array.Empty<string>();

    /// <summary>默认选中的超时秒数（下拉 15/30/60，按 Tag 匹配）；默认 15。</summary>
    public int TimeoutSec { get; init; } = 15;

    /// <summary>是否显示口令输入框：Config=false、Fru=true。</summary>
    public bool ShowPasswordBox { get; init; }

    /// <summary>是否显示超时下拉框：Config=false、Fru=true。</summary>
    public bool ShowTimeoutBox { get; init; }

    /// <summary>扫描进行中是否允许取消关闭：Config=false（关闭被拦截）、Fru=true（确认后终止扫描）。</summary>
    public bool AllowCancelRunning { get; init; }

    /// <summary>是否显示行尾「登录」按钮列：Config=true、Fru=false。</summary>
    public bool ShowLoginButtonColumn { get; init; }

    /// <summary>扫描执行器（必填）：由各壳实现，负责脚本执行与结果解析。</summary>
    public required IDiscoverScanService Service { get; init; }
}
