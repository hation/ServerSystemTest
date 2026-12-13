using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Windows;
using System.Windows.Input;
using System.Windows.Threading;
using H3CFruGui.Core;
using HandyControl.Controls;
using ServerTools.Gui.Core;
using ServerTools.Gui.Wpf;

namespace H3CFruGui;

public partial class MainWindow : HandyControl.Controls.Window, INotifyPropertyChanged
{
    // ---- 存储：HDM 地址记忆 / IPMI 配置 / 凭据（内存实现，真实凭据管理器留 Task 10 实机验收）----
    private readonly HostsStore _hostsStore = new(Path.Combine(ScriptPaths.AppDataDir, "hosts.json"));
    private readonly IpmiOptionsStore _ipmiStore = new(Path.Combine(ScriptPaths.AppDataDir, "ipmi.json"));
    private readonly ICredentialStore _credentials = new MemoryCredentialStore();
    private readonly BackupManager _backupManager = new(ScriptPaths.BackupRoot);

    // ---- 共享运行态（Task 9-11 页面复用；状态挂在 MainWindow，切页不丢、停止按钮始终有效）----
    private Process? _proc;            // 当前子进程
    private string _batch = "";        // 当前批次（= 结果目录名）
    private DispatcherTimer? _progressTimer;

    // ---- 扫描 BMC：上次使用的扫描范围（只存范围，不存密码）----
    private IReadOnlyList<string> _scanRanges = Array.Empty<string>();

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

