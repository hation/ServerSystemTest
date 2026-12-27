using System.Collections.ObjectModel;
using System.IO;
using System.Text;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;
using AotoDevOpsGui.Core.Cli;
using AotoDevOpsGui.Core.Logging;
using AotoDevOpsGui.Core.Models;
using AotoDevOpsGui.Core.Parsing;
using AotoDevOpsGui.Core.Runtime;
using AotoDevOpsGui.Core.Security;
using AotoDevOpsGui.Core.ViewModels;
using ServerTools.Gui.Core;
using JsonResultParser = AotoDevOpsGui.Core.Parsing.JsonResultParser;

namespace AotoDevOpsGui.Views;

public partial class ExecuteView : UserControl
{
    private const int DefaultConcurrency = 4;
    private const int DefaultTimeoutSeconds = 3600;
    private const int MaxLogChars = 200_000;

    private readonly ObservableCollection<HostRunView> _rows = new();
    private readonly Dictionary<string, JournalEntry> _journalLatest = new(StringComparer.OrdinalIgnoreCase);
    private readonly CredentialsFileService _credentials = new();
    private readonly StringBuilder _log = new();

    private AppState? _state;
    private PlanFile? _plan;
    private StatusResult? _status;
    private JournalTailer? _tailer;
    private DispatcherTimer? _timer;
    private SleepGuard? _sleepGuard;
    private CancellationTokenSource? _cts;
    private CancellationTokenSource? _statusCts;
    private string _loadedPlanPath = string.Empty;
    private bool _running;

    public ExecuteView()
    {
        InitializeComponent();
        ResultsGrid.ItemsSource = _rows;
    }

    internal bool HasRunningTask => _running || _statusCts is not null;

    internal void Initialize(AppState state)
    {
        _state = state;
        state.BusyChanged += OnBusyChanged;
        Refresh();
    }

    private void OnBusyChanged(object? sender, EventArgs e) => UpdateButtons();

    internal void CancelRunning()
    {
        _cts?.Cancel();
        _statusCts?.Cancel();
    }

    internal void Refresh()
    {
        StaleBanner.Visibility = _state?.IsPlanStale == true ? Visibility.Visible : Visibility.Collapsed;

        var planPath = _state?.PlanPath ?? string.Empty;
        PlanPathText.Text = string.IsNullOrWhiteSpace(planPath)
            ? "尚未生成计划。"
            : $"当前计划：{planPath}";

        if (!_running && !string.Equals(planPath, _loadedPlanPath, StringComparison.OrdinalIgnoreCase))
        {
            _loadedPlanPath = planPath;
            _status = null;
            _journalLatest.Clear();
            _plan = TryLoadPlan(planPath, out var error);
            if (error is not null)
            {
                StatusText.Text = error;
            }

            RebuildRows();
        }

        UpdateButtons();
    }

    private static PlanFile? TryLoadPlan(string path, out string? error)
    {
        error = null;
        if (string.IsNullOrWhiteSpace(path) || !File.Exists(path))
        {
            return null;
        }

        try
        {
            return new PlanReader().Read(path);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or InvalidDataException or JsonException)
        {
            error = $"计划读取失败：{LogRedactor.Redact(ex.Message)}";
            AppLogger.Warn(error);
            return null;
        }
    }

    private void RebuildRows()
    {
        var selectedIp = (ResultsGrid.SelectedItem as HostRunView)?.Ip;
        _rows.Clear();

        var hosts = _plan?.Hosts.Where(h => h.Allowed).ToList() ?? new List<PlanHost>();
        if (hosts.Count == 0 && _status is not null)
        {
            foreach (var host in _status.Hosts)
            {
                _rows.Add(HostRunView.From(null, host, LatestJournal(host.Ip)));
            }
        }
        else
        {
            foreach (var host in hosts)
            {
                _rows.Add(HostRunView.From(host, FindStatus(host.Ip), LatestJournal(host.Ip)));
            }
        }

        if (selectedIp is not null)
        {
            ResultsGrid.SelectedItem = _rows.FirstOrDefault(r => string.Equals(r.Ip, selectedIp, StringComparison.OrdinalIgnoreCase));
        }

        var unverified = _rows.Count(r => r.IsUnverified);
        UnverifiedText.Text = unverified > 0
            ? $"{unverified} 台完成但未验证（DONE_UNVERIFIED），请人工复核。"
            : string.Empty;

        UpdateButtons();
    }

