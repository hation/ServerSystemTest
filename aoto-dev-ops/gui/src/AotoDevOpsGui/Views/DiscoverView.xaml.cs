using System.Collections.ObjectModel;
using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;
using AotoDevOpsGui.Core.Cli;
using AotoDevOpsGui.Core.Dhcp;
using AotoDevOpsGui.Core.Logging;
using AotoDevOpsGui.Core.Models;
using AotoDevOpsGui.Core.Parsing;
using ServerTools.Gui.Core;
using ServerTools.Gui.Wpf;
using HostEntry = AotoDevOpsGui.Core.Models.HostEntry;
using HandyControl.Controls;

namespace AotoDevOpsGui.Views;

public partial class DiscoverView : UserControl
{
    private const string DefaultPorts = "443,80";

    private const string NoCandidateHint =
        "未发现候选 BMC（结果仅展示嗅探成功的候选）。请检查：扫描范围是否正确、BMC 管理口是否在同网段、443/80 是否被防火墙拦截、BMC 凭据是否匹配。";

    private readonly ObservableCollection<DiscoverRow> _rows = new();
    private readonly DispatcherTimer _timer;
    private readonly Stopwatch _stopwatch = new();
    private AppState? _state;
    private CancellationTokenSource? _cts;
    private bool _running;

    internal bool HasRunningTask => _running;

    internal void CancelRunning() => _cts?.Cancel();

    public DiscoverView()
    {
        InitializeComponent();
        _timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
        _timer.Tick += OnTimerTick;
    }

    internal void Initialize(AppState state)
    {
        _state = state;
        state.BusyChanged += OnBusyChanged;
        CandidatesGrid.ItemsSource = _rows;

        // 品牌筛选：默认「所有品牌」，仅当已存品牌命中时才预选该品牌。
        BrandCombo.ItemsSource = new[] { new BrandOption { Id = "", DisplayName = "所有品牌" } }
            .Concat(state.Brands.All.Select(brand => new BrandOption { Id = brand.Id, DisplayName = brand.DisplayName }))
            .ToList();
        BrandCombo.SelectedValue = state.Brands.Find(state.Settings.LastSelectedBrand) is null
            ? string.Empty
            : state.Settings.LastSelectedBrand;

        if (string.IsNullOrWhiteSpace(RangesBox.Text))
        {
            var subnets = LocalSubnetProvider.GetLocalSubnets();
            if (subnets.Count > 0)
            {
                RangesBox.Text = string.Join(",", subnets);
            }
        }
    }

