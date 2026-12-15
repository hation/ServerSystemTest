using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Windows;
using System.Windows.Media;
using System.Windows.Threading;
using H3CFruGui.Core;
using HandyControl.Controls;
using ServerTools.Gui.Core;
using ServerTools.Gui.Wpf;

namespace H3CFruGui;

/// <summary>
/// 登录页状态快照：主题切换重建登录页时回填输入、窗口位置、状态文案与已产生的运行日志
/// （含密码与日志文本，仅在进程内存中传递，不落盘；日志文本只在重建时整体复制一次）。
/// </summary>
internal sealed record FruLoginState(string Host, string User, string Pass, int DeviceId,
    bool IpmiEnabled, bool IpmiPreferred, string IpmiTool, int IpmiPort,
    double Left, double Top, double Width,
    string Status, bool StatusIsError, string Log);

/// <summary>
/// FRU 登录页：承载连接参数（共享 <see cref="ConnectionPanel"/>）、IPMI 配置、凭据管理、目标设备号，
/// 并在这里跑 <c>H3C-FRU.ps1 Show</c>（进度 / 停止 / 日志）；成功后触发 <see cref="Connected"/>，
/// 由 <see cref="App"/> 打开主窗口并隐藏本页。失败留在本页（红色状态 + 日志可查）。
/// 关闭本页且未进入主窗口 → 应用退出（<c>ShutdownMode=OnLastWindowClose</c>）。
/// </summary>
public partial class LoginWindow : HandyControl.Controls.Window
{
    // ---- 存储：HDM 地址记忆 / IPMI 配置 / 凭据（DPAPI 加密落盘）/ 登录记忆（地址 + 用户名 + 记住密码）----
    private readonly HostsStore _hostsStore = new(Path.Combine(ScriptPaths.AppDataDir, "hosts.json"));
    private readonly IpmiOptionsStore _ipmiStore = new(Path.Combine(ScriptPaths.AppDataDir, "ipmi.json"));
    private readonly ICredentialStore _credentials = new FileCredentialStore(Path.Combine(ScriptPaths.AppDataDir, "login-secret.json"));
    private readonly LoginPreferencesStore _loginPrefs = new(Path.Combine(ScriptPaths.AppDataDir, "login.json"));

    /// <summary>构造时传入的重建状态；OnLoaded 回填完成后置空（避免日志字符串被第二份引用长期持有）。</summary>
    private FruLoginState? _state;
    private readonly StringBuilder _log = new();

    /// <summary>已按状态/持久化配置完成首次回填（Hide 后再 Show 触发 Loaded 时不再覆盖用户输入）。</summary>
    private bool _initialized;

    /// <summary>StatusText 当前是否错误色（随快照传递给重建后的登录页）。</summary>
    private bool _statusIsError;

    // ---- 运行态（Show / 清除登录状态共用）----
    private Process? _proc;
    private DispatcherTimer? _progressTimer;

    // ---- 扫描 BMC：上次使用的扫描范围（只存范围，不存密码）----
    private IReadOnlyList<string> _scanRanges = Array.Empty<string>();

    /// <summary>查看场景进度段（ProgressScanner 7 阶段表下标）：连接→查询→完成。</summary>
    private static readonly (string Label, int StageIdx)[] ViewMilestones =
        { ("连接中", 0), ("查询中", 1), ("完成", 6) };

    /// <summary>连接成功：参数为冻结的会话与 Show 结果，由 App 打开主窗口。</summary>
    internal event Action<FruSession, FruResult>? Connected;

    public LoginWindow() : this(null) { }

