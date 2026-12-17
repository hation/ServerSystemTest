using System.Diagnostics;
using System.Text.Json;
using ServerTools.Gui.Core.Session;

namespace ServerTools.Gui.Core.Ps;

/// <summary>
/// 常驻会话执行器：把动作投给 <see cref="PowerShellSession"/> 的 worker，省掉每个动作一次
/// <c>powershell.exe</c> 冷启动与一次登录。
/// <para><b>冷启动降级</b>（计划 §5 风险 5）：只有当「本会话此前从未成功连上过」时，
/// 冷启动失败才允许把 <b>这一次</b>请求交给 <paramref name="fallback"/>（一次性进程）。
/// 动作一旦发出（会话已连上）的失败——例如 <c>ETIMEOUT</c>/<c>EHOSTDOWN</c>——<b>绝不</b>降级重放：
/// 写动作重放会往主机写两遍。降级后本执行器永久直连 fallback，不再反复尝试冷启动。</para>
/// <para>所有权：<b>不</b> Dispose 传入的 <see cref="PowerShellSession"/>（它属于工厂）。</para>
/// </summary>
public sealed class SessionPsExecutor : IPsExecutor
{
    private readonly PowerShellSession _session;
    private readonly IPsExecutor? _fallback;
    private readonly Action<string>? _onDiagnostic;
    private readonly object _sync = new();
    private readonly List<SessionExecution> _live = new();

    private bool _everConnected;
    private bool _fallbackPermanent;
    private int _disposed;

    /// <summary>
    /// 构造执行器。构造<b>不</b>启动 worker（会话首次用到时才冷启动）。
    /// </summary>
    /// <param name="session">常驻会话（所有权在调用方/工厂，本类不释放）。</param>
    /// <param name="fallback">冷启动失败时的降级目标（一次性进程执行器）；<c>null</c> 表示不降级。</param>
    /// <param name="onDiagnostic">诊断回调：会话诊断、降级说明都走这里（中文，可直接进日志面板）。</param>
    public SessionPsExecutor(PowerShellSession session, IPsExecutor? fallback = null, Action<string>? onDiagnostic = null)
    {
        _session = session ?? throw new ArgumentNullException(nameof(session));
        _fallback = fallback;
        _onDiagnostic = onDiagnostic;
    }

    /// <inheritdoc />
    /// <remarks>恒为 <see cref="PsExecutionKind.Session"/>（表示「配置为会话优先」）；降级后单次动作的实际路径
    /// 看 <see cref="PsActionOutcome.Kind"/> 与 <see cref="PsActionOutcome.FellBackToProcess"/>。</remarks>
    public PsExecutionKind Kind => PsExecutionKind.Session;

    /// <inheritdoc />
    public IPsExecution Start(PsActionRequest request, Action<string>? onLine, Action<SessionProgressEvent>? onProgress)
    {
        ArgumentNullException.ThrowIfNull(request);
        ObjectDisposedException.ThrowIf(Volatile.Read(ref _disposed) != 0, this);

        var execution = new SessionExecution(this, request, onLine, onProgress);
        lock (_sync)
        {
            _live.Add(execution);
        }

        // 与 Dispose 赛跑时的兜底：Dispose 已经清过 _live，这里补一次中止，避免动作在窗口销毁后继续跑
        if (Volatile.Read(ref _disposed) != 0)
        {
            execution.Stop();
        }

        return execution;
    }

    /// <summary>幂等。中止仍在飞的动作（取消会话请求），<b>不</b> Dispose 会话与 fallback。</summary>
    public void Dispose()
    {
        if (Interlocked.Exchange(ref _disposed, 1) != 0)
        {
            return;
        }

        SessionExecution[] live;
        lock (_sync)
        {
            live = _live.ToArray();
            _live.Clear();
        }

        foreach (var execution in live)
        {
            execution.Stop();
        }
    }

    private bool HasEverConnected
    {
        get
        {
            lock (_sync)
            {
                return _everConnected;
            }
        }
    }

    private bool ShouldUseFallback
    {
        get
        {
            lock (_sync)
            {
                return _fallbackPermanent;
            }
        }
    }

