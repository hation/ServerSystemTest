using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Globalization;
using System.Linq;
using System.Net.NetworkInformation;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
using ServerTools.Gui.Core;

namespace ServerTools.Gui.Wpf;

/// <summary>
/// 共享「DHCP 发现」弹窗：本机临时充当 DHCP 服务器，为接入 BMC 管理口的主机分配地址。
/// 通过注入的 <see cref="IDhcpDiscoverService"/> 执行提权脚本并回读进度；结果呈现在候选表中，
/// 支持单台「选中该主机」与末尾多选（<see cref="SelectableCandidateRow"/>）。
/// 口令仅存内存、随 <see cref="DhcpDiscoverRequest"/> 传入，绝不落盘/写日志。
/// 两者的差异化（口令框、批量接缝、hosts.csv 回调）由 <see cref="DhcpDiscoverDialogOptions"/> 开关控制。
/// </summary>
public partial class DhcpDiscoverDialog : HandyControl.Controls.Window
{
    private readonly DhcpDiscoverDialogOptions _options;
    private readonly List<SelectableCandidateRow> _rows = new();
    private readonly List<DhcpReservation> _reservations = new();
    private readonly List<NetworkAdapterInfo> _adapters = new();
    private readonly System.Diagnostics.Stopwatch _watch = new();
    private readonly DispatcherTimer _timer;

    private IReadOnlyList<DhcpLease> _leases = Array.Empty<DhcpLease>();
    private bool _busy;
    private string? _selectedHost;
    private CancellationTokenSource? _cts;

    /// <summary>单选「选中该主机」的主机地址；未选为 null。</summary>
    public string? SelectedHost => _selectedHost;

    /// <summary>多选勾选的 IP（去重保序；仅 <see cref="SelectableCandidateRow.CanSelect"/> 的行计入）。</summary>
    public IReadOnlyList<string> SelectedHosts => DhcpSelectionModel.SelectedHosts(_rows);

    /// <summary>最近一次成功发现；取消/失败为 null。</summary>
    public DhcpDiscoverOutcome? Outcome { get; private set; }

    /// <summary><c>network.restored == false</c>（临时网络配置未还原）时为 true。</summary>
    public bool NetworkNotRestored => Outcome is { } outcome && !outcome.Network.Restored;

    /// <summary>最近一次发现返回的全部候选（未去重，与候选表一一对应）。</summary>
    public IReadOnlyList<DiscoverCandidate> AllCandidates { get; private set; } = Array.Empty<DiscoverCandidate>();

    /// <summary>多选勾选对应的候选（沿用 <see cref="SelectedHosts"/> 的去重保序 IP）。</summary>
    public IReadOnlyList<DiscoverCandidate> SelectedCandidates
    {
        get
        {
            var set = new HashSet<string>(SelectedHosts, StringComparer.Ordinal);
            return AllCandidates.Where(c => set.Contains(c.Ip)).ToList();
        }
    }

    /// <summary>多选勾选对应的租约（IP 命中 <see cref="SelectedHosts"/>）。</summary>
    public IReadOnlyList<DhcpLease> SelectedLeases
    {
        get
        {
            var set = new HashSet<string>(SelectedHosts, StringComparer.Ordinal);
            return _leases.Where(l => set.Contains(l.Ip)).ToList();
        }
    }

    private DhcpDiscoverDialog(DhcpDiscoverDialogOptions options)
    {
        InitializeComponent();
        _options = options;

        _timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(500) };
        _timer.Tick += (_, _) =>
        {
            if (_busy) { ElapsedText.Text = FormatSeconds(_watch.Elapsed.TotalSeconds); }
        };

        LoadAdapters();
        SelectByTag(MaskBox, "24");
        SelectByTag(TimeoutBox, "60");

        PasswordBox.Password = options.Password ?? "";
        PasswordBox.Visibility = options.ShowPasswordBox ? Visibility.Visible : Visibility.Collapsed;
        PasswordLabel.Visibility = PasswordBox.Visibility;

        BatchSection.Visibility = options.EnableBatchButtons ? Visibility.Visible : Visibility.Collapsed;
        AddHostsCsvBtn.Visibility = options.EnableAddToHostsCsv ? Visibility.Visible : Visibility.Collapsed;
        InitBatchSection(options);