    internal LoginWindow(FruLoginState? state)
    {
        InitializeComponent();
        _state = state;

        // FRU 默认不记住密码（密码走会话缓存复用）：实际勾选状态在 OnLoaded 由 login.json 的持久化记忆恢复。
        Conn.RememberPassword = false;

        Conn.ConnectRequested += (_, _) => Connect();
        Conn.ScanRequested += (_, _) => ScanBmc();
        Conn.LocalIpRequested += (_, _) => LocalIp();
        Conn.ClearSessionRequested += (_, _) => ClearSession();
        Conn.LogRequested += (_, _) => LogViewerDialog.Show(this, () => _log.ToString(), ScriptPaths.CmdLogPath);
        Conn.SaveCredentialRequested += (_, _) => SaveCredential();
        Conn.DeleteCredentialRequested += (_, _) => DeleteCredential();
        Conn.HostCommitted += (_, host) => RememberHost(host);
        Conn.HostSelectionChanged += (_, host) => FillCredentials(host);
        // 「记住密码」勾选变化：取消勾选立即删除该地址的已存密文（用户直接关窗也不残留）。
        // 程序化赋值同样会触发事件，故处理器只读勾选状态、不写复选框（天然无递归）且全程幂等。
        Conn.RememberPasswordChanged += (_, _) =>
        {
            if (!Conn.RememberPassword) { DeleteStoredPassword(Conn.HostText); }
        };

        // 关闭登录页即退出应用（预期语义）：仍有子进程时先杀进程树；不弹确认框阻塞退出。
        // 用代码订阅而非 XAML 属性，避免绑定到 HandyControl.Controls.Window 可能隐藏的同名事件。
        Closing += OnClosing;

        // 主题重建时保留窗口位置（登录页已在屏幕中央显示过才有实际 Left/Top）
        if (state is not null)
        {
            if (state.Width > 0) { Width = state.Width; }
            if (!double.IsNaN(state.Left) && !double.IsNaN(state.Top))
            {
                WindowStartupLocation = WindowStartupLocation.Manual;
                Left = state.Left;
                Top = state.Top;
            }
        }
    }

    private void OnLoaded(object sender, RoutedEventArgs e)
    {
        // Hide→Show（「切换连接」回到本页）会再次触发 Loaded：此时保留上次输入，只刷新地址记忆。
        if (_initialized)
        {
            var remembered = FruArgsBuilder.NormalizeHosts(_hostsStore.Load());
            Conn.Hosts = remembered;
            Conn.ShowHostHint = remembered.Count == 0;
            Conn.FocusHost();
            return;
        }
        _initialized = true;

        var hosts = FruArgsBuilder.NormalizeHosts(_hostsStore.Load());
        Conn.Hosts = hosts;
        Conn.ShowHostHint = hosts.Count == 0;

        // 外部传入的重建状态优先，其次上次持久化的 IPMI 配置
        var ipmi = _ipmiStore.Load();
        EnableIpmiCheck.IsChecked = _state?.IpmiEnabled ?? ipmi.Enabled;
        PreferredIpmiCheck.IsChecked = _state?.IpmiPreferred ?? ipmi.Preferred;
        var tool = _state?.IpmiTool ?? ipmi.Tool ?? "";
        // 默认填入本工具目录 tools\ipmitool.exe 的绝对路径（存在时）；用户可清除后自定义。
        IpmiToolBox.Text = string.IsNullOrWhiteSpace(tool) ? AutoDetectBundledIpmiTool() : tool;
        IpmiPortBox.Value = _state?.IpmiPort ?? ipmi.Port;
        DeviceIdBox.Value = _state?.DeviceId ?? 0;

        // 上次登录记忆：地址 + 用户名 + 「记住密码」勾选状态（只在 OnLoaded 读取一次，须在重绑下拉之后写入输入框）
        var prefs = _loginPrefs.Load();
        Conn.HostText = _state?.Host ?? prefs.LastHost;
        Conn.UserName = _state?.User ?? prefs.LastUser;
        Conn.Password = _state?.Pass ?? "";
        // 主题重建时快照给的是当前输入，勾选状态仍以持久化记忆为准，避免换肤后勾选丢失
        Conn.RememberPassword = prefs.RememberPassword;

        // 记住密码且该地址有密文 → 自动填回（未记住/读不到/解密为空则留空，由用户手输）
        if (_state is null && prefs.RememberPassword && !string.IsNullOrEmpty(prefs.LastHost))
        {
            var saved = _credentials.Read(CredTarget(prefs.LastHost));
            if (saved is not null && !string.IsNullOrEmpty(saved.Pass)) { Conn.Password = saved.Pass; }
        }

        _scanRanges = ScanRangesStore.Load(ScriptPaths.ScanRangesPath);
        Conn.FocusHost();

        // 主题重建回填：状态文案（含错误色）与已产生的运行日志（整段复制一次，之后继续追加）
        if (_state is { } snapshot)
        {
            if (!string.IsNullOrEmpty(snapshot.Status)) { SetStatus(snapshot.Status, snapshot.StatusIsError); }
            if (!string.IsNullOrEmpty(snapshot.Log)) { _log.Append(snapshot.Log); }
        }
        // 回填完毕即丢弃快照：日志字符串不再被第二份引用持有（唯一副本是 _log 自身），不随重建累积
        _state = null;
    }

