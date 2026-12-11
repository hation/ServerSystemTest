using System.Collections.ObjectModel;
using System.IO;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using AotoDevOpsGui.Core.Cli;
using AotoDevOpsGui.Core.Logging;
using AotoDevOpsGui.Core.Models;
using AotoDevOpsGui.Core.Parsing;
using AotoDevOpsGui.Core.Security;
using ServerTools.Gui.Core;
using JsonResultParser = AotoDevOpsGui.Core.Parsing.JsonResultParser;

namespace AotoDevOpsGui.Views;

public partial class BmcAccountView : UserControl
{
    private readonly ObservableCollection<BmcAccountRow> _rows = new();
    private readonly CredentialsFileService _credentials = new();

    private AppState? _state;
    private PlanFile? _plan;
    private string _loadedPlanPath = string.Empty;
    private CancellationTokenSource? _cts;
    private bool _running;

    public BmcAccountView()
    {
        InitializeComponent();
        ResultsGrid.ItemsSource = _rows;
        ActionCombo.ItemsSource = new[] { "EnsureOps" };
        ActionCombo.SelectedIndex = 0;
    }

    internal bool HasRunningTask => _running;

    internal void CancelRunning() => _cts?.Cancel();

    internal void Initialize(AppState state)
    {
        _state = state;
        state.BusyChanged += OnBusyChanged;
        UserBox.Text = string.IsNullOrWhiteSpace(state.Settings.BmcUserName)
            ? "opsware"
            : state.Settings.BmcUserName;
        RoleBox.Text = "Administrator";
        Refresh();
    }

    private void OnBusyChanged(object? sender, EventArgs e) => UpdateButtons();

    internal void Refresh()
    {
        var planPath = _state?.PlanPath ?? string.Empty;
        PlanPathText.Text = string.IsNullOrWhiteSpace(planPath)
            ? "尚未生成计划。"
            : $"当前计划：{planPath}";

        if (!_running && !string.Equals(planPath, _loadedPlanPath, StringComparison.OrdinalIgnoreCase))
        {
            _loadedPlanPath = planPath;
            _plan = TryLoadPlan(planPath, out var error);
            // 计划恢复有效时清掉上一轮的错误提示，避免旧文案长期停留。
            StatusText.Text = error ?? string.Empty;
        }

        UpdateButtons();
    }

    private void UpdateButtons() =>
        RunButton.IsEnabled = !_running && _state?.IsBusy != true;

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

