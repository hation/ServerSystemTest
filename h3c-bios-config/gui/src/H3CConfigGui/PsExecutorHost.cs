using System;
using System.IO;
using ServerTools.Gui.Core.Ps;
using ServerTools.Gui.Core.Session;

namespace H3CConfigGui;

/// <summary>
/// App 级共享 ps1 执行器持有者：全进程只建一个执行器（登录页 → 配置页 → 换连接都复用同一个 worker），
/// 避免每开一个窗口就多养一个常驻 <c>powershell.exe</c>。
/// <para>入口只能是共享层的 <see cref="PsExecutorFactory.Create"/>：它是 <c>H3C_PS_SESSION=off</c> 总开关的唯一落点，
/// 这里不得直接 new 具体执行器，否则该开关形同虚设。</para>
/// <para>诊断文本（会话冷启动失败、降级、重启重放等）经 <see cref="DiagnosticSink"/> 落到当前活跃窗口的日志面板；
/// 没有窗口接收时直接丢弃——诊断只用于排障，不能因为没人接就抛异常。</para>
/// </summary>
internal static class PsExecutorHost
{
    private static readonly object Sync = new();
    private static IPsExecutor? _executor;
    private static bool _disposed;   // 已随 App.OnExit 释放：之后一律拒绝重建（否则退出后又会新起 worker）
    private static int _startupCleanupDone; // 启动期残留清理只做一次

    /// <summary>诊断文本落点（由当前活跃窗口挂到日志面板；未挂时丢弃）。</summary>
    public static Action<string>? DiagnosticSink { get; set; }

    /// <summary>当前执行器（首次访问时按环境变量创建，此后全 App 复用）。
    /// 已释放后（应用正在退出）再访问直接抛 <see cref="ObjectDisposedException"/>，不再惰性重建；
    /// 调用方的「启动失败」兜底会据此解除 busy 状态。</summary>
    public static IPsExecutor Current
    {
        get
        {
            lock (Sync)
            {
                if (_disposed)
                {
                    throw new ObjectDisposedException(nameof(PsExecutorHost),
                        "应用正在退出，ps1 执行器已释放，不能再发起新的动作。");
                }

                EnsureStartupCleanup();
                return _executor ??= PsExecutorFactory.Create(
                    // 会话宿主脚本与各 ps1 同目录：取 Config 脚本所在目录，避免依赖默认 &lt;exe&gt;\scripts 的猜测
                    new SessionHostOptions { ScriptDirectory = Path.GetDirectoryName(ScriptPaths.ConfigScript)! },
                    onDiagnostic: Report);
            }
        }
    }

    /// <summary>
    /// 首次建执行器之前做一次残留清理（上次崩溃遗留的 worker / 同 PID 管道名）。
    /// <para>放在这里而不是 App 启动处：清理只与「会不会起 worker」有关，<c>H3C_PS_SESSION=off</c> 时也照做
    /// （残留与开关无关），但绝不因此启动进程——<see cref="OrphanSessionCleaner.Cleanup"/> 本身不起 worker。</para>
    /// <para>只做一次；Config 没有「切主机重建会话」路径，因此不存在第二次清理。</para>
    /// </summary>
    private static void EnsureStartupCleanup()
    {
        if (Interlocked.Exchange(ref _startupCleanupDone, 1) != 0)
        {
            return;
        }

        // Report 只是把文本转给 DiagnosticSink，窗口侧的 AppendLogFromWorker 自己会回 UI 线程
        OrphanSessionCleaner.Cleanup("首次创建执行器", Report);
    }

    /// <summary>把诊断文本转给当前窗口的日志面板；回调异常一律吞掉（不影响动作结果）。</summary>
    private static void Report(string line)
    {
        try { DiagnosticSink?.Invoke(line); } catch { /* 日志面板已关闭：丢弃该行 */ }
    }

    /// <summary>退出收口：工厂返回的执行器自己会按 executor→session 顺序释放，调用方只需一次 Dispose。
    /// 释放后置位 <see cref="_disposed"/>，后续 <see cref="Current"/> 不再重建执行器。</summary>
    public static void Dispose()
    {
        lock (Sync)
        {
            _disposed = true;
            _executor?.Dispose();
            _executor = null;
        }
    }
}
