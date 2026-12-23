using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Media;
using System.Windows.Threading;
using BarcodeScanGui.Core.Excel;
using BarcodeScanGui.Core.Export;
using BarcodeScanGui.Core.Models;
using BarcodeScanGui.Core.Presentation;
using BarcodeScanGui.Core.Scanning;
using BarcodeScanGui.Core.Security;
using BarcodeScanGui.Core.Storage;
using BarcodeScanGui.Services;
using BarcodeScanGui.ViewModels;

namespace BarcodeScanGui;

public partial class MainWindow : HandyControl.Controls.Window
{
    /// <summary>二维码显示边长（DIP）；高 DPI 时按倍率渲染物理像素，避免发虚。</summary>
    private const int QrPixelSize = 224;

    private readonly ObservableCollection<ScanResultRow> _rows = new();
    private readonly Dictionary<string, ScanResult> _results = new(StringComparer.OrdinalIgnoreCase);
    private readonly HashSet<string> _pendingReidentify = new(StringComparer.OrdinalIgnoreCase);
    private readonly DispatcherTimer _timer;
    private readonly DispatcherTimer _autoExportTimer;
    private readonly AutoExportGate _exportGate = new();

    private ScanSession? _session;
    private DateTime _batchStartedAt = DateTime.Now;
    private int _lastUploadCount;
    private DedupMode _dedupMode = DedupMode.Deduplicate;
    private bool _linkGuard;
    private bool _firewallGuard;
    private bool _saveOriginalsGuard;

    // 用户是否主动改过防火墙开关（null 表示还没动过，默认放行）；_firewallPort 记录当前已放行的端口。
    private bool? _firewallChoice;
    private int _firewallPort;
    private bool _closingConfirmed;
    private bool _windowClosed;
    private bool _starting;
    private bool _reidentifyBusy;

    public MainWindow()
    {
        InitializeComponent();

        _timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
        _timer.Tick += (_, _) =>
        {
            PrunePendingReidentify();
            UpdateStats();
            UpdateStatusLamp();
        };

        _autoExportTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
        _autoExportTimer.Tick += OnAutoExportTick;

        ResultGrid.ItemsSource = _rows;
        _rows.CollectionChanged += (_, _) => UpdateEmptyHint();
        UpdateEmptyHint();
    }

    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        QualityCombo.ItemsSource = ScanUiLogic.QualityProfiles
            .Select(p => new QualityOption(p.Label, p.MaxEdge))
            .ToList();
        QualityCombo.SelectedIndex = 0;

        DedupCombo.ItemsSource = new[] { "去重合并", "逐条保留" };
        DedupCombo.SelectedIndex = 0;

        // 默认勾选「保存原图」；此时会话尚未创建，勾选事件不会真的切换。
        SetSaveOriginalsChecked(true);

