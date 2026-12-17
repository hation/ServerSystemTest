using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using H3CConfigGui.Core;
using Microsoft.Win32;
using ServerTools.Gui.Core;
using ServerTools.Gui.Core.Ps;
using ServerTools.Gui.Core.Session;
using ServerTools.Gui.Wpf;

namespace H3CConfigGui;

/// <summary>
/// 配置页：顶部展示登录时 Preview 得到的设备信息，正文为 BIOS/网络/协议/账号四类表格。
/// 打开时用 Preview 行 + <see cref="ConfigStateStore"/> 上次值回填（只回填，不写机器）；
/// 关闭时把当前填写与勾选写回配置状态（账号密码由 Store 加密落盘）。
/// 操作栏提供 Excel 导入/导出/模板、预演、一键设置（先快照）、还原、扫描找回与日志。
/// </summary>
public partial class ConfigWindow : HandyControl.Controls.Window
{
    private readonly ConfigStateStore _stateStore =
        new(Path.Combine(ScriptPaths.AppDataDir, "config-state.json"));

    private ConfigState _baseline = new();
    private ConfigPageModel _model = new();
    private bool _stateReady;
    private bool _busy;
    private string _lastSerial = "";
    private string _lastPreviewedSignature = "";
    private bool _previewed;
    private readonly StringBuilder _sessionLog = new();

    /// <summary>登录传入的连接上下文（含连接参数与 Preview 结果）。</summary>
    public ConnectionContext Context { get; }

    public ConfigWindow(ConnectionContext context)
    {
        InitializeComponent();
        // 按主屏工作区收敛首选尺寸：避免 1080p@125% 下窗口被顶出屏幕、标题栏不可见
        var workArea = SystemParameters.WorkArea;
        var fit = WindowSizing.Fit(Width, Height, workArea.Width, workArea.Height,
            WindowSizing.DefaultMargin, MinWidth, MinHeight);
        Width = fit.Width;
        Height = fit.Height;
        Context = context;
        // 会话层诊断（冷启动失败 / 降级 / 重启重放）落到本页日志；窗口激活即接管，配置页是运行期唯一活跃窗口。
        // 必须挂 Dispatcher 版（AppendLogFromWorker）：诊断可能来自 launcher stderr 泵等后台线程，
        // 直接 AppendLog 会与 UI 线程的 Clear/ToString 争用同一个 StringBuilder
        Activated += (_, _) => PsExecutorHost.DiagnosticSink = AppendLogFromWorker;

        var server = context.Preview.Server;
        _lastSerial = server.SerialNumber ?? "";
        AddressText.Text = context.BaseUrl;
        UserText.Text = context.User;
        SerialText.Text = string.IsNullOrEmpty(server.SerialNumber) ? "未知" : server.SerialNumber;
        ModelText.Text = string.IsNullOrEmpty(server.Model) ? "未知" : server.Model;
        BiosText.Text = string.IsNullOrEmpty(server.BiosVersion) ? "未知" : server.BiosVersion;
    }

    /// <summary>读取上次配置状态并按当前 Preview 建行，随后绑定到四类表格。</summary>
    private void OnLoaded(object sender, RoutedEventArgs e)
    {
        _baseline = _stateStore.Load();
        _model = ConfigPageModel.Build(Context.Preview, _baseline);
        DataContext = _model;
        _stateReady = true;
    }

    /// <summary>关闭窗口或切换 Tab 时保存上次填写的目标值/勾选/账号信息/是否重启。</summary>
    private void SaveState()
    {
        try
        {
            _stateStore.Save(ConfigPageModel.ToState(_model, _baseline));
        }
        catch (Exception ex)
        {
            // 覆盖 DPAPI（CryptographicException / PlatformNotSupportedException）与 IO/权限失败，
            // 避免保存失败导致关窗或切页崩溃；仍然提示用户状态可能未保存。
            MessageBox.Show(this, "保存配置状态失败：" + ex.Message, "提示",
                MessageBoxButton.OK, MessageBoxImage.Warning);
        }
    }

