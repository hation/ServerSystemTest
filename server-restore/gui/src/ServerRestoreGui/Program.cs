using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;

namespace ServerRestoreGui;

/// <summary>
/// 自定义入口：在创建 WPF 窗口前声明高 DPI 感知并强制软件渲染。
/// 不做这一步时，高缩放/远程桌面下窗口会按 96DPI 布局被系统放大而超出屏幕，
/// 部分显卡驱动下硬件加速 present 失败还会整窗白屏。与三件套的处理一致。
/// </summary>
public static class Program
{
    [DllImport("user32.dll")]
    private static extern bool SetProcessDpiAwarenessContext(IntPtr value);

    // DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2
    private static readonly IntPtr PerMonitorV2 = new(-4);

    [STAThread]
    public static void Main()
    {
        SetProcessDpiAwarenessContext(PerMonitorV2);
        RenderOptions.ProcessRenderMode = RenderMode.SoftwareOnly;

        var app = new App();
        app.InitializeComponent();
        app.Run();
    }
}