    private void MarkConnected()
    {
        lock (_sync)
        {
            _everConnected = true;
        }
    }

    private void Unregister(SessionExecution execution)
    {
        lock (_sync)
        {
            _live.Remove(execution);
        }
    }

    /// <summary>
    /// 走降级路径执行「这一次」请求。
    /// <paramref name="coldStartReason"/> 非 <c>null</c> 表示本次是<b>冷启动失败</b>触发的降级：
    /// 打一条中文诊断并永久切换到 fallback；为 <c>null</c> 表示此前已经降级过，直接走 fallback。
    /// </summary>
    private async Task<PsActionOutcome> RunOnFallbackAsync(
        PsActionRequest request,
        Action<string>? onLine,
        Action<SessionProgressEvent>? onProgress,
        string? coldStartReason)
    {
        var usable = _fallback is not null && request.HasProcessTarget;

        if (coldStartReason is not null && usable)
        {
            lock (_sync)
            {
                _fallbackPermanent = true;
            }

            ReportDiagnostic(
                $"[session] 常驻会话冷启动失败（{coldStartReason}），本次动作已降级为一次性进程；" +
                $"如需永久关闭常驻会话，可设置环境变量 {SessionHostOptions.SessionSwitchVariable}=off。");
        }

        if (!usable)
        {
            // 没有可用的降级目标：原样返回失败（不伪造成功，也不改动本次请求）
            return new PsActionOutcome
            {
                Action = request.Action,
                Kind = PsExecutionKind.Session,
                ExitCode = -1,
                Ok = false,
                Code = SessionErrorCodes.HostDown,
                Error = coldStartReason
                        ?? (_fallback is null
                            ? "常驻会话不可用，且未提供一次性进程降级目标。"
                            : "常驻会话不可用，且本次请求未给出 ps1 脚本路径，无法降级为一次性进程。"),
            };
        }

        var execution = _fallback!.Start(request, onLine, onProgress);
        try
        {
            var outcome = await execution.Completion.ConfigureAwait(false);
            return outcome.WithFellBackToProcess();
        }
        finally
        {
            execution.Dispose();
        }
    }

    private void ReportDiagnostic(string message)
    {
        try
        {
            _onDiagnostic?.Invoke(message);
        }
        catch
        {
            // 诊断回调异常忽略
        }
    }

    /// <summary>单次动作：冷启动探测 → 投递 → 映射结果。</summary>
    private sealed class SessionExecution : IPsExecution
    {
        private readonly SessionPsExecutor _owner;
        private readonly PsActionRequest _request;
        private readonly Action<string>? _onLine;
        private readonly Action<SessionProgressEvent>? _onProgress;
        private readonly TaskCompletionSource<PsActionOutcome> _completion =
            new(TaskCreationOptions.RunContinuationsAsynchronously);
        private readonly CancellationTokenSource _stopCts = new();
        private readonly Stopwatch _stopwatch = Stopwatch.StartNew();

        private int _stopRequested;
        private int _completed;

        internal SessionExecution(
            SessionPsExecutor owner,
            PsActionRequest request,
            Action<string>? onLine,
            Action<SessionProgressEvent>? onProgress)
        {
            _owner = owner;
            _request = request;
            _onLine = onLine;
            _onProgress = onProgress;
            _ = Task.Run(RunAsync);
        }

        /// <inheritdoc />
        public Task<PsActionOutcome> Completion => _completion.Task;

        /// <inheritdoc />
        /// <remarks>取消令牌随即传给 <see cref="PowerShellSession.ExecuteAsync"/>：
        /// 由它发 <c>cancel</c> 行并以 <c>ECANCELED</c> 收口（拿不到应答时强杀 worker）。</remarks>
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

        public void Dispose()
        {
            Stop();
            if (_completion.Task.IsCompleted)
            {
                _stopCts.Dispose();
            }
        }

