using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;
using System.Windows;
using System.Windows.Media;
using ServerRestore.Core.Collect;
using ServerRestore.Core.Connect;
using ServerRestore.Core.Discovery;
using ServerRestore.Core.Model;
using ServerRestore.Core.Probe;
using ServerRestore.Core.Report;
using ServerRestore.Core.Store;
using ServerRestore.Core.Transport;
using ServerRestore.Core.Verify;

namespace ServerRestoreGui;

/// <summary>
/// 主窗口（脱机可用）：顶部当前主机 + 切换/连接，中部机器列表（本地快照汇总），
/// 底部采集基线 / 在线校验 / 离线校验 / 查看报告。
/// <para>
/// 会话边界：列表、离线校验、查看报告<b>完全不联网</b>；采集基线与在线校验需要可用凭据，
/// 恢复不出凭据时先弹登录页补登录（<see cref="EnsureSession"/>）。
/// 所有在线动作都以"能看懂的原因"失败并留在窗口里，绝不把网络故障冒泡成崩溃。
/// </para>
/// </summary>
public partial class MainWindow : HandyControl.Controls.Window
{
    /// <summary>在线校验的采集阶段：P0 是装机前基线，现场复采用 P1（不覆盖基线文件，存储层会自动加序号）。</summary>
    private const string OnlineStage = "P1";

    // 与 CLI / 能力探测同一口径：Redfish 读 30s / 重试 2
    private static readonly TimeSpan ReadTimeout = TimeSpan.FromSeconds(30);
    private const int ReadRetries = 2;

    private readonly ConnectionMemory _memory;
    private readonly SnapshotStore _store = new(AppPaths.SnapshotRoot);
    private readonly RuleSet? _rules;
    private ConnectionProfile _profile;
    private bool _busy;

    public MainWindow(ConnectionMemory memory, ConnectionProfile profile)
    {
        ArgumentNullException.ThrowIfNull(memory);
        ArgumentNullException.ThrowIfNull(profile);

        InitializeComponent();
        _memory = memory;
        _profile = profile;
        _rules = LoadRules();
        UpdateHostBar();
        RefreshMachines();
    }

    // ---------------- 列表 ----------------

    /// <summary>
    /// 重读本地快照库并刷新列表；<paramref name="selectSerial"/> 用于采集/校验后定位到那台机器。
    /// 读不了的快照会按"有 N 份快照读不了"显式报数（存储层对坏文件是静默跳过的）。
    /// </summary>
    private void RefreshMachines(string? selectSerial = null)
    {
        var selected = selectSerial ?? (MachineGrid.SelectedItem as MachineRow)?.Serial;
        var result = MachineListLoader.Load(AppPaths.SnapshotRoot, _rules);
        MachineGrid.ItemsSource = result.Rows;

        if (selected is { Length: > 0 })
        {
            MachineGrid.SelectedItem = result.Rows.FirstOrDefault(row =>
                string.Equals(row.Serial, selected, StringComparison.OrdinalIgnoreCase));
        }

        if (result.Error is { } error)
        {
            SetStatus(error, true);
        }

        if (result.Rows.Count == 0)
        {
            SnapshotNote.Text = $"快照库（{AppPaths.SnapshotRoot}）里还没有可读快照：登录后点「采集基线」建立 P0。";
            return;
        }

        var unreadable = result.UnreadableTotal > 0
            ? $"，有 {result.UnreadableTotal} 份快照读不了（已跳过，修好/重采前不能当基线）"
            : "，快照全部可读";
        SnapshotNote.Text = $"共 {result.Rows.Count} 台机器{unreadable}";
    }

    private string? SelectedSerial() => (MachineGrid.SelectedItem as MachineRow)?.Serial;

    // ---------------- 会话 ----------------

    /// <summary>没有可用口令时先补登录（首启已在 App 里登录过，这里只覆盖"记住的凭据被清掉"的情况）。</summary>
    private bool EnsureSession()
    {
        if (_profile.Password.Length > 0)
        {
            return true;
        }

        return PromptLogin();
    }

    /// <summary>切换/补登录：成功即替换当前会话；取消则保留原会话不变。</summary>
    private bool PromptLogin()
    {
        var login = new LoginWindow(_memory, _profile) { Owner = this };
        if (login.ShowDialog() != true || login.Profile is not { } profile)
        {
            return false;
        }

        _profile = profile;
        UpdateHostBar();
        return true;
    }

    private void SwitchConnection(object sender, RoutedEventArgs e)
    {
        if (_busy)
        {
            return;
        }

        PromptLogin();
    }

