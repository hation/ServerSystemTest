using System.Diagnostics;
using System.Text;

namespace ServerTools.Gui.Core.Session;

/// <summary>
/// 用 <c>powershell.exe -File Session-Host.ps1 -SessionPipe &lt;裸名&gt;</c> 拉起常驻 worker。
/// <para>与 <see cref="ProcessRunner"/> 的差别：不需要 <c>-Command</c> 前缀包装（不注入输出编码，
/// 因为协议不走 stdout），但必须重定向 stdout/stderr 并持续排空——否则管道缓冲写满会把 worker 卡死。</para>
/// </summary>
public sealed class ProcessSessionHostLauncher : ISessionHostLauncher
{
    private readonly Process _process;
    private readonly Queue<string> _stderrTail = new();
    private readonly Action<string>? _onDiagnostic;
    private readonly string? _logPath;
    private readonly object _sync = new();

    /// <summary>worker 的 PID（登记表要用；进程句柄释放后 <see cref="Process.Id"/> 仍可读，但缓存一份更稳）。</summary>
    private readonly int _workerPid;

    private int _killed;
    private int _disposed;
    private int _processDisposed;
    private int _exitCodeCaptured;
    private int _cachedExitCode = -1;

    /// <summary>启动 worker。构造即启动；进程起不来时抛 <see cref="System.ComponentModel.Win32Exception"/>。</summary>
    /// <param name="options">会话参数（脚本目录、空闲超时等）。</param>
    /// <param name="pipeName">裸管道名；与 <paramref name="options"/> 的 <c>PipeName</c> 一致时直接传 <c>null</c>。</param>
    /// <param name="onDiagnostic">stdout/stderr 行回调（只用于日志面板，不参与协议）。</param>
    /// <param name="logPath">异常退出日志路径；<c>null</c> 用 <see cref="OrphanSessionLog.DefaultLogPath"/>。</param>
    public ProcessSessionHostLauncher(
        SessionHostOptions options,
        string? pipeName = null,
        Action<string>? onDiagnostic = null,
        string? logPath = null)
    {
        ArgumentNullException.ThrowIfNull(options);
        _onDiagnostic = onDiagnostic;
        _logPath = logPath;

        var startInfo = new ProcessStartInfo(options.PowerShellPath, options.BuildArguments(pipeName))
        {
            // 与 ProcessRunner 一致：工作目录固定为 exe 目录，脚本内的相对路径才解析得到
            WorkingDirectory = AppContext.BaseDirectory,
            UseShellExecute = false,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            CreateNoWindow = true,
            StandardOutputEncoding = Encoding.UTF8,
            StandardErrorEncoding = Encoding.UTF8,
        };

        _process = Process.Start(startInfo) ?? throw new InvalidOperationException("无法启动 powershell.exe");
        _workerPid = _process.Id;
        _process.OutputDataReceived += (_, e) => OnChildOutput("stdout", e.Data);
        _process.ErrorDataReceived += (_, e) => OnChildOutput("stderr", e.Data);
        _process.BeginOutputReadLine();
        _process.BeginErrorReadLine();

        // 进程起来之后立刻登记：GUI 若在下面任何一步崩溃，下次启动才能认出「这个 powershell 是我留下的孤儿」
        OrphanWorkerRegistry.Register(
            _workerPid,
            Environment.ProcessId,
            string.IsNullOrWhiteSpace(pipeName) ? options.PipeName : pipeName);
    }

    /// <inheritdoc />
    public bool HasExited
    {
        get
        {
            try
            {
                return _process.HasExited;
            }
            catch (Exception)
            {
                return true;
            }
        }
    }

    /// <inheritdoc />
    /// <remarks>已释放句柄时回缓存值：<see cref="Dispose"/> 之后仍要能读到退出码（孤儿日志要用它）。</remarks>
    public int ExitCode
    {
        get
        {
            if (Volatile.Read(ref _exitCodeCaptured) != 0)
            {
                return Volatile.Read(ref _cachedExitCode);
            }

            try
            {
                return _process.HasExited ? _process.ExitCode : -1;
            }
            catch (Exception)
            {
                return -1;
            }
        }
    }

    /// <inheritdoc />
    public string StandardErrorTail
    {
        get
        {
            lock (_sync)
            {
                return string.Join("\n", _stderrTail);
            }
        }
    }

