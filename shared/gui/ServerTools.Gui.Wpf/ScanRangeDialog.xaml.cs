using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Input;
using System.Windows.Media;
using ServerTools.Gui.Core;

namespace ServerTools.Gui.Wpf;

/// <summary>
/// 共享「扫描 BMC — 选择候选设备」弹窗：输入扫描范围（前三位/CIDR，逗号分隔，留空=本机），
/// 经注入的 <see cref="IDiscoverScanService"/> 执行脚本并把统一 <see cref="DiscoverResult"/> 呈现为候选列表；
/// 选中「已发现/需登录」行后把该行的 <c>LoginBase</c> 回填调用方。
/// 两者（Config/Linux=口令框/超时框/「登录」列 的差异）由 <see cref="ScanRangeDialogOptions"/> 的开关控制。
/// 有意收敛：统一契约的 scanned[] 无身份字段（vendor/product/serial/base），故行一律由 candidates 构建（Found=true），
/// 不复现原版“优先展示 scanned 明细”的分支。
/// </summary>
public partial class ScanRangeDialog : HandyControl.Controls.Window
{
    private readonly ScanRangeDialogOptions _options;
    private bool _busy;
    private CancellationTokenSource? _cts;

    /// <summary>选中候选的登录地址（取消/未选中时为 null）。</summary>
    public string? SelectedBase { get; private set; }

    /// <summary>回填时使用的账号（= 本次扫描账号）。</summary>
    public string SelectedUser { get; private set; } = "";

    /// <summary>用户原始输入文本（不补全，供调用方按原样记忆与回填）。</summary>
    public string RawRangesText => RangesBox.Text?.Trim() ?? "";

    /// <summary>用户本次输入的扫描范围（读取输入框当前文本，关闭时即使未选中/未发现也可持久化）。</summary>
    public IReadOnlyList<string> ScanRanges => ScanRangeParser.Parse(RangesBox.Text);

    /// <summary>最近一次扫描得到的候选（供调用方按序列号匹配找回）。</summary>
    public IReadOnlyList<DiscoverCandidate> Candidates { get; private set; } = Array.Empty<DiscoverCandidate>();

    /// <summary>有效扫描口令：显示口令框时取输入框，否则回退到选项中的默认口令（可为空）。</summary>
    public string ScanPassword => _options.ShowPasswordBox ? ScanPassBox.Password : (_options.Password ?? "");

    private ScanRangeDialog(ScanRangeDialogOptions options)
    {
        InitializeComponent();
        _options = options;
        SelectedUser = options.User;
        AccountText.Text = "扫描账号：" + options.User;
        RangesBox.Text = string.Join(",", options.Ranges);
        ScanPassBox.Password = options.Password ?? "";
        ScanPassBox.Visibility = options.ShowPasswordBox ? Visibility.Visible : Visibility.Collapsed;
        TimeoutBox.Visibility = options.ShowTimeoutBox ? Visibility.Visible : Visibility.Collapsed;
        LoginColumn.Visibility = options.ShowLoginButtonColumn ? Visibility.Visible : Visibility.Collapsed;
        SelectTimeout(options.TimeoutSec);
    }

    /// <summary>模态显示并返回对话框实例（永不返回 null）：关闭后读取
    /// <see cref="SelectedBase"/>（null=未选中）与 <see cref="RawRangesText"/>（用户输入，供调用方记忆）。</summary>
    public static ScanRangeDialog Show(Window owner, ScanRangeDialogOptions options)
    {
        var dlg = new ScanRangeDialog(options) { Owner = owner };
        dlg.ShowDialog();
        return dlg;
    }

    /// <summary>按超时秒数选中下拉项（Tag 相同）；无匹配则默认第一项 15。</summary>
    private void SelectTimeout(int timeoutSec)
    {
        foreach (var item in TimeoutBox.Items)
        {
            if (item is FrameworkElement fe
                && string.Equals(fe.Tag?.ToString(), timeoutSec.ToString(), StringComparison.Ordinal))
            {
                TimeoutBox.SelectedItem = item;
                return;
            }
        }
        if (TimeoutBox.Items.Count > 0) { TimeoutBox.SelectedIndex = 0; }
    }