    // ---- 修改页状态（徽章 DataTrigger 语义色：Idle / Success / Failed / Noop）----
    private string _editStatus = "Idle";
    public string EditStatus
    {
        get => _editStatus;
        set { _editStatus = value; PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(EditStatus))); }
    }

    // ---- 备份/恢复页状态（徽章 DataTrigger 语义色：Idle / Success / Failed / Noop）----
    private string _restoreStatus = "Idle";
    public string RestoreStatus
    {
        get => _restoreStatus;
        set { _restoreStatus = value; PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(RestoreStatus))); }
    }

    // ---- 修改页数据（加载后由 result.writable 决定可编辑字段集，GUI 不硬编码字段）----
    private List<FieldRow> _editRows = new();      // 加载的字段行
    private List<ChangeItem> _diffs = new();       // 当前改动明细（旧→新）
    private List<FieldRow> _overlong = new();      // 超出写入通道限制的改动行
    private bool _submitEnabled;                   // 提交按钮可用性（有改动且无超限）
    private string _loadedHost = "";               // 加载当前值时的规范化主机（提交前二次校验防误写）
    private string _loadedSn = "";                 // 加载当前值时的设备 SN（提交改名/恢复校验用；空则回退 host）
    private int _loadedDeviceId = -1;              // 加载当前值时的设备号
    private string _lastBackupFile = "";           // 最近一次提交结果的备份文件（恢复入口可用性 + Task 11 传参）

    private PendingContext? _pendingContext;   // 发起 Show 时冻结的连接上下文
    private ViewSnapshot? _viewSnapshot;       // 最近一次成功 Show 的结果与上下文

    private sealed record PendingContext(string Host, string User, int DeviceId, IpmiOptions Ipmi);

    private sealed record ViewSnapshot(FruResult Result, string Host, string User, int DeviceId,
        IpmiOptions Ipmi, string Sn, DateTime Time);

    /// <summary>最近一次提交结果的备份文件路径（Task 11 恢复页接线用；为空时恢复入口不可用）。</summary>
    internal string LastBackupFile => _lastBackupFile;

    /// <summary>当前备份/恢复页选中的备份条目（跨主机校验与恢复执行的对象）。</summary>
    private BackupEntry? _selectedBackup;

    /// <summary>HDM 凭据 target 键：<c>H3CFruGui/Bmc/&lt;host&gt;</c>（凭据管理器命名空间，与 IPMI 的 <c>:ipmi</c> 后缀区分）。</summary>
    private static string CredTarget(string host) => "H3CFruGui/Bmc/" + FruArgsBuilder.NormalizeHost(host);

    /// <summary>查看场景进度段（ProgressScanner 7 阶段表下标）：连接→查询→完成。</summary>
    private static readonly (string Label, int StageIdx)[] ViewMilestones =
        { ("连接中", 0), ("查询中", 1), ("完成", 6) };

    /// <summary>修改场景进度段：连接→查询→备份→写入→校验→完成。</summary>
    private static readonly (string Label, int StageIdx)[] EditMilestones =
        { ("连接中", 0), ("查询中", 1), ("备份中", 2), ("写入中", 3), ("校验中", 4), ("完成", 6) };

    /// <summary>镜像恢复场景进度段：连接→查询→恢复→完成（restore 阶段下标 5；字段恢复复用 <see cref="EditMilestones"/>）。</summary>
    private static readonly (string Label, int StageIdx)[] RestoreMilestones =
        { ("连接中", 0), ("查询中", 1), ("恢复中", 5), ("完成", 6) };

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
        _scanRanges = ScanRangesStore.Load(ScriptPaths.ScanRangesPath);
        RefreshBackupList();
    }

    // ---------------- 存储加载 ----------------

    private void LoadHostsAndIpmi()
    {
        HostBox.ItemsSource = FruArgsBuilder.NormalizeHosts(_hostsStore.Load());
        UpdateHostHint();

        var ipmi = _ipmiStore.Load();
        EnableIpmiCheck.IsChecked = ipmi.Enabled;
        // 默认填入本工具目录 tools\ipmitool.exe 的绝对路径（存在时）；用户可清除后自定义。
        IpmiToolBox.Text = ipmi.Tool ?? AutoDetectBundledIpmiTool();
        IpmiPortBox.Value = ipmi.Port;
        PreferredIpmiCheck.IsChecked = ipmi.Preferred;
    }

    /// <summary>探测部署包内 tools\ipmitool.exe 的绝对路径；不存在返回空串（留空由脚本回退自动选择）。</summary>
    private static string AutoDetectBundledIpmiTool()
    {
        try
        {
            var p = Path.Combine(AppContext.BaseDirectory, "tools", "ipmitool.exe");
            return File.Exists(p) ? p : "";
        }
        catch { return ""; }
    }

    /// <summary>浏览选择 ipmitool.exe（文件选择对话框）；选中后写入 IpmiToolBox 并立即持久化，下次启动读取新地址而非默认。</summary>
    private void BrowseIpmi_Click(object sender, RoutedEventArgs e)
    {
        var dlg = new Microsoft.Win32.OpenFileDialog
        {
            Title = "选择 ipmitool.exe",
            Filter = "ipmitool 可执行文件|ipmitool.exe|所有文件|*.*",
            CheckFileExists = true,
        };
        if (dlg.ShowDialog(this) == true)
        {
            IpmiToolBox.Text = dlg.FileName;
            SaveIpmiToolToStore();
        }
    }

    /// <summary>清除 ipmitool 路径：恢复留空自动选择（本工具目录 tools\ipmitool.exe）；同时持久化清除，下次启动不回填旧地址。</summary>
    private void ClearIpmi_Click(object sender, RoutedEventArgs e)
    {
        IpmiToolBox.Text = "";
        SaveIpmiToolToStore();
    }

    /// <summary>把当前 IPMI 配置（含 ipmitool 路径）持久化到 IpmiOptionsStore，确保浏览/清除选择跨启动保留。</summary>
    private void SaveIpmiToolToStore()
    {
        try
        {
            var current = _ipmiStore.Load();
            var updated = new IpmiOptions(
                Tool: string.IsNullOrWhiteSpace(IpmiToolBox.Text) ? null : IpmiToolBox.Text.Trim(),
                User: current.User,
                Pass: null,
                Port: (int)IpmiPortBox.Value,
                Enabled: EnableIpmiCheck.IsChecked == true,
                Preferred: PreferredIpmiCheck.IsChecked == true);
            _ipmiStore.Save(updated);
        }
        catch { /* 持久化失败不阻断 UI */ }
    }

    /// <summary>地址记忆为空时提示输入（空状态引导）。</summary>
    private void UpdateHostHint()
    {
        HostHint.Visibility = FruArgsBuilder.NormalizeHosts(_hostsStore.Load()).Count > 0
            ? Visibility.Collapsed : Visibility.Visible;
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
        host = FruArgsBuilder.NormalizeHost(host ?? "");
        if (string.IsNullOrEmpty(host)) return;
        HostBox.ItemsSource = FruArgsBuilder.NormalizeHosts(_hostsStore.Add(host));
        UpdateHostHint();
        FillCredentials(host);
    }

    /// <summary>读取目标主机的 HDM 凭据填充输入框（无保存则不覆盖用户输入）。</summary>
    private void FillCredentials(string host)
    {
        var target = CredTarget(host);
        var hdm = _credentials.Read(target);
        if (hdm != null)
        {
            UserBox.Text = hdm.User;
            PassBox.Password = hdm.Pass;
        }
    }

    // ---------------- 共享运行态：启动 / 停止 / 日志 / 进度 ----------------

    /// <summary>启动子进程任务（共享入口，Task 9-11 页面调用）：锁输入、日志预览 + cmdlog 落盘（均打码）、
    /// 进度计时、退出回调。批次号取 outDir 的目录名（out\&lt;batch&gt;）。onCompleted 在退出回调末尾（UI 线程）执行。
    /// milestones 缺省用查看场景（连接→查询→完成）。</summary>
    internal void RunTask(string scriptPath, string args, string outDir, Action<string>? onCompleted = null,
        (string Label, int StageIdx)[]? milestones = null)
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
                ProgressText.Text = "100%";
                onCompleted?.Invoke(outDir);   // 页面级结果处理（填字段表 / verify 展示）
            }));
        StartProgressTimer(outDir, milestones ?? ViewMilestones);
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

    // ---------------- 连接参数收集（查看 / 修改共用） ----------------

    /// <summary>收集并校验连接参数（HDM 地址 / 用户名 / 密码 / IPMI 配置）；校验失败返回 null 并 Growl 提示。
    /// 成功后：地址入记忆列表、凭据按勾选保存、IPMI 配置持久化（密码入凭据管理器）。</summary>
    private (string Host, string User, string Pass, IpmiOptions Ipmi)? TryCollectConnection()
    {
        if (_proc != null) { Growl.Warning("已有任务运行中，请先等待结束或停止。"); return null; }
        if (!File.Exists(ScriptPaths.FruScript)) { Growl.Error($"未找到脚本 {ScriptPaths.FruScript}（部署时与 exe 旁挂）。"); return null; }

        var host = HostBox.Text?.Trim() ?? "";
        if (string.IsNullOrEmpty(host)) { Growl.Warning("请输入 HDM 地址。"); return null; }
        var user = UserBox.Text?.Trim() ?? "";
        var pass = PassBox.Password;
        if (string.IsNullOrEmpty(pass))
        {
            // 密码空时回退读保存的凭据（免重复输入；v1.0 行为）
            var cred = _credentials.Read(CredTarget(host));
            if (cred != null)
            {
                user = cred.User;
                pass = cred.Pass;
                UserBox.Text = user;
                PassBox.Password = pass;
            }
            // 凭据也没有 → 放行空 Pass（v1.1 门禁放宽）：脚本走缓存登录，无缓存时脚本报认证错误不挂起
        }
        if (string.IsNullOrEmpty(user)) { Growl.Warning("请输入用户名。"); return null; }

        RememberHost(host);   // 连接后地址加入记忆列表

        // 凭据保存（勾选"保存凭据"时写入；未勾选则不覆盖已有凭据）
        if (SaveCredCheck.IsChecked == true) { _credentials.Write(CredTarget(host), user, pass); }

        // IPMI 配置：IpmiOptionsStore 持久化；User/Pass 恒 null（脚本回退 HDM 凭据，见 H3C-FRU.ps1 IpmiUser/IpmiPass 缺省回退）
        var ipmi = CurrentIpmi();
        _ipmiStore.Save(ipmi);
        return (host, user, pass, ipmi);
    }

    /// <summary>由三个 IPMI 控件组装配置（无副作用；User/Pass 恒 null，脚本回退 HDM 凭据）。</summary>
    private IpmiOptions CurrentIpmi() => new(
        Tool: string.IsNullOrWhiteSpace(IpmiToolBox.Text) ? null : IpmiToolBox.Text.Trim(),
        User: null,
        Pass: null,
        Port: (int)IpmiPortBox.Value,
        Enabled: EnableIpmiCheck.IsChecked == true,
        Preferred: PreferredIpmiCheck.IsChecked == true);

    /// <summary>只读取当前连接上下文供同步比较（不写地址记忆/凭据/IPMI 配置，不弹提示）；地址为空返回 null。</summary>
    private (string Host, string User, IpmiOptions Ipmi)? CurrentContext()
    {
        var host = HostBox.Text?.Trim() ?? "";
        if (string.IsNullOrEmpty(host)) { return null; }
        var user = UserBox.Text?.Trim() ?? "";
        if (string.IsNullOrEmpty(PassBox.Password))
        {
            var cred = _credentials.Read(CredTarget(host));
            if (cred != null) { user = cred.User; }
        }
        return (host, user, CurrentIpmi());
    }

    /// <summary>取产品序列号（product_serial_number）并 Trim；<c>N/A</c>（忽略大小写）视为空。</summary>
    private static string SnOf(FruResult result)
    {
        var sn = result.Fields.FirstOrDefault(f => f.Key == "product_serial_number")?.Value?.Trim() ?? "";
        return sn.Equals("N/A", StringComparison.OrdinalIgnoreCase) ? "" : sn;
    }

    /// <summary>比较两份 IPMI 配置是否等价（Enabled/Preferred/Port/Tool/User，不比较密码）。</summary>
    private static bool SameIpmi(IpmiOptions a, IpmiOptions b)
        => a.Enabled == b.Enabled
           && a.Preferred == b.Preferred
           && a.Port == b.Port
           && string.Equals(a.Tool ?? "", b.Tool ?? "", StringComparison.Ordinal)
           && string.Equals(a.User ?? "", b.User ?? "", StringComparison.Ordinal);

    /// <summary>Show 成功后落查看快照（结果 + 发起时冻结的连接上下文），并尝试生成登录快照备份。</summary>
    private void StoreViewSnapshot(FruResult result)
    {
        var ctx = _pendingContext;
        if (ctx is null) { return; }
        _viewSnapshot = new ViewSnapshot(result, ctx.Host, ctx.User, ctx.DeviceId, ctx.Ipmi, SnOf(result), DateTime.Now);
        _pendingContext = null;
        TryCreateLoginSnapshot();
    }

    /// <summary>登录快照备份：与最近备份内容一致则复用（不重复写盘）；异常仅记日志，不弹错。</summary>
    private void TryCreateLoginSnapshot()
    {
        var s = _viewSnapshot;
        if (s is null) { return; }
        try
        {
            var (path, created) = _backupManager.EnsureSnapshot(s.Host, s.Sn, s.Result);
            if (created && !string.IsNullOrEmpty(path))
            {
                Growl.Info($"已生成登录快照备份：{Path.GetFileName(path)}");
            }
        }
        catch (Exception ex) { AppendLog("登录快照备份失败：" + ex.Message); }
    }

    /// <summary>提交/恢复写入成功后刷新快照内容（上下文不变，结果/SN/时间取最新）。</summary>
    private void UpdateViewSnapshot(FruResult result)
    {
        _viewSnapshot = _viewSnapshot is null
            ? null
            : _viewSnapshot with { Result = result, Sn = SnOf(result), Time = DateTime.Now };
    }

    /// <summary>查看成功后切到修改页：连接上下文未变且尚无编辑行时直接渲染快照（不再起子进程）。</summary>
    private void TrySyncFromView()
    {
        var s = _viewSnapshot;
        if (s is null || _editRows.Count > 0 || IsRunning) { return; }
        var conn = CurrentContext();
        if (conn is null) { return; }
        var (host, user, ipmi) = conn.Value;
        if (FruArgsBuilder.NormalizeHost(host) != s.Host
            || !string.Equals(user, s.User, StringComparison.Ordinal)
            || (int)DeviceIdBox.Value != s.DeviceId
            || !SameIpmi(ipmi, s.Ipmi)) { return; }

        RenderFields(s.Result);
        _loadedHost = s.Host;
        _loadedSn = s.Sn;
        _loadedDeviceId = s.DeviceId;
        EditStatus = "Success";
        EditStatusBadge.Text = "已同步";
        EditResultMeta.Text = $"已从查看页同步（{s.Time:HH:mm:ss}），可直接编辑；点「重新加载」可强制刷新。";
    }

    // ---------------- 查看流程 ----------------

    private void Connect_Click(object sender, RoutedEventArgs e)
    {
        var conn = TryCollectConnection();
        if (conn is null) return;
        var (host, user, pass, ipmi) = conn.Value;

        // 批次目录 out\<batch>：Show 流程自动写入 result.json / progress.jsonl / fru-<ts>.json/.txt
        var batch = "V" + DateTime.Now.ToString("yyyyMMdd_HHmmss");
        var outDir = Path.Combine(ScriptPaths.OutRoot, batch);
        var args = FruArgsBuilder.Show(host, user, pass, (int)DeviceIdBox.Value, outDir, ipmi);

        Status = "Idle";
        StatusBadge.Text = "连接中";
        MetaText.Text = "";
        FieldGrid.ItemsSource = null;
        EmptyFieldHint.Visibility = Visibility.Visible;

        _pendingContext = new(FruArgsBuilder.NormalizeHost(host), user, (int)DeviceIdBox.Value, ipmi);
        RunTask(ScriptPaths.FruScript, args, outDir, ParseShowResult);
    }

    /// <summary>查看流程结束：解析 result.json 填字段表（成功绿 / 失败红 + Growl 提示）。</summary>
    private void ParseShowResult(string outDir)
    {
        var result = ResultParser.Parse(Path.Combine(outDir, "result.json"));
        if (result.Success)
        {
            RenderViewPage(result);
            Growl.Success($"连接成功，已加载 {result.Fields.Count} 项 FRU 字段。报告已导出到 out\\{Batch}。");
            StoreViewSnapshot(result);
        }
        else
        {
            Status = "Failed";
            StatusBadge.Text = "连接失败";
            Growl.Error("连接失败，请检查 HDM 地址/用户名/密码（密码留空时确认本机已保存登录状态），详见运行日志。");
        }
    }

    /// <summary>用结果重绘查看页字段表（连接成功 / 提交写入成功后同步最新值共用）。</summary>
    private void RenderViewPage(FruResult result)
    {
        FieldGrid.ItemsSource = result.Fields;
        EmptyFieldHint.Visibility = result.Fields.Count > 0 ? Visibility.Collapsed : Visibility.Visible;
        var meta = $"设备品牌：{(string.IsNullOrEmpty(result.Vendor) ? "未知" : result.Vendor)}" +
                   $"    认证模式：{(string.IsNullOrEmpty(result.Mode) ? "未知" : result.Mode)}" +
                   $"    修改工具：{FruResult.ToolLabel(result.Mode)}";
        if (result.DeviceId >= 0) { meta += $"    设备号：{result.DeviceId}"; }
        MetaText.Text = meta;
        Status = "Success";
        StatusBadge.Text = "已连接";
    }

    private void Stop_Click(object sender, RoutedEventArgs e) => StopTask();

    // ---------------- 扫描 BMC / 清除登录状态（v1.1） ----------------

    /// <summary>扫描 BMC：弹「扫描范围」对话框（带当前账号/密码与上次范围）→ 选中候选回填地址/账号/密码。</summary>
    private void ScanBmc_Click(object sender, RoutedEventArgs e)
    {
        if (_proc != null) { Growl.Warning("已有任务运行中，请先等待结束或停止。"); return; }
        var host = HostBox.Text?.Trim() ?? "";
        var user = UserBox.Text?.Trim() ?? "";
        var pass = PassBox.Password;
        if (string.IsNullOrEmpty(pass)) { pass = _credentials.Read(CredTarget(host))?.Pass ?? ""; }

        var dlg = ScanRangeDialog.Show(this, new ScanRangeDialogOptions
        {
            User = user,
            Password = pass,
            Ranges = _scanRanges,
            TimeoutSec = 15,
            ShowPasswordBox = true,
            ShowTimeoutBox = true,
            AllowCancelRunning = true,
            ShowLoginButtonColumn = false,
            Service = new FruDiscoverScanService(),
        });
        _scanRanges = ScanRangeParser.SplitRaw(dlg.RawRangesText);
        ScanRangesStore.Save(ScriptPaths.ScanRangesPath, _scanRanges);
        if (dlg.SelectedBase is null) { return; }

        var picked = FruArgsBuilder.NormalizeHost(dlg.SelectedBase);
        RememberHost(picked);
        HostBox.Text = picked;
        UserBox.Text = dlg.SelectedUser;
        if (!string.IsNullOrEmpty(dlg.ScanPassword)) { PassBox.Password = dlg.ScanPassword; }
        else if (_credentials.Read(CredTarget(picked)) == null)
        {
            PassBox.Password = "";
            Growl.Warning("已填充地址与账号；该主机未保存密码，请手动输入。");
        }
    }

    /// <summary>打开「设置本机IP」弹窗（仅有线以太网卡）；带入当前 HDM 地址用于默认网卡选择；成功应用后回填新 IP。</summary>
    private void LocalIp_Click(object sender, RoutedEventArgs e)
    {
        var result = LocalIpDialog.Show(this, HostBox.Text?.Trim() ?? "", ScriptPaths.AppDataDir, ethernetOnly: true);
        if (result.Applied && !string.IsNullOrWhiteSpace(result.Ipv4)) { HostBox.Text = result.Ipv4; }
    }

    /// <summary>清除登录状态：两键确认（确认按钮文本：确认清除）→ H3C-SessionCache.ps1 -Action Clear 全部清空。</summary>
    private void ClearSession_Click(object sender, RoutedEventArgs e)
    {
        if (!ConfirmDialog.Show("将删除本机保存的 HDM 登录状态", "确认清除")) { return; }

        var batch = "C" + DateTime.Now.ToString("yyyyMMdd_HHmmss");
        var outDir = Path.Combine(ScriptPaths.OutRoot, batch);
        var args = FruArgsBuilder.SessionCacheClear(outDir);
        RunTask(ScriptPaths.SessionCacheScript, args, outDir, ParseClearSessionResult);
    }

    /// <summary>清除结束：读 result.json 的 success（ResultParser 通用 success 字段）→ Growl 成功/失败。</summary>
    private void ParseClearSessionResult(string outDir)
    {
        var ok = ResultParser.Parse(Path.Combine(outDir, "result.json")).Success;
        if (ok) { Growl.Success("已清除本机保存的 HDM 登录状态。"); }
        else { Growl.Error("清除登录状态失败，详见运行日志。"); }
    }

    // ---------------- 修改流程 ----------------

    /// <summary>加载当前值：Show 一次把字段表渲染出来（可编辑字段集 = result.writable，GUI 不硬编码）。</summary>
    private void LoadCurrent_Click(object sender, RoutedEventArgs e)
    {
        var conn = TryCollectConnection();
        if (conn is null) return;
        var (host, user, pass, ipmi) = conn.Value;
        var deviceId = (int)DeviceIdBox.Value;
        _loadedHost = FruArgsBuilder.NormalizeHost(host);
        _loadedSn = "";                               // 与 host 同属一次加载尝试：加载失败/未回读到 SN 时不得沿用上一次的 SN
        _loadedDeviceId = deviceId;

        var batch = "E" + DateTime.Now.ToString("yyyyMMdd_HHmmss");
        var outDir = Path.Combine(ScriptPaths.OutRoot, batch);
        var args = FruArgsBuilder.Show(host, user, pass, deviceId, outDir, ipmi);

        ResetEditState("连接中");
        _pendingContext = new(FruArgsBuilder.NormalizeHost(host), user, deviceId, ipmi);
        RunTask(ScriptPaths.FruScript, args, outDir, ParseLoadResult, EditMilestones);
    }

    /// <summary>加载流程结束：成功按 result.Fields + result.Writable 渲染字段行；失败提示（日志已含脚本错误输出）。</summary>
    private void ParseLoadResult(string outDir)
    {
        var result = ResultParser.Parse(Path.Combine(outDir, "result.json"));
        if (!result.Success)
        {
            EditStatus = "Failed";
            EditStatusBadge.Text = "加载失败";
            EditResultMeta.Text = "连接失败，请检查 HDM 地址/用户名/密码（密码留空时确认本机已保存登录状态），详见运行日志。";
            Growl.Error("重新加载失败：请检查连接参数，详见运行日志。");
            return;
        }

        RenderFields(result);
        _loadedSn = SnOf(result);
        EditStatus = "Success";
        EditStatusBadge.Text = "已加载";
        EditResultMeta.Text = "";
        Growl.Success($"已加载 {_editRows.Count} 项 FRU 字段（可编辑 {_editRows.Count(r => r.IsEditable)} 项）。");
        StoreViewSnapshot(result);
    }

    /// <summary>提交修改：改动明细 → 两键确认（确认按钮文本：确认修改）→ 自动备份（BackupManager 命名，IPMI 模式同时传 -BackupDir）→ Set。</summary>
    private void Submit_Click(object sender, RoutedEventArgs e)
    {
        if (_editRows.Count == 0) { Growl.Warning("请先「重新加载」，再编辑并提交。"); return; }
        RefreshEditState();
        if (_diffs.Count == 0) { Growl.Warning("未修改任何字段，无需提交。"); return; }
        if (_overlong.Count > 0)
        {
            Growl.Warning("存在超出写入通道限制的字段值，无法提交（详见字段编辑区提示）。");
            return;
        }
        var conn = TryCollectConnection();
        if (conn is null) return;
        var (host, user, pass, ipmi) = conn.Value;
        var deviceId = (int)DeviceIdBox.Value;
        // 目标设备必须与加载当前值时一致（改动明细针对该设备计算，防误写）
        if (FruArgsBuilder.NormalizeHost(host) != _loadedHost || deviceId != _loadedDeviceId)
        {
            Growl.Warning("连接参数（HDM 地址或设备号）已变更，请「重新加载」后再提交。");
            return;
        }

        var prompt = "写入 FRU 不可撤销，提交前将自动备份。改动明细（旧 → 新）：\n" +
                     string.Join("\n", _diffs.Select(d =>
                         $"  {d.Label}（{d.Key}）：{(string.IsNullOrEmpty(d.OldValue) ? "<空>" : d.OldValue)} → {(string.IsNullOrEmpty(d.NewValue) ? "<空>" : d.NewValue)}"));
        if (!ConfirmDialog.Show(prompt, "确认修改")) { return; }

        Directory.CreateDirectory(ScriptPaths.BackupRoot);
        var backupIdent = string.IsNullOrEmpty(_loadedSn) ? FruArgsBuilder.NormalizeHost(host) : _loadedSn;
        var latest = _backupManager.Latest(backupIdent);
        var currentFields = _editRows.Where(r => r.IsEditable)
            .Select(r => new FruResultField(r.Key, r.Label, r.OldValue)).ToList();

        string backupFile;
        if (latest != null && _backupManager.AreSameFields(latest.Path, currentFields))
        {
            backupFile = "";
            _lastBackupFile = latest.Path;
            AppendLog($"设备当前字段与最近备份 {latest.FileName} 一致，跳过重复备份。");
        }
        else
        {
            backupFile = Path.Combine(ScriptPaths.BackupRoot,
                _backupManager.FileName(backupIdent, DateTime.Now.ToString("yyyyMMddHHmmss"), BackupType.Field));
            _lastBackupFile = "";
            AppendLog($"自动备份文件：{backupFile}");
        }
        var batch = "E" + DateTime.Now.ToString("yyyyMMdd_HHmmss");
        var outDir = Path.Combine(ScriptPaths.OutRoot, batch);
        var setItems = _diffs.Select(d => $"{d.Key}={d.NewValue}").ToList();
        var args = FruArgsBuilder.Set(host, user, pass, deviceId, setItems, jsonFile: null,
            force: true, yes: true, outDir, backupFile, ipmi,
            backupDir: ipmi.Enabled ? ScriptPaths.BackupRoot : null);

        EditStatus = "Idle";
        EditStatusBadge.Text = "提交中";
        EditResultMeta.Text = "";
        SkippedTagHint.Visibility = Visibility.Collapsed;
        RunTask(ScriptPaths.FruScript, args, outDir, ParseSetResult, EditMilestones);
    }

    /// <summary>提交流程结束：展示 verify（passed/failed/noop）+ written 明细；backupFile 非空时启用恢复入口。</summary>
    private void ParseSetResult(string outDir)
    {
        var result = ResultParser.Parse(Path.Combine(outDir, "result.json"));
        if (!string.IsNullOrEmpty(result.BackupFile)) { _lastBackupFile = result.BackupFile; }
        WrittenGrid.ItemsSource = result.Written.Count > 0 ? result.Written : null;
        EmptyWrittenHint.Visibility = result.Written.Count > 0 ? Visibility.Collapsed : Visibility.Visible;

        var backupNote = string.IsNullOrEmpty(result.BackupFile) ? "" : $"    备份：{Path.GetFileName(result.BackupFile)}";
        switch (result.Verify)
        {
            case "passed" when result.Success:
                EditStatus = "Success";
                EditStatusBadge.Text = "校验通过";
                EditResultMeta.Text = $"成功写入 {result.Written.Count} 项，回读校验通过。{backupNote}";
                Growl.Success("FRU 已更新，回读校验通过。");
                // 回读未返回字段时两页与快照均保持原样（无回读 = 状态不变，避免空快照污染后续切页同步）
                var hasFields = result.Fields.Count > 0;
                if (hasFields)
                {
                    RenderFields(result);   // 刷新为写入后的当前值，保持编辑区与实际一致
                    _loadedSn = SnOf(result);   // SN 可能被改写，与编辑区同步（N/A 视为空，回退 host）
                    UpdateViewSnapshot(result);
                    RenderViewPage(result);   // 查看页同步为写入后的最新值（此前只更新快照未重绘）
                    AppendLog("修改页与查看页已同步为写入后的最新值。");
                }
                else
                {
                    EditResultMeta.Text += "（回读未返回字段，可点「重新加载」刷新）";
                    AppendLog("回读未返回字段：修改页与查看页均保留原样，可点「重新加载」刷新。");
                }
                break;
            case "failed":
                EditStatus = "Failed";
                EditStatusBadge.Text = "校验失败";
                EditResultMeta.Text = $"回读校验失败：写入与回读不一致，可尝试「从备份恢复」。{backupNote}";
                Growl.Error("FRU 回读校验失败，可尝试「从备份恢复」。");
                _loadedSn = SnOf(result);   // 部分写入可能已改 SN，按回读结果刷新（回读缺 SN/N/A 则置空，恢复校验回退 host）
                break;
            case "noop" when result.Success:
                EditStatus = "Noop";
                EditStatusBadge.Text = "无改动";
                EditResultMeta.Text = "未修改任何字段（或备份值与当前一致）。";
                Growl.Info("未修改任何字段。");
                break;
            default:
                EditStatus = "Failed";
                EditStatusBadge.Text = "提交失败";
                EditResultMeta.Text = "提交失败：详见运行日志。";
                Growl.Error("提交失败：详见运行日志。");
                break;
        }
        if (result.SkippedAssetTag)
        {
            SkippedTagHint.Text = "注意：备份/提交中的资产标签为空，已跳过该字段（设备端资产标签必填非空）。";
            SkippedTagHint.Visibility = Visibility.Visible;
        }
        RestoreBtn.IsEnabled = !IsRunning && !string.IsNullOrEmpty(_lastBackupFile);

        // 结果一律可见：切到「提交结果」页签（内容仍是实际结果，不伪造）
        EditTab.SelectedIndex = 2;
    }

    /// <summary>恢复入口（修改页「从备份恢复」）：跳转备份/恢复页并选中最近提交的备份，随后直接弹出恢复确认。</summary>
    private void RestoreEntry_Click(object sender, RoutedEventArgs e)
    {
        if (string.IsNullOrEmpty(_lastBackupFile))
        {
            Growl.Warning("当前没有可用的备份文件（提交成功或未产生备份时无恢复入口）。");
            return;
        }
        TabMain.SelectedIndex = 2;   // 切页触发 TabMain_SelectionChanged → 刷新备份列表
        var entry = _backupManager.List()
            .FirstOrDefault(b => string.Equals(b.Path, _lastBackupFile, StringComparison.OrdinalIgnoreCase));
        if (entry is null)
        {
            Growl.Info($"备份文件 {Path.GetFileName(_lastBackupFile)} 不在当前列表（可能已被移动 / 删除），可点「刷新列表」。");
            return;
        }
        BackupGrid.SelectedItem = entry;
        BackupGrid.ScrollIntoView(entry);
        ExecuteRestore(entry);   // 确认框只在 ExecuteRestore 内弹一次
    }

    // ---------------- 备份/恢复页 ----------------

    /// <summary>切页到修改页（索引 1）时按查看快照自动同步；切到备份/恢复页（索引 2）时刷新备份列表。</summary>
    private void TabMain_SelectionChanged(object sender, System.Windows.Controls.SelectionChangedEventArgs e)
    {
        // SelectionChanged 是冒泡路由事件：BackupGrid / EditGrid / BackupTab 的选中变化也会冒到这里，
        // 若不过滤，用户选中备份行会被 RefreshBackupList() 重绑清空（_selectedBackup = null）。
        if (!ReferenceEquals(e.Source, TabMain)) { return; }
        if (TabMain.SelectedIndex == 1) { TrySyncFromView(); }
        // 只刷新数据，不改 BackupTab 选中项：保留用户上次看的页签（列表 / 恢复结果）
        if (TabMain.SelectedIndex == 2) { RefreshBackupList(); }
    }

    private void RefreshBackup_Click(object sender, RoutedEventArgs e) => RefreshBackupList();

    /// <summary>刷新备份列表：空状态引导 + 选中清理（ItemsSource 重置后旧选中失效，防误恢复已删文件）。</summary>
    private void RefreshBackupList()
    {
        var entries = _backupManager.List();
        BackupGrid.ItemsSource = entries.Count > 0 ? entries : null;
        EmptyBackupHint.Visibility = entries.Count > 0 ? Visibility.Collapsed : Visibility.Visible;
        BackupCountText.Text = entries.Count > 0
            ? $"共 {entries.Count} 个备份（登录快照 / 修改自动生成）"
            : "登录或修改 FRU 会自动生成备份；尚无备份";
        _selectedBackup = null;
        UpdateRestoreSelection();
    }

    private void BackupGrid_SelectionChanged(object sender, System.Windows.Controls.SelectionChangedEventArgs e)
    {
        _selectedBackup = BackupGrid.SelectedItem as BackupEntry;
        UpdateRestoreSelection();
    }

    /// <summary>按选中备份更新恢复动作区：类型 / 文件名 / 归属 / 时间 + 恢复按钮可用性（运行中禁用）。</summary>
    private void UpdateRestoreSelection()
    {
        var entry = _selectedBackup;
        if (entry is null)
        {
            RestoreSelText.Text = "从列表选择备份后点击恢复";
            RestoreExecBtn.IsEnabled = !IsRunning;
            return;
        }
        var type = entry.Type == BackupType.Image ? "EEPROM 镜像" : "字段备份";
        RestoreSelText.Text = $"{type}：{entry.FileName}（归属 {entry.Host}，备份于 {entry.Time:yyyy-MM-dd HH:mm:ss}）";
        RestoreExecBtn.IsEnabled = !IsRunning;
    }

    /// <summary>恢复按钮（备份/恢复页「恢复」）：对列表选中项执行恢复。</summary>
    private void RestoreExec_Click(object sender, RoutedEventArgs e)
    {
        if (_selectedBackup is not { } entry) { Growl.Warning("请先在列表中选择一个备份。"); return; }
        ExecuteRestore(entry);
    }

    /// <summary>
    /// 恢复执行核心（两个入口共用）：跨主机校验（硬性禁止，写入不可撤销）→ 两键确认（确认按钮文本：确认恢复）→ 执行。
    /// 字段备份走 <c>Set -JsonFile &lt;backup&gt; -Force -Yes</c>；镜像走 <c>RestoreImage</c>（要求已启用 IPMI）。
    /// 复用连接参数（地址/账号/密码/IPMI 配置），onExit 读 result.json 展示 verify。
    /// </summary>
    private void ExecuteRestore(BackupEntry entry)
    {
        var conn = TryCollectConnection();
        if (conn is null) return;
        var (host, user, pass, ipmi) = conn.Value;
        var deviceId = (int)DeviceIdBox.Value;

        // 跨主机校验：优先比 SN（唯一）；备份无 sn 或当前 SN 未知时回退 host（写入不可撤销；脚本侧同样硬性拒绝）
        var currentSn = FruArgsBuilder.NormalizeHost(host) == _loadedHost ? _loadedSn : "";
        if (!_backupManager.IsSameHost(entry.Path, host, currentSn))
        {
            System.Windows.MessageBox.Show(
                $"备份归属标识 {entry.Host} 与当前连接的设备（{(string.IsNullOrEmpty(currentSn) ? FruArgsBuilder.NormalizeHost(host) : currentSn)}）不一致。" +
                "跨主机恢复会把 A 机的 FRU 身份字段写入 B 机，已禁止执行。",
                "跨主机恢复已禁止", MessageBoxButton.OK, MessageBoxImage.Warning);
            Growl.Error("备份归属与当前设备不一致，已禁止跨主机恢复。");
            return;
        }

        // 镜像恢复依赖 IPMI 写入通道（脚本侧同样拒绝）；未启用时先提示启用
        if (entry.Type == BackupType.Image && !ipmi.Enabled)
        {
            Growl.Warning("EEPROM 镜像恢复需要 IPMI 写入通道，请先在「IPMI 配置」勾选启用并填写 ipmitool 路径。");
            return;
        }

        var ts = $"{entry.Time:yyyy-MM-dd HH:mm:ss}";
        var prompt = entry.Type == BackupType.Field
            ? $"恢复字段备份将覆盖当前 FRU 字段值（归属 {entry.Host}，备份于 {ts}），不可撤销。\n备份文件：{entry.FileName}"
            : $"EEPROM 镜像恢复将整块覆盖当前 FRU 内容（归属 {entry.Host}，备份于 {ts}），不可撤销。\n备份文件：{entry.FileName}";
        if (!ConfirmDialog.Show(prompt, "确认恢复")) { return; }

        var batch = "R" + DateTime.Now.ToString("yyyyMMdd_HHmmss");
        var outDir = Path.Combine(ScriptPaths.OutRoot, batch);
        var args = entry.Type == BackupType.Field
            ? FruArgsBuilder.Set(host, user, pass, deviceId, setItems: null, jsonFile: entry.Path,
                force: true, yes: true, outDir, backupFile: null, ipmi,
                backupDir: ipmi.Enabled ? ScriptPaths.BackupRoot : null)
            : FruArgsBuilder.RestoreImage(host, user, pass, deviceId, entry.Path, yes: true, outDir, ipmi);

        RestoreStatus = "Idle";
        RestoreStatusBadge.Text = "恢复中";
        RestoreResultMeta.Text = "";
        RestoreGrid.ItemsSource = null;
        EmptyRestoreHint.Visibility = Visibility.Visible;
        RunTask(ScriptPaths.FruScript, args, outDir, ParseRestoreResult,
            entry.Type == BackupType.Field ? EditMilestones : RestoreMilestones);
    }

    /// <summary>恢复流程结束：展示 verify（passed/failed/noop）+ 明细（字段恢复 = written 旧→新；镜像恢复 = 恢复后字段列表）。</summary>
    private void ParseRestoreResult(string outDir)
    {
        var result = ResultParser.Parse(Path.Combine(outDir, "result.json"));
        var items = result.Written.Count > 0 ? result.Written : result.Fields;
        RestoreGrid.ItemsSource = items.Count > 0 ? items : null;
        EmptyRestoreHint.Visibility = items.Count > 0 ? Visibility.Collapsed : Visibility.Visible;

        switch (result.Verify)
        {
            case "passed" when result.Success:
                RestoreStatus = "Success";
                RestoreStatusBadge.Text = "校验通过";
                RestoreResultMeta.Text = $"恢复完成，回读校验通过（{result.Fields.Count} 项字段）。";
                Growl.Success("备份已恢复，回读校验通过。");
                if (result.SkippedAssetTag) { RestoreResultMeta.Text += "（备份中资产标签为空，已跳过该字段）"; }
                // 恢复也是成功写入：有回读字段时两页、快照与加载上下文一起同步；无回读则失效快照、两页保持原样
                if (result.Fields.Count > 0)
                {
                    RenderFields(result);   // 修改页刷新为回读后的当前值（旧值与可编辑集随之更新）
                    // 同步加载上下文：未加载过修改页就直接恢复时，避免 Submit_Click 误判“连接参数已变更”
                    _loadedHost = FruArgsBuilder.NormalizeHost(HostBox.Text?.Trim() ?? "");
                    _loadedDeviceId = (int)DeviceIdBox.Value;
                    _loadedSn = SnOf(result);   // SN 可能被改写，与回读结果同步（N/A 视为空，回退 host）
                    UpdateViewSnapshot(result);
                    RenderViewPage(result);   // 查看页同步为恢复后的最新值
                    AppendLog("恢复后修改页与查看页已同步为最新值。");
                }
                else
                {
                    _viewSnapshot = null;   // 无回读时失效快照，避免切页时以恢复前旧快照渲染并显示“已同步”
                    RestoreResultMeta.Text += "（回读未返回字段，可点「重新加载」刷新）";
                    AppendLog("恢复成功但未返回字段：两页保留原样，可点「重新加载」刷新。");
                }
                break;
            case "failed":
                RestoreStatus = "Failed";
                RestoreStatusBadge.Text = "校验失败";
                RestoreResultMeta.Text = "恢复后回读校验失败：写入与回读不一致，详见运行日志。";
                Growl.Error("恢复失败：回读校验不一致。");
                break;
            case "noop" when result.Success:
                RestoreStatus = "Noop";
                RestoreStatusBadge.Text = "无改动";
                RestoreResultMeta.Text = "备份值与当前 FRU 一致，无需恢复。";
                Growl.Info("备份值与当前 FRU 一致，未做修改。");
                break;
            default:
                RestoreStatus = "Failed";
                RestoreStatusBadge.Text = "恢复失败";
                RestoreResultMeta.Text = "恢复失败：详见运行日志。";
                Growl.Error("恢复失败：详见运行日志。");
                break;
        }

        // 结果一律可见：切到「恢复结果」页签（各结束分支——通过 / 失败 / 无改动 / 被停止——都走这里）
        BackupTab.SelectedIndex = 1;
    }

    // ---------------- 凭据管理入口 ----------------

    /// <summary>保存当前输入框的 HDM 凭据（target = H3CFruGui/Bmc/&lt;host&gt;，与 IPMI 的 <c>:ipmi</c> 后缀区分）。</summary>
    private void SaveCred_Click(object sender, RoutedEventArgs e)
    {
        var host = HostBox.Text?.Trim() ?? "";
        if (string.IsNullOrEmpty(host)) { Growl.Warning("请先填写上方 HDM 地址。"); return; }
        var user = UserBox.Text?.Trim() ?? "";
        var pass = PassBox.Password;
        if (string.IsNullOrEmpty(user) || string.IsNullOrEmpty(pass)) { Growl.Warning("请先填写用户名与密码。"); return; }
        _credentials.Write(CredTarget(host), user, pass);
        CredHostText.Text = $"当前主机：{host}    已保存凭据";
        Growl.Success($"已保存 {host} 的 HDM 凭据。");
    }

    /// <summary>删除当前 HDM 地址的已存凭据（无则无操作）。</summary>
    private void DeleteCred_Click(object sender, RoutedEventArgs e)
    {
        var host = HostBox.Text?.Trim() ?? "";
        if (string.IsNullOrEmpty(host)) { Growl.Warning("请先填写上方 HDM 地址。"); return; }
        _credentials.Delete(CredTarget(host));
        CredHostText.Text = $"当前主机：{host}    已删除凭据";
        Growl.Success($"已删除 {host} 的 HDM 凭据。");
    }

    /// <summary>按 result.Fields + result.Writable 渲染字段行（加载 / 提交成功后刷新共用）。</summary>
    private void RenderFields(FruResult result)
    {
        var writable = new HashSet<string>(result.Writable, StringComparer.OrdinalIgnoreCase);
        _editRows = result.Fields
            .Select(f => new FieldRow(f.Key, f.Label, f.Value, writable.Contains(f.Key), result.Mode))
            .ToList();
        foreach (var row in _editRows) { row.PropertyChanged += FieldRow_PropertyChanged; }
        EditGrid.ItemsSource = _editRows;
        EmptyEditHint.Visibility = _editRows.Count > 0 ? Visibility.Collapsed : Visibility.Visible;
        var editableCount = _editRows.Count(r => r.IsEditable);
        // 仅资产标签可写 = IPMI 写入通道未生效（未启用 / ipmitool 不可用 / 设备未开 IPMI over LAN），给出可操作提示
        if (editableCount == 0 || (editableCount == 1 && writable.Contains("asset_tag")))
        {
            Growl.Warning("当前仅资产标签可改：请确认设备已开启 IPMI over LAN、账号具备 IPMI 权限，并已指定 ipmitool（脚本会按能力自动启用 IPMI 写入通道）。");
        }
        EditMetaText.Text = $"设备品牌：{(string.IsNullOrEmpty(result.Vendor) ? "未知" : result.Vendor)}" +
                            $"    认证模式：{(string.IsNullOrEmpty(result.Mode) ? "未知" : result.Mode)}" +
                            $"    修改工具：{FruResult.ToolLabel(result.Mode)}" +
                            $"    可编辑字段：{_editRows.Count(r => r.IsEditable)} 项";
        // 字段表刷新后先回到「字段编辑」；提交成功后 ParseSetResult 会再切到「提交结果」（顺序安全）
        EditTab.SelectedIndex = 0;
        RefreshEditState();
    }

    /// <summary>行值变更 → 重算改动明细 / 超限提示 / 提交按钮可用性。</summary>
    private void FieldRow_PropertyChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName == nameof(FieldRow.NewValue)) { RefreshEditState(); }
    }

    /// <summary>由编辑状态重算：改动明细（旧→新）、超限提示（按通道逐行判定）、提交按钮可用性（运行中禁用）。</summary>
    private void RefreshEditState()
    {
        _diffs = _editRows.Where(r => r.HasChange)
            .Select(r => new ChangeItem(r.Key, r.Label, r.OldValue, r.NewValue))
            .ToList();
        DiffGrid.ItemsSource = _diffs.Count > 0 ? _diffs : null;
        EmptyDiffHint.Visibility = _diffs.Count > 0 ? Visibility.Collapsed : Visibility.Visible;

        _overlong = _editRows.Where(r => r.HasChange && r.IsValueInvalid).ToList();
        if (_overlong.Count > 0)
        {
            OverlongHint.Text = "以下字段值超出写入通道限制（IPMI 仅 ASCII 且 ≤63 字节，其余 ≤32 字节），提交将被拒绝：" + string.Join("、", _overlong.Select(r => r.Label));
            OverlongHint.Visibility = Visibility.Visible;
        }
        else { OverlongHint.Visibility = Visibility.Collapsed; }

        _submitEnabled = _editRows.Count > 0 && _diffs.Count > 0 && _overlong.Count == 0;
        SubmitEditBtn.IsEnabled = !IsRunning && _submitEnabled;

        // 动作卡常驻的改动入口：无改动也可查看空态，入口不禁用（信息不藏匿）
        DiffSummaryText.Text = $"改动 {_diffs.Count} 项";
        DiffViewBtn.IsEnabled = true;
    }

    /// <summary>动作卡「查看改动」：切到「改动明细」页签（标题常驻，字段表与明细互斥显示）。</summary>
    private void DiffView_Click(object sender, RoutedEventArgs e)
    {
        EditTab.SelectedIndex = 1;
    }

    /// <summary>清空修改页上一轮编辑/结果态（加载新值前调用，防误提交旧数据）。</summary>
    private void ResetEditState(string badgeText)
    {
        _editRows = new List<FieldRow>();
        EditGrid.ItemsSource = null;
        EmptyEditHint.Visibility = Visibility.Visible;
        EditMetaText.Text = "";
        _diffs = new List<ChangeItem>();
        DiffGrid.ItemsSource = null;
        EmptyDiffHint.Visibility = Visibility.Visible;
        _overlong = new List<FieldRow>();
        OverlongHint.Visibility = Visibility.Collapsed;
        _submitEnabled = false;
        SubmitEditBtn.IsEnabled = false;
        EditStatus = "Idle";
        EditStatusBadge.Text = badgeText;
        EditResultMeta.Text = "";
        WrittenGrid.ItemsSource = null;
        EmptyWrittenHint.Visibility = Visibility.Visible;
        SkippedTagHint.Visibility = Visibility.Collapsed;
        // 清空上一轮残留的改动计数与结果页签选择（重新加载后从「字段编辑」开始）
        DiffSummaryText.Text = "改动 0 项";
        EditTab.SelectedIndex = 0;
    }

    // ---------------- 进度：ProgressScanner 驱动（milestones 决定显示段数；result.json 出现即 1.0） ----------------

    private void StartProgressTimer(string outDir, (string Label, int StageIdx)[] milestones)
    {
        _progressTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(500) };
        _progressTimer.Tick += (_, _) =>
        {
            if (!Directory.Exists(outDir)) return;
            var v = ProgressScanner.Scan(outDir);
            ProgressBar.Value = v;
            // 百分比展示（0..100），结果文件出现即 100%
            ProgressText.Text = $"{(int)(v * 100)}%";
            // 里程碑 = 7 阶段表下标（connect=0 … done=6）；v*7 达到某下标即显示对应段
            var total = milestones.Length;
            var idx = 0;
            if (v >= 1.0) { idx = total - 1; }
            else
            {
                for (var i = 0; i < total; i++)
                {
                    if (v * 7.0 >= milestones[i].StageIdx) { idx = i; }
                }
            }
            StageText.Text = milestones[idx].Label;
        };
        _progressTimer.Start();
    }

    private void SetRunning(bool running)
    {
        ConnectBtn.IsEnabled = !running;
        StopBtn.IsEnabled = running;
        ScanBmcBtn.IsEnabled = !running;
        LocalIpBtn.IsEnabled = !running;
        ClearSessionBtn.IsEnabled = !running;
        HostBox.IsEnabled = !running;
        UserBox.IsEnabled = !running;
        PassBox.IsEnabled = !running;
        SaveCredCheck.IsEnabled = !running;
        DeviceIdBox.IsEnabled = !running;
        EnableIpmiCheck.IsEnabled = !running;
        IpmiToolBox.IsEnabled = !running;
        BrowseIpmiBtn.IsEnabled = !running;
        ClearIpmiBtn.IsEnabled = !running;
        IpmiPortBox.IsEnabled = !running;
        // 修改页：运行中锁编辑区与提交入口，恢复入口按备份可用性联动
        LoadEditBtn.IsEnabled = !running;
        SubmitEditBtn.IsEnabled = !running && _submitEnabled;
        EditGrid.IsEnabled = !running;
        RestoreBtn.IsEnabled = !running && !string.IsNullOrEmpty(_lastBackupFile);
        // 备份/恢复页：运行中锁列表刷新 / 恢复 / 凭据管理
        RefreshBackupBtn.IsEnabled = !running;
        RestoreExecBtn.IsEnabled = !running && _selectedBackup != null;
        SaveCredBtn.IsEnabled = !running;
        DeleteCredBtn.IsEnabled = !running;
        if (!running)
        {
            _progressTimer?.Stop();
            _progressTimer = null;
            _proc = null;
        }
    }

    // ---------------- 导出报告 / 主题 / 屏幕适配 ----------------

    /// <summary>查看日志：弹窗实时展示会话日志 + 日志文件路径，支持复制。运行中也可打开。</summary>
    private void LogBtn_Click(object sender, RoutedEventArgs e)
    {
        LogViewerDialog.Show(this, () => LogBox.Text, ScriptPaths.CmdLogPath);
    }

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

    // 工作区四周留白（DIP），避免窗口钳到工作区尺寸后视觉上贴顶/贴边。
    private const double EdgeMargin = 24;

    // SystemParameters.WorkArea 已是布局 DIP（WPF 已按屏幕 DPI 换算），不能再除 GetDpiForWindow 的 scale：
    // 二次换算会把 1180x800 的设计尺寸缩到工作区大小，居中后 Left/Top 归零，窗口贴到 (0,0)。
    private void FitToScreen()
    {
        var wa = SystemParameters.WorkArea;
        // 可用上限扣掉四周留白，窗口取「设计尺寸」与「上限」的较小值，保证四周都有空隙。
        var maxWidth = Math.Max(MinWidth, wa.Width - 2 * EdgeMargin);
        var maxHeight = Math.Max(MinHeight, wa.Height - 2 * EdgeMargin);
        if (Width > maxWidth) Width = maxWidth;
        if (Height > maxHeight) Height = maxHeight;
        // 收窄后显式居中（WindowStartupLocation 只在初始 Show 时按原始尺寸居中）
        Left = wa.Left + (wa.Width - Width) / 2;
        Top = wa.Top + (wa.Height - Height) / 2;
    }

    // ---------------- 修改页行模型 ----------------

    /// <summary>改动明细条目（旧 → 新）。</summary>
    private sealed record ChangeItem(string Key, string Label, string OldValue, string NewValue);
}