    /// <summary>登录页状态快照（App 主题重建时回填）。
    /// 若本实例尚未 Show 过（未消费构造时传入的快照），直接原样返回该快照：
    /// 隐藏状态下连续换肤不会把控件值（还是空白）当成状态，导致地址/账号/IPMI/日志被清空。</summary>
    internal FruLoginState CaptureState()
    {
        if (!_initialized && _state is { } pending) { return pending; }
        return new FruLoginState(
            Host: Conn.HostText, User: Conn.UserName, Pass: Conn.Password,
            DeviceId: (int)DeviceIdBox.Value,
            IpmiEnabled: EnableIpmiCheck.IsChecked == true,
            IpmiPreferred: PreferredIpmiCheck.IsChecked == true,
            IpmiTool: IpmiToolBox.Text ?? "",
            IpmiPort: (int)IpmiPortBox.Value,
            Left: Left, Top: Top, Width: Width,
            Status: StatusText.Text, StatusIsError: _statusIsError, Log: _log.ToString());
    }

    /// <summary>HDM 凭据 target 键：<c>H3CFruGui/Bmc/&lt;host&gt;</c>（与 IPMI 的 <c>:ipmi</c> 后缀区分）。</summary>
    private static string CredTarget(string host) => "H3CFruGui/Bmc/" + FruArgsBuilder.NormalizeHost(host);

    /// <summary>探测部署包内 tools\ipmitool.exe 的绝对路径；不存在返回空串（留空由脚本回退自动选择）。</summary>
    private static string AutoDetectBundledIpmiTool()
    {
        try
        {
            var p = Path.Combine(AppContext.BaseDirectory, "tools", "ipmitool.exe");
            return File.Exists(p) ? p : "";
        }
        catch { return ""; }
    }

    // ---------------- 地址记忆 / 凭据填充 ----------------

    /// <summary>新地址回车 / 连接 / 扫描选中后加入记忆列表，并（默认）顺带填充保存过的凭据。
    /// <paramref name="fillCredential"/> 为 false 时只记忆地址：连接路径用用户刚输入的凭据，
    /// 避免已存旧值覆盖输入框而让「界面口令」与「实际使用的口令」不一致。</summary>
    private void RememberHost(string host, bool fillCredential = true)
    {
        host = FruArgsBuilder.NormalizeHost(host ?? "");
        if (string.IsNullOrEmpty(host)) return;
        var hosts = FruArgsBuilder.NormalizeHosts(_hostsStore.Add(host));
        Conn.Hosts = hosts;
        Conn.ShowHostHint = hosts.Count == 0;
        if (fillCredential) { FillCredentials(host); }
    }

    /// <summary>读取目标主机的 HDM 凭据回填面板（无保存则不覆盖用户输入）。
    /// 未勾选「记住密码」时不读密文、不填口令：切换下拉 / 回车触发本方法也不会把口令偷偷填回。</summary>
    private void FillCredentials(string host)
    {
        if (!Conn.RememberPassword) { return; }
        var hdm = _credentials.Read(CredTarget(host));
        if (hdm is null) { return; }
        Conn.UserName = hdm.User;
        Conn.Password = hdm.Pass;
    }

    /// <summary>
    /// 连接成功后才落盘的登录记忆：勾选「记住密码」写本机密文，并记录地址 / 用户名 / 勾选状态。
    /// 用调用方传入的「本次实际连接使用的」host / user / pass，避免回调期间用户改输入框导致记错。
    /// 落盘失败只记日志，不影响已成功的连接。
    /// </summary>
    private void SaveLoginMemory(string host, string user, string pass, bool remember)
    {
        try
        {
            if (remember) { _credentials.Write(CredTarget(host), user, pass); }
            _loginPrefs.Save(new LoginPreferences
            {
                LastHost = host,
                LastUser = user,
                RememberPassword = remember,
            });
        }
        catch (Exception ex) { AppendLog("登录记忆保存失败（不影响本次连接）：" + ex.Message); }
    }