    private StatusHostResult? FindStatus(string ip) =>
        _status?.Hosts.FirstOrDefault(h => string.Equals(h.Ip, ip, StringComparison.OrdinalIgnoreCase));

    private JournalEntry? LatestJournal(string ip) =>
        _journalLatest.TryGetValue(ip, out var entry) ? entry : null;

    private void UpdateButtons()
    {
        // 全局互斥：计划生成 / 安装 / 清理 / BMC 账号任一运行中，破坏性按钮一律禁用。
        var busy = _running || _state?.IsBusy == true;
        InstallButton.IsEnabled = !busy;
        RetryButton.IsEnabled = !busy && _rows.Any(r => r.IsFailed);
        CleanupButton.IsEnabled = !busy;
        StopButton.IsEnabled = _running;
        ConcurrencyBox.IsEnabled = !busy;
        TimeoutBox.IsEnabled = !busy;
        StopOnErrorBox.IsEnabled = !busy;
    }

    private async void OnInstallClick(object sender, RoutedEventArgs e)
    {
        if (_running)
        {
            return;
        }

        var client = Prepare(out var planPath);
        if (client is null || _plan is null)
        {
            return;
        }

        if (!ReadOptions(out var concurrency, out var timeoutSec))
        {
            return;
        }

        var errors = _credentials.ValidateForInstall(_plan);
        if (errors.Count > 0)
        {
            ShowErrors("安装前凭据校验未通过", errors);
            return;
        }

        if (!ConfirmDanger("确认开始安装", "即将对计划中的主机执行安装/重装，目标磁盘数据会被清空。", includeLockedHosts: true))
        {
            return;
        }

        await RunAsync(
            client,
            "安装",
            (options, ct) => client.InstallAsync(
                planPath,
                concurrency,
                timeoutSec,
                yes: true,
                onlyFailed: false,
                stopOnError: StopOnErrorBox.IsChecked == true,
                options,
                ct,
                nfsHostExe: NfsHostExe),
            ApplyInstallResult,
            guardSleep: true);
    }

    private static string? NfsHostExe =>
        string.IsNullOrWhiteSpace(Environment.ProcessPath) ? null : Environment.ProcessPath;

    private async void OnRetryClick(object sender, RoutedEventArgs e)
    {
        if (_running)
        {
            return;
        }

        var client = Prepare(out var planPath);
        if (client is null || _plan is null)
        {
            return;
        }

        if (!ReadOptions(out var concurrency, out var timeoutSec))
        {
            return;
        }

        var errors = _credentials.ValidateForInstall(_plan);
        if (errors.Count > 0)
        {
            ShowErrors("重试前凭据校验未通过", errors);
            return;
        }

        if (!ConfirmDanger("确认重试失败主机", "即将只对失败主机重新执行安装，目标磁盘数据会被清空。", includeLockedHosts: true))
        {
            return;
        }

        await RunAsync(
            client,
            "重试",
            (options, ct) => client.RetryAsync(
                planPath,
                concurrency,
                timeoutSec,
                yes: true,
                stopOnError: StopOnErrorBox.IsChecked == true,
                options,
                ct,
                nfsHostExe: NfsHostExe),
            ApplyInstallResult,
            guardSleep: true);
    }

    private async void OnStatusClick(object sender, RoutedEventArgs e) => await RefreshStatusAsync();

    private async void OnCleanupClick(object sender, RoutedEventArgs e)
    {
        if (_running)
        {
            return;
        }

        var client = Prepare(out var planPath);
        if (client is null)
        {
            return;
        }

        var cleanupText = "cleanup 会停止相关进程并清理本次运行的临时资源，是否继续？";
        if (_state?.IsPlanStale == true)
        {
            cleanupText = "注意：主机清单或安装配置在计划生成后被修改，当前计划可能已过期。"
                + Environment.NewLine + Environment.NewLine + cleanupText;
        }

        var confirmed = HandyControl.Controls.MessageBox.Show(
            cleanupText,
            "确认清理收尾",
            MessageBoxButton.YesNo,
            MessageBoxImage.Warning) == MessageBoxResult.Yes;
        if (!confirmed)
        {
            return;
        }

        await RunAsync(
            client,
            "清理收尾",
            (options, ct) => client.CleanupAsync(planPath, yes: true, options, ct),
            ApplyCleanupResult,
            guardSleep: false);
    }