    private async void OnRunClick(object sender, RoutedEventArgs e)
    {
        if (_running || _state is null)
        {
            return;
        }

        var client = _state.CreateCliClient();
        if (client is null)
        {
            StatusText.Text = "请先在“连接”页配置可用的 CLI 与 PowerShell 路径。";
            return;
        }

        var planPath = _state.PlanPath;
        if (string.IsNullOrWhiteSpace(planPath) || !File.Exists(planPath))
        {
            StatusText.Text = "请先在“主机与计划”页生成计划。";
            return;
        }

        if (_plan is null || !string.Equals(planPath, _loadedPlanPath, StringComparison.OrdinalIgnoreCase))
        {
            _plan = TryLoadPlan(planPath, out var loadError);
            _loadedPlanPath = planPath;
            if (_plan is null)
            {
                StatusText.Text = loadError ?? "计划读取失败，详情见日志。";
                return;
            }
        }

        if (!_plan.Hosts.Any(h => h.Allowed))
        {
            StatusText.Text = "计划中没有 allowed 主机，无法执行 BMC 账号操作。";
            return;
        }

        var errors = _credentials.ValidateForBmcAccount(_plan);
        if (errors.Count > 0)
        {
            ShowErrors("BMC 账号预校验未通过", errors);
            return;
        }

        var action = ActionCombo.SelectedItem as string;
        if (string.IsNullOrWhiteSpace(action))
        {
            StatusText.Text = "请选择动作。";
            return;
        }

        var user = UserBox.Text.Trim();
        if (user.Length == 0)
        {
            StatusText.Text = "用户名不能为空。";
            return;
        }

        var role = RoleBox.Text.Trim();
        if (role.Length == 0)
        {
            role = "Administrator";
        }

        // 新口令只保存在内存；绝不写入设置、日志或任何界面文本。
        var newSecret = PasswordBox.Password;
        if (newSecret.Length == 0)
        {
            StatusText.Text = "请输入新口令。";
            return;
        }

        var confirmed = HandyControl.Controls.MessageBox.Show(
            $"即将对计划中的主机执行 BMC 账号操作（{action}，用户 {user}，角色 {role}）。是否继续？",
            "确认 BMC 账号操作",
            MessageBoxButton.YesNo,
            MessageBoxImage.Warning) == MessageBoxResult.Yes;
        if (!confirmed)
        {
            // 用户取消：口令不留在内存与输入框。
            newSecret = string.Empty;
            PasswordBox.Clear();
            return;
        }

        if (!_state.Busy.TryBegin())
        {
            newSecret = string.Empty;
            StatusText.Text = "其他任务正在进行（计划生成 / 执行 / 清理 / BMC 账号），请稍后再试。";
            AppLogger.Warn("BMC 账号操作被全局互斥阻止：已有任务在运行。");
            return;
        }

        try
        {
            _running = true;
            _rows.Clear();
            UpdateButtons();
            StatusText.Text = "BMC 账号操作进行中…（关闭窗口会取消并终止进程树）";
            AppLogger.Info($"BMC 账号操作开始：{action}，角色 {role}，计划 {planPath}");
            _cts = new CancellationTokenSource();
            var cts = _cts;

            var options = new ProcessRunnerOptions
            {
                OnStdOut = line => AppLogger.Info(LogRedactor.Redact(line)),
                OnStdErr = line => AppLogger.Warn(LogRedactor.Redact(line)),
            };

            var result = await client.BmcAccountAsync(
                planPath,
                action,
                user,
                newSecret,
                role,
                yes: true,
                options,
                cts.Token);

            if (result.Canceled)
            {
                StatusText.Text = "BMC 账号操作已取消，进程树已终止。";
                AppLogger.Warn(StatusText.Text);
                return;
            }

            if (result.ExitCode != 0)
            {
                var detail = LogRedactor.Redact(result.StdErr).Trim();
                StatusText.Text = $"BMC 账号操作失败（退出码 {result.ExitCode}）。";
                AppLogger.Warn($"{StatusText.Text} {detail}");
                return;
            }

            ApplyResult(JsonResultParser.Parse<BmcAccountResult>(result.StdOut));
        }
        catch (CliCommandException ex)
        {
            StatusText.Text = $"BMC 账号操作失败：{ex.Message}";
            AppLogger.Warn($"BMC 账号操作失败：{ex.Message}");
        }
        catch (CliResultParseException ex)
        {
            StatusText.Text = "BMC 账号操作输出解析失败，详情见日志。";
            AppLogger.Warn($"BMC 账号操作输出解析失败：{LogRedactor.Redact(ex.Message)}");
        }
        catch (OperationCanceledException)
        {
            StatusText.Text = "BMC 账号操作已取消，进程树已终止。";
            AppLogger.Warn(StatusText.Text);
        }
        catch (Exception ex)
        {
            StatusText.Text = "BMC 账号操作异常，详情见日志。";
            AppLogger.Error("BMC 账号操作异常。", ex);
        }
        finally
        {
            // 口令只在内存中存在；执行结束后立即清除。
            _cts?.Dispose();
            _cts = null;
            newSecret = string.Empty;
            PasswordBox.Clear();
            _running = false;
            _state?.Busy.End();
            UpdateButtons();
        }
    }

    private void ApplyResult(BmcAccountResult result)
    {
        _rows.Clear();
        foreach (var host in result.Results)
        {
            _rows.Add(new BmcAccountRow
            {
                Ip = host.Ip,
                Result = host.Ok ? "成功" : "失败",
                Action = host.Action,
                Reason = LogRedactor.Redact(host.Reason),
                IsFailed = !host.Ok,
            });
        }

        StatusText.Text = $"BMC 账号操作完成：总计 {result.Total}，成功 {result.Ok}，失败 {result.Failed}。";
        AppLogger.Info(StatusText.Text);
    }

    private void ShowErrors(string title, IReadOnlyList<string> errors)
    {
        var redacted = errors.Select(LogRedactor.Redact).ToList();
        var detail = string.Join(Environment.NewLine, redacted.Take(10));
        StatusText.Text = $"{title}：{detail}";
        AppLogger.Warn($"{title}：{string.Join("；", redacted)}");
        HandyControl.Controls.MessageBox.Show(detail, title, MessageBoxButton.OK, MessageBoxImage.Error);
    }

    private sealed class BmcAccountRow
    {
        public string Ip { get; init; } = string.Empty;

        public string Result { get; init; } = string.Empty;

        public string Action { get; init; } = string.Empty;

        public string Reason { get; init; } = string.Empty;

        public bool IsFailed { get; init; }
    }
}