    /// <summary>
    /// 等同「取消勾选记住密码」：取消勾选 + 删除该地址的本机密文 + 落盘 RememberPassword=false。
    /// 幂等：重复调用（密文本就不存在）无副作用；失败只记日志，不阻断调用方流程。
    /// </summary>
    private void ForgetPassword(string host)
    {
        Conn.RememberPassword = false;
        DeleteStoredPassword(host);
    }

    /// <summary>
    /// 删除该地址的本机密文并落盘「不记住密码」（不改复选框，供勾选变化事件调用，故不会递归）。
    /// 幂等：密文本就不存在时无副作用；失败只记日志，绝不把异常抛回 UI 事件。
    /// </summary>
    private void DeleteStoredPassword(string host)
    {
        try
        {
            var normalized = HostNormalizer.Normalize(host);
            if (!string.IsNullOrEmpty(normalized)) { _credentials.Delete(CredTarget(normalized)); }
            var prefs = _loginPrefs.Load();
            prefs.RememberPassword = false;
            _loginPrefs.Save(prefs);
        }
        catch (Exception ex) { AppendLog("删除本机已存口令失败：" + ex.Message); }
    }

    // ---------------- 扫描 BMC / 设置本机IP / 清除登录状态 ----------------

    /// <summary>扫描 BMC：弹「扫描范围」对话框（带当前账号/密码与上次范围）→ 选中候选回填地址/账号/密码。</summary>
    private void ScanBmc()
    {
        if (_proc != null) { Growl.Warning("已有任务运行中，请先等待结束或停止。"); return; }
        var host = Conn.HostText.Trim();
        var user = Conn.UserName.Trim();
        var pass = Conn.Password;
        if (string.IsNullOrEmpty(pass)) { pass = _credentials.Read(CredTarget(host))?.Pass ?? ""; }

        var dlg = ScanRangeDialog.Show(this, new ScanRangeDialogOptions
        {
            User = user,
            Password = pass,
            Ranges = _scanRanges,
            TimeoutSec = 15,
            ShowPasswordBox = true,
            ShowTimeoutBox = true,
            AllowCancelRunning = true,
            ShowLoginButtonColumn = false,
            Service = new FruDiscoverScanService(),
        });
        _scanRanges = ScanRangeParser.SplitRaw(dlg.RawRangesText);
        ScanRangesStore.Save(ScriptPaths.ScanRangesPath, _scanRanges);
        if (dlg.SelectedBase is null) { return; }

        var picked = FruArgsBuilder.NormalizeHost(dlg.SelectedBase);
        RememberHost(picked);
        Conn.HostText = picked;
        Conn.UserName = dlg.SelectedUser;
        if (!string.IsNullOrEmpty(dlg.ScanPassword)) { Conn.Password = dlg.ScanPassword; }
        else if (_credentials.Read(CredTarget(picked)) is null)
        {
            Conn.Password = "";
            Growl.Warning("已填充地址与账号；该主机未保存密码，请手动输入。");
        }
    }

    /// <summary>打开「设置本机IP」弹窗（仅有线以太网卡）；带入当前 HDM 地址用于默认网卡选择；成功应用后回填新 IP。</summary>
    private void LocalIp()
    {
        var result = LocalIpDialog.Show(this, Conn.HostText.Trim(), ScriptPaths.AppDataDir, ethernetOnly: true);
        if (result.Applied && !string.IsNullOrWhiteSpace(result.Ipv4)) { Conn.HostText = result.Ipv4; }
    }