    private void OnStopClick(object sender, RoutedEventArgs e)
    {
        if (_cts is null || _cts.IsCancellationRequested)
        {
            return;
        }

        AppLogger.Warn("用户请求停止执行；将终止进程树。");
        StatusText.Text = "正在停止…（进程树会被终止）";
        AppendLog("已请求停止，进程树将被终止。停止后请运行“清理收尾”(cleanup)。");
        _cts.Cancel();
    }

    private BatchCliClient? Prepare(out string planPath)
    {
        planPath = string.Empty;
        if (_state is null)
        {
            return null;
        }

        var client = _state.CreateCliClient();
        if (client is null)
        {
            StatusText.Text = "请先在“连接”页配置可用的 CLI 与 PowerShell 路径。";
            return null;
        }

        planPath = _state.PlanPath;
        if (string.IsNullOrWhiteSpace(planPath) || !File.Exists(planPath))
        {
            StatusText.Text = "请先在“主机与计划”页生成计划。";
            return null;
        }

        if (_plan is null || !string.Equals(planPath, _loadedPlanPath, StringComparison.OrdinalIgnoreCase))
        {
            _plan = TryLoadPlan(planPath, out var error);
            _loadedPlanPath = planPath;
            if (_plan is null)
            {
                StatusText.Text = error ?? "计划读取失败，详情见日志。";
                return null;
            }
        }

        if (!_plan.Hosts.Any(h => h.Allowed))
        {
            StatusText.Text = "计划中没有 allowed 主机，无法执行。";
            return null;
        }

        return client;
    }

    private bool ReadOptions(out int concurrency, out int timeoutSec)
    {
        concurrency = DefaultConcurrency;
        timeoutSec = DefaultTimeoutSeconds;

        if (!int.TryParse(ConcurrencyBox.Text.Trim(), out concurrency) || concurrency <= 0)
        {
            StatusText.Text = "并发数必须是大于 0 的整数。";
            return false;
        }

        if (!int.TryParse(TimeoutBox.Text.Trim(), out timeoutSec) || timeoutSec < 60)
        {
            StatusText.Text = "安装超时不能小于 60 秒。";
            return false;
        }

        return true;
    }

    private bool ConfirmDanger(string title, string message, bool includeLockedHosts)
    {
        var text = message;
        if (_state?.IsPlanStale == true)
        {
            text = "注意：主机清单或安装配置在计划生成后被修改，当前计划可能已过期。"
                + Environment.NewLine + Environment.NewLine + text;
        }

        if (includeLockedHosts && _plan is not null)
        {
            var locked = _plan.Hosts
                .Where(h => h.Allowed && !h.AllowReinstall)
                .Select(h => h.Ip)
                .ToList();
            if (locked.Count > 0)
            {
                text += Environment.NewLine + Environment.NewLine
                    + "以下主机 allowReinstall=false，仍会被重新安装：" + Environment.NewLine
                    + string.Join(", ", locked);
            }
        }

        text += Environment.NewLine + Environment.NewLine + "确认继续？";
        return HandyControl.Controls.MessageBox.Show(
            text,
            title,
            MessageBoxButton.YesNo,
            MessageBoxImage.Warning) == MessageBoxResult.Yes;
    }

