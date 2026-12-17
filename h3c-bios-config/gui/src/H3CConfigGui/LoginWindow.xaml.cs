using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Media;
using H3CConfigGui.Core;
using ServerTools.Gui.Core;
using ServerTools.Gui.Core.Ps;
using ServerTools.Gui.Core.Session;
using ServerTools.Gui.Wpf;

namespace H3CConfigGui;

/// <summary>
/// 登录页：主机记忆（<see cref="HostsStore"/>）+ 扫描 BMC（<see cref="ScanRangeDialog"/>）+
/// 用户名/密码 + 记住密码 + 清除登录状态 + 连接。
/// 连接 = <c>H3C-Config.ps1 -Action Preview</c> 只读校验，成功后打开 <see cref="ConfigWindow"/>。
/// </summary>
public partial class LoginWindow : HandyControl.Controls.Window
{
    private readonly HostsStore _hostsStore = new(Path.Combine(ScriptPaths.AppDataDir, "hosts.json"));
    private readonly ConfigStateStore _stateStore = new(Path.Combine(ScriptPaths.AppDataDir, "config-state.json"));
    // 密码记忆：勾选「记住密码」才把口令 DPAPI 加密写入 login-secret.json；勾选状态存 login.json（只含界面记忆）
    private readonly ICredentialStore _credentials = new FileCredentialStore(Path.Combine(ScriptPaths.AppDataDir, "login-secret.json"));
    private readonly LoginPreferencesStore _loginPrefs = new(Path.Combine(ScriptPaths.AppDataDir, "login.json"));

    private bool _busy;
    private IReadOnlyList<string> _scanRanges = Array.Empty<string>();

    // ---- DHCP 发现：提权脚本服务（实现置于 Config Core，不引用 WPF）----
    private readonly IDhcpDiscoverService _dhcpService =
        new ConfigDhcpDiscoverService(Path.GetDirectoryName(ScriptPaths.ConfigScript)!);

    private readonly StringBuilder _sessionLog = new();
    // 「记住密码」同步重入守卫：ClearSavedCredential 会程序化设置勾选状态并再次触发该事件
    private bool _suppressRememberSync;

    public LoginWindow()
    {
        InitializeComponent();
        // 会话层诊断（冷启动失败 / 降级 / 重启重放）落到本页日志；登录页激活即接管，配置页打开后会再抢回去。
        // 必须挂 Dispatcher 版（AppendLogFromWorker）：诊断可能来自 launcher stderr 泵等后台线程，
        // 直接 AppendLog 会与 UI 线程的 Clear/ToString 争用同一个 StringBuilder
        Activated += (_, _) => PsExecutorHost.DiagnosticSink = AppendLogFromWorker;

        // 共享面板只做 UI：脚本执行、存储、日志、错误语义全部留在本页（业务与原 handler 一致）。
        Conn.ConnectRequested += Connect;
        Conn.ScanRequested += ScanBmc;
        Conn.DhcpDiscoverRequested += (_, _) => DhcpDiscover();
        Conn.LocalIpRequested += LocalIp;
        Conn.ClearSessionRequested += ClearSession;
        Conn.LogRequested += ShowLog;
        Conn.HostCommitted += (_, host) => RememberHost(host);
        // 「记住密码」勾选变化：取消勾选立即删除已存密文（不必等连接成功/清除登录状态）
        Conn.RememberPasswordChanged += (_, _) => OnRememberPasswordChanged();
        // HostSelectionChanged：Config 原「地址下拉选中」无动作，故不订阅，避免覆盖用户正在输入的内容。
    }

