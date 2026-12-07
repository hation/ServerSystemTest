using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Threading;
using GuiTemplate.Core;
using HandyControl.Controls;

namespace GuiTemplate;

public partial class MainWindow : HandyControl.Controls.Window
{
    // 模板约定：ps1/conf/tools 与 exe 旁挂（部署形态 = exe 同级目录），发布时一并拷贝
    private static readonly string ScriptPath = Path.Combine(AppContext.BaseDirectory, "bin", "demo_task.ps1");
    private static readonly string OutRoot = Path.Combine(AppContext.BaseDirectory, "out");

    private Process? _proc;            // 当前子进程
    private string _batch = "";        // 当前批次
    private DispatcherTimer? _progressTimer;

    public MainWindow()
    {
        InitializeComponent();
    }

    private void OnLoaded(object sender, RoutedEventArgs e)
    {
        FitToScreen();   // 窗口显示后（句柄/监视器 DPI 已确定）按屏幕收窄，避免内容被裁
        ThemeBtn.Content = App.CurrentApp?.IsDarkTheme == true ? "主题：深色" : "主题：浅色";
    }

    // ---------------- 任务执行：子进程 + 日志流 ----------------

    private void Start_Click(object sender, RoutedEventArgs e)
    {
        if (_proc != null) { Growl.Warning("已有任务运行中，请先等待结束或停止。"); return; }
        if (!File.Exists(ScriptPath)) { Growl.Error("未找到 bin\\demo_task.ps1（部署时与 exe 旁挂）。"); return; }

        _batch = "D" + DateTime.Now.ToString("yyyyMMdd_HHmmss");
        var dryRun = DryRunCheck.IsChecked == true;
        // 参数一律经 ArgsBuilder.JoinArgs 装配（ps1 安全转义）；-Yes 必传，否则 ps1 交互提示会卡死 GUI。
        // -OutDir：ps1 必须把 .done 标记写到 GUI 扫描的目录（exe 同级 out\<Batch>），否则进度条不前进。
        var args = ArgsBuilder.JoinArgs(new[]
        {
            "-Param", ParamBox.Text.Trim(), "-Batch", _batch,
            dryRun ? "-DryRun" : string.Empty, "-Yes",
            "-OutDir", Path.Combine(OutRoot, _batch),
        });

        AppendLog(Environment.NewLine + "> " + ScriptPath + " " + args);
        SetRunning(true);
        StageText.Text = "运行中";

        _proc = ProcessRunner.StartPs1(ScriptPath, args,
            onOutput: AppendLog,   // 后台线程回调，内部 Dispatcher 调度
            onExit: code => Dispatcher.Invoke(() =>
            {
                AppendLog($"退出码 {code}（0=正常走完 ≠ 全部通过，结论以结果文件为准）");
                SetRunning(false);
                StageText.Text = "完成";
                ProgressBar.Value = 1;
            }));
        StartProgressTimer();
    }

    private void Stop_Click(object sender, RoutedEventArgs e)
    {
        if (_proc == null) return;
        try { _proc.Kill(entireProcessTree: true); } catch { /* 已退出则忽略 */ }
    }

    // ---------------- 危险操作演示：强确认 ----------------

    private void Danger_Click(object sender, RoutedEventArgs e)
    {
        if (_proc != null) { Growl.Warning("任务运行中不能执行危险操作，请先停止。"); return; }
        if (!ConfirmDialog.Show("该操作将清理演示数据，无法恢复。", "确认执行")) return;
        Start_Click(sender, e);   // 演示：确认后执行同一任务（真实项目换成 run_erase.ps1 等）
    }

    // ---------------- 进度：扫结果目录 .done 标记（不解析 stdout） ----------------

    private void StartProgressTimer()
    {
        _progressTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(500) };
        _progressTimer.Tick += (_, _) =>
        {
            var dir = Path.Combine(OutRoot, _batch);
            if (!Directory.Exists(dir)) return;
            var done = Directory.GetFiles(dir, "*.done").Length;
            const int totalSteps = 3;
            ProgressBar.Value = Math.Min(1.0, done / (double)totalSteps);
            ProgressText.Text = $"{done}/{totalSteps}";
        };
        _progressTimer.Start();
    }

    private void SetRunning(bool running)
    {
        StartBtn.IsEnabled = !running;
        StopBtn.IsEnabled = running;
        DangerBtn.IsEnabled = !running;
        ParamBox.IsEnabled = !running;
        DryRunCheck.IsEnabled = !running;
        if (!running)
        {
            _progressTimer?.Stop();
            _progressTimer = null;
            _proc = null;
        }
    }

    private void AppendLog(string line)
    {
        Dispatcher.Invoke(() =>
        {
            LogBox.AppendText(line + Environment.NewLine);
            LogBox.ScrollToEnd();
        });
    }

    // ---------------- 结果 / 主题 / 屏幕适配 ----------------

    private void OpenResult_Click(object sender, RoutedEventArgs e)
    {
        Directory.CreateDirectory(OutRoot);
        Process.Start(new ProcessStartInfo("explorer.exe", OutRoot) { UseShellExecute = true });
    }

    private void ThemeBtn_Click(object sender, RoutedEventArgs e)
    {
        if (_proc != null) { Growl.Warning("任务运行中不能切换主题，请先停止。"); return; }
        var app = App.CurrentApp;
        if (app == null) return;
        app.ApplyTheme(!app.IsDarkTheme);   // 换肤会重建主窗口（新窗口按新主题渲染，即时生效）
    }

    // SystemParameters.WorkArea 按系统 DPI(96) 返回；WPF 布局按窗口所在监视器 DPI 缩放，
    // 两者不一致时按系统 DPI 收窄会失效（如 96 系统 DPI + 150% 监视器缩放）。
    private void FitToScreen()
    {
        var hwnd = new WindowInteropHelper(this).Handle;
        var dpi = GetDpiForWindow(hwnd);
        if (dpi == 0) return;
        var scale = dpi / 96.0;
        var wa = SystemParameters.WorkArea;               // 系统 DPI(96) 单位
        var targetW = wa.Width / scale;                   // 布局 DIP
        var targetH = wa.Height / scale;
        if (Width > targetW) Width = targetW;
        if (Height > targetH) Height = targetH;
        // 收窄后显式居中（WindowStartupLocation 只在初始 Show 时按原始尺寸居中）
        Left = (targetW - Width) / 2;
        Top = (targetH - Height) / 2;
    }

    [DllImport("user32.dll")]
    private static extern uint GetDpiForWindow(IntPtr hwnd);
}
