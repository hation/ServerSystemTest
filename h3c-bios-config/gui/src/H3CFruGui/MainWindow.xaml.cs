using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Threading;
using H3CFruGui.Core;
using HandyControl.Controls;

namespace H3CFruGui;

public partial class MainWindow : HandyControl.Controls.Window, INotifyPropertyChanged
{
    // ---- 存储：HDM 地址记忆 / IPMI 配置 / 凭据（内存实现，真实凭据管理器留 Task 10 实机验收）----
    private readonly HostsStore _hostsStore = new(Path.Combine(ScriptPaths.AppDataDir, "hosts.json"));
    private readonly IpmiOptionsStore _ipmiStore = new(Path.Combine(ScriptPaths.AppDataDir, "ipmi.json"));
    private readonly ICredentialStore _credentials = new MemoryCredentialStore();

    // ---- 共享运行态（Task 9-11 页面复用；状态挂在 MainWindow，切页不丢、停止按钮始终有效）----
    private Process? _proc;            // 当前子进程
    private string _batch = "";        // 当前批次（= 结果目录名）
    private DispatcherTimer? _progressTimer;

    /// <summary>是否有任务在运行（页面据此锁输入 / 启用停止）。</summary>
    internal bool IsRunning => _proc != null;

    /// <summary>当前批次号（结果目录名，定位进度 / 结果文件用）。</summary>
    internal string Batch => _batch;

