using System.Collections.ObjectModel;
using System.IO;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using AotoDevOpsGui.Core.Cli;
using AotoDevOpsGui.Core.Config;
using AotoDevOpsGui.Core.Logging;
using AotoDevOpsGui.Core.Models;
using AotoDevOpsGui.Core.Parsing;
using AotoDevOpsGui.Dialogs;
using ServerTools.Gui.Core;
using HostEntry = AotoDevOpsGui.Core.Models.HostEntry;
using JsonResultParser = AotoDevOpsGui.Core.Parsing.JsonResultParser;
using HandyControl.Controls;
using Microsoft.Win32;
using TextBox = System.Windows.Controls.TextBox;
using Window = System.Windows.Window;

namespace AotoDevOpsGui.Views;

public partial class PlanView : UserControl
{
    private readonly ObservableCollection<HostEntry> _hosts = new();
    private readonly DeployProfileService _profileService = new();
    private AppState? _state;
    private DeployProfile? _profile;
    private CancellationTokenSource? _cts;
    private bool _loading;
    private bool _hostsDirty;

    public PlanView()
    {
        InitializeComponent();
    }

    /// <summary>计划生成成功后触发，供主窗口切换到执行页。</summary>
    public event EventHandler? PlanGenerated;

    internal bool HasRunningTask => _cts is not null;

    internal void CancelRunning() => _cts?.Cancel();

    internal void Initialize(AppState state)
    {
        _state = state;
        state.BusyChanged += OnBusyChanged;
        _loading = true;
        try
        {
            HostsGrid.ItemsSource = _hosts;
            BrandColumn.ItemsSource = state.Brands.All;
            OutputDirBox.Text = state.Settings.OutputDirectory;
            LoadHosts();
            LoadProfile();
        }
        finally
        {
            _loading = false;
        }

        ConfigFields.AddHandler(TextBox.TextChangedEvent, new TextChangedEventHandler(OnConfigTextChanged));
        ConfigFields.AddHandler(CheckBox.CheckedEvent, new RoutedEventHandler(OnConfigCheckedChanged));
        ConfigFields.AddHandler(CheckBox.UncheckedEvent, new RoutedEventHandler(OnConfigCheckedChanged));
        OsCombo.SelectionChanged += OnOsSelectionChanged;
    }

    /// <summary>切换到本页时刷新设置与计划状态；用户未保存的编辑不会被覆盖。</summary>
    internal void Refresh()
    {
        if (_state is null)
        {
            return;
        }

        _loading = true;
        try
        {
            OutputDirBox.Text = _state.Settings.OutputDirectory;
            if (!_hostsDirty)
            {
                LoadHosts();
            }

            if (!string.IsNullOrWhiteSpace(_state.PlanPath))
            {
                StatusText.Text = $"当前计划：{_state.PlanPath}";
            }
            else if (_hostsDirty)
            {
                StatusText.Text = "尚未生成计划。";
            }
        }
        finally
        {
            _loading = false;
        }
    }

    private void LoadHosts()
    {
        if (_state is null)
        {
            return;
        }

        _hosts.Clear();
        var path = _state.ResolveHostsCsvPath();
        try
        {
            if (!File.Exists(path))
            {
                StatusText.Text = $"hosts.csv 不存在，保存后将创建：{path}";
                return;
            }

            foreach (var host in _state.HostsCsv.Load(path))
            {
                _hosts.Add(host);
            }

            StatusText.Text = $"已载入 {_hosts.Count} 台主机：{path}";
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or InvalidDataException)
        {
            StatusText.Text = "hosts.csv 读取失败，详情见日志。";
            AppLogger.Warn($"hosts.csv 读取失败：{LogRedactor.Redact(ex.Message)}");
        }
    }

    private void LoadProfile()
    {
        if (_state is null)
        {
            return;
        }

        var path = _state.ResolveDeployProfilePath();
        try
        {
            _profile = File.Exists(path)
                ? _profileService.Load(path)
                : new DeployProfile();
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or InvalidDataException or JsonException)
        {
            _profile = new DeployProfile();
            StatusText.Text = "deploy.json 读取失败，已使用默认值，详情见日志。";
            AppLogger.Warn($"deploy.json 读取失败：{LogRedactor.Redact(ex.Message)}");
        }

        ApplyProfileToForm(_profile);
    }

