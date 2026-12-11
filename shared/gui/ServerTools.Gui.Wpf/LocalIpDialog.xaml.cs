using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using ServerTools.Gui.Core;

namespace ServerTools.Gui.Wpf;

/// <summary>
/// 「设置本机IP」弹窗：查看所选网卡的当前 IPv4/掩码/网关/DHCP/MAC/状态，
/// 支持静态 IP 与 DHCP 两种模式、常用预设回填、应用前自动备份与一键恢复。
/// 应用走 <see cref="LocalIpElevation.Apply"/>（非管理员时自动 UAC 提权），
/// 成功且为静态模式时把 <c>IP/前缀</c> 写入预设并持久化。
/// </summary>
public partial class LocalIpDialog : HandyControl.Controls.Window
{
    private readonly LocalIpStore _store;
    private readonly string _hdmHost;
    private IReadOnlyList<NetworkAdapterInfo> _adapters = Array.Empty<NetworkAdapterInfo>();
    private LocalIpState _state;
    private bool _busy;

    private LocalIpDialog(string hdmHost, string appDataDir)
    {
        InitializeComponent();
        _hdmHost = hdmHost ?? "";
        _store = new LocalIpStore(Path.Combine(appDataDir, "local-ip.json"));
        _state = _store.Load();

        Closing += LocalIpDialog_Closing;
        LoadAdapters();
        LoadPresets();
        UpdateInfo();
        LoadBackupState();
    }

    /// <summary>模态显示「设置本机IP」弹窗；<paramref name="hdmHost"/> 用于默认网卡选择，
    /// <paramref name="appDataDir"/> 为持久化目录（各壳传入各自 %AppData% 子目录，隔离互不干扰）。</summary>
    public static void Show(Window owner, string hdmHost, string appDataDir)
    {
        var dlg = new LocalIpDialog(hdmHost, appDataDir) { Owner = owner };
        dlg.ShowDialog();
    }

    /// <summary>下拉项包装：默认 ToString 即展示「连接名 — 描述」。</summary>
    private sealed class AdapterItem
    {
        public NetworkAdapterInfo Info { get; }

        public AdapterItem(NetworkAdapterInfo info) => Info = info;

        public override string ToString()
            => string.IsNullOrWhiteSpace(Info.Description) ? Info.Name : $"{Info.Name} — {Info.Description}";
    }

    private NetworkAdapterInfo? SelectedAdapter => (AdapterBox.SelectedItem as AdapterItem)?.Info;

    // ------------------------------ 网卡加载 ------------------------------

    /// <summary>重新读取网卡并尽量保持当前选中 Id；丢失时回退默认网卡。</summary>
    private void RefreshAdaptersKeepSelection(string? preferredId = null)
    {
        var keepId = preferredId ?? SelectedAdapter?.Id;
        _adapters = LocalIpConfig.ReadAdapters().Where(a => !a.IsLoopback).ToList();
        AdapterBox.ItemsSource = _adapters.Select(a => new AdapterItem(a)).ToList();

        var targetId = keepId != null && LocalIpConfig.FindAdapter(_adapters, keepId) != null
            ? keepId
            : LocalIpConfig.SelectDefaultAdapterId(_adapters, _hdmHost);

        var item = AdapterBox.Items.OfType<AdapterItem>()
            .FirstOrDefault(x => string.Equals(x.Info.Id, targetId, StringComparison.OrdinalIgnoreCase));
        if (item != null)
        {
            AdapterBox.SelectedItem = item;
        }
        else
        {
            AdapterBox.SelectedIndex = -1;
            UpdateInfo();
        }
    }

    private void LoadAdapters() => RefreshAdaptersKeepSelection();

    private void SelectAdapter(string id)
    {
        var item = AdapterBox.Items.OfType<AdapterItem>()
            .FirstOrDefault(x => string.Equals(x.Info.Id, id, StringComparison.OrdinalIgnoreCase));
        if (item != null) { AdapterBox.SelectedItem = item; }
    }