    private void OnLoaded(object sender, RoutedEventArgs e)
    {
        var state = _stateStore.Load();
        _scanRanges = state.LastScanRanges;

        // 主机下拉：HostsStore 与配置状态里的主机合并（去重保序），统一去 http(s):// 前缀后展示
        var hosts = _hostsStore.Load().ToList();
        foreach (var h in state.Hosts)
        {
            if (!hosts.Any(x => string.Equals(x, h, StringComparison.OrdinalIgnoreCase))) { hosts.Add(h); }
        }
        Conn.Hosts = HostNormalizer.NormalizeAll(hosts);
        Conn.HostText = HostNormalizer.Normalize(state.LastHost);
        Conn.UserName = state.LastUser;
        // 「记住密码」勾选状态跟随上次选择（login.json）；勾选时用 DPAPI 解密已存口令回填，未勾选/无密文则保持空
        // 程序化设置勾选会触发 RememberPasswordChanged，而那里会「读 login.json → 回写」：
        // 一旦读取失败（文件损坏/无权限）就会以默认值覆盖 lastHost/lastUser，故回填期间关闭该同步
        _suppressRememberSync = true;
        try
        {
            Conn.RememberPassword = _loginPrefs.Load().RememberPassword;
            if (Conn.RememberPassword)
            {
                // Conn.HostText 是归一化后的上次主机（与落盘凭据的 target 一致），避免历史数据带 scheme 时读不到
                var cred = _credentials.Read(Conn.HostText);
                if (cred != null && !string.IsNullOrEmpty(cred.Pass)) { Conn.Password = cred.Pass; }
            }
        }
        finally
        {
            _suppressRememberSync = false;
        }
        Conn.FocusHost();
    }

    // ---------------- 主机记忆 ----------------

    private void RememberHost(string host)
    {
        host = HostNormalizer.Normalize(host);
        if (string.IsNullOrEmpty(host)) { return; }
        Conn.Hosts = _hostsStore.Add(host);
        Conn.HostText = host;   // 重绑下拉后重写显示值，防被清空
        SetStatus($"已加入地址记忆：{host}", false);
    }

    // ---------------- 扫描 BMC ----------------

    private void ScanBmc(object? sender, EventArgs e)
    {
        if (_busy) { return; }

        // 记住用户字面输入（如 10.0.0），不保存补全后的 CIDR；地址框可扫时优先带入
        IReadOnlyList<string> initialRanges = _scanRanges;
        var hostText = Conn.HostText.Trim();
        if (ScanRangeParser.LooksLikeRange(hostText))
        {
            initialRanges = ScanRangeParser.SplitRaw(hostText);
        }

        var dlg = ScanRangeDialog.Show(this, new ScanRangeDialogOptions
        {
            User = Conn.UserName.Trim(),
            Password = null,                 // Config 不弹口令框：口令交由脚本侧会话缓存复用
            Ranges = initialRanges,
            ShowPasswordBox = false,
            ShowTimeoutBox = false,
            AllowCancelRunning = false,
            ShowLoginButtonColumn = true,
            Service = new ConfigDiscoverScanService(),
        });

        // 无论是否选中候选/是否发现，都按用户原始输入记住扫描网段
        _scanRanges = ScanRangeParser.SplitRaw(dlg.RawRangesText);
        var state = _stateStore.Load();
        state.LastScanRanges = _scanRanges.ToList();
        _stateStore.Save(state);

        // discovery 的 base 带 scheme（https://<ip>），地址栏/参数只放裸地址 host[:port]
        var baseUrl = HostNormalizer.Normalize(dlg.SelectedBase);
        if (string.IsNullOrEmpty(baseUrl))
        {
            SetStatus("扫描完成；请在结果列表中点「登录」选择要连接的 BMC。", false);
            return;
        }

        // 通过行尾「登录」或「选中该主机」选定：填入地址框，登录成功后才加入下拉
        Conn.HostText = baseUrl;
        SetStatus($"已选择 BMC：{baseUrl}（登录成功后才会加入地址下拉）", false);
    }

    // ---------------- DHCP 发现 ----------------

    /// <summary>「DHCP 发现」：弹共享弹窗（本机临时充当 DHCP 服务器为 BMC 管理口分配地址）。
    /// 选中主机回填地址；临时网络未还原时红字提示到弹窗「清理残留」。口令只随请求内存传递、绝不落盘。</summary>
    private void DhcpDiscover()
    {
        if (_busy) { return; }
        var resPath = DhcpReservationStore.DefaultPath();
        var options = new DhcpDiscoverDialogOptions
        {
            Service = _dhcpService,
            User = Conn.UserName.Trim(),
            Password = null,                 // Config 走脚本侧会话缓存；与 ScanBmc 一致，不传口令
            ShowPasswordBox = false,
            Reservations = DhcpReservationStore.Load(resPath),
            ReservationsPath = resPath,
            EnableBatchButtons = true,
            EnableAddToHostsCsv = false,
        };
        var dlg = DhcpDiscoverDialog.Show(this, options);
        if (!string.IsNullOrWhiteSpace(dlg.SelectedHost)) { Conn.HostText = dlg.SelectedHost!; }
        if (dlg.NetworkNotRestored) { SetStatus("临时网络配置未完全还原，请在弹窗点「清理残留」。", true); }
    }