    private void ApplyProfileToForm(DeployProfile profile)
    {
        SharePathBox.Text = profile.SharePath;
        ShareUncBox.Text = profile.ShareUnc;
        ShareCredentialRefBox.Text = profile.ShareCredentialRef;
        RaidModeBox.Text = profile.RaidMode;
        RaidLevelBox.Text = profile.RaidLevel;
        RaidCreateBox.IsChecked = profile.RaidCreateIfAbsent;
        FirmwareMinBox.Text = profile.FirmwareMinHdm;
        FirmwareUnsupportedBox.Text = profile.FirmwareOnUnsupported;
        WindowsImageBox.Text = profile.WindowsImageName;
        CallbackBox.Text = profile.CallbackJson ?? string.Empty;
    }

    private DeployProfile CollectProfile()
    {
        var profile = _profile ?? new DeployProfile();
        profile.SharePath = SharePathBox.Text.Trim();
        profile.ShareUnc = ShareUncBox.Text.Trim();
        profile.ShareCredentialRef = ShareCredentialRefBox.Text.Trim();
        profile.RaidMode = RaidModeBox.Text.Trim();
        profile.RaidLevel = RaidLevelBox.Text.Trim();
        profile.RaidCreateIfAbsent = RaidCreateBox.IsChecked == true;
        profile.FirmwareMinHdm = FirmwareMinBox.Text.Trim();
        profile.FirmwareOnUnsupported = FirmwareUnsupportedBox.Text.Trim();
        profile.WindowsImageName = WindowsImageBox.Text.Trim();
        profile.CallbackJson = CallbackBox.Text.Trim();
        return profile;
    }

    private void OnConfigTextChanged(object sender, TextChangedEventArgs e) => MarkEdited();

    private void OnConfigCheckedChanged(object sender, RoutedEventArgs e) => MarkEdited();

    private void OnOsSelectionChanged(object sender, SelectionChangedEventArgs e) => MarkEdited();

    private void MarkEdited()
    {
        if (_loading)
        {
            return;
        }

        _state?.MarkPlanStale();
    }

    private void OnHostRowEditEnding(object? sender, DataGridRowEditEndingEventArgs e)
    {
        if (e.EditAction == DataGridEditAction.Commit)
        {
            _hostsDirty = true;
            Dispatcher.BeginInvoke(new Action(MarkEdited), System.Windows.Threading.DispatcherPriority.Background);
        }
    }

    private void OnAddHostClick(object sender, RoutedEventArgs e)
    {
        var entry = new HostEntry { DiskIndexRaw = "0" };
        _hosts.Add(entry);
        _hostsDirty = true;
        MarkEdited();
        HostsGrid.SelectedItem = entry;
        HostsGrid.ScrollIntoView(entry);
    }

    private void OnRemoveHostClick(object sender, RoutedEventArgs e)
    {
        var selected = HostsGrid.SelectedItems.Cast<HostEntry>().ToList();
        if (selected.Count == 0)
        {
            Growl.Warning("请先选择要删除的主机行。");
            return;
        }

        foreach (var entry in selected)
        {
            _hosts.Remove(entry);
        }

        _hostsDirty = true;
        MarkEdited();
    }

    private void OnImportHostsClick(object sender, RoutedEventArgs e)
    {
        if (_state is null)
        {
            return;
        }

        var dialog = new OpenFileDialog
        {
            Title = "导入 hosts.csv",
            Filter = "CSV 文件 (*.csv)|*.csv|所有文件 (*.*)|*.*",
            CheckFileExists = true,
        };
        if (dialog.ShowDialog(Window.GetWindow(this)) != true)
        {
            return;
        }

        try
        {
            var imported = _state.HostsCsv.Load(dialog.FileName);
            _hosts.Clear();
            foreach (var host in imported)
            {
                _hosts.Add(host);
            }

            _state.Settings.HostsCsvPath = dialog.FileName;
            _state.SaveSettings();
            _hostsDirty = false;
            MarkEdited();
            StatusText.Text = $"已导入 {_hosts.Count} 台主机：{dialog.FileName}";
            Growl.Success("已导入主机清单。");
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or InvalidDataException)
        {
            StatusText.Text = "导入失败，详情见日志。";
            AppLogger.Warn($"导入 hosts.csv 失败：{LogRedactor.Redact(ex.Message)}");
            Growl.Error("导入失败，详情见日志。");
        }
    }

