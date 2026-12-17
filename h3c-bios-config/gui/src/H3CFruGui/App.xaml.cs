using System;
using System.IO;
using System.Windows;
using System.Windows.Threading;
using H3CFruGui.Core;
using HandyControl.Controls;
using ServerTools.Gui.Wpf;

namespace H3CFruGui;

public partial class App : Application
{
    // ---- 窗口生命周期：登录页（常驻实例，Hide/Show 复用）→ 主窗口（每次连接成功新建）----
    private LoginWindow? _login;
    private MainWindow? _main;
    private FruResult? _initial;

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

        ShowLogin(null);
    }

    /// <summary>退出收口：MainWindow 关闭时已 StopTask，这里回收常驻 worker，
    /// 避免关窗后留下孤儿 <c>powershell.exe</c>（释放失败不影响退出）。</summary>
    protected override void OnExit(ExitEventArgs e)
    {
        try { PsExecutorHost.Dispose(); } catch { /* 释放失败不阻断退出 */ }
        base.OnExit(e);
    }

    /// <summary>显示登录页（state 非空时回填上次输入/位置，主题重建用）。</summary>
    private void ShowLogin(FruLoginState? state)
    {
        _login = new LoginWindow(state);
        _login.Connected += OnConnected;
        MainWindow = _login;
        _login.Show();
    }

    /// <summary>登录成功：先显示主窗口再隐藏登录页（保持 ≥1 可见窗口，OnLastWindowClose 不会在过渡期触发退出）。</summary>
    private void OnConnected(FruSession session, FruResult result)
    {
        _initial = result;

        var main = new MainWindow(session, result);
        main.SwitchConnectionRequested += OnSwitchConnectionRequested;
        main.Closed += (_, _) => OnMainClosed(main);
        main.Show();
        _login?.Hide();

        _main = main;
        MainWindow = main;
    }

    /// <summary>「切换连接」：重新显示登录页（输入保持 Hide 前的值）→ 再关闭主窗口。
    /// 任务运行中直接拒绝：关窗后脚本仍在跑，换台设备再连可能并发写同一台 FRU。
    /// 设备列表刷新中同样拒绝：List 不占 IsRunning，但常驻会话单飞，登录页的 Show 会排在 List 之后（最长 90s）。
    /// 通过校验后<b>先释放常驻会话执行器</b>：ps1 侧会话键是 <c>(base, user)</c>，同一主机同一用户改口令也会命中
    /// 旧会话而不重登，所以必须换一个冷启动的 worker（见 <see cref="PsExecutorHost.ResetSession"/>）。</summary>
    private void OnSwitchConnectionRequested(object? sender, EventArgs e)
    {
        var main = _main;
        if (main is { IsRunning: true })
        {
            Growl.Warning("任务运行中不能切换连接，请先停止或等待结束。");
            return;
        }
        if (main is { IsDeviceListRefreshing: true })
        {
            // 文案与「切换主题」共用同一常量（H3CFruGui.MainWindow 需全限定：本类的 MainWindow 属性是 Application.MainWindow）
            Growl.Warning(global::H3CFruGui.MainWindow.DeviceListRefreshingHint);
            return;
        }

        // 必须在写入新连接参数之前释放（此时已确认没有动作在跑、也没在刷列表）：
        // 下次动作会经 PsExecutorHost.Current 惰性重建 worker，相当于「重新登录」。
        PsExecutorHost.ResetSession();

        _main = null;
        if (_login is { } login)
        {
            login.Show();
            MainWindow = login;
        }
        main?.Close();
    }

    /// <summary>用户直接关闭主窗口（非切换/重建）→ 先停掉在跑的子进程 → 登录页一并关闭 → 应用退出。</summary>
    private void OnMainClosed(MainWindow closed)
    {
        // 切换连接 / 主题重建时先改 _main 再关旧窗口，这里据此区分「用户关闭」与「程序内替换」
        if (!ReferenceEquals(_main, closed)) { return; }
        _main = null;
        // 直关窗口时杀掉进程树，避免写入进程被孤立（关窗后没人能停止它）
        if (closed.IsRunning) { closed.StopTask(); }
        _login?.Close();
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
    /// ①换皮肤容器 → ②重新加载 HC Theme.xaml 新实例（新冻结画笔按新皮肤解析）→ ③重建窗口；
    /// 深色时在顶层合并字典末尾追加 ThemeOverrides.Dark.xaml（HC 的 BackgroundBrush/SecondaryTextBrush
    /// 为 Theme.xaml 固定死值，必须在比 Theme.xaml 更优先的层级覆盖）。
    /// 窗口重建：ShutdownMode=OnLastWindowClose，先 Show 新窗口再 Close 旧窗口，避免误触发退出。</summary>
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

        // 3) 重建窗口（新窗口按新皮肤+新Theme解析，即时生效；保留位置与会话/输入）
        RebuildWindows();

        SaveThemePreference(dark);
    }

    /// <summary>
    /// 主题重建：主窗口用会话 + 当前结果重建（保留位置），登录页用状态快照重建（保留输入）。
    /// 两个窗口都在时先 Show 新主窗口再替换登录页引用；登录页隐藏时只替换引用并关闭旧实例
    /// （主窗口可见，关闭隐藏窗口不会把可见窗口数降到 0，因此不会触发退出）。
    /// </summary>
    private void RebuildWindows()
    {
        if (_main is { IsLoaded: true } oldMain)
        {
            var bounds = oldMain.RestoreBounds;
            var main = new MainWindow(oldMain.Session, oldMain.CurrentResult ?? _initial);
            main.SwitchConnectionRequested += OnSwitchConnectionRequested;
            main.Closed += (_, _) => OnMainClosed(main);
            if (bounds != Rect.Empty)
            {
                main.WindowStartupLocation = WindowStartupLocation.Manual;
                main.Left = bounds.Left;
                main.Top = bounds.Top;
            }
            main.Show();     // 先显示新窗口（OnLastWindowClose 不会在过渡期触发退出）
            _main = main;
            MainWindow = main;
            oldMain.Close(); // 再关旧窗口（OnMainClosed 因 _main 已换新而忽略）
        }

        if (_login is { } oldLogin)
        {
            var login = new LoginWindow(oldLogin.CaptureState());
            login.Connected += OnConnected;
            oldLogin.Connected -= OnConnected;
            if (oldLogin.IsVisible)
            {
                login.Show();
                oldLogin.Close();
                MainWindow = login;
            }
            else
            {
                // 登录页隐藏（主窗口可见）：只替换引用并关闭旧实例；新实例在「切换连接」时 Show。
                oldLogin.Close();
            }
            _login = login;
        }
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