    // ---------------- 设置本机IP ----------------

    /// <summary>打开「设置本机IP」弹窗（仅有线以太网卡）；带入当前 HDM 地址用于默认网卡选择；成功应用后回填新 IP。</summary>
    private void LocalIp(object? sender, EventArgs e)
    {
        var result = LocalIpDialog.Show(this, Conn.HostText.Trim(), ScriptPaths.AppDataDir, ethernetOnly: true);
        if (result.Applied && !string.IsNullOrWhiteSpace(result.Ipv4)) { Conn.HostText = result.Ipv4; }
    }

    // ---------------- 连接（Preview 校验） ----------------

    private async void Connect(object? sender, EventArgs e)
    {
        if (_busy) { return; }
        // 归一化并写回地址栏：用户粘贴 https://<ip> 时，脚本参数与记忆地址只拿裸地址
        var host = HostNormalizer.Normalize(Conn.HostText);
        Conn.HostText = host;
        var user = Conn.UserName.Trim();
        var pass = Conn.Password;

        if (string.IsNullOrEmpty(host)) { SetStatus("请输入 HDM 地址。", true); return; }
        if (string.IsNullOrEmpty(user)) { SetStatus("请输入用户名。", true); return; }
        // H3C-Config.ps1 在 -Json 模式缺 -Pass 时直接报错（早于会话缓存复用），故必须要求密码
        if (string.IsNullOrEmpty(pass)) { SetStatus("请输入密码。", true); return; }
        if (!File.Exists(ScriptPaths.ConfigScript))
        {
            SetStatus($"未找到脚本 {ScriptPaths.ConfigScript}（部署时与 exe 旁挂）。", true);
            return;
        }

        var outDir = NewTempDir("preview");
        var psArgs = ConfigArgsBuilder.Preview(host, user, pass, configPath: null, outDir);
        WriteCmdLog(ScriptPaths.ConfigScript, psArgs.ToCommandLine());

        SetBusy(true);
        SetStatus("正在连接并预演当前配置…", false);
        _sessionLog.Clear();
        try
        {
            // 连接校验即 BIOS 预览（只读）：timeoutMs=0 交给执行器默认超时（120s），冷启动失败自动降级
            await RunScriptAsync(PsActionRequest.ForSession(PsVerbs.BiosPreview, psArgs.ToJsonArgs(), timeoutMs: 0)
                .WithProcessTarget(ScriptPaths.ConfigScript, psArgs));
            var result = ConfigResultParser.Parse(Path.Combine(outDir, "result.json"));
            if (!result.Success)
            {
                var err = string.IsNullOrEmpty(result.Error) ? "连接失败，请检查地址/用户名/密码或登录状态" : result.Error;
                SetStatus($"连接失败：{LogRedactor.RedactLine(err)}", true);
                return;
            }

            // 成功：记忆主机 + 上次主机/用户名/「记住密码」选择与（可选）加密口令；打开配置页并隐藏登录页
            Conn.Hosts = _hostsStore.Add(host);
            Conn.HostText = host;
            SaveLoginState(host, user, pass);
            SetStatus($"连接成功：{result.Server.Model} / SN {result.Server.SerialNumber} / BIOS {result.Server.BiosVersion}", false);
            OpenConfigWindow(new ConnectionContext
            {
                BaseUrl = host,
                User = user,
                Pass = pass,
                Preview = result,
            });
        }
        catch (Exception ex)
        {
            SetStatus($"连接失败：{LogRedactor.RedactLine(ex.Message)}", true);
        }
        finally
        {
            SetBusy(false);
        }
    }

    /// <summary>打开配置页并隐藏登录页；配置页关闭后关闭登录页（OnLastWindowClose 触发退出）。</summary>
    private void OpenConfigWindow(ConnectionContext context)
    {
        var window = new ConfigWindow(context);
        window.Closed += (_, _) => Close();
        Application.Current.MainWindow = window;
        window.Show();
        Hide();
    }

    // ---------------- 清除登录状态（会话缓存 + 已存口令） ----------------