        _timer.Start();
        _autoExportTimer.Start();
        await StartSessionAsync();
    }

    private async Task StartSessionAsync(int staleFirewallPort = 0)
    {
        if (_starting || _session is not null)
        {
            return;
        }

        _starting = true;
        NetworkHint.Visibility = Visibility.Collapsed;
        SetStatus("正在启动本机上传服务…");

        try
        {
            var session = await ScanSession.StartAsync(
                ResolveOutputRoot(),
                result => Post(() => AppendResult(result)),
                text => Post(() => SetStatus(text)));

            if (_windowClosed)
            {
                await session.DisposeAsync();
                return;
            }

            _session = session;
            session.LinkChanged += OnSessionLinkChanged;
            session.BatchDone += OnSessionBatchDone;

            _batchStartedAt = DateTime.Now;
            _rows.Clear();
            _results.Clear();
            _pendingReidentify.Clear();
            _exportGate.ResetBatch();
            _lastUploadCount = 0;

            // 新会话默认保存原图；沿用界面上的开关状态（相同则不重启服务）。
            if (!await session.SetSaveOriginalsAsync(SaveOriginalsCheck.IsChecked == true))
            {
                // 服务重启失败：会话已把开关回退，界面同步回退并提示。
                SetSaveOriginalsChecked(session.SaveOriginals);
                ShowHint("切换保存原图失败：端口未绑定，上传服务已停止；点「新批次」可重建上传服务。");
            }

            PopulateAddresses(session);
            RefreshLink();
            SetControlsEnabled(true);
            UpdateStats();
            UpdateStatusLamp();

            var firewall = await SyncFirewallAsync(staleFirewallPort);
            if (!firewall.Success)
            {
                ShowHint(firewall.Message + "；若手机打不开页面，请在 Windows 防火墙手动放行本程序或该端口。");
            }

            SetStatus("服务已启动：手机扫码后一次可多选 20 张上传，点「完成」或 60 秒无新上传会自动导出 Excel。");
        }
        catch (Exception ex)
        {
            SetControlsEnabled(false);
            ShowHint(ex.Message);
            SetStatus("上传服务未启动，请按上方提示处理后点「重新检测网络」重试。");
        }
        finally
        {
            _starting = false;
        }
    }

    private void OnSessionLinkChanged(object? sender, EventArgs e)
    {
        if (!Dispatcher.CheckAccess())
        {
            Post(RefreshLink);
            return;
        }

        RefreshLink();
    }

    private void OnSessionBatchDone(object? sender, EventArgs e)
    {
        Post(() => { _ = HandleBatchDoneAsync(); });
    }

    private async Task HandleBatchDoneAsync()
    {
        SetStatus("手机已点「完成」，正在等待在途上传与识别结束后导出 Excel…");
        await ExportAsync(auto: false);
    }

    private async void OnAutoExportTick(object? sender, EventArgs e)
    {
        var session = _session;
        if (session is null)
        {
            return;
        }

        // 上传计数增长即视为有新上传：重置 60 秒静默窗口（1 秒采样足够，不会漏掉窗口）。
        var uploaded = session.UploadedCount;
        if (uploaded != _lastUploadCount)
        {
            _lastUploadCount = uploaded;
            _exportGate.NotifyUpload(DateTime.Now);
        }

        _exportGate.Enabled = AutoExportCheck.IsChecked == true;
        if (!_exportGate.ShouldAutoExport(DateTime.Now))
        {
            return;
        }

        SetStatus("已 60 秒无新上传，正在自动导出 Excel…");
        await ExportAsync(auto: true);
    }

    private void Post(Action action)
    {
        if (_windowClosed || Dispatcher.HasShutdownStarted)
        {
            return;
        }

        Dispatcher.BeginInvoke(DispatcherPriority.Background, action);
    }

    private void PopulateAddresses(ScanSession session)
    {
        _linkGuard = true;
        try
        {
            var candidates = session.Candidates;
            var options = candidates
                .Select(c => new AddressOption(ScanUiLogic.DescribeCandidate(c), c.Address))
                .ToList();

            AddressCombo.ItemsSource = options;

            var selected = session.SelectedAddress;
            var index = selected is null
                ? -1
                : options.FindIndex(o => string.Equals(o.Address, selected.Address, StringComparison.OrdinalIgnoreCase));
            AddressCombo.SelectedIndex = index >= 0 ? index : 0;
        }
        finally
        {
            _linkGuard = false;
        }
    }

    private void RefreshLink()
    {
        var session = _session;
        if (session is null)
        {
            return;
        }

        var url = session.Url;
        AddressBox.Text = url;
        QrImage.Source = string.IsNullOrEmpty(url)
            ? null
            : QrCodeRenderer.Render(url, QrPixelSize, VisualTreeHelper.GetDpi(this).DpiScaleX);
    }

    private void AppendResult(ScanResult result)
    {
        // 结果按图片名去重：同一张图重新识别时替换旧结果与旧行，而不是追加。
        _results[result.ImageName] = result;
        RemoveRowsOfImage(result.ImageName);

        foreach (var row in ScanUiLogic.BuildResultRows(result, 0))
        {
            var index = ScanUiLogic.FindInsertIndex(_rows, row.UploadOrder, row.IndexInImage);
            _rows.Insert(index, row);
        }

        // 结果表按「上传顺序 + 图内序号」排列，序号列固定等于显示次序（与导出行序一致）。
        RenumberRows();

        _pendingReidentify.Remove(result.ImageName);
        UpdateReidentifyAvailability();
        UpdateEmptyHint();
        UpdateStats();
    }

    private void RemoveRowsOfImage(string imageName)
    {
        for (var i = _rows.Count - 1; i >= 0; i--)
        {
            if (string.Equals(_rows[i].SourceImage, imageName, StringComparison.OrdinalIgnoreCase))
            {
                _rows.RemoveAt(i);
            }
        }
    }

    private void RenumberRows()
    {
        for (var i = 0; i < _rows.Count; i++)
        {
            var expected = i + 1;
            if (_rows[i].Seq != expected)
            {
                _rows[i] = _rows[i] with { Seq = expected };
            }
        }
    }

    private void UpdateStats()
    {
        var stats = ScanUiLogic.Summarize(_results.Values.ToList(), _session?.UploadedCount ?? 0);

        StatUploaded.Text = stats.UploadedImages.ToString();
        StatRecognized.Text = stats.RecognizedImages.ToString();
        StatFailed.Text = stats.FailedImages.ToString();
        StatCodes.Text = stats.CodeCount.ToString();
        StatElapsed.Text = ScanUiLogic.FormatElapsed(DateTime.Now - _batchStartedAt);
    }

    private void UpdateStatusLamp()
    {
        var session = _session;
        if (session is null)
        {
            StatusText.Text = ScanUiLogic.ServiceStoppedText;
            ApplyStatusBrush("DangerBrush");
            return;
        }

        var port = session.Port;
        StatusText.Text = ScanUiLogic.DescribeServiceState(
            port,
            session.InFlightCount,
            session.UploadedCount > 0,
            session.IsDone);

        ApplyStatusBrush(port <= 0
            ? "DangerBrush"
            : session.IsDone
                ? "SuccessBrush"
                : session.InFlightCount > 0 ? "WarningBrush" : "PrimaryBrush");
    }

    private void ApplyStatusBrush(string resourceKey) =>
        StatusDot.SetResourceReference(System.Windows.Shapes.Shape.FillProperty, resourceKey);

    private void UpdateEmptyHint()
    {
        EmptyHint.Visibility = _rows.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
    }

    private void SetStatus(string text) => StageText.Text = text;

    private void ShowHint(string text)
    {
        NetworkHint.Text = text;
        NetworkHint.Visibility = Visibility.Visible;
    }

    private void SetControlsEnabled(bool enabled)
    {
        NewBatchBtn.IsEnabled = enabled;
        OpenOutputBtn.IsEnabled = enabled;
        ExportBtn.IsEnabled = enabled;
        SaveOriginalsCheck.IsEnabled = enabled;
        AddressCombo.IsEnabled = enabled;

        if (enabled)
        {
            UpdateReidentifyAvailability();
        }
        else
        {
            ReidentifyBtn.IsEnabled = false;
        }
    }

    /// <summary>重新识别在途（已入队但结果未回）或正在入队时禁用按钮，避免连点重复入队。</summary>
    private void UpdateReidentifyAvailability() =>
        ReidentifyBtn.IsEnabled = _session is not null
            && !_reidentifyBusy
            && _pendingReidentify.Count == 0;

    /// <summary>在途重识别的源图被清理后不会再有结果回调，及时解除禁用，避免按钮永久禁用。</summary>
    private void PrunePendingReidentify()
    {
        if (_pendingReidentify.Count == 0)
        {
            return;
        }

        var session = _session;
        _pendingReidentify.RemoveWhere(name => session is null || !session.ContainsImage(name));
        UpdateReidentifyAvailability();
    }

    private async void Export_Click(object sender, RoutedEventArgs e) => await ExportAsync(auto: false);

    /// <summary>
    /// 导出入口（手动 / 完成 / 60 秒静默）：先拿闸门保证并发只导一次，再等上传与识别全部结束，最后原子落盘。
    /// 单次失败只提示并保留闸门可重试，不影响后续自动导出触发。
    /// </summary>
    private async Task<bool> ExportAsync(bool auto)
    {
        var session = _session;
        if (session is null)
        {
            SetStatus("上传服务未启动，暂时无法导出。");
            return false;
        }

        if (!_exportGate.TryBeginExport(out var exportGeneration))
        {
            if (!auto)
            {
                SetStatus("正在导出上一份 Excel，请稍候再点。");
            }

            return false;
        }

        ExportBtn.IsEnabled = false;
        var success = false;

        try
        {
            if (!auto)
            {
                SetStatus("正在等待在途上传与识别全部结束后导出…");
            }

            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(30));
            await ExportSettle.WaitAsync(
                session.WaitIdleAsync,
                () => session.UploadedCount,
                () => session.InFlightCount,
                () => session.ActiveRequestCount,
                ExportSettle.DefaultSettleWindow,
                cts.Token);

            var results = _results.Values.ToList();
            var mode = _dedupMode;
            var batchDirectory = session.BatchDirectory;

            var (path, error) = await Task.Run(() => WriteExcel(batchDirectory, results, mode));

            if (path is null)
            {
                SetStatus("导出失败：" + (error ?? "未知原因") + "；结果表已保留，可重试导出。");
                ShowHint("导出 Excel 失败：" + (error ?? "未知原因"));
            }
            else
            {
                success = true;
                NetworkHint.Visibility = Visibility.Collapsed;
                SetStatus($"已导出 Excel（{results.Count} 张图片的结果）：{path}");
            }
        }
        catch (OperationCanceledException)
        {
            SetStatus("导出台账超时：仍有图片在上传或识别，请稍后重试导出。");
        }
        catch (Exception ex)
        {
            SetStatus("导出失败：" + ex.Message);
        }
        finally
        {
            _exportGate.EndExport(success, DateTime.Now, exportGeneration);
            ExportBtn.IsEnabled = _session is not null;
            UpdateStatusLamp();
        }

        return success;
    }

    private static (string? Path, string? Error) WriteExcel(
        string batchDirectory,
        IReadOnlyList<ScanResult> results,
        DedupMode mode)
    {
        var path = ExcelExporter.Export(batchDirectory, results, mode, out var error);
        return (path, error);
    }

    private async Task<FirewallRuleResult> ApplyFirewallAsync(int port, bool enable)
    {
        if (port <= 0)
        {
            return new FirewallRuleResult(false, false, "上传服务端口未就绪，暂不能设置防火墙规则。");
        }

        FirewallCheck.IsEnabled = false;

        FirewallRuleResult result;
        try
        {
            result = await Task.Run(() => enable
                ? FirewallRules.EnsureInboundRule(port)
                : FirewallRules.RemoveRule(port));
        }
        catch (Exception ex)
        {
            result = new FirewallRuleResult(false, false, "防火墙规则处理异常：" + ex.Message);
        }

        // 回填开关状态：成功即为目标状态，失败回退到相反状态，避免界面与实际规则不一致。
        _firewallGuard = true;
        try
        {
            FirewallCheck.IsChecked = result.Success ? enable : !enable;
            FirewallCheck.IsEnabled = _session is not null;
        }
        finally
        {
            _firewallGuard = false;
        }

        return result;
    }

    private async void FirewallCheck_Changed(object sender, RoutedEventArgs e)
    {
        if (_firewallGuard)
        {
            return;
        }

        var session = _session;
        if (session is null || session.Port <= 0)
        {
            return;
        }

        var enable = FirewallCheck.IsChecked == true;
        var result = await ApplyFirewallAsync(session.Port, enable);

        if (result.Success)
        {
            // 记住用户的主动选择：新批次/端口变化后沿用，不静默复原成勾选。
            _firewallChoice = enable;
            _firewallPort = enable ? session.Port : 0;
            NetworkHint.Visibility = Visibility.Collapsed;
            SetStatus(result.Message);
        }
        else
        {
            ShowHint(result.Message);
            SetStatus("防火墙规则处理失败，可继续使用；若手机打不开页面请手动放行本程序。");
        }
    }

    /// <summary>端口变化后同步防火墙：先清掉旧端口规则，再按用户意愿（首次默认放行）给当前端口设置。</summary>
    private async Task<FirewallRuleResult> SyncFirewallAsync(int staleFirewallPort)
    {
        var session = _session;
        if (session is null)
        {
            return new FirewallRuleResult(false, false, "上传服务未启动，暂不能设置防火墙规则。");
        }

        var port = session.Port;
        if (staleFirewallPort > 0 && staleFirewallPort != port)
        {
            // 旧端口不再使用：删掉规则避免残留放行（失败也不影响新端口放行）。
            try
            {
                await Task.Run(() => FirewallRules.RemoveRule(staleFirewallPort));
            }
            catch (Exception)
            {
                // 清理旧规则失败不影响使用。
            }
        }

        var enable = _firewallChoice ?? true;
        var result = await ApplyFirewallAsync(port, enable);
        _firewallPort = result.Success && enable ? port : 0;
        return result;
    }

    /// <summary>程序化回填「保存原图」勾选时必须屏蔽事件，否则「切换失败 → 回退 → 再触发」会反复重启上传服务。</summary>
    private void SetSaveOriginalsChecked(bool value)
    {
        _saveOriginalsGuard = true;
        try
        {
            SaveOriginalsCheck.IsChecked = value;
        }
        finally
        {
            _saveOriginalsGuard = false;
        }
    }

    private async void SaveOriginals_Changed(object sender, RoutedEventArgs e)
    {
        if (_saveOriginalsGuard)
        {
            return;
        }

        var session = _session;
        if (session is null)
        {
            return;
        }

        var save = SaveOriginalsCheck.IsChecked == true;
        var portBefore = session.Port;
        SaveOriginalsCheck.IsEnabled = false;
        try
        {
            if (!await session.SetSaveOriginalsAsync(save))
            {
                // 服务重启失败：开关已回退（与 SaveOriginals / 落盘目录保持一致），界面跟着回退并提示。
                SetSaveOriginalsChecked(!save);
                ShowHint("切换失败：端口未绑定，上传服务已停止。可点「新批次」重建上传服务。");
                SetStatus("切换保存原图失败：端口未绑定，上传服务已停止。");

                // 旧端口的放行规则已不再需要：尽力清掉（失败不影响提示）。
                _ = await SyncFirewallAsync(portBefore);
                return;
            }

            SetStatus(save
                ? $"已开启保存原图：新上传的照片归档到 {session.ImagesDirectory}"
                : "已关闭保存原图：新上传的照片只用于识别，识别完成后立即删除。");

            // 重启可能换了端口：旧端口规则要清掉，新端口按用户意愿重新设置。
            var firewall = await SyncFirewallAsync(portBefore);
            if (!firewall.Success)
            {
                ShowHint(firewall.Message);
            }
        }
        catch (Exception ex)
        {
            SetSaveOriginalsChecked(!save);
            SetStatus("切换保存原图失败：" + ex.Message);
        }
        finally
        {
            SaveOriginalsCheck.IsEnabled = _session is not null;
        }
    }

    private void DedupCombo_SelectionChanged(object sender, System.Windows.Controls.SelectionChangedEventArgs e)
    {
        _dedupMode = DedupCombo.SelectedIndex == 1 ? DedupMode.KeepAll : DedupMode.Deduplicate;

        var session = _session;
        if (session is not null && session.UploadedCount > 0)
        {
            SetStatus("去重模式已切换为「" + (_dedupMode == DedupMode.KeepAll ? "逐条保留" : "去重合并")
                + "」，导出 Excel 时按新模式生成列。");
        }
    }

    private void CopyLink_Click(object sender, RoutedEventArgs e)
    {
        var session = _session;
        if (session is null)
        {
            return;
        }

        try
        {
            Clipboard.SetText(session.Url);
            SetStatus("链接已复制到剪贴板，可粘贴到手机浏览器打开。");
        }
        catch (Exception ex)
        {
            SetStatus("复制失败：" + ex.Message);
        }
    }

    private async void RefreshNetwork_Click(object sender, RoutedEventArgs e)
    {
        var session = _session;
        if (session is null)
        {
            await StartSessionAsync();
            return;
        }

        if (!session.RefreshNetwork())
        {
            ShowHint("未检测到局域网地址，请连接 Wi-Fi 或手机热点后重试。");
            return;
        }

        NetworkHint.Visibility = Visibility.Collapsed;
        PopulateAddresses(session);
        RefreshLink();
        UpdateStatusLamp();
        SetStatus(session.Port > 0
            ? "已重新检测网络并更新访问地址。"
            : ScanUiLogic.ServiceUnavailableText + "（点「新批次」会重建上传服务）。");
    }

    private void AddressCombo_SelectionChanged(object sender, System.Windows.Controls.SelectionChangedEventArgs e)
    {
        if (_linkGuard || AddressCombo.SelectedItem is not AddressOption option)
        {
            return;
        }

        if (_session?.SelectAddress(option.Address) == true)
        {
            SetStatus("已切换访问网卡，请用手机扫描新二维码。");
            RefreshLink();
        }
    }

    private void QualityCombo_SelectionChanged(object sender, System.Windows.Controls.SelectionChangedEventArgs e)
    {
        var session = _session;
        if (session is null || QualityCombo.SelectedItem is not QualityOption option)
        {
            return;
        }

        session.SetMaxEdge(option.MaxEdge);
        RefreshLink();
        if (session.UploadedCount > 0)
        {
            SetStatus("上传画质已切换；手机上需刷新页面或重新扫码后生效。");
        }
    }

    private async void NewBatch_Click(object sender, RoutedEventArgs e)
    {
        if (_session is null)
        {
            return;
        }

        NewBatchBtn.IsEnabled = false;
        var saveOriginals = SaveOriginalsCheck.IsChecked == true;
        var staleFirewallPort = _firewallPort;

        try
        {
            // 先停旧会话（等队列与 worker 收尾），再起新会话：端口与 token 重新生成。
            await DisposeSessionAsync();

            _rows.Clear();
            _results.Clear();
            _pendingReidentify.Clear();
            _batchStartedAt = DateTime.Now;
            _exportGate.ResetBatch();
            _lastUploadCount = 0;
            UpdateEmptyHint();
            UpdateStats();

            SetSaveOriginalsChecked(saveOriginals);

            // 旧端口的防火墙规则随新会话一起清理；用户主动取消过放行则保持取消。
            await StartSessionAsync(staleFirewallPort);
            SetStatus("已开新批次（新链接与二维码），等待手机上传。");
        }
        finally
        {
            NewBatchBtn.IsEnabled = _session is not null;
        }
    }

    private async void Reidentify_Click(object sender, RoutedEventArgs e)
    {
        var names = ResultGrid.SelectedItems
            .OfType<ScanResultRow>()
            .Select(r => r.SourceImage)
            .Where(n => !string.IsNullOrWhiteSpace(n))
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToList();

        if (names.Count == 0)
        {
            SetStatus("请先在结果表选中要重新识别的行（按住 Ctrl 可多选），再点「重新识别」。");
            return;
        }

        await ReidentifyImagesAsync(names);
    }

    private async Task ReidentifyImagesAsync(IReadOnlyList<string> names)
    {
        var session = _session;
        if (session is null)
        {
            return;
        }

        if (_reidentifyBusy || _pendingReidentify.Count > 0)
        {
            SetStatus("上一批重新识别还没出结果，请稍候再操作。");
            return;
        }

        // 原图可能还在 images\（开启保存原图）或临时目录（关闭但尚未清理）：任一存在即可重新识别。
        var available = names.Where(session.ContainsImage).ToList();
        if (available.Count == 0)
        {
            SetStatus("找不到可用的原图（关闭「保存原图」时识别完成后会删除原图），请让手机重新上传后再试。");
            return;
        }

        _reidentifyBusy = true;
        UpdateReidentifyAvailability();

        try
        {
            foreach (var name in available)
            {
                _results.Remove(name);
                RemoveRowsOfImage(name);
            }

            RenumberRows();
            UpdateEmptyHint();
            UpdateStats();

            foreach (var name in available)
            {
                _pendingReidentify.Add(name);
            }

            await session.ReidentifyAsync(available);
            SetStatus($"已重新识别 {available.Count} 张图片，识别完成后结果表会按上传顺序更新。");
        }
        finally
        {
            _reidentifyBusy = false;
            UpdateReidentifyAvailability();
        }
    }

    private void DeleteRow_Click(object sender, RoutedEventArgs e)
    {
        var selected = ResultGrid.SelectedItems.OfType<ScanResultRow>().ToList();
        if (selected.Count == 0)
        {
            SetStatus("请先选中要删除的行（按住 Ctrl 可多选）。");
            return;
        }

        var imagesToDrop = new List<string>();
        foreach (var row in selected)
        {
            if (string.Equals(row.Text, ScanUiLogic.PlaceholderText, StringComparison.Ordinal))
            {
                // 未识别/解码失败的占位行：整张图片的结果一起删掉。
                imagesToDrop.Add(row.SourceImage);
            }
            else
            {
                RemoveHit(row);
            }

            _rows.Remove(row);
        }

        foreach (var name in imagesToDrop)
        {
            if (_results.TryGetValue(name, out var result) && result.Hits.Count == 0)
            {
                _results.Remove(name);
            }
        }

        RenumberRows();
        UpdateEmptyHint();
        UpdateStats();
        SetStatus($"已删除 {selected.Count} 行，导出的 Excel 不再包含这些内容。");
    }

    private void RemoveHit(ScanResultRow row)
    {
        if (!_results.TryGetValue(row.SourceImage, out var result))
        {
            return;
        }

        var hits = result.Hits
            .Where(h => !(h.IndexInImage == row.IndexInImage
                && string.Equals(h.Text, row.Text, StringComparison.Ordinal)))
            .ToList();

        if (hits.Count == 0)
        {
            _results.Remove(row.SourceImage);
        }
        else
        {
            _results[row.SourceImage] = result with { Hits = hits };
        }
    }

    private async void ReidentifyRow_Click(object sender, RoutedEventArgs e)
    {
        var names = ResultGrid.SelectedItems
            .OfType<ScanResultRow>()
            .Select(r => r.SourceImage)
            .Where(n => !string.IsNullOrWhiteSpace(n))
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToList();

        if (names.Count == 0)
        {
            SetStatus("请先选中要重新识别的行。");
            return;
        }

        await ReidentifyImagesAsync(names);
    }

    private void CopyCode_Click(object sender, RoutedEventArgs e)
    {
        if (ResultGrid.SelectedItem is not ScanResultRow row
            || string.IsNullOrEmpty(row.Text)
            || string.Equals(row.Text, ScanUiLogic.PlaceholderText, StringComparison.Ordinal))
        {
            SetStatus("请先选中含码内容的行再复制。");
            return;
        }

        try
        {
            Clipboard.SetText(row.Text);
            SetStatus("已复制码内容：" + row.Text);
        }
        catch (Exception ex)
        {
            SetStatus("复制失败：" + ex.Message);
        }
    }

    private void OpenOutput_Click(object sender, RoutedEventArgs e)
    {
        var session = _session;
        if (session is null)
        {
            return;
        }

        try
        {
            Process.Start(new ProcessStartInfo("explorer.exe", $"\"{session.BatchDirectory}\"")
            {
                UseShellExecute = true,
            });
            SetStatus("已打开本批次输出目录：" + session.BatchDirectory);
        }
        catch (Exception ex)
        {
            SetStatus("打开输出目录失败：" + ex.Message);
        }
    }

    private async void Theme_Click(object sender, RoutedEventArgs e)
    {
        var session = _session;
        if (session is not null)
        {
            var batchDirectory = session.BatchDirectory;
            var answer = HandyControl.Controls.MessageBox.Show(
                "更换主题会结束当前批次并清空结果，未导出的结果将丢失（旧批次文件在：" + batchDirectory
                    + "），是否继续？",
                "更换主题",
                MessageBoxButton.YesNo,
                MessageBoxImage.Warning);

            if (answer != MessageBoxResult.Yes)
            {
                SetStatus("已取消更换主题，当前批次与结果保留。");
                return;
            }

            LogBatchDirectory(batchDirectory);
            SetStatus("正在结束当前批次并更换主题；旧批次文件：" + batchDirectory);
        }

        // 换肤会重建主窗口：先释放本窗口的上传服务与 worker，避免新窗口抢不到端口。
        await DisposeSessionAsync();

        if (Application.Current is App app)
        {
            app.ApplyTheme(!app.IsDarkTheme);
        }
    }

    /// <summary>换肤前把旧批次目录记到 <c>%AppData%\BarcodeScanGui\batch.log</c>，方便找回结果文件。</summary>
    private static void LogBatchDirectory(string batchDirectory)
    {
        try
        {
            var directory = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
                "BarcodeScanGui");

            Directory.CreateDirectory(directory);
            File.AppendAllText(
                Path.Combine(directory, "batch.log"),
                $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss}] 更换主题前结束批次：{batchDirectory}{Environment.NewLine}");
        }
        catch (Exception)
        {
            // 记日志失败不影响换肤。
        }
    }

    private async Task DisposeSessionAsync()
    {
        var session = _session;
        _session = null;
        _pendingReidentify.Clear();
        UpdateReidentifyAvailability();

        if (session is null)
        {
            return;
        }

        session.LinkChanged -= OnSessionLinkChanged;
        session.BatchDone -= OnSessionBatchDone;
        await session.DisposeAsync();
    }

    protected override void OnClosing(CancelEventArgs e)
    {
        // 端口与 worker 必须 await 释放完成后再真正关窗（首轮 Cancel，释放后再 Close）。
        // 启动过程中关窗：置 _windowClosed，StartSessionAsync 会自行释放刚建好的会话。
        if (!_closingConfirmed)
        {
            _closingConfirmed = true;
            _windowClosed = true;
            _timer.Stop();
            _autoExportTimer.Stop();

            if (_session is not null)
            {
                e.Cancel = true;
                _ = CloseAfterDisposeAsync();
            }
        }

        base.OnClosing(e);
    }

    private async Task CloseAfterDisposeAsync()
    {
        try
        {
            await DisposeSessionAsync();
        }
        finally
        {
            // 释放失败也必须关窗，否则窗口关不掉且端口一直被占用到进程退出。
            Close();
        }
    }

    protected override void OnClosed(EventArgs e)
    {
        _windowClosed = true;
        _timer.Stop();
        _autoExportTimer.Stop();
        base.OnClosed(e);
    }

    /// <summary>输出根目录：程序目录下 <c>output</c> 可写优先，否则回退 <c>%USERPROFILE%\Documents\BarcodeScan</c>。</summary>
    private static string ResolveOutputRoot() => BatchPaths.ResolveOutputRoot();
}
