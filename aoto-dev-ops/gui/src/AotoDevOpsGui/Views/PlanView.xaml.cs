using System.Collections.ObjectModel;
using System.IO;
using System.Security.Cryptography;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using AotoDevOpsGui.Core.Cli;
using AotoDevOpsGui.Core.Config;
using AotoDevOpsGui.Core.Logging;
using AotoDevOpsGui.Core.Models;
using AotoDevOpsGui.Core.Parsing;
using AotoDevOpsGui.Core.Security;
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
    private readonly Dictionary<string, string> _templateByOs = new(StringComparer.OrdinalIgnoreCase);
    private string _currentTemplateOs = string.Empty;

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
            SysUserBox.Text = ResolveInitialSysUser(state);
            LoadHosts();
            LoadProfile();
            ApplyModeLayout();
            RefreshDerivedSummary();
        }
        finally
        {
            _loading = false;
        }

        ConfigFields.AddHandler(TextBox.TextChangedEvent, new TextChangedEventHandler(OnConfigTextChanged));
        ConfigFields.AddHandler(CheckBox.CheckedEvent, new RoutedEventHandler(OnConfigCheckedChanged));
        ConfigFields.AddHandler(CheckBox.UncheckedEvent, new RoutedEventHandler(OnConfigCheckedChanged));
        OsCombo.SelectionChanged += OnOsSelectionChanged;
        TemplateCombo.SelectionChanged += (_, _) =>
        {
            if (_loading)
            {
                return;
            }

            if (_currentTemplateOs.Length > 0)
            {
                _templateByOs[_currentTemplateOs] = TemplateCombo.Text.Trim();
            }

            MarkEdited();
        };
        TemplateCombo.AddHandler(
            System.Windows.Controls.Primitives.TextBoxBase.TextChangedEvent,
            new TextChangedEventHandler(OnConfigTextChanged));
        IsoBox.TextChanged += OnIsoTextChanged;
        AdvancedExpander.Expanded += OnAdvancedExpanderToggled;
        AdvancedExpander.Collapsed += OnAdvancedExpanderToggled;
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

        // 每次进入本页都回到精简视图（不持久化切换状态）。
        AdvancedExpander.IsExpanded = false;
        ApplyModeLayout();
        RefreshDerivedSummary();
    }

    private static string ResolveInitialSysUser(AppState state)
    {
        var stored = LoadStoredSysUser(state);
        return stored.Length > 0 ? stored : PlanAutoFill.DefaultSysUser;
    }

    /// <summary>读取凭据文件中已保存的 system.sysUser；文件不存在/无值/读取失败返回空串。</summary>
    private static string LoadStoredSysUser(AppState state)
    {
        try
        {
            var credPath = state.ResolveCredentialsPath();
            if (File.Exists(credPath))
            {
                var doc = new CredentialsFileService().Load(credPath);
                return doc.System?.SysUser?.Trim() ?? string.Empty;
            }
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or InvalidDataException or JsonException)
        {
            AppLogger.Warn($"读取凭据回显 sysUser 失败：{LogRedactor.Redact(ex.Message)}");
        }

        return string.Empty;
    }

    /// <summary>精简模式（高级设置收起）隐藏主机表的品牌/磁盘序号/允许重装/备注/模板列，展开后恢复 7 列。</summary>
    private void ApplyModeLayout()
    {
        var visibility = AdvancedExpander.IsExpanded ? Visibility.Visible : Visibility.Collapsed;
        BrandColumn.Visibility = visibility;
        DiskIndexColumn.Visibility = visibility;
        AllowReinstallColumn.Visibility = visibility;
        NoteColumn.Visibility = visibility;
        TemplateColumn.Visibility = visibility;
    }

    private void OnAdvancedExpanderToggled(object sender, RoutedEventArgs e)
    {
        ApplyModeLayout();
        RefreshDerivedSummary();
    }

    private void OnIsoTextChanged(object sender, TextChangedEventArgs e) => RefreshDerivedSummary();

    /// <summary>精简区只读摘要：共享目录 / 共享地址 / 输出目录的自动推导结果。</summary>
    private void RefreshDerivedSummary()
    {
        var iso = IsoBox.Text.Trim();
        var shareDir = iso.Length == 0 ? "请先选择 ISO" : ShareWorkspacePreparer.DefaultShareRoot;

        string shareAddress;
        var firstHost = _hosts.FirstOrDefault();
        var firstIp = firstHost?.Ip?.Trim() ?? string.Empty;
        if (firstIp.Length == 0)
        {
            shareAddress = "（请先添加主机并填写 IP）";
        }
        else
        {
            var choice = PlanAutoFill.SelectShareAddress(firstIp, LocalIpConfig.ReadAdapters());
            shareAddress = string.IsNullOrWhiteSpace(choice.Ip)
                ? "（未找到可用的以太网网卡，请到高级设置手填 share.unc）"
                : PlanAutoFill.BuildShareUnc(choice.Ip) + (choice.UsedFallback ? "（已回退）" : string.Empty);
        }

        DerivedSummaryText.Text =
            $"共享目录：{shareDir}{Environment.NewLine}"
            + $"共享地址：{shareAddress}{Environment.NewLine}"
            + "输出目录：点击生成计划时自动新建";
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

        _templateByOs["kylin"] = string.IsNullOrWhiteSpace(profile.KylinTemplate)
            ? TemplateCatalog.DefaultFor("kylin")
            : profile.KylinTemplate;
        _templateByOs["windows"] = string.IsNullOrWhiteSpace(profile.WindowsTemplate)
            ? TemplateCatalog.DefaultFor("windows")
            : profile.WindowsTemplate;
        _currentTemplateOs = OsCombo.Text.Trim().ToLowerInvariant();
        RefreshTemplateOptions();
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

        // 先按各 OS 的会话记忆写回（非空白才覆盖），再按当前 OS 用下拉当前值覆盖对应属性。
        if (_templateByOs.TryGetValue("kylin", out var kylinTemplate) && !string.IsNullOrWhiteSpace(kylinTemplate))
        {
            profile.KylinTemplate = kylinTemplate;
        }

        if (_templateByOs.TryGetValue("windows", out var windowsTemplate) && !string.IsNullOrWhiteSpace(windowsTemplate))
        {
            profile.WindowsTemplate = windowsTemplate;
        }

        var currentTemplate = TemplateCombo.Text.Trim();
        if (string.Equals(OsCombo.Text.Trim(), "kylin", StringComparison.OrdinalIgnoreCase))
        {
            profile.KylinTemplate = currentTemplate;
        }
        else if (string.Equals(OsCombo.Text.Trim(), "windows", StringComparison.OrdinalIgnoreCase))
        {
            profile.WindowsTemplate = currentTemplate;
        }

        return profile;
    }

    private void OnConfigTextChanged(object sender, TextChangedEventArgs e) => MarkEdited();

    private void OnConfigCheckedChanged(object sender, RoutedEventArgs e) => MarkEdited();

    private void OnOsSelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_loading)
        {
            return;
        }

        var currentTemplate = TemplateCombo.Text.Trim();
        if (_currentTemplateOs.Length > 0)
        {
            _templateByOs[_currentTemplateOs] = currentTemplate;
        }

        _currentTemplateOs = OsCombo.Text.Trim().ToLowerInvariant();
        RefreshTemplateOptions();
        MarkEdited();
    }

    /// <summary>CLI 同目录下的 templates 目录；CLI 路径未配置时返回 null。</summary>
    private string? ResolveTemplatesDir()
    {
        if (_state is null || string.IsNullOrWhiteSpace(_state.Settings.CliPath))
        {
            return null;
        }

        return Path.Combine(Path.GetDirectoryName(_state.Settings.CliPath) ?? string.Empty, "templates");
    }

    /// <summary>
    /// 按当前操作系统刷新「系统模板」下拉：选项来自模板目录自动发现（目录不可用/无匹配时回退该 OS 默认模板），
    /// 回显该 OS 在本次会话中的记忆值（含未保存的选择），无记忆值时用 OS 默认模板。
    /// 刷新过程包在 <see cref="_loading"/> 内，避免程序化赋值触发编辑事件写入错误记忆条目。
    /// </summary>
    private void RefreshTemplateOptions()
    {
        var os = OsCombo.Text.Trim().ToLowerInvariant();
        var options = TemplateCatalog.List(ResolveTemplatesDir(), os);
        if (options.Count == 0)
        {
            var fallback = TemplateCatalog.DefaultFor(os);
            options = fallback.Length > 0 ? new[] { fallback } : Array.Empty<string>();
        }

        _loading = true;
        try
        {
            TemplateCombo.ItemsSource = options;
            var remembered = _templateByOs.TryGetValue(os, out var value) ? value : string.Empty;
            TemplateCombo.Text = remembered.Length > 0 ? remembered : TemplateCatalog.DefaultFor(os);
        }
        finally
        {
            _loading = false;
        }
    }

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
            Dispatcher.BeginInvoke(
                new Action(() =>
                {
                    MarkEdited();
                    RefreshDerivedSummary();
                }),
                System.Windows.Threading.DispatcherPriority.Background);
        }
    }

    private void OnAddHostClick(object sender, RoutedEventArgs e)
    {
        var entry = new HostEntry { DiskIndexRaw = "0" };
        _hosts.Add(entry);
        _hostsDirty = true;
        MarkEdited();
        RefreshDerivedSummary();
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
        RefreshDerivedSummary();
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
            RefreshDerivedSummary();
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
        SyncCredentialUsersFromFile();
    }

    /// <summary>
    /// 凭据对话框关闭后，把凭据文件中非空的 system.sysUser 与首台主机的 BMC user 回显到精简区（口令框不动），
    /// 避免收起高级后仍用旧值。
    /// </summary>
    private void SyncCredentialUsersFromFile()
    {
        if (_state is null)
        {
            return;
        }

        CredentialsDocument doc;
        try
        {
            var credPath = _state.ResolveCredentialsPath();
            if (!File.Exists(credPath))
            {
                return;
            }

            doc = new CredentialsFileService().Load(credPath);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or InvalidDataException or JsonException)
        {
            AppLogger.Warn($"读取凭据回显用户失败：{LogRedactor.Redact(ex.Message)}");
            return;
        }

        var storedSysUser = doc.System?.SysUser?.Trim() ?? string.Empty;
        var firstIp = _hosts.FirstOrDefault()?.Ip?.Trim() ?? string.Empty;
        var storedBmcUser = firstIp.Length > 0 && doc.Hosts.TryGetValue(firstIp, out var hostEntry)
            ? hostEntry.User?.Trim() ?? string.Empty
            : string.Empty;

        if (storedSysUser.Length == 0 && storedBmcUser.Length == 0)
        {
            return;
        }

        _loading = true;
        try
        {
            if (storedSysUser.Length > 0)
            {
                SysUserBox.Text = storedSysUser;
            }

            if (storedBmcUser.Length > 0)
            {
                BmcUserBox.Text = storedBmcUser;
            }
        }
        finally
        {
            _loading = false;
        }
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

        if (AdvancedExpander.IsExpanded)
        {
            await GenerateAdvancedAsync();
            return;
        }

        await GenerateSimplifiedAsync();
    }

    /// <summary>高级模式（展开“高级设置”）：完全沿用原有手工校验与生成流程。</summary>
    private async Task GenerateAdvancedAsync()
    {
        if (_state is null)
        {
            return;
        }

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

        await RunPrepareAsync(client, os, iso, hostsPath, outputDir, profilePath, credentialsArg, TemplateCombo.Text.Trim());
    }

    /// <summary>
    /// 精简模式（“高级设置”收起）：只校验必填项，share 目录/共享地址/输出目录/share 账号/系统口令按规则自动推导并落盘。
    /// 先完成全部无副作用的校验与内存合并，再执行共享根/输出目录/建号/落盘等有副作用的步骤；
    /// Ensure 建号成功后立即落盘含 share 凭据的 credentials.json，避免后续失败留下无口令的孤儿账号。
    /// </summary>
    private async Task GenerateSimplifiedAsync()
    {
        if (_state is null)
        {
            return;
        }

        var state = _state;
        if (!state.Busy.TryBegin())
        {
            Growl.Warning("其他任务正在进行（执行 / 清理 / BMC 账号），请稍后再试。");
            return;
        }

        try
        {
            SetBusy(true);
            _cts = new CancellationTokenSource();

            var client = state.CreateCliClient();
            if (client is null)
            {
                Growl.Warning("请先在“连接”页配置可用的 CLI 路径。");
                return;
            }

            // ===== 阶段 A：无副作用的校验与内存合并（不触碰磁盘与系统） =====

            // 1. 主机表：非空 + 全表校验 + 精简模式要求主机名非空。
            var hosts = _hosts.ToList();
            if (hosts.Count == 0)
            {
                StatusText.Text = "主机表为空，请先新增或从 CSV 导入主机。";
                Growl.Warning("主机表为空，请先新增或从 CSV 导入主机。");
                return;
            }

            var hostErrors = state.HostsCsv.Validate(hosts).ToList();
            for (var i = 0; i < hosts.Count; i++)
            {
                if (string.IsNullOrWhiteSpace(hosts[i].Hostname))
                {
                    hostErrors.Add($"第 {i + 1} 条主机（{hosts[i].Ip?.Trim()}）：主机名不能为空。");
                }
            }

            if (hostErrors.Count > 0)
            {
                ShowErrors("主机表校验未通过", hostErrors);
                return;
            }

            // 2. 品牌阻断（仅精简模式）：品牌为空、不在 GUI 品牌清单中，或只写了别名而非规范 Id。
            var brandErrors = new List<string>();
            foreach (var host in hosts)
            {
                var provider = state.Brands.Find(host.Brand);
                if (provider is null || !string.Equals(provider.Id, host.Brand.Trim(), StringComparison.OrdinalIgnoreCase))
                {
                    var brand = string.IsNullOrWhiteSpace(host.Brand) ? "（空）" : host.Brand.Trim();
                    brandErrors.Add($"{host.Ip?.Trim()}: {brand}");
                }
            }

            if (brandErrors.Count > 0)
            {
                ShowErrors("请先到发现页重新扫描并加入主机，或在高级设置中补品牌", brandErrors);
                return;
            }

            // 3. 操作系统与 ISO（存在性）。
            var os = OsCombo.Text.Trim();
            if (os.Length == 0)
            {
                Growl.Warning("请选择操作系统（kylin / windows）。");
                return;
            }

            var iso = IsoBox.Text.Trim();
            if (iso.Length == 0 || !File.Exists(iso))
            {
                StatusText.Text = "请选择存在的 ISO 文件。";
                Growl.Warning("请选择存在的 ISO 文件。");
                return;
            }

            // 4. 共享地址推导（仅读取网卡，无副作用）：以首台主机 IP 与本机以太网网卡为准。
            var firstIp = hosts[0].Ip?.Trim() ?? string.Empty;
            var choice = PlanAutoFill.SelectShareAddress(firstIp, LocalIpConfig.ReadAdapters());
            if (string.IsNullOrWhiteSpace(choice.Ip))
            {
                var reason = string.IsNullOrWhiteSpace(choice.Reason)
                    ? "未找到可用的以太网网卡；请在高级设置手填 share.unc"
                    : choice.Reason;
                ShowErrors("无法推导共享地址", new[] { reason });
                return;
            }

            if (choice.UsedFallback)
            {
                AppLogger.Warn("share 地址推导回退：" + choice.Reason);
                Growl.Warning(choice.Reason);
            }

            if (hosts.Count > 1
                && hosts.Skip(1).Any(h => !PlanAutoFill.IsSameSubnet(firstIp, h.Ip?.Trim() ?? string.Empty, 24)))
            {
                const string multiSubnetWarning = "多台主机不在同一 /24 网段，share.unc 仅按首台主机推导；其他网段主机可能无法挂载共享。";
                AppLogger.Warn(multiSubnetWarning);
                Growl.Warning(multiSubnetWarning);
            }

            // 5. 读取凭据并合并主机条目（只在内存，不落盘）；口令框留空保留已存口令。
            var svc = new CredentialsFileService();
            var credPath = state.ResolveCredentialsPath();
            CredentialsDocument doc;
            try
            {
                doc = File.Exists(credPath)
                    ? svc.Load(credPath)
                    : new CredentialsDocument
                    {
                        Share = new CredentialEntry(),
                        System = new SystemCredential(),
                    };
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or InvalidDataException or JsonException)
            {
                StatusText.Text = "凭据文件读取失败，详情见日志。";
                AppLogger.Warn($"凭据文件读取失败：{LogRedactor.Redact(ex.Message)}");
                Growl.Error("凭据文件读取失败，详情见日志。");
                return;
            }

            var bmcUserInput = BmcUserBox.Text.Trim();
            var bmcPassInput = BmcPassBox.Password;
            var hostCredErrors = new List<string>();
            for (var i = 0; i < hosts.Count; i++)
            {
                var ip = hosts[i].Ip?.Trim() ?? string.Empty;
                doc.Hosts.TryGetValue(ip, out var existing);
                var user = bmcUserInput.Length > 0 ? bmcUserInput : (existing?.User?.Trim() ?? string.Empty);
                if (user.Length == 0 || (bmcPassInput.Length == 0 && existing?.HasPass != true))
                {
                    hostCredErrors.Add($"第 {i + 1} 条主机（{ip}）：请填写 BMC 账号和口令");
                    continue;
                }

                if (existing is null)
                {
                    existing = new CredentialEntry();
                    doc.Hosts[ip] = existing;
                }

                existing.User = user;
                if (bmcPassInput.Length > 0)
                {
                    existing.Pass = bmcPassInput;
                }
            }

            if (hostCredErrors.Count > 0)
            {
                ShowErrors("主机凭据校验未通过", hostCredErrors);
                return;
            }

            // 5b. 系统凭据：在任何系统副作用（硬链接/建目录/建号/落盘）之前完成校验与合并。
            var sysPwdInput = SysPasswordBox.Password;
            if (sysPwdInput.Length == 0 && (doc.System?.HasSysPassword != true || doc.System?.HasRootPassword != true))
            {
                ShowErrors("系统凭据校验未通过", new[] { "请填写系统口令" });
                return;
            }

            var sysUserInput = SysUserBox.Text.Trim();
            var storedSysUser = doc.System?.SysUser?.Trim() ?? string.Empty;
            var sysUser = sysUserInput.Length > 0
                ? sysUserInput
                : (storedSysUser.Length > 0 ? storedSysUser : PlanAutoFill.DefaultSysUser);
            doc.System ??= new SystemCredential();
            doc.System.SysUser = sysUser;
            if (sysPwdInput.Length > 0)
            {
                doc.System.SysPassword = sysPwdInput;
                doc.System.RootPassword = sysPwdInput;
            }

            // 5c. 无副作用预校验：已有 share 凭据直接校验整份 doc；缺失时用占位 share 校验 system 部分。
            var shareReady = doc.Share is not null
                && !string.IsNullOrWhiteSpace(doc.Share.User)
                && doc.Share.HasPass;
            var preCheckErrors = shareReady
                ? svc.ValidateForPrepare(doc, os)
                : svc.ValidateForPrepare(
                    new CredentialsDocument
                    {
                        Share = new CredentialEntry { User = "share", Pass = "placeholder", HasPass = true },
                        System = doc.System,
                    },
                    os);
            if (preCheckErrors.Count > 0)
            {
                ShowErrors("凭据校验未通过", preCheckErrors);
                return;
            }

            // ===== 阶段 B：有副作用的步骤（全部校验通过后才执行） =====

            // 6. 共享工作区：共享根 + 同卷硬链接 ISO（跨卷不复制大文件，失败直接阻断并指引高级设置）。
            var preparer = new ShareWorkspacePreparer();
            var ws = await Task.Run(() => preparer.Prepare(iso));
            if (!ws.Success)
            {
                ShowErrors("共享目录准备失败", new[] { ws.Message });
                return;
            }

            // 6b. 复用已存 share 凭据时，该账号（可能是域账号或非 osdeploy 本地账号）也要对共享根有读权限；
            //     新建账号的授权在 Ensure 内部完成，此处只在 shareReady 时补授。
            if (shareReady)
            {
                var storedShareUser = doc.Share!.User ?? string.Empty;
                var grantProvisioner = new ShareAccountProvisioner(ws.ShareRoot);
                var (granted, grantMessage) = await Task.Run(() =>
                {
                    var ok = grantProvisioner.TryGrantRead(storedShareUser, out var msg);
                    return (ok, msg);
                });
                if (!granted)
                {
                    ShowErrors("共享目录授权失败", new[] { grantMessage });
                    return;
                }
            }

            // 7. 输出目录：%LOCALAPPDATA%\AotoDevOpsGui\outputs\run-yyyyMMdd-HHmmss（重名递增后缀）。
            var baseOut = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "AotoDevOpsGui",
                "outputs");
            string? outputDir = null;
            Exception? outputDirError = null;
            await Task.Run(() =>
            {
                for (var i = 0; i < 1000; i++)
                {
                    var candidate = Path.Combine(baseOut, PlanAutoFill.DeriveRunFolderName(DateTime.Now, i));
                    if (Directory.Exists(candidate))
                    {
                        continue;
                    }

                    try
                    {
                        Directory.CreateDirectory(candidate);
                        outputDir = candidate;
                        break;
                    }
                    catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or ArgumentException or NotSupportedException)
                    {
                        outputDirError = ex;
                        break;
                    }
                }
            });

            if (outputDir is null)
            {
                if (outputDirError is not null)
                {
                    StatusText.Text = "创建输出目录失败，详情见日志。";
                    AppLogger.Warn($"创建输出目录失败：{LogRedactor.Redact(outputDirError.Message)}");
                    Growl.Error("创建输出目录失败，详情见日志。");
                }
                else
                {
                    ShowErrors("输出目录不可用", new[] { $"无法在 {baseOut} 下创建新的输出目录。" });
                }

                return;
            }

            // 8. 共享账号：缺失时创建本机账号；成功后立即把含 share 凭据的 doc 落盘，避免孤儿账号。
            var credentialsSaved = false;
            if (!shareReady)
            {
                var shareRoot = ws.ShareRoot;
                var provisioner = new ShareAccountProvisioner(shareRoot);
                var outcome = await Task.Run(() => provisioner.Ensure(credentialsHasShare: false));
                if (!outcome.Success)
                {
                    ShowErrors("共享账号准备失败", new[] { outcome.Message });
                    return;
                }

                doc.Share ??= new CredentialEntry();
                doc.Share.User = outcome.User;
                doc.Share.Pass = outcome.NewPassword;

                try
                {
                    await Task.Run(() => svc.Save(credPath, doc));
                    credentialsSaved = true;
                }
                catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or InvalidDataException or CryptographicException or JsonException)
                {
                    StatusText.Text = "共享账号已创建，但凭据文件保存失败，详情见日志。";
                    AppLogger.Warn($"共享账号创建后保存凭据失败：{LogRedactor.Redact(ex.Message)}");
                    Growl.Error("共享账号已创建，但凭据文件保存失败；请检查凭据文件权限后重试，或在“高级设置→编辑凭据…”里填写 share 段。");
                    return;
                }
            }

            // 9. 最终凭据校验（Ensure 后 share 已齐备）。
            var credErrors = svc.ValidateForPrepare(doc, os);
            if (credErrors.Count > 0)
            {
                ShowErrors("凭据校验未通过", credErrors);
                return;
            }

            // 10. 覆盖 profile 的 share 字段并回写高级设置控件（不写 settings，设置只在 prepare 成功后写回）。
            var profile = CollectProfile();
            profile.SharePath = ws.ShareRoot;
            profile.ShareUnc = PlanAutoFill.BuildShareUnc(choice.Ip);
            profile.ShareCredentialRef = "share";
            SharePathBox.Text = profile.SharePath;
            ShareUncBox.Text = profile.ShareUnc;
            ShareCredentialRefBox.Text = profile.ShareCredentialRef;
            OutputDirBox.Text = outputDir;

            // 11. 落盘 hosts.csv / deploy.json / credentials.json（无 Ensure 分支时在此保存凭据）。
            var hostsPath = state.ResolveHostsCsvPath();
            var profilePath = state.ResolveDeployProfilePath();
            try
            {
                state.HostsCsv.Save(hostsPath, hosts);
                _hostsDirty = false;
                _profileService.Save(profilePath, profile);
                if (!credentialsSaved)
                {
                    svc.Save(credPath, doc);
                }

                _profile = profile;
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or InvalidDataException or CryptographicException or JsonException)
            {
                StatusText.Text = "保存配置/凭据失败，详情见日志。";
                AppLogger.Warn($"生成计划前保存配置/凭据失败：{LogRedactor.Redact(ex.Message)}");
                Growl.Error("保存配置/凭据失败，详情见日志。");
                return;
            }

            // 12. 调用 prepare：ISO 用共享根下的链接路径，凭据文件必传；busy 已在入口获取，此处不再重复 TryBegin。
            var generated = await RunPrepareAsync(
                client,
                os,
                ws.EffectiveIsoPath,
                hostsPath,
                outputDir,
                profilePath,
                credPath,
                TemplateCombo.Text.Trim(),
                acquireBusy: false);

            // 13. 成功后写回设置并清空口令框（失败/取消时不把新目录持久化为当前设置）。
            if (generated)
            {
                state.Settings.OutputDirectory = outputDir;
                state.Settings.LastOutputDir = outputDir;
                state.Settings.CredentialsFile = credPath;
                state.SaveSettings();
                BmcPassBox.Password = string.Empty;
                SysPasswordBox.Password = string.Empty;
            }
        }
        finally
        {
            SetBusy(false);
            _cts?.Dispose();
            _cts = null;
            state.Busy.End();
        }
    }

    /// <summary>
    /// 调用 prepare 并统一处理成功/失败/取消/超时；返回是否成功生成计划。
    /// <paramref name="acquireBusy"/> 为 true 时由本方法获取并释放全局 busy（高级分支，保持原有调用时机）；
    /// 为 false 时调用方已持有 busy（精简分支入口已原子抢占），本方法不再重复 TryBegin。
    /// </summary>
    private async Task<bool> RunPrepareAsync(
        BatchCliClient client,
        string os,
        string iso,
        string hostsPath,
        string outputDir,
        string profilePath,
        string? credentialsArg,
        string template,
        bool acquireBusy = true)
    {
        if (_state is null)
        {
            return false;
        }

        if (acquireBusy && !_state.Busy.TryBegin())
        {
            Growl.Warning("其他任务正在进行（执行 / 清理 / BMC 账号），请稍后再试。");
            return false;
        }

        try
        {
            SetBusy(true);
            _cts ??= new CancellationTokenSource();
            StatusText.Text = "正在生成计划（Windows 镜像校验可能耗时数分钟）…";

            var result = await client.PrepareAsync(
                os,
                iso,
                hostsPath,
                outputDir,
                profilePath,
                credentialsArg,
                options: null,
                ct: _cts.Token,
                template: template);

            if (result.Canceled)
            {
                StatusText.Text = "已取消。计划可能已生成，请检查输出目录后再决定是否重试。";
                AppLogger.Warn(StatusText.Text);
                Growl.Warning("已取消；计划可能已生成。");
                return false;
            }

            if (result.TimedOut)
            {
                StatusText.Text = "生成计划超时，详情见日志。";
                AppLogger.Warn(StatusText.Text);
                Growl.Error("生成计划超时，详情见日志。");
                return false;
            }

            if (result.ExitCode != 0)
            {
                var detail = LogRedactor.Redact(result.StdErr).Trim();
                StatusText.Text = $"生成计划失败（退出码 {result.ExitCode}）：{detail}";
                AppLogger.Warn(StatusText.Text);
                Growl.Error("生成计划失败，详情见日志。");
                return false;
            }

            var prepared = JsonResultParser.Parse<PrepareResult>(result.StdOut);
            var planPath = prepared.PlanPath?.Trim() ?? string.Empty;
            if (planPath.Length == 0)
            {
                StatusText.Text = "计划已生成，但未返回 planPath，请手动检查输出目录。";
                AppLogger.Warn(StatusText.Text);
                Growl.Warning("计划已生成，但未返回 planPath。");
                return false;
            }

            _state.MarkPlanFresh(planPath);
            _state.Settings.LastPlanPath = planPath;
            _state.Settings.LastOutputDir = outputDir;
            _state.SaveSettings();
            StatusText.Text = $"计划已生成：{planPath}（主机 {prepared.Hosts}，允许 {prepared.Allowed}）";
            AppLogger.Info(StatusText.Text);
            Growl.Success("计划已生成。");
            PlanGenerated?.Invoke(this, EventArgs.Empty);
            return true;
        }
        catch (CliValidationException ex)
        {
            StatusText.Text = $"prepare 参数校验失败：{LogRedactor.Redact(ex.Message)}";
            AppLogger.Warn(StatusText.Text);
            Growl.Error("prepare 参数校验失败，详情见日志。");
            return false;
        }
        catch (CliCommandException ex)
        {
            StatusText.Text = $"生成计划失败（退出码 {ex.ExitCode}）：{LogRedactor.Redact(ex.Message)}";
            AppLogger.Warn(StatusText.Text);
            Growl.Error("生成计划失败，详情见日志。");
            return false;
        }
        catch (CliResultParseException ex)
        {
            StatusText.Text = $"计划输出解析失败：{LogRedactor.Redact(ex.Message)}";
            AppLogger.Warn(StatusText.Text);
            Growl.Error("计划输出解析失败，详情见日志。");
            return false;
        }
        catch (OperationCanceledException)
        {
            StatusText.Text = "已取消。计划可能已生成，请检查输出目录后再决定是否重试。";
            AppLogger.Warn(StatusText.Text);
            Growl.Warning("已取消；计划可能已生成。");
            return false;
        }
        catch (Exception ex)
        {
            StatusText.Text = $"生成计划失败：{LogRedactor.Redact(ex.Message)}";
            AppLogger.Warn(StatusText.Text);
            Growl.Error("生成计划失败，详情见日志。");
            return false;
        }
        finally
        {
            SetBusy(false);
            _cts?.Dispose();
            _cts = null;
            if (acquireBusy)
            {
                _state?.Busy.End();
            }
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