    /// <summary>字段表状态徽章（DataTrigger 语义色）：Idle / Success / Failed。</summary>
    private string _status = "Idle";
    public string Status
    {
        get => _status;
        set { _status = value; PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(Status))); }
    }

    public event PropertyChangedEventHandler? PropertyChanged;

    public MainWindow()
    {
        InitializeComponent();
    }

    private void OnLoaded(object sender, RoutedEventArgs e)
    {
        FitToScreen();   // 窗口显示后（句柄/监视器 DPI 已确定）按屏幕收窄，避免内容被裁
        ThemeBtn.Content = App.CurrentApp?.IsDarkTheme == true ? "主题：深色" : "主题：浅色";
        LoadHostsAndIpmi();
    }

    // ---------------- 存储加载 ----------------

    private void LoadHostsAndIpmi()
    {
        HostBox.ItemsSource = _hostsStore.Load();
        UpdateHostHint();

        var ipmi = _ipmiStore.Load();
        EnableIpmiCheck.IsChecked = ipmi.Enabled;
        IpmiToolBox.Text = ipmi.Tool ?? "";
        IpmiUserBox.Text = ipmi.User ?? "";
        IpmiPortBox.Value = ipmi.Port;
        // IPMI 密码走凭据管理器（与 HDM 密码同为地址变化时读取，见 FillCredentials）
    }

    /// <summary>地址记忆为空时提示输入（空状态引导）。</summary>
    private void UpdateHostHint()
    {
        HostHint.Visibility = _hostsStore.Load().Count > 0 ? Visibility.Collapsed : Visibility.Visible;
    }

    // ---------------- 地址记忆 / 凭据填充 ----------------

    private void HostBox_KeyDown(object sender, KeyEventArgs e)
    {
        if (e.Key == Key.Enter) { RememberHost(HostBox.Text?.Trim() ?? ""); }
    }

    private void HostBox_SelectionChanged(object sender, System.Windows.Controls.SelectionChangedEventArgs e)
    {
        if (HostBox.SelectedItem is string host && !string.IsNullOrEmpty(host)) { FillCredentials(host); }
    }

    /// <summary>新地址回车 / 连接后加入记忆列表，并顺带填充保存过的凭据。</summary>
    private void RememberHost(string host)
    {
        if (string.IsNullOrEmpty(host)) return;
        HostBox.ItemsSource = _hostsStore.Add(host);
        UpdateHostHint();
        FillCredentials(host);
    }

    /// <summary>读取目标主机的 HDM 与 IPMI 凭据填充输入框（无保存则不覆盖用户输入）。</summary>
    private void FillCredentials(string host)
    {
        var target = FruArgsBuilder.NormalizeHost(host);
        var hdm = _credentials.Read(target);
        if (hdm != null)
        {
            UserBox.Text = hdm.User;
            PassBox.Password = hdm.Pass;
        }
        var ipmi = _credentials.Read(target + ":ipmi");
        if (ipmi != null)
        {
            IpmiUserBox.Text = ipmi.User;
            IpmiPassBox.Password = ipmi.Pass;
        }
    }

    // ---------------- 共享运行态：启动 / 停止 / 日志 / 进度 ----------------

    /// <summary>启动子进程任务（共享入口，Task 9-11 页面调用）：锁输入、日志预览 + cmdlog 落盘（均打码）、
    /// 进度计时、退出回调。批次号取 outDir 的目录名（out\&lt;batch&gt;）。onCompleted 在退出回调末尾（UI 线程）执行。</summary>
    internal void RunTask(string scriptPath, string args, string outDir, Action<string>? onCompleted = null)
    {
        if (_proc != null) { Growl.Warning("已有任务运行中，请先等待结束或停止。"); return; }
        if (!File.Exists(scriptPath)) { Growl.Error($"未找到脚本 {scriptPath}（部署时与 exe 旁挂）。"); return; }

        _batch = Path.GetFileName(outDir.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar));
        AppendLog(Environment.NewLine + "> " + scriptPath + " " + args);
        WriteCmdLog(scriptPath + " " + args);
        SetRunning(true);
        StageText.Text = "运行中";
        BatchText.Text = _batch;

        _proc = ProcessRunner.StartPs1(scriptPath, args,
            onOutput: AppendLog,   // 后台线程回调：内部打码 + Dispatcher 调度
            onExit: code => Dispatcher.Invoke(() =>
            {
                AppendLog($"退出码 {code}（0=正常走完 ≠ 全部通过，结论以结果文件为准）");
                SetRunning(false);
                StageText.Text = "完成";
                ProgressBar.Value = 1;
                onCompleted?.Invoke(outDir);   // 页面级结果处理（填字段表 / 错误提示）
            }));
        StartProgressTimer(outDir);
    }

    /// <summary>停止当前任务（杀进程树）；页面与停止按钮共用。</summary>
    internal void StopTask()
    {
        if (_proc == null) return;
        try { _proc.Kill(entireProcessTree: true); } catch { /* 已退出则忽略 */ }
    }

    /// <summary>追加日志行：先经 LogRedactor 打码（命令预览 / 日志流统一，防密码泄漏），再 Dispatcher 调度上 UI。</summary>
    internal void AppendLog(string line)
    {
        var safe = LogRedactor.RedactLine(line);
        Dispatcher.Invoke(() =>
        {
            LogBox.AppendText(safe + Environment.NewLine);
            LogBox.ScrollToEnd();
        });
    }

    /// <summary>命令日志落盘（AppData\H3CFruGui\cmdlog.txt）：写前经 FruArgsBuilder.Redact 打码，绝不落明文密码。</summary>
    private void WriteCmdLog(string line)
    {
        try
        {
            Directory.CreateDirectory(ScriptPaths.AppDataDir);
            File.AppendAllText(ScriptPaths.CmdLogPath,
                $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss}] {FruArgsBuilder.Redact(line)}{Environment.NewLine}", Encoding.UTF8);
        }
        catch { /* cmdlog 写失败不影响任务执行 */ }
    }

    // ---------------- 查看流程 ----------------

    private void Connect_Click(object sender, RoutedEventArgs e)
    {
        if (_proc != null) { Growl.Warning("已有任务运行中，请先等待结束或停止。"); return; }
        if (!File.Exists(ScriptPaths.FruScript)) { Growl.Error($"未找到脚本 {ScriptPaths.FruScript}（部署时与 exe 旁挂）。"); return; }

        var host = HostBox.Text?.Trim() ?? "";
        if (string.IsNullOrEmpty(host)) { Growl.Warning("请输入 HDM 地址。"); return; }
        var user = UserBox.Text?.Trim() ?? "";
        var pass = PassBox.Password;
        if (string.IsNullOrEmpty(pass))
        {
            // 密码空时回退读保存的凭据（免重复输入）
            var cred = _credentials.Read(FruArgsBuilder.NormalizeHost(host));
            if (cred != null)
            {
                user = cred.User;
                pass = cred.Pass;
                UserBox.Text = user;
                PassBox.Password = pass;
            }
            else { Growl.Warning("请输入密码。"); return; }
        }
        if (string.IsNullOrEmpty(user)) { Growl.Warning("请输入用户名。"); return; }

        RememberHost(host);   // 连接后地址加入记忆列表

        // 凭据保存（勾选"保存凭据"时写入；未勾选则不覆盖已有凭据）
        if (SaveCredCheck.IsChecked == true) { _credentials.Write(FruArgsBuilder.NormalizeHost(host), user, pass); }

        // IPMI 配置：IpmiOptionsStore 持久化（Save 不含密码）+ 密码入凭据管理器
        var ipmi = new IpmiOptions(
            Tool: string.IsNullOrWhiteSpace(IpmiToolBox.Text) ? null : IpmiToolBox.Text.Trim(),
            User: string.IsNullOrWhiteSpace(IpmiUserBox.Text) ? null : IpmiUserBox.Text.Trim(),
            Pass: string.IsNullOrEmpty(IpmiPassBox.Password) ? null : IpmiPassBox.Password,
            Port: (int)IpmiPortBox.Value,
            Enabled: EnableIpmiCheck.IsChecked == true);
        _ipmiStore.Save(ipmi);
        if (ipmi.Enabled && !string.IsNullOrEmpty(ipmi.User) && !string.IsNullOrEmpty(ipmi.Pass))
        {
            _credentials.Write(FruArgsBuilder.NormalizeHost(host) + ":ipmi", ipmi.User, ipmi.Pass);
        }

        // 批次目录 out\<batch>：Show 流程自动写入 result.json / progress.jsonl / fru-<ts>.json/.txt
        var batch = "V" + DateTime.Now.ToString("yyyyMMdd_HHmmss");
        var outDir = Path.Combine(ScriptPaths.OutRoot, batch);
        var args = FruArgsBuilder.Show(host, user, pass, (int)DeviceIdBox.Value, outDir, ipmi);

        Status = "Idle";
        StatusBadge.Text = "连接中";
        MetaText.Text = "";
        FieldGrid.ItemsSource = null;
        EmptyFieldHint.Visibility = Visibility.Visible;

        RunTask(ScriptPaths.FruScript, args, outDir, ParseShowResult);
    }

    /// <summary>查看流程结束：解析 result.json 填字段表（成功绿 / 失败红 + Growl 提示）。</summary>
    private void ParseShowResult(string outDir)
    {
        var result = ResultParser.Parse(Path.Combine(outDir, "result.json"));
        if (result.Success)
        {
            Status = "Success";
            StatusBadge.Text = "已连接";
            FieldGrid.ItemsSource = result.Fields;
            EmptyFieldHint.Visibility = result.Fields.Count > 0 ? Visibility.Collapsed : Visibility.Visible;
            var meta = $"设备品牌：{(string.IsNullOrEmpty(result.Vendor) ? "未知" : result.Vendor)}" +
                       $"    认证模式：{(string.IsNullOrEmpty(result.Mode) ? "未知" : result.Mode)}";
            if (result.DeviceId >= 0) { meta += $"    设备号：{result.DeviceId}"; }
            MetaText.Text = meta;
            Growl.Success($"连接成功，已加载 {result.Fields.Count} 项 FRU 字段。报告已导出到 out\\{Batch}。");
        }
        else
        {
            Status = "Failed";
            StatusBadge.Text = "连接失败";
            Growl.Error("连接失败：请检查 HDM 地址 / 用户名 / 密码，详见运行日志。");
        }
    }

    private void Stop_Click(object sender, RoutedEventArgs e) => StopTask();

    // ---------------- 进度：ProgressScanner 驱动（查看场景 3 段：连接 → 查询 → 完成） ----------------

    private void StartProgressTimer(string outDir)
    {
        _progressTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(500) };
        _progressTimer.Tick += (_, _) =>
        {
            if (!Directory.Exists(outDir)) return;
            var v = ProgressScanner.Scan(outDir);
            ProgressBar.Value = v;
            // 阶段序号：connect=0/7、query=1/7、done=6/7、result.json=1.0 → 查看场景 3 段制
            var stage = v >= 1.0 ? 3 : v >= 1.0 / 7.0 ? 2 : 1;
            ProgressText.Text = $"{stage}/3";
            StageText.Text = stage switch { 1 => "连接中", 2 => "查询中", _ => "完成" };
        };
        _progressTimer.Start();
    }

    private void SetRunning(bool running)
    {
        ConnectBtn.IsEnabled = !running;
        StopBtn.IsEnabled = running;
        HostBox.IsEnabled = !running;
        UserBox.IsEnabled = !running;
        PassBox.IsEnabled = !running;
        SaveCredCheck.IsEnabled = !running;
        DeviceIdBox.IsEnabled = !running;
        EnableIpmiCheck.IsEnabled = !running;
        IpmiToolBox.IsEnabled = !running;
        IpmiUserBox.IsEnabled = !running;
        IpmiPassBox.IsEnabled = !running;
        IpmiPortBox.IsEnabled = !running;
        if (!running)
        {
            _progressTimer?.Stop();
            _progressTimer = null;
            _proc = null;
        }
    }

    // ---------------- 导出报告 / 主题 / 屏幕适配 ----------------

    /// <summary>导出报告：Show 流程已把 fru-&lt;ts&gt;.json/.txt 写入 out\&lt;batch&gt;，此处直接打开 out 根目录。</summary>
    private void ExportReport_Click(object sender, RoutedEventArgs e)
    {
        Directory.CreateDirectory(ScriptPaths.OutRoot);
        Process.Start(new ProcessStartInfo("explorer.exe", ScriptPaths.OutRoot) { UseShellExecute = true });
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