    private void OnExportHostsClick(object sender, RoutedEventArgs e)
    {
        if (_state is null)
        {
            return;
        }

        CommitGridEdits();
        var dialog = new SaveFileDialog
        {
            Title = "导出 hosts.csv",
            FileName = "hosts.csv",
            DefaultExt = ".csv",
            AddExtension = true,
            Filter = "CSV 文件 (*.csv)|*.csv|所有文件 (*.*)|*.*",
        };
        if (dialog.ShowDialog(Window.GetWindow(this)) != true)
        {
            return;
        }

        try
        {
            _state.HostsCsv.Save(dialog.FileName, _hosts);
            StatusText.Text = $"已导出 {_hosts.Count} 台主机：{dialog.FileName}";
            Growl.Success("已导出主机清单。");
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            StatusText.Text = "导出失败，详情见日志。";
            AppLogger.Warn($"导出 hosts.csv 失败：{LogRedactor.Redact(ex.Message)}");
            Growl.Error("导出失败，详情见日志。");
        }
    }

    private void OnSaveHostsClick(object sender, RoutedEventArgs e)
    {
        if (_state is null)
        {
            return;
        }

        CommitGridEdits();
        var hosts = _hosts.ToList();
        var errors = _state.HostsCsv.Validate(hosts);
        if (errors.Count > 0)
        {
            ShowErrors("主机表校验未通过", errors);
            return;
        }

        try
        {
            var path = _state.ResolveHostsCsvPath();
            _state.HostsCsv.Save(path, hosts);
            _hostsDirty = false;
            StatusText.Text = $"已保存 {hosts.Count} 台主机：{path}";
            Growl.Success("主机清单已保存。");
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            StatusText.Text = "保存主机清单失败，详情见日志。";
            AppLogger.Warn($"保存 hosts.csv 失败：{LogRedactor.Redact(ex.Message)}");
            Growl.Error("保存主机清单失败，详情见日志。");
        }
    }

    private void OnTemplateClick(object sender, RoutedEventArgs e)
    {
        if (_state is null)
        {
            return;
        }

        var dialog = new SaveFileDialog
        {
            Title = "导出 hosts.csv 模板",
            FileName = "hosts-template.csv",
            DefaultExt = ".csv",
            AddExtension = true,
            Filter = "CSV 文件 (*.csv)|*.csv|所有文件 (*.*)|*.*",
        };
        if (dialog.ShowDialog(Window.GetWindow(this)) != true)
        {
            return;
        }

        try
        {
            _state.HostsCsv.WriteTemplate(dialog.FileName);
            StatusText.Text = $"已导出模板：{dialog.FileName}";
            Growl.Success("模板已导出。");
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            StatusText.Text = "导出模板失败，详情见日志。";
            AppLogger.Warn($"导出 hosts.csv 模板失败：{LogRedactor.Redact(ex.Message)}");
            Growl.Error("导出模板失败，详情见日志。");
        }
    }

    private void OnSaveConfigClick(object sender, RoutedEventArgs e)
    {
        if (_state is null)
        {
            return;
        }

        var profile = CollectProfile();
        var errors = _profileService.Validate(profile, OsCombo.Text.Trim(), IsoBox.Text.Trim());
        if (errors.Count > 0)
        {
            ShowErrors("安装配置校验未通过", errors);
            return;
        }

        try
        {
            _profileService.Save(_state.ResolveDeployProfilePath(), profile);
            _profile = profile;
            StatusText.Text = "安装配置已保存。";
            Growl.Success("安装配置已保存。");
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            StatusText.Text = "安装配置保存失败，详情见日志。";
            AppLogger.Warn($"deploy.json 保存失败：{LogRedactor.Redact(ex.Message)}");
            Growl.Error("安装配置保存失败，详情见日志。");
        }
    }

    private void OnCredentialsClick(object sender, RoutedEventArgs e)
    {
        if (_state is null)
        {
            return;
        }

        var dialog = new CredentialsDialog(_state, OsCombo.Text.Trim())
        {
            Owner = Window.GetWindow(this),
        };
        dialog.ShowDialog();
    }

    private void OnBrowseIsoClick(object sender, RoutedEventArgs e)
    {
        var dialog = new OpenFileDialog
        {
            Title = "选择 ISO 镜像",
            Filter = "ISO 镜像 (*.iso)|*.iso|所有文件 (*.*)|*.*",
            CheckFileExists = true,
        };
        if (dialog.ShowDialog(Window.GetWindow(this)) == true)
        {
            IsoBox.Text = dialog.FileName;
        }
    }

