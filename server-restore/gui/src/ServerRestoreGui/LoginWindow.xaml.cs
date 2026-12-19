using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Media;
using ServerRestore.Core.Connect;
using ServerRestore.Core.Probe;
using ServerTools.Gui.Core;

namespace ServerRestoreGui;

/// <summary>
/// 登录页：复用共享 <see cref="ServerTools.Gui.Wpf.ConnectionPanel"/>。
/// 「连接」= 一次只读能力探测（校验地址/账号/口令真的能用，断开/错口令都有明确原因），
/// 成功后按「记住密码」勾选状态调用 <see cref="ConnectionMemory.Remember"/>，再让宿主进主窗口。
/// <para>
/// 面板上的其它按钮在本工具没有对应业务，但必须<b>有明确响应</b>（点了没反应会被当成卡死）：
/// 扫描 BMC / DHCP 发现 / 设置本机IP → 状态栏说明"不可用"；
/// 清除登录状态 → 真正清掉本机登录记忆（本工具唯一的"忘记凭据"入口）；日志 → 打开本机数据目录。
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
        Conn.ScanRequested += (_, _) => NotAvailable("扫描 BMC");
        Conn.DhcpDiscoverRequested += (_, _) => NotAvailable("DHCP 发现");
        Conn.LocalIpRequested += (_, _) => NotAvailable("设置本机IP");
        Conn.ClearSessionRequested += (_, _) => ForgetLoginMemory();
        Conn.LogRequested += (_, _) => OpenDataDirectory();

        // 默认勾选「记住密码」：restore 的决策是"记住主机+凭据、下次直接进主窗口"；
        // 用户可主动取消，取消后只记主机、不落口令（下次启动回落到本页）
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
                // 按用户的「记住密码」选择执行：取消勾选 → 只记主机并删除已存密文
                _memory.Remember(profile, rememberPassword: Conn.RememberPassword);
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

    /// <summary>本工具没有的业务：给出明确原因，不让按钮看起来"点了没反应"。</summary>
    private void NotAvailable(string feature) =>
        SetStatus($"{feature} 在 Server Restore 中不可用（请直接输入 HDM 地址、账号与口令）。", true);

    /// <summary>清除登录状态 = 忘记本机登录记忆（主机 + DPAPI 密文），并清空已输入的密码。</summary>
    private void ForgetLoginMemory()
    {
        try
        {
            _memory.Forget();
        }
        catch (Exception ex)
        {
            SetStatus($"清除本机登录记忆失败：{ex.Message}", true);
            return;
        }

        Conn.Password = "";
        Conn.RememberPassword = false;
        SetStatus("已清除本机登录记忆（主机与凭据），下次启动需重新登录。", false);
    }

    /// <summary>「日志」：本工具没有脚本日志，打开本机数据目录（登录记忆/错误日志所在处）。</summary>
    private void OpenDataDirectory()
    {
        var dir = AppPaths.AppDataDir;
        if (!Directory.Exists(dir))
        {
            SetStatus($"暂无本机数据目录：{dir}", true);
            return;
        }

        try
        {
            Process.Start(new ProcessStartInfo(dir) { UseShellExecute = true });
            SetStatus($"已打开本机数据目录：{dir}", false);
        }
        catch (Exception ex)
        {
            SetStatus($"打不开数据目录：{ex.Message}（{dir}）", true);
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