    private void UpdateHostBar()
    {
        HostText.Text = $"当前主机：{_profile.Host}（用户 {_profile.User}）";
    }

    // ---------------- 采集基线 ----------------

    private async void CaptureBaseline(object sender, RoutedEventArgs e)
    {
        if (_busy || !EnsureSession())
        {
            return;
        }

        var profile = _profile;
        SetBusy(true);
        SetStatus("正在探测能力并采集基线（只读，不写设备）…", false);
        try
        {
            if (await ProbeAsync(profile) is not { } resources)
            {
                return;
            }

            using var client = NewClient(profile);
            var snapshot = await new SnapshotCollector()
                .CollectAsync(client, resources, SnapshotPairing.BaselineStage, CancellationToken.None);
            var path = _store.Save(snapshot);

            var unknowns = snapshot.Meta.Unknowns.Count;
            SetStatus(
                $"基线已保存：{path}（未采到 {unknowns} 项）" +
                (unknowns > 0 ? "；不完整的快照不要当干净基线" : string.Empty),
                unknowns > 0);
            RefreshMachines(snapshot.Identity.SerialNumber);
        }
        catch (Exception ex) when (IsExpected(ex))
        {
            SetStatus($"采集失败：{ex.Message}（检查网络与 HDM 地址/凭据，可用「切换/连接」补登录）", true);
        }
        finally
        {
            SetBusy(false);
        }
    }

    // ---------------- 在线校验 ----------------

    private async void OnlineVerify(object sender, RoutedEventArgs e)
    {
        if (_busy || !EnsureSession())
        {
            return;
        }

        var profile = _profile;
        SetBusy(true);
        SetStatus("正在采集当前状态并与 P0 基线比对（只读）…", false);
        try
        {
            if (await ProbeAsync(profile) is not { } resources)
            {
                return;
            }

            using var client = NewClient(profile);
            var snapshot = await new SnapshotCollector()
                .CollectAsync(client, resources, OnlineStage, CancellationToken.None);
            var path = _store.Save(snapshot);

            var serial = snapshot.Identity.SerialNumber;
            if (string.IsNullOrEmpty(serial))
            {
                RefreshMachines();
                SetStatus($"已保存当前快照（{path}），但设备没有上报序列号，无法比对基线。", true);
                return;
            }

            var outcome = WriteReport(serial);
            RefreshMachines(serial);
            if (outcome is null)
            {
                return;
            }

            SetStatus(
                $"在线校验完成：SN {serial} · {outcome.VerdictText}；报告 {outcome.Path}",
                outcome.Overall is Verdict.Fail);
        }
        catch (Exception ex) when (IsExpected(ex))
        {
            SetStatus($"在线校验失败：{ex.Message}（检查网络与凭据，可用「切换/连接」补登录）", true);
        }
        finally
        {
            SetBusy(false);
        }
    }

    // ---------------- 离线校验 / 查看报告（不联网） ----------------

    private void OfflineVerify(object sender, RoutedEventArgs e)
    {
        if (_busy)
        {
            return;
        }

        if (SelectedSerial() is not { } serial)
        {
            SetStatus("请先在列表中选择一台机器。", true);
            return;
        }

        var outcome = WriteReport(serial);
        if (outcome is null)
        {
            return;
        }

        SetStatus($"离线校验完成：SN {serial} · {outcome.VerdictText}；报告 {outcome.Path}",
            outcome.Overall is Verdict.Fail);
    }

    private void OpenReport(object sender, RoutedEventArgs e)
    {
        if (_busy)
        {
            return;
        }

        if (SelectedSerial() is not { } serial)
        {
            SetStatus("请先在列表中选择一台机器。", true);
            return;
        }

        var outcome = WriteReport(serial);
        if (outcome is null)
        {
            return;
        }

        SetStatus($"报告已生成：{outcome.Path}（{outcome.VerdictText}）", outcome.Overall is Verdict.Fail);
        try
        {
            Process.Start(new ProcessStartInfo(outcome.Path) { UseShellExecute = true });
        }
        catch (Exception ex) when (IsExpected(ex))
        {
            SetStatus($"报告已生成但打不开：{ex.Message}；路径：{outcome.Path}", true);
        }
    }