    /// <summary>清除登录状态：两键确认（确认按钮文本：确认清除）→ H3C-SessionCache.ps1 -Action Clear 全部清空；
    /// 清空成功后再同步清掉本机已存口令（等同取消勾选「记住密码」），否则密文会残留。</summary>
    private void ClearSession()
    {
        if (_proc != null) { Growl.Warning("已有任务运行中，请先等待结束或停止。"); return; }
        if (!ConfirmDialog.Show("将删除本机保存的 HDM 登录状态", "确认清除")) { return; }

        var batch = "C" + DateTime.Now.ToString("yyyyMMdd_HHmmss");
        var outDir = Path.Combine(ScriptPaths.OutRoot, batch);
        var args = FruArgsBuilder.SessionCacheClear(outDir);
        RunTask(ScriptPaths.SessionCacheScript, args, outDir, dir =>
        {
            if (ResultParser.Parse(Path.Combine(dir, "result.json")).Success)
            {
                // 会话缓存已清空 → 顺带清本机密文与「记住密码」勾选，避免「清了会话却还记得口令」
                ForgetPassword(Conn.HostText);
                SetStatus("已清除本机保存的 HDM 登录状态。", error: false);
                Growl.Success("已清除本机保存的 HDM 登录状态。");
            }
            else
            {
                SetStatus("清除登录状态失败，详见运行日志。", error: true);
                Growl.Error("清除登录状态失败，详见运行日志。");
            }
        }, ViewMilestones);
    }

    // ---------------- 凭据管理 ----------------

    /// <summary>保存当前输入的 HDM 凭据（target = H3CFruGui/Bmc/&lt;host&gt;）。
    /// 按钮语义 = 显式保存口令：写成功后同步勾上「记住密码」并落盘，避免「没勾选却记了口令」的界面/磁盘不一致。</summary>
    private void SaveCredential()
    {
        var host = Conn.HostText.Trim();
        if (string.IsNullOrEmpty(host)) { Growl.Warning("请先填写 HDM 地址。"); return; }
        var user = Conn.UserName.Trim();
        var pass = Conn.Password;
        if (string.IsNullOrEmpty(user) || string.IsNullOrEmpty(pass)) { Growl.Warning("请先填写用户名与密码。"); return; }
        try { _credentials.Write(CredTarget(host), user, pass); }
        catch (Exception ex)
        {
            // 写盘失败（文件被占用/无权限）不得谎报成功，也不置勾选
            AppendLog("保存 HDM 凭据失败：" + ex.Message);
            Growl.Error("保存 HDM 凭据失败：" + ex.Message);
            return;
        }
        Conn.RememberPassword = true;
        try
        {
            var prefs = _loginPrefs.Load();
            prefs.RememberPassword = true;
            _loginPrefs.Save(prefs);
        }
        catch (Exception ex) { AppendLog("「记住密码」勾选状态保存失败：" + ex.Message); }
        SetStatus($"已保存 {host} 的 HDM 凭据。", error: false);
        Growl.Success($"已保存 {host} 的 HDM 凭据。");
    }

    /// <summary>删除当前 HDM 地址的已存凭据（无则无操作）。</summary>
    private void DeleteCredential()
    {
        var host = Conn.HostText.Trim();
        if (string.IsNullOrEmpty(host)) { Growl.Warning("请先填写 HDM 地址。"); return; }
        try { _credentials.Delete(CredTarget(host)); }
        catch (Exception ex)
        {
            AppendLog("删除 HDM 凭据失败：" + ex.Message);
            Growl.Error("删除 HDM 凭据失败：" + ex.Message);
            return;
        }
        SetStatus($"已删除 {host} 的 HDM 凭据。", error: false);
        Growl.Success($"已删除 {host} 的 HDM 凭据。");
    }

    // ---------------- 连接（Show） ----------------

