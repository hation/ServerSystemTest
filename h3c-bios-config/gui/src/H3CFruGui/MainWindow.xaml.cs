using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;
using System.Windows;
using System.Windows.Input;
using System.Windows.Threading;
using H3CFruGui.Core;
using HandyControl.Controls;
using ServerTools.Gui.Core;
using ServerTools.Gui.Core.Ps;
using ServerTools.Gui.Core.Session;
using ServerTools.Gui.Wpf;

namespace H3CFruGui;

public partial class MainWindow : HandyControl.Controls.Window, INotifyPropertyChanged
{
    // ---- 存储：备份管理（连接参数 / 凭据 / IPMI 配置的存储已移到登录页 LoginWindow）----
    private readonly BackupManager _backupManager = new(ScriptPaths.BackupRoot);

    // ---- 会话：登录页连接成功时冻结，主窗口只读（不再回写连接相关控件）----
    private readonly FruSession _session;
    private readonly FruResult? _initial;

    // ---- 顶部设备下拉：运行期可变的设备号（FruSession 保持不可变，只作初始化来源）----
    private bool _deviceListRefreshing;        // List 动作在跑（重入保护：连点「刷新设备」不并发）
    private bool _deviceListUpdating;          // 程序化重绑 ItemsSource/SelectedItem 期间忽略 SelectionChanged
    private FruDeviceInfo? _programmaticSelection;   // 最近一次程序化选中的项（ReferenceEquals 短路延迟事件）
    private IPsExecution? _listExecution;      // List 动作句柄（Stop / Dispose 用，不进 IsRunning）
    private DispatcherTimer? _listWatchdog;    // List 看门狗（90s 未回结果即终止，防下拉永久禁用）
    private int _listRunId;                    // List 轮次号（丢弃上一轮迟到的完成回调）
    private bool _listTimedOut;                // 本轮已按超时处理（忽略其完成回调的结果）

    /// <summary>设备下拉的常驻 ToolTip（失败时在尾部追加原因，成功刷新后复原）。</summary>
    private const string DeviceBoxTip = "FRU 设备（-Action List 枚举）；切换后自动重新只读读取该设备字段";

    // ---- 共享运行态（Task 9-11 页面复用；状态挂在 MainWindow，切页不丢、停止按钮始终有效）----
    private IPsExecution? _execution;  // 当前常驻会话动作句柄（Stop / 完成后 Dispose）
    private Process? _legacyProc;      // 当前一次性进程句柄（不在会话动词白名单的脚本：身份链 / 会话缓存）
    private string _batch = "";        // 当前批次（= 结果目录名）
    private DispatcherTimer? _progressTimer;
    private int _timingShown;          // 已输出到日志的 timer 行数（progress.jsonl 分步耗时，同一行只打印一次）

    /// <summary>是否有任务在运行（页面据此锁输入 / 启用停止）。</summary>
    internal bool IsRunning => _execution != null || _legacyProc != null;

    /// <summary>设备列表是否正在枚举（List 动作在跑）。List 不进 <see cref="IsRunning"/>，
    /// 但「切换连接」必须一并拒绝：常驻会话单飞，登录页的 Show 会排在 List 之后（最长 90s，界面无排队提示）。</summary>
    internal bool IsDeviceListRefreshing => _deviceListRefreshing || _listExecution != null;

    /// <summary>「设备列表刷新中」的统一提示文案：切换连接（<see cref="App"/>）、切换主题与起新动作（本窗口）共用，
    /// 全仓只保留这一套措辞。</summary>
    internal const string DeviceListRefreshingHint = "设备列表刷新中，请稍候再操作。";

    /// <summary>当前批次号（结果目录名，定位进度 / 结果文件用）。</summary>
    internal string Batch => _batch;

    /// <summary>当前连接会话（登录页传入；主题重建时 App 用它重建主窗口）。</summary>
    internal FruSession Session => _session;

    /// <summary>当前 FRU 设备号（顶部下拉可改）：Show / Set / RestoreImage 全部使用它。
    /// 登录页传 -1（全部）时归一为 0（首台设备），避免写入落到「全部」。</summary>
    private int CurrentDeviceId { get; set; }

    /// <summary>最近一次成功 Show/提交/恢复的结果（主题重建时 App 用它重绘查看页）。</summary>
    internal FruResult? CurrentResult => _viewSnapshot?.Result;

    /// <summary>「切换连接」被点击：由 App 关闭本窗口并重新显示登录页。</summary>
    public event EventHandler? SwitchConnectionRequested;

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
    // 改 SN 后的待关联旧 SN 队列：串行执行（前一个 Link 子进程结束才起下一个），避免 RunTask 的运行中互斥把后续项静默丢弃
    private readonly Queue<(string Old, string New)> _pendingLinks = new();
    private string _pendingLinkIdentityId = "";    // 队列所属身份（同一次提交内固定不变）

    private PendingContext? _pendingContext;   // 发起 Show 时冻结的连接上下文
    private ViewSnapshot? _viewSnapshot;       // 最近一次成功 Show 的结果与上下文

    private sealed record PendingContext(string Host, string User, int DeviceId, IpmiOptions Ipmi);

    private sealed record ViewSnapshot(FruResult Result, string Host, string User, int DeviceId,
        IpmiOptions Ipmi, string Sn, DateTime Time);

    /// <summary>最近一次提交结果的备份文件路径（Task 11 恢复页接线用；为空时恢复入口不可用）。</summary>
    internal string LastBackupFile => _lastBackupFile;

    /// <summary>当前备份/恢复页选中的备份条目（跨主机校验与恢复执行的对象）。</summary>
    private BackupEntry? _selectedBackup;

    /// <summary>查看场景进度段（ProgressScanner 7 阶段表下标）：连接→查询→完成。</summary>
    private static readonly (string Label, int StageIdx)[] ViewMilestones =
        { ("连接中", 0), ("查询中", 1), ("完成", 6) };

    /// <summary>修改场景进度段：连接→查询→备份→写入→校验→完成。</summary>
    private static readonly (string Label, int StageIdx)[] EditMilestones =
        { ("连接中", 0), ("查询中", 1), ("备份中", 2), ("写入中", 3), ("校验中", 4), ("完成", 6) };

    /// <summary>镜像恢复场景进度段：连接→查询→恢复→完成（restore 阶段下标 5；字段恢复复用 <see cref="EditMilestones"/>）。</summary>
    private static readonly (string Label, int StageIdx)[] RestoreMilestones =
        { ("连接中", 0), ("查询中", 1), ("恢复中", 5), ("完成", 6) };

    /// <summary>关联旧备份进度段：脚本无进度文件，只有「关联中 → 完成」两段。</summary>
    private static readonly (string Label, int StageIdx)[] LinkMilestones =
        { ("关联中", 0), ("完成", 6) };

    /// <summary>迁移旧备份进度段：脚本无进度文件，只有「迁移中 → 完成」两段（预演与执行共用）。</summary>
    private static readonly (string Label, int StageIdx)[] MigrateMilestones =
        { ("迁移中", 0), ("完成", 6) };

    public event PropertyChangedEventHandler? PropertyChanged;

    /// <summary>会话由登录页连接成功时传入（App 负责构造并显示本窗口）；
    /// <paramref name="initial"/> 是登录页已完成的那次 Show 结果，用于直接渲染查看页（正常路径非空）。</summary>
    internal MainWindow(FruSession session, FruResult? initial)
    {
        _session = session;
        _initial = initial;
        CurrentDeviceId = session.DeviceId >= 0 ? session.DeviceId : 0;
        InitializeComponent();
        // 执行器诊断（会话降级 / 重启重放）落到本窗口日志面板；主题重建或「切换连接」后新窗口激活时会重新挂上
        Activated += (_, _) => PsExecutorHost.DiagnosticSink = AppendLog;
    }

    private void OnLoaded(object sender, RoutedEventArgs e)
    {
        FitToScreen();   // 窗口显示后（句柄/监视器 DPI 已确定）按屏幕收窄，避免内容被裁
        ThemeBtn.Content = App.CurrentApp?.IsDarkTheme == true ? "主题：深色" : "主题：浅色";
        RefreshBackupList();

        // 登录页已完成 Show：直接用结果渲染查看页 + 落查看快照（不再二次连接）
        if (_initial is not null)
        {
            RenderViewPage(_initial);
            _viewSnapshot = new ViewSnapshot(_initial, _session.Host, _session.User, _session.DeviceId,
                _session.Ipmi, SnOf(_initial), DateTime.Now);
            TryCreateLoginSnapshot();
        }
        else
        {
            // 兜底（正常路径不会发生）：留空态提示，可在修改页「重新加载」重新取数
            MetaText.Text = "未收到连接结果，可在「修改」页点「重新加载」重新读取 FRU 字段。";
        }
        UpdateSessionBar();
        RefreshDeviceList();   // 枚举设备填下拉（失败/空列表保留兜底项，不阻断现有流程）
    }

    /// <summary>刷新顶部设备条：当前设备（地址 + 设备号）与 SN。</summary>
    private void UpdateSessionBar()
    {
        SessionText.Text = $"当前设备：{_session.Host} · 设备号 {CurrentDeviceId}";
        var sn = _viewSnapshot?.Sn ?? "";
        SnText.Text = string.IsNullOrEmpty(sn) ? "SN：-" : $"SN：{sn}";
    }

    /// <summary>「切换连接」：交回 App（关闭本窗口、重新显示登录页）。</summary>
    private void SwitchConn_Click(object sender, RoutedEventArgs e) => SwitchConnectionRequested?.Invoke(this, EventArgs.Empty);

    // ---------------- 顶部设备下拉（-Action List 枚举 / 切换后只读 Show 刷新两页） ----------------

    /// <summary>枚举 FRU 设备的超时（毫秒）：会话 request 与看门狗共用同一数值（两侧不一致会一边先杀、一边后超时）。</summary>
    private const int ListTimeoutMs = 90_000;

    /// <summary>「刷新设备」：重新枚举 FRU 设备填下拉（空列表/失败保留兜底项，不抛异常）。</summary>
    private void RefreshDevice_Click(object sender, RoutedEventArgs e) => RefreshDeviceList();

