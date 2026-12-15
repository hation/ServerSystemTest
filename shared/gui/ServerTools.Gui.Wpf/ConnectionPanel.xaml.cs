using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;

namespace ServerTools.Gui.Wpf;

/// <summary>
/// 共享「连接参数」面板：HDM 地址（可编辑下拉 + 回车记忆）、用户名/密码/记住密码、
/// 连接 / 清除登录状态 / 日志 / 可选凭据按钮。
/// 只做 UI 与事件转发（<c>?.Invoke</c>）：脚本执行、存储、日志、网络全部由宿主 app 负责，
/// 故本类不引用任何 <c>H3CFruGui.*</c>/<c>H3CConfigGui.*</c>。
/// 两个工具的差异（连接文案、是否显示凭据按钮）由属性注入。
/// </summary>
public partial class ConnectionPanel : UserControl
{
    private readonly List<string> _hosts = new();

    /// <summary>内部改控件（设置 ItemsSource/Text/SelectedIndex）时抑制 SelectionChanged 回调。</summary>
    private bool _suppress;

    private bool _showCredentialButtons;

    private bool _showHostHint = true;

    public ConnectionPanel()
    {
        InitializeComponent();
        // 挂勾选/取消勾选：程序化设置 RememberPassword 属性同样会触发，宿主处理须幂等
        SaveCredCheck.Checked += SaveCredCheck_Changed;
        SaveCredCheck.Unchecked += SaveCredCheck_Changed;
    }

    /// <summary>连接按钮被点击。</summary>
    public event EventHandler? ConnectRequested;

    /// <summary>扫描 BMC 被点击。</summary>
    public event EventHandler? ScanRequested;

    /// <summary>设置本机IP 被点击。</summary>
    public event EventHandler? LocalIpRequested;

    /// <summary>清除登录状态被点击。</summary>
    public event EventHandler? ClearSessionRequested;

    /// <summary>日志被点击。</summary>
    public event EventHandler? LogRequested;

    /// <summary>保存当前 HDM 密码被点击。</summary>
    public event EventHandler? SaveCredentialRequested;

    /// <summary>删除已存密码被点击。</summary>
    public event EventHandler? DeleteCredentialRequested;

    /// <summary>「记住密码」勾选状态变化（宿主据此在取消勾选时立即删除已存密文）。</summary>
    public event EventHandler? RememberPasswordChanged;

    /// <summary>地址框回车（参数为去空白的输入文本，可能为空）。</summary>
    public event EventHandler<string>? HostCommitted;

    /// <summary>地址下拉选中项变化（仅用户操作触发，代码设置属性时不触发）。</summary>
    public event EventHandler<string>? HostSelectionChanged;

    /// <summary>
    /// HDM 地址输入框当前文本。写入时不触发 <see cref="HostSelectionChanged"/>；
    /// 若文本与下拉项相同，WPF 可能把 <c>SelectedIndex</c> 匹配为该项，属预期。
    /// 宿主应以本属性为准，不应依赖 <see cref="HostSelectionChanged"/> 完成回填。
    /// </summary>
    public string HostText
    {
        get => HostBox.Text ?? "";
        set
        {
            _suppress = true;
            try { HostBox.Text = value ?? ""; }
            finally { _suppress = false; }
        }
    }

    /// <summary>地址记忆列表：只重绑下拉，不自动选中、不覆盖用户已输入文本。</summary>
    public IReadOnlyList<string> Hosts
    {
        get => _hosts;
        set
        {
            var text = HostBox.Text;
            _hosts.Clear();
            if (value is not null)
            {
                foreach (var item in value)
                {
                    var host = (item ?? "").Trim();
                    if (host.Length == 0) { continue; }
                    if (_hosts.Contains(host, StringComparer.OrdinalIgnoreCase)) { continue; }
                    _hosts.Add(host);
                }
            }
            RebindHosts(text);
        }
    }

    /// <summary>用户名输入框文本。</summary>
    public string UserName
    {
        get => UserBox.Text ?? "";
        set => UserBox.Text = value ?? "";
    }

    /// <summary>密码输入框文本。</summary>
    public string Password
    {
        get => PassBox.Password;
        set => PassBox.Password = value ?? "";
    }

    /// <summary>「记住密码」勾选状态（默认 false）。</summary>
    public bool RememberPassword
    {
        get => SaveCredCheck.IsChecked == true;
        set => SaveCredCheck.IsChecked = value;
    }

    /// <summary>是否显示「保存当前 HDM 密码」/「删除已存密码」（默认 false）。</summary>
    public bool ShowCredentialButtons
    {
        get => _showCredentialButtons;
        set
        {
            _showCredentialButtons = value;
            UpdateCredentialButtonsVisibility();
        }
    }

