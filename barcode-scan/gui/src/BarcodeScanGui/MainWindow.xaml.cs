using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Threading;
using BarcodeScanGui.Core.Models;
using BarcodeScanGui.Core.Presentation;
using BarcodeScanGui.Services;
using BarcodeScanGui.ViewModels;

namespace BarcodeScanGui;

public partial class MainWindow : HandyControl.Controls.Window
{
    private readonly ObservableCollection<ScanResultRow> _rows = new();
    private readonly Dictionary<string, ScanResult> _results = new(StringComparer.OrdinalIgnoreCase);
    private readonly DispatcherTimer _timer;

    private ScanSession? _session;
    private DateTime _batchStartedAt = DateTime.Now;
    private int _seq;
    private bool _linkGuard;
    private bool _closingConfirmed;
    private bool _windowClosed;
    private bool _starting;

    public MainWindow()
    {
        InitializeComponent();

        _timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
        _timer.Tick += (_, _) =>
        {
            UpdateStats();
            UpdateStatusLamp();
        };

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

        _timer.Start();
        await StartSessionAsync();
    }

    private async Task StartSessionAsync()
    {
        if (_starting)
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
            _seq = 0;
            _rows.Clear();
            _results.Clear();

            PopulateAddresses(session);
            RefreshLink();
            SetControlsEnabled(true);
            UpdateStats();
            UpdateStatusLamp();
            SetStatus("服务已启动：手机扫码后一次可多选 20 张上传，点「完成」后自动汇总。");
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
        Post(() => SetStatus("手机已点「完成」；等待剩余图片识别结束后再导出（导出由后续任务接线）。"));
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
        QrImage.Source = string.IsNullOrEmpty(url) ? null : QrCodeRenderer.Render(url, 224);
    }

    private void AppendResult(ScanResult result)
    {
        _results[result.ImageName] = result;

        foreach (var row in ScanUiLogic.BuildResultRows(result, _seq))
        {
            _rows.Add(row);
            _seq = row.Seq;
        }

        UpdateEmptyHint();
        UpdateStats();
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
            StatusText.Text = "服务未启动";
            ApplyStatusBrush("DangerBrush");
            return;
        }

        StatusText.Text = ScanUiLogic.DescribeActivity(
            session.InFlightCount,
            session.UploadedCount > 0,
            session.IsDone);

        ApplyStatusBrush(session.IsDone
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
        ReidentifyBtn.IsEnabled = enabled;
        OpenOutputBtn.IsEnabled = enabled;
        AddressCombo.IsEnabled = enabled;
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
        SetStatus("已重新检测网络并更新访问地址。");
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

    private void NewBatch_Click(object sender, RoutedEventArgs e)
    {
        var session = _session;
        if (session is null)
        {
            return;
        }

        try
        {
            session.ResetBatch();
        }
        catch (Exception ex)
        {
            SetStatus("开新批次失败：" + ex.Message);
            return;
        }

        _rows.Clear();
        _results.Clear();
        _seq = 0;
        _batchStartedAt = DateTime.Now;
        UpdateEmptyHint();
        UpdateStats();
        SetStatus("已开新批次，等待手机上传。");
    }

    private async void Reidentify_Click(object sender, RoutedEventArgs e)
    {
        var session = _session;
        if (session is null)
        {
            return;
        }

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

        foreach (var name in names)
        {
            _results.Remove(name);
            for (var i = _rows.Count - 1; i >= 0; i--)
            {
                if (string.Equals(_rows[i].SourceImage, name, StringComparison.OrdinalIgnoreCase))
                {
                    _rows.RemoveAt(i);
                }
            }
        }

        UpdateEmptyHint();
        UpdateStats();
        await session.ReidentifyAsync(names);
        SetStatus($"已重新识别 {names.Count} 张图片，识别完成后结果表会自动追加。");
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
        // 换肤会重建主窗口：先释放本窗口的上传服务与 worker，避免新窗口抢不到端口。
        await DisposeSessionAsync();

        if (Application.Current is App app)
        {
            app.ApplyTheme(!app.IsDarkTheme);
        }
    }

    private async Task DisposeSessionAsync()
    {
        var session = _session;
        _session = null;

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
        await DisposeSessionAsync();
        Close();
    }

    protected override void OnClosed(EventArgs e)
    {
        _windowClosed = true;
        _timer.Stop();
        base.OnClosed(e);
    }

    /// <summary>输出根目录：程序目录下 <c>output</c> 可写优先，否则回退「我的文档\BarcodeScan」。</summary>
    private static string ResolveOutputRoot()
    {
        var executableRoot = Path.Combine(AppContext.BaseDirectory, "output");
        var documentsRoot = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments),
            "BarcodeScan");

        foreach (var candidate in new[] { executableRoot, documentsRoot })
        {
            try
            {
                Directory.CreateDirectory(candidate);
                var probe = Path.Combine(candidate, ".write-test");
                File.WriteAllText(probe, "ok");
                File.Delete(probe);
                return candidate;
            }
            catch (Exception)
            {
                // 不可写就试下一个
            }
        }

        return documentsRoot;
    }
}