    /// <summary>
    /// 枚举 FRU 设备（<c>-Action List</c>，异步：发起动作后立即返回，结果在完成回调里回到 UI 线程处理）。
    /// 走 App 级常驻会话（<see cref="PsExecutorHost"/>），冷启动失败自动降级为一次性进程。
    /// 重入保护：List 进行中或已有 Show/Set 任务在跑时直接返回，绝不并发发起第二个动作；
    /// 挂死保护：保存动作句柄 + 90s 看门狗，超时 Stop 并复位下拉（否则下拉/「刷新设备」会永久禁用）。
    /// 仅刷新下拉与设备元信息，不改 <see cref="CurrentDeviceId"/>（首次由构造决定），避免「写错设备」。
    /// </summary>
    private void RefreshDeviceList()
    {
        if (_deviceListRefreshing) { return; }
        if (IsRunning) { Growl.Warning("任务运行中，暂不刷新设备列表。"); return; }
        if (!File.Exists(ScriptPaths.FruScript))
        {
            AppendLog($"未找到脚本 {ScriptPaths.FruScript}，设备列表未刷新（下拉保留「设备 {CurrentDeviceId}」）。");
            UpdateDeviceBoxTip($"设备列表未刷新：未找到脚本 {Path.GetFileName(ScriptPaths.FruScript)}");
            ApplyDeviceList(Array.Empty<FruDeviceInfo>(), $"设备 {CurrentDeviceId}", out _);
            return;
        }

        // 置位 / 组参数 / 打日志全部放进 try：任何一步抛异常都必须走下面的复位路径，
        // 否则 _deviceListRefreshing 永久为 true —— 按钮禁用、无看门狗、切连接与切主题也被永久拒绝。
        try
        {
            _deviceListRefreshing = true;
            _listTimedOut = false;
            var runId = ++_listRunId;
            RefreshDeviceBtn.IsEnabled = false;
            DeviceBox.IsEnabled = false;
            DeviceBox.ToolTip = DeviceBoxTip;   // 复原常驻提示，失败时再追加原因

            // 毫秒级批次号：脚本不清理旧 result.json，秒级目录会在「同秒二次刷新」时复用上一轮结果
            var batch = "L" + DateTime.Now.ToString("yyyyMMdd_HHmmss_fff");
            var outDir = Path.Combine(ScriptPaths.OutRoot, batch);
            var startUtc = DateTime.UtcNow;   // 判定 result.json 是否本轮写入的时间基准
            var psArgs = FruArgsBuilder.ListDevices(_session.Host, _session.User, _session.Pass, outDir, CurrentIpmi());
            // 会话侧参数用 ToJsonArgs（参数对象），进程侧参数用同一份 PsArgs 展开成命令行：
            // 冷启动失败降级为一次性进程时，两边参数完全一致
            var request = PsActionRequest.ForSession(PsVerbs.FruList, psArgs.ToJsonArgs(), ListTimeoutMs)
                .WithProcessTarget(ScriptPaths.FruScript, psArgs);
            AppendLog(Environment.NewLine + "> " + ScriptPaths.FruScript + " " + request.CommandLine);
            WriteCmdLog(ScriptPaths.FruScript + " " + request.CommandLine);

            var execution = PsExecutorHost.Current.Start(request, AppendLog, onProgress: null);
            _listExecution = execution;
            _ = ObserveDeviceListAsync(execution, outDir, startUtc, runId);
            StartListWatchdog();
        }
        catch (Exception ex)
        {
            _deviceListRefreshing = false;
            // 启动失败也要短路迟到回调：请求已在下面释放，但它仍可能回调 OnDeviceListLoaded；
            // 置位后与「真超时」走同一短路分支，避免再打一条失败日志并二次 ApplyDeviceList
            _listTimedOut = true;
            StopListWatchdog();
            ReleaseListExecution();
            AppendLog("启动设备列表刷新失败：" + ex.Message);
            Growl.Error("启动设备列表刷新失败，详见运行日志。");
            UpdateDeviceBoxTip("设备列表刷新失败：" + ex.Message);
            ApplyDeviceList(Array.Empty<FruDeviceInfo>(), $"设备 {CurrentDeviceId}", out _);
            RestoreDeviceControls();
        }
    }

    /// <summary>等 List 动作结果后回 UI 线程处理。必须非阻塞：完成回调线程不得同步等 UI（会与释放互等死锁）。</summary>
    private async System.Threading.Tasks.Task ObserveDeviceListAsync(IPsExecution execution, string outDir,
        DateTime startUtc, int runId)
    {
        var outcome = await execution.Completion.ConfigureAwait(false);
        try { _ = Dispatcher.BeginInvoke(new Action(() => OnDeviceListLoaded(outDir, outcome, startUtc, runId))); }
        catch (InvalidOperationException) { /* 窗口/Dispatcher 已关闭 */ }
        catch (System.Threading.Tasks.TaskCanceledException) { /* Dispatcher 正在关闭 */ }
        catch (Exception ex) { try { AppendLog("设备列表回调异常：" + ex.Message); } catch { /* 关窗竞态下连日志都可能失败 */ } }
    }

