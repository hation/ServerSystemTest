using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Input;
using H3CConfigGui.Core;

namespace H3CConfigGui;

/// <summary>
/// 扫描 BMC 弹窗：输入 CIDR 网段（逗号分隔，留空=本机网段），调用
/// <c>H3C-Discover.ps1</c> 并用 <see cref="DiscoverParser"/> 解析候选；
/// 选中一行后把候选的 <c>Base</c> 回填登录页。
/// </summary>
public partial class ScanRangeDialog : HandyControl.Controls.Window
{
    private readonly string _user;
    private readonly string _pass;
    private bool _busy;

    /// <summary>选中候选项的 Base（取消/未选中时为 null）。</summary>
    public string? SelectedBase { get; private set; }

    /// <summary>用户本次输入的扫描网段（读取输入框当前文本，关闭时即使未选中/未发现也可持久化）。</summary>
    public IReadOnlyList<string> ScanRanges => ScanRangeParser.Parse(RangesBox.Text);

    /// <summary>用户原始输入文本（不补全，供登录页按原样记忆与回填）。</summary>
    public string RawRangesText => RangesBox.Text?.Trim() ?? "";

    /// <summary>最近一次扫描得到的候选（供调用方按序列号匹配找回）。</summary>
    public IReadOnlyList<DiscoverCandidate> Candidates { get; private set; } = Array.Empty<DiscoverCandidate>();

    private ScanRangeDialog(string user, string? pass, IReadOnlyList<string> ranges)
    {
        InitializeComponent();
        _user = user;
        _pass = pass ?? "";
        RangesBox.Text = string.Join(",", ranges);
    }

    /// <summary>模态显示并返回对话框实例（永不返回 null）：关闭后读取
    /// <see cref="SelectedBase"/>（null=未选中）与 <see cref="ScanRanges"/>（用户输入，供调用方记忆）。</summary>
    public static ScanRangeDialog Show(Window owner, string user, IReadOnlyList<string> ranges)
        => Show(owner, user, pass: null, ranges);

    /// <summary>带密码的扫描（Discover 有鉴权时才会返回候选的序列号，供扫描找回匹配）。</summary>
    public static ScanRangeDialog Show(Window owner, string user, string? pass, IReadOnlyList<string> ranges)
    {
        var dlg = new ScanRangeDialog(user, pass, ranges) { Owner = owner };
        dlg.ShowDialog();
        return dlg;
    }

    private async void Scan_Click(object sender, RoutedEventArgs e)
    {
        if (_busy) { return; }
        if (!File.Exists(ScriptPaths.DiscoverScript))
        {
            SetStatus($"未找到脚本 {ScriptPaths.DiscoverScript}（部署时与 exe 旁挂）。", true);
            return;
        }

        var ranges = ScanRangeParser.Parse(RangesBox.Text);
        var outDir = NewTempDir("discover");
        var args = ConfigArgsBuilder.Discover(_user, _pass, ranges, outDir);
        WriteCmdLog(args);

        SetBusy(true);
        SetStatus("正在扫描 BMC…", false);
        CandidateGrid.ItemsSource = null;
        Candidates = Array.Empty<DiscoverCandidate>();
        EmptyHint.Visibility = Visibility.Visible;
        try
        {
            await RunScriptAsync(ScriptPaths.DiscoverScript, args);
            var result = DiscoverParser.Parse(Path.Combine(outDir, "result.json"));
            if (!result.Success || result.Count == 0)
            {
                var err = string.IsNullOrEmpty(result.Error) ? "未发现" : result.Error;
                SetStatus($"扫描未发现 BMC：{LogRedactor.RedactLine(err)}", true);
                EmptyHint.Visibility = Visibility.Visible;
                return;
            }

            Candidates = result.Candidates;
            IReadOnlyList<DiscoverScannedItem> rows;
            if (result.Scanned.Count > 0)
            {
                rows = result.Scanned;
            }
            else
            {
                rows = result.Candidates
                    .Select(c => new DiscoverScannedItem(c.Ip, c.Port, c.AuthRequired ? "需登录" : "已发现",
                        true, c.AuthRequired, c.Vendor, c.Product, c.Serial, c.Source))
                    .ToList();
            }
            CandidateGrid.ItemsSource = rows;
            EmptyHint.Visibility = rows.Count > 0 ? Visibility.Collapsed : Visibility.Visible;
            var foundCount = rows.Count(r => r.Found);
            var authCount = rows.Count(r => r.Found && r.AuthRequired);
            SetStatus($"扫描范围：{string.Join(", ", ranges)}；共 {rows.Count} 个 IP，发现 {foundCount} 台（需登录 {authCount} 台）。选择一行后点「选中该主机」。", false);
        }
        catch (Exception ex)
        {
            SetStatus($"扫描失败：{LogRedactor.RedactLine(ex.Message)}", true);
        }
        finally
        {
            SetBusy(false);
        }
    }