    /// <summary>切换 Tab 即保存；初始化阶段的首次 SelectionChanged 尚未加载模型，跳过。</summary>
    private void ConfigTabs_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (!_stateReady || !ReferenceEquals(e.Source, ConfigTabs)) { return; }
        SaveState();
    }

    protected override void OnClosing(CancelEventArgs e)
    {
        base.OnClosing(e);
        SaveState();
    }

    // ---------------- 账号表 ----------------

    private void AddAccount_Click(object sender, RoutedEventArgs e)
    {
        var row = ConfigPageModel.NewAccount();
        _model.Accounts.Add(row);
        AccountGrid.SelectedItem = row;
        AccountGrid.ScrollIntoView(row);
    }

    private void RemoveAccount_Click(object sender, RoutedEventArgs e)
    {
        if (AccountGrid.SelectedItem is ConfigPageRow row) { _model.Accounts.Remove(row); }
    }

    private void PasswordBox_Loaded(object sender, RoutedEventArgs e)
    {
        if (sender is PasswordBox box && box.DataContext is ConfigPageRow row)
        {
            box.Password = row.Password;
        }
    }

    private void PasswordBox_PasswordChanged(object sender, RoutedEventArgs e)
    {
        if (sender is PasswordBox box && box.DataContext is ConfigPageRow row)
        {
            row.Password = box.Password;
        }
    }

    // ---------------- Excel 导入 / 导出 / 模板 ----------------

    private void ImportExcel_Click(object sender, RoutedEventArgs e)
    {
        if (_busy) { return; }

        var dialog = new OpenFileDialog
        {
            Title = "导入 Excel 配置",
            Filter = "Excel 工作簿 (*.xlsx)|*.xlsx|所有文件 (*.*)|*.*",
            CheckFileExists = true,
        };
        if (!string.IsNullOrEmpty(_baseline.LastExcelPath) && File.Exists(_baseline.LastExcelPath))
        {
            dialog.InitialDirectory = Path.GetDirectoryName(_baseline.LastExcelPath);
        }
        if (dialog.ShowDialog(this) != true) { return; }

        ExcelImportResult result;
        try
        {
            result = new ExcelConfigService().Import(dialog.FileName, ConfigPageModel.BuildCatalog(Context.Preview));
        }
        catch (Exception ex)
        {
            MessageBox.Show(this, "导入失败：" + LogRedactor.RedactLine(ex.Message), "导入 Excel",
                MessageBoxButton.OK, MessageBoxImage.Error);
            return;
        }

        if (result.Errors.Count > 0)
        {
            var lines = result.Errors.Take(30).Select(err => err.Message).ToList();
            if (result.Errors.Count > lines.Count)
            {
                lines.Add($"……共 {result.Errors.Count} 条错误，仅显示前 {lines.Count} 条");
            }
            MessageBox.Show(this,
                "导入存在错误，未应用任何修改：" + Environment.NewLine + string.Join(Environment.NewLine, lines),
                "导入 Excel", MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }

        _model.ApplyImported(result.Rows);
        _baseline.LastExcelPath = dialog.FileName;
        AppendLog($"已导入 Excel：{dialog.FileName}（{result.Rows.Count} 行）");
        var hasAccountRows = result.Rows.Any(r => string.Equals(r.Type, "account", StringComparison.OrdinalIgnoreCase));
        var importMessage = $"已导入并回填 {result.Rows.Count} 行，请核对后预演。";
        if (hasAccountRows)
        {
            importMessage += Environment.NewLine + Environment.NewLine + "该文件含账号明文密码，请妥善保管。";
        }
        MessageBox.Show(this, importMessage, "导入 Excel", MessageBoxButton.OK,
            hasAccountRows ? MessageBoxImage.Warning : MessageBoxImage.Information);
        SetStatus($"已导入 {result.Rows.Count} 行；目标值/勾选已按 Excel 覆盖。", false);
    }

    private void ExportExcel_Click(object sender, RoutedEventArgs e)
    {
        if (_busy) { return; }

        var choice = MessageBox.Show(this,
            "选择导出内容：" + Environment.NewLine +
            "「是」= 仅导出本次修改项（已勾选且有目标值）；该文件含账号明文密码，请妥善保管" + Environment.NewLine +
            "「否」= 导出本次修改项 + 完整当前配置；本次修改项含账号明文密码，完整当前配置不含密码，请妥善保管",
            "导出 Excel", MessageBoxButton.YesNoCancel, MessageBoxImage.Question);
        if (choice == MessageBoxResult.Cancel) { return; }

        var dialog = new SaveFileDialog
        {
            Title = "导出 Excel 配置",
            Filter = "Excel 工作簿 (*.xlsx)|*.xlsx",
            FileName = $"h3c-config-{DateTime.Now:yyyyMMdd-HHmmss}.xlsx",
            OverwritePrompt = true,
        };
        if (dialog.ShowDialog(this) != true) { return; }

        try
        {
            var service = new ExcelConfigService();
            if (choice == MessageBoxResult.Yes)
            {
                service.ExportModified(dialog.FileName, BuildModifiedRows());
            }
            else
            {
                service.ExportFull(dialog.FileName, BuildModifiedRows(), BuildFullRows(Context.Preview));
            }
            AppendLog($"已导出 Excel：{dialog.FileName}");
            MessageBox.Show(this, "导出成功：" + dialog.FileName, "导出 Excel",
                MessageBoxButton.OK, MessageBoxImage.Information);
        }
        catch (Exception ex)
        {
            MessageBox.Show(this, "导出失败：" + LogRedactor.RedactLine(ex.Message), "导出 Excel",
                MessageBoxButton.OK, MessageBoxImage.Error);
        }
    }

    private void DownloadTemplate_Click(object sender, RoutedEventArgs e)
    {
        if (_busy) { return; }

        var dialog = new SaveFileDialog
        {
            Title = "下载配置模板",
            Filter = "Excel 工作簿 (*.xlsx)|*.xlsx",
            FileName = "h3c-config-template.xlsx",
            OverwritePrompt = true,
        };
        if (dialog.ShowDialog(this) != true) { return; }

        try
        {
            new ExcelConfigService().WriteTemplate(dialog.FileName, ConfigPageModel.BuildCatalog(Context.Preview));
            AppendLog($"已下载模板：{dialog.FileName}");
            MessageBox.Show(this, "模板已保存：" + dialog.FileName, "下载模板",
                MessageBoxButton.OK, MessageBoxImage.Information);
        }
        catch (Exception ex)
        {
            MessageBox.Show(this, "下载模板失败：" + LogRedactor.RedactLine(ex.Message), "下载模板",
                MessageBoxButton.OK, MessageBoxImage.Error);
        }
    }

    // ---------------- 预演 ----------------

    private async void Preview_Click(object sender, RoutedEventArgs e)
    {
        if (_busy) { return; }
        if (!EnsureScript(ScriptPaths.ConfigScript)) { return; }

        // 预演结果只对当次配置与地址有效；失败/例外后门禁保持关闭。
        _previewed = false;
        _lastPreviewedSignature = "";

        SetBusy(true);
        SetStatus("正在预演（只读，不写机器）…", false);
        var configPath = "";
        try
        {
            var outDir = NewTempDir("config-preview");
            var signature = ConfigRequestBuilder.Build(_model);
            configPath = WriteConfigFile(signature);
            var psArgs = ConfigArgsBuilder.Preview(Context.BaseUrl, Context.User, Context.Pass, configPath, outDir);
            WriteCmdLog(ScriptPaths.ConfigScript, psArgs.ToCommandLine());
            // 预演是只读动作：timeoutMs=0 交给执行器默认超时（120s），冷启动失败自动降级为一次性进程
            await RunScriptAsync(PsActionRequest.ForSession(PsVerbs.BiosPreview, psArgs.ToJsonArgs(), timeoutMs: 0)
                .WithProcessTarget(ScriptPaths.ConfigScript, psArgs));

            var result = ConfigResultParser.Parse(Path.Combine(outDir, "result.json"));
            if (!result.Success)
            {
                ShowFailure("预演失败", result);
                return;
            }

            _lastPreviewedSignature = signature;
            _previewed = true;
            AppendLog($"预演完成：{result.Rows.Count} 行");
            SetStatus("预演完成，请查看判定后决定是否一键设置。", false);
            PreviewDialog.Show(this, result);
        }
        catch (Exception ex)
        {
            SetStatus("预演失败：" + LogRedactor.RedactLine(ex.Message), true);
            ShowError("预演失败", ex.Message);
        }
        finally
        {
            TryDelete(configPath);
            SetBusy(false);
        }
    }

    // ---------------- 一键设置（先快照） ----------------

    private async void Apply_Click(object sender, RoutedEventArgs e)
    {
        if (_busy) { return; }
        if (!EnsureScript(ScriptPaths.ConfigScript) || !EnsureScript(ScriptPaths.SnapshotScript)) { return; }

        var signature = ConfigRequestBuilder.Build(_model);
        if (!_previewed || !string.Equals(signature, _lastPreviewedSignature, StringComparison.Ordinal))
        {
            MessageBox.Show(this, "配置已变更或尚未预演，请先预演确认判定后再一键设置。",
                "一键设置", MessageBoxButton.OK, MessageBoxImage.Warning);
            SetStatus("配置已变更或尚未预演，请先预演。", true);
            return;
        }

        var confirm = MessageBox.Show(this,
            "将先创建 BIOS 快照备份，再按当前页面勾选执行写入（重启=" +
            (_model.Reboot ? "是" : "否") + "）。是否继续？",
            "一键设置", MessageBoxButton.YesNo, MessageBoxImage.Warning);
        if (confirm != MessageBoxResult.Yes) { return; }

        SetBusy(true);
        var configPath = "";
        try
        {
            SetStatus("第一步：正在创建快照备份…", false);
            var snapshotPath = await CreateSnapshotAsync();
            if (string.IsNullOrWhiteSpace(snapshotPath))
            {
                SetStatus("快照失败，已中止（未写入任何配置）。", true);
                return;
            }

            SetStatus("第二步：正在写入配置…", false);
            var outDir = NewTempDir("config-apply");
            configPath = WriteConfigFile(signature);
            var psArgs = ConfigArgsBuilder.Apply(Context.BaseUrl, Context.User, Context.Pass,
                configPath, snapshotPath, outDir, _model.Reboot);
            WriteCmdLog(ScriptPaths.ConfigScript, psArgs.ToCommandLine());
            // 写动作超时按是否会重启区分：含重启轮询最长等 30 分钟（会话硬上限），不重启 5 分钟
            var applyTimeoutMs = _model.Reboot ? 1_800_000 : 300_000;
            await RunScriptAsync(PsActionRequest.ForSession(PsVerbs.BiosApply, psArgs.ToJsonArgs(), applyTimeoutMs)
                .WithProcessTarget(ScriptPaths.ConfigScript, psArgs));

            var result = ConfigResultParser.Parse(Path.Combine(outDir, "result.json"));
            if (!result.Success)
            {
                ShowFailure("一键设置失败", result);
                return;
            }

            if (result.DhcpSwitch != null && !string.IsNullOrEmpty(result.DhcpSwitch.SerialNumber))
            {
                _lastSerial = result.DhcpSwitch.SerialNumber;
                SerialText.Text = _lastSerial;
            }

            var summary = BuildResultSummary("一键设置完成", result);
            if (result.DhcpSwitch != null) { summary += Environment.NewLine + Environment.NewLine + DhcpHint(result.DhcpSwitch); }
            MessageBox.Show(this, summary, "一键设置", MessageBoxButton.OK,
                result.Warnings.Count > 0 || result.DhcpSwitch != null ? MessageBoxImage.Warning : MessageBoxImage.Information);
            SetStatus("一键设置完成。", false);
        }
        catch (Exception ex)
        {
            SetStatus("一键设置失败：" + LogRedactor.RedactLine(ex.Message), true);
            ShowError("一键设置失败", ex.Message);
        }
        finally
        {
            TryDelete(configPath);
            SetBusy(false);
        }
    }

    // ---------------- 还原（先快照兜底） ----------------

    private async void Restore_Click(object sender, RoutedEventArgs e)
    {
        if (_busy) { return; }
        if (!EnsureScript(ScriptPaths.SnapshotScript)) { return; }

        var dialog = new OpenFileDialog
        {
            Title = "选择要还原的快照 JSON",
            Filter = "快照 JSON (*.json)|*.json|所有文件 (*.*)|*.*",
            CheckFileExists = true,
            InitialDirectory = Directory.Exists(ScriptPaths.BackupRoot) ? ScriptPaths.BackupRoot : "",
        };
        if (dialog.ShowDialog(this) != true) { return; }

        var confirm = MessageBox.Show(this,
            "还原会回写设备当前的 BIOS/Settings 差异（网络来源与协议不在本次还原范围；账号是否还原在下一步选择），且不可逆。" + Environment.NewLine +
            "执行前会先创建当前快照作为兜底。是否继续？",
            "还原确认", MessageBoxButton.YesNo, MessageBoxImage.Warning);
        if (confirm != MessageBoxResult.Yes) { return; }

        var includeAccounts = MessageBox.Show(this,
            "是否同时还原账号角色与启用状态（会改动账号权限）？" + Environment.NewLine + Environment.NewLine +
            "选择「否」= 仅还原 BIOS/Settings 差异，不触碰账号。",
            "还原账号选项", MessageBoxButton.YesNo, MessageBoxImage.Question,
            MessageBoxResult.No) == MessageBoxResult.Yes;
        if (includeAccounts)
        {
            var accountConfirm = MessageBox.Show(this,
                "将改写账号角色/启用状态，且不可撤销（不恢复原密码）。是否继续还原？",
                "还原账号二次确认", MessageBoxButton.YesNo, MessageBoxImage.Warning,
                MessageBoxResult.No);
            if (accountConfirm != MessageBoxResult.Yes)
            {
                SetStatus("已取消还原（未写入任何配置）。", false);
                return;
            }
        }

        SetBusy(true);
        try
        {
            SetStatus("第一步：正在创建当前快照兜底…", false);
            if (string.IsNullOrWhiteSpace(await CreateSnapshotAsync()))
            {
                SetStatus("兜底快照失败，已中止还原。", true);
                return;
            }

            SetStatus("第二步：正在还原…", false);
            var outDir = NewTempDir("config-restore");
            var psArgs = ConfigArgsBuilder.Restore(Context.BaseUrl, Context.User, Context.Pass,
                dialog.FileName, outDir, includeAccounts: includeAccounts, allowIrreversible: includeAccounts);
            WriteCmdLog(ScriptPaths.SnapshotScript, psArgs.ToCommandLine());
            // 还原是写动作：单次写入 + 回读校验，给 10 分钟
            await RunScriptAsync(PsActionRequest.ForSession(PsVerbs.SnapshotRestore, psArgs.ToJsonArgs(), 600_000)
                .WithProcessTarget(ScriptPaths.SnapshotScript, psArgs));

            var result = ConfigResultParser.Parse(Path.Combine(outDir, "result.json"));
            if (!result.Success)
            {
                ShowFailure("还原失败", result);
                return;
            }

            MessageBox.Show(this, BuildResultSummary("还原完成", result), "还原",
                MessageBoxButton.OK, result.Warnings.Count > 0 ? MessageBoxImage.Warning : MessageBoxImage.Information);
            SetStatus("还原完成。", false);
        }
        catch (Exception ex)
        {
            SetStatus("还原失败：" + LogRedactor.RedactLine(ex.Message), true);
            ShowError("还原失败", ex.Message);
        }
        finally
        {
            SetBusy(false);
        }
    }

    // ---------------- 扫描找回 ----------------

    private void Rescan_Click(object sender, RoutedEventArgs e)
    {
        if (_busy) { return; }
        if (!EnsureScript(ScriptPaths.DiscoverScript)) { return; }

        // 扫描找回：账号取当前登录账号；口令交由脚本侧会话缓存复用（Config 不弹口令框）。回填用户原始输入。
        var dialog = ScanRangeDialog.Show(this, new ScanRangeDialogOptions
        {
            User = Context.User,
            Password = null,
            Ranges = _baseline.LastScanRanges ?? new List<string>(),
            ShowPasswordBox = false,
            ShowTimeoutBox = false,
            AllowCancelRunning = false,
            ShowLoginButtonColumn = true,
            Service = new ConfigDiscoverScanService(),
        });
        _baseline.LastScanRanges = ScanRangeParser.SplitRaw(dialog.RawRangesText).ToList();

        var candidates = dialog.Candidates ?? Array.Empty<DiscoverCandidate>();
        var serial = FirstNonEmpty(_lastSerial, Context.Preview.Server.SerialNumber);
        AppendLog($"扫描找回：候选 {candidates.Count} 台，目标序列号 {(serial.Length == 0 ? "未知" : serial)}");

        if (candidates.Count == 0)
        {
            MessageBox.Show(this, "扫描未发现候选设备；请检查网段与网络后重试。", "扫描找回",
                MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }

        // 先按序列号匹配；无 SN 命中时回退为用户在扫描对话框中手选的候选。
        var match = serial.Length == 0
            ? null
            : candidates.FirstOrDefault(c =>
                !string.IsNullOrEmpty(c.Serial) && string.Equals(c.Serial, serial, StringComparison.OrdinalIgnoreCase));

        // 候选 base 带 scheme（https://<ip>）：地址/状态/剪贴板只放裸地址 host[:port]；无值仍回退手选候选
        var newBase = HostNormalizer.Normalize(match?.Base);
        if (newBase.Length == 0) { newBase = HostNormalizer.Normalize(dialog.SelectedBase); }
        if (newBase.Length == 0)
        {
            ShowCandidates(candidates,
                serial.Length == 0
                    ? "当前会话没有可用的序列号（登录 Preview 与执行结果均未返回）"
                    : $"未找到序列号 {serial} 的候选设备");
            return;
        }

        var matchedBySerial = match != null;
        var matchedSerial = match?.Serial ?? "";
        Context.BaseUrl = newBase;
        _baseline.LastHost = newBase;
        AddressText.Text = newBase;
        _previewed = false;
        _lastPreviewedSignature = "";
        SaveState();

        try { Clipboard.SetText(newBase); }
        catch (Exception ex) { AppendLog("复制地址到剪贴板失败：" + LogRedactor.RedactLine(ex.Message)); }

        var detail = matchedBySerial
            ? $"序列号：{matchedSerial}（按序列号匹配）"
            : $"序列号：{FirstNonEmpty(matchedSerial, serial, "未知")}（按手动选择）";
        MessageBox.Show(this,
            $"已找到目标设备：{newBase}" + Environment.NewLine +
            detail + Environment.NewLine + Environment.NewLine +
            "地址已更新并复制到剪贴板；请回到登录页使用该地址重新连接。",
            "扫描找回", MessageBoxButton.OK, MessageBoxImage.Information);
        SetStatus($"已定位设备：{newBase}（地址已复制，Context 已更新）。", false);
    }

    // ---------------- DHCP 发现 ----------------

    private void DhcpDiscover_Click(object sender, RoutedEventArgs e) => DhcpDiscover();

    private void DhcpDiscover()
    {
        if (_busy) { return; }
        var resPath = DhcpReservationStore.DefaultPath();
        var options = new DhcpDiscoverDialogOptions
        {
            Service = new ConfigDhcpDiscoverService(Path.GetDirectoryName(ScriptPaths.ConfigScript)!),
            User = Context.User,
            Password = Context.Pass,       // 会话口令（内存传递；当前脚本侧不消费，见 ledger Task10 Important2）
            ShowPasswordBox = false,
            Reservations = DhcpReservationStore.Load(resPath),
            ReservationsPath = resPath,
            EnableBatchButtons = true,
            EnableAddToHostsCsv = false,
            BatchService = new ConfigBatchMutationService(ScriptPaths.ConfigScript, ScriptPaths.SnapshotScript,
                Path.Combine(Path.GetTempPath(), "h3c-bios-batch")),
        };
        var dlg = DhcpDiscoverDialog.Show(this, options);
        if (dlg.NetworkNotRestored) { SetStatus("临时网络配置未完全还原，请在弹窗点「清理残留」。", true); }

        var newBase = HostNormalizer.Normalize(dlg.SelectedHost);
        if (newBase.Length == 0)
        {
            SetStatus("DHCP 发现完成；请在结果列表点「登录」选择要连接的 BMC。", false);
            return;
        }
        // 复用 Rescan 的地址回填：更新 Context/地址栏/基线并保存（不调用扫描专用的序列号匹配与弹窗）
        Context.BaseUrl = newBase;
        _baseline.LastHost = newBase;
        AddressText.Text = newBase;
        _previewed = false;
        _lastPreviewedSignature = "";
        SaveState();
        SetStatus($"已选择 BMC：{newBase}（请重新连接或继续操作）。", false);
    }

    // ---------------- 日志 ----------------

    private void ViewLog_Click(object sender, RoutedEventArgs e)
    {
        LogViewerDialog.Show(this, () => _sessionLog.ToString(), ScriptPaths.CmdLogPath);
    }

    // ---------------- 配置 JSON / Excel 映射 ----------------

    private string WriteConfigFile(string json)
    {
        var path = Path.Combine(NewTempDir("config-json"), "config.json");
        File.WriteAllText(path, json, new UTF8Encoding(false));
        return path;
    }

    /// <summary>Excel 导出「本次修改项」：账号把密码放到 Target（由 ExportModified 写第 3 列）。</summary>
    private IReadOnlyList<ConfigStateItem> BuildModifiedRows()
    {
        var rows = new List<ConfigStateItem>();
        foreach (var row in _model.Bios.Concat(_model.Network).Concat(_model.Protocol))
        {
            rows.Add(new ConfigStateItem
            {
                Type = row.Type,
                Key = ExportKey(row),
                Label = row.Label,
                Field = row.Field,
                Target = row.Target,
                Apply = row.Apply,
            });
        }

        foreach (var row in _model.Accounts)
        {
            var username = (row.Username ?? "").Trim();
            if (username.Length == 0) { continue; }
            rows.Add(new ConfigStateItem
            {
                Type = "account",
                Key = username,
                Label = username,
                Field = "accounts",
                Target = row.Password,
                Apply = row.Apply,
                RoleId = row.RoleId,
                Mode = row.Mode,
                Username = username,
            });
        }
        return rows;
    }

    /// <summary>Excel 导出「完整当前配置」：非账号取 Current，账号 Target 空（不写密码）。</summary>
    private static IReadOnlyList<ConfigStateItem> BuildFullRows(ConfigResult preview)
    {
        var rows = new List<ConfigStateItem>();
        foreach (var row in preview.Rows ?? Array.Empty<ConfigResultRow>())
        {
            var isAccount = string.Equals(row.Type, "account", StringComparison.OrdinalIgnoreCase);
            rows.Add(new ConfigStateItem
            {
                Type = row.Type,
                Key = ExportKey(row),
                Label = row.Label,
                Field = row.Field,
                Target = isAccount ? "" : row.Current,
                Apply = true,
                Username = isAccount ? FirstNonEmpty(row.Key, row.Label) : "",
            });
        }
        return rows;
    }

    // ---------------- 脚本运行 / 日志 / 状态 ----------------

    /// <summary>
    /// 导出 Excel 的「配置项」列必须写导入标识，保证 导出→导入 回环：
    /// BIOS 用字段名、网络固定 bmc_ip_source、协议用协议名、账号用用户名。
    /// </summary>
    private static string ExportKey(ConfigPageRow row) => NormalizeExportType(row.Type) switch
    {
        "bios" => (row.Field ?? "").Trim(),
        "network" => "bmc_ip_source",
        "protocol" => ProtocolName(row.Field, row.Key),
        "account" => FirstNonEmpty(row.Username, row.Key),
        _ => (row.Key ?? "").Trim(),
    };

    private static string ExportKey(ConfigResultRow row) => NormalizeExportType(row.Type) switch
    {
        "bios" => (row.Field ?? "").Trim(),
        "network" => "bmc_ip_source",
        "protocol" => ProtocolName(row.Field, row.Key),
        "account" => FirstNonEmpty(row.Key, row.Label),
        _ => (row.Key ?? "").Trim(),
    };

    private static string NormalizeExportType(string? type)
        => (type ?? "").Trim().ToLowerInvariant() switch
        {
            "账号" => "account",
            "网络" => "network",
            "协议" => "protocol",
            var other => other,
        };

    private static string ProtocolName(string? field, string? fallbackKey)
    {
        const string suffix = ".ProtocolEnabled";
        var text = (field ?? "").Trim();
        if (text.EndsWith(suffix, StringComparison.OrdinalIgnoreCase))
        {
            return text[..^suffix.Length];
        }
        var key = (fallbackKey ?? "").Trim();
        return key.Length > 0 ? key : text;
    }

    /// <summary>快照：返回 snapshotPath；失败/为空时返回空串（调用方中止后续写入）。</summary>
    private async Task<string> CreateSnapshotAsync()
    {
        var outDir = NewTempDir("config-snapshot");
        var psArgs = BuildSnapshotArgs(outDir);
        WriteCmdLog(ScriptPaths.SnapshotScript, psArgs.ToCommandLine());
        // 快照是只读动作：采集 + 导出 JSON，给 3 分钟
        await RunScriptAsync(PsActionRequest.ForSession(PsVerbs.SnapshotSnapshot, psArgs.ToJsonArgs(), 180_000)
            .WithProcessTarget(ScriptPaths.SnapshotScript, psArgs));

        var result = ConfigResultParser.Parse(Path.Combine(outDir, "result.json"));
        if (!result.Success || string.IsNullOrWhiteSpace(result.SnapshotPath))
        {
            ShowFailure("创建快照失败", result);
            return "";
        }

        if (!string.IsNullOrEmpty(result.Server.SerialNumber)) { _lastSerial = result.Server.SerialNumber; }
        AppendLog("快照已生成：" + result.SnapshotPath);
        return result.SnapshotPath;
    }

    /// <summary>快照参数 + 显式 <c>-SnapshotPath</c>，统一落到 exe 同级 backups/（便于还原入口查找）。
    /// 返回 <see cref="PsArgs"/> 以便同一份参数既拼进程命令行、又给会话协议用。</summary>
    private PsArgs BuildSnapshotArgs(string outDir)
    {
        Directory.CreateDirectory(ScriptPaths.BackupRoot);
        var tag = string.IsNullOrWhiteSpace(_lastSerial) ? "unknown" : _lastSerial;
        foreach (var invalid in Path.GetInvalidFileNameChars()) { tag = tag.Replace(invalid, '_'); }
        var snapshotPath = Path.Combine(ScriptPaths.BackupRoot,
            $"bios-snapshot-{tag}-{DateTime.Now:yyyyMMdd-HHmmss-fff}.json");
        // 追加在末尾，与历史命令行顺序一致（-OutDir 之后）
        return ConfigArgsBuilder.Snapshot(Context.BaseUrl, Context.User, Context.Pass, outDir)
            .Add("SnapshotPath", snapshotPath);
    }

    private static string BuildResultSummary(string title, ConfigResult result)
    {
        var sb = new StringBuilder();
        sb.AppendLine(title + "。");
        if (!string.IsNullOrEmpty(result.BackupPath)) { sb.AppendLine("备份：" + result.BackupPath); }
        if (result.Patched.Count > 0) { sb.AppendLine("已写入：" + string.Join(", ", result.Patched)); }
        foreach (var account in result.Accounts)
        {
            sb.AppendLine($"账号 {account.Username}：{account.Action}");
        }
        if (result.Reboot) { sb.AppendLine("已发出重启指令。"); }
        foreach (var warning in result.Warnings)
        {
            sb.AppendLine("警告：" + LogRedactor.RedactLine(warning));
        }
        return sb.ToString().TrimEnd();
    }

    private static string DhcpHint(DhcpSwitchInfo info)
        => "网络地址来源已切换，BMC 可能断连：" + Environment.NewLine +
           $"接口：{info.Interface} / MAC：{info.Mac} / SN：{info.SerialNumber}" + Environment.NewLine +
           "请用「扫描找回」按序列号定位设备（新地址会复制到剪贴板），或到登录页重新连接。";

    private void ShowCandidates(IReadOnlyList<DiscoverCandidate> candidates, string title)
    {
        var lines = candidates.Take(10)
            .Select(c => $"{c.Base}  SN={c.Serial}  {c.Vendor} {c.Product}")
            .ToList();
        if (candidates.Count > lines.Count)
        {
            lines.Add($"……共 {candidates.Count} 台，仅显示前 {lines.Count} 台");
        }
        MessageBox.Show(this, title + "：" + Environment.NewLine + string.Join(Environment.NewLine, lines),
            "扫描找回", MessageBoxButton.OK, MessageBoxImage.Warning);
    }

    private void ShowFailure(string title, ConfigResult result)
    {
        var error = string.IsNullOrEmpty(result.Error) ? "请查看运行日志" : result.Error;
        error = LogRedactor.RedactLine(error);
        AppendLog($"{title}：{error}");
        SetStatus($"{title}：{error}", true);
        MessageBox.Show(this, error, title, MessageBoxButton.OK, MessageBoxImage.Error);
    }

    private void ShowError(string title, string message)
    {
        MessageBox.Show(this, LogRedactor.RedactLine(message), title,
            MessageBoxButton.OK, MessageBoxImage.Error);
    }

    private bool EnsureScript(string scriptPath)
    {
        if (File.Exists(scriptPath)) { return true; }
        var message = $"未找到脚本 {scriptPath}（部署时与 exe 旁挂）。";
        SetStatus(message, true);
        MessageBox.Show(this, message, "缺少脚本", MessageBoxButton.OK, MessageBoxImage.Error);
        return false;
    }

    private void SetBusy(bool busy)
    {
        _busy = busy;
        foreach (var button in new[]
                 {
                     ImportBtn, ExportBtn, TemplateBtn, PreviewBtn, ApplyBtn,
                     RestoreBtn, RescanBtn, DhcpDiscoverBtn, ViewLogBtn, AddAccountBtn, RemoveAccountBtn,
                 })
        {
            button.IsEnabled = !busy;
        }
        ConfigTabs.IsEnabled = !busy;
    }

    private void SetStatus(string text, bool error)
    {
        StatusText.Text = text;
        StatusText.Foreground = error
            ? (TryFindResource("DangerBrush") as Brush ?? Brushes.Red)
            : (TryFindResource("SecondaryTextBrush") as Brush ?? Brushes.Gray);
    }

    private void AppendLog(string line)
    {
        _sessionLog.AppendLine(LogRedactor.RedactLine(line));
    }

    /// <summary>启动 ps1 并等待结束（走 App 级共享执行器：常驻会话优先，冷启动失败自动降级为一次性进程）。
    /// <paramref name="request"/> 必须带进程目标（<see cref="PsActionRequest.WithProcessTarget"/>），否则无法降级。
    /// 返回的 <see cref="PsActionOutcome"/> 只说明「动作怎么跑的」，<b>业务成败仍由调用方读 result.json 判定</b>。</summary>
    private async Task<PsActionOutcome> RunScriptAsync(PsActionRequest request)
    {
        AppendLog(Environment.NewLine + "> " + request.ScriptPath + " " + request.CommandLine);
        var execution = PsExecutorHost.Current.Start(request, AppendLogFromWorker, AppendProgressFromWorker);
        try
        {
            var outcome = await execution.Completion.ConfigureAwait(false);
            // 诊断必须在 UI 线程补进日志（会话回调线程直接碰 StringBuilder 会与页面读写竞争）
            try { await RunOnUiAsync(() => AppendExecutionDiagnostics(outcome, request)).ConfigureAwait(false); }
            catch (OperationCanceledException) { /* 关窗竞态：诊断行丢弃 */ }
            return outcome;
        }
        finally
        {
            // 结果文件在 Completion 完成时已落盘，这里先释放句柄，异常路径也不留半开连接
            try { execution.Dispose(); } catch { /* 已释放 */ }
        }
    }

    /// <summary>执行器诊断补进日志（窗口线程内执行）：只解释「动作怎么跑的」，业务结论仍看 result.json。</summary>
    private void AppendExecutionDiagnostics(PsActionOutcome outcome, PsActionRequest request)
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
        if (outcome.TimedOut)
        {
            // 会话超时是硬上限（最长 30 分钟）：到点只中止 GUI 侧等待，硬件侧可能仍在写
            var seconds = (request.TimeoutMs > 0 ? request.TimeoutMs : SessionProtocol.DefaultTimeoutMs) / 1000;
            AppendLog($"[超时] 动作已到 {seconds} 秒超时上限，硬件侧可能仍在执行，请勿立即重复提交写动作；结论以结果文件为准。");
        }
        if (outcome.Canceled)
        {
            AppendLog("动作已被停止，结论以结果文件为准。");
        }
    }

    /// <summary>执行器回调（后台线程）→ 日志：Dispatcher 调度后写入，避免与页面线程争用 <see cref="StringBuilder"/>。</summary>
    private void AppendLogFromWorker(string line) => _ = RunOnUiAsync(() => AppendLog(line));

    /// <summary>会话进度事件 → 日志：本页没有进度条/阶段控件，故只追加 <c>[进度] 阶段 数据</c> 文本。</summary>
    private void AppendProgressFromWorker(SessionProgressEvent progress)
        => _ = RunOnUiAsync(() => AppendLog($"[进度] {progress.Stage} {progress.Data?.ToString() ?? ""}".TrimEnd()));

    /// <summary>把回调挪到 UI 线程执行；窗口/Dispatcher 已关闭时静默丢弃（返回已完成的 Task）。
    /// 等待方可见 <see cref="TaskCanceledException"/>（Dispatcher 关闭竞态），由调用方吞掉。</summary>
    private Task RunOnUiAsync(Action action)
    {
        if (Dispatcher.HasShutdownStarted) { return Task.CompletedTask; }
        try { return Dispatcher.InvokeAsync(action).Task; }
        catch (InvalidOperationException) { return Task.CompletedTask; }
        catch (TaskCanceledException) { return Task.CompletedTask; }
    }

    /// <summary>启动一次性 ps1 并等待退出码（历史路径）：供 <c>H3C-Discover.ps1</c>/<c>H3C-SessionCache.ps1</c> 这类
    /// <b>不在</b> <see cref="PsVerbs"/> 白名单的脚本使用——常驻会话没有对应动词，只能每次起一个 powershell.exe。
    /// 输出逐行打码后回显（后台线程经 Dispatcher 调度）。不依赖退出码判定成功，结论以 result.json 为准。</summary>
    private Task<int> RunScriptAsync(string scriptPath, string args)
    {
        var tcs = new TaskCompletionSource<int>(TaskCreationOptions.RunContinuationsAsynchronously);
        try
        {
            ProcessRunner.StartPs1(scriptPath, args,
                onOutput: line => Dispatcher.BeginInvoke(new Action(() => AppendLog(line))),
                onExit: code => tcs.TrySetResult(code));
        }
        catch (Exception ex)
        {
            tcs.TrySetException(ex);
        }
        return tcs.Task;
    }

    /// <summary>命令日志落盘（打码后写 AppData\cmdlog.txt，绝不落明文密码）。</summary>
    private static void WriteCmdLog(string scriptPath, string args)
    {
        try
        {
            Directory.CreateDirectory(ScriptPaths.AppDataDir);
            var line = LogRedactor.RedactLine(scriptPath + " " + args);
            File.AppendAllText(ScriptPaths.CmdLogPath,
                $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss}] {line}{Environment.NewLine}", Encoding.UTF8);
        }
        catch { /* cmdlog 写失败不影响执行 */ }
    }

    private static string NewTempDir(string prefix)
    {
        var dir = Path.Combine(Path.GetTempPath(), "H3CConfigGui", prefix + DateTime.Now.ToString("yyyyMMdd_HHmmss_fff"));
        Directory.CreateDirectory(dir);
        return dir;
    }

    /// <summary>清理含明文账号密码的临时 config JSON（best effort）。</summary>
    private static void TryDelete(string path)
    {
        if (string.IsNullOrEmpty(path)) { return; }
        try { if (File.Exists(path)) { File.Delete(path); } }
        catch { /* 清理失败不影响流程 */ }
    }

    private static string FirstNonEmpty(params string?[] values)
    {
        foreach (var value in values)
        {
            if (!string.IsNullOrWhiteSpace(value)) { return value!; }
        }
        return "";
    }
}
