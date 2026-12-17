using ServerTools.Gui.Core.Session;

namespace ServerTools.Gui.Core.Ps;

/// <summary>
/// 执行器工厂：<b>三个 GUI 的唯一入口</b>。Step 3 接线时只换这一个构造点
/// （把各窗口里直接 <c>ProcessRunner.StartPs1</c> 的地方改成 <c>_executor.Start(...)</c>），
/// 开关 <c>H3C_PS_SESSION=off</c> 就能整体退回一次性进程路径。
/// <para>环境变量<b>只读一次</b>并缓存进返回的 executor：动作运行期间改环境变量不会半路切换路径
/// （半路切换会让同一次任务一半走会话、一半走进程，排障时无法复现）。</para>
/// </summary>
public static class PsExecutorFactory
{
    /// <summary>
    /// 按 <c>H3C_PS_SESSION</c> 决定返回哪种执行器：
    /// <c>off</c>/<c>0</c>/<c>false</c> → <see cref="ProcessPsExecutor"/>；
    /// 未设置或其它值 → <see cref="SessionPsExecutor"/>（会话优先，冷启动失败自动降级为一次性进程）。
    /// </summary>
    /// <param name="options">会话参数；<c>null</c> 用默认 <see cref="SessionHostOptions"/>。</param>
    /// <param name="onDiagnostic">诊断回调（中文，可直接进日志面板）。</param>
    public static IPsExecutor Create(SessionHostOptions? options = null, Action<string>? onDiagnostic = null)
    {
        var effective = options ?? new SessionHostOptions();
        var raw = Environment.GetEnvironmentVariable(SessionHostOptions.SessionSwitchVariable);

        if (SessionHostOptions.IsSessionSwitchOff(raw))
        {
            ReportDiagnostic(
                onDiagnostic,
                $"[session] 环境变量 {SessionHostOptions.SessionSwitchVariable}={raw}，常驻会话已关闭：全部动作走一次性进程。");
            return new ProcessPsExecutor();
        }

        // 会话构造时不建进程（懒启动）：第一次真正用到动作才冷启动 worker
        var session = new PowerShellSession(effective, launcherFactory: null, onDiagnostic: onDiagnostic);
        var fallback = new ProcessPsExecutor();
        var executor = new SessionPsExecutor(session, fallback, onDiagnostic);

        // 所有权都在工厂：外面只拿到 IPsExecutor，Dispose 时必须把会话与 fallback 一起收掉，否则留下孤儿 worker
        return new FactoryOwnedExecutor(executor, session, fallback);
    }

    /// <summary>强制一次性进程路径（测试用，也是 <c>H3C_PS_SESSION=off</c> 的显式等价物）。</summary>
    /// <param name="onDiagnostic">诊断回调（进程模式基本不用，保留签名一致）。</param>
    public static IPsExecutor CreateProcessOnly(Action<string>? onDiagnostic = null)
    {
        ReportDiagnostic(onDiagnostic, "[session] 已显式指定一次性进程路径。");
        return new ProcessPsExecutor();
    }

    private static void ReportDiagnostic(Action<string>? onDiagnostic, string message)
    {
        try
        {
            onDiagnostic?.Invoke(message);
        }
        catch
        {
            // 诊断回调异常忽略
        }
    }

    /// <summary>把「执行器 + 会话 + fallback」捆成一个可释放对象：内部执行器不释放会话，由这里统一收口。</summary>
    private sealed class FactoryOwnedExecutor : IPsExecutor
    {
        private readonly IPsExecutor _inner;
        private readonly PowerShellSession _session;
        private readonly IPsExecutor _fallback;
        private int _disposed;

        internal FactoryOwnedExecutor(IPsExecutor inner, PowerShellSession session, IPsExecutor fallback)
        {
            _inner = inner;
            _session = session;
            _fallback = fallback;
        }

        public PsExecutionKind Kind => _inner.Kind;

        public IPsExecution Start(
            PsActionRequest request,
            Action<string>? onLine,
            Action<SessionProgressEvent>? onProgress)
            => _inner.Start(request, onLine, onProgress);

        public void Dispose()
        {
            if (Interlocked.Exchange(ref _disposed, 1) != 0)
            {
                return;
            }

            _inner.Dispose();
            _fallback.Dispose();
            _session.Dispose();
        }
    }
}