    /// <summary>
    /// 连接：校验地址/用户名（密码空时回退已存凭据，仍空则放行让脚本走会话缓存）→
    /// 取消勾选「记住密码」时立刻删除已存密文 → 持久化 IPMI 配置 → 运行 <c>H3C-FRU.ps1 Show</c>（进度 + 停止 + 日志）。
    /// 勾选时的密文与登录记忆一律等连接成功后再落盘（见 <see cref="SaveLoginMemory"/>）。
    /// </summary>
    private void Connect()
    {
        if (_proc != null) { Growl.Warning("已有任务运行中，请先等待结束或停止。"); return; }
        if (!File.Exists(ScriptPaths.FruScript))
        {
            SetStatus($"未找到脚本 {ScriptPaths.FruScript}（部署时与 exe 旁挂）。", error: true);
            Growl.Error($"未找到脚本 {ScriptPaths.FruScript}（部署时与 exe 旁挂）。");
            return;
        }

        // 归一化并写回地址栏：用户粘贴 https://<ip> 时，脚本参数与记忆地址只拿裸地址
        var host = HostNormalizer.Normalize(Conn.HostText);
        Conn.HostText = host;
        if (string.IsNullOrEmpty(host)) { SetStatus("请输入 HDM 地址。", error: true); Growl.Warning("请输入 HDM 地址。"); return; }
        var user = Conn.UserName.Trim();
        var pass = Conn.Password;
        if (string.IsNullOrEmpty(pass))
        {
            // 密码空时回退读保存的凭据（免重复输入；v1.0 行为）
            var cred = _credentials.Read(CredTarget(host));
            if (cred != null)
            {
                user = cred.User;
                pass = cred.Pass;
                Conn.UserName = user;
                Conn.Password = pass;
            }
            // 凭据也没有 → 放行空 Pass（v1.1 门禁放宽）：脚本走缓存登录，无缓存时脚本报认证错误不挂起
        }
        if (string.IsNullOrEmpty(user)) { SetStatus("请输入用户名。", error: true); Growl.Warning("请输入用户名。"); return; }

        // 只记忆地址，不回填已存凭据：本方法上方已把「用户本次输入」写进 user/pass 局部变量，
        // 若此处回填旧值会冲掉输入框，造成界面显示的口令与实际传参不一致。
        RememberHost(host, fillCredential: false);
        // 取消勾选 → 立刻删除该地址的密文（连接失败也删，绝不留下旧口令）；
        // 勾选时的写入必须等连接成功再做，否则地址打错 / 口令输错会覆盖「上次成功连接」的记忆并写入错误口令。
        var remember = Conn.RememberPassword;
        if (!remember) { ForgetPassword(host); }

        var ipmi = CurrentIpmi();
        try { _ipmiStore.Save(ipmi); } catch { /* 持久化失败不阻断连接 */ }

        var normalized = FruArgsBuilder.NormalizeHost(host);
        var deviceId = (int)DeviceIdBox.Value;
        var batch = "V" + DateTime.Now.ToString("yyyyMMdd_HHmmss");
        var outDir = Path.Combine(ScriptPaths.OutRoot, batch);
        var args = FruArgsBuilder.Show(host, user, pass, deviceId, outDir, ipmi);

        SetStatus("正在连接并读取 FRU 字段…", error: false);
        ProgressBar.Value = 0;
        StageText.Text = "连接中";
        RunTask(ScriptPaths.FruScript, args, outDir,
            dir => ParseShowResult(dir, normalized, user, pass, deviceId, ipmi, remember), ViewMilestones);
    }

    /// <summary>Show 结束：成功 → 先落盘登录记忆，再触发 <see cref="Connected"/>（App 打开主窗口）；
    /// 失败 → 不写任何登录记忆 / 凭据（不覆盖已存的正确口令），留在本页并红色提示。</summary>
    private void ParseShowResult(string outDir, string host, string user, string pass, int deviceId,
        IpmiOptions ipmi, bool remember)
    {
        var result = ResultParser.Parse(Path.Combine(outDir, "result.json"));
        if (result.Success)
        {
            SaveLoginMemory(host, user, pass, remember);
            SetStatus($"连接成功，已加载 {result.Fields.Count} 项 FRU 字段。", error: false);
            Connected?.Invoke(new FruSession(host, user, pass, deviceId, ipmi), result);
            return;
        }

        ProgressBar.Value = 0;
        StageText.Text = "失败";
        SetStatus("连接失败：请检查 HDM 地址/用户名/密码（密码留空时确认本机已保存登录状态），详见运行日志。", error: true);
        Growl.Error("连接失败，请检查 HDM 地址/用户名/密码（密码留空时确认本机已保存登录状态），详见运行日志。");
    }

    /// <summary>由 IPMI 四个控件组装配置（User/Pass 恒 null，脚本回退 HDM 凭据）。</summary>
    private IpmiOptions CurrentIpmi() => new(
        Tool: string.IsNullOrWhiteSpace(IpmiToolBox.Text) ? null : IpmiToolBox.Text.Trim(),
        User: null,
        Pass: null,
        Port: (int)IpmiPortBox.Value,
        Enabled: EnableIpmiCheck.IsChecked == true,
        Preferred: PreferredIpmiCheck.IsChecked == true);