    /// <summary>
    /// 按 <see cref="SnapshotPairing"/> 的口径取"基线 vs 当前"（最新一份是 P0 时它即基线，
    /// 早于该基线的旧 P1 不算当前），本地求值并写 Markdown 报告。
    /// 没有可读快照/只有基线/规则缺失/写盘失败都返回 null 并给状态，不生成"看起来成功"的空报告。
    /// </summary>
    private ReportOutcome? WriteReport(string serial)
    {
        if (_rules is null)
        {
            SetStatus("校验规则未加载（rules/default.rules.json 缺失），无法给出结论。", true);
            return null;
        }

        IReadOnlyList<Snapshot> snapshots;
        try
        {
            snapshots = _store.ListBySerial(serial);
        }
        catch (Exception ex) when (IsExpected(ex))
        {
            SetStatus($"读取快照失败：{ex.Message}", true);
            return null;
        }

        if (snapshots.Count == 0)
        {
            SetStatus($"快照库里没有 SN {serial} 的可读快照（读不了的文件见列表提示）。", true);
            return null;
        }

        var pair = SnapshotPairing.Select(snapshots);
        if (pair.Actual is not { } actual)
        {
            SetStatus(
                pair.Baseline is null
                    ? $"快照库里没有 SN {serial} 的可读快照（读不了的文件见列表提示）。"
                    : $"SN {serial} 的最新一份是 P0 基线，还没有可校验的后续快照；先做一次「在线校验」。",
                true);
            return null;
        }

        var report = RuleEvaluator.Evaluate(actual, pair.Baseline, _rules);
        var markdown = MarkdownReportWriter.Write(report, actual, pair.Baseline);
        var path = Path.Combine(
            AppPaths.ReportsDir,
            $"report-{PathSafe.Sanitize(serial)}-{DateTime.Now:yyyyMMdd-HHmmss}.md");

        try
        {
            Directory.CreateDirectory(AppPaths.ReportsDir);
            File.WriteAllText(path, markdown, new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));
        }
        catch (Exception ex) when (IsExpected(ex))
        {
            SetStatus($"报告写入失败：{ex.Message}", true);
            return null;
        }

        return new ReportOutcome(report.Overall, MachineListLoader.VerdictText(report.Overall), path);
    }

    // ---------------- 基础设施 ----------------

    /// <summary>只读能力探测：成功给资源定位结果；失败把原因写进状态栏（不抛异常到 UI）。</summary>
    private async Task<RedfishResources?> ProbeAsync(ConnectionProfile profile)
    {
        var probe = await new CapabilityProbe()
            .RunAsync(profile.Host, profile.User, profile.Password, skipTls: true, CancellationToken.None);
        if (probe.Succeeded && probe.Resources is { } resources)
        {
            return resources;
        }

        SetStatus($"连接/探测失败：{ProbeText.FirstReason(probe)}（可用「切换/连接」检查地址与凭据）", true);
        return null;
    }

    private static RedfishClient NewClient(ConnectionProfile profile) => new(
        RedfishSession.BaseUri(profile.Host),
        profile.User,
        profile.Password,
        skipTlsVerify: true,
        ReadTimeout,
        ReadRetries);

    /// <summary>
    /// 可预期故障（网络/凭据/磁盘/非法参数/规则文件不可用）：一律转成状态栏文案，不崩窗口。
    /// <see cref="InvalidDataException"/> 是规则文件空/字段非法时 <see cref="RuleSet"/> 抛的，必须在这里拦住。
    /// </summary>
    private static bool IsExpected(Exception ex) =>
        ex is RedfishException or IOException or InvalidDataException or UnauthorizedAccessException or
            ArgumentException or InvalidOperationException or JsonException;

    private RuleSet? LoadRules()
    {
        try
        {
            return RuleSet.LoadDefault();
        }
        catch (Exception ex) when (IsExpected(ex))
        {
            SetStatus($"校验规则不可用：{ex.Message}（列表只能显示快照信息，请检查 rules\\default.rules.json）", true);
            return null;
        }
    }

    private void SetBusy(bool busy)
    {
        _busy = busy;
        CaptureButton.IsEnabled = !busy;
        OnlineVerifyButton.IsEnabled = !busy;
        OfflineVerifyButton.IsEnabled = !busy;
        OpenReportButton.IsEnabled = !busy;
        SwitchButton.IsEnabled = !busy;
    }

    private void SetStatus(string text, bool error)
    {
        StatusText.Text = text;
        StatusText.Foreground = error
            ? (TryFindResource("DangerBrush") as Brush ?? Brushes.Red)
            : (TryFindResource("SecondaryTextBrush") as Brush ?? Brushes.Gray);
    }

    private sealed record ReportOutcome(Verdict Overall, string VerdictText, string Path);
}
