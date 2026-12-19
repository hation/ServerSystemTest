using System.Windows;
using System.Windows.Media;
using ServerRestore.Core.Connect;
using ServerRestore.Core.Probe;
using ServerTools.Gui.Core;

namespace ServerRestoreGui;

/// <summary>
/// 登录页：只放共享 <see cref="ServerTools.Gui.Wpf.ConnectionPanel"/> 的「连接」按钮。
/// 「连接」= 一次只读能力探测（校验地址/账号/口令真的能用，断开/错口令都有明确原因），
/// 成功后 <see cref="ConnectionMemory.Remember"/> 记住主机与凭据，再让宿主进主窗口。
/// <para>
/// 面板上的扫描 BMC / DHCP 发现 / 设置本机IP / 清除登录状态 / 日志 不属于本任务，
/// 本页不订阅其事件（点击无动作），不影响登录主流程。
/// </para>
/// </summary>
public partial class LoginWindow : HandyControl.Controls.Window
{
    private readonly ConnectionMemory _memory;
    private bool _busy;

    public LoginWindow(ConnectionMemory memory, ConnectionProfile? suggested = null)
    {
        ArgumentNullException.ThrowIfNull(memory);
        InitializeComponent();
        _memory = memory;

        Conn.ConnectRequested += Connect;
        Conn.RememberPassword = true;

        // 地址记忆：已记住的主机 + 主窗口当前主机（切换时带入），归一化后去重
        var restored = memory.TryRestore(out var saved) ? saved : null;
        var hosts = new List<string>();
        if (!string.IsNullOrWhiteSpace(suggested?.Host)) { hosts.Add(suggested.Host); }
        if (!string.IsNullOrWhiteSpace(restored?.Host)) { hosts.Add(restored.Host); }
        Conn.Hosts = HostNormalizer.NormalizeAll(hosts);
        Conn.HostText = HostNormalizer.Normalize(suggested?.Host ?? restored?.Host);
        Conn.UserName = suggested?.User ?? restored?.User ?? "admin";
        Conn.FocusHost();
    }

    /// <summary>登录成功后的完整连接参数；取消/未登录时为 <see langword="null"/>。</summary>
    public ConnectionProfile? Profile { get; private set; }

    private async void Connect(object? sender, EventArgs e)
    {
        if (_busy)
        {
            return;
        }

        // 归一化后写回地址栏：地址记忆/参数只拿裸地址 host[:port]
        var host = HostNormalizer.Normalize(Conn.HostText);
        Conn.HostText = host;
        var user = Conn.UserName.Trim();
        var pass = Conn.Password;

        if (host.Length == 0) { SetStatus("请输入 HDM 地址。", true); return; }
        if (user.Length == 0) { SetStatus("请输入用户名。", true); return; }
        if (pass.Length == 0) { SetStatus("请输入密码。", true); return; }

        SetBusy(true);
        SetStatus("正在连接 HDM（只读探测，不写入设备）…", false);
        try
        {
            // 探测把"连不上/品牌不识/定位失败"折成报告里的原因，不抛异常；这里也兜一层，断网不能崩
            var probe = await new CapabilityProbe().RunAsync(host, user, pass, skipTls: true, CancellationToken.None);
            if (!probe.Succeeded)
            {
                SetStatus($"连接失败：{ProbeText.FirstReason(probe)}", true);
                return;
            }

            var profile = new ConnectionProfile(host, user, pass);
            try
            {
                _memory.Remember(profile);
            }
            catch (Exception ex)
            {
                // 记住失败不影响本次登录；下次启动会要求重新登录
                SetStatus($"已连接，但登录记忆保存失败：{ex.Message}", true);
            }

            Profile = profile;
            DialogResult = true;
        }
        catch (Exception ex)
        {
            SetStatus($"连接失败：{ex.Message}", true);
        }
        finally
        {
            SetBusy(false);
        }
    }

    private void SetBusy(bool busy)
    {
        _busy = busy;
        Conn.SetBusy(busy);
    }

    private void SetStatus(string text, bool error)
    {
        StatusText.Text = text;
        StatusText.Foreground = error
            ? (TryFindResource("DangerBrush") as Brush ?? Brushes.Red)
            : (TryFindResource("SecondaryTextBrush") as Brush ?? Brushes.Gray);
    }
}