    private async void ClearSession(object? sender, EventArgs e)
    {
        if (_busy) { return; }
        var confirm = MessageBox.Show(this,
            "将删除本机保存的 HDM 登录状态（会话缓存）与已记住的密码。是否继续？",
            "确认清除", MessageBoxButton.YesNo, MessageBoxImage.Warning);
        if (confirm != MessageBoxResult.Yes) { return; }
        if (!File.Exists(ScriptPaths.SessionCacheScript))
        {
            SetStatus($"未找到脚本 {ScriptPaths.SessionCacheScript}（部署时与 exe 旁挂）。", true);
            return;
        }

        var outDir = NewTempDir("sessionclear");
        var args = ConfigArgsBuilder.SessionCacheClear(outDir).ToCommandLine();
        WriteCmdLog(ScriptPaths.SessionCacheScript, args);

        SetBusy(true);
        SetStatus("正在清除登录状态…", false);
        _sessionLog.Clear();
        try
        {
            // H3C-SessionCache.ps1 不在 PsVerbs 白名单（常驻会话没有对应动词），只能每次起一个 powershell.exe
            await RunScriptAsync(ScriptPaths.SessionCacheScript, args);
            var result = ConfigResultParser.Parse(Path.Combine(outDir, "result.json"));
            if (result.Success)
            {
                Conn.Password = "";
                ClearSavedCredential();
                SetStatus("已清除本机保存的 HDM 登录状态。", false);
            }
            else
            {
                var err = string.IsNullOrEmpty(result.Error) ? "请查看运行日志" : result.Error;
                SetStatus($"清除登录状态失败：{LogRedactor.RedactLine(err)}", true);
            }
        }
        catch (Exception ex)
        {
            SetStatus($"清除登录状态失败：{LogRedactor.RedactLine(ex.Message)}", true);
        }
        finally
        {
            SetBusy(false);
        }
    }

    // ---------------- 状态 / 运行 ----------------

    /// <summary>
    /// 记忆上次主机/用户名与「记住密码」选择。
    /// 用户名恒存（不受勾选框影响）；密码仅在勾选「记住密码」时经 DPAPI 加密写入
    /// <c>login-secret.json</c>，取消勾选即删除该主机的已存密文。
    /// 记住密码相关落盘失败只记日志，不阻断已成功的登录。
    /// </summary>
    private void SaveLoginState(string host, string user, string pass)
    {
        var rememberPassword = Conn.RememberPassword;
        var state = _stateStore.Load();
        state.LastHost = host;
        state.LastUser = user;
        state.LastScanRanges = _scanRanges.ToList();
        state.Hosts = _hostsStore.Load().ToList();
        _stateStore.Save(state);

        try
        {
            // 勾选 → 覆盖写本机密文；取消勾选 → 删除该主机的已存密文（不留旧口令）
            if (rememberPassword) { _credentials.Write(host, user, pass); }
            else { _credentials.Delete(host); }
            _loginPrefs.Save(new LoginPreferences
            {
                LastHost = host,
                LastUser = user,
                RememberPassword = rememberPassword,
            });
        }
        catch (Exception ex)
        {
            AppendLog($"登录记忆保存失败：{ex.Message}"); /* 凭据/prefs 写失败不影响本次登录 */
        }
    }

    /// <summary>清除本机已存的登录记忆：删除该主机密文 + 取消「记住密码」勾选；失败只记日志。</summary>
    private void ClearSavedCredential()
    {
        Conn.RememberPassword = false;
        try
        {
            var prefs = _loginPrefs.Load();
            DeleteStoredCredentials(Conn.HostText, prefs);
            prefs.RememberPassword = false;
            _loginPrefs.Save(prefs);
        }
        catch (Exception ex)
        {
            AppendLog($"清除已存口令失败：{ex.Message}"); /* 删密文失败不影响会话缓存清空结果 */
        }
    }

    /// <summary>
    /// 删除「当前地址」与「上次成功连接的地址」两个 target 的本机密文：
    /// 用户可能在取消勾选前改过 / 清空地址栏，只删当前地址会漏删上次连接的密文（旧口令既用不上也删不掉）。
    /// 归一化后为空的 target 跳过；两者相同则只删一次。
    /// </summary>
    private void DeleteStoredCredentials(string host, LoginPreferences prefs)
    {
        var normalized = HostNormalizer.Normalize(host);
        var last = HostNormalizer.Normalize(prefs.LastHost);
        if (!string.IsNullOrEmpty(normalized)) { _credentials.Delete(normalized); }
        if (!string.IsNullOrEmpty(last) && !string.Equals(last, normalized, StringComparison.OrdinalIgnoreCase))
        {
            _credentials.Delete(last);
        }
    }