        LoadReservations();
        UpdateKeywordState();
        UpdateStartState();
    }

    /// <summary>模态显示并返回对话框实例（永不返回 null）：关闭后从返回实例读结果属性。</summary>
    public static DhcpDiscoverDialog Show(Window owner, DhcpDiscoverDialogOptions options)
    {
        var dialog = new DhcpDiscoverDialog(options) { Owner = owner };
        dialog.ShowDialog();
        return dialog;
    }

    // ──────────────────────────────── 初始化 ────────────────────────────────

    /// <summary>网卡下拉：过滤回环；仅以太网优先、已连接（IsUp）优先；默认选中第一项。</summary>
    private void LoadAdapters()
    {
        var adapters = LocalIpConfig.ReadAdapters()
            .Where(a => !a.IsLoopback)
            .OrderByDescending(a => a.IsEthernet)
            .ThenByDescending(a => a.IsUp)
            .ToList();

        _adapters.Clear();
        _adapters.AddRange(adapters);
        AdapterBox.ItemsSource = _adapters.Select(a => new AdapterItem(a)).ToList();
        if (AdapterBox.Items.Count > 0) { AdapterBox.SelectedIndex = 0; }
    }

    private void LoadReservations()
    {
        var initial = _options.Reservations;
        if ((initial is null || initial.Count == 0) && !string.IsNullOrWhiteSpace(_options.ReservationsPath))
        {
            initial = DhcpReservationStore.Load(_options.ReservationsPath);
        }

        _reservations.Clear();
        if (initial is not null)
        {
            _reservations.AddRange(initial.Where(r => r is not null && !string.IsNullOrWhiteSpace(r.Mac)));
        }
        RefreshReservationGrid();
    }

    private void RefreshReservationGrid() => ReservationGrid.ItemsSource = _reservations.ToList();

    /// <summary>按 Tag 选中下拉项；无匹配则默认第一项。</summary>
    private static void SelectByTag(ComboBox box, string tag)
    {
        foreach (var item in box.Items)
        {
            if (item is FrameworkElement fe && string.Equals(fe.Tag?.ToString(), tag, StringComparison.Ordinal))
            {
                box.SelectedItem = item;
                return;
            }
        }
        if (box.Items.Count > 0) { box.SelectedIndex = 0; }
    }

    private static int ReadTag(ComboBox box, int fallback)
        => int.TryParse((box.SelectedItem as FrameworkElement)?.Tag?.ToString(),
                        NumberStyles.Integer, CultureInfo.InvariantCulture, out var value)
            ? value
            : fallback;

    private NetworkAdapterInfo? SelectedAdapter => (AdapterBox.SelectedItem as AdapterItem)?.Adapter;

    // ──────────────────────────────── 交互状态 ────────────────────────────────

    private void Adapter_SelectionChanged(object sender, SelectionChangedEventArgs e) => UpdateStartState();

    private void Confirm_Changed(object sender, RoutedEventArgs e) => UpdateStartState();

    private void Keyword_Changed(object sender, RoutedEventArgs e) => UpdateKeywordState();

    private void UpdateKeywordState() => KeywordBox.IsEnabled = KeywordCheck.IsChecked == true;

    /// <summary>刷新「开始」可用性与未勾选原因（未选网卡/未勾选安全确认时禁用并说明）。</summary>
    private void UpdateStartState()
    {
        string? reason = null;
        if (SelectedAdapter is null)
        {
            reason = "未找到可用网卡（请确认网卡已启用并插好网线）。";
        }
        else if (ConfirmCheck.IsChecked != true)
        {
            reason = "请先勾选上方安全确认，才能开始监听。";
        }

        ConfirmHint.Text = reason ?? "已就绪：点「开始监听」将临时占用所选网卡为 BMC 分配地址。";
        ConfirmHint.Foreground = reason == null
            ? (TryFindResource("ThirdlyTextBrush") as Brush ?? Brushes.Gray)
            : (TryFindResource("DangerBrush") as Brush ?? Brushes.OrangeRed);
        StartBtn.IsEnabled = !_busy && reason == null;
    }

    // ──────────────────────────────── 发现流程 ────────────────────────────────

    private async void Start_Click(object sender, RoutedEventArgs e)
    {
        if (_busy) { return; }

        var adapter = SelectedAdapter;
        if (adapter is null) { SetStatus("未找到可用网卡。", true); return; }

        var request = new DhcpDiscoverRequest(
            ResolveInterfaceIndex(adapter),
            adapter.Name,
            "",
            PoolStartBox.Text?.Trim() ?? "",
            PoolEndBox.Text?.Trim() ?? "",
            ReadTag(MaskBox, 24),
            ReadTag(TimeoutBox, 60),
            KeepListening: StopWhenDoneCheck.IsChecked != true,
            _options.User,
            _options.ShowPasswordBox ? PasswordBox.Password : (_options.Password ?? ""),
            KeywordCheck.IsChecked == true ? SplitKeywords(KeywordBox.Text) : Array.Empty<string>(),
            _reservations.ToArray());

        _cts = new CancellationTokenSource();

        _rows.Clear();
        CandidateGrid.ItemsSource = null;
        CandidateEmptyHint.Visibility = Visibility.Visible;
        _leases = Array.Empty<DhcpLease>();
        LeaseList.ItemsSource = null;
        LeaseEmptyHint.Visibility = Visibility.Visible;
        AllCandidates = Array.Empty<DiscoverCandidate>();
        Outcome = null;
        CleanupBtn.Visibility = Visibility.Collapsed;

        PhaseText.Text = "正在监听 DHCP 请求…";
        PacketsText.Text = "0";
        _watch.Restart();
        _timer.Start();
        SetBusy(true);
        SetStatus("正在监听…请确保网线接入 BMC 管理口。", false);

        try
        {
            var outcome = await _options.Service.DiscoverAsync(
                request, new Progress<DhcpProgress>(OnProgress), _cts.Token);

            if (outcome is null)
            {
                Outcome = null;
                SetStatus("发现已停止或未返回结果。", true);
            }
            else
            {
                ApplyOutcome(outcome);
            }
        }
        catch (OperationCanceledException)
        {
            SetStatus("已停止监听。", false);
        }
        catch (Exception ex)
        {
            SetStatus($"发现失败：{LogRedactor.RedactLine(ex.Message)}", true);
        }
        finally
        {
            _timer.Stop();
            _watch.Stop();
            SetBusy(false);
            _cts?.Dispose();
            _cts = null;
        }
    }

    /// <summary>进度回调（UI 线程）：更新阶段/计时/包数；租约明细于结果返回后填充。</summary>
    private void OnProgress(DhcpProgress progress)
    {
        if (progress is null) { return; }

        if (!string.IsNullOrEmpty(progress.Phase)) { PhaseText.Text = progress.Phase; }
        ElapsedText.Text = FormatSeconds(progress.ElapsedSec > 0 ? progress.ElapsedSec : _watch.Elapsed.TotalSeconds);
        PacketsText.Text = progress.Packets.ToString(CultureInfo.InvariantCulture);
        if (_busy)
        {
            SetStatus($"正在监听…已收包 {progress.Packets}，已捕获租约 {progress.Leases} 条。", false);
        }
    }

    private void Stop_Click(object sender, RoutedEventArgs e)
    {
        _cts?.Cancel();
        SetStatus("已请求停止…", false);
    }

    /// <summary>把结果摊平成候选表行、填充租约并给出结束提示。</summary>
    private void ApplyOutcome(DhcpDiscoverOutcome outcome)
    {
        Outcome = outcome;
        AllCandidates = outcome.Result?.Candidates ?? Array.Empty<DiscoverCandidate>();
        _leases = outcome.Leases ?? Array.Empty<DhcpLease>();

        _rows.Clear();
        _rows.AddRange(AllCandidates.Select(c => new SelectableCandidateRow
        {
            Ip = c.Ip ?? "",
            Port = c.Port > 0 ? c.Port.ToString(CultureInfo.InvariantCulture) : "",
            StateText = c.AuthRequired ? "需登录" : "已发现",
            Brand = FirstNonEmpty(c.Brand, c.Vendor),
            Product = c.Product ?? "",
            Serial = c.Serial ?? "",
            SourceText = SourceToText(c.Source),
            CanSelect = !string.IsNullOrEmpty(c.Ip),
            IsSelected = false,
        }));
        CandidateGrid.ItemsSource = _rows;
        CandidateEmptyHint.Visibility = _rows.Count == 0 ? Visibility.Visible : Visibility.Collapsed;

        LeaseList.ItemsSource = _leases;
        LeaseEmptyHint.Visibility = _leases.Count == 0 ? Visibility.Visible : Visibility.Collapsed;

        var notRestored = !outcome.Network.Restored;
        CleanupBtn.Visibility = notRestored ? Visibility.Visible : Visibility.Collapsed;

        if (notRestored)
        {
            SetStatus($"发现 {_leases.Count} 台，但本机临时网络配置未还原！请点「清理残留」。", true);
        }
        else if (_leases.Count == 0)
        {
            SetStatus("未捕获到租约。请检查：网线是否接在 BMC 管理口、BMC 是否已开启 DHCP、该网络是否还有别的 DHCP 服务器抢占响应。", true);
        }
        else
        {
            SetStatus($"发现 {_leases.Count} 台，已还原本机网络配置。", false);
        }
    }

    // ──────────────────────────────── 选择与关闭 ────────────────────────────────

    private void Pick_Click(object sender, RoutedEventArgs e) => PickSelected();

    private void CandidateGrid_MouseDoubleClick(object sender, MouseButtonEventArgs e) => PickSelected();

    /// <summary>仅可选（<see cref="SelectableCandidateRow.CanSelect"/>）行可回填；否则红字提示。</summary>
    private void PickSelected()
    {
        if (CandidateGrid.SelectedItem is SelectableCandidateRow row && row.CanSelect)
        {
            _selectedHost = row.Ip;
            Close();
            return;
        }
        SetStatus("请先在候选表中选择一台主机。", true);
    }

    private void Cancel_Click(object sender, RoutedEventArgs e) => Close();

    // ──────────────────────────────── 固定分配 ────────────────────────────────

    private void FixLease_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.Tag is not DhcpLease lease) { return; }
        if (string.IsNullOrWhiteSpace(lease.Mac) || string.IsNullOrWhiteSpace(lease.Ip))
        {
            SetStatus("该租约缺少 MAC 或 IP，无法固定。", true);
            return;
        }
        AddReservation(lease.Mac.Trim(), lease.Ip.Trim());
    }

    private void AddReservation_Click(object sender, RoutedEventArgs e)
    {
        var mac = ResMacBox.Text?.Trim() ?? "";
        var ip = ResIpBox.Text?.Trim() ?? "";
        if (mac.Length == 0 || ip.Length == 0)
        {
            SetStatus("请填写 MAC 与固定 IP。", true);
            return;
        }

        AddReservation(mac, ip);
        ResMacBox.Text = "";
        ResIpBox.Text = "";
    }

    private void DeleteReservation_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.Tag is not DhcpReservation reservation) { return; }
        _reservations.RemoveAll(r => string.Equals(r.Mac, reservation.Mac, StringComparison.OrdinalIgnoreCase));
        SaveReservations();
        RefreshReservationGrid();
    }

    /// <summary>新增/覆盖同 MAC 的固定分配；变更即持久化（仅当配置了保存路径）。</summary>
    private void AddReservation(string mac, string ip)
    {
        var index = _reservations.FindIndex(r => string.Equals(r.Mac, mac, StringComparison.OrdinalIgnoreCase));
        if (index >= 0) { _reservations[index] = new DhcpReservation(mac, ip); }
        else { _reservations.Add(new DhcpReservation(mac, ip)); }

        SaveReservations();
        RefreshReservationGrid();
    }

    private void SaveReservations()
    {
        if (string.IsNullOrWhiteSpace(_options.ReservationsPath)) { return; }
        try
        {
            DhcpReservationStore.Save(_options.ReservationsPath, _reservations);
        }
        catch (Exception ex)
        {
            SetStatus($"保存固定分配失败：{LogRedactor.RedactLine(ex.Message)}", true);
        }
    }

    // ──────────────────────────────── 批量接缝 ────────────────────────────────

    /// <summary>初始化「批量执行」区：BIOS/FRU 分支切换、默认配置路径与默认 DeviceId。</summary>
    private void InitBatchSection(DhcpDiscoverDialogOptions options)
    {
        BatchBiosRadio.Checked += (_, _) => UpdateBatchKindPanels();
        BatchFruRadio.Checked += (_, _) => UpdateBatchKindPanels();
        UpdateBatchKindPanels();

        BiosConfigBox.Text = options.DefaultBiosConfigPath ?? "";
        DeviceIdBox.Text = (options.DefaultDeviceId ?? 1).ToString(CultureInfo.InvariantCulture);
    }

    /// <summary>按 RadioButton 选择切换 BIOS / FRU 分支面板可见性。</summary>
    private void UpdateBatchKindPanels()
    {
        var fru = BatchFruRadio.IsChecked == true;
        BiosPanel.Visibility = fru ? Visibility.Collapsed : Visibility.Visible;
        FruPanel.Visibility = fru ? Visibility.Visible : Visibility.Collapsed;
    }

    private void BrowseBios_Click(object sender, RoutedEventArgs e)
    {
        var dialog = new Microsoft.Win32.OpenFileDialog
        {
            Title = "选择 BIOS 配置文件",
            Filter = "JSON 文件 (*.json)|*.json|所有文件 (*.*)|*.*",
        };
        if (dialog.ShowDialog(this) == true) { BiosConfigBox.Text = dialog.FileName; }
    }

    /// <summary>「批量下发」：校验参数 → 串行调用壳提供的批量服务 → 展示进度与逐台结果。</summary>
    private async void OnBatchApplyClick(object sender, RoutedEventArgs e)
    {
        var service = _options.BatchService;
        if (service is null)
        {
            MessageBox.Show(this, "当前窗口未提供批量执行服务。");
            return;
        }

        var hosts = SelectedHosts;
        if (hosts.Count == 0)
        {
            MessageBox.Show(this, "请先勾选至少一台主机。");
            return;
        }

        BatchMutationRequest request;
        try
        {
            var kind = BatchFruRadio.IsChecked == true ? BatchRequestFactory.Fru : BatchRequestFactory.Bios;
            request = kind == BatchRequestFactory.Fru
                ? BatchRequestFactory.Build(BatchRequestFactory.Fru, hosts, _options.User, _options.Password,
                    null, DeviceIdOrNull(), FruSetBox.Text)
                : BatchRequestFactory.Build(BatchRequestFactory.Bios, hosts, _options.User, _options.Password,
                    BiosConfigBox.Text, null, null);
        }
        catch (ArgumentException ex)
        {
            MessageBox.Show(this, ex.Message);
            return;
        }

        SetBatchBusy(true);
        try
        {
            var progress = new Progress<BatchHostProgress>(p =>
            {
                BatchProgress.Value = p.Total == 0 ? 0 : p.Index * 100.0 / p.Total;
                BatchStatus.Text = $"[{p.Index}/{p.Total}] {p.Host} {p.Phase}";
            });

            var outcome = await service.ApplyAsync(request, progress, CancellationToken.None);

            BatchResults.ItemsSource = outcome.Results
                .Select(r => $"{r.Host} — {(r.Ok ? "通过" : "失败：" + r.Reason)}")
                .ToList();
            BatchStatus.Text = $"完成：{outcome.Ok} 成功 / {outcome.Failed} 失败，用时 {outcome.ElapsedSec:0.0}s。";
        }
        finally
        {
            SetBatchBusy(false);
        }
    }

    /// <summary>解析 DeviceId 数字框：空/非数字返回 null（下游按 1 处理）。</summary>
    private int? DeviceIdOrNull()
        => int.TryParse(DeviceIdBox.Text?.Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out var id)
            ? id
            : null;

    /// <summary>批量下发过程中的控件忙闲切换。</summary>
    private void SetBatchBusy(bool busy)
    {
        BatchApplyBtn.IsEnabled = !busy;
        BatchBiosRadio.IsEnabled = !busy;
        BatchFruRadio.IsEnabled = !busy;
        BiosConfigBox.IsEnabled = !busy;
        BrowseBiosBtn.IsEnabled = !busy;
        FruSetBox.IsEnabled = !busy;
        DeviceIdBox.IsEnabled = !busy;
    }

    private void AddHostsCsv_Click(object sender, RoutedEventArgs e)
    {
        var handler = _options.OnAddToHostsCsv;
        if (handler is null)
        {
            SetStatus("未配置 hosts.csv 回调。", true);
            return;
        }
        handler(SelectedCandidates, SelectedLeases);
    }

    // ──────────────────────────────── 清理残留 ────────────────────────────────

    private async void Cleanup_Click(object sender, RoutedEventArgs e)
    {
        if (Outcome is null) { return; }

        CleanupBtn.IsEnabled = false;
        try
        {
            var ok = await _options.Service.CleanupAsync(Outcome.StatePath, CancellationToken.None);
            if (ok)
            {
                CleanupBtn.Visibility = Visibility.Collapsed;
                SetStatus("已清理残留的本机临时网络配置。", false);
            }
            else
            {
                SetStatus("清理残留未成功，请手动检查本机网络配置。", true);
            }
        }
        catch (Exception ex)
        {
            SetStatus($"清理残留失败：{LogRedactor.RedactLine(ex.Message)}", true);
        }
        finally
        {
            CleanupBtn.IsEnabled = true;
        }
    }

    // ──────────────────────────────── 辅助 ────────────────────────────────

    private void SetBusy(bool busy)
    {
        _busy = busy;
        AdapterBox.IsEnabled = !busy;
        PoolStartBox.IsEnabled = !busy;
        PoolEndBox.IsEnabled = !busy;
        MaskBox.IsEnabled = !busy;
        TimeoutBox.IsEnabled = !busy;
        StopWhenDoneCheck.IsEnabled = !busy;
        KeywordCheck.IsEnabled = !busy;
        KeywordBox.IsEnabled = !busy && KeywordCheck.IsChecked == true;
        ConfirmCheck.IsEnabled = !busy;
        PasswordBox.IsEnabled = !busy;
        StopBtn.IsEnabled = busy;
        CandidateGrid.IsEnabled = !busy;
        PickBtn.IsEnabled = !busy;
        UpdateStartState();
    }

    private void SetStatus(string text, bool error)
    {
        StatusText.Text = text;
        StatusText.Foreground = error
            ? (TryFindResource("DangerBrush") as Brush ?? Brushes.Red)
            : (TryFindResource("SecondaryTextBrush") as Brush ?? Brushes.Gray);
    }

    private static string FormatSeconds(double seconds)
        => $"{(seconds < 0 ? 0 : seconds).ToString("F0", CultureInfo.InvariantCulture)} 秒";

    private static string SourceToText(string? source)
        => string.IsNullOrEmpty(source)
            ? ""
            : (string.Equals(source, "dhcp", StringComparison.OrdinalIgnoreCase) ? "DHCP" : source);

    private static string FirstNonEmpty(string? first, string? second)
        => !string.IsNullOrEmpty(first) ? first! : (second ?? "");

    private static IReadOnlyList<string> SplitKeywords(string? text)
        => (text ?? "")
            .Split(new[] { ',', '，' }, StringSplitOptions.RemoveEmptyEntries)
            .Select(s => s.Trim())
            .Where(s => s.Length > 0)
            .ToArray();

    /// <summary>解析网卡接口索引（<see cref="NetworkAdapterInfo"/> 未携带索引，按 Id/Name 复读一次）；失败回退 0。</summary>
    private static int ResolveInterfaceIndex(NetworkAdapterInfo adapter)
    {
        try
        {
            foreach (var nic in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (!string.Equals(nic.Id, adapter.Id, StringComparison.OrdinalIgnoreCase)
                    && !string.Equals(nic.Name, adapter.Name, StringComparison.OrdinalIgnoreCase))
                {
                    continue;
                }

                var ipv4 = nic.GetIPProperties().GetIPv4Properties();
                if (ipv4 is not null) { return ipv4.Index; }
            }
        }
        catch (NetworkInformationException) { /* 网卡被拔出/不支持时回退 0 */ }
        catch (PlatformNotSupportedException) { /* 非 Windows 平台回退 0 */ }
        return 0;
    }

    /// <summary>监听中关闭：确认后请求停止并放行，否则拦截。</summary>
    protected override void OnClosing(CancelEventArgs e)
    {
        if (_busy)
        {
            if (System.Windows.MessageBox.Show(this, "正在监听，关闭将请求停止本次发现。是否继续？", "确认关闭",
                    MessageBoxButton.YesNo, MessageBoxImage.Warning) == MessageBoxResult.Yes)
            {
                _cts?.Cancel();
            }
            else
            {
                e.Cancel = true;
            }
        }
        base.OnClosing(e);
    }

    /// <summary>网卡下拉项：包装 <see cref="NetworkAdapterInfo"/> 并给出可读展示。</summary>
    private sealed class AdapterItem
    {
        public AdapterItem(NetworkAdapterInfo adapter) => Adapter = adapter;

        public NetworkAdapterInfo Adapter { get; }

        public override string ToString()
        {
            var ip = string.IsNullOrEmpty(Adapter.Ipv4) ? "无地址" : Adapter.Ipv4;
            return $"{Adapter.Name}（{Adapter.StatusText}，{ip}）{Adapter.Description}";
        }
    }
}