    /// <inheritdoc />
    /// <remarks>Kill 之后顺手释放进程句柄（先缓存退出码）：句柄靠终结器回收会一直占着内核对象，
    /// 而重启重放的场景下会话层会反复创建/丢弃 launcher。</remarks>
    public void Kill()
    {
        if (Interlocked.Exchange(ref _killed, 1) == 1 && HasExited)
        {
            DisposeProcess();
            return;
        }

        try
        {
            if (!_process.HasExited)
            {
                _process.Kill(entireProcessTree: true);
                _process.WaitForExit(SessionProtocol.CloseWaitMs);
            }
        }
        catch (Exception)
        {
            // 进程可能刚好自己退出；Kill 的目标是「确保不残留」，抛异常没有额外价值
        }

        DisposeProcess();
    }

    /// <inheritdoc />
    public bool WaitForExit(int milliseconds)
    {
        try
        {
            return _process.WaitForExit(milliseconds > 0 ? milliseconds : 0);
        }
        catch (Exception)
        {
            return true;
        }
    }

    /// <summary>
    /// 收尾：还活着就强杀；自己退出的且退出码非 0 → 记一条异常退出日志（退出码 + 最后 N 行 stderr）。
    /// 幂等。
    /// </summary>
    public void Dispose()
    {
        if (Interlocked.Exchange(ref _disposed, 1) != 0)
        {
            return;
        }

        // 收尾顺序：先 Kill（还活着的话），再擦登记——保证「kill 一定先于擦登记」，不会先失去登记再杀进程。
        // 但别指望它兜住 Kill 失败：Kill() 内部吞异常，下面的 finally 又无条件 Unregister，
        // 所以权限不足/kill 时进程已退出这类失败仍会把这个 worker 的登记擦掉，此后它就不再被追踪，
        // 只能靠 deploy.ps1 的命令行扫描（命令行含 Session-Host.ps1 的 powershell.exe）兜底清理。
        var wasRunning = !HasExited;
        if (wasRunning)
        {
            try
            {
                Kill(); // 内含「缓存退出码 + 释放进程句柄」
            }
            finally
            {
                OrphanWorkerRegistry.Unregister(_workerPid);
            }

            return; // 主动关闭不算异常退出，不写孤儿日志
        }

        // 进程已自己退出：没有可杀的东西，登记先擦掉再判退出码
        OrphanWorkerRegistry.Unregister(_workerPid);

        var exitCode = ExitCode;
        if (exitCode != 0)
        {
            var tail = StandardErrorTail;
            var lines = string.IsNullOrEmpty(tail) ? Array.Empty<string>() : tail.Split('\n');
            OrphanSessionLog.Append(_logPath, exitCode, lines, "worker 自行退出（非 0 退出码）");
        }

        DisposeProcess();
    }

    /// <summary>
    /// 释放进程句柄（幂等）。释放前先把退出码缓存下来：句柄一释放，
    /// <see cref="Process.ExitCode"/> 就再也读不到了，而 <see cref="ExitCode"/> 在 Dispose 之后仍可能被读（孤儿日志）。
    /// </summary>
    private void DisposeProcess()
    {
        if (Interlocked.Exchange(ref _processDisposed, 1) != 0)
        {
            return;
        }

        if (Volatile.Read(ref _exitCodeCaptured) == 0)
        {
            var code = -1;
            try
            {
                code = _process.HasExited ? _process.ExitCode : -1;
            }
            catch (Exception)
            {
                code = -1;
            }

            Volatile.Write(ref _cachedExitCode, code);
            Volatile.Write(ref _exitCodeCaptured, 1);
        }

        try
        {
            _process.Dispose();
        }
        catch
        {
            // 已释放
        }
    }

    /// <summary>子进程输出只进诊断回调与 stderr 环形缓冲；任何异常都不影响主流程。</summary>
    private void OnChildOutput(string stream, string? line)
    {
        if (line is null)
        {
            return;
        }

        if (stream == "stderr")
        {
            lock (_sync)
            {
                _stderrTail.Enqueue(line);
                while (_stderrTail.Count > OrphanSessionLog.StderrTailLines)
                {
                    _stderrTail.Dequeue();
                }
            }
        }

        try
        {
            _onDiagnostic?.Invoke($"[{stream}] {line}");
        }
        catch
        {
            // 诊断回调来自 UI，异常不能波及进程管理
        }
    }
}