    /// <summary>
    /// 「记住密码」勾选变化（用户点击或 <see cref="ConnectionPanel.RememberPassword"/> 程序化设置都会触发，故必须幂等）：
    /// 取消勾选 → 立即删除当前主机与上次连接主机的已存密文并落盘 <c>rememberPassword=false</c>
    /// （用户直接关窗或连接失败也不会残留旧口令）；勾选 → 只落盘 <c>true</c>，
    /// 口令要等连接成功后由 <see cref="SaveLoginState"/> 写入，避免未验证的口令落盘。
    /// 失败只记日志，绝不把异常抛回 UI 事件。
    /// </summary>
    private void OnRememberPasswordChanged()
    {
        // 重入守卫：本方法执行期间若再次触发（如内部程序化设置勾选状态），直接跳过，避免多层嵌套。
        // 注：ClearSavedCredential 设 RememberPassword=false 时守卫为 false，本方法会正常执行一次，
        // 随后 ClearSavedCredential 自己再执行一遍；「删密文 + 落盘 false」重复执行是幂等的。
        if (_suppressRememberSync) { return; }
        _suppressRememberSync = true;
        try
        {
            var remember = Conn.RememberPassword;
            var prefs = _loginPrefs.Load();
            // 取消勾选：地址栏可能已被改过/清空，故连同「上次成功连接的地址」的密文一并删除
            if (!remember) { DeleteStoredCredentials(Conn.HostText, prefs); }
            // 只改勾选状态，LastHost/LastUser 沿用已读到的值；重复写同一状态是幂等的
            prefs.RememberPassword = remember;
            _loginPrefs.Save(prefs);
        }
        catch (Exception ex)
        {
            AppendLog($"「记住密码」状态保存失败：{ex.Message}"); /* 落盘失败不影响用户继续操作 */
        }
        finally
        {
            _suppressRememberSync = false;
        }
    }

    private void SetBusy(bool busy)
    {
        _busy = busy;
        Conn.SetBusy(busy);
        // 连接进行中日志按钮仍可打开（SetBusy 会一并禁用，这里再单独放开）
        Conn.SetLogEnabled(true);
    }

    private void SetStatus(string text, bool error)
    {
        StatusText.Text = text;
        StatusText.Foreground = error
            ? (TryFindResource("DangerBrush") as Brush ?? Brushes.Red)
            : (TryFindResource("SecondaryTextBrush") as Brush ?? Brushes.Gray);
    }

    private void AppendLog(string line)
    {
        _sessionLog.AppendLine(LogRedactor.RedactLine(line));
    }

    /// <summary>打开运行日志查看器（实时展示当前会话日志，路径为 cmdlog.txt）。</summary>
    private void ShowLog(object? sender, EventArgs e)
    {
        LogViewerDialog.Show(this, () => _sessionLog.ToString(), ScriptPaths.CmdLogPath);
    }

    /// <summary>启动 ps1 并等待结束（走 App 级共享执行器：常驻会话优先，冷启动失败自动降级为一次性进程）。
    /// <paramref name="request"/> 必须带进程目标（<see cref="PsActionRequest.WithProcessTarget"/>），否则无法降级。
    /// 返回的 <see cref="PsActionOutcome"/> 只说明「动作怎么跑的」，<b>业务成败仍由调用方读 result.json 判定</b>。</summary>
    private async Task<PsActionOutcome> RunScriptAsync(PsActionRequest request)
    {
        AppendLog(Environment.NewLine + "> " + request.ScriptPath + " " + request.CommandLine);
        var execution = PsExecutorHost.Current.Start(request, AppendLogFromWorker, AppendProgressFromWorker);
        try
        {
            var outcome = await execution.Completion.ConfigureAwait(false);
            // 诊断必须在 UI 线程补进日志（会话回调线程直接碰 StringBuilder 会与页面读写竞争）
            try { await RunOnUiAsync(() => AppendExecutionDiagnostics(outcome, request)).ConfigureAwait(false); }
            catch (OperationCanceledException) { /* 关窗竞态：诊断行丢弃 */ }
            return outcome;
        }
        finally
        {
            // 结果文件在 Completion 完成时已落盘，这里先释放句柄，异常路径也不留半开连接
            try { execution.Dispose(); } catch { /* 已释放 */ }
        }
    }