    private void OnBrowseOutputClick(object sender, RoutedEventArgs e)
    {
        var dialog = new OpenFolderDialog
        {
            Title = "选择计划输出目录",
        };
        var current = OutputDirBox.Text.Trim();
        if (current.Length > 0)
        {
            dialog.InitialDirectory = current;
        }

        if (dialog.ShowDialog(Window.GetWindow(this)) == true)
        {
            OutputDirBox.Text = dialog.FolderName;
        }
    }

    private async void OnGenerateClick(object sender, RoutedEventArgs e)
    {
        if (_state is null || _loading)
        {
            return;
        }

        CommitGridEdits();

        var client = _state.CreateCliClient();
        if (client is null)
        {
            Growl.Warning("请先在“连接”页配置可用的 CLI 路径。");
            return;
        }

        var hosts = _hosts.ToList();
        var hostErrors = _state.HostsCsv.Validate(hosts);
        if (hostErrors.Count > 0)
        {
            ShowErrors("主机表校验未通过", hostErrors);
            return;
        }

        var os = OsCombo.Text.Trim();
        if (os.Length == 0)
        {
            Growl.Warning("请选择操作系统（kylin / windows）。");
            return;
        }

        var iso = IsoBox.Text.Trim();
        var profile = CollectProfile();
        var profileErrors = _profileService.Validate(profile, os, iso);
        if (profileErrors.Count > 0)
        {
            ShowErrors("安装配置校验未通过", profileErrors);
            return;
        }

        var outputDir = OutputDirBox.Text.Trim();
        if (!PlanOutputValidator.IsUsable(outputDir))
        {
            ShowErrors("输出目录不可用", new[] { $"输出目录必须为空或不存在：{outputDir}" });
            return;
        }

        var brandWarnings = CollectBrandWarnings(hosts);
        if (brandWarnings.Count > 0)
        {
            AppLogger.Warn("主机品牌警告：" + string.Join("；", brandWarnings));
            Growl.Warning($"有 {brandWarnings.Count} 条品牌警告，已记录日志但未阻断生成。");
        }

        var hostsPath = _state.ResolveHostsCsvPath();
        var profilePath = _state.ResolveDeployProfilePath();
        var credentialsPath = _state.ResolveCredentialsPath();
        var credentialsArg = File.Exists(credentialsPath) ? credentialsPath : null;

        try
        {
            _state.HostsCsv.Save(hostsPath, hosts);
            _profileService.Save(profilePath, profile);
            _hostsDirty = false;
            _profile = profile;
            _state.Settings.OutputDirectory = outputDir;
            _state.Settings.LastOutputDir = outputDir;
            _state.SaveSettings();
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            StatusText.Text = "保存 hosts.csv / deploy.json 失败，详情见日志。";
            AppLogger.Warn($"生成计划前保存配置失败：{LogRedactor.Redact(ex.Message)}");
            Growl.Error("保存配置失败，详情见日志。");
            return;
        }

        if (!_state.Busy.TryBegin())
        {
            Growl.Warning("其他任务正在进行（执行 / 清理 / BMC 账号），请稍后再试。");
            return;
        }

        try
        {
            SetBusy(true);
            _cts = new CancellationTokenSource();
            StatusText.Text = "正在生成计划（Windows 镜像校验可能耗时数分钟）…";

            var result = await client.PrepareAsync(
                os,
                iso,
                hostsPath,
                outputDir,
                profilePath,
                credentialsArg,
                options: null,
                ct: _cts.Token);

            if (result.Canceled)
            {
                StatusText.Text = "已取消。计划可能已生成，请检查输出目录后再决定是否重试。";
                AppLogger.Warn(StatusText.Text);
                Growl.Warning("已取消；计划可能已生成。");
                return;
            }

            if (result.TimedOut)
            {
                StatusText.Text = "生成计划超时，详情见日志。";
                AppLogger.Warn(StatusText.Text);
                Growl.Error("生成计划超时，详情见日志。");
                return;
            }

            if (result.ExitCode != 0)
            {
                var detail = LogRedactor.Redact(result.StdErr).Trim();
                StatusText.Text = $"生成计划失败（退出码 {result.ExitCode}）：{detail}";
                AppLogger.Warn(StatusText.Text);
                Growl.Error("生成计划失败，详情见日志。");
                return;
            }

            var prepared = JsonResultParser.Parse<PrepareResult>(result.StdOut);
            var planPath = prepared.PlanPath?.Trim() ?? string.Empty;
            if (planPath.Length == 0)
            {
                StatusText.Text = "计划已生成，但未返回 planPath，请手动检查输出目录。";
                AppLogger.Warn(StatusText.Text);
                Growl.Warning("计划已生成，但未返回 planPath。");
                return;
            }

            _state.MarkPlanFresh(planPath);
            _state.Settings.LastPlanPath = planPath;
            _state.Settings.LastOutputDir = outputDir;
            _state.SaveSettings();
            StatusText.Text = $"计划已生成：{planPath}（主机 {prepared.Hosts}，允许 {prepared.Allowed}）";
            AppLogger.Info(StatusText.Text);
            Growl.Success("计划已生成。");
            PlanGenerated?.Invoke(this, EventArgs.Empty);
        }
        catch (CliValidationException ex)
        {
            StatusText.Text = $"prepare 参数校验失败：{LogRedactor.Redact(ex.Message)}";
            AppLogger.Warn(StatusText.Text);
            Growl.Error("prepare 参数校验失败，详情见日志。");
        }
        catch (CliCommandException ex)
        {
            StatusText.Text = $"生成计划失败（退出码 {ex.ExitCode}）：{LogRedactor.Redact(ex.Message)}";
            AppLogger.Warn(StatusText.Text);
            Growl.Error("生成计划失败，详情见日志。");
        }
        catch (CliResultParseException ex)
        {
            StatusText.Text = $"计划输出解析失败：{LogRedactor.Redact(ex.Message)}";
            AppLogger.Warn(StatusText.Text);
            Growl.Error("计划输出解析失败，详情见日志。");
        }
        catch (OperationCanceledException)
        {
            StatusText.Text = "已取消。计划可能已生成，请检查输出目录后再决定是否重试。";
            AppLogger.Warn(StatusText.Text);
            Growl.Warning("已取消；计划可能已生成。");
        }
        catch (Exception ex)
        {
            StatusText.Text = $"生成计划失败：{LogRedactor.Redact(ex.Message)}";
            AppLogger.Warn(StatusText.Text);
            Growl.Error("生成计划失败，详情见日志。");
        }
        finally
        {
            SetBusy(false);
            _cts?.Dispose();
            _cts = null;
            _state?.Busy.End();
        }
    }