        private async Task RunAsync()
        {
            try
            {
                if (_owner.ShouldUseFallback)
                {
                    Finish(await _owner.RunOnFallbackAsync(_request, _onLine, _onProgress, coldStartReason: null)
                        .ConfigureAwait(false));
                    return;
                }

                if (!_owner.HasEverConnected)
                {
                    // 冷启动探测：「从没连上过」是降级的唯一合法前提（此时动作还没发出）
                    string? startError;
                    try
                    {
                        startError = await _owner._session.TryStartAsync(_stopCts.Token).ConfigureAwait(false);
                    }
                    catch (OperationCanceledException)
                    {
                        Finish(CanceledOutcome());
                        return;
                    }

                    if (startError is not null)
                    {
                        Finish(await _owner.RunOnFallbackAsync(_request, _onLine, _onProgress, startError)
                            .ConfigureAwait(false));
                        return;
                    }

                    _owner.MarkConnected();
                }

                PsSessionResult result;
                try
                {
                    result = await _owner._session.ExecuteAsync(
                        _request.Action,
                        _request.ArgsJson,
                        _request.TimeoutMs,
                        ReportProgress,
                        _stopCts.Token).ConfigureAwait(false);
                }
                catch (OperationCanceledException)
                {
                    Finish(CanceledOutcome());
                    return;
                }

                if (result.Code != SessionErrorCodes.HostDown)
                {
                    // 收到任何协议层应答都说明会话确实连通过：此后的 EHOSTDOWN 属于「动作发出后的失败」，
                    // 绝不能降级重放（尤其写动作）
                    _owner.MarkConnected();
                }

                Finish(ToOutcome(result));
            }
            catch (Exception ex)
            {
                Finish(Failure(SessionErrorCodes.Internal, $"执行会话动作时未预期的异常：{ex.Message}"));
            }
            finally
            {
                _owner.Unregister(this);
            }
        }

        /// <summary>进度事件：先投给 UI 回调，再落一行文本到日志面板（两处都不能因回调异常影响动作）。</summary>
        private void ReportProgress(SessionProgressEvent progress)
        {
            try
            {
                _onProgress?.Invoke(progress);
            }
            catch
            {
                // 进度回调来自 UI：异常忽略
            }

            var text = FormatProgress(progress);
            if (text is not null)
            {
                Emit(text);
            }
        }

        private static string? FormatProgress(SessionProgressEvent progress)
        {
            var data = progress.Data;
            if (progress.Type == "timer"
                && data is { } element
                && element.ValueKind == JsonValueKind.Object
                && element.TryGetProperty("ms", out var ms)
                && ms.TryGetInt32(out var milliseconds))
            {
                return $"[进度] {progress.Stage}（{milliseconds}ms）";
            }

            return string.IsNullOrEmpty(progress.Stage) ? null : $"[进度] {progress.Stage}";
        }

        private PsActionOutcome ToOutcome(PsSessionResult result)
            => new()
            {
                Action = _request.Action,
                Kind = PsExecutionKind.Session,
                ExitCode = -1, // 协议层没有退出码
                Ok = result.Ok,
                Code = result.Code,
                ResultPath = result.ResultPath,
                Error = result.Error,
                TimedOut = result.Code == SessionErrorCodes.Timeout,
                Canceled = result.Code == SessionErrorCodes.Canceled,
                AutoRestarted = result.AutoRestarted,
                FellBackToProcess = false,
                Duration = _stopwatch.Elapsed,
            };

        private PsActionOutcome CanceledOutcome()
            => Failure(SessionErrorCodes.Canceled, "动作已取消（会话请求已中止）。");

        private PsActionOutcome Failure(string code, string error)
            => new()
            {
                Action = _request.Action,
                Kind = PsExecutionKind.Session,
                ExitCode = -1,
                Ok = false,
                Code = code,
                Error = error,
                TimedOut = code == SessionErrorCodes.Timeout,
                Canceled = code == SessionErrorCodes.Canceled,
                FellBackToProcess = false,
                Duration = _stopwatch.Elapsed,
            };

        private void Finish(PsActionOutcome outcome)
        {
            Volatile.Write(ref _completed, 1);
            _completion.TrySetResult(outcome);
        }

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
