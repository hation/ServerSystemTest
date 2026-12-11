using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Input;
using System.Windows.Media;
using H3CFruGui.Core;
using ServerTools.Gui.Core;

namespace H3CFruGui;

/// <summary>
/// 扫描 BMC 弹窗：输入扫描范围（前三位/CIDR，逗号分隔，留空=本机）、账号密码与超时，
/// 调用 <c>H3C-Discover.ps1</c> 并用共享 <see cref="DiscoverParser"/> 解析统一发现契约的候选；
/// 选中「已发现/需登录」行后把该 IP 的登录地址回填主窗口。
/// </summary>
public partial class ScanRangeDialog : HandyControl.Controls.Window
{
    private readonly string _user;
    private bool _busy;
    private bool _cancelled;
    private Process? _proc;

    /// <summary>选中候选的登录地址（443 走 https，其余带端口；取消/未选中为 null）。</summary>
    public string? SelectedBase { get; private set; }

    /// <summary>回填时使用的账号（= 本次扫描账号）。</summary>
    public string SelectedUser { get; private set; } = "";

    /// <summary>回填时使用的密码（本次扫描输入的密码）。</summary>
    public string ScanPassword => ScanPassBox.Password;

    /// <summary>用户原始输入文本（不补全，供主窗口按原样记忆与复用）。</summary>
    public string RawRangesText => RangesBox.Text?.Trim() ?? "";

    private ScanRangeDialog(string user, string? pass, IReadOnlyList<string> ranges, int timeoutSec)
    {
        InitializeComponent();
        _user = user;
        SelectedUser = user;
        AccountText.Text = "扫描账号：" + user;
        RangesBox.Text = string.Join(",", ranges);
        ScanPassBox.Password = pass ?? "";
        SelectTimeout(timeoutSec);
    }

    /// <summary>模态显示并返回对话框实例（永不返回 null）：关闭后读取 <see cref="SelectedBase"/> 等属性。</summary>
    public static ScanRangeDialog Show(Window owner, string user, string? pass, IReadOnlyList<string> ranges, int timeoutSec)
    {
        var dlg = new ScanRangeDialog(user, pass, ranges, timeoutSec) { Owner = owner };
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

        if (!File.Exists(ScriptPaths.DiscoverScript))
        {
            SetStatus($"未找到 {Path.GetFileName(ScriptPaths.DiscoverScript)}，请检查脚本目录。", true);
            return;
        }

        var ranges = ScanRangeParser.Parse(RangesBox.Text);
        var timeout = int.TryParse((TimeoutBox.SelectedItem as FrameworkElement)?.Tag?.ToString(), out var t) ? t : 15;
        var outDir = Path.Combine(ScriptPaths.OutRoot, "D" + DateTime.Now.ToString("yyyyMMdd_HHmmss"));

        _cancelled = false;
        SetBusy(true);
        SetStatus("正在扫描 BMC…", false);
        CandidateGrid.ItemsSource = null;
        EmptyHint.Visibility = Visibility.Visible;

        var tcs = new TaskCompletionSource<int>(TaskCreationOptions.RunContinuationsAsynchronously);
        try
        {
            Directory.CreateDirectory(outDir);
            var args = FruArgsBuilder.Discover(_user, ScanPassBox.Password, ranges, timeout, outDir);
            WriteCmdLog(args);
            _proc = ProcessRunner.StartPs1(ScriptPaths.DiscoverScript, args, onExit: code => tcs.TrySetResult(code));
            await tcs.Task;
            if (_cancelled) { return; }

            var result = DiscoverParser.Parse(Path.Combine(outDir, "result.json"), fromFile: true);
            if (result is null || result.Candidates.Count == 0)
            {
                SetStatus("未发现 BMC，检查范围/网络后重新扫描。", true);
                EmptyHint.Visibility = Visibility.Visible;
                return;
            }

            var rows = ScanRow.FromCandidates(result.Candidates);
            CandidateGrid.ItemsSource = rows;
            EmptyHint.Visibility = rows.Count > 0 ? Visibility.Collapsed : Visibility.Visible;
            SetStatus($"共 {rows.Count} 台候选；双击或点「使用该地址」回填。", false);
        }
        catch (Exception ex)
        {
            SetStatus("扫描失败：" + LogRedactor.RedactLine(ex.Message), true);
        }
        finally
        {
            _proc = null;
            SetBusy(false);
        }
    }