    private async Task RunAsync(
        BatchCliClient client,
        string label,
        Func<ProcessRunnerOptions, CancellationToken, Task<ProcessResult>> invoke,
        Action<ProcessResult> onSuccess,
        bool guardSleep)
    {
        if (_running || _state is null)
        {
            return;
        }

        if (!_state.Busy.TryBegin())
        {
            StatusText.Text = "其他任务正在进行（计划生成 / 执行 / 清理 / BMC 账号），请稍后再试。";
            AppLogger.Warn("执行任务被全局互斥阻止：已有任务在运行。");
            return;
        }

        var canceled = false;
        try
        {
            _running = true;
            _status = null;
            _journalLatest.Clear();
            _log.Clear();
            LiveLogBox.Clear();
            RebuildRows();
            _cts = new CancellationTokenSource();
            if (guardSleep)
            {
                _sleepGuard = new SleepGuard();
            }

            UpdateButtons();
            StatusText.Text = $"{label}进行中…（可点击“停止”；实时输出见下方）";
            AppLogger.Info($"{label}开始：{_state?.PlanPath}");

            var options = new ProcessRunnerOptions
            {
                OnStdOut = line => AppendLog(line),
                OnStdErr = line => AppendLog("[stderr] " + line),
            };

            StartJournal();
            var result = await invoke(options, _cts.Token);
            if (result.Canceled)
            {
                canceled = true;
                StatusText.Text = "已停止。请运行“清理收尾”(cleanup) 后再重新执行。";
                AppendLog("执行已停止；请运行 cleanup。");
                AppLogger.Warn($"{label}已取消。");
            }
            else if (result.TimedOut)
            {
                StatusText.Text = $"{label}超时（{TimeoutBox.Text} 秒），进程树已终止；请检查日志并考虑 cleanup。";
                AppendLog(StatusText.Text);
                AppLogger.Warn(StatusText.Text);
            }
            else if (result.ExitCode != 0)
            {
                var detail = LogRedactor.Redact(result.StdErr).Trim();
                StatusText.Text = $"{label}失败（退出码 {result.ExitCode}）。";
                AppendLog($"{StatusText.Text} {detail}");
                AppLogger.Warn($"{label}失败（退出码 {result.ExitCode}）：{detail}");
            }
            else
            {
                onSuccess(result);
            }
        }
        catch (CliCommandException ex)
        {
            StatusText.Text = $"{label}失败：{ex.Message}";
            AppendLog(LogRedactor.Redact(ex.Message));
            AppLogger.Warn($"{label}失败：{ex.Message}");
        }
        catch (CliResultParseException ex)
        {
            StatusText.Text = $"{label}输出解析失败，详情见日志。";
            AppendLog(LogRedactor.Redact(ex.Message));
            AppLogger.Warn($"{label}输出解析失败：{LogRedactor.Redact(ex.Message)}");
        }
        catch (CliValidationException ex)
        {
            StatusText.Text = LogRedactor.Redact(ex.Message);
            AppendLog(StatusText.Text);
        }
        catch (OperationCanceledException)
        {
            canceled = true;
            StatusText.Text = "已停止。请运行“清理收尾”(cleanup) 后再重新执行。";
        }
        catch (Exception ex)
        {
            StatusText.Text = $"{label}异常，详情见日志。";
            AppendLog(LogRedactor.Redact(ex.Message));
            AppLogger.Error($"{label}异常：{ex}");
        }
        finally
        {
            StopJournal();
            _sleepGuard?.Dispose();
            _sleepGuard = null;
            _cts?.Dispose();
            _cts = null;
            _running = false;
            _state?.Busy.End();
            UpdateButtons();
        }

        if (!canceled)
        {
            await RefreshStatusAsync();
        }
    }

    private void ApplyInstallResult(ProcessResult result)
    {
        var parsed = JsonResultParser.Parse<InstallBatchResult>(result.StdOut);
        StatusText.Text =
            $"完成：总计 {parsed.Total}，完成 {parsed.Done}，失败 {parsed.Failed}，跳过 {parsed.Skipped}，续跑 {parsed.Resumed}。";
        AppendLog(StatusText.Text);
        if (!string.IsNullOrWhiteSpace(parsed.SummaryCsv))
        {
            AppendLog($"CSV 汇总：{parsed.SummaryCsv}");
        }

        if (!string.IsNullOrWhiteSpace(parsed.SummaryMd))
        {
            AppendLog($"Markdown 汇总：{parsed.SummaryMd}");
        }
    }

    private void ApplyCleanupResult(ProcessResult result)
    {
        var parsed = JsonResultParser.Parse<CleanupResult>(result.StdOut);
        StatusText.Text = $"清理完成：已清理 {parsed.Cleaned}，失败 {parsed.Failed}。";
        AppendLog(StatusText.Text);
    }