    /// <summary>品牌变化即改即存（仅写 settings.json，无口令风险）。</summary>
    private void OnBrandSelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_state is null)
        {
            return;
        }

        _state.Settings.LastSelectedBrand = BrandCombo.SelectedValue as string ?? string.Empty;
        _state.SaveSettings();
    }

    /// <summary>解析品牌筛选：空=所有品牌（不传 -Brands）；否则只探测选中的单个品牌。</summary>
    private string[]? ResolveBrands()
    {
        var id = BrandCombo.SelectedValue as string;
        return string.IsNullOrEmpty(id) ? null : new[] { id };
    }

    private async void OnDiscoverClick(object sender, RoutedEventArgs e)
    {
        if (_state is null)
        {
            return;
        }

        if (_running)
        {
            return;
        }

        var user = _state.Settings.BmcUserName.Trim();
        if (user.Length == 0)
        {
            Growl.Warning("请先在“连接”页填写 BMC 用户名。");
            return;
        }

        if (string.IsNullOrWhiteSpace(_state.Settings.PowerShellPath))
        {
            Growl.Warning("请先在“连接”页设置 PowerShell 路径。");
            return;
        }

        if (!TryReadPorts(PortsBox.Text, out var ports, out var portError))
        {
            Growl.Warning(portError);
            return;
        }

        if (!TryReadTimeout(TimeoutBox.Text, out var timeoutSec))
        {
            Growl.Warning("超时无效：请填写 5–600 之间的秒数，或留空使用默认值。");
            return;
        }

        var client = _state.CreateCliClient();
        if (client is null)
        {
            Growl.Warning("CLI 脚本不存在，请先在“连接”页完成环境检查。");
            return;
        }

        if (!_state.Busy.TryBegin())
        {
            Growl.Warning("其他任务正在进行（计划生成 / 执行 / 清理 / BMC 账号），请稍后再试。");
            return;
        }

        try
        {
            _running = true;
            _cts = new CancellationTokenSource();
            _rows.Clear();
            SetBusy(true);
            StatusText.Text = "扫描中…";

            var options = new ProcessRunnerOptions { Timeout = TimeSpan.FromMinutes(10) };
            var result = await client.DiscoverAsync(
                user,
                brands: ResolveBrands(),
                _state.Secret,
                options,
                _cts.Token,
                subnets: RangesBox.Text.Trim(),
                ports: ports,
                timeoutSec: timeoutSec);

            if (result.Canceled)
            {
                StatusText.Text = "已取消发现。";
                AppLogger.Warn(StatusText.Text);
                return;
            }

            if (result.ExitCode == 0 || result.ExitCode == 1)
            {
                ShowScanResult(result.StdOut);
                return;
            }

            var stderr = LogRedactor.Redact(result.StdErr).Trim();
            var detail = $"发现失败（退出码 {result.ExitCode}）：{(stderr.Length == 0 ? "(无 stderr)" : stderr)}";
            ShowFailure(detail);
            AppLogger.Warn(detail);
        }
        catch (CliCommandException ex)
        {
            var detail = LogRedactor.Redact($"发现失败（退出码 {ex.ExitCode}）：{ex.StdErr}");
            ShowFailure(detail);
            AppLogger.Error(detail, ex);
        }
        catch (CliResultParseException ex)
        {
            var detail = LogRedactor.Redact("无法解析 discover 的 JSON 输出：" + ex.Message);
            ShowFailure(detail);
            AppLogger.Error("发现结果解析失败", ex);
        }
        catch (OperationCanceledException)
        {
            StatusText.Text = "已取消发现。";
            AppLogger.Warn(StatusText.Text);
        }
        catch (Exception ex)
        {
            var detail = LogRedactor.Redact("发现失败：" + ex.Message);
            ShowFailure(detail);
            AppLogger.Error("发现失败", ex);
        }
        finally
        {
            SetBusy(false);
            _running = false;
            _cts?.Dispose();
            _cts = null;
            _state.Busy.End();
        }
    }

    private void ShowScanResult(string? stdout)
    {
        var parsed = DiscoverParser.Parse(stdout ?? string.Empty);
        if (parsed is null)
        {
            // 共享解析器容错返回 null（取代旧 aoto 严格解析器抛 CliResultParseException）。
            var parseDetail = LogRedactor.Redact("无法解析 discover 的 JSON 输出。");
            ShowFailure(parseDetail);
            AppLogger.Error("发现结果解析失败：输出不是合法 JSON。");
            return;
        }

        var rows = DiscoverRowBuilder.Build(parsed);

        _rows.Clear();
        foreach (var row in rows)
        {
            _rows.Add(row);
        }

        var candidateCount = parsed.Summary?.Candidates ?? rows.Count(row => row.IsCandidate);
        var message = parsed.Summary is null
            ? candidateCount == 0
                ? string.Empty
                : $"发现 {candidateCount} 台候选主机，勾选后点击“加入 hosts.csv”。"
            : $"扫描 {parsed.Summary.Targets} 个目标（{parsed.Summary.Hosts} 个主机），" +
              $"开放 {parsed.Summary.Open}，候选 {parsed.Summary.Candidates}，" +
              $"用时 {parsed.Summary.ElapsedSec:F1} 秒。";

        if (candidateCount == 0)
        {
            message = message.Length == 0 ? NoCandidateHint : message + Environment.NewLine + NoCandidateHint;
            Growl.Warning("未发现候选 BMC，详情见下方提示与排查建议。");
            AppLogger.Warn(message);
        }
        else
        {
            var targetCount = parsed.Summary?.Targets ?? (parsed.Scanned.Count > 0 ? parsed.Scanned.Count : rows.Count);
            AppLogger.Info($"发现完成：扫描 {targetCount} 个目标，候选 {candidateCount} 台。");
        }

        StatusText.Text = message;
    }

    private void OnAddToHostsClick(object sender, RoutedEventArgs e)
    {
        if (_state is null)
        {
            return;
        }

        var selected = _rows
            .Where(row => row.IsSelected && row.CanSelect && !string.IsNullOrWhiteSpace(row.Ip))
            .ToList();

        if (selected.Count == 0)
        {
            Growl.Warning("请先勾选要加入的候选主机。");
            return;
        }

        try
        {
            var hostsPath = _state.ResolveHostsCsvPath();
            var existing = File.Exists(hostsPath)
                ? _state.HostsCsv.Load(hostsPath).ToList()
                : new List<HostEntry>();
            var knownIps = new HashSet<string>(
                existing.Select(host => host.Ip.Trim()).Where(ip => ip.Length > 0),
                StringComparer.OrdinalIgnoreCase);

            var added = 0;
            var skipped = 0;
            foreach (var row in selected)
            {
                var ip = row.Ip.Trim();
                if (!knownIps.Add(ip))
                {
                    skipped++;
                    continue;
                }

                existing.Add(new HostEntry
                {
                    Ip = ip,
                    Brand = row.Brand,
                    Hostname = string.Empty,
                    DiskIndexRaw = "0",
                    Note = "来自发现",
                });
                added++;
            }

            if (added > 0)
            {
                _state.HostsCsv.Save(hostsPath, existing);
                _state.MarkPlanStale();
            }

            var message = $"已加入 {added} 台主机，跳过 {skipped} 台已存在的 IP。文件：{hostsPath}";
            StatusText.Text = message;
            AppLogger.Info(message);

            if (added == 0)
            {
                Growl.Warning(message);
            }
            else
            {
                Growl.Success(message);
            }
        }
        catch (Exception ex)
        {
            AppLogger.Error("写入 hosts.csv 失败", ex);
            StatusText.Text = LogRedactor.Redact("写入 hosts.csv 失败：" + ex.Message);
            Growl.Error("写入 hosts.csv 失败，详情见日志。");
        }
    }

    private void OnDhcpDiscoverClick(object sender, RoutedEventArgs e)
    {
        if (_state is null || _running)
        {
            return;
        }

        var cli = _state.Settings.CliPath;
        if (string.IsNullOrWhiteSpace(cli) || !File.Exists(cli))
        {
            Growl.Warning("请先在“连接”页完成环境检查（CLI 脚本不存在）。");
            return;
        }

        var user = (_state.Settings.BmcUserName ?? string.Empty).Trim();
        if (user.Length == 0)
        {
            Growl.Warning("请先在“连接”页填写 BMC 用户名。");
            return;
        }

        var root = Path.GetDirectoryName(cli)!;
        var resPath = DhcpReservationStore.DefaultPath();
        var options = new DhcpDiscoverDialogOptions
        {
            Service = new AotoDhcpDiscoverService(root),
            User = user,
            Password = string.IsNullOrEmpty(_state.Secret) ? null : _state.Secret,
            ShowPasswordBox = true,
            EnableBatchButtons = false,
            EnableAddToHostsCsv = false,
            Reservations = DhcpReservationStore.Load(resPath),
            ReservationsPath = resPath,
        };

        var dlg = DhcpDiscoverDialog.Show(System.Windows.Window.GetWindow(this), options);
        if (dlg.NetworkNotRestored)
        {
            Growl.Warning("网络配置未完全恢复，请检查本机网络后再重试。");
        }

        AddDhcpDiscoverRows(dlg.Outcome);
    }

    private void AddDhcpDiscoverRows(DhcpDiscoverOutcome? outcome)
    {
        if (outcome is null)
        {
            return;
        }

        _rows.Clear();

        // 候选行：复用既有 DiscoverRowBuilder（H3C 与 XorcoreBMC 默认勾选）。
        foreach (var row in DiscoverRowBuilder.Build(outcome.Result))
        {
            _rows.Add(row);
        }

        // 租约行：与候选一并展示、可多选；与已有 IP 去重。
        foreach (var lease in outcome.Leases)
        {
            if (_rows.Any(r => string.Equals(r.Ip, lease.Ip, StringComparison.OrdinalIgnoreCase)))
            {
                continue;
            }

            _rows.Add(new DiscoverRow
            {
                Target = lease.Ip,
                Ip = lease.Ip,
                Brand = string.Empty,
                Source = "dhcp",
                StatusText = "租约",
                CanSelect = true,
                IsSelected = false,
            });
        }

        StatusText.Text = $"DHCP 发现：{_rows.Count} 台（候选 {outcome.Result.Candidates.Count}，租约 {outcome.Leases.Count}）。";
    }

    private void OnFillLocalClick(object sender, RoutedEventArgs e)
    {
        var result = LocalIpDialog.Show(
            System.Windows.Window.GetWindow(this),
            hdmHost: string.Empty,
            appDataDir: AppLogger.DirectoryPath,
            ethernetOnly: true);

        if (string.IsNullOrWhiteSpace(result.Ipv4) || !System.Net.IPAddress.TryParse(result.Ipv4, out var ip))
        {
            return;
        }

        RangesBox.Text = LocalSubnetProvider.ToSlash24(ip);
    }

    private void OnSelectAllClick(object sender, RoutedEventArgs e)
    {
        foreach (var row in _rows.Where(row => row.CanSelect))
        {
            row.IsSelected = true;
        }
    }

    private void OnSelectNoneClick(object sender, RoutedEventArgs e)
    {
        foreach (var row in _rows.Where(row => row.CanSelect))
        {
            row.IsSelected = false;
        }
    }

    private void OnCancelClick(object sender, RoutedEventArgs e)
    {
        _cts?.Cancel();
        StatusText.Text = "正在取消…";
    }

    private void OnTimerTick(object? sender, EventArgs e)
    {
        if (!_running)
        {
            return;
        }

        TimerText.Text = $"已用时 {(int)_stopwatch.Elapsed.TotalSeconds} 秒";
    }

    private static bool TryReadPorts(string text, out string ports, out string error)
    {
        error = string.Empty;
        var tokens = (text ?? string.Empty)
            .Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);

        if (tokens.Length == 0)
        {
            ports = DefaultPorts;
            return true;
        }

        foreach (var token in tokens)
        {
            if (!int.TryParse(token, out var value) || value < 1 || value > 65535)
            {
                ports = DefaultPorts;
                error = $"端口“{token}”无效：请填写 1–65535 之间的整数（逗号分隔）。";
                return false;
            }
        }

        ports = string.Join(",", tokens);
        return true;
    }

    private static bool TryReadTimeout(string text, out int? timeoutSec)
    {
        timeoutSec = null;
        if (string.IsNullOrWhiteSpace(text))
        {
            return true;
        }

        if (!int.TryParse(text.Trim(), out var value) || value < 5 || value > 600)
        {
            return false;
        }

        timeoutSec = value;
        return true;
    }

    private void SetBusy(bool busy)
    {
        var enabled = !busy && _state?.IsBusy != true;
        BrandCombo.IsEnabled = enabled;
        DiscoverButton.IsEnabled = enabled;
        FillLocalButton.IsEnabled = enabled;
        AddButton.IsEnabled = enabled;
        RangesBox.IsEnabled = enabled;
        PortsBox.IsEnabled = enabled;
        TimeoutBox.IsEnabled = enabled;
        SelectAllButton.IsEnabled = enabled;
        SelectNoneButton.IsEnabled = enabled;
        CancelButton.IsEnabled = busy;

        if (busy)
        {
            if (!_stopwatch.IsRunning)
            {
                _stopwatch.Restart();
                _timer.Start();
            }
        }
        else
        {
            _timer.Stop();
            _stopwatch.Reset();
            TimerText.Text = string.Empty;
        }
    }

    private void OnBusyChanged(object? sender, EventArgs e) => SetBusy(_running);

    private void ShowFailure(string message)
    {
        StatusText.Text = message;
        Growl.Error("发现失败，详情见下方提示与日志。");
    }

    /// <summary>品牌下拉条目；Id="" 代表「所有品牌」（discover 不传 -Brands）。</summary>
    private sealed class BrandOption
    {
        public string Id { get; set; } = string.Empty;

        public string DisplayName { get; set; } = string.Empty;
    }
}
