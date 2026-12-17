using System.ComponentModel;
using System.Diagnostics;
using ServerTools.Gui.Core.Session;

namespace ServerTools.Gui.Core.Ps;

/// <summary>
/// 一次性进程执行器：每个动作起一个 <c>powershell.exe</c>（与历史 <c>ProcessRunner.StartPs1/StartAsync</c>
/// 行为一致：UTF-8 双侧、无窗口、stderr 前缀 <c>[ERR] </c>、结束补一行耗时）。
/// <para>启动参数<b>只</b>经由 <see cref="ProcessRunner.BuildStartInfo"/> 构造：默认写临时 run.ps1 走 <c>-File</c>，
/// 本类不得另拼参数，否则两处会漂移；临时目录由本类在进程释放后负责清理。</para>
/// </summary>
public sealed class ProcessPsExecutor : IPsExecutor
{
    private readonly IProcessLauncher _launcher;
    private readonly object _sync = new();
    private readonly List<ProcessExecution> _live = new();
    private int _disposed;

    /// <summary>生产用构造：真实启动 <c>powershell.exe</c>。</summary>
    public ProcessPsExecutor()
        : this(new SystemProcessLauncher())
    {
    }

    /// <summary>测试用构造：注入进程启动点（<b>不要</b>在 GUI 里用）。</summary>
    internal ProcessPsExecutor(IProcessLauncher launcher)
    {
        _launcher = launcher ?? throw new ArgumentNullException(nameof(launcher));
    }

    /// <inheritdoc />
    public PsExecutionKind Kind => PsExecutionKind.Process;

    internal IProcessLauncher Launcher => _launcher;

    /// <inheritdoc />
    /// <remarks>进程模式没有进度事件，<paramref name="onProgress"/> 会被忽略。</remarks>
    public IPsExecution Start(PsActionRequest request, Action<string>? onLine, Action<SessionProgressEvent>? onProgress)
    {
        ArgumentNullException.ThrowIfNull(request);
        ObjectDisposedException.ThrowIf(Volatile.Read(ref _disposed) != 0, this);
        if (!request.HasProcessTarget)
        {
            throw new ArgumentException("进程模式请求必须给出 ps1 脚本路径（ScriptPath）。", nameof(request));
        }

        var execution = new ProcessExecution(this, request, onLine);
        lock (_sync)
        {
            _live.Add(execution);
        }

        // 与 Dispose 赛跑时的兜底：Dispose 已经清过 _live，这里补一次中止，避免留下孤儿进程
        if (Volatile.Read(ref _disposed) != 0)
        {
            execution.Stop();
            execution.KillIfRunning();
        }

        return execution;
    }

    /// <summary>幂等。释放时把仍在飞的进程统统 Kill 掉，<b>不允许</b>留下孤儿 <c>powershell.exe</c>。</summary>
    public void Dispose()
    {
        if (Interlocked.Exchange(ref _disposed, 1) != 0)
        {
            return;
        }

        ProcessExecution[] live;
        lock (_sync)
        {
            live = _live.ToArray();
            _live.Clear();
        }

        foreach (var execution in live)
        {
            execution.Stop();
            execution.KillIfRunning();
        }
    }

    private void Unregister(ProcessExecution execution)
    {
        lock (_sync)
        {
            _live.Remove(execution);
        }
    }

    /// <summary>单次动作：起进程 → 转发输出 → 等退出/超时/中止 → 出结果。</summary>
    private sealed class ProcessExecution : IPsExecution
    {
        private readonly ProcessPsExecutor _owner;
        private readonly PsActionRequest _request;
        private readonly Action<string>? _onLine;
        private readonly TaskCompletionSource<PsActionOutcome> _completion =
            new(TaskCreationOptions.RunContinuationsAsynchronously);
        private readonly CancellationTokenSource _stopCts = new();

        private IHostedProcess? _process;
        private int _stopRequested;
        private int _completed;

        internal ProcessExecution(ProcessPsExecutor owner, PsActionRequest request, Action<string>? onLine)
        {
            _owner = owner;
            _request = request;
            _onLine = onLine;
            _ = Task.Run(RunAsync);
        }

        /// <inheritdoc />
        public Task<PsActionOutcome> Completion => _completion.Task;

        /// <inheritdoc />
        public bool Stop()
        {
            if (Volatile.Read(ref _completed) != 0)
            {
                return false;
            }

            if (Interlocked.Exchange(ref _stopRequested, 1) != 0)
            {
                return false;
            }

            try
            {
                _stopCts.Cancel();
            }
            catch (ObjectDisposedException)
            {
                return false;
            }

            return true;
        }