    /// <summary>浏览选择 ipmitool.exe；选中后写入输入框并立即持久化，下次启动读取新地址而非默认。</summary>
    private void BrowseIpmi_Click(object sender, RoutedEventArgs e)
    {
        var dlg = new Microsoft.Win32.OpenFileDialog
        {
            Title = "选择 ipmitool.exe",
            Filter = "ipmitool 可执行文件|ipmitool.exe|所有文件|*.*",
            CheckFileExists = true,
        };
        if (dlg.ShowDialog(this) == true)
        {
            IpmiToolBox.Text = dlg.FileName;
            SaveIpmiToolToStore();
        }
    }

    /// <summary>清除 ipmitool 路径：恢复留空自动选择（本工具目录 tools\ipmitool.exe）；同时持久化清除。</summary>
    private void ClearIpmi_Click(object sender, RoutedEventArgs e)
    {
        IpmiToolBox.Text = "";
        SaveIpmiToolToStore();
    }

    /// <summary>把当前 IPMI 配置（含 ipmitool 路径）持久化，确保浏览/清除选择跨启动保留。</summary>
    private void SaveIpmiToolToStore()
    {
        try
        {
            var current = _ipmiStore.Load();
            _ipmiStore.Save(new IpmiOptions(
                Tool: string.IsNullOrWhiteSpace(IpmiToolBox.Text) ? null : IpmiToolBox.Text.Trim(),
                User: current.User,
                Pass: null,
                Port: (int)IpmiPortBox.Value,
                Enabled: EnableIpmiCheck.IsChecked == true,
                Preferred: PreferredIpmiCheck.IsChecked == true));
        }
        catch { /* 持久化失败不阻断 UI */ }
    }

    // ---------------- 运行态：启动 / 停止 / 日志 / 进度 ----------------

    /// <summary>启动子进程任务：锁输入、日志 + cmdlog 落盘（均打码）、进度计时、退出回调。
    /// 批次号取 outDir 的目录名（out\&lt;batch&gt;）。onCompleted 在退出回调末尾（UI 线程）执行。</summary>
    private void RunTask(string scriptPath, string args, string outDir, Action<string> onCompleted,
        (string Label, int StageIdx)[] milestones)
    {
        if (_proc != null) { Growl.Warning("已有任务运行中，请先等待结束或停止。"); return; }
        if (!File.Exists(scriptPath)) { Growl.Error($"未找到脚本 {scriptPath}（部署时与 exe 旁挂）。"); return; }

        AppendLog(Environment.NewLine + "> " + scriptPath + " " + args);
        WriteCmdLog(scriptPath + " " + args);
        SetRunning(true);
        StageText.Text = "运行中";

        try
        {
            _proc = ProcessRunner.StartPs1(scriptPath, args,
                onOutput: AppendLog,
                onExit: code =>
                {
                    // 用户直关登录页时应用会退出、Dispatcher 可能已关闭：忽略回调而不是在后台线程抛异常
                    // 与主窗口一致：Exited 线程不得同步等 UI
                    try
                    {
                        _ = Dispatcher.BeginInvoke(new Action(() =>
                        {
                            AppendLog($"退出码 {code}（0=正常走完 ≠ 全部通过，结论以结果文件为准）");
                            SetRunning(false);
                            StageText.Text = "完成";
                            ProgressBar.Value = 1;
                            onCompleted(outDir);
                        }));
                    }
                    catch (InvalidOperationException) { /* 窗口/Dispatcher 已关闭 */ }
                    catch (System.Threading.Tasks.TaskCanceledException) { /* Dispatcher 正在关闭 */ }
                });
        }
        catch (Exception ex)
        {
            // 起进程失败必须立刻解锁，否则 SetRunning(true) 已锁住的面板/按钮会永久卡死
            SetRunning(false);
            StageText.Text = "失败";
            ProgressBar.Value = 0;
            SetStatus("启动任务失败：" + ex.Message, error: true);
            Growl.Error("启动任务失败：" + ex.Message);
            return;
        }
        // 放在 try 外：即使计时器启动异常也不会走到上面的 catch 把 _proc 置 null 而留下孤儿进程
        StartProgressTimer(outDir, milestones);
    }

    private void Stop_Click(object sender, RoutedEventArgs e)
    {
        if (_proc == null) return;
        try { _proc.Kill(entireProcessTree: true); } catch { /* 已退出则忽略 */ }
    }

