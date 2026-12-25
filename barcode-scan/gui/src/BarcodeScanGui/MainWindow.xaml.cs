using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Media;
using System.Windows.Threading;
using BarcodeScanGui.Core.Aggregation;
using BarcodeScanGui.Core.Compare;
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

    // 设置与清理（T6/T7）：偏好读写 + 500ms 防抖保存；删除只走回收站策略。
    private readonly AppPreferencesStore _preferencesStore = new(AppPreferencesStore.DefaultFilePath);
    private readonly DispatcherTimer _prefsSaveTimer;
    private AppPreferences _preferences = AppPreferences.Default;
    private bool _prefsGuard;
    private bool _cleanupBusy;
    private DateTime? _lastAutoCleanupAt;

    /// <summary>缓存（<c>&lt;程序目录&gt;\cache</c>）固定清 7 天前的临时文件，不提供界面控件。</summary>
    private static readonly TimeSpan CacheCleanupAge = TimeSpan.FromDays(7);
    private string? _outputRoot;

    // 结果表的视图：搜索用 Filter + Refresh（增量过滤，不重建集合），视图切换用排序/分组描述。
    private ICollectionView? _rowsView;
    private string _filterKeyword = string.Empty;

    // 对比页签：结果只存在这三个集合（不写进 _results），文件选择与扫描枪读取结果在本窗口内保留，
    // 换批次/换主题/关窗/选新文件只清结果，不清「选了哪个文件」。
    private readonly ObservableCollection<CompareRow> _compareMissing = new();
    private readonly ObservableCollection<CompareRow> _compareExtra = new();
    private readonly ObservableCollection<CompareRow> _compareMatched = new();
    private ICollectionView? _compareMatchedView;
    private string _compareKeyword = string.Empty;
    private string? _scannerPath;
    private string? _oursSourcePath;
    private ScannerImportResult? _scannerImport;
    private ComparisonResult? _comparison;

    // 对比进行中（后台读表）：防重入，按钮禁用期间再点直接忽略。
    private bool _compareBusy;

    // 「当前批次（已识别 N 个码）」的数字缓存：只在 _results 变化处置空，避免每秒刷新时全表重建。
    private int? _ownCodeCount;

    // 识别结果的版本号：每次 _results 变化 +1；对比读表期间结果变了就把这次结论丢掉，避免旧快照盖新数据。
    private int _resultsRevision;

    // 对比的代次：每次 ResetComparison() 自增。读表期间界面上任何来源被换/被清（代次变），
    // 在途的这份结论就与界面对不上了，结束时按代次直接丢弃。
    private int _compareGeneration;

    /// <summary>识别结果有变化时的统一提示（删除行/重新识别后旧结论不再成立）。</summary>
    private const string ChangedResultsNotice = "识别结果已变化，请重新点『开始对比』";

    /// <summary>在途对比期间界面上的来源/结果被改过（代次或结果版本不一致）：结论已过期，只提示重新开始。</summary>
    private const string StaleComparisonNotice = "对比结果已过期，请重新开始对比";

    /// <summary>对比清单的空态文案：还没有对比结果时三个清单都说「先选文件再点开始对比」。</summary>
    private const string NoComparisonHint = "还没有对比结果：选择扫描枪 Excel 后点「开始对比」";

    /// <summary>漏识别清单的建议文案（列宽够，一行说清「扫描枪里有、本批次没识别到」）。</summary>
    private const string MissingSuggestion = "这张码在扫描枪里存在，但本批次没识别到；请按原图重拍或改用原图画质";

    /// <summary>「本工具多出」清单的提示文案：常见原因是误读或扫描枪漏扫。</summary>
    private const string ExtraSuggestion = "可能误读或扫描枪漏扫，请回原图核对";

    private ScanSession? _session;
    private int _lastUploadCount;
    private DedupMode _dedupMode = DedupMode.Deduplicate;
    private bool _linkGuard;
    private bool _firewallGuard;
    private bool _saveOriginalsGuard;

    // 本窗口给哪些端口加过放行规则：释放会话/换端口时逐个移除，避免规则累积与残留放行。
    // 用户意愿放进程级 FirewallPreference：换肤重建窗口后沿用，不再被「首次默认放行」静默覆盖。
    private readonly HashSet<int> _allowedPorts = new();

    // 正在进行的导出：导出期间禁用会清结果/销毁会话的控件，关窗时先等它结束（有上限）。
    private Task<bool>? _exportTask;
    private bool _exporting;

    // 关窗/换肤：先声明「正在停止服务…」再限时等在途导出，然后释放端口与 worker。
    private const string StopNoticeText = "正在停止服务…";
    private static readonly TimeSpan ExportWaitBeforeStop = TimeSpan.FromSeconds(10);
    private bool _closingConfirmed;
    private bool _windowClosed;
    private bool _starting;
    private bool _reidentifyBusy;

    public MainWindow()
    {
        InitializeComponent();
        FitToWorkArea();

        _timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
        _timer.Tick += (_, _) =>
        {
            PrunePendingReidentify();
            UpdateStats();
            UpdateStatusLamp();
        };

        _autoExportTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
        _autoExportTimer.Tick += OnAutoExportTick;

        // 设置改动即保存：500ms 防抖，连续键入/连点时只在停手后写一次 preferences.json。
        _prefsSaveTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(500) };
        _prefsSaveTimer.Tick += (_, _) =>
        {
            _prefsSaveTimer.Stop();
            SavePreferencesFromUi();
        };

        // 结果表绑定到 ICollectionView：搜索时只重算过滤，不重建集合（行对象与选中项保持）。
        _rowsView = CollectionViewSource.GetDefaultView(_rows);
        _rowsView.Filter = item => item is ScanResultRow row && ScanUiLogic.MatchesRow(row, _filterKeyword);
        ResultGrid.ItemsSource = _rowsView;

        _rows.CollectionChanged += (_, _) => UpdateEmptyHint();
        ApplyViewMode();
        UpdateEmptyHint();

        // 对比页签：三个清单绑定各自的集合；「已匹配」带搜索过滤（与结果表同款 Filter + Refresh）。
        _compareMatchedView = CollectionViewSource.GetDefaultView(_compareMatched);
        _compareMatchedView.Filter = item => item is CompareRow row && MatchesCompareRow(row, _compareKeyword);
        CompareMissingGrid.ItemsSource = _compareMissing;
        CompareExtraGrid.ItemsSource = _compareExtra;
        CompareMatchedGrid.ItemsSource = _compareMatchedView;
        UpdateCompareEmptyHints();
    }

    /// <summary>把小屏/高缩放下的窗口限制在可用工作区内，保证标题栏与关闭按钮可见。</summary>
    private void FitToWorkArea()
    {
        var area = SystemParameters.WorkArea;
        var maxWidth = Math.Max(720, area.Width - 24);
        var maxHeight = Math.Max(480, area.Height - 24);

        if (MinWidth > maxWidth)
        {
            MinWidth = maxWidth;
        }

        if (MinHeight > maxHeight)
        {
            MinHeight = maxHeight;
        }

        Width = Math.Min(Width, maxWidth);
        Height = Math.Min(Height, maxHeight);
        Left = area.Left + ((area.Width - Width) / 2);
        Top = area.Top + ((area.Height - Height) / 2);
    }

    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        QualityCombo.ItemsSource = ScanUiLogic.QualityProfiles
            .Select(p => new QualityOption(p.Label, p.MaxEdge))
            .ToList();

        DedupCombo.ItemsSource = new[] { "去重合并", "逐条保留" };
        DedupCombo.SelectedIndex = 0;

        // 概览页设置区回填：画质/保存原图/自动导出/清理天数/自动清理都来自 preferences.json（缺失或损坏回默认值）。
        // 回填期间屏蔽「改动即保存」，避免加载时反写文件；防火墙放行沿用进程级偏好。
        ApplyPreferences(LoadPreferences());
        SetFirewallCheckChecked(FirewallPreference.Enabled);
        ShowCachePath();

        _timer.Start();
        _autoExportTimer.Start();
        await StartSessionAsync();
    }

    private async Task StartSessionAsync()
    {
        if (_starting || _session is not null)
        {
            return;
        }

        // 起批次前先把界面上的设置落盘（跳过 500ms 防抖）：随后的自动清理按 _preferences 的最新值决定，
        // 避免「刚取消自动清理就点新批次」仍按旧偏好静默清理一次。
        FlushPreferencesSave();

        _starting = true;
        NetworkHint.Visibility = Visibility.Collapsed;
        SetStatus("正在启动本机上传服务…");

        try
        {
            var session = await ScanSession.StartAsync(
                OutputRoot,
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

            // 会话的画质档位跟界面当前选择对齐（默认原图：桌面不额外缩放，手机端受 16MP 画布兜底）。
            session.SetMaxEdge(SelectedMaxEdge());

            _rows.Clear();
            _results.Clear();
            _pendingReidentify.Clear();
            _exportGate.ResetBatch();
            _lastUploadCount = 0;
            InvalidateOwnCodeCount();
            ResetComparison();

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

            var firewall = await SyncFirewallAsync();
            if (!firewall.Success)
            {
                ShowHint(firewall.Message + "；若手机打不开页面，请在 Windows 防火墙手动放行本程序或该端口。");
            }

            SetStatus("服务已启动：手机扫码后一次可多选 20 张上传，点「完成」或 60 秒无新上传会自动导出 Excel。");

            // 偏好里开了「自动清理」：启动后静默跑一次（一分钟内只跑一次，异常只写 cleanup.log）。
            _ = AutoCleanupAsync();
        }
        catch (Exception ex)
        {
            SetControlsEnabled(false);
            var failure = ScanUiLogic.DescribeStartFailure(ex.Message);
            ShowHint(failure);
            SetStatus(failure);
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
        InvalidateOwnCodeCount();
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

        // 对比结论对应的是上一批识别结果：新结果进来就作废旧结论（与删行/重新识别一致，只提示一行，不弹窗）。
        if (_comparison is not null)
        {
            ResetComparison();
            SetStatus(ChangedResultsNotice + "。");
        }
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

        // 概览页：统计 5 项
        StatUploaded.Text = stats.UploadedImages.ToString();
        StatRecognized.Text = stats.RecognizedImages.ToString();
        StatFailed.Text = stats.FailedImages.ToString();
        StatCodes.Text = stats.CodeCount.ToString();

        // 用时=识别用时：只累计真正解码的时间，等待手机上传的空档不计入；没有会话/还没解码时保持 00:00。
        var elapsed = ScanUiLogic.FormatElapsed(_session?.RecognitionElapsed ?? TimeSpan.Zero);
        StatElapsed.Text = elapsed;

        // 识别情况页：精简汇总，与上面同一套结果（行视图）+ 同一刷新入口，避免两套数据源不一致。
        // 平均单张耗时取结果集里每张图的实测解码耗时（_results 累计），没有结果时由 ScanUiLogic 给占位值。
        var averageText = ScanUiLogic.FormatAverageDecodeMs(_results.Values.ToList());
        var summary = ScanUiLogic.Summarize(_rows, averageText);
        SummaryUploaded.Text = Math.Max(summary.UploadedImages, stats.UploadedImages).ToString();
        SummaryRecognized.Text = summary.RecognizedImages.ToString();
        SummaryUnrecognized.Text = summary.UnrecognizedImages.ToString();
        SummaryCodes.Text = summary.CodeCount.ToString();
        SummaryElapsed.Text = elapsed;
        SummaryAverage.Text = summary.AveragePerImageText;

        // 对比页签的「本工具一侧」默认就是当前批次：识别结果变了就同步这里的码数文案。
        UpdateCompareOursSourceText();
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
        // 判断的是「当前视图可见行数」：搜索无匹配时也要给出提示，而不是显示「开始上传」。
        var empty = _rowsView is null ? _rows.Count == 0 : _rowsView.IsEmpty;
        EmptyHint.Visibility = empty ? Visibility.Visible : Visibility.Collapsed;
        EmptyHint.Text = _rows.Count == 0
            ? "用手机扫描「概览」页的二维码开始上传"
            : "没有匹配的记录：换个关键字，或清空搜索框";
    }

    /// <summary>搜索框：关键字变化时只重算过滤（<see cref="ICollectionView.Refresh"/>），不重建集合。</summary>
    private void SearchBox_TextChanged(object sender, System.Windows.Controls.TextChangedEventArgs e)
    {
        var keyword = SearchBox.Text ?? string.Empty;
        if (string.Equals(keyword, _filterKeyword, StringComparison.Ordinal))
        {
            return;
        }

        _filterKeyword = keyword;
        _rowsView?.Refresh();
        UpdateEmptyHint();
    }

    private void ViewMode_SelectionChanged(object sender, System.Windows.Controls.SelectionChangedEventArgs e) =>
        ApplyViewMode();

    /// <summary>
    /// 视图切换（识别情况页）：
    /// 「按图片分组」= 按 <see cref="ScanUiLogic.GroupKey"/>（上传顺序）升序分组，组头显示来源图片，
    /// 同一张图的码连续出现，减少「码与来源图片错位」的误读；
    /// 「按码排序」= 不分组，按码内容升序（占位行「—」排最前）。
    /// </summary>
    private void ApplyViewMode()
    {
        if (_rowsView is not ListCollectionView view)
        {
            return;
        }

        var byImage = ViewModeCombo.SelectedIndex != 1;
        view.GroupDescriptions.Clear();
        view.SortDescriptions.Clear();

        if (byImage)
        {
            view.GroupDescriptions.Add(new PropertyGroupDescription(nameof(ScanResultRow.GroupKey)));
            view.SortDescriptions.Add(new SortDescription(nameof(ScanResultRow.GroupKey), ListSortDirection.Ascending));
            view.SortDescriptions.Add(new SortDescription(nameof(ScanResultRow.IndexInImage), ListSortDirection.Ascending));
            return;
        }

        view.SortDescriptions.Add(new SortDescription(nameof(ScanResultRow.Text), ListSortDirection.Ascending));
        view.SortDescriptions.Add(new SortDescription(nameof(ScanResultRow.SourceImage), ListSortDirection.Ascending));
        view.SortDescriptions.Add(new SortDescription(nameof(ScanResultRow.IndexInImage), ListSortDirection.Ascending));
    }

    // ==================== 对比页签（本工具识别结果 vs 扫描枪汇总 Excel） ====================

    /// <summary>
    /// 当前批次已识别到的不同码数（「当前批次（已识别 N 个码）」文案用）：
    /// 与 <see cref="ResultComparer"/> 同一口径——排除占位 <c>—</c>、去掉零宽/软连字符后 Trim、按归一后的文本去重。
    /// 结果缓存在 <see cref="_ownCodeCount"/>，只在 <see cref="InvalidateOwnCodeCount"/> 后被重算（不清空每秒全表扫）。
    /// </summary>
    private int CountOwnCodes()
    {
        _ownCodeCount ??= BuildOwnCodeKeys().Count;
        return _ownCodeCount.Value;
    }

    /// <summary>_results 变化处调用：清掉「已识别 N 个码」缓存，并让正在进行的对比知道自己的快照已过期。</summary>
    private void InvalidateOwnCodeCount()
    {
        _ownCodeCount = null;
        _resultsRevision++;
    }

    private HashSet<string> BuildOwnCodeKeys()
    {
        var keys = new HashSet<string>(StringComparer.Ordinal);
        foreach (var result in _results.Values)
        {
            if (result.Status != ScanStatus.Ok || result.Hits is null)
            {
                continue;
            }

            foreach (var hit in result.Hits)
            {
                var key = NormalizeCodeText(hit.Text);
                if (key.Length == 0 || string.Equals(key, ScanUiLogic.PlaceholderText, StringComparison.Ordinal))
                {
                    continue;
                }

                keys.Add(key);
            }
        }

        return keys;
    }

    /// <summary>
    /// 与 <see cref="ResultComparer"/> 一致的码文本归一：去掉零宽字符/软连字符，再 Trim。
    /// Core 里的同名逻辑是私有的，这里保持同一份规则，保证「已识别 N 个码」与对比统计口径一致。
    /// </summary>
    private static string NormalizeCodeText(string? text)
    {
        if (string.IsNullOrEmpty(text))
        {
            return string.Empty;
        }

        var builder = new System.Text.StringBuilder(text.Length);
        foreach (var ch in text)
        {
            if (ch is >= '\u200B' and <= '\u200F' or '\u2060' or '\uFEFF' or '\u00AD')
            {
                continue;
            }

            builder.Append(ch);
        }

        return builder.ToString().Trim();
    }

    /// <summary>「本工具一侧」的来源文案：导入过文件就一直显示文件名，否则实时显示当前批次已识别的码数。</summary>
    private void UpdateCompareOursSourceText()
    {
        if (_oursSourcePath is not null)
        {
            return;
        }

        OursSourceText.Text = string.Format(
            CultureInfo.InvariantCulture,
            "当前批次（已识别 {0} 个码）",
            CountOwnCodes());
    }

    private void ScannerFile_Click(object sender, RoutedEventArgs e)
    {
        var dialog = new Microsoft.Win32.OpenFileDialog
        {
            Title = "选择扫描枪汇总 Excel",
            Filter = "Excel 工作簿 (*.xlsx)|*.xlsx|所有文件 (*.*)|*.*",
            CheckFileExists = true,
        };

        if (dialog.ShowDialog(this) != true)
        {
            return;
        }

        _scannerPath = dialog.FileName;
        ScannerFileText.Text = Path.GetFileName(_scannerPath);
        ScannerFileText.ToolTip = _scannerPath;

        // 换了扫描枪文件：旧的读取结果与对比结论都作废，等用户点「开始对比」重新算。
        ResetComparison();
        SetStatus("已选择扫描枪 Excel：" + Path.GetFileName(_scannerPath) + "；点「开始对比」开始核对。");
    }

    private void OursSource_Click(object sender, RoutedEventArgs e)
    {
        // 已经导入过文件：同一个按钮变成「改用当前批次」，点一下就能切回当前批次结果（不另加控件）。
        if (_oursSourcePath is not null)
        {
            _oursSourcePath = null;
            OursSourceBtn.Content = "导入本工具结果…";
            OursSourceText.ToolTip = null;
            UpdateCompareOursSourceText();
            ResetComparison();
            SetStatus("本工具一侧已改回当前批次结果；点「开始对比」重新核对。");
            return;
        }

        var dialog = new Microsoft.Win32.OpenFileDialog
        {
            Title = "选择本工具导出的扫码结果 Excel",
            Filter = "Excel 工作簿 (*.xlsx)|*.xlsx|所有文件 (*.*)|*.*",
            CheckFileExists = true,
        };

        if (dialog.ShowDialog(this) != true)
        {
            return;
        }

        _oursSourcePath = dialog.FileName;
        OursSourceBtn.Content = "改用当前批次";
        OursSourceText.Text = Path.GetFileName(_oursSourcePath);
        OursSourceText.ToolTip = _oursSourcePath;

        ResetComparison();
        SetStatus("本工具一侧改用：" + Path.GetFileName(_oursSourcePath) + "；点「开始对比」重新核对。");
    }

    private async void Compare_Click(object sender, RoutedEventArgs e)
    {
        if (_scannerPath is null)
        {
            SetStatus("请先选择扫描枪 Excel（.xlsx）再点「开始对比」。");
            return;
        }

        // 每次点「开始对比」都重新读扫描枪文件（可能重新导出成了同名文件），不用上次的缓存。
        await RunComparisonAsync(reloadScanner: true);
    }

    /// <summary>
    /// 跑一次对比：读本工具一侧（见 <see cref="ReadOwnCodes"/>）→ 读扫描枪 Excel
    /// （点「开始对比」时重读，只有勾选「忽略大小写」触发的重算才复用缓存）→ 按当前规则比对
    /// → 刷新三个清单、统计卡与条码列来源。读整本 xlsx 放在后台线程，几十 MB 也不会让界面假死；
    /// 失败只在状态栏提示，保留上次成功的结论（清掉会连「导出对比结果」一起作废）。
    /// </summary>
    private async Task RunComparisonAsync(bool reloadScanner)
    {
        var path = _scannerPath;
        if (path is null || _compareBusy)
        {
            return;
        }

        if (reloadScanner)
        {
            _scannerImport = null;
        }

        _compareBusy = true;
        SetCompareBusyUi(true);

        // 只有真的重读 Excel 才说「读取」；勾选「忽略大小写」触发的重算是复用缓存，只说重新对比。
        SetStatus(reloadScanner ? "正在读取扫描枪 Excel…" : "正在按新规则重新对比…");

        try
        {
            // _results 只在 UI 线程改动：先取快照，后台线程只用快照；导入文件则由后台线程自己读。
            var oursPath = _oursSourcePath;
            var ownSnapshot = oursPath is null ? _results.Values.ToList() : null;
            var cachedImport = _scannerImport;
            var revision = _resultsRevision;
            var generation = _compareGeneration;

            var (ours, scanner) = await Task.Run(() =>
            {
                var ownCodes = ReadOwnCodes(oursPath, ownSnapshot);

                // 必须传本工具的码：Core 的挑列规则要靠「命中本批次码的单元格数」判断哪一列是条码列。
                var import = cachedImport ?? ScannerWorkbookReader.Read(
                    path,
                    ownCodes.Select(code => code.Text).ToList());

                return (ownCodes, import);
            });

            // 「忽略大小写」在 await 之后读，保证结论与界面上的勾选状态一致。
            var options = new ComparisonOptions(CompareIgnoreCaseCheck.IsChecked == true);
            var result = ResultComparer.Compare(ours, scanner, options);

            // 读表期间删了行/重新识别/来了新结果（结果版本变），或换过来源/清空过对比（代次变）：
            // 这份快照已过期，丢掉本次结论（对比页签早已被 ResetComparison 清空，导出也保持关闭）。
            if (generation != _compareGeneration || revision != _resultsRevision)
            {
                SetStatus(StaleComparisonNotice + "。");
                return;
            }

            _scannerImport = scanner;
            _comparison = result;
            FillCompareRows(result);
            UpdateCompareStats(result, scanner);
            CompareExportBtn.IsEnabled = true;

            SetStatus(string.Format(
                CultureInfo.InvariantCulture,
                "对比完成：扫描枪 {0} 个码，本工具 {1} 个码，匹配 {2} 个，漏识别 {3} 个，本工具多出 {4} 个；先看「漏识别」。",
                result.ScannerTotal,
                result.OursTotal,
                result.MatchedCount,
                result.MissingInOurs.Count,
                result.ExtraInOurs.Count));
        }
        catch (Exception ex)
        {
            SetStatus("对比失败：" + DescribeCompareFailure(ex));
        }
        finally
        {
            _compareBusy = false;
            SetCompareBusyUi(false);
        }
    }

    /// <summary>对比进行中的界面锁：禁用三个会换来源/重算的按钮，结束后按当前选择恢复。</summary>
    private void SetCompareBusyUi(bool busy)
    {
        // 「本工具一侧」也必须锁：读表期间换来源会清空对比页签，在途结论回来就会盖回旧数据。
        ScannerFileBtn.IsEnabled = !busy;
        OursSourceBtn.IsEnabled = !busy;
        CompareBtn.IsEnabled = !busy && _scannerPath is not null;
    }

    /// <summary>
    /// 本工具一侧的数据源优先级：① 用户点「导入本工具结果…」选过文件 → 读该文件；
    /// ② 否则用当前批次结果（<paramref name="ownSnapshot"/> 为调用方在 UI 线程取的快照，后台线程不碰 <see cref="_results"/>），
    /// 直接复用 ResultAggregator 的去重合并结果（同一码只取一条，来源就是导出口径的「图名#图内序号」），不另写一套聚合。
    /// </summary>
    private IReadOnlyList<ComparisonCode> ReadOwnCodes(
        string? sourcePath,
        IReadOnlyList<ScanResult>? ownSnapshot)
    {
        if (sourcePath is not null)
        {
            return OwnResultWorkbookReader.Read(sourcePath);
        }

        var codes = new List<ComparisonCode>();
        foreach (var row in ResultAggregator.Aggregate(ownSnapshot ?? _results.Values.ToList(), DedupMode.Deduplicate))
        {
            // 与 CountOwnCodes 同一口径：归一后再判占位，零宽字符/首尾空白不当作另一个码。
            var text = NormalizeCodeText(row.Text);
            if (text.Length == 0 || string.Equals(text, ScanUiLogic.PlaceholderText, StringComparison.Ordinal))
            {
                continue;
            }

            codes.Add(new ComparisonCode(text, SplitSources(row.SourceImages)));
        }

        return codes;
    }

    /// <summary>聚合行的「来源图片」文本（<c>图名#序号；图名#序号</c>）拆回来源列表（展示口径与导出 Excel 一致）。</summary>
    private static IReadOnlyList<string> SplitSources(string sourceImages) =>
        string.IsNullOrEmpty(sourceImages)
            ? Array.Empty<string>()
            : sourceImages.Split('；', StringSplitOptions.RemoveEmptyEntries).ToList();

    private void FillCompareRows(ComparisonResult result)
    {
        _compareMissing.Clear();
        _compareExtra.Clear();
        _compareMatched.Clear();

        foreach (var item in result.MissingInOurs)
        {
            _compareMissing.Add(new CompareRow(
                item.Text,
                DescribeLocation(item.ScannerLocation),
                FormatSources(item.Sources),
                MissingSuggestion));
        }

        foreach (var item in result.ExtraInOurs)
        {
            // 「本工具多出」没有扫描枪位置，来源图片是当前批次/导入文件里的「图名#序号」。
            _compareExtra.Add(new CompareRow(
                item.Text,
                string.Empty,
                FormatSources(item.Sources),
                ExtraSuggestion));
        }

        foreach (var item in result.Matched)
        {
            _compareMatched.Add(new CompareRow(
                item.Text,
                DescribeLocation(item.ScannerLocation),
                FormatSources(item.Sources),
                string.Empty));
        }

        UpdateCompareEmptyHints();
    }

    private void UpdateCompareStats(ComparisonResult result, ScannerImportResult scanner)
    {
        CompareScannerCount.Text = result.ScannerTotal.ToString(CultureInfo.InvariantCulture);
        CompareOursCount.Text = result.OursTotal.ToString(CultureInfo.InvariantCulture);
        CompareMatchedCount.Text = result.MatchedCount.ToString(CultureInfo.InvariantCulture);
        CompareMissingCount.Text = result.MissingInOurs.Count.ToString(CultureInfo.InvariantCulture);
        CompareExtraCount.Text = result.ExtraInOurs.Count.ToString(CultureInfo.InvariantCulture);

        // 匹配率以扫描枪为基准（漏识别是重点）：匹配数 / 扫描枪条码数。
        CompareMatchRateText.Text = result.ScannerTotal > 0
            ? "匹配率 " + ((double)result.MatchedCount / result.ScannerTotal * 100)
                .ToString("0.0", CultureInfo.InvariantCulture) + "%"
            : "匹配率 —";

        var columns = scanner.UsedColumns.Count > 0
            ? string.Join("、", scanner.UsedColumns)
            : "未识别到条码列";
        CompareColumnsText.Text = string.Format(
            CultureInfo.InvariantCulture,
            "条码列：{0}；候选 {1} 个单元格{2}",
            columns,
            scanner.CandidateCount,
            scanner.SheetCount > 0
                ? string.Format(CultureInfo.InvariantCulture, "（共 {0} 个工作表）", scanner.SheetCount)
                : string.Empty);
    }

    /// <summary>
    /// 清空对比结论（保留「选了哪个文件」与「忽略大小写」规则）：换批次/换主题/关窗、选新文件、
    /// 识别结果变化都回到「选扫描枪 Excel 后点开始对比」的空态，避免旧结论对应到新的一批数据。
    /// 对比失败不清（见 <see cref="RunComparisonAsync"/>），否则上次成功的结论与导出能力会被一起作废。
    /// </summary>
    private void ResetComparison()
    {
        // 代次自增：正在读表的对比拿到的是旧代次，结束时会被丢弃，不会把旧结论盖回清空后的界面。
        _compareGeneration++;

        _comparison = null;
        _scannerImport = null;
        _compareMissing.Clear();
        _compareExtra.Clear();
        _compareMatched.Clear();
        _compareKeyword = string.Empty;

        if (CompareSearchBox is not null)
        {
            CompareSearchBox.Text = string.Empty;
        }

        CompareScannerCount.Text = "0";
        CompareOursCount.Text = "0";
        CompareMatchedCount.Text = "0";
        CompareMissingCount.Text = "0";
        CompareExtraCount.Text = "0";
        CompareMatchRateText.Text = "匹配率 —";
        CompareColumnsText.Text = "条码列：尚未对比";
        CompareExportBtn.IsEnabled = false;
        CompareBtn.IsEnabled = !_compareBusy && _scannerPath is not null;
        UpdateCompareEmptyHints();
    }

    private void UpdateCompareEmptyHints()
    {
        var notCompared = _comparison is null;

        CompareMissingEmpty.Text = notCompared
            ? NoComparisonHint
            : "没有漏识别：扫描枪里的码，本批次都识别到了。";
        CompareMissingEmpty.Visibility = _compareMissing.Count == 0 ? Visibility.Visible : Visibility.Collapsed;

        CompareExtraEmpty.Text = notCompared
            ? NoComparisonHint
            : "没有多出的码：本批次识别到的码，扫描枪里都有。";
        CompareExtraEmpty.Visibility = _compareExtra.Count == 0 ? Visibility.Visible : Visibility.Collapsed;

        // 「已匹配」带搜索：集合有数据但被关键字过滤空时给「换个关键字」的提示。
        var matchedEmpty = _compareMatchedView is null ? _compareMatched.Count == 0 : _compareMatchedView.IsEmpty;
        CompareMatchedEmpty.Text = _compareMatched.Count == 0
            ? (notCompared ? NoComparisonHint : "没有已匹配的码：扫描枪与本工具没有重合的码。")
            : "没有匹配的记录：换个关键字，或清空搜索框";
        CompareMatchedEmpty.Visibility = matchedEmpty ? Visibility.Visible : Visibility.Collapsed;
    }

    private async void CompareIgnoreCase_Changed(object sender, RoutedEventArgs e)
    {
        // 已有对比数据：勾选/取消立即按新规则重算（扫描枪数据还缓存着，不用重读整本）；
        // 还没结果就等用户点「开始对比」，正在读表则让这一次跑完（选项在读完后再取，结论仍与勾选一致）。
        if (_comparison is null || _scannerPath is null || _compareBusy)
        {
            return;
        }

        await RunComparisonAsync(reloadScanner: false);
    }

    private void CompareSearchBox_TextChanged(object sender, TextChangedEventArgs e)
    {
        var keyword = CompareSearchBox.Text ?? string.Empty;
        if (string.Equals(keyword, _compareKeyword, StringComparison.Ordinal))
        {
            return;
        }

        _compareKeyword = keyword;
        _compareMatchedView?.Refresh();
        UpdateCompareEmptyHints();
    }

    private void CompareExport_Click(object sender, RoutedEventArgs e)
    {
        var result = _comparison;
        if (result is null)
        {
            SetStatus("还没有对比结果，先点「开始对比」。");
            return;
        }

        try
        {
            var directory = _session?.BatchDirectory ?? OutputRoot;
            var path = ComparisonWorkbookExporter.Export(
                directory,
                result,
                _scannerPath is null ? null : Path.GetFileName(_scannerPath),
                DateTime.Now);

            SetStatus("已导出对比结果：" + path);
        }
        catch (Exception ex)
        {
            SetStatus("导出对比结果失败：" + DescribeCompareFailure(ex));
        }
    }

    /// <summary>
    /// 对比/导出对比的失败原因（只给原因，前缀由调用方的状态文案带）：
    /// <see cref="InvalidDataException"/> 由 Core 抛、消息已是中文，原样显示；文件被占用与权限是用户自己能处理的，
    /// 直接说怎么办；其它异常带原始消息。
    /// </summary>
    private static string DescribeCompareFailure(Exception ex)
    {
        if (ex is InvalidDataException)
        {
            return string.IsNullOrWhiteSpace(ex.Message)
                ? "文件无法读取或格式不支持，请确认是 .xlsx 并已关闭占用它的程序。"
                : ex.Message;
        }

        return ex switch
        {
            UnauthorizedAccessException => "没有权限读取该文件",
            IOException => "文件被占用或读取失败，请关闭 Excel 后重试",
            _ => string.IsNullOrWhiteSpace(ex.Message) ? "未知原因" : ex.Message,
        };
    }

    private static string DescribeLocation(string? location) =>
        string.IsNullOrWhiteSpace(location) ? "—" : location;

    /// <summary>来源列表 → 「图名#序号；图名#序号」文本（与导出 Excel 的「来源图片」列同一口径）。</summary>
    private static string FormatSources(IReadOnlyList<string>? sources) =>
        sources is null || sources.Count == 0 ? string.Empty : string.Join("；", sources);

    /// <summary>「已匹配」搜索：匹配码内容、扫描枪位置或来源图片（忽略大小写，空关键字一律命中）。</summary>
    private static bool MatchesCompareRow(CompareRow row, string? keyword)
    {
        var trimmed = keyword?.Trim();
        if (string.IsNullOrEmpty(trimmed))
        {
            return true;
        }

        return row.Text.Contains(trimmed, StringComparison.OrdinalIgnoreCase)
            || row.ScannerLocation.Contains(trimmed, StringComparison.OrdinalIgnoreCase)
            || row.Sources.Contains(trimmed, StringComparison.OrdinalIgnoreCase);
    }

    // ==================== 设置与清理（T6/T7） ====================

    /// <summary>本实例的输出根目录（起服务时探测可写目录；清理预览与「打开输出目录核实」都用它）。</summary>
    private string OutputRoot => _outputRoot ??= ResolveOutputRoot();

    private AppPreferences LoadPreferences()
    {
        try
        {
            return _preferencesStore.Load().Normalize();
        }
        catch (Exception)
        {
            return AppPreferences.Default;
        }
    }

    /// <summary>把偏好回填到概览页设置控件；程序化赋值期间屏蔽「改动即保存」，避免加载时反写文件。</summary>
    private void ApplyPreferences(AppPreferences preferences)
    {
        var controls = ScanUiLogic.ToControls(preferences);
        _preferences = preferences.Normalize();

        _prefsGuard = true;
        try
        {
            QualityCombo.SelectedIndex = controls.QualityIndex;
            SetSaveOriginalsChecked(controls.SaveOriginals);
            AutoExportCheck.IsChecked = controls.AutoExport;
            CleanupImageDaysBox.Text = controls.ImageDaysText;
            CleanupBatchDaysBox.Text = controls.BatchDaysText;
            AutoCleanupCheck.IsChecked = controls.AutoCleanupEnabled;
        }
        finally
        {
            _prefsGuard = false;
        }
    }

    /// <summary>改动即保存：500ms 防抖（回填与加载期间不触发）。</summary>
    private void QueuePreferencesSave()
    {
        if (_prefsGuard || _prefsSaveTimer is null)
        {
            return;
        }

        _prefsSaveTimer.Stop();
        _prefsSaveTimer.Start();
    }

    /// <summary>
    /// 把概览页控件值写回 preferences.json：非法值按 <see cref="AppPreferences.Normalize"/> 归一（落盘的一定是合法值）。
    /// 这里<b>不回写</b>文本框：500ms 防抖期间用户可能正在键入，回填会打断输入；
    /// 空文本视为「还没输完」，由 <see cref="ScanUiLogic.FromControls"/> 回退到当前偏好，不会被保存成 0。
    /// </summary>
    private void SavePreferencesFromUi()
    {
        if (_prefsGuard || _windowClosed)
        {
            return;
        }

        var preferences = ScanUiLogic.FromControls(
            CleanupImageDaysBox.Text,
            CleanupBatchDaysBox.Text,
            AutoCleanupCheck.IsChecked == true,
            SelectedMaxEdge(),
            SaveOriginalsCheck.IsChecked == true,
            AutoExportCheck.IsChecked == true,
            _preferences);

        if (preferences == _preferences)
        {
            return;
        }

        _preferences = preferences;
        try
        {
            _preferencesStore.Save(preferences);
        }
        catch (Exception ex)
        {
            SetStatus("保存设置失败（本次使用不受影响）：" + ex.Message);
        }
    }

    /// <summary>立即落盘（跳过 500ms 防抖）：起批次、自动清理入口与关窗前都要先写一次，避免后续读到旧偏好。</summary>
    private void FlushPreferencesSave()
    {
        if (_prefsSaveTimer.IsEnabled)
        {
            _prefsSaveTimer.Stop();
        }

        SavePreferencesFromUi();
    }

    /// <summary>
    /// 天数框归一化回填：只在失焦/回车时做（键入过程中不回填，否则会打断输入）；
    /// 空文本视为「输入中」，既不回填也不改偏好。
    /// </summary>
    private void NormalizeCleanupDaysText()
    {
        if (_prefsGuard || _windowClosed)
        {
            return;
        }

        var imageText = ScanUiLogic.NormalizeDaysText(CleanupImageDaysBox.Text, _preferences.ImageRetentionDays);
        var batchText = ScanUiLogic.NormalizeDaysText(CleanupBatchDaysBox.Text, _preferences.BatchRetentionDays);
        if (imageText is null && batchText is null)
        {
            return;
        }

        _prefsGuard = true;
        try
        {
            if (imageText is not null)
            {
                CleanupImageDaysBox.Text = imageText;
            }

            if (batchText is not null)
            {
                CleanupBatchDaysBox.Text = batchText;
            }
        }
        finally
        {
            _prefsGuard = false;
        }
    }

    private void CleanupDaysBox_LostFocus(object sender, RoutedEventArgs e)
    {
        // 失焦：先落盘拿到最新偏好，再按归一值回填界面。
        FlushPreferencesSave();
        NormalizeCleanupDaysText();
    }

    private void CleanupDaysBox_KeyDown(object sender, System.Windows.Input.KeyEventArgs e)
    {
        if (e.Key != System.Windows.Input.Key.Enter)
        {
            return;
        }

        FlushPreferencesSave();
        NormalizeCleanupDaysText();
        e.Handled = true;
    }

    private void CleanupDaysBox_TextChanged(object sender, System.Windows.Controls.TextChangedEventArgs e) =>
        QueuePreferencesSave();

    private void AutoCleanup_Changed(object sender, RoutedEventArgs e) => QueuePreferencesSave();

    private void AutoExport_Changed(object sender, RoutedEventArgs e) => QueuePreferencesSave();

    /// <summary>
    /// 「立即清理」：弹窗选 7/14/30/60/180 天 → 实时预览「将清理 N 份记录（整批目录）」→
    /// 可跳转输出目录核实 → 确认后按计划执行（只移入回收站），完成后提示并更新「上次清理结果」。
    /// </summary>
    private async void CleanupNow_Click(object sender, RoutedEventArgs e)
    {
        if (_cleanupBusy)
        {
            return;
        }

        var currentBatchPath = _session?.BatchDirectory;
        var outputRoot = OutputRoot;
        var days = ScanUiLogic.RetentionDaysOptions[2]; // 默认 30 天

        var preview = new TextBlock
        {
            FontSize = 16,
            Margin = new Thickness(0, 8, 0, 0),
            TextWrapping = TextWrapping.Wrap,
        };

        var hint = new TextBlock
        {
            FontSize = 12,
            Margin = new Thickness(0, 4, 0, 0),
            TextWrapping = TextWrapping.Wrap,
            Text = "清理只把批次目录移入回收站（可从回收站恢复）；当天批次与当前批次永不清理。",
        };

        var openOutput = new Button { Content = "打开输出目录核实", Width = 140, Height = 34 };
        ApplyStyle(openOutput, "ButtonDefault");

        var confirm = new Button { Content = "确认清理", Width = 100, Height = 34, Margin = new Thickness(8, 0, 0, 0), IsDefault = true };
        ApplyStyle(confirm, "ButtonPrimary");
        ApplyForeground(confirm, "ButtonTextBrush");

        var cancel = new Button { Content = "取消", Width = 90, Height = 34, Margin = new Thickness(8, 0, 0, 0), IsCancel = true };
        ApplyStyle(cancel, "ButtonDefault");

        var daysPanel = new WrapPanel { Margin = new Thickness(0, 4, 0, 0) };

        void RefreshPreview()
        {
            try
            {
                var plan = BuildCleanupPlan(DateTime.Now, days, currentBatchPath);

                // 只统计还存在的目录：已被删/被移走的批次不算进「将清理」，预览数字才可信。
                var count = ScanUiLogic.CountExistingCleanupRecords(plan);
                preview.Text = ScanUiLogic.CleanupDescription(count);
                confirm.IsEnabled = count > 0;
            }
            catch (Exception ex)
            {
                preview.Text = "统计失败：" + ex.Message;
                confirm.IsEnabled = false;
            }
        }

        foreach (var option in ScanUiLogic.RetentionDaysOptions)
        {
            var radio = new RadioButton
            {
                Content = option + " 天",
                GroupName = "CleanupDays",
                Margin = new Thickness(0, 0, 16, 0),
                IsChecked = option == days,
                VerticalAlignment = VerticalAlignment.Center,
            };
            radio.Checked += (_, _) =>
            {
                days = option;
                RefreshPreview();
            };
            daysPanel.Children.Add(radio);
        }

        var buttons = new DockPanel { Margin = new Thickness(0, 16, 0, 0), LastChildFill = false };
        DockPanel.SetDock(confirm, Dock.Right);
        DockPanel.SetDock(cancel, Dock.Right);
        buttons.Children.Add(confirm);
        buttons.Children.Add(cancel);
        buttons.Children.Add(openOutput);

        var content = new StackPanel { Margin = new Thickness(16) };
        content.Children.Add(new TextBlock
        {
            Text = "选择清理多少天以前的记录（一个批次目录算一份记录）：",
            TextWrapping = TextWrapping.Wrap,
        });
        content.Children.Add(daysPanel);
        content.Children.Add(preview);
        content.Children.Add(hint);
        content.Children.Add(buttons);

        var dialog = new Window
        {
            Title = "立即清理",
            Owner = this,
            WindowStartupLocation = WindowStartupLocation.CenterOwner,
            SizeToContent = SizeToContent.Height,
            Width = 480,
            ResizeMode = ResizeMode.NoResize,
            ShowInTaskbar = false,
            FontSize = 14,
            Content = content,
        };

        if (Application.Current?.TryFindResource("BackgroundBrush") is Brush background)
        {
            dialog.Background = background;
        }

        var confirmed = false;
        confirm.Click += (_, _) =>
        {
            confirmed = true;
            dialog.Close();
        };
        cancel.Click += (_, _) => dialog.Close();
        openOutput.Click += (_, _) => TryOpenDirectory(outputRoot);

        RefreshPreview();
        dialog.ShowDialog();

        if (!confirmed)
        {
            SetStatus("已取消清理，未删除任何文件。");
            return;
        }

        await ExecuteCleanupAsync(days, currentBatchPath);
    }

    /// <summary>
    /// 执行清理计划：计划在确认时刻重新算一次，保证预览数字与实际删除同一口径；删除只走回收站。
    /// 删除在后台 STA 线程执行（<see cref="RecycleBinDeleteStrategy"/> 走 SHFileOperation，需要 STA），
    /// 批次多时界面不会卡死；完成后按「计划 / 实际清理」差异提示。
    /// </summary>
    private async Task ExecuteCleanupAsync(int days, string? currentBatchPath)
    {
        _cleanupBusy = true;
        CleanupNowBtn.IsEnabled = false;

        try
        {
            var plan = BuildCleanupPlan(DateTime.Now, days, currentBatchPath);
            var planned = ScanUiLogic.CountExistingCleanupRecords(plan);

            // 没有符合「N 天以前」的记录时不删批次，但缓存照清（导出中断留下的临时文件与批次无关）。
            RetentionResult? result = null;
            if (planned > 0)
            {
                SetStatus($"正在清理 {planned} 份记录（移入回收站）…");
                result = await RunCleanupAsync(plan);
            }

            var cache = await CleanupCacheAsync();

            var deleted = result is null ? 0 : result.DeletedImages + result.DeletedBatches;
            var failed = result?.Failures.Count ?? 0;
            var outcome = "批次：" + ScanUiLogic.DescribeCleanupOutcome(planned, deleted, failed)
                + "；" + DescribeCacheCleanup(cache);
            UpdateCleanupResult(result, DateTime.Now, cache);

            if (failed == 0 && cache is not null)
            {
                // 批次删了才提回收站；只清缓存时（批次 0 份）不提，避免误导。
                var recoverTip = deleted > 0 ? "（批次目录可从回收站恢复）" : string.Empty;
                SetStatus("清理成功：" + outcome + recoverTip + "。");
                HandyControl.Controls.MessageBox.Show(
                    "清理成功：" + outcome + recoverTip,
                    "立即清理",
                    MessageBoxButton.OK,
                    MessageBoxImage.Information);
                return;
            }

            if (failed == 0)
            {
                // 批次已完成（或没有可清批次），仅缓存清理异常：不能提示「清理成功」。
                SetStatus("批次已完成；缓存清理失败，详见日志。");
                HandyControl.Controls.MessageBox.Show(
                    "批次已完成；缓存清理失败，详见日志。",
                    "清理结果",
                    MessageBoxButton.OK,
                    MessageBoxImage.Warning);
                return;
            }

            var detail = string.Join(
                "；",
                result!.Failures.Take(3).Select(f => DescribeCleanupFailure(f)));

            // 失败项逐条记录不中断：这里汇总提示，剩下的留给「上次清理结果」与重试。
            SetStatus("清理完成：" + outcome + "（可能被占用，可稍后重试）。");
            HandyControl.Controls.MessageBox.Show(
                "清理完成：" + outcome + "。" + Environment.NewLine
                    + "失败项（最多列 3 条）：" + detail,
                "清理结果",
                MessageBoxButton.OK,
                MessageBoxImage.Warning);
        }
        catch (Exception ex)
        {
            SetStatus("清理失败：" + ex.Message);
            ShowHint("清理失败：" + ex.Message);
        }
        finally
        {
            _cleanupBusy = false;
            CleanupNowBtn.IsEnabled = true;
        }
    }

    /// <summary>
    /// 在后台 STA 线程执行删除：SHFileOperation（移入回收站）要求 STA 线程，
    /// 这里每次创建一个专用的后台 STA 线程（带消息泵语义的 STA 公寓），避免占用界面线程或线程池 MTA 线程。
    /// </summary>
    private static Task<RetentionResult> RunCleanupAsync(RetentionPlan plan)
    {
        var completion = new TaskCompletionSource<RetentionResult>(TaskCreationOptions.RunContinuationsAsynchronously);
        var thread = new Thread(() =>
        {
            try
            {
                completion.TrySetResult(new RetentionCleaner(new RecycleBinDeleteStrategy()).Execute(plan));
            }
            catch (Exception ex)
            {
                completion.TrySetException(ex);
            }
        })
        {
            IsBackground = true,
            Name = "barcode-cleanup",
        };

        thread.SetApartmentState(ApartmentState.STA);
        thread.Start();
        return completion.Task;
    }

    /// <summary>
    /// 启动后按偏好静默自动清理一次：<see cref="AppPreferences.AutoCleanupEnabled"/> 关闭时不动；
    /// 一分钟内只跑一次；任何异常只写 cleanup.log，不影响启动。
    /// </summary>
    private async Task AutoCleanupAsync()
    {
        // 清理入口先落盘（跳过防抖）再读偏好：刚取消「自动清理」就点新批次时不能按旧偏好清理一次。
        FlushPreferencesSave();

        var now = DateTime.Now;
        if (_lastAutoCleanupAt is { } last && now - last < TimeSpan.FromMinutes(1))
        {
            return;
        }

        _lastAutoCleanupAt = now;

        var preferences = _preferences;
        if (!preferences.AutoCleanupEnabled)
        {
            return;
        }

        var currentBatchPath = _session?.BatchDirectory;
        try
        {
            // 枚举批次目录可能遍历很多目录：放到后台线程，避免启动瞬间卡住界面。
            var folders = await Task.Run(() => EnumerateBatches(currentBatchPath));
            var plan = RetentionPolicy.Plan(
                folders,
                now,
                preferences.ImageRetentionDays,
                preferences.BatchRetentionDays,
                currentBatchPath);

            var planned = ScanUiLogic.CountExistingCleanupRecords(plan);
            RetentionResult? result = planned == 0 ? null : await RunCleanupAsync(plan);

            // 批次清理之后紧接着清缓存（7 天前的临时文件），与批次有没有东西可清无关。
            var cache = await CleanupCacheAsync();
            var cacheText = DescribeCacheCleanup(cache);

            var deleted = result is null ? 0 : result.DeletedImages + result.DeletedBatches;
            var failed = result?.Failures.Count ?? 0;

            if (result is null)
            {
                AppendCleanupLog(string.Format(
                    CultureInfo.InvariantCulture,
                    "自动清理：没有满足条件的记录（图片保留 {0} 天 / 整批保留 {1} 天）；{2}",
                    preferences.ImageRetentionDays,
                    preferences.BatchRetentionDays,
                    cacheText));
            }
            else
            {
                AppendCleanupLog(string.Format(
                    CultureInfo.InvariantCulture,
                    "自动清理完成：计划 {0} 份记录，成功 {1} 份，失败 {2} 份{3}；{4}",
                    planned,
                    deleted,
                    failed,
                    failed == 0
                        ? string.Empty
                        : "；失败项：" + string.Join("；", result.Failures.Select(f => DescribeCleanupFailure(f))),
                    cacheText));
            }

            UpdateCleanupResult(result, DateTime.Now, cache);

            if (failed > 0)
            {
                SetStatus($"自动清理完成：移入回收站 {deleted} 份记录，{failed} 份失败（详见 cleanup.log）。");
            }
        }
        catch (Exception ex)
        {
            AppendCleanupLog("自动清理异常：" + ex.Message);
        }
    }

    /// <summary>手动清理计划：按「days 天以前」口径统计清理范围内全部批次目录（整批目录删除优先）。</summary>
    private RetentionPlan BuildCleanupPlan(DateTime now, int days, string? currentBatchPath) =>
        ScanUiLogic.PlanCleanup(EnumerateBatches(currentBatchPath), now, days, currentBatchPath);

    /// <summary>枚举清理范围内的批次目录：当前批次所在输出根 + 回退根（都只在存在时处理）。</summary>
    private IReadOnlyList<BatchFolder> EnumerateBatches(string? currentBatchPath)
    {
        var folders = new List<BatchFolder>();

        foreach (var root in CleanupRoots(currentBatchPath))
        {
            string[] children;
            try
            {
                children = Directory.GetDirectories(root);
            }
            catch (Exception)
            {
                continue;
            }

            foreach (var child in children)
            {
                try
                {
                    folders.Add(BatchFolder.FromDirectory(child));
                }
                catch (Exception)
                {
                    // 目录刚好被删/无权限：跳过，不影响其它记录。
                }
            }
        }

        return folders;
    }

    private IReadOnlyList<string> CleanupRoots(string? currentBatchPath)
    {
        var roots = new List<string>();

        void AddRoot(string? path)
        {
            if (string.IsNullOrWhiteSpace(path))
            {
                return;
            }

            string full;
            try
            {
                full = Path.GetFullPath(path);
            }
            catch (Exception)
            {
                return;
            }

            if (!Directory.Exists(full)
                || roots.Any(r => string.Equals(r, full, StringComparison.OrdinalIgnoreCase)))
            {
                return;
            }

            roots.Add(full);
        }

        if (!string.IsNullOrWhiteSpace(currentBatchPath))
        {
            AddRoot(Path.GetDirectoryName(currentBatchPath));
        }

        foreach (var candidate in BatchPaths.DefaultCandidates())
        {
            AddRoot(candidate);
        }

        return roots;
    }

    private void UpdateCleanupResult(RetentionResult? result, DateTime at, CacheMaintenance.CacheCleanupResult? cache)
    {
        var deleted = result is null ? 0 : result.DeletedImages + result.DeletedBatches;
        var failed = result?.Failures.Count ?? 0;
        CleanupLastResultText.Text = ScanUiLogic.DescribeLastCleanup(at, deleted, failed)
            + "；" + DescribeCacheCleanup(cache);
    }

    /// <summary>
    /// 清理缓存里 7 天前的临时文件：导出与对比导出先写 <c>&lt;程序目录&gt;\cache</c> 再原子替换，
    /// 程序中断会留下临时文件。异常只写 cleanup.log（返回 null，由调用方在提示里说明）。
    /// </summary>
    private static Task<CacheMaintenance.CacheCleanupResult?> CleanupCacheAsync() => Task.Run<CacheMaintenance.CacheCleanupResult?>(() =>
    {
        try
        {
            return CacheMaintenance.DeleteOlderThan(CachePaths.EnsureRoot(), CacheCleanupAge, DateTime.Now);
        }
        catch (Exception ex)
        {
            AppendCleanupLog("缓存清理异常：" + ex.Message);
            return null;
        }
    });

    /// <summary>缓存清理结果的中文摘要（与批次提示用「；」拼在一起）。</summary>
    private static string DescribeCacheCleanup(CacheMaintenance.CacheCleanupResult? result) =>
        result is null
            ? "缓存：清理失败（详见 cleanup.log）"
            : "缓存：" + CacheMaintenance.Describe(result);

    private static string DescribeCleanupFailure(RetentionFailure failure)
    {
        var name = Path.GetFileName(Path.TrimEndingDirectorySeparator(failure.Path));
        return string.IsNullOrEmpty(name) ? failure.Path + "：" + failure.Reason : name + "：" + failure.Reason;
    }

    /// <summary>追加一条清理日志到 <c>%AppData%\BarcodeScanGui\cleanup.log</c>（写失败不影响启动与清理）。</summary>
    private static void AppendCleanupLog(string message)
    {
        try
        {
            var directory = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
                AppPreferencesStore.FolderName);

            Directory.CreateDirectory(directory);
            File.AppendAllText(
                Path.Combine(directory, "cleanup.log"),
                string.Format(
                    CultureInfo.InvariantCulture,
                    "[{0:yyyy-MM-dd HH:mm:ss}] {1}{2}",
                    DateTime.Now,
                    message,
                    Environment.NewLine));
        }
        catch (Exception)
        {
            // 记日志失败不影响清理结果。
        }
    }

    private void TryOpenDirectory(string path)
    {
        try
        {
            Process.Start(new ProcessStartInfo("explorer.exe", "\"" + path + "\"")
            {
                UseShellExecute = true,
            });
            SetStatus("已在资源管理器打开输出目录：" + path);
        }
        catch (Exception ex)
        {
            SetStatus("打开输出目录失败：" + ex.Message);
        }
    }

    /// <summary>缓存目录只读文案（启动时填一次）：路径过长时由省略号截断，完整路径在工具提示里。</summary>
    private void ShowCachePath()
    {
        var root = CachePaths.Root;
        CachePathText.Text = "缓存目录：" + root + "（临时文件自动清理 7 天前的）";
        CachePathText.ToolTip = root;
    }

    private void OpenCache_Click(object sender, RoutedEventArgs e)
    {
        try
        {
            var root = CachePaths.EnsureRoot();
            Process.Start(new ProcessStartInfo("explorer.exe", "\"" + root + "\"")
            {
                UseShellExecute = true,
            });
            SetStatus("已打开缓存目录：" + root);
        }
        catch (Exception ex)
        {
            SetStatus("打开缓存目录失败：" + ex.Message);
            ShowHint("打开缓存目录失败：" + ex.Message);
        }
    }

    private static void ApplyStyle(FrameworkElement element, string resourceKey)
    {
        if (Application.Current?.TryFindResource(resourceKey) is Style style)
        {
            element.Style = style;
        }
    }

    private static void ApplyForeground(System.Windows.Controls.Control control, string resourceKey)
    {
        if (Application.Current?.TryFindResource(resourceKey) is Brush brush)
        {
            control.Foreground = brush;
        }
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
        ExportExcelBtn.IsEnabled = enabled;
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

    private async void Export_Click(object sender, RoutedEventArgs e)
    {
        // 导出期间按钮已禁用；这里再挡一次连点/键盘触发，避免重复进入导出流程。
        if (_exporting)
        {
            return;
        }

        await ExportAsync(auto: false);
    }

    /// <summary>
    /// 导出入口（手动 / 完成 / 60 秒静默）：先拿闸门保证并发只导一次，再等上传与识别全部结束，最后原子落盘。
    /// 单次失败只提示并保留闸门可重试，不影响后续自动导出触发。
    /// 导出期间 <see cref="_exportTask"/> 记录在途任务，关窗要先等它（有上限）再释放会话。
    /// </summary>
    private async Task<bool> ExportAsync(bool auto)
    {
        var session = _session;
        if (session is null)
        {
            if (!auto)
            {
                SetStatus("上传服务未启动，暂时无法导出。");
            }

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

        var task = RunExportAsync(session, auto, exportGeneration);
        _exportTask = task;
        try
        {
            return await task;
        }
        finally
        {
            _exportTask = null;
        }
    }

    /// <summary>
    /// 真正导出：先上界面锁（导出期间不允许「新批次」「保存原图」「去重模式」「换主题」改动状态），
    /// 再等静默窗口结束，最后把当前结果快照写成 Excel，避免清空结果或销毁会话后写出空表格。
    /// </summary>
    private async Task<bool> RunExportAsync(ScanSession session, bool auto, int exportGeneration)
    {
        SetExportingUi(true);
        var success = false;

        try
        {
            if (!auto)
            {
                SetStatus("正在导出 Excel…（等待在途上传与识别结束）");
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
            SetExportingUi(false);
            UpdateStatusLamp();
        }

        return success;
    }

    /// <summary>
    /// 导出期间的界面锁：禁用会清空结果/销毁会话/改导出参数的控件，并在状态栏提示「正在导出…」；
    /// 导出结束（成功或失败）后按会话状态恢复。
    /// </summary>
    private void SetExportingUi(bool exporting)
    {
        _exporting = exporting;

        if (exporting)
        {
            NewBatchBtn.IsEnabled = false;
            SaveOriginalsCheck.IsEnabled = false;
            DedupCombo.IsEnabled = false;
            ThemeBtn.IsEnabled = false;
            ExportExcelBtn.IsEnabled = false;
            SetStatus("正在导出 Excel…（等待在途上传与识别结束）");
            return;
        }

        DedupCombo.IsEnabled = true;
        ThemeBtn.IsEnabled = true;
        SetControlsEnabled(_session is not null);
    }

    /// <summary>关窗/换肤前等在途导出结束（最多 <paramref name="timeout"/>，超时则直接继续停止服务）。</summary>
    private async Task WaitExportAsync(TimeSpan timeout)
    {
        var pending = _exportTask;
        if (pending is null)
        {
            return;
        }

        var completed = await Task.WhenAny(pending, Task.Delay(timeout));
        if (completed != pending)
        {
            SetStatus("导出仍在进行，已到等待上限，直接停止服务；未写完的文件可能不完整。");
        }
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

        // 只有真正成功才更新“本窗口加过规则”的端口集合；移除失败时保留，下次释放再试。
        if (result.Success)
        {
            if (enable)
            {
                _allowedPorts.Add(port);
            }
            else
            {
                _allowedPorts.Remove(port);
            }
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
            // 记住用户的主动选择（进程级）：新批次/端口变化/换肤重建窗口后都沿用，不静默复原成勾选。
            FirewallPreference.Enabled = enable;
            NetworkHint.Visibility = Visibility.Collapsed;
            SetStatus(result.Message);
        }
        else
        {
            ShowHint(result.Message);
            SetStatus("防火墙规则处理失败，可继续使用；若手机打不开页面请手动放行本程序。");
        }
    }

    /// <summary>
    /// 起服务/换端口后同步防火墙：先清掉本工具给旧端口加的规则，再按进程级偏好给当前端口设置。
    /// 偏好来自 <see cref="FirewallPreference"/>（用户主动取消过就一直保持取消，不会被「默认放行」覆盖）。
    /// </summary>
    private async Task<FirewallRuleResult> SyncFirewallAsync()
    {
        var session = _session;
        if (session is null)
        {
            return new FirewallRuleResult(false, false, "上传服务未启动，暂不能设置防火墙规则。");
        }

        var port = session.Port;

        // 端口已变化：旧端口规则不再需要，逐个移除避免规则累积（失败保留在集合里，下次再试）。
        foreach (var stale in _allowedPorts.Where(p => p != port).ToList())
        {
            try
            {
                var removed = await Task.Run(() => FirewallRules.RemoveRule(stale));
                if (removed.Success)
                {
                    _allowedPorts.Remove(stale);
                }
            }
            catch (Exception)
            {
                // 清理旧规则失败不影响新端口放行。
            }
        }

        return await ApplyFirewallAsync(port, FirewallPreference.Enabled);
    }

    /// <summary>释放会话时移除本工具自建的规则（<c>BarcodeScan-&lt;端口&gt;</c>），避免关窗/换肤后残留放行。</summary>
    private async Task RemoveFirewallRulesAsync()
    {
        if (_allowedPorts.Count == 0)
        {
            return;
        }

        var ports = _allowedPorts.ToList();
        try
        {
            var result = await Task.Run(() => FirewallRules.RemoveRules(ports));
            if (result.Success)
            {
                _allowedPorts.Clear();
            }
        }
        catch (Exception)
        {
            // 移除失败就留在集合里，下次释放会话/换端口时再试。
        }
    }

    /// <summary>程序化回填防火墙勾选时必须屏蔽事件，否则会当成用户主动选择而改写进程级偏好。</summary>
    private void SetFirewallCheckChecked(bool value)
    {
        _firewallGuard = true;
        try
        {
            FirewallCheck.IsChecked = value;
        }
        finally
        {
            _firewallGuard = false;
        }
    }

    /// <summary>界面当前画质档位的实际最长边上限（默认原图 0）。</summary>
    private int SelectedMaxEdge() =>
        QualityCombo.SelectedItem is QualityOption option
            ? ScanUiLogic.NormalizeMaxEdge(option.MaxEdge)
            : ScanUiLogic.DefaultMaxEdge;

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
                _ = await SyncFirewallAsync();
                return;
            }

            SetStatus(save
                ? $"已开启保存原图：新上传的照片归档到 {session.ImagesDirectory}"
                : "已关闭保存原图：新上传的照片只用于识别，识别完成后立即删除。");

            QueuePreferencesSave();

            // 重启可能换了端口：旧端口规则要清掉，新端口按用户意愿重新设置。
            var firewall = await SyncFirewallAsync();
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
        // 画质改动即保存（含会话未启动时改档位：下次启动沿用）。
        QueuePreferencesSave();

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

        // 导出进行中会清空 _results / 销毁会话，此时开新批次会写出空表：按钮已禁用，这里再挡一次。
        if (_exporting)
        {
            SetStatus("正在导出 Excel…，请等导出结束后再开新批次。");
            return;
        }

        NewBatchBtn.IsEnabled = false;
        var saveOriginals = SaveOriginalsCheck.IsChecked == true;

        try
        {
            // 先停旧会话（等队列与 worker 收尾），再起新会话：端口与 token 重新生成。
            await DisposeSessionAsync();

            _rows.Clear();
            _results.Clear();
            _pendingReidentify.Clear();
            _exportGate.ResetBatch();
            _lastUploadCount = 0;
            InvalidateOwnCodeCount();
            ResetComparison();
            UpdateEmptyHint();
            UpdateStats();

            SetSaveOriginalsChecked(saveOriginals);

            // 旧端口的防火墙规则在释放会话时已清掉；用户主动取消过放行则保持取消。
            await StartSessionAsync();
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

            InvalidateOwnCodeCount();
            RenumberRows();
            UpdateEmptyHint();
            UpdateStats();

            // 识别结果变了：旧对比结论不再对应这批数据，清空并提示重新对比（导出对比结果随之关闭）。
            ResetComparison();

            foreach (var name in available)
            {
                _pendingReidentify.Add(name);
            }

            await session.ReidentifyAsync(available);
            SetStatus($"已重新识别 {available.Count} 张图片，识别完成后结果表会按上传顺序更新；{ChangedResultsNotice}。");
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

        InvalidateOwnCodeCount();
        RenumberRows();
        UpdateEmptyHint();
        UpdateStats();

        // 删掉行就是改了识别结果：旧对比结论不再成立，清空并提示重新对比。
        ResetComparison();
        SetStatus($"已删除 {selected.Count} 行，导出的 Excel 不再包含这些内容；{ChangedResultsNotice}。");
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
        // 导出进行中禁止换肤：换肤会销毁会话并清空结果，正在写的 Excel 会变成空表或半成品。
        if (_exporting || _exportTask is not null)
        {
            SetStatus("正在导出 Excel…，请等导出结束后再更换主题。");
            return;
        }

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
            SetStatus(StopNoticeText + "（更换主题）；旧批次文件：" + batchDirectory);
            Title = "手机拍码批量汇总（正在停止服务…）";
        }

        // 换肤会重建主窗口：先等在途导出、再释放本窗口的上传服务与 worker，避免新窗口抢不到端口。
        await WaitExportAsync(ExportWaitBeforeStop);
        SetStatus(StopNoticeText);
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

        if (session is not null)
        {
            session.LinkChanged -= OnSessionLinkChanged;
            session.BatchDone -= OnSessionBatchDone;
            await session.DisposeAsync();
        }

        // 会话结束：移除本工具自建的放行规则（含旧端口），避免关窗/换肤/新批次后规则累积与残留放行。
        await RemoveFirewallRulesAsync();
    }

    protected override void OnClosing(CancelEventArgs e)
    {
        // 端口与 worker 必须 await 释放完成后再真正关窗（首轮 Cancel，释放后再 Close）。
        // 启动过程中关窗：置 _windowClosed，StartSessionAsync 会自行释放刚建好的会话。
        // 关窗一开始就把标题与状态栏切成「正在停止服务…」，让用户看到进度而不是像卡死。
        if (!_closingConfirmed)
        {
            _closingConfirmed = true;

            // 停手不足 500ms 就关窗：先把还没落盘的设置写一次，避免这次改动丢失。
            FlushPreferencesSave();

            _windowClosed = true;
            _timer.Stop();
            _autoExportTimer.Stop();
            _prefsSaveTimer.Stop();
            Title = "手机拍码批量汇总（正在停止服务…）";
            SetStatus(StopNoticeText);

            if (_session is not null || _exportTask is not null || _allowedPorts.Count > 0)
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
            // 先等在途导出写完（最多 10 秒，超时直接继续），再释放会话，避免关窗写出空表/半成品。
            await WaitExportAsync(ExportWaitBeforeStop);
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
        _prefsSaveTimer.Stop();
        base.OnClosed(e);
    }

    /// <summary>输出根目录：程序目录下 <c>output</c> 可写优先，否则回退 <c>%USERPROFILE%\Documents\BarcodeScan</c>。</summary>
    private static string ResolveOutputRoot() => BatchPaths.ResolveOutputRoot();
}