    private async void Scan_Click(object sender, RoutedEventArgs e)
    {
        if (_busy) { return; }

        if (!File.Exists(_options.Service.DiscoverScriptPath))
        {
            SetStatus($"未找到 {_options.Service.DiscoverScriptPath}（部署时与 exe 旁挂）。", true);
            return;
        }

        var ranges = ScanRangeParser.Parse(RangesBox.Text);
        var timeout = int.TryParse((TimeoutBox.SelectedItem as FrameworkElement)?.Tag?.ToString(), out var t) ? t : 15;
        var request = new DiscoverScanRequest(_options.User, ScanPassword, ranges, timeout);

        _cts = new CancellationTokenSource();

        SetBusy(true);
        SetStatus("正在扫描 BMC…", false);
        CandidateGrid.ItemsSource = null;
        Candidates = Array.Empty<DiscoverCandidate>();
        EmptyHint.Visibility = Visibility.Visible;
        try
        {
            var result = await _options.Service.ScanAsync(request, _cts.Token);
            if (_cts.IsCancellationRequested) { return; }

            if (result is null || result.Candidates.Count == 0)
            {
                SetStatus("未发现 BMC，检查范围/网络后重新扫描", true);
                EmptyHint.Visibility = Visibility.Visible;
                return;
            }

            // 有意收敛：统一契约的 scanned[] 无身份字段（vendor/product/serial/base），故行一律由 candidates 构建（Found=true），不复现原版“优先展示 scanned 明细”分支。
            var rows = result.Candidates
                .Select(c => new ScanCandidateRow
                {
                    Ip = c.Ip,
                    Port = c.Port,
                    Status = c.AuthRequired ? "需登录" : "已发现",
                    Found = true,
                    AuthRequired = c.AuthRequired,
                    Vendor = c.Vendor ?? "",
                    Product = c.Product ?? "",
                    Serial = c.Serial ?? "",
                    SourceText = SourceToText(c.Source),
                    LoginBase = c.Base,
                })
                .ToList();

            Candidates = result.Candidates;
            CandidateGrid.ItemsSource = rows;
            EmptyHint.Visibility = Visibility.Collapsed;
            var authCount = rows.Count(r => r.Found && r.AuthRequired);
            SetStatus($"扫描范围：{string.Join(", ", ranges)}；发现 {rows.Count} 台候选（需登录 {authCount} 台）。选择一行后点「选中该主机」。", false);
        }
        catch (Exception ex)
        {
            SetStatus($"扫描失败：{LogRedactor.RedactLine(ex.Message)}", true);
        }
        finally
        {
            SetBusy(false);
            _cts?.Dispose();
            _cts = null;
        }
    }

    /// <summary>来源字段转中文展示（对齐 h3c <c>DiscoverScannedItem.SourceText</c>）：cache/neighbor/common/subnet 映射，其余原样。</summary>
    private static string SourceToText(string source) => source switch
    {
        "cache" => "历史",
        "neighbor" => "邻近",
        "common" => "常用",
        "subnet" => "网段",
        _ => source,
    };

    private void Pick_Click(object sender, RoutedEventArgs e) => PickSelected();

    /// <summary>仅「已发现/需登录」行可回填；未选中或选中未响应行时红字提示。</summary>
    private void PickSelected()
    {
        if (CandidateGrid.SelectedItem is ScanCandidateRow row && row.Found)
        {
            SelectedBase = row.LoginBase;
            SelectedUser = _options.User;
            Close();
            return;
        }
        SetStatus("请选择「已发现」或「需登录」的候选。", true);
    }

    /// <summary>双击候选行：等价于点「选中该主机」，仅「已发现/需登录」行可回填。</summary>
    private void CandidateGrid_MouseDoubleClick(object sender, MouseButtonEventArgs e) => PickSelected();

    /// <summary>行尾「登录」按钮：把该行登录地址回填并关闭弹窗。</summary>
    private void SelectScanned_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.Tag is ScanCandidateRow row && row.Found)
        {
            SelectedBase = row.LoginBase;
            SelectedUser = _options.User;
            Close();
        }
    }

    private void Cancel_Click(object sender, RoutedEventArgs e) => Close();

    private void SetBusy(bool busy)
    {
        _busy = busy;
        RangesBox.IsEnabled = !busy;
        ScanPassBox.IsEnabled = !busy;
        TimeoutBox.IsEnabled = !busy;
        ScanBtn.IsEnabled = !busy;
        CandidateGrid.IsEnabled = !busy;
        PickBtn.IsEnabled = !busy;
    }

    private void SetStatus(string text, bool error)
    {
        StatusText.Text = text;
        StatusText.Foreground = error
            ? (TryFindResource("DangerBrush") as Brush ?? Brushes.Red)
            : (TryFindResource("SecondaryTextBrush") as Brush ?? Brushes.Gray);
    }

    /// <summary>扫描中关闭：Config（不允许取消）拦截并提示；Fru（允许取消）弹确认，选「是」则取消
    /// <see cref="_cts"/>（由 Service 侧终止进程树）并放行，选「否」恢复并拦截。</summary>
    protected override void OnClosing(CancelEventArgs e)
    {
        if (_busy)
        {
            if (!_options.AllowCancelRunning)
            {
                e.Cancel = true;
                SetStatus("正在扫描，请稍候…", false);
            }
            else if (System.Windows.MessageBox.Show(this, "正在扫描，关闭将终止扫描。是否继续？", "确认关闭",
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
}

/// <summary>候选列表行模型：把统一 <see cref="DiscoverCandidate"/> 摊平成 DataGrid 绑定字段（字符串默认空串）。</summary>
public sealed class ScanCandidateRow
{
    public string Ip { get; init; } = "";

    public int Port { get; init; }

    /// <summary>展示状态：「已发现」或「需登录」。</summary>
    public string Status { get; init; } = "";

    /// <summary>是否发现（本弹窗行恒为 true，供「登录」按钮可见性判断）。</summary>
    public bool Found { get; init; }

    public bool AuthRequired { get; init; }

    public string Vendor { get; init; } = "";

    public string Product { get; init; } = "";

    public string Serial { get; init; } = "";

    /// <summary>来源（中文展示）。</summary>
    public string SourceText { get; init; } = "";

    /// <summary>该主机的登录地址（回填 SelectedBase）。</summary>
    public string LoginBase { get; init; } = "";
}