        /// <summary>杀掉在飞进程树（供 <see cref="ProcessPsExecutor.Dispose"/> 兜底用）。</summary>
        internal void KillIfRunning()
        {
            try
            {
                _process?.Kill();
            }
            catch
            {
                // 已经退出/已释放：无需处理
            }
        }

        public void Dispose()
        {
            Stop();
            KillIfRunning();
            if (_completion.Task.IsCompleted)
            {
                _stopCts.Dispose();
            }
        }

        private async Task RunAsync()
        {
            var stopwatch = Stopwatch.StartNew();
            var timedOut = false;
            var canceled = false;
            var exitCode = -1;
            string? error = null;
            string? tempDirectory = null;
            IHostedProcess? process = null;

            try
            {
                if (_stopCts.IsCancellationRequested)
                {
                    // 还没起进程就被中止：不必再拉起 powershell.exe
                    canceled = true;
                }
                else
                {
                    // 唯一的启动构造点：默认写临时 run.ps1 后走 -File（tempDirectory 非空，需在下面清理）
                    var psi = ProcessRunner.BuildStartInfo(_request.ScriptPath, _request.CommandLine, out tempDirectory);
                    if (!string.IsNullOrWhiteSpace(_request.WorkingDirectory))
                    {
                        psi.WorkingDirectory = _request.WorkingDirectory!;
                    }

                    process = _owner.Launcher.Start(psi, Emit, line => Emit("[ERR] " + line));
                    _process = process;

                    using var timeoutCts = new CancellationTokenSource();
                    if (_request.TimeoutMs > 0)
                    {
                        timeoutCts.CancelAfter(_request.TimeoutMs);
                    }

                    using var linked = CancellationTokenSource.CreateLinkedTokenSource(_stopCts.Token, timeoutCts.Token);
                    try
                    {
                        exitCode = await process.Completion.WaitAsync(linked.Token).ConfigureAwait(false);
                    }
                    catch (OperationCanceledException)
                    {
                        // 取消优先于超时：「用户点了取消」与「超时」同时到达时按取消归因
                        canceled = _stopCts.IsCancellationRequested;
                        timedOut = !canceled && timeoutCts.IsCancellationRequested;
                        process.Kill();
                        exitCode = await WaitExitAfterKillAsync(process).ConfigureAwait(false);
                    }
                }
            }
            catch (Exception ex)
            {
                error = $"启动或等待进程失败：{ex.Message}";
            }
            finally
            {
                // 走到 finally 说明本次执行已结束或已异常：若进程还活着（异常中断、未等到退出），
                // 必须先杀进程树再删目录——否则子进程仍持有 run.ps1，删目录要么失败要么把正在读的脚本抹掉。
                // Kill() 内部已判退出（已退出时返回 false），这里只吞掉异常，不能盖掉原有失败原因。
                if (process is not null)
                {
                    try
                    {
                        process.Kill();
                    }
                    catch (Exception ex)
                    {
                        // 已经退出/无权限：清理是 best-effort
                        System.Diagnostics.Debug.WriteLine($"ProcessPsExecutor 终止残留进程失败: {ex.Message}");
                    }
                }

                process?.Dispose();
                // 临时 run.ps1 与本次进程同生命周期：进程释放后再删（删除本身吞异常，失败不影响动作结果）
                ProcessRunner.TryDeleteTempDirectory(tempDirectory);
                _owner.Unregister(this);
            }

            if (canceled)
            {
                error = "已按请求中止（进程树已终止）。";
            }
            else if (timedOut)
            {
                error = $"动作超时（{_request.TimeoutMs}ms），已终止进程树。";
            }

            var duration = stopwatch.Elapsed;
            var ok = !timedOut && !canceled && error is null && exitCode == 0;
            var code = timedOut
                ? SessionErrorCodes.Timeout
                : canceled
                    ? SessionErrorCodes.Canceled
                    : error is not null
                        ? SessionErrorCodes.Internal
                        : ok
                            ? SessionErrorCodes.Ok
                            : ProcessErrorCodes.ExitNonZero;

            var outcome = new PsActionOutcome
            {
                Action = _request.Action,
                Kind = PsExecutionKind.Process,
                ExitCode = exitCode,
                Ok = ok,
                Code = code,
                ResultPath = null, // 进程模式的结果文件路径由调用方既有逻辑决定，这里不猜
                Error = error,
                TimedOut = timedOut,
                Canceled = canceled,
                AutoRestarted = false,
                FellBackToProcess = false,
                Duration = duration,
            };

            // 顺序要求：耗时行必须先投给日志面板，再完成 Completion（调用方在 await 之后立刻读日志也不会漏行）
            Emit(ProcessRunner.FormatDurationLine(duration, exitCode, timedOut, canceled));
            Volatile.Write(ref _completed, 1);
            _completion.TrySetResult(outcome);
        }