    /// <summary>执行器诊断补进日志（窗口线程内执行）：只解释「动作怎么跑的」，业务结论仍看 result.json。</summary>
    private void AppendExecutionDiagnostics(PsActionOutcome outcome, PsActionRequest request)
    {
        if (outcome.FellBackToProcess)
        {
            AppendLog("[session] 常驻会话冷启动失败，本次已降级为一次性进程。");
        }
        if (outcome.AutoRestarted)
        {
            AppendLog("[session] 会话已重启并重放只读动作。");
        }
        if (!outcome.Ok)
        {
            AppendLog($"[错误] {outcome.Code} {outcome.Error}");
        }
        if (outcome.TimedOut)
        {
            // 会话超时是硬上限（最长 30 分钟）：到点只中止 GUI 侧等待，硬件侧可能仍在写
            var seconds = (request.TimeoutMs > 0 ? request.TimeoutMs : SessionProtocol.DefaultTimeoutMs) / 1000;
            AppendLog($"[超时] 动作已到 {seconds} 秒超时上限，硬件侧可能仍在执行，请勿立即重复提交写动作；结论以结果文件为准。");
        }
        if (outcome.Canceled)
        {
            AppendLog("动作已被停止，结论以结果文件为准。");
        }
    }

    /// <summary>执行器回调（后台线程）→ 日志：Dispatcher 调度后写入，避免与页面线程争用 <see cref="StringBuilder"/>。</summary>
    private void AppendLogFromWorker(string line) => _ = RunOnUiAsync(() => AppendLog(line));

    /// <summary>会话进度事件 → 日志：本页没有进度条/阶段控件，故只追加 <c>[进度] 阶段 数据</c> 文本。</summary>
    private void AppendProgressFromWorker(SessionProgressEvent progress)
        => _ = RunOnUiAsync(() => AppendLog($"[进度] {progress.Stage} {progress.Data?.ToString() ?? ""}".TrimEnd()));

    /// <summary>把回调挪到 UI 线程执行；窗口/Dispatcher 已关闭时静默丢弃（返回已完成的 Task）。
    /// 等待方可见 <see cref="TaskCanceledException"/>（Dispatcher 关闭竞态），由调用方吞掉。</summary>
    private Task RunOnUiAsync(Action action)
    {
        if (Dispatcher.HasShutdownStarted) { return Task.CompletedTask; }
        try { return Dispatcher.InvokeAsync(action).Task; }
        catch (InvalidOperationException) { return Task.CompletedTask; }
        catch (TaskCanceledException) { return Task.CompletedTask; }
    }

    /// <summary>启动一次性 ps1 并等待退出码（历史路径）：供 <c>H3C-SessionCache.ps1</c> 这类
    /// <b>不在</b> <see cref="PsVerbs"/> 白名单的脚本使用——常驻会话没有对应动词，只能每次起一个 powershell.exe。
    /// 输出逐行打码后回显到日志框（后台线程经 Dispatcher 调度）。不依赖退出码判定成功，结论以 result.json 为准。</summary>
    private Task<int> RunScriptAsync(string scriptPath, string args)
    {
        var tcs = new TaskCompletionSource<int>(TaskCreationOptions.RunContinuationsAsynchronously);
        try
        {
            ProcessRunner.StartPs1(scriptPath, args,
                onOutput: line => Dispatcher.BeginInvoke(new Action(() => AppendLog(line))),
                onExit: code => tcs.TrySetResult(code));
        }
        catch (Exception ex)
        {
            tcs.TrySetException(ex);
        }
        return tcs.Task;
    }

    /// <summary>命令日志落盘（打码后写 AppData\cmdlog.txt，绝不落明文密码）。</summary>
    private static void WriteCmdLog(string scriptPath, string args)
    {
        try
        {
            Directory.CreateDirectory(ScriptPaths.AppDataDir);
            var line = LogRedactor.RedactLine(scriptPath + " " + args);
            File.AppendAllText(ScriptPaths.CmdLogPath,
                $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss}] {line}{Environment.NewLine}", Encoding.UTF8);
        }
        catch { /* cmdlog 写失败不影响连接 */ }
    }

    private static string NewTempDir(string prefix)
    {
        var dir = Path.Combine(Path.GetTempPath(), "H3CConfigGui", prefix + DateTime.Now.ToString("yyyyMMdd_HHmmss_fff"));
        Directory.CreateDirectory(dir);
        return dir;
    }
}