    /// <summary>登录页正在关闭（含应用退出）：仍有子进程在跑则立即杀掉，避免脚本被孤立继续操作设备。</summary>
    private void OnClosing(object? sender, System.ComponentModel.CancelEventArgs e)
    {
        if (_proc == null) return;
        try { _proc.Kill(entireProcessTree: true); } catch { /* 已退出则忽略 */ }
    }

    /// <summary>追加日志行：先经 LogRedactor 打码（命令预览 / 日志流统一，防密码泄漏），再调度上 UI 线程。</summary>
    private void AppendLog(string line)
    {
        var safe = LogRedactor.RedactLine(line);
        // 直关登录页杀进程时，被杀进程的最后输出可能在 Dispatcher 关闭中到达：直接丢弃
        if (Dispatcher.HasShutdownStarted) { return; }
        // 与主窗口一致：输出回调线程不得同步等 UI。登录页目前只 Kill 不 Dispose，
        // 但后续若补 Dispose，同步 Invoke 会立刻复现「Dispose 等输出收尾 / 输出回调等 UI」的同类死锁。
        try
        {
            _ = Dispatcher.BeginInvoke(new Action(() => _log.AppendLine(safe)));
        }
        catch (InvalidOperationException) { /* 窗口/Dispatcher 已关闭 */ }
        catch (System.Threading.Tasks.TaskCanceledException) { /* Dispatcher 正在关闭 */ }
        catch (OperationCanceledException) { /* 关窗竞态：静默丢弃该行日志 */ }
    }

    /// <summary>命令日志落盘（AppData\H3CFruGui\cmdlog.txt）：写前经 FruArgsBuilder.Redact 打码，绝不落明文密码。</summary>
    private void WriteCmdLog(string line)
    {
        try
        {
            Directory.CreateDirectory(ScriptPaths.AppDataDir);
            File.AppendAllText(ScriptPaths.CmdLogPath,
                $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss}] {FruArgsBuilder.Redact(line)}{Environment.NewLine}", Encoding.UTF8);
        }
        catch { /* cmdlog 写失败不影响任务执行 */ }
    }

    /// <summary>进度：ProgressScanner 驱动（milestones 决定显示段数；result.json 出现即 1.0）。</summary>
    private void StartProgressTimer(string outDir, (string Label, int StageIdx)[] milestones)
    {
        _progressTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(500) };
        _progressTimer.Tick += (_, _) =>
        {
            if (!Directory.Exists(outDir)) return;
            var v = ProgressScanner.Scan(outDir);
            ProgressBar.Value = v;
            // 里程碑 = 7 阶段表下标（connect=0 … done=6）；v*7 达到某下标即显示对应段
            var total = milestones.Length;
            var idx = 0;
            if (v >= 1.0) { idx = total - 1; }
            else
            {
                for (var i = 0; i < total; i++)
                {
                    if (v * 7.0 >= milestones[i].StageIdx) { idx = i; }
                }
            }
            StageText.Text = milestones[idx].Label;
        };
        _progressTimer.Start();
    }

    /// <summary>运行期锁全部输入（面板 + IPMI + 设备号），结束恢复。</summary>
    private void SetRunning(bool running)
    {
        Conn.SetBusy(running);
        // 运行中也允许查看日志（与主窗口一致）：SetBusy 会一并禁用，这里再单独放开
        Conn.SetLogEnabled(true);
        StopBtn.IsEnabled = running;
        DeviceIdBox.IsEnabled = !running;
        EnableIpmiCheck.IsEnabled = !running;
        PreferredIpmiCheck.IsEnabled = !running;
        IpmiToolBox.IsEnabled = !running;
        BrowseIpmiBtn.IsEnabled = !running;
        ClearIpmiBtn.IsEnabled = !running;
        IpmiPortBox.IsEnabled = !running;
        if (!running)
        {
            _progressTimer?.Stop();
            _progressTimer = null;
            _proc = null;
        }
    }

    /// <summary>状态文案：失败用 DangerBrush，其余次要文字色。</summary>
    private void SetStatus(string text, bool error)
    {
        _statusIsError = error;
        StatusText.Text = text;
        StatusText.Foreground = error
            ? (TryFindResource("DangerBrush") as Brush ?? Brushes.Red)
            : (TryFindResource("SecondaryTextBrush") as Brush ?? Brushes.Gray);
    }
}