    /// <summary>List 看门狗：90s 未回结果即停止动作并复位下拉（脚本内部无超时，网络黑洞可能无限等）。</summary>
    private void StartListWatchdog()
    {
        StopListWatchdog();
        _listWatchdog = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(ListTimeoutMs) };
        _listWatchdog.Tick += (_, _) =>
        {
            if (!_deviceListRefreshing) { StopListWatchdog(); return; }
            _listTimedOut = true;
            _deviceListRefreshing = false;
            StopListWatchdog();
            // Stop 负责发 cancel（会话）或杀进程树（一次性进程），完成后仍会回调，由 _listTimedOut 短路
            _listExecution?.Stop();
            ReleaseListExecution();
            AppendLog("设备列表刷新超时（90s），已终止枚举进程；下拉保留当前设备。");
            Growl.Warning("设备列表刷新超时，已终止；下拉保留当前设备。");
            UpdateDeviceBoxTip("设备列表刷新超时（90s），已终止枚举进程");
            ApplyDeviceList(Array.Empty<FruDeviceInfo>(), $"设备 {CurrentDeviceId}", out _);
            RestoreDeviceControls();
        };
        _listWatchdog.Start();
    }

    private void StopListWatchdog()
    {
        _listWatchdog?.Stop();
        _listWatchdog = null;
    }

    /// <summary>释放 List 动作句柄（完成 / 超时 / 启动失败三条路径共用）。</summary>
    private void ReleaseListExecution()
    {
        var execution = _listExecution;
        _listExecution = null;
        if (execution is null) return;
        // 执行器的 Dispose 只做「请求中止 + 释放取消源」，不阻塞等输出收尾，
        // 因此可以直接在 UI 线程释放（旧实现要后台延迟 300ms 规避 Process.Dispose 的死锁）
        try { execution.Dispose(); } catch { /* 已释放 */ }
    }

    /// <summary>
    /// List 动作结束（UI 线程）：按执行结果 + result.json 的 <c>success</c>/<c>action</c> 区分
    /// 「枚举失败」「枚举成功但 0 台设备」「正常」，分别给可诊断信息；下拉始终保留兜底项。
    /// </summary>
    private void OnDeviceListLoaded(string outDir, PsActionOutcome outcome, DateTime startUtc, int runId)
    {
        if (runId != _listRunId) { return; }   // 上一轮的迟到回调：不得清掉本轮的刷新状态

        // 超时（看门狗判定，或会话请求自身 90s 超时）：沿用「刷新超时」文案，忽略该轮结果
        if (_listTimedOut || outcome.TimedOut)
        {
            _listTimedOut = false;
            StopListWatchdog();
            ReleaseListExecution();
            if (_deviceListRefreshing)   // 会话先超时的情况看门狗还没跑过：这里补一次复位 + 兜底
            {
                _deviceListRefreshing = false;
                AppendLog("设备列表刷新超时（90s），已终止枚举进程；下拉保留当前设备。");
                Growl.Warning("设备列表刷新超时，已终止；下拉保留当前设备。");
                UpdateDeviceBoxTip("设备列表刷新超时（90s），已终止枚举进程");
                ApplyDeviceList(Array.Empty<FruDeviceInfo>(), $"设备 {CurrentDeviceId}", out _);
                RestoreDeviceControls();
            }
            AppendLog($"设备列表枚举已因超时终止（{outcome.Code}），忽略其结果。");
            return;
        }

        StopListWatchdog();
        ReleaseListExecution();
        _deviceListRefreshing = false;
        RestoreDeviceControls();
        AppendExecutionDiagnostics(outcome, ListTimeoutMs);   // List 的超时即 ListTimeoutMs（与请求 / 看门狗同值）

        // 会话模式没有退出码（恒 -1）：失败原因用结果码表达，避免日志出现误导性的「退出码 -1」
        var exitInfo = outcome.Kind == PsExecutionKind.Process
            ? $"退出码 {outcome.ExitCode}"
            : $"结果码 {outcome.Code}";

        var resultPath = Path.Combine(outDir, "result.json");
        var exists = File.Exists(resultPath);
        var result = ResultParser.Parse(resultPath);
        var devices = result.Devices;   // ResultParser 内部已用 DeviceListParser.ParseDevices（同一实现，不二次读盘）
        var listOk = exists && result.Success
                     && string.Equals(result.Action, "List", StringComparison.OrdinalIgnoreCase)
                     && File.GetLastWriteTimeUtc(resultPath) >= startUtc;   // 排除陈旧 result.json

        if (!listOk)
        {
            var why = !exists
                ? "未生成 result.json"
                : !result.Success
                    ? "result.json 标记成功=false"
                    : $"result.json 的 action 为「{result.Action}」而非 List";
            AppendLog($"设备列表刷新失败（{exitInfo}，{why}）：下拉保留兜底项「设备 {CurrentDeviceId}」，写入仍指向该设备号。");
            Growl.Warning("设备列表刷新失败，详见运行日志；下拉保留当前设备。");
            UpdateDeviceBoxTip($"设备列表刷新失败：{why}（{exitInfo}）");
            ApplyDeviceList(Array.Empty<FruDeviceInfo>(), $"设备 {CurrentDeviceId}", out _);
            return;
        }

        var usedFallback = ApplyDeviceList(devices, "未枚举设备", out var selected);
        if (devices.Count == 0)
        {
            AppendLog($"设备列表刷新成功但未枚举到设备（deviceId={CurrentDeviceId}）：下拉保留兜底项「{selected.Display}」。");
            Growl.Info("未枚举到 FRU 设备，下拉保留当前设备号。");
            UpdateDeviceBoxTip("设备列表刷新成功：未枚举到设备");
        }
        else if (usedFallback)
        {
            AppendLog($"当前设备号 {CurrentDeviceId} 不在枚举结果中（共 {devices.Count} 台）：保留原设备号，请确认后再写入。");
            Growl.Warning($"当前设备号 {CurrentDeviceId} 不在枚举结果中，已保留原设备号（不会自动切换到其他设备）。");
            UpdateDeviceBoxTip($"当前设备号 {CurrentDeviceId} 不在枚举结果中（共 {devices.Count} 台）");
        }
        else
        {
            AppendLog($"设备列表已刷新：共 {devices.Count} 台（{string.Join("、", devices.Select(d => d.Display))}）。");
        }
    }

    /// <summary>把失败/异常原因挂到设备下拉的 ToolTip（悬停可诊断；成功刷新时复原为常驻提示）。</summary>
    private void UpdateDeviceBoxTip(string message) => DeviceBox.ToolTip = DeviceBoxTip + Environment.NewLine + message;

    /// <summary>List 结束后恢复下拉与刷新按钮可用性（运行中仍禁用）。</summary>
    private void RestoreDeviceControls()
    {
        RefreshDeviceBtn.IsEnabled = !IsRunning;
        DeviceBox.IsEnabled = !IsRunning;
    }

    /// <summary>
    /// 重绑下拉：<paramref name="CurrentDeviceId"/> 命中则以它选中；未命中时插入兜底项保留原设备号
    /// （绝不静默改成别的设备）。返回是否用了兜底项。
    /// </summary>
    private bool ApplyDeviceList(IReadOnlyList<FruDeviceInfo> devices, string fallbackName, out FruDeviceInfo selected)
    {
        var items = devices.ToList();
        var matched = items.FirstOrDefault(d => d.Id == CurrentDeviceId);
        selected = matched ?? new FruDeviceInfo(CurrentDeviceId, fallbackName, "", "", "");
        if (matched is null) { items.Insert(0, selected); }

        _deviceListUpdating = true;   // 程序化选中不算用户切换（不触发自动 Show）
        _programmaticSelection = selected;
        try
        {
            DeviceBox.ItemsSource = items;
            DeviceBox.SelectedItem = selected;
        }
        finally { _deviceListUpdating = false; }

        UpdateDeviceMeta(selected);
        return matched is null;
    }

    /// <summary>顶部设备元信息：<c>名称（ID n） · 制造商 · 序列号</c>，缺值用 <c>-</c>。</summary>
    private void UpdateDeviceMeta(FruDeviceInfo? info)
    {
        if (info is null) { DeviceMetaText.Text = "设备信息：-"; return; }
        var name = string.IsNullOrWhiteSpace(info.Name) ? "-" : info.Name.Trim();
        var mfg = string.IsNullOrWhiteSpace(info.BoardMfg) ? "-" : info.BoardMfg.Trim();
        var sn = string.IsNullOrWhiteSpace(info.BoardSerial) ? "-" : info.BoardSerial.Trim();
        DeviceMetaText.Text = $"{name}（ID {info.Id}） · {mfg} · {sn}";
    }

    /// <summary>
    /// 用户切换设备：先把「查看」页置为「读取中」（清掉上一台设备的字段，避免张冠李戴），
    /// 再更新 <see cref="CurrentDeviceId"/> 与顶部条，最后重新执行**只读 Show**
    /// （与「重新加载」同一路径）刷新查看页与修改页字段网格。
    /// 这里绝不触发 Set / RestoreImage：切换设备本身不产生 FRU 写入。
    /// </summary>
    private void DeviceBox_SelectionChanged(object sender, System.Windows.Controls.SelectionChangedEventArgs e)
    {
        if (!IsLoaded || _deviceListUpdating) { return; }
        if (DeviceBox.SelectedItem is not FruDeviceInfo info) { return; }
        // 程序化选中项（重绑下拉 / 运行中回退）即便事件被延后触发也不当作切换；
        // 但必须同时满足「就是当前设备号」——否则用户从 B 切回最初那台 A（A 恰是程序化选中项实例）会被误吞，
        // 出现「下拉显示 A、写入目标仍是 B」的写错设备风险。
        if (ReferenceEquals(DeviceBox.SelectedItem, _programmaticSelection) && info.Id == CurrentDeviceId) { return; }

        UpdateDeviceMeta(info);
        if (info.Id == CurrentDeviceId) { return; }
        if (IsRunning)
        {
            // 运行中不改设备号：把下拉回退到当前设备，避免「显示的设备」与「正在写的设备」不一致
            Growl.Warning("任务运行中不能切换设备，请先等待结束或停止。");
            SelectDeviceInBox(CurrentDeviceId);
            return;
        }

        CurrentDeviceId = info.Id;
        InvalidateViewPage("读取中", $"设备号：{info.Id}（读取中）");
        UpdateSessionBar();
        AppendLog($"已切换 FRU 设备：{info.Display}，重新读取该设备字段。");
        if (!LoadCurrent())   // 只读 Show（与「重新加载」同款逻辑）
        {
            // 前置校验失败（脚本缺失/已有任务）：别让查看页停在「读取中」
            InvalidateViewPage("未读取", $"设备号：{info.Id}（未读取，请点「重新加载」）");
        }
    }

    /// <summary>
    /// 让「查看」页失效并进入指定状态：清字段表、清旧快照（旧快照属于上一台设备，不得再参与
    /// 切页自动同步与 SN 展示），保证顶部设备号与查看页字段永远自洽。
    /// </summary>
    private void InvalidateViewPage(string badgeText, string metaText)
    {
        FieldGrid.ItemsSource = null;
        EmptyFieldHint.Visibility = Visibility.Visible;
        _viewSnapshot = null;
        Status = "Idle";
        StatusBadge.Text = badgeText;
        MetaText.Text = metaText;
    }

    /// <summary>把下拉选中项恢复为指定设备号（用于运行中拒绝切换时的回退）。</summary>
    private void SelectDeviceInBox(int deviceId)
    {
        var items = DeviceBox.ItemsSource as IReadOnlyList<FruDeviceInfo>;
        var target = items?.FirstOrDefault(d => d.Id == deviceId);
        if (target is null) { return; }
        _deviceListUpdating = true;
        _programmaticSelection = target;
        try { DeviceBox.SelectedItem = target; }
        finally { _deviceListUpdating = false; }
        UpdateDeviceMeta(target);
    }

    // ---------------- 共享运行态：启动 / 停止 / 日志 / 进度 ----------------

    /// <summary>启动常驻会话动作（<see cref="PsVerbs"/> 白名单内的 FRU 动作）：锁输入、日志预览 + cmdlog 落盘（均打码）、
    /// 进度计时，结果回 UI 线程收尾。批次号取 outDir 的目录名（out\&lt;batch&gt;）。
    /// <paramref name="request"/> 必须带进程目标（<see cref="PsActionRequest.WithProcessTarget"/>），
    /// 否则冷启动失败时无法降级为一次性进程。onCompleted 在收尾末尾（UI 线程）执行，业务成败由它读 result.json 判定。</summary>
    internal void RunTask(PsActionRequest request, string outDir, Action<string>? onCompleted = null,
        (string Label, int StageIdx)[]? milestones = null)
    {
        if (!TryBeginTaskRun(request.ScriptPath, request.CommandLine, outDir)) { return; }

        try
        {
            var execution = PsExecutorHost.Current.Start(request, AppendLog, onProgress: null);   // 输出行经 AppendLog 打码上 UI
            _execution = execution;
            _ = ObserveExecutionAsync(execution, outDir, request.TimeoutMs, onCompleted);
        }
        catch (Exception ex)
        {
            // 提交动作失败必须立刻解锁，否则 SetRunning(true) 锁住的输入与「切换连接」会一直卡死
            SetRunning(false);
            StageText.Text = "失败";
            ProgressBar.Value = 0;
            ProgressText.Text = "0%";
            Growl.Error("启动任务失败：" + ex.Message);
            return;
        }
        StartProgressTimer(outDir, milestones ?? ViewMilestones);
    }

    /// <summary>启动一次性进程任务（<b>不在</b> <see cref="PsVerbs"/> 白名单的脚本：身份链 / 会话缓存等）：
    /// 常驻会话没有对应动词，只能每次起一个 powershell.exe，故保留历史路径。
    /// 锁输入、日志预览 + cmdlog 落盘（均打码）、进度计时、退出回调。onCompleted 在退出回调末尾（UI 线程）执行。</summary>
    internal void RunTask(string scriptPath, string args, string outDir, Action<string>? onCompleted = null,
        (string Label, int StageIdx)[]? milestones = null)
    {
        if (!TryBeginTaskRun(scriptPath, args, outDir)) { return; }

        try
        {
            _legacyProc = ProcessRunner.StartPs1(scriptPath, args,
                onOutput: AppendLog,   // 后台线程回调：内部打码 + Dispatcher 调度
                onExit: code =>
                {
                    // 用户直关窗口时 App 会先 StopTask，Dispatcher 可能已关闭：忽略回调而不是在后台线程抛异常
                    // 统一非阻塞约定：Exited 线程不得同步等 UI
                    try
                    {
                        _ = Dispatcher.BeginInvoke(new Action(() =>
                        {
                            AppendLog($"退出码 {code}（0=正常走完 ≠ 全部通过，结论以结果文件为准）");
                            FinishTaskRun(outDir, onCompleted);
                        }));
                    }
                    catch (InvalidOperationException) { /* 窗口/Dispatcher 已关闭 */ }
                    catch (System.Threading.Tasks.TaskCanceledException) { /* Dispatcher 正在关闭 */ }
                });
        }
        catch (Exception ex)
        {
            // 起进程失败必须立刻解锁，否则 SetRunning(true) 锁住的输入与「切换连接」会一直卡死
            SetRunning(false);
            StageText.Text = "失败";
            ProgressBar.Value = 0;
            ProgressText.Text = "0%";
            Growl.Error("启动任务失败：" + ex.Message);
            return;
        }
        StartProgressTimer(outDir, milestones ?? ViewMilestones);
    }

    /// <summary>任务公共前置：运行中互斥、脚本存在性、批次 + 命令日志、锁输入。返回 false 表示已提示、调用方应直接返回。</summary>
    private bool TryBeginTaskRun(string scriptPath, string commandLineArgs, string outDir)
    {
        if (IsRunning) { Growl.Warning("已有任务运行中，请先等待结束或停止。"); return false; }
        if (!File.Exists(scriptPath)) { Growl.Error($"未找到脚本 {scriptPath}（部署时与 exe 旁挂）。"); return false; }

        _batch = Path.GetFileName(outDir.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar));
        AppendLog(Environment.NewLine + "> " + scriptPath + " " + commandLineArgs);
        WriteCmdLog(scriptPath + " " + commandLineArgs);
        SetRunning(true);
        StageText.Text = "运行中";
        BatchText.Text = _batch;
        return true;
    }

    /// <summary>等动作结果后回 UI 线程收尾。必须非阻塞：Completion 的回调线程不得同步等 UI。</summary>
    private async System.Threading.Tasks.Task ObserveExecutionAsync(IPsExecution execution, string outDir,
        int timeoutMs, Action<string>? onCompleted)
    {
        var outcome = await execution.Completion.ConfigureAwait(false);
        try
        {
            _ = Dispatcher.BeginInvoke(new Action(() => OnExecutionFinished(execution, outcome, outDir, timeoutMs, onCompleted)));
        }
        catch (InvalidOperationException) { /* 窗口/Dispatcher 已关闭 */ }
        catch (System.Threading.Tasks.TaskCanceledException) { /* Dispatcher 正在关闭 */ }
    }

    /// <summary>常驻会话动作收尾（UI 线程）：先补会话诊断日志，再停表复位运行态，最后释放句柄。
    /// <b>业务成败不看 outcome.Ok</b>：Ok 只代表协议层/进程层成功，结论一律由页面回调读 result.json 判定。</summary>
    private void OnExecutionFinished(IPsExecution execution, PsActionOutcome outcome, string outDir,
        int timeoutMs, Action<string>? onCompleted)
    {
        AppendExecutionDiagnostics(outcome, timeoutMs);
        if (outcome.Kind == PsExecutionKind.Process)
        {
            AppendLog($"退出码 {outcome.ExitCode}（0=正常走完 ≠ 全部通过，结论以结果文件为准）");
        }
        else
        {
            // 超时/停止的尾句由 FinishTaskRun 的唯一结果行给出：这里再补一遍会在一次超时里打出两行相同尾句
            var tail = outcome.TimedOut || outcome.Canceled ? "。" : "；结论以结果文件为准。";
            AppendLog($"动作结束（{outcome.Code}，耗时 {(long)outcome.Duration.TotalMilliseconds}ms）{tail}");
        }

        FinishTaskRun(outDir, onCompleted, outcome);
        try { execution.Dispose(); } catch { /* 已释放 */ }
    }

    /// <summary>任务收尾公共段（UI 线程）：补一次增量耗时输出 → 停表复位运行态 → 展示结束态 → 页面回调。
    /// <paramref name="outcome"/> 为空表示一次性进程路径（退出码已由调用方打印）。</summary>
    private void FinishTaskRun(string outDir, Action<string>? onCompleted, PsActionOutcome? outcome = null)
    {
        // 停表前补一次增量输出：覆盖「最后一次 tick → 动作结束」之间写入的 timer 行
        AppendNewTimings(outDir);
        SetRunning(false);   // 停里程碑计时器 + 复位运行态标记（含 _execution / _legacyProc）
        if (outcome is { TimedOut: true })
        {
            StageText.Text = "已超时";
            AppendLog($"任务已超时终止（{outcome.Code}），结论以结果文件为准。");
        }
        else if (outcome is { Canceled: true })
        {
            StageText.Text = "已停止";
            AppendLog("任务已被停止，结论以结果文件为准。");
        }
        else
        {
            StageText.Text = "完成";
        }
        ProgressBar.Value = 1;
        ProgressText.Text = "100%";
        onCompleted?.Invoke(outDir);   // 页面级结果处理（填字段表 / verify 展示）
    }

    /// <summary>执行器给出的会话层诊断补进日志（降级 / 重启重放 / 协议层失败 / 超时 / 已停止）：
    /// 这几行只解释「动作怎么跑的」，业务结论仍由页面回调读 result.json。</summary>
    private void AppendExecutionDiagnostics(PsActionOutcome outcome, int timeoutMs)
    {
        if (outcome.FellBackToProcess)
        {
            AppendLog("[session] 常驻会话冷启动失败，本次已降级为一次性进程。");
        }
        if (outcome.AutoRestarted)
        {
            AppendLog("[session] 会话已重启并重放只读动作。");
        }
        if (!outcome.Ok)
        {
            AppendLog($"[错误] {outcome.Code} {outcome.Error}");
        }
        if (outcome.TimedOut || outcome.Canceled)
        {
            // 停止/超时只在这里打一行「已请求 worker 停止、等它收尾」；最终状态由 FinishTaskRun 的唯一结果行给出。
            // （旧现象：这里再写一遍「…结论以结果文件为准」，与结果行几乎一字不差，一次停止/超时会连打两行。）
            AppendLog(outcome.TimedOut
                ? $"[超时] 动作已到 {(timeoutMs > 0 ? timeoutMs : SessionProtocol.DefaultTimeoutMs) / 1000} 秒超时上限，" +
                  "已请求 worker 停止并等待收尾；硬件侧可能仍在执行，请勿立即重复提交写动作。"
                : "已请求停止，等待 worker 收尾…");
        }
    }

    /// <summary>停止当前任务（会话动作发 cancel，一次性进程杀进程树）；页面与停止按钮共用。</summary>
    internal void StopTask()
    {
        _execution?.Stop();   // Stop 负责中止动作并回收进程树
        try { _legacyProc?.Kill(entireProcessTree: true); } catch { /* 已退出则忽略 */ }
    }

    /// <summary>追加日志行：先经 LogRedactor 打码（命令预览 / 日志流统一，防密码泄漏），再 Dispatcher 调度上 UI。</summary>
    internal void AppendLog(string line)
    {
        var safe = LogRedactor.RedactLine(line);
        // 直关窗口杀进程时，被杀进程的最后输出可能在 Dispatcher 关闭中到达：直接丢弃，避免后台线程抛异常
        if (Dispatcher.HasShutdownStarted) { return; }
        // 必须非阻塞：进程输出回调线程若同步等 UI，会在 Process.Dispose 等待输出收尾时死锁
        try
        {
            _ = Dispatcher.BeginInvoke(new Action(() =>
            {
                LogBox.AppendText(safe + Environment.NewLine);
                LogBox.ScrollToEnd();
            }));
        }
        catch (InvalidOperationException) { /* 窗口/Dispatcher 已关闭 */ }
        catch (System.Threading.Tasks.TaskCanceledException) { /* Dispatcher 正在关闭 */ }
        catch (OperationCanceledException) { /* 关窗竞态：静默丢弃该行日志 */ }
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

    /// <summary>取当前会话的连接参数（登录页已校验并落盘；此处只做运行中/脚本存在性校验，不写任何存储）。
    /// 校验失败返回 null 并 Growl 提示。</summary>
    private (string Host, string User, string Pass, IpmiOptions Ipmi)? TryCollectConnection()
    {
        if (IsRunning) { Growl.Warning("已有任务运行中，请先等待结束或停止。"); return null; }
        // 设备枚举期间拒绝起第二个动作（List 不占 _execution，需单独互斥：避免 HDM 会话数/ipmitool 互斥）
        if (IsDeviceListRefreshing) { Growl.Warning(DeviceListRefreshingHint); return null; }
        if (!File.Exists(ScriptPaths.FruScript)) { Growl.Error($"未找到脚本 {ScriptPaths.FruScript}（部署时与 exe 旁挂）。"); return null; }
        return (_session.Host, _session.User, _session.Pass, _session.Ipmi);
    }

    /// <summary>当前会话的 IPMI 配置（登录页已组装并持久化；User/Pass 恒 null，脚本回退 HDM 凭据）。</summary>
    private IpmiOptions CurrentIpmi() => _session.Ipmi;

    /// <summary>只读取当前连接上下文供同步比较（不写任何存储，不弹提示）；地址为空返回 null。</summary>
    private (string Host, string User, IpmiOptions Ipmi)? CurrentContext()
    {
        if (string.IsNullOrEmpty(_session.Host)) { return null; }
        return (_session.Host, _session.User, CurrentIpmi());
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
        UpdateSessionBar();   // 「重新加载」拿到的 SN 可能变化：顶部设备条同步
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
        UpdateSessionBar();   // SN 可能被写入/恢复改写：顶部设备条同步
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
            || CurrentDeviceId != s.DeviceId
            || !SameIpmi(ipmi, s.Ipmi)) { return; }

        RenderFields(s.Result);
        _loadedHost = s.Host;
        _loadedSn = s.Sn;
        _loadedDeviceId = s.DeviceId;
        EditStatus = "Success";
        EditStatusBadge.Text = "已同步";
        EditResultMeta.Text = $"已从查看页同步（{s.Time:HH:mm:ss}），可直接编辑；点「重新加载」可强制刷新。";
    }

    // ---------------- 查看页渲染 ----------------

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

    // ---------------- 修改流程 ----------------

    /// <summary>加载当前值（按钮入口）：只读 Show 一次（见 <see cref="LoadCurrent"/>）。</summary>
    private void LoadCurrent_Click(object sender, RoutedEventArgs e) => LoadCurrent();

    /// <summary>
    /// 只读 Show：取当前设备号 <see cref="CurrentDeviceId"/> 读一次字段，渲染查看页与修改页字段网格。
    /// 「重新加载」按钮与「顶部设备下拉切换」共用本路径——只读，绝不触发 Set / RestoreImage。
    /// 返回是否真的发起了 Show（前置校验失败返回 false）。
    /// </summary>
    private bool LoadCurrent()
    {
        var conn = TryCollectConnection();
        if (conn is null) return false;
        var (host, user, pass, ipmi) = conn.Value;
        var deviceId = CurrentDeviceId;
        _loadedHost = FruArgsBuilder.NormalizeHost(host);
        _loadedSn = "";                               // 与 host 同属一次加载尝试：加载失败/未回读到 SN 时不得沿用上一次的 SN
        _loadedDeviceId = deviceId;

        var batch = "E" + DateTime.Now.ToString("yyyyMMdd_HHmmss");
        var outDir = Path.Combine(ScriptPaths.OutRoot, batch);
        var psArgs = FruArgsBuilder.Show(host, user, pass, deviceId, outDir, ipmi);
        // 只读预览：timeoutMs=0 用会话默认超时；补进程目标以便会话冷启动失败时降级
        var request = PsActionRequest.ForSession(PsVerbs.FruShow, psArgs.ToJsonArgs(), timeoutMs: 0)
            .WithProcessTarget(ScriptPaths.FruScript, psArgs);

        ResetEditState("连接中");
        _pendingContext = new(FruArgsBuilder.NormalizeHost(host), user, deviceId, ipmi);
        RunTask(request, outDir, ParseLoadResult, EditMilestones);
        return true;
    }

    /// <summary>加载流程结束：成功按 result.Fields + result.Writable 渲染字段行；失败提示（日志已含脚本错误输出）。</summary>
    private void ParseLoadResult(string outDir)
    {
        var resultPath = Path.Combine(outDir, "result.json");
        var result = ResultParser.Parse(resultPath);
        if (!result.Success)
        {
            var why = File.Exists(resultPath)
                ? "result.json 标记成功=false"
                : "未生成 result.json（连接失败或任务被停止）";
            EditStatus = "Failed";
            EditStatusBadge.Text = "加载失败";
            EditResultMeta.Text = "连接失败，请检查 HDM 地址/用户名/密码（密码留空时确认本机已保存登录状态），详见运行日志。";
            Growl.Error("重新加载失败：请检查连接参数，详见运行日志。");
            // 查看页失效：不再保留上一台设备（或上一次读取）的字段，避免与顶部设备号张冠李戴
            InvalidateViewPage("读取失败", $"设备号：{CurrentDeviceId}（读取失败，详见运行日志）");
            UpdateSessionBar();
            UpdateDeviceBoxTip($"设备 {CurrentDeviceId} 读取失败：{why}");
            AppendLog($"设备 {CurrentDeviceId} 读取失败（{why}）：查看页已失效，请检查设备该 FRU 是否存在或授权是否不足。");
            return;
        }

        RenderFields(result);
        RenderViewPage(result);   // 查看页同步刷新（顶部设备下拉切换后两页都必须是最新设备的数据）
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
        var deviceId = CurrentDeviceId;
        // 目标设备必须与加载当前值时一致（改动明细针对该设备计算，防误写）
        if (FruArgsBuilder.NormalizeHost(host) != _loadedHost || deviceId != _loadedDeviceId)
        {
            Growl.Warning("连接参数（HDM 地址或设备号）已变更，请「重新加载」后再提交。");
            return;
        }

        var prompt = "写入 FRU 不可撤销，提交前将自动备份。改动明细（旧 → 新）：\n" +
                     string.Join("\n", _diffs.Select(d =>
                         $"  {d.Label}（{d.Key}）：{(string.IsNullOrEmpty(d.OldValue) ? "<空>" : d.OldValue)} → {(string.IsNullOrEmpty(d.NewValue) ? "<空>" : d.NewValue)}"));
        // spec 5.6.5：本次会改 SN 时，写入前预告「提交后还会询问是否关联旧备份」（不改确认流程与按钮语义）
        var changesSn = _diffs.Any(d =>
            (string.Equals(d.Key, "board_serial_number", StringComparison.Ordinal) ||
             string.Equals(d.Key, "product_serial_number", StringComparison.Ordinal)) &&
            !string.Equals(d.OldValue, d.NewValue, StringComparison.Ordinal));
        if (changesSn)
        {
            prompt += "\n\n注意：本次会修改序列号，提交完成后系统会询问是否把旧 SN 的备份关联到本设备。";
        }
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
        var psArgs = FruArgsBuilder.Set(host, user, pass, deviceId, setItems, jsonFile: null,
            force: true, yes: true, outDir, backupFile, ipmi,
            backupDir: ipmi.Enabled ? ScriptPaths.BackupRoot : null);
        // 写动作：给足 5 分钟（多次写入 + 回读校验），且不得用只读动词（只读动词会在会话重启后自动重放）
        var request = PsActionRequest.ForSession(PsVerbs.FruSet, psArgs.ToJsonArgs(), 300_000)
            .WithProcessTarget(ScriptPaths.FruScript, psArgs);

        EditStatus = "Idle";
        EditStatusBadge.Text = "提交中";
        EditResultMeta.Text = "";
        SkippedTagHint.Visibility = Visibility.Collapsed;
        RunTask(request, outDir, ParseSetResult, EditMilestones);
    }

    /// <summary>提交流程结束：展示 verify（passed/failed/noop）+ written 明细；backupFile 非空时启用恢复入口。</summary>
    private void ParseSetResult(string outDir)
    {
        var result = ResultParser.Parse(Path.Combine(outDir, "result.json"));
        if (!string.IsNullOrEmpty(result.BackupFile)) { _lastBackupFile = result.BackupFile; }
        WrittenGrid.ItemsSource = result.Written.Count > 0 ? result.Written : null;
        EmptyWrittenHint.Visibility = result.Written.Count > 0 ? Visibility.Collapsed : Visibility.Visible;

        var backupNote = string.IsNullOrEmpty(result.BackupFile) ? "" : $"    备份：{Path.GetFileName(result.BackupFile)}";
        var promptLink = false;        // 仅 verify=passed 且写入成功时，结果页呈现后再询问是否关联旧备份
        string? linkIdentityId = null; // 身份在 _loadedSn 改写前取（见下）
        switch (result.Verify)
        {
            case "passed" when result.Success:
                // 身份必须在下面 _loadedSn = SnOf(result) 改写前取：改写后解析用的是新 SN，注册表里可能还没登记 → null
                linkIdentityId = CurrentIdentityId();
                promptLink = true;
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

        // 结果一律可见：切到「提交结果」页签（内容仍是实际结果，不伪造）；先呈现结果，再询问是否关联旧备份
        EditTab.SelectedIndex = 2;
        if (promptLink) { PromptLinkOldSerial(result, linkIdentityId); }
    }

    /// <summary>
    /// 写入成功（verify=passed）后提醒关联旧备份：本次改写了板卡/产品序列号且旧值≠新值时，把旧 SN 收集进队列
    /// （过滤 / 去重 / 占位跳过），交给 <see cref="PromptNextLink"/> 逐个询问并**串行**执行关联。
    /// <paramref name="identityId"/> 由调用方在 <c>_loadedSn</c> 改写**之前**解析（否则新 SN 尚未登记 → null）。
    /// </summary>
    private void PromptLinkOldSerial(FruResult result, string? identityId)
    {
        if (string.IsNullOrEmpty(identityId))
        {
            AppendLog("当前设备还没有身份记录，已跳过旧 SN 备份关联（可稍后在备份页用「关联旧备份」处理）。");
            return;
        }
        if (!File.Exists(ScriptPaths.IdentityScript))
        {
            Growl.Error($"未找到脚本 {ScriptPaths.IdentityScript}（部署时与 exe 旁挂）。");
            return;
        }

        // 队列仅在本轮有效：入口即清空并重置身份（上一轮 Link 启动失败等异常会留下未消费的旧 SN，
        // 若带到本轮就会用当前设备身份去关联别的设备的旧 SN）
        _pendingLinks.Clear();
        _pendingLinkIdentityId = identityId;
        var seen = new HashSet<string>(StringComparer.Ordinal);   // 同一旧 SN（板卡+产品都改了同一个值）只问一次
        foreach (var field in result.Written)
        {
            var isSnKey = string.Equals(field.Key, "board_serial_number", StringComparison.Ordinal) ||
                          string.Equals(field.Key, "product_serial_number", StringComparison.Ordinal);
            if (!isSnKey) { continue; }

            var oldSn = (field.OldValue ?? "").Trim();
            var newSn = (field.Value ?? "").Trim();
            if (oldSn.Length == 0 || string.Equals(oldSn, newSn, StringComparison.Ordinal)) { continue; }
            if (!seen.Add(oldSn)) { continue; }
            if (FruIdentityStore.IsPlaceholderSerial(oldSn))
            {
                AppendLog($"旧序列号 {oldSn} 是占位值（N/A / NOSN / IP 地址），脚本不会把它当身份键，已跳过旧备份关联。");
                continue;
            }
            _pendingLinks.Enqueue((oldSn, newSn));
        }
        PromptNextLink();
    }

    /// <summary>
    /// 逐个处理待关联旧 SN（串行）：队列空则收尾返回；否则取出一项弹「是/否」（默认「是」），
    /// 选「否」继续下一项；选「是」起 Link 子进程后立即返回，等它结束（<c>SetRunning(false)</c> 已清空运行态句柄）
    /// 再由完成回调继续下一项 —— 因此永远不会触发 <see cref="RunTask"/> 的「已有任务运行中」互斥。
    /// </summary>
    private void PromptNextLink()
    {
        while (_pendingLinks.Count > 0)
        {
            var (oldSn, newSn) = _pendingLinks.Dequeue();
            var answer = System.Windows.MessageBox.Show(this, BuildLinkPrompt(oldSn, newSn),
                "关联旧备份", MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.Yes);
            if (answer != MessageBoxResult.Yes) { continue; }

            // 每次新建结果目录（毫秒级时间戳：连续两次关联不会撞同一目录、互相覆盖 result.json）；脚本自建目录并写 result.json
            var outDir = Path.Combine(ScriptPaths.OutRoot, "K" + DateTime.Now.ToString("yyyyMMdd_HHmmss_fff"));
            // 该脚本不在常驻会话动词白名单，只能一次性进程
            RunTask(ScriptPaths.IdentityScript,
                FruArgsBuilder.LinkOldSerial(ScriptPaths.BackupRoot, _pendingLinkIdentityId, oldSn, outDir).ToCommandLine(),
                outDir,
                completed =>
                {
                    ParseLinkAfterSet(completed, oldSn);
                    PromptNextLink();   // 本次 Link 已结束（运行态已复位）：继续询问下一个旧 SN
                },
                LinkMilestones);
            return;
        }
        _pendingLinkIdentityId = "";   // 队列已清空
    }

    /// <summary>自动关联的询问文案：brief 原句不变，尾部括注当前设备（设备名 + 设备号，有零件号则一并显示）。</summary>
    private string BuildLinkPrompt(string oldSn, string newSn)
    {
        var partNumber = _viewSnapshot?.Result.Fields
            .FirstOrDefault(f => string.Equals(f.Key, "board_part_number", StringComparison.Ordinal))?.Value?.Trim() ?? "";
        var evidence = $"当前设备：{CurrentDeviceLabel()}";
        if (partNumber.Length > 0) { evidence += $"；零件号：{partNumber}"; }
        return $"该设备序列号 {oldSn} → {newSn}，是否把旧 SN 的备份关联到这台设备？\n\n（{evidence}）";
    }

    /// <summary>改 SN 后触发的 -Action Link 结束：只提示 + 刷新列表，不触碰本次写入的结果展示。</summary>
    private void ParseLinkAfterSet(string outDir, string oldSerial)
    {
        var (ok, reason, conflict, linked) = ReadLinkResult(Path.Combine(outDir, "result.json"));
        if (!ok)
        {
            var text = string.IsNullOrWhiteSpace(reason) ? "详见运行日志。" : reason;
            if (!string.IsNullOrEmpty(conflict)) { text += $"（冲突身份：{ShortIdentity(conflict)}）"; }
            Growl.Warning($"关联旧序列号 {oldSerial} 失败：{text}");
            AppendLog($"关联旧序列号 {oldSerial} 失败：{text}（本次 FRU 写入已成功，不受影响）");
        }
        else if (linked <= 0)
        {
            Growl.Warning("脚本未找到该旧序列号的登记备份（可能是未迁移的旧备份，请先执行存量迁移）");
            AppendLog($"旧序列号 {oldSerial} 已加入身份链，但没有登记备份（linkedBackups=0），可先执行存量迁移。");
        }
        else
        {
            Growl.Success($"已把旧序列号 {oldSerial} 关联到本设备（{linked} 个备份）");
            AppendLog($"已把旧序列号 {oldSerial} 关联到本设备，共 {linked} 个备份。");
        }
        RefreshBackupList();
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

    /// <summary>刷新备份列表：按当前身份排序（匹配的排最前）+ 空状态引导 + 选中清理（ItemsSource 重置后旧选中失效，防误恢复已删文件）。</summary>
    private void RefreshBackupList()
    {
        var entries = _backupManager.List(CurrentIdentityId());
        BackupGrid.ItemsSource = entries.Count > 0 ? entries : null;
        EmptyBackupHint.Visibility = entries.Count > 0 ? Visibility.Collapsed : Visibility.Visible;
        BackupCountText.Text = entries.Count > 0
            ? $"共 {entries.Count} 个备份（登录快照 / 修改自动生成）"
            : "登录或修改 FRU 会自动生成备份；尚无备份";
        _selectedBackup = null;
        UpdateRestoreSelection();
    }

    /// <summary>当前设备身份（只读；注册表缺失/当前设备未登记 → null）。每次新建 store：GUI 刷新时重新读一次注册表。</summary>
    private string? CurrentIdentityId()
        => new FruIdentityStore(ScriptPaths.BackupRoot)
            .ResolveCurrentIdentityId(TrustedSn(), CurrentDeviceId, CurrentDeviceName(), _session.Host);

    /// <summary>当前设备的可信 SN：加载上下文与查看快照都属于当前连接**与当前设备**时才取用（与恢复校验同一口径），否则空串。</summary>
    private string TrustedSn()
    {
        var host = FruArgsBuilder.NormalizeHost(_session.Host);
        // 必须同时校验设备号：切换设备后前置校验失败（脚本缺失/枚举中）时 _loadedSn 仍是上一台设备的
        if (host.Length > 0 && string.Equals(host, _loadedHost, StringComparison.Ordinal) &&
            _loadedDeviceId == CurrentDeviceId)
        {
            return _loadedSn;
        }

        var snapshot = _viewSnapshot;
        if (snapshot is not null && snapshot.DeviceId == CurrentDeviceId &&
            string.Equals(FruArgsBuilder.NormalizeHost(snapshot.Host), host, StringComparison.Ordinal))
        {
            return snapshot.Sn;
        }
        return "";
    }

    /// <summary>当前设备名：查看结果里的设备名优先（权威），其次顶部下拉枚举值；都未知 → 空串。</summary>
    private string CurrentDeviceName()
    {
        var snapshot = _viewSnapshot;
        if (snapshot is not null && snapshot.DeviceId == CurrentDeviceId &&
            !string.IsNullOrWhiteSpace(snapshot.Result.DeviceName))
        {
            return snapshot.Result.DeviceName.Trim();
        }
        return (DeviceBox.SelectedItem as FruDeviceInfo)?.Name?.Trim() ?? "";
    }

    /// <summary>当前设备（名 + 设备号），用于关联旧备份的证据展示。</summary>
    private string CurrentDeviceLabel()
    {
        var name = CurrentDeviceName();
        return $"{(name.Length > 0 ? name : "设备")}（ID {CurrentDeviceId}）";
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
        var device = string.IsNullOrEmpty(entry.DeviceLabel) ? "" : $"，设备 {entry.DeviceLabel}";
        RestoreSelText.Text = $"{type}：{entry.FileName}（归属 {entry.Host}{device}，备份于 {entry.Time:yyyy-MM-dd HH:mm:ss}）";
        RestoreExecBtn.IsEnabled = !IsRunning;
    }

    /// <summary>恢复按钮（备份/恢复页「恢复」）：对列表选中项执行恢复。</summary>
    private void RestoreExec_Click(object sender, RoutedEventArgs e)
    {
        if (_selectedBackup is not { } entry) { Growl.Warning("请先在列表中选择一个备份。"); return; }
        ExecuteRestore(entry);
    }

    // ---------------- 关联旧备份（H3C-Fru-Identity.ps1 -Action Link） ----------------

    private void LinkOldBackup_Click(object sender, RoutedEventArgs e) => LinkOldBackup();

    /// <summary>
    /// 「关联旧备份」：把未认领的旧 SN 挂到当前设备身份上。
    /// 流程：<see cref="FruIdentityStore.Unclaimed"/> → 选 SN → 展示证据（设备名/ID、零件号、旧 SN、备份数）→ 确认
    /// → 起 <c>H3C-Fru-Identity.ps1 -Action Link -Yes -Json -OutDir &lt;本次新建&gt;</c>（异步，UI 线程回填）。
    /// 只改身份注册表与 sidecar 元数据，不移动/改名/删除任何备份；失败展示脚本 reason，**不自动 -Force**。
    /// </summary>
    private void LinkOldBackup()
    {
        if (IsRunning) { Growl.Warning("已有任务运行中，请先等待结束或停止。"); return; }
        if (!File.Exists(ScriptPaths.IdentityScript))
        {
            Growl.Error($"未找到脚本 {ScriptPaths.IdentityScript}（部署时与 exe 旁挂）。");
            return;
        }

        var store = new FruIdentityStore(ScriptPaths.BackupRoot);
        var unclaimed = store.Unclaimed();
        if (unclaimed.Count == 0)
        {
            Growl.Info("没有未关联的旧备份：备份目录里的镜像都已登记在身份链上。");
            return;
        }

        var identityId = store.ResolveCurrentIdentityId(TrustedSn(), CurrentDeviceId, CurrentDeviceName(), _session.Host);
        if (string.IsNullOrEmpty(identityId))
        {
            Growl.Warning("当前设备还没有身份记录，请先成功读取一次 FRU（查看页已连接）再关联旧备份。");
            return;
        }

        var picked = LinkSerialDialog.Show(unclaimed,
            $"把旧序列号的备份关联到当前设备 {CurrentDeviceLabel()}。\n" +
            "关联只追加身份链并改写备份元数据，不移动/改名/删除任何备份。");
        if (picked is null) { return; }

        var partNumber = _viewSnapshot?.Result.Fields
            .FirstOrDefault(f => string.Equals(f.Key, "board_part_number", StringComparison.Ordinal))?.Value?.Trim() ?? "";
        var evidence =
            $"当前设备：{CurrentDeviceLabel()}\n" +
            $"零件号：{(partNumber.Length > 0 ? partNumber : "-")}\n" +
            $"旧序列号：{picked.Serial}（{picked.Count} 个备份，最近 {picked.LastTime:yyyy-MM-dd HH:mm:ss}）\n\n" +
            "关联只修改身份注册表与备份元数据，不会移动/改名/删除任何备份。确认关联？";
        if (!ConfirmDialog.Show(evidence, "确认关联")) { return; }

        var batch = "K" + DateTime.Now.ToString("yyyyMMdd_HHmmss");
        var outDir = Path.Combine(ScriptPaths.OutRoot, batch);
        var args = FruArgsBuilder.LinkOldSerial(ScriptPaths.BackupRoot, identityId, picked.Serial, outDir).ToCommandLine();
        // 该脚本不在常驻会话动词白名单，只能一次性进程
        RunTask(ScriptPaths.IdentityScript, args, outDir,
            completed => ParseLinkResult(completed, picked.Serial, identityId), LinkMilestones);
    }

    /// <summary>-Action Link 结束：解析 result.json（ok/reason/conflictIdentityId/linkedBackups）；成功刷新列表，失败展示原因。</summary>
    private void ParseLinkResult(string outDir, string oldSerial, string identityId)
    {
        var (ok, reason, conflict, linked) = ReadLinkResult(Path.Combine(outDir, "result.json"));
        if (!ok)
        {
            var text = string.IsNullOrWhiteSpace(reason) ? "关联失败：详见运行日志。" : reason;
            if (!string.IsNullOrEmpty(conflict)) { text += $"（冲突身份：{ShortIdentity(conflict)}）"; }
            Growl.Warning(text);
            AppendLog($"关联旧备份失败（旧序列号 {oldSerial}）：{text}");
            return;
        }

        if (linked <= 0)
        {
            // 旧 SN 已进身份链，但该 SN 名下没有登记的备份（未迁移的旧镜像）：不能报「已关联 0 个」
            Growl.Warning("脚本未找到该旧序列号的登记备份（可能是未迁移的旧备份，请先执行存量迁移）");
            AppendLog($"旧序列号 {oldSerial} 已加入身份链，但没有登记备份（linkedBackups=0），可先执行存量迁移。");
            RefreshBackupList();
            return;
        }

        Growl.Success($"已关联 {linked} 个备份（旧序列号 {oldSerial}）");
        AppendLog($"已把旧序列号 {oldSerial} 关联到身份 {ShortIdentity(identityId)}，共 {linked} 个备份。");
        RefreshBackupList();
    }

    /// <summary>读 -Action Link 的 result.json（去 BOM）；缺失/损坏 → ok=false + 空原因（由调用方给兜底文案）。</summary>
    private static (bool Ok, string Reason, string Conflict, int Linked) ReadLinkResult(string resultPath)
    {
        try
        {
            if (!File.Exists(resultPath)) { return (false, "", "", 0); }
            using var doc = JsonDocument.Parse(File.ReadAllText(resultPath).TrimStart('\uFEFF'));
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object) { return (false, "", "", 0); }

            var ok = root.TryGetProperty("ok", out var okEl) && okEl.ValueKind == JsonValueKind.True;
            var linked = root.TryGetProperty("linkedBackups", out var linkedEl) && linkedEl.TryGetInt32(out var count)
                ? count
                : 0;
            return (ok,
                root.TryGetProperty("reason", out var reasonEl) && reasonEl.ValueKind == JsonValueKind.String ? reasonEl.GetString() ?? "" : "",
                root.TryGetProperty("conflictIdentityId", out var conflictEl) && conflictEl.ValueKind == JsonValueKind.String ? conflictEl.GetString() ?? "" : "",
                linked);
        }
        catch (JsonException) { return (false, "", "", 0); }
        catch (IOException) { return (false, "", "", 0); }
        catch (UnauthorizedAccessException) { return (false, "", "", 0); }
    }

    /// <summary>身份 ID 的短展示（UUID 只显示前 8 位，避免日志/提示被整串 UUID 撑满）。</summary>
    private static string ShortIdentity(string identityId)
        => string.IsNullOrEmpty(identityId) || identityId.Length <= 8 ? identityId : identityId[..8];

    // ---------------- 迁移旧备份（H3C-Fru-Identity.ps1 -Action Migrate） ----------------

    /// <summary>旧版备份目录（存在才纳入迁移范围，不创建）。</summary>
    private const string LegacyBackupRoot = @"C:\fru-backups";

    private void MigrateBackup_Click(object sender, RoutedEventArgs e) => MigrateOldBackups();

    /// <summary>
    /// 「迁移旧备份」：把 backups\（及存在的 <see cref="LegacyBackupRoot"/>）里的存量备份一次性登记进身份链。
    /// 流程：脚本存在性检查 → 目录存在性检查 → dry-run（<c>-Action Migrate -Json -OutDir &lt;本次新建&gt;</c>，
    /// 不写备份目录、注册表、sidecar 与报告，仍会写本次 outDir 下的 result.json）→ 摘要 + 报告路径确认
    /// → <c>-Apply</c> → 成功提示 + 刷新列表。
    /// 迁移只登记身份链并写 sidecar 元数据，绝不移动/改名/删除任何备份文件；不需要 HDM 连接参数。
    /// </summary>
    private void MigrateOldBackups()
    {
        if (IsRunning) { Growl.Warning("已有任务运行中，请先等待结束或停止。"); return; }
        if (!File.Exists(ScriptPaths.IdentityScript))
        {
            Growl.Error($"未找到脚本 {ScriptPaths.IdentityScript}（部署时与 exe 旁挂）。");
            return;
        }
        // 全新安装时 backups\ 尚未创建（首次提交备份才建）：这是「还没有备份可迁移」而非失败，用 Info 而非 Error
        if (!Directory.Exists(ScriptPaths.BackupRoot) && !Directory.Exists(LegacyBackupRoot))
        {
            Growl.Info("没有可迁移的备份目录（尚未产生备份）");
            AppendLog("没有可迁移的备份目录（尚未产生备份），已跳过迁移。");
            return;
        }

        var dirs = MigrationDirs();
        // 每次新建结果目录（毫秒级时间戳：预演结果不会被上一次执行的 result.json 覆盖）
        var outDir = Path.Combine(ScriptPaths.OutRoot, "M" + DateTime.Now.ToString("yyyyMMdd_HHmmss_fff"));
        // 该脚本不在常驻会话动词白名单，只能一次性进程
        RunTask(ScriptPaths.IdentityScript, FruArgsBuilder.MigrateIdentity(dirs, apply: false, outDir).ToCommandLine(), outDir,
            completed => ConfirmMigrate(dirs, completed), MigrateMilestones);
    }

    /// <summary>迁移目录：本程序 backups\ 恒加；旧版 C:\fru-backups 存在才加（去重、保持顺序）。</summary>
    private static IReadOnlyList<string> MigrationDirs()
    {
        var dirs = new List<string> { ScriptPaths.BackupRoot };
        if (Directory.Exists(LegacyBackupRoot) &&
            !dirs.Any(d => string.Equals(d, LegacyBackupRoot, StringComparison.OrdinalIgnoreCase)))
        {
            dirs.Add(LegacyBackupRoot);
        }
        return dirs;
    }

    /// <summary>
    /// dry-run 结束：成功则展示「扫描/可登记/跳过/冲突/未归属 + 报告路径」并确认；确认后起 <c>-Apply</c> 子进程。
    /// 失败（脚本 exit 1 / result.json 缺失或损坏）→ Growl.Error + 日志，不进入 apply。
    /// </summary>
    private void ConfirmMigrate(IReadOnlyList<string> dirs, string outDir)
    {
        var result = FruMigrateResult.Parse(Path.Combine(outDir, "result.json"));
        if (!result.Success)
        {
            var reason = string.IsNullOrWhiteSpace(result.Reason) ? "详见运行日志。" : result.Reason;
            Growl.Error("迁移预演失败：" + reason);
            AppendLog($"迁移预演失败：{reason}");
            return;
        }

        AppendLog($"迁移预演：扫描 {result.Scanned} 个备份，可登记 {result.Registered} 个，跳过 {result.Skipped} 个，" +
                  $"冲突 {result.ConflictCount} 个，未归属 {result.UnassignedCount} 个。");
        if (result.ConflictCount > 0 && result.ConflictSerials.Count == 0)
        {
            AppendLog("（冲突项无序列号，详见报告）");
        }
        var report = string.IsNullOrWhiteSpace(result.ReportPath) ? "（预演不生成报告）" : result.ReportPath;
        var text =
            $"扫描 {result.Scanned} 个备份：可登记 {result.Registered} 个，跳过 {result.Skipped} 个，" +
            $"冲突 {result.ConflictCount} 个，未归属 {result.UnassignedCount} 个。\n\n" +
            $"目录：{string.Join("、", dirs)}\n" +
            $"报告：{report}\n\n" +
            "迁移只登记身份链并写备份元数据，不会移动/改名/删除任何备份。确认执行迁移？";
        if (!ConfirmDialog.Show(text, "确认迁移旧备份"))
        {
            AppendLog("已取消迁移旧备份（只完成预演，未写盘）。");
            return;
        }

        var applyOut = Path.Combine(ScriptPaths.OutRoot, "M" + DateTime.Now.ToString("yyyyMMdd_HHmmss_fff"));
        // 该脚本不在常驻会话动词白名单，只能一次性进程
        RunTask(ScriptPaths.IdentityScript, FruArgsBuilder.MigrateIdentity(dirs, apply: true, applyOut).ToCommandLine(), applyOut,
            ParseMigrateApplied, MigrateMilestones);
    }

    /// <summary>-Apply 结束：成功 → Growl.Success 摘要 + 报告路径 + 冲突/未归属明细入日志 + 刷新备份列表；
    /// 失败 → 展示脚本 reason 并**同样刷新列表**（脚本逐候选写盘，异常/中途停止可能已部分登记），
    /// 冲突与未归属属数据状态（脚本仍返回 success=true）。</summary>
    private void ParseMigrateApplied(string outDir)
    {
        var result = FruMigrateResult.Parse(Path.Combine(outDir, "result.json"));
        if (!result.Success)
        {
            var reason = string.IsNullOrWhiteSpace(result.Reason) ? "详见运行日志。" : result.Reason;
            Growl.Error("迁移失败：" + reason);
            AppendLog($"迁移旧备份失败：{reason}");
            RefreshBackupList();
            return;
        }

        Growl.Success($"迁移完成：登记 {result.Registered} 个，跳过 {result.Skipped} 个，" +
                      $"冲突 {result.ConflictCount} 个，未归属 {result.UnassignedCount} 个");
        var report = string.IsNullOrWhiteSpace(result.ReportPath) ? "（本次无需迁移，未生成报告）" : result.ReportPath;
        AppendLog($"迁移完成：扫描 {result.Scanned} 个备份，登记 {result.Registered} 个，跳过 {result.Skipped} 个，" +
                  $"冲突 {result.ConflictCount} 个，未归属 {result.UnassignedCount} 个；报告：{report}");
        if (result.ConflictSerials.Count > 0)
        {
            AppendLog("存在冲突序列号（需人工处理）：" + string.Join("、", result.ConflictSerials));
        }
        else if (result.ConflictCount > 0)
        {
            // 脚本对无 SN 的冲突用 file:<name> 作索引键（serial 为空串）：计数有值但序列号列表为空
            AppendLog("（冲突项无序列号，详见报告）");
        }
        if (result.UnassignedFiles.Count > 0)
        {
            AppendLog("未归属备份：" + string.Join("、", result.UnassignedFiles));
        }
        RefreshBackupList();
    }

    /// <summary>
    /// 恢复执行核心（两个入口共用）：身份链校验（两侧身份不一致 → 硬性禁止）→ 归属校验（跨主机硬性禁止；
    /// 同主机但无法确认归属的旧备份 → 默认「否」的确认框）→ 两键确认（确认按钮文本：确认恢复）→ 执行。
    /// 字段备份走 <c>Set -JsonFile &lt;backup&gt; -Force -Yes</c>；镜像走 <c>RestoreImage</c>（要求已启用 IPMI）。
    /// 复用连接参数（地址/账号/密码/IPMI 配置），onExit 读 result.json 展示 verify。
    /// </summary>
    private void ExecuteRestore(BackupEntry entry)
    {
        var conn = TryCollectConnection();
        if (conn is null) return;
        var (host, user, pass, ipmi) = conn.Value;
        var deviceId = CurrentDeviceId;

        // 归属校验（写入不可撤销）：身份链优先（identityId 相等），其次 SN，最后回退 host（脚本侧同样硬性拒绝）
        var currentSn = FruArgsBuilder.NormalizeHost(host) == _loadedHost ? _loadedSn : "";
        var store = new FruIdentityStore(ScriptPaths.BackupRoot);
        var currentIdentityId = CurrentIdentityId();
        var backupIdentityId = string.IsNullOrEmpty(entry.IdentityId) ? store.ResolveIdentityId(entry.Path) : entry.IdentityId;

        // 两侧身份都有且不同 → 明确是另一台设备，硬性禁止（不提供强制入口）
        if (!string.IsNullOrEmpty(backupIdentityId) && !string.IsNullOrEmpty(currentIdentityId) &&
            !string.Equals(backupIdentityId, currentIdentityId, StringComparison.Ordinal))
        {
            var backupLabel = string.IsNullOrEmpty(entry.DeviceLabel) ? ShortIdentity(backupIdentityId) : entry.DeviceLabel;
            System.Windows.MessageBox.Show(
                $"该备份属于另一台设备（{backupLabel}），当前设备是 {CurrentDeviceLabel()}。" +
                "跨设备恢复会把 A 机的 FRU 身份字段写入 B 机，已禁止执行；" +
                "若确认是同一块板，请先用「关联旧备份」把旧序列号关联到当前设备。",
                "跨设备恢复已禁止", MessageBoxButton.OK, MessageBoxImage.Warning);
            Growl.Error("备份身份与当前设备不一致，已禁止跨设备恢复。");
            return;
        }

        if (!store.IsSameDevice(entry.Path, currentIdentityId, currentSn))
        {
            if (!_backupManager.IsSameHost(entry.Path, host, currentSn))
            {
                System.Windows.MessageBox.Show(
                    $"备份归属标识 {entry.Host} 与当前连接的设备（{(string.IsNullOrEmpty(currentSn) ? FruArgsBuilder.NormalizeHost(host) : currentSn)}）不一致。" +
                    "跨主机恢复会把 A 机的 FRU 身份字段写入 B 机，已禁止执行。",
                    "跨主机恢复已禁止", MessageBoxButton.OK, MessageBoxImage.Warning);
                Growl.Error("备份归属与当前设备不一致，已禁止跨主机恢复。");
                return;
            }

            // 同主机但无法确认归属（旧备份无身份 / sidecar 缺失）：默认「否」，用户明确选择才继续
            var answer = System.Windows.MessageBox.Show(
                $"旧备份，无法确认归属：{entry.FileName}\n" +
                $"备份归属标识 {entry.Host}，当前设备 {CurrentDeviceLabel()}（{(string.IsNullOrEmpty(currentSn) ? "SN 未知" : currentSn)}）。\n\n" +
                "该备份没有身份记录，可能是其它设备遗留的备份；恢复会覆盖当前 FRU 字段且不可撤销。\n" +
                "若确认属于本设备，可先点「关联旧备份」建立关联；仍要继续恢复吗？",
                "旧备份，无法确认归属", MessageBoxButton.YesNo, MessageBoxImage.Warning, MessageBoxResult.No);
            if (answer != MessageBoxResult.Yes) { return; }
        }

        // 镜像恢复依赖 IPMI 写入通道（脚本侧同样拒绝）；未启用时先提示启用
        if (entry.Type == BackupType.Image && !ipmi.Enabled)
        {
            Growl.Warning("EEPROM 镜像恢复需要 IPMI 写入通道，请回到登录页的「IPMI 配置」勾选启用并填写 ipmitool 路径。");
            return;
        }

        var ts = $"{entry.Time:yyyy-MM-dd HH:mm:ss}";
        var prompt = entry.Type == BackupType.Field
            ? $"恢复字段备份将覆盖当前 FRU 字段值（归属 {entry.Host}，备份于 {ts}），不可撤销。\n备份文件：{entry.FileName}"
            : $"EEPROM 镜像恢复将整块覆盖当前 FRU 内容（归属 {entry.Host}，备份于 {ts}），不可撤销。\n备份文件：{entry.FileName}";
        if (!ConfirmDialog.Show(prompt, "确认恢复")) { return; }

        var batch = "R" + DateTime.Now.ToString("yyyyMMdd_HHmmss");
        var outDir = Path.Combine(ScriptPaths.OutRoot, batch);
        var psArgs = entry.Type == BackupType.Field
            ? FruArgsBuilder.Set(host, user, pass, deviceId, setItems: null, jsonFile: entry.Path,
                force: true, yes: true, outDir, backupFile: null, ipmi,
                backupDir: ipmi.Enabled ? ScriptPaths.BackupRoot : null)
            : FruArgsBuilder.RestoreImage(host, user, pass, deviceId, entry.Path, yes: true, outDir, ipmi);
        // 恢复是写动作：给足 10 分钟（整块 EEPROM 写入 + 回读校验）；
        // ps1 里 RestoreImage 分支先于 Show/Set 判定，动词取 fru.Set 不会改变恢复流程，
        // 但绝不能用只读动词——只读动作会在会话重启后被自动重放，等于重复写硬件
        var request = PsActionRequest.ForSession(PsVerbs.FruSet, psArgs.ToJsonArgs(), 600_000)
            .WithProcessTarget(ScriptPaths.FruScript, psArgs);

        RestoreStatus = "Idle";
        RestoreStatusBadge.Text = "恢复中";
        RestoreResultMeta.Text = "";
        RestoreGrid.ItemsSource = null;
        EmptyRestoreHint.Visibility = Visibility.Visible;
        RunTask(request, outDir, ParseRestoreResult,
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
                    _loadedHost = _session.Host;
                    _loadedDeviceId = CurrentDeviceId;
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

    // ---------------- 修改页字段渲染 ----------------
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
        _timingShown = 0;   // 新批次：分步耗时日志从头开始增量输出
        _progressTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(500) };
        _progressTimer.Tick += (_, _) =>
        {
            if (!Directory.Exists(outDir)) return;
            var v = ProgressScanner.Scan(outDir);
            AppendNewTimings(outDir);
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
        // 连接相关控件已移到登录页：这里只锁本窗口的运行态控件
        StopBtn.IsEnabled = running;
        // 运行中禁止「切换连接」：否则会关窗但脚本仍在跑（可能并发写同一台 FRU）
        SwitchConnBtn.IsEnabled = !running;
        // 修改页：运行中锁编辑区与提交入口，恢复入口按备份可用性联动
        LoadEditBtn.IsEnabled = !running;
        SubmitEditBtn.IsEnabled = !running && _submitEnabled;
        EditGrid.IsEnabled = !running;
        RestoreBtn.IsEnabled = !running && !string.IsNullOrEmpty(_lastBackupFile);
        // 备份/恢复页：运行中锁列表刷新 / 关联旧备份 / 恢复
        RefreshBackupBtn.IsEnabled = !running;
        LinkBackupBtn.IsEnabled = !running;
        MigrateBackupBtn.IsEnabled = !running;
        RestoreExecBtn.IsEnabled = !running && _selectedBackup != null;
        // 顶部设备条：运行中不许刷新设备/切换设备（切换会触发只读 Show，与当前任务并发）
        RefreshDeviceBtn.IsEnabled = !running && !_deviceListRefreshing;
        DeviceBox.IsEnabled = !running && !_deviceListRefreshing;
        if (!running)
        {
            _progressTimer?.Stop();
            _progressTimer = null;
            _execution = null;    // 句柄由收尾逻辑负责 Dispose，这里只复位运行态标记
            _legacyProc = null;
        }
    }

    /// <summary>把 progress.jsonl 里新增的 timer 行追加到日志面板（<c>[耗时] step 117ms</c>）。
    /// 只做展示：不读比例、不改进度条；已输出条数记在字段里，同一次运行不重复打印。</summary>
    private void AppendNewTimings(string outDir)
    {
        var (lines, shown) = TimingLogFormatter.TakeNew(ProgressScanner.ReadTimings(outDir), _timingShown);
        _timingShown = shown;
        foreach (var line in lines) { AppendLog(line); }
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
        if (IsRunning) { Growl.Warning("任务运行中不能切换主题，请先停止。"); return; }
        // 换肤要重建主窗口，与「切换连接」同样的排队风险：设备列表刷新中一并拒绝（提示文案复用同一常量）
        if (IsDeviceListRefreshing) { Growl.Warning(DeviceListRefreshingHint); return; }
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