    private async Task RefreshStatusAsync()
    {
        var client = _state?.CreateCliClient();
        var planPath = _state?.PlanPath;
        if (client is null || string.IsNullOrWhiteSpace(planPath) || !File.Exists(planPath))
        {
            return;
        }

        if (_statusCts is not null)
        {
            // 已有一次 status 刷新在进行中，跳过重复请求，避免覆盖取消令牌
            return;
        }

        var cts = new CancellationTokenSource();
        _statusCts = cts;

        try
        {
            var options = new ProcessRunnerOptions
            {
                OnStdOut = line => AppendLog(line),
                OnStdErr = line => AppendLog("[stderr] " + line),
            };
            var result = await client.StatusAsync(planPath, options, cts.Token);
            if (result.ExitCode != 0)
            {
                AppendLog($"status 失败（退出码 {result.ExitCode}）：{LogRedactor.Redact(result.StdErr).Trim()}");
                return;
            }

            _status = JsonResultParser.Parse<StatusResult>(result.StdOut);
            RebuildRows();
            if (!_running)
            {
                StatusText.Text =
                    $"状态：总计 {_status.Total}，完成 {_status.Done}，失败 {_status.Failed}，跳过 {_status.Skipped}，journal {_status.JournalCount} 条。";
            }
        }
        catch (OperationCanceledException)
        {
            // 用户取消（如关窗）时静默，不提示 status 刷新失败
        }
        catch (Exception ex)
        {
            AppendLog($"status 刷新失败：{LogRedactor.Redact(ex.Message)}");
            AppLogger.Warn($"status 刷新失败：{LogRedactor.Redact(ex.Message)}");
        }
        finally
        {
            if (ReferenceEquals(_statusCts, cts))
            {
                _statusCts = null;
            }

            cts.Dispose();
        }
    }

    private void StartJournal()
    {
        var planPath = _state?.PlanPath;
        if (string.IsNullOrWhiteSpace(planPath))
        {
            return;
        }

        var directory = Path.GetDirectoryName(planPath);
        if (string.IsNullOrWhiteSpace(directory))
        {
            return;
        }

        var journalPath = Path.Combine(directory, "journal.jsonl");
        _tailer = new JournalTailer(journalPath);
        _timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(500) };
        _timer.Tick += OnJournalTick;
        _timer.Start();
    }

    private void StopJournal()
    {
        if (_timer is not null)
        {
            _timer.Stop();
            _timer.Tick -= OnJournalTick;
            _timer = null;
        }

        _tailer = null;
    }

    private void OnJournalTick(object? sender, EventArgs e)
    {
        if (_tailer is null)
        {
            return;
        }

        var entries = _tailer.ReadNew();
        if (entries.Count == 0)
        {
            return;
        }

        foreach (var entry in entries)
        {
            if (string.IsNullOrWhiteSpace(entry.Ip))
            {
                continue;
            }

            _journalLatest[entry.Ip] = entry;
            var reason = string.IsNullOrWhiteSpace(entry.Reason)
                ? string.Empty
                : " " + LogRedactor.Redact(entry.Reason);
            AppendLog($"[journal] {entry.Ts} {entry.Ip} {entry.State}{reason}");
        }

        RebuildRows();
    }

    private void AppendLog(string? line)
    {
        if (string.IsNullOrWhiteSpace(line))
        {
            return;
        }

        var text = LogRedactor.Redact(line);
        AppLogger.Info(text);
        AppendLogCore(text);
    }

    private void AppendLogCore(string text)
    {
        if (!Dispatcher.CheckAccess())
        {
            Dispatcher.InvokeAsync(() => AppendLogCore(text));
            return;
        }

        _log.Append('[').Append(DateTime.Now.ToString("HH:mm:ss")).Append("] ").AppendLine(text);
        if (_log.Length > MaxLogChars)
        {
            _log.Remove(0, _log.Length - MaxLogChars);
        }

        LiveLogBox.Text = _log.ToString();
        LiveLogBox.ScrollToEnd();
    }

    private void ShowErrors(string title, IReadOnlyList<string> errors)
    {
        var redacted = errors.Select(LogRedactor.Redact).ToList();
        var detail = string.Join(Environment.NewLine, redacted.Take(10));
        StatusText.Text = $"{title}：{detail}";
        AppLogger.Warn($"{title}：{string.Join("；", redacted)}");
        HandyControl.Controls.MessageBox.Show(detail, title, MessageBoxButton.OK, MessageBoxImage.Error);
    }
}