    private void Adapter_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        try
        {
            var adapter = SelectedAdapter;
            if (adapter == null)
            {
                UpdateInfo();
                return;
            }

            // 回填该网卡当前值（DHCP 网卡默认选 DHCP 模式）
            IpBox.Text = adapter.Ipv4;
            MaskBox.Text = LocalIpConfig.PrefixToMask(
                adapter.PrefixLength is >= 1 and <= 30 ? adapter.PrefixLength : 24);
            GatewayBox.Text = adapter.Gateway;
            if (adapter.IsDhcpEnabled) { DhcpRadio.IsChecked = true; }
            else { StaticRadio.IsChecked = true; }

            UpdateModeEnabled();
            UpdateInfo();
            LoadBackupState();
        }
        catch (Exception ex)
        {
            SetStatus($"读取网卡信息失败：{ex.Message}", true);
        }
    }

    // ------------------------------ 展示刷新 ------------------------------

    private void UpdateInfo()
    {
        var adapter = SelectedAdapter;
        if (adapter == null)
        {
            InfoIpv4Text.Text = "—";
            InfoMaskText.Text = "—";
            InfoGatewayText.Text = "—";
            InfoDhcpText.Text = "—";
            InfoMacText.Text = "—";
            InfoStatusText.Text = "—";
            return;
        }

        InfoIpv4Text.Text = string.IsNullOrWhiteSpace(adapter.Ipv4) ? "未配置" : adapter.Ipv4;
        InfoMaskText.Text = adapter.PrefixLength is >= 1 and <= 30
            ? $"{LocalIpConfig.PrefixToMask(adapter.PrefixLength)} (/{adapter.PrefixLength})"
            : "—";
        InfoGatewayText.Text = string.IsNullOrWhiteSpace(adapter.Gateway) ? "无" : adapter.Gateway;
        InfoDhcpText.Text = adapter.IsDhcpEnabled ? "已启用" : "未启用";
        InfoMacText.Text = FormatMac(adapter.MacAddress);
        InfoStatusText.Text = adapter.StatusText;
    }

    private static string FormatMac(string mac)
    {
        if (string.IsNullOrWhiteSpace(mac)) { return "—"; }
        if (mac.Length != 12) { return mac; }
        var parts = Enumerable.Range(0, 6).Select(i => mac.Substring(i * 2, 2));
        return string.Join("-", parts);
    }

    private void Mode_Checked(object sender, RoutedEventArgs e) => UpdateModeEnabled();

    /// <summary>DHCP 模式禁用 IP/掩码/网关输入；应用进行中也全部禁用。</summary>
    private void UpdateModeEnabled()
    {
        if (IpBox == null || MaskBox == null || GatewayBox == null) { return; }
        var enabled = !_busy && StaticRadio.IsChecked == true;
        IpBox.IsEnabled = enabled;
        MaskBox.IsEnabled = enabled;
        GatewayBox.IsEnabled = enabled;
    }

    // ------------------------------ 预设 ------------------------------

    private void LoadPresets()
    {
        PresetPanel.Children.Clear();
        foreach (var preset in _state.Presets)
        {
            var button = new Button
            {
                Content = preset.Text,
                Tag = preset,
                Height = 28,
                Padding = new Thickness(10, 0, 10, 0),
                Margin = (Thickness)FindResource("Spacing.XS"),
                Style = FindResource("ButtonDefault") as Style,
            };
            button.Click += Preset_Click;
            PresetPanel.Children.Add(button);
        }
    }

    /// <summary>预设只回填 IP 与掩码，绝不直接应用。</summary>
    private void Preset_Click(object sender, RoutedEventArgs e)
    {
        try
        {
            if ((sender as FrameworkElement)?.Tag is not LocalIpPreset preset) { return; }
            StaticRadio.IsChecked = true;
            IpBox.Text = preset.Ip;
            MaskBox.Text = LocalIpConfig.PrefixToMask(preset.PrefixLength);
            SetStatus($"已填入预设 {preset.Text}，点「应用」后才会生效。", false);
        }
        catch (Exception ex)
        {
            SetStatus($"填入预设失败：{ex.Message}", true);
        }
    }

    // ------------------------------ 备份 ------------------------------

    /// <summary>按钮禁用状态：当前网卡有备份且不在应用中才可恢复；无网卡时禁用应用。</summary>
    private void LoadBackupState()
    {
        var adapter = SelectedAdapter;
        var backup = adapter == null ? null : LocalIpStore.FindBackup(_state, adapter.Id, adapter.Name);
        RestoreBtn.IsEnabled = !_busy && backup != null;
        ApplyBtn.IsEnabled = !_busy && adapter != null;
    }

    /// <summary>应用前记录该网卡原配置；失败返回错误文案（仅提示，不阻断应用）。</summary>
    private string? TrySaveBackup(NetworkAdapterInfo adapter)
    {
        var hadPrevious = _state.Backups.TryGetValue(adapter.Id, out var previous);
        try
        {
            _state.Backups[adapter.Id] = new LocalIpBackup(
                adapter.Id,
                adapter.Name,
                adapter.IsDhcpEnabled ? LocalIpMode.Dhcp : LocalIpMode.Static,
                adapter.Ipv4,
                adapter.PrefixLength,
                adapter.Gateway,
                DateTime.UtcNow.ToString("o"));
            _store.Save(_state);
            return null;
        }
        catch (Exception ex)
        {
            if (hadPrevious && previous != null) { _state.Backups[adapter.Id] = previous; }
            else { _state.Backups.Remove(adapter.Id); }
            return ex.Message;
        }
    }

    /// <summary>
    /// 应用失败时恢复备份表：写入前已有备份则还原旧备份（spec 决策 12）；
    /// 之前没有备份时保留本次写入的新备份，作为失败后唯一的还原点，绝不删除。
    /// </summary>
    private void RevertBackup(string adapterId, bool hadPrevious, LocalIpBackup? previous)
    {
        if (!hadPrevious || previous == null) { return; }
        _state.Backups[adapterId] = previous;
        TrySaveState();
    }

    private void TrySaveState()
    {
        try { _store.Save(_state); }
        catch { /* 持久化失败不影响本次操作 */ }
    }

    // ------------------------------ 应用 ------------------------------

    private async void Apply_Click(object sender, RoutedEventArgs e)
    {
        if (_busy) { return; }
        try
        {
            var adapter = SelectedAdapter;
            if (adapter == null) { SetStatus("请选择要设置的网卡。", true); return; }

            LocalIpRequest request;
            if (DhcpRadio.IsChecked == true)
            {
                request = new LocalIpRequest(adapter.Id, adapter.Name, LocalIpMode.Dhcp, "", 0, "");
            }
            else
            {
                var prefix = LocalIpConfig.MaskToPrefix(MaskBox.Text?.Trim() ?? "");
                if (prefix < 0)
                {
                    SetStatus("子网掩码格式不正确（示例：255.255.255.0）", true);
                    return;
                }
                request = new LocalIpRequest(
                    adapter.Id, adapter.Name, LocalIpMode.Static,
                    IpBox.Text?.Trim() ?? "", prefix, GatewayBox.Text?.Trim() ?? "");
            }

            var error = LocalIpConfig.Validate(request);
            if (error != null) { SetStatus(error, true); return; }

            await RunApplyAsync(request, adapter, isRestore: false);
        }
        catch (Exception ex)
        {
            SetBusy(false);
            SetStatus($"应用失败：{ex.Message}", true);
        }
    }

    /// <summary>恢复当前网卡在本工具内最后一次应用前的配置；成功后删除该备份。</summary>
    private async void Restore_Click(object sender, RoutedEventArgs e)
    {
        if (_busy) { return; }
        try
        {
            var selected = SelectedAdapter;
            if (selected == null) { SetStatus("请先选择网卡。", true); return; }

            var backup = LocalIpStore.FindBackup(_state, selected.Id, selected.Name);
            if (backup == null)
            {
                SetStatus("当前网卡没有可恢复的备份。", true);
                LoadBackupState();
                return;
            }

            // 备份可能按连接名命中（Id 已失效），必须解析为当前实际存在的网卡 Id
            var target = _adapters.FirstOrDefault(
                             a => string.Equals(a.Id, backup.AdapterId, StringComparison.OrdinalIgnoreCase))
                         ?? _adapters.FirstOrDefault(
                             a => string.Equals(a.Name, backup.AdapterName, StringComparison.OrdinalIgnoreCase));
            if (target == null)
            {
                SetStatus($"找不到备份对应的网卡「{backup.AdapterName}」，无法恢复。", true);
                return;
            }

            SelectAdapter(target.Id);
            var request = new LocalIpRequest(
                target.Id, target.Name, backup.Mode, backup.Ip, backup.PrefixLength, backup.Gateway);

            var ok = await RunApplyAsync(request, target, isRestore: true);
            if (!ok) { return; }

            LocalIpStore.RemoveBackup(_state, target.Id);
            if (!string.Equals(backup.AdapterId, target.Id, StringComparison.OrdinalIgnoreCase))
            {
                LocalIpStore.RemoveBackup(_state, backup.AdapterId);
            }
            TrySaveState();
            LoadBackupState();
        }
        catch (Exception ex)
        {
            SetStatus($"恢复失败：{ex.Message}", true);
        }
    }

    /// <summary>实际执行应用：快照备份 → 写入备份（非恢复）→ 后台提权执行；失败回滚备份。返回是否成功。</summary>
    private async Task<bool> RunApplyAsync(LocalIpRequest request, NetworkAdapterInfo adapter, bool isRestore)
    {
        // 写入前快照原备份，应用失败时精确还原，避免丢失旧的还原点
        var hadPreviousBackup = _state.Backups.TryGetValue(adapter.Id, out var previousBackup);
        string? backupWarning = null;
        if (!isRestore) { backupWarning = TrySaveBackup(adapter); }

        var applied = false;
        SetBusy(true);
        SetStatus(isRestore ? "正在恢复上次设置…" : "正在应用本机 IP 配置…", false);
        try
        {
            var result = await Task.Run(() => LocalIpElevation.Apply(request));
            if (!result.Success)
            {
                if (!isRestore) { RevertBackup(adapter.Id, hadPreviousBackup, previousBackup); }
                var hint = !isRestore && !hadPreviousBackup
                    ? "（网络可能已部分变更，可点击『恢复上次设置』尝试还原）"
                    : "";
                SetStatus(ComposeFailure(result) + hint, true);
                return false;
            }
            applied = true;

            // 刷新展示：保持当前网卡选中，回填应用后的新值
            RefreshAdaptersKeepSelection(adapter.Id);

            if (isRestore)
            {
                SetStatus($"{adapter.Name}：{result.Message}（已恢复为修改前的配置）", false);
            }
            else
            {
                if (request.Mode == LocalIpMode.Static)
                {
                    _state.Presets = LocalIpStore.AddPreset(
                        _state.Presets, new LocalIpPreset(request.Ip, request.PrefixLength)).ToList();
                    TrySaveState();
                    LoadPresets();
                }

                var note = backupWarning == null
                    ? ""
                    : $"；修改前配置备份失败，本次无法一键恢复：{backupWarning}";
                SetStatus($"{adapter.Name}：{result.Message}{note}", false);
            }
            return true;
        }
        catch (Exception ex)
        {
            if (!isRestore && !applied) { RevertBackup(adapter.Id, hadPreviousBackup, previousBackup); }
            SetStatus($"应用失败：{ex.Message}", true);
            return false;
        }
        finally
        {
            SetBusy(false);
            LoadBackupState();
        }
    }

    private void Refresh_Click(object sender, RoutedEventArgs e)
    {
        if (_busy) { return; }
        try
        {
            RefreshAdaptersKeepSelection();
            SetStatus("已刷新网卡信息。", false);
        }
        catch (Exception ex)
        {
            SetStatus($"刷新失败：{ex.Message}", true);
        }
    }

    private void Cancel_Click(object sender, RoutedEventArgs e) => Close();

    /// <summary>应用进行中禁止关闭窗口，避免进程/备份状态被中断。</summary>
    private void LocalIpDialog_Closing(object? sender, System.ComponentModel.CancelEventArgs e)
    {
        if (!_busy) { return; }
        e.Cancel = true;
        SetStatus("正在应用网络设置，请稍候…", false);
    }

    // ------------------------------ 状态 / 忙碌 ------------------------------

    private void SetBusy(bool busy)
    {
        _busy = busy;
        AdapterBox.IsEnabled = !busy;
        StaticRadio.IsEnabled = !busy;
        DhcpRadio.IsEnabled = !busy;
        RestoreBtn.IsEnabled = false;
        RefreshBtn.IsEnabled = !busy;
        ApplyBtn.IsEnabled = !busy && SelectedAdapter != null;
        CancelBtn.IsEnabled = !busy;
        foreach (Button preset in PresetPanel.Children) { preset.IsEnabled = !busy; }
        UpdateModeEnabled();
        if (!busy) { LoadBackupState(); }
    }

    private static string ComposeFailure(LocalIpApplyResult result)
    {
        var text = result.Message;
        var outputs = result.Outputs.Where(o => !string.IsNullOrWhiteSpace(o)).ToList();
        if (outputs.Count == 0) { return text; }

        var joined = string.Join(" | ", outputs);
        if (joined.Length > 600) { joined = joined[..600] + "…"; }
        return text + "：" + joined;
    }

    private void SetStatus(string text, bool error)
    {
        StatusText.Text = text;
        StatusText.Foreground = error
            ? (TryFindResource("DangerBrush") as Brush ?? Brushes.Red)
            : (TryFindResource("SecondaryTextBrush") as Brush ?? Brushes.Gray);
    }
}