        /// <summary>Kill 之后等退出码（含输出流收尾）；拿不到就回 <c>-1</c>。</summary>
        private static async Task<int> WaitExitAfterKillAsync(IHostedProcess process)
        {
            try
            {
                return await process.Completion.WaitAsync(TimeSpan.FromSeconds(5)).ConfigureAwait(false);
            }
            catch
            {
                return -1;
            }
        }

        /// <summary>投一行日志；回调来自 UI，异常必须吞掉（不能改变动作结果）。</summary>
        private void Emit(string line)
        {
            try
            {
                _onLine?.Invoke(line);
            }
            catch
            {
                // 日志回调异常忽略
            }
        }
    }
}

/// <summary>
/// 一次已启动的一次性进程句柄。抽出这个接口<b>只</b>为让单测注入假进程
/// （<see cref="Process"/> 无法伪造输出流与退出码），生产实现恒为 <see cref="SystemHostedProcess"/>。
/// </summary>
internal interface IHostedProcess : IDisposable
{
    /// <summary>进程退出任务，结果为退出码（拿不到时为 <c>-1</c>）。</summary>
    Task<int> Completion { get; }

    /// <summary>杀进程树；返回是否真的发出了 Kill（已退出时返回 <c>false</c>）。</summary>
    bool Kill();
}

/// <summary>进程启动点（测试可注入假实现，见 <see cref="IHostedProcess"/>）。</summary>
internal interface IProcessLauncher
{
    /// <summary>按给定 <see cref="ProcessStartInfo"/> 起进程，并把 stdout/stderr 逐行回调出去。</summary>
    IHostedProcess Start(ProcessStartInfo startInfo, Action<string> onStdOut, Action<string> onStdErr);
}

/// <summary>生产实现：真实 <see cref="Process.Start()"/>（无窗口、重定向、UTF-8 由 StartInfo 提供）。</summary>
internal sealed class SystemProcessLauncher : IProcessLauncher
{
    public IHostedProcess Start(ProcessStartInfo startInfo, Action<string> onStdOut, Action<string> onStdErr)
    {
        var process = new Process { StartInfo = startInfo };
        process.OutputDataReceived += (_, e) =>
        {
            if (e.Data is not null) { SafeInvoke(onStdOut, e.Data); }
        };
        process.ErrorDataReceived += (_, e) =>
        {
            if (e.Data is not null) { SafeInvoke(onStdErr, e.Data); }
        };

        if (!process.Start())
        {
            process.Dispose();
            throw new InvalidOperationException("无法启动 powershell.exe");
        }

        process.BeginOutputReadLine();
        process.BeginErrorReadLine();

        var hosted = new SystemHostedProcess(process);
        hosted.BeginWait();
        return hosted;
    }

    private static void SafeInvoke(Action<string> callback, string line)
    {
        try
        {
            callback(line);
        }
        catch
        {
            // 输出回调异常忽略：不影响进程执行
        }
    }
}

/// <summary>生产实现的进程句柄。</summary>
internal sealed class SystemHostedProcess : IHostedProcess
{
    private readonly Process _process;
    private readonly TaskCompletionSource<int> _completion =
        new(TaskCreationOptions.RunContinuationsAsynchronously);

    internal SystemHostedProcess(Process process) => _process = process;

    public Task<int> Completion => _completion.Task;

    /// <summary>后台等退出：先异步等（不占线程），再用同步 <see cref="Process.WaitForExit()"/> 收尾已排队的输出事件。</summary>
    internal void BeginWait()
    {
        _ = Task.Run(async () =>
        {
            try
            {
                await _process.WaitForExitAsync().ConfigureAwait(false);
                _process.WaitForExit(); // 等异步输出事件排空
                _completion.TrySetResult(SafeExitCode());
            }
            catch
            {
                // 进程句柄已被释放/已退出：回 -1，由上层按失败处理
                _completion.TrySetResult(-1);
            }
        });
    }

    public bool Kill()
    {
        try
        {
            if (_process.HasExited)
            {
                return false;
            }

            _process.Kill(entireProcessTree: true);
            return true;
        }
        catch (InvalidOperationException)
        {
            return false;
        }
        catch (Win32Exception)
        {
            return false;
        }
        catch (NotSupportedException)
        {
            return false;
        }
    }

    public void Dispose()
    {
        try
        {
            _process.Dispose();
        }
        catch
        {
            // 已释放
        }
    }

    private int SafeExitCode()
    {
        try
        {
            return _process.ExitCode;
        }
        catch (InvalidOperationException)
        {
            return -1;
        }
    }
}