    private void CandidateGrid_MouseDoubleClick(object sender, MouseButtonEventArgs e) => PickSelected();

    private void Pick_Click(object sender, RoutedEventArgs e) => PickSelected();

    /// <summary>仅「已发现/需登录」行可回填；未选中或选中未响应行时红字提示。</summary>
    private void PickSelected()
    {
        if (CandidateGrid.SelectedItem is ScanRow row && row.Found)
        {
            SelectedBase = row.LoginBase;
            SelectedUser = _user;
            Close();
            return;
        }
        SetStatus("请选择「已发现」或「需登录」的候选。", true);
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

    /// <summary>命令日志落盘（AppData\cmdlog.txt）：写前经 LogRedactor 打码，绝不落明文密码。</summary>
    private static void WriteCmdLog(string args)
    {
        try
        {
            Directory.CreateDirectory(ScriptPaths.AppDataDir);
            File.AppendAllText(ScriptPaths.CmdLogPath,
                $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss}] {LogRedactor.RedactLine(ScriptPaths.DiscoverScript + " " + args)}{Environment.NewLine}",
                Encoding.UTF8);
        }
        catch { /* cmdlog 写失败不影响扫描 */ }
    }

    /// <summary>扫描中关闭：先确认，选「是」终止进程树；取消关闭则恢复 <see cref="_cancelled"/> 并拦截。</summary>
    protected override void OnClosing(CancelEventArgs e)
    {
        if (_busy)
        {
            _cancelled = true;
            if (_proc is { HasExited: false })
            {
                if (System.Windows.MessageBox.Show(this, "正在扫描，关闭将终止扫描。是否继续？", "确认关闭",
                        MessageBoxButton.YesNo, MessageBoxImage.Warning) != MessageBoxResult.Yes)
                {
                    _cancelled = false;
                    e.Cancel = true;
                    return;
                }
                try { _proc.Kill(entireProcessTree: true); } catch { /* 已退出则忽略 */ }
            }
        }
        base.OnClosing(e);
    }

    /// <summary>扫描弹窗网格行（仅承载 XAML 绑定字段）：由共享 <see cref="DiscoverCandidate"/> 候选构建。</summary>
    private sealed class ScanRow
    {
        public string Ip { get; init; } = "";
        public int Port { get; init; }
        public string Status { get; init; } = "";
        public bool Found { get; init; }
        public bool AuthRequired { get; init; }
        public string SourceText { get; init; } = "";
        public string Vendor { get; init; } = "";
        public string Product { get; init; } = "";
        public string Serial { get; init; } = "";
        public string LoginBase { get; init; } = "";

        /// <summary>由候选构建网格行：状态「需登录/已发现」、<c>Found=true</c>、登录地址优先取候选 <c>Base</c>。</summary>
        public static IReadOnlyList<ScanRow> FromCandidates(IReadOnlyList<DiscoverCandidate> candidates)
            => candidates.Select(c => new ScanRow
            {
                Ip = c.Ip,
                Port = c.Port,
                Status = c.AuthRequired ? "需登录" : "已发现",
                Found = true,
                AuthRequired = c.AuthRequired,
                SourceText = SourceTextOf(c.Source),
                Vendor = c.Vendor,
                Product = c.Product,
                Serial = c.Serial,
                LoginBase = string.IsNullOrEmpty(c.Base)
                    ? (c.Port == 443 ? $"https://{c.Ip}" : $"http://{c.Ip}:{c.Port}")
                    : c.Base,
            }).ToList();

        private static string SourceTextOf(string source) => source switch
        {
            "cache" => "历史",
            "neighbor" => "邻近",
            "common" => "常用",
            "subnet" => "网段",
            _ => source,
        };
    }
}