    /// <summary>连接按钮文案（FRU「连接并查看」/ Config「连接」）。</summary>
    public string ConnectButtonText
    {
        get => ConnectBtn.Content?.ToString() ?? "";
        set => ConnectBtn.Content = value ?? "";
    }

    /// <summary>是否显示第 4 行的空态提示（默认 true）。</summary>
    public bool ShowHostHint
    {
        get => _showHostHint;
        set
        {
            _showHostHint = value;
            HostHint.Visibility = value ? Visibility.Visible : Visibility.Collapsed;
        }
    }

    /// <summary>空态提示文案（默认与 XAML 一致，供 Config 覆盖）。</summary>
    public string HostHintText
    {
        get => HostHint.Text ?? "";
        set => HostHint.Text = value ?? "";
    }

    /// <summary>禁用/恢复全部输入与按钮；恢复时凭据按钮可见性按 <see cref="ShowCredentialButtons"/> 重算。</summary>
    public void SetBusy(bool busy)
    {
        var enabled = !busy;
        HostBox.IsEnabled = enabled;
        UserBox.IsEnabled = enabled;
        PassBox.IsEnabled = enabled;
        SaveCredCheck.IsEnabled = enabled;
        ScanBmcBtn.IsEnabled = enabled;
        LocalIpBtn.IsEnabled = enabled;
        ConnectBtn.IsEnabled = enabled;
        ClearSessionBtn.IsEnabled = enabled;
        LogBtn.IsEnabled = enabled;
        SaveCredBtn.IsEnabled = enabled;
        DeleteCredBtn.IsEnabled = enabled;
        UpdateCredentialButtonsVisibility();
    }

    /// <summary>单独控制「日志」按钮可用性（任务运行中仍允许查看日志；<see cref="SetBusy"/> 之后调用可覆盖其结果）。</summary>
    public void SetLogEnabled(bool enabled) => LogBtn.IsEnabled = enabled;

    /// <summary>把焦点放到地址框（登录页显示时调用）。</summary>
    public void FocusHost() => HostBox.Focus();

    private void UpdateCredentialButtonsVisibility()
    {
        var visibility = _showCredentialButtons ? Visibility.Visible : Visibility.Collapsed;
        SaveCredBtn.Visibility = visibility;
        DeleteCredBtn.Visibility = visibility;
    }

    /// <summary>
    /// 重绑下拉项并保持调用前的文本，全程在 <see cref="_suppress"/> 守卫内，不触发 <see cref="HostSelectionChanged"/>。
    /// 若文本与下拉项相同，WPF 可能把 <c>SelectedIndex</c> 匹配为该项，属预期；宿主不得依赖「无选中」。
    /// </summary>
    private void RebindHosts(string text)
    {
        _suppress = true;
        try
        {
            HostBox.ItemsSource = _hosts.ToArray();
            HostBox.SelectedIndex = -1;
            HostBox.Text = text ?? "";
        }
        finally
        {
            _suppress = false;
        }
    }

    private void HostBox_KeyDown(object sender, KeyEventArgs e)
    {
        if (e.Key != Key.Enter) { return; }

        var host = HostText.Trim();
        if (host.Length > 0 && !_hosts.Contains(host, StringComparer.OrdinalIgnoreCase))
        {
            _hosts.Add(host);
            RebindHosts(HostBox.Text);
        }
        HostCommitted?.Invoke(this, host);
    }

    private void HostBox_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_suppress) { return; }
        if (HostBox.SelectedItem is string host && host.Length > 0)
        {
            HostSelectionChanged?.Invoke(this, host);
        }
    }

    private void Connect_Click(object sender, RoutedEventArgs e) => ConnectRequested?.Invoke(this, EventArgs.Empty);

    private void Scan_Click(object sender, RoutedEventArgs e) => ScanRequested?.Invoke(this, EventArgs.Empty);

    private void LocalIp_Click(object sender, RoutedEventArgs e) => LocalIpRequested?.Invoke(this, EventArgs.Empty);

    private void ClearSession_Click(object sender, RoutedEventArgs e) => ClearSessionRequested?.Invoke(this, EventArgs.Empty);

    private void Log_Click(object sender, RoutedEventArgs e) => LogRequested?.Invoke(this, EventArgs.Empty);

    private void SaveCredential_Click(object sender, RoutedEventArgs e) => SaveCredentialRequested?.Invoke(this, EventArgs.Empty);

    private void DeleteCredential_Click(object sender, RoutedEventArgs e) => DeleteCredentialRequested?.Invoke(this, EventArgs.Empty);

    /// <summary>勾选/取消勾选都转发；只发事件，绝不回写 <c>SaveCredCheck.IsChecked</c>（否则递归）。</summary>
    private void SaveCredCheck_Changed(object sender, RoutedEventArgs e)
        => RememberPasswordChanged?.Invoke(this, EventArgs.Empty);
}