    private void CandidateGrid_MouseDoubleClick(object sender, MouseButtonEventArgs e) => PickSelected();

    private void Pick_Click(object sender, RoutedEventArgs e) => PickSelected();

    private void PickSelected()
    {
        if (CandidateGrid.SelectedItem is DiscoverScannedItem row && row.Found)
        {
            SelectedBase = row.LoginBase;
            Close();
            return;
        }
        SetStatus("请先选择一行已发现的候选设备（状态为「已发现」或「需登录」）。", true);
    }

    /// <summary>行尾「登录」按钮：把该行 IP 的地址填入登录页 HDM 地址栏。</summary>
    private void SelectScanned_Click(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.Tag is DiscoverScannedItem row && row.Found)
        {
            SelectedBase = row.LoginBase;
            Close();
        }
    }

    private void Cancel_Click(object sender, RoutedEventArgs e) => Close();

    private void SetBusy(bool busy)
    {
        _busy = busy;
        ScanBtn.IsEnabled = !busy;
        RangesBox.IsEnabled = !busy;
        CandidateGrid.IsEnabled = !busy;
        PickBtn.IsEnabled = !busy;
    }

    private void SetStatus(string text, bool error)
    {
        StatusText.Text = text;
        StatusText.Foreground = error
            ? (TryFindResource("DangerBrush") as System.Windows.Media.Brush ?? System.Windows.Media.Brushes.Red)
            : (TryFindResource("SecondaryTextBrush") as System.Windows.Media.Brush ?? System.Windows.Media.Brushes.Gray);
    }

    /// <summary>启动 ps1 并等待退出码（不依赖退出码判定，结论以 result.json 为准）。</summary>
    private static Task<int> RunScriptAsync(string scriptPath, string args)
    {
        var tcs = new TaskCompletionSource<int>(TaskCreationOptions.RunContinuationsAsynchronously);
        try
        {
            ProcessRunner.StartPs1(scriptPath, args, onExit: code => tcs.TrySetResult(code));
        }
        catch (Exception ex)
        {
            tcs.TrySetException(ex);
        }
        return tcs.Task;
    }

    /// <summary>命令日志落盘（打码后写 AppData\cmdlog.txt）。</summary>
    private static void WriteCmdLog(string args)
    {
        try
        {
            Directory.CreateDirectory(ScriptPaths.AppDataDir);
            var line = LogRedactor.RedactLine(ScriptPaths.DiscoverScript + " " + args);
            File.AppendAllText(ScriptPaths.CmdLogPath,
                $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss}] {line}{Environment.NewLine}", Encoding.UTF8);
        }
        catch { /* cmdlog 写失败不影响扫描 */ }
    }

    private static string NewTempDir(string prefix)
    {
        var dir = Path.Combine(Path.GetTempPath(), "H3CConfigGui", prefix + DateTime.Now.ToString("yyyyMMdd_HHmmss_fff"));
        Directory.CreateDirectory(dir);
        return dir;
    }
}
