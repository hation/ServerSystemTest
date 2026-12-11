using System;
using System.IO;
using System.Windows;
using System.Windows.Threading;
using HandyControl.Controls;
using ServerTools.Gui.Wpf;

namespace H3CFruGui;

public partial class App : Application
{
    /// <summary>全局未捕获异常日志目录（%AppData%\H3CFruGui\）。</summary>
    private static string LogDir =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "H3CFruGui");

    /// <summary>主题偏好文件（内容 "dark"/"light"，跨会话记忆）。</summary>
    private static string ThemeFile => Path.Combine(LogDir, "theme.txt");

    public static App? CurrentApp => Current as App;

    public bool IsDarkTheme { get; private set; }

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);

        // 全局异常兜底：避免默认崩溃框 / 静默退出
        DispatcherUnhandledException += OnDispatcherUnhandledException;

        // 深色模式：启动时按记忆的偏好应用主题（在窗口创建前）
        ApplyTheme(LoadThemePreference());

        var w = new MainWindow();
        w.Show();
    }

    /// <summary>全局未捕获异常处理：写入日志文件 + Growl 提示，阻止默认崩溃框。</summary>
    private void OnDispatcherUnhandledException(object sender, DispatcherUnhandledExceptionEventArgs e)
    {
        try
        {
            Directory.CreateDirectory(LogDir);
            File.AppendAllText(Path.Combine(LogDir, "error.log"),
                $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss}] {e.Exception}{Environment.NewLine}");
        }
        catch { /* 日志写失败不再抛，避免二次异常 */ }
        try { Growl.Error("发生未处理异常，已记录到日志。若界面不稳定请重启程序。"); }
        catch { /* 界面线程不可用时忽略 */ }
        e.Handled = true;   // 阻止 WPF 默认崩溃框；后续操作不稳用户可重启
    }

    /// <summary>切换浅色/深色主题并即时生效，且持久化偏好。
    /// HC 的语义画笔在 XAML 里 o:Freeze="True"（首次解析后永久冻结），运行时无法让已创建控件
    /// 重渲染，故运行时切换必须三步：
    /// ①换皮肤容器 → ②重新加载 HC Theme.xaml 新实例（新冻结画笔按新皮肤解析）→ ③重建主窗口；
    /// 深色时在顶层合并字典末尾追加 ThemeOverrides.Dark.xaml（HC 的 BackgroundBrush/SecondaryTextBrush
    /// 为 Theme.xaml 固定死值，必须在比 Theme.xaml 更优先的层级覆盖）。
    /// 主窗口重建：ShutdownMode=OnLastWindowClose，先 Show 新窗口再 Close 旧窗口，避免误触发退出。</summary>
    public void ApplyTheme(bool dark)
    {
        IsDarkTheme = dark;

        // 1) 换皮肤容器
        var skin = dark ? HandyControl.Data.SkinType.Dark : HandyControl.Data.SkinType.Default;
        var wrapper = Resources.MergedDictionaries[0];   // App.xaml 皮肤容器
        wrapper.MergedDictionaries.Clear();
        wrapper.MergedDictionaries.Add(HandyControl.Tools.ResourceHelper.GetSkin(skin));

        // 2) 重新加载 HC Theme.xaml（新实例＝新冻结画笔按新皮肤解析）
        var themeUri = new Uri("pack://application:,,,/HandyControl;component/Themes/Theme.xaml", UriKind.Absolute);
        for (var i = 0; i < Resources.MergedDictionaries.Count; i++)
            if ((Resources.MergedDictionaries[i].Source?.ToString() ?? "").EndsWith("/HandyControl;component/Themes/Theme.xaml", StringComparison.Ordinal))
            {
                Resources.MergedDictionaries[i] = new ResourceDictionary { Source = themeUri };
                break;
            }

        // 2b) 深色颜色键覆盖：委托共享 ThemeLoader（幂等挂在顶层合并字典末尾；浅色时移除）。
        // HC 的 BackgroundBrush/SecondaryTextBrush 为 Theme.xaml 固定死值，必须在比 Theme.xaml
        // 更优先的层级覆盖；皮肤容器位于顶层 index 0，容器内追加永远压不过 Theme.xaml。
        const string overridesUri = "pack://application:,,,/ServerTools.Gui.Wpf;component/Themes/ThemeOverrides.Dark.xaml";
        if (dark) { ThemeLoader.ApplyDarkOverride(overridesUri); }
        else { ThemeLoader.RemoveDarkOverride(overridesUri); }

        // 3) 重建主窗口（新窗口按新皮肤+新Theme解析，即时生效；保留位置）
        if (MainWindow is MainWindow mw && mw.IsLoaded)
        {
            var bounds = mw.RestoreBounds;
            var w = new MainWindow();
            if (bounds != Rect.Empty)
            {
                w.WindowStartupLocation = WindowStartupLocation.Manual;
                w.Left = bounds.Left;
                w.Top = bounds.Top;
            }
            w.Show();   // 先显示新窗口（保持 ≥1 窗口，OnLastWindowClose 不会触发退出）
            mw.Close(); // 再关旧窗口
        }

        SaveThemePreference(dark);
    }

    private static bool LoadThemePreference()
    {
        try
        {
            if (File.Exists(ThemeFile)) return File.ReadAllText(ThemeFile).Trim() == "dark";
        }
        catch { }
        return false;
    }

    private static void SaveThemePreference(bool dark)
    {
        try
        {
            Directory.CreateDirectory(LogDir);
            File.WriteAllText(ThemeFile, dark ? "dark" : "light");
        }
        catch { /* 写失败不影响使用 */ }
    }
}
