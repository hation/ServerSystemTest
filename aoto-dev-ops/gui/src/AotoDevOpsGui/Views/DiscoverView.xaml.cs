using System.Collections.ObjectModel;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using AotoDevOpsGui.Core.Cli;
using AotoDevOpsGui.Core.Logging;
using AotoDevOpsGui.Core.Models;
using AotoDevOpsGui.Core.Parsing;
using AotoDevOpsGui.Core.Runtime;
using HandyControl.Controls;

namespace AotoDevOpsGui.Views;

public partial class DiscoverView : UserControl
{
    private readonly ObservableCollection<DiscoverCandidateRow> _rows = new();
    private AppState? _state;
    private CancellationTokenSource? _cts;
    private bool _running;

    internal bool HasRunningTask => _running;

    internal void CancelRunning() => _cts?.Cancel();

    public DiscoverView()
    {
        InitializeComponent();
    }

    internal void Initialize(AppState state)
    {
        _state = state;
        state.BusyChanged += OnBusyChanged;
        CandidatesGrid.ItemsSource = _rows;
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
            var brands = BuildBrandFilter();
            _running = true;
            _cts = new CancellationTokenSource();
            _rows.Clear();
            SetBusy(true);
            StatusText.Text = "正在执行 discover…";

            var options = new ProcessRunnerOptions { Timeout = TimeSpan.FromMinutes(10) };
            var result = await client.DiscoverAsync(user, brands, _state.Secret, options, _cts.Token);

            if (result.Canceled)
            {
                StatusText.Text = "已取消发现。";
                AppLogger.Warn(StatusText.Text);
                return;
            }

            if (result.ExitCode == 0)
            {
                var parsed = JsonResultParser.Parse<DiscoverResult>(result.StdOut);
                foreach (var candidate in parsed.Candidates)
                {
                    _rows.Add(DiscoverCandidateRow.From(candidate));
                }

                StatusText.Text = _rows.Count == 0
                    ? "未发现候选主机。"
                    : $"发现 {_rows.Count} 台候选主机，勾选后点击“加入 hosts.csv”。";
                AppLogger.Info($"发现完成：候选 {_rows.Count} 台。");
                return;
            }

            var stderr = LogRedactor.Redact(result.StdErr).Trim();
            if (result.ExitCode == 1)
            {
                var notice = string.IsNullOrEmpty(stderr)
                    ? "未发现候选主机。请检查管理网连通性、扫描范围与凭据。"
                    : $"未发现候选主机：{stderr}{Environment.NewLine}请检查管理网连通性、扫描范围与凭据。";
                StatusText.Text = notice;
                AppLogger.Warn(notice);
                Growl.Warning("未发现候选主机，详情见下方提示。");
                return;
            }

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

    private void OnAddToHostsClick(object sender, RoutedEventArgs e)
    {
        if (_state is null)
        {
            return;
        }

        var selected = _rows
            .Where(row => row.IsSelected && !string.IsNullOrWhiteSpace(row.Ip))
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

    private IReadOnlyList<string> BuildBrandFilter()
    {
        if (_state is null || string.IsNullOrWhiteSpace(_state.Settings.LastSelectedBrand))
        {
            return Array.Empty<string>();
        }

        return new[] { _state.Settings.LastSelectedBrand };
    }

    private void SetBusy(bool busy)
    {
        DiscoverButton.IsEnabled = !busy && _state?.IsBusy != true;
        AddButton.IsEnabled = !busy && _state?.IsBusy != true;
        Progress.Visibility = busy ? Visibility.Visible : Visibility.Collapsed;
    }

    private void OnBusyChanged(object? sender, EventArgs e) => SetBusy(_running);

    private void ShowFailure(string message)
    {
        StatusText.Text = message;
        Growl.Error("发现失败，详情见下方提示与日志。");
    }
}

/// <summary>DataGrid 行：候选主机 + 勾选状态（UI 专用）。</summary>
public sealed class DiscoverCandidateRow
{
    public bool IsSelected { get; set; }

    public string Ip { get; set; } = string.Empty;

    public int Port { get; set; }

    public string Brand { get; set; } = string.Empty;

    public string Base { get; set; } = string.Empty;

    public string Source { get; set; } = string.Empty;

    public static DiscoverCandidateRow From(DiscoverCandidate candidate) => new()
    {
        Ip = candidate.Ip,
        Port = candidate.Port,
        Brand = candidate.Brand,
        Base = candidate.Base,
        Source = candidate.Source,
    };
}