    private void OnBusyChanged(object? sender, EventArgs e) =>
        GenerateButton.IsEnabled = _state?.IsBusy != true && Progress.Visibility != Visibility.Visible;

    private void OnCancelClick(object sender, RoutedEventArgs e)
    {
        if (_cts is null || _cts.IsCancellationRequested)
        {
            return;
        }

        StatusText.Text = "正在取消…";
        _cts.Cancel();
    }

    private IReadOnlyList<string> CollectBrandWarnings(IReadOnlyList<HostEntry> hosts)
    {
        var warnings = new List<string>();
        if (_state is null)
        {
            return warnings;
        }

        var index = 0;
        foreach (var host in hosts)
        {
            index++;
            var result = _state.Brands.ValidateHost(host);
            if (!result.IsValid)
            {
                warnings.Add($"第 {index} 条主机（{host.Ip}）：{string.Join("；", result.Messages)}");
            }
        }

        return warnings;
    }

    private void SetBusy(bool busy)
    {
        Progress.Visibility = busy ? Visibility.Visible : Visibility.Collapsed;
        HostsButtons.IsEnabled = !busy;
        HostsGrid.IsReadOnly = busy;
        ConfigFields.IsEnabled = !busy;
        OutputDirBox.IsEnabled = !busy;
        BrowseOutputButton.IsEnabled = !busy;
        GenerateButton.IsEnabled = !busy;
        CancelButton.IsEnabled = busy;
        CancelButton.Visibility = busy ? Visibility.Visible : Visibility.Collapsed;
    }

    private void CommitGridEdits()
    {
        HostsGrid.CommitEdit(DataGridEditingUnit.Cell, true);
        HostsGrid.CommitEdit(DataGridEditingUnit.Row, true);
    }

    private void ShowErrors(string title, IReadOnlyList<string> errors)
    {
        var detail = string.Join(Environment.NewLine, errors.Take(8));
        if (errors.Count > 8)
        {
            detail += $"{Environment.NewLine}…（共 {errors.Count} 条，详情见日志）";
        }

        StatusText.Text = $"{title}：{Environment.NewLine}{detail}";
        AppLogger.Warn(title + "：" + string.Join("；", errors));
        Growl.Error($"{title}，详情见提示与日志。");
    }
}
