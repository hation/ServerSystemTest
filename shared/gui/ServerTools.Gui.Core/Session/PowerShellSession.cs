using System.Diagnostics;
using System.Text.Json;

namespace ServerTools.Gui.Core.Session;

/// <summary>
/// 会话层动作结果。<see cref="Ok"/>/<see cref="Code"/> 只表达<b>协议层</b>结论：
/// <see cref="Ok"/> 为 <c>true</c> 时业务成功与否仍要读 <see cref="ResultPath"/> 指向的 <c>result.json</c>。
/// </summary>
public sealed record PsSessionResult
{
    /// <summary>协议层是否成功。</summary>
    public required bool Ok { get; init; }

    /// <summary>结果码（见 <see cref="SessionErrorCodes"/>）；GUI 侧合成的码是 <c>ETIMEOUT</c>/<c>EHOSTDOWN</c>/<c>ECANCELED</c>。</summary>
    public required string Code { get; init; }

    /// <summary><c>result.json</c> 绝对路径；无文件产物时为 <c>null</c>。</summary>
    public string? ResultPath { get; init; }

    /// <summary>中文说明（成功时为 <c>null</c> 或空串）。</summary>
    public string? Error { get; init; }

    /// <summary>本次调用是否发生过「重启 + 重放」（只对只读动作可能为 <c>true</c>）。</summary>
    public bool AutoRestarted { get; init; }

    /// <summary>本次调用耗时（含冷启动、重启重放）。</summary>
    public TimeSpan Duration { get; init; }

    /// <summary>由协议响应构造。</summary>
    public static PsSessionResult FromResponse(SessionResponse response, bool autoRestarted, TimeSpan duration)
        => new()
        {
            Ok = response.Ok,
            Code = response.Code,
            ResultPath = response.ResultPath,
            Error = response.Error,
            AutoRestarted = autoRestarted,
            Duration = duration,
        };

    /// <summary>由 GUI 侧合成（超时 / 断链 / 取消 / 冷启动失败）。</summary>
    public static PsSessionResult Failure(string code, string? error, bool autoRestarted, TimeSpan duration)
        => new()
        {
            Ok = false,
            Code = code,
            Error = error,
            AutoRestarted = autoRestarted,
            Duration = duration,
        };
}

/// <summary>
/// 常驻 PowerShell 会话（GUI 侧运行时）：持有管道服务端 + worker 进程，按「一问一答」投递动作。
/// <para>职责边界：本类只做「送请求 / 收响应 / 合成超时与断链码 / 重启重放 / 空闲关闭」；
/// 参数校验、业务结论、错误码到 UI 文案的映射都不在这里（Step 2b 的 <c>PsOutcomeMapper</c>）。</para>
/// <para>并发模型：<b>单动作串行</b>。<see cref="ExecuteAsync"/> 之间由 <see cref="SemaphoreSlim"/>(1,1) 排队，
/// 同一会话不会被并发投递两个请求（ps1 侧对「同 id 重复投递」直接 EBADREQ，多 id 并发则是未定义行为）。</para>
/// </summary>
public sealed class PowerShellSession : IDisposable, IAsyncDisposable
{
    /// <summary>重启重放上限：只读动作最多重放 1 次（再失败就交回调用方，不在协议层死循环）。</summary>
    private const int MaxAutoRestart = 1;

    /// <summary>「通知 worker 停止」的日志场景名：用户主动取消。</summary>
    private const string CancelScenario = "用户取消";

    /// <summary>「通知 worker 停止」的日志场景名：动作超时（GUI 到点后主动通知 worker 停止）。</summary>
    private const string TimeoutScenario = "动作超时，正在通知 worker 停止";

    private readonly SessionHostOptions _options;
    private readonly Func<string, ISessionHostLauncher> _launcherFactory;
    private readonly Action<string>? _onDiagnostic;
    private readonly SemaphoreSlim _gate = new(1, 1);
    private readonly object _lifecycle = new();
    private readonly Timer? _idleTimer;
    private readonly int _cancelGraceMs = SessionProtocol.CancelGraceMs;

    private ISessionTransport? _transport;
    private ISessionHostLauncher? _launcher;
    private int _disposed;

    /// <summary>
    /// 构造会话。构造不启动进程，首次 <see cref="ExecuteAsync"/> 才冷启动（懒启动避免启动即占一个 powershell）。
    /// </summary>
    /// <param name="options">会话参数。</param>
    /// <param name="launcherFactory">worker 启动器工厂（入参为裸管道名）；<c>null</c> 用真实进程启动器。</param>
    /// <param name="onDiagnostic">诊断回调：worker 的 stdout/stderr、被丢弃的非法行、重启记录都走这里（不进协议解码器）。</param>
    public PowerShellSession(
        SessionHostOptions options,
        Func<string, ISessionHostLauncher>? launcherFactory = null,
        Action<string>? onDiagnostic = null)
    {
        _options = options ?? throw new ArgumentNullException(nameof(options));
        _onDiagnostic = onDiagnostic;
        _launcherFactory = launcherFactory
                           ?? (pipeName => new ProcessSessionHostLauncher(options, pipeName, onDiagnostic));
        PipeName = options.PipeName;

        if (options.IdleTimeoutMs > 0)
        {
            _idleTimer = new Timer(_ => OnIdleTick(), null, Timeout.Infinite, Timeout.Infinite);
        }
    }

    /// <summary>
    /// 测试用构造：在公开构造的基础上允许注入「取消宽限期」，便于用极短值覆盖
    /// 「宽限期内无应答 → 强杀 worker」分支而不必真等 5s。<b>生产恒走公开构造。</b>
    /// </summary>
    /// <param name="options">会话参数。</param>
    /// <param name="launcherFactory">worker 启动器工厂。</param>
    /// <param name="onDiagnostic">诊断回调。</param>
    /// <param name="cancelGraceMs">取消宽限期（毫秒）；<c>&lt;=0</c> 用 <see cref="SessionProtocol.CancelGraceMs"/>。</param>
    internal PowerShellSession(
        SessionHostOptions options,
        Func<string, ISessionHostLauncher>? launcherFactory,
        Action<string>? onDiagnostic,
        int cancelGraceMs)
        : this(options, launcherFactory, onDiagnostic)
    {
        if (cancelGraceMs > 0)
        {
            _cancelGraceMs = cancelGraceMs;
        }
    }

    /// <summary>裸管道名（同一会话的所有重启都复用它）。</summary>
    public string PipeName { get; }

    /// <summary>会话当前是否已启动且 worker 仍连着（缓存判定，不做 I/O）。</summary>
    public bool IsStarted
    {
        get
        {
            lock (_lifecycle)
            {
                return _transport is { IsConnected: true };
            }
        }
    }

    /// <summary>
    /// 投递一个动作并等待响应。
    /// </summary>
    /// <param name="action">动作名（见 <see cref="PsVerbs"/>）。</param>
    /// <param name="argsJson">动作参数（任意可序列化对象或 <see cref="JsonElement"/>）；<c>null</c> 表示无参数。</param>
    /// <param name="timeoutMs">动作超时；<c>&lt;=0</c> 用 <see cref="SessionHostOptions.ActionTimeoutMs"/>，上限 <see cref="SessionProtocol.MaxTimeoutMs"/>。</param>
    /// <param name="onProgress">进度事件回调（可为 <c>null</c>；回调异常被吞掉，不影响动作结果）。</param>
    /// <param name="cancellationToken">取消令牌：触发后发 <c>cancel</c> 并以 <see cref="SessionErrorCodes.Canceled"/> 收口。</param>
    public async Task<PsSessionResult> ExecuteAsync(
        string action,
        object? argsJson,
        int timeoutMs,
        Action<SessionProgressEvent>? onProgress,
        CancellationToken cancellationToken)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(action);
        ObjectDisposedException.ThrowIf(Volatile.Read(ref _disposed) != 0, this);

        var args = ToJsonElement(argsJson);
        var effectiveTimeout = NormalizeTimeout(timeoutMs);

        await _gate.WaitAsync(cancellationToken).ConfigureAwait(false);
        try
        {
            PauseIdleTimer();
            var stopwatch = Stopwatch.StartNew();
            var autoRestarted = false;

            for (var attempt = 0; ; attempt++)
            {
                var startError = await EnsureStartedAsync(cancellationToken).ConfigureAwait(false);
                if (startError is not null)
                {
                    if (CanAutoRestart(action, attempt, autoRestarted, cancellationToken))
                    {
                        autoRestarted = true;
                        continue;
                    }

                    return PsSessionResult.Failure(
                        SessionErrorCodes.HostDown, startError, autoRestarted, stopwatch.Elapsed);
                }

                var outcome = await RunAttemptAsync(action, args, effectiveTimeout, onProgress, cancellationToken)
                    .ConfigureAwait(false);

                if (outcome.Kind == AttemptKind.Timeout)
                {
                    // 超时不能像旧实现那样立刻 Kill：先走与用户取消相同的「发 cancel + 宽限」路径。
                    // 宽限内拿到同 id 应答 → worker 已停住该动作、会话仍可信，按正常结果收尾（会话保持）；
                    // 拿不到 → 落到下面 default 分支强杀重建（与断链同一收口）。
                    var notify = await NotifyStopAndAwaitGraceAsync(
                            outcome.RequestId!, onProgress, TimeoutScenario)
                        .ConfigureAwait(false);
                    if (notify.Response is { } reply)
                    {
                        if (reply.Ok)
                        {
                            // worker 在宽限内把动作跑完了（超时边界上收尾）：按应答收尾，写动作也不会重放
                            return PsSessionResult.FromResponse(reply, autoRestarted, stopwatch.Elapsed);
                        }

                        if (reply.Code == SessionErrorCodes.BadSession)
                        {
                            // 宽限内回 EBADSESSION：会话本身已作废（ps1 重登一次仍失败/凭据被主机拒绝），
                            // 设计稿要求丢弃会话。若照「其他应答」那样保留，作废的 worker 会被继续复用，
                            // 后续动作连续失败且无法自愈。这里先杀 worker（下一次动作由 EnsureStartedAsync 冷启动重建），
                            // 但结论仍是 ETIMEOUT：写动作不重放，上层照旧提示「硬件侧可能仍在执行」。
                            StopSession(tryClose: false);
                            return PsSessionResult.Failure(
                                SessionErrorCodes.Timeout,
                                $"{outcome.Error}；worker 应答 {reply.Code}（会话已作废）：已丢弃当前 worker，" +
                                "下一次动作会重新冷启动会话。",
                                autoRestarted,
                                stopwatch.Elapsed);
                        }

                        // worker 已停住动作（ps1 对被停动作回 ECANCELED），会话保留、不重启、不重放。
                        // 但「超时」这个结论不能因为收到应答就消失：仍以 ETIMEOUT 返回，上层据此继续提示
                        // 「硬件侧可能仍在执行」，绝不把 cancel 应答当成写动作的成功结果。
                        return PsSessionResult.Failure(
                            SessionErrorCodes.Timeout,
                            $"{outcome.Error}；已通知 worker 停止该动作（worker 应答 {reply.Code}），会话保留。",
                            autoRestarted,
                            stopwatch.Elapsed);
                    }
                }

                switch (outcome.Kind)
                {
                    case AttemptKind.Response:
                        return PsSessionResult.FromResponse(outcome.Response!, autoRestarted, stopwatch.Elapsed);

                    case AttemptKind.Canceled:
                        return PsSessionResult.Failure(
                            SessionErrorCodes.Canceled, outcome.Error, autoRestarted, stopwatch.Elapsed);

                    default:
                        // 断链，或超时且宽限后仍无应答：worker 状态未知（可能还在跑被放弃的动作），
                        // 一律杀掉重建，绝不把下一个请求投给一个「可能还在写主机」的 worker
                        StopSession(tryClose: false);
                        if (CanAutoRestart(action, attempt, autoRestarted, cancellationToken))
                        {
                            autoRestarted = true;
                            ReportDiagnostic($"[session] 只读动作 {action} 失败（{outcome.Code}），已重启 worker 重放 1 次。");
                            continue;
                        }

                        return PsSessionResult.Failure(outcome.Code, outcome.Error, autoRestarted, stopwatch.Elapsed);
                }
            }
        }
        finally
        {
            ResumeIdleTimer();
            _gate.Release();
        }
    }

    /// <summary>
    /// 只做冷启动（建管道 + 拉 worker + 等连入），不投递任何动作。
    /// 供上层（<c>SessionPsExecutor</c>）在「此前从未连上过」时先探一次连通性：
    /// 探失败即说明是<b>冷启动</b>失败，此时降级为一次性进程是安全的（动作还没发出，不存在重放写动作的风险）。
    /// </summary>
    /// <param name="cancellationToken">取消令牌（取消时抛 <see cref="OperationCanceledException"/>）。</param>
    /// <returns>成功返回 <c>null</c>；失败返回中文原因。</returns>
    public Task<string?> TryStartAsync(CancellationToken cancellationToken = default)
        => EnsureStartedAsync(cancellationToken);

    /// <summary>关闭会话：杀掉 worker、关管道。幂等；不等待正在执行的动作用户应先取消。</summary>
    public void Dispose()
    {
        if (Interlocked.Exchange(ref _disposed, 1) != 0)
        {
            return;
        }

        try
        {
            _idleTimer?.Dispose();
        }
        catch
        {
            // 计时器已释放/已停：无所谓
        }

        StopSession(tryClose: false);
    }

    /// <inheritdoc />
    public ValueTask DisposeAsync()
    {
        Dispose();
        return ValueTask.CompletedTask;
    }

    /// <summary>重启重放门禁：未 Dispose、只读动作、第一次失败、还没重放过、调用方没在取消。</summary>
    private bool CanAutoRestart(string action, int attempt, bool autoRestarted, CancellationToken cancellationToken)
        => Volatile.Read(ref _disposed) == 0
           && attempt == 0
           && !autoRestarted
           && MaxAutoRestart > 0
           && !cancellationToken.IsCancellationRequested
           && PsVerbs.IsReadOnly(action);

    /// <summary>确保会话已启动（冷启动或复用）；失败时返回中文原因，成功返回 <c>null</c>。</summary>
    private async Task<string?> EnsureStartedAsync(CancellationToken cancellationToken)
    {
        // 已 Dispose 就绝不再拉起 worker：否则关闭窗口后仍会有新 worker 起来，
        // 甚至把「排队中的写动作」投出去（Dispose 之后没有任何人负责收它的尾）
        if (Volatile.Read(ref _disposed) != 0)
        {
            return "会话已关闭，不再启动 worker。";
        }

        lock (_lifecycle)
        {
            if (_transport is { IsConnected: true })
            {
                return null;
            }
        }

        StopSession(tryClose: false);

        try
        {
            // 顺序不能反：先建服务端管道（同名实例存在，客户端才连得上），再拉进程
            var transport = new NamedPipeSessionTransport(PipeName);
            lock (_lifecycle)
            {
                _transport = transport;
            }

            var launcher = _launcherFactory(PipeName);
            lock (_lifecycle)
            {
                _launcher = launcher;
            }

            await transport.WaitForConnectionAsync(_options.StartTimeoutMs, cancellationToken)
                .ConfigureAwait(false);
            return null;
        }
        catch (OperationCanceledException)
        {
            StopSession(tryClose: false);
            throw;
        }
        catch (Exception ex)
        {
            StopSession(tryClose: false);
            return $"会话冷启动失败：{ex.Message}";
        }
    }

    /// <summary>投递一次请求并读响应（不重放、不重建，失败原因交由调用方决定）。</summary>
    private async Task<AttemptOutcome> RunAttemptAsync(
        string action,
        JsonElement? args,
        int timeoutMs,
        Action<SessionProgressEvent>? onProgress,
        CancellationToken cancellationToken)
    {
        var transport = CurrentTransport();
        if (transport is null)
        {
            return AttemptOutcome.HostDown("会话尚未启动。");
        }

        var requestId = Guid.NewGuid().ToString("N");
        var request = new SessionRequest
        {
            Id = requestId,
            Action = action,
            Args = args,
            TimeoutMs = timeoutMs,
        };

        using var timeoutCts = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeoutCts.CancelAfter(timeoutMs);

        try
        {
            await transport.WriteLineAsync(SessionJsonLines.Encode(request), timeoutCts.Token).ConfigureAwait(false);

            while (true)
            {
                var read = await transport.ReadLineAsync(timeoutCts.Token).ConfigureAwait(false);
                if (read.Eof)
                {
                    return AttemptOutcome.HostDown($"worker 已断开（管道 EOF）：{action}");
                }

                if (!read.Ok)
                {
                    ReportDiagnostic($"[protocol] {read.ErrorCode}: {read.Error}");
                    continue;
                }

                var route = SessionLineRouter.Route(read.Line);
                switch (route.Kind)
                {
                    case SessionLineKind.Response when route.Response!.Id == requestId:
                        // ECANCELED 可能来自 ps1 侧的「安全边界」中断（GUI 未主动取消）；同样按取消收口
                        return route.Response.Code == SessionErrorCodes.Canceled
                            ? AttemptOutcome.Canceled(route.Response.Error ?? "动作已取消。")
                            : AttemptOutcome.FromResponse(route.Response);

                    case SessionLineKind.Response:
                        // 只认当前请求的 id：超时/取消后迟到的响应、以及 cancel 自身的应答都落在这里，一律丢弃
                        ReportDiagnostic($"[protocol] 丢弃 id 不匹配的响应：{route.Response!.Id}（当前 {requestId}）");
                        continue;

                    case SessionLineKind.Progress when route.Progress!.Id == requestId:
                        InvokeProgress(onProgress, route.Progress);
                        continue;

                    case SessionLineKind.Progress:
                        continue;

                    default:
                        ReportDiagnostic($"[protocol] {route.ErrorCode}: {route.Error}");
                        continue;
                }
            }
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
        {
            return await CancelAsync(requestId, onProgress).ConfigureAwait(false);
        }
        catch (OperationCanceledException)
        {
            // 带上请求 id：超时后要靠它发 cancel（见 ExecuteAsync 的超时收口）
            return AttemptOutcome.Timeout(requestId, $"动作超时（{timeoutMs}ms 内未收到响应）：{action}");
        }
        catch (SessionTransportException ex)
        {
            return AttemptOutcome.HostDown(ex.Message);
        }
        catch (Exception ex) when (ex is IOException or ObjectDisposedException or InvalidOperationException)
        {
            return AttemptOutcome.HostDown($"会话通道异常：{ex.Message}");
        }
    }

    /// <summary>
    /// 取消收口：与超时共用 <see cref="NotifyStopAndAwaitGraceAsync"/>（发 <c>cancel</c> → 宽限期等应答 → 逾期强杀），
    /// 差别只在文案：本路径是<b>用户主动取消</b>，无论拿到什么都以 <c>ECANCELED</c> 返回（结果按约定丢弃）。
    /// </summary>
    private async Task<AttemptOutcome> CancelAsync(string requestId, Action<SessionProgressEvent>? onProgress)
    {
        var notify = await NotifyStopAndAwaitGraceAsync(requestId, onProgress, CancelScenario).ConfigureAwait(false);
        if (notify.Response is not null)
        {
            return AttemptOutcome.Canceled("动作已取消（结果按约定丢弃）。");
        }

        return AttemptOutcome.Canceled(notify.Failure switch
        {
            StopNotifyFailure.NotConnected => "会话已断开，取消视为完成。",
            StopNotifyFailure.SendFailed => $"发送取消请求失败（{notify.Detail}），worker 已强制关闭。",
            StopNotifyFailure.Disconnected => "动作已取消；worker 已断开。",
            _ => $"已发送取消请求，但 {_cancelGraceMs}ms 内未收到应答，worker 已强制关闭。",
        });
    }

    /// <summary>
    /// 「通知 worker 停止某个动作 → 在 <see cref="_cancelGraceMs"/> 宽限期内等同 id 应答 → 逾期强杀」的统一实现：
    /// <b>用户取消</b>（<see cref="CancelAsync"/>）与<b>动作超时</b>（<see cref="ExecuteAsync"/>）走同一条路径，
    /// 只有日志文案按 <paramref name="scenario"/> 区分（排障时要能一眼看出是谁让它停的）。
    /// <para><b>隐含依赖</b>（ps1 侧行为，本类无法自证，只能依赖 + 记录）：ps1 对同一个 <c>id</c> 会先后发
    /// <b>两条</b>响应——第一条是被停止动作的 <c>ECANCELED</c>，第二条是 <c>cancel</c> 自身的 <c>OK</c>。
    /// 这里只认第一条：若 ps1 将来颠倒顺序（先发 <c>OK</c>），调用方会提前收口、把仍在收尾的动作当成已完成，
    /// 因此每条应答都把 <c>code</c> 打进诊断，便于从日志判断实际顺序。</para>
    /// </summary>
    /// <param name="requestId">被停止动作的 id（<c>cancel</c> 复用它，见 ps1 的 <c>Handle-PsiInterruptLine</c>）。</param>
    /// <param name="onProgress">进度回调：宽限期内同 id 的进度事件仍然转发。</param>
    /// <param name="scenario">日志场景名（<see cref="CancelScenario"/> / <see cref="TimeoutScenario"/>）。</param>
    /// <returns>宽限期内收到应答则 <see cref="StopNotifyResult.Response"/> 非空（会话保持）；
    /// 否则给出原因，且 worker 已被强杀（会话需重建）。</returns>
    private async Task<StopNotifyResult> NotifyStopAndAwaitGraceAsync(
        string requestId,
        Action<SessionProgressEvent>? onProgress,
        string scenario)
    {
        var transport = CurrentTransport();
        if (transport is null || !transport.IsConnected)
        {
            StopSession(tryClose: false);
            return StopNotifyResult.Failed(StopNotifyFailure.NotConnected);
        }

        try
        {
            var cancelRequest = new SessionRequest
            {
                Id = requestId,
                Action = SessionProtocol.ActionCancel,
                TimeoutMs = 0,
            };
            await transport.WriteLineAsync(SessionJsonLines.Encode(cancelRequest), CancellationToken.None)
                .ConfigureAwait(false);
        }
        catch (Exception ex)
        {
            StopSession(tryClose: false);
            return StopNotifyResult.Failed(StopNotifyFailure.SendFailed, ex.Message);
        }

        using var graceCts = new CancellationTokenSource(_cancelGraceMs);
        try
        {
            while (true)
            {
                var read = await transport.ReadLineAsync(graceCts.Token).ConfigureAwait(false);
                if (read.Eof)
                {
                    StopSession(tryClose: false);
                    return StopNotifyResult.Failed(StopNotifyFailure.Disconnected);
                }

                if (!read.Ok)
                {
                    ReportDiagnostic($"[protocol] {read.ErrorCode}: {read.Error}");
                    continue;
                }

                var route = SessionLineRouter.Route(read.Line);
                if (route.Kind == SessionLineKind.Response && route.Response!.Id == requestId)
                {
                    // 只取第一条（被停止动作的结论），第二条 cancel 自身的 OK 在后续请求里按「id 不匹配」丢弃
                    ReportDiagnostic($"[session] {scenario}：收到第一条同 id 应答（code={route.Response.Code}）。");
                    return StopNotifyResult.FromResponse(route.Response);
                }

                if (route.Kind == SessionLineKind.Progress && route.Progress!.Id == requestId)
                {
                    InvokeProgress(onProgress, route.Progress);
                }
            }
        }
        catch (OperationCanceledException)
        {
            // 宽限期到：落到下面统一强杀
        }
        catch (Exception)
        {
            // 读管道异常与宽限期超时同样处理：状态不可信，杀掉重建
        }

        StopSession(tryClose: false);
        ReportDiagnostic($"[session] {scenario}：{_cancelGraceMs}ms 内未收到应答，worker 已强制关闭。");
        return StopNotifyResult.Failed(StopNotifyFailure.GraceExpired);
    }

    /// <summary>关会话：先摘引用再关资源，避免重入时重复释放。</summary>
    private void StopSession(bool tryClose)
    {
        ISessionTransport? transport;
        ISessionHostLauncher? launcher;
        lock (_lifecycle)
        {
            transport = _transport;
            launcher = _launcher;
            _transport = null;
            _launcher = null;
        }

        if (transport is null && launcher is null)
        {
            return;
        }

        if (tryClose && transport is { IsConnected: true })
        {
            try
            {
                var closeRequest = new SessionRequest
                {
                    Id = Guid.NewGuid().ToString("N"),
                    Action = SessionProtocol.ActionClose,
                    TimeoutMs = 0,
                };
                // 同步等一小会儿：空闲关闭是「礼貌收尾」，等不到就由下面的 Kill 兜底
                transport.WriteLineAsync(SessionJsonLines.Encode(closeRequest), CancellationToken.None)
                    .Wait(SessionProtocol.CloseWaitMs);
                launcher?.WaitForExit(SessionProtocol.CloseWaitMs);
            }
            catch
            {
                // 发 close 失败无所谓：紧接着就 Kill
            }
        }

        transport?.Dispose();
        launcher?.Dispose();
    }

    private ISessionTransport? CurrentTransport()
    {
        lock (_lifecycle)
        {
            return _transport;
        }
    }

    private void PauseIdleTimer()
    {
        try
        {
            _idleTimer?.Change(Timeout.Infinite, Timeout.Infinite);
        }
        catch (ObjectDisposedException)
        {
            // 已 Dispose：EnsureStartedAsync 会直接返回失败，不再重启 worker，动作以 EHOSTDOWN 收口
        }
    }

    private void ResumeIdleTimer()
    {
        if (_options.IdleTimeoutMs <= 0)
        {
            return;
        }

        try
        {
            _idleTimer?.Change(_options.IdleTimeoutMs, Timeout.Infinite);
        }
        catch (ObjectDisposedException)
        {
            // 同上
        }
    }

    /// <summary>
    /// 空闲计时到点：只有在「当前没有动作在跑」时才关 worker（用 <see cref="SemaphoreSlim.Wait(int)"/> 零等待试锁，
    /// 抢不到说明有动作，等动作结束后的 <see cref="ResumeIdleTimer"/> 重新计时）。
    /// </summary>
    private void OnIdleTick()
    {
        if (Volatile.Read(ref _disposed) != 0)
        {
            return;
        }

        if (!_gate.Wait(0))
        {
            return;
        }

        try
        {
            if (Volatile.Read(ref _disposed) == 0)
            {
                ReportDiagnostic($"[session] 空闲超过 {_options.IdleTimeoutMs}ms，主动关闭 worker。");
                StopSession(tryClose: true);
            }
        }
        catch
        {
            // 计时器回调里没有可汇报的对象
        }
        finally
        {
            _gate.Release();
        }
    }

    /// <summary>
    /// 把请求/配置里的超时收敛到协议允许范围。
    /// <para>下界无需 clamp：<see cref="SessionProtocol.DefaultTimeoutMs"/> 恒 ≥ 1，另一条来源（显式 <c>timeoutMs</c>）
    /// 由 <c>&gt; 0</c> 判进来，所以 <c>requested</c> 一定为正。上界必须 clamp：ps1 侧对 <c>timeoutMs &gt; MaxTimeoutMs</c>
    /// 一律回 <c>EBADREQ</c>，若把超范围值原样发上线（旧实现里 <see cref="SessionHostOptions.ActionTimeoutMs"/> 分支就没有 clamp），
    /// 一个配错的全局值会让<b>所有</b>请求全灭；而显式超时被静默截断又不留痕，排查时看不出被改过。</para>
    /// </summary>
    private int NormalizeTimeout(int timeoutMs)
    {
        var fromDefault = timeoutMs <= 0;
        var requested = fromDefault
            ? _options.ActionTimeoutMs > 0 ? _options.ActionTimeoutMs : SessionProtocol.DefaultTimeoutMs
            : timeoutMs;

        if (requested > SessionProtocol.MaxTimeoutMs)
        {
            ReportDiagnostic(
                $"[session] 动作超时 {requested}ms（来源：{(fromDefault ? "SessionHostOptions.ActionTimeoutMs" : "调用方显式传入")}）" +
                $"超过协议上限 {SessionProtocol.MaxTimeoutMs}ms，已按上限执行。");
            return SessionProtocol.MaxTimeoutMs;
        }

        return requested;
    }

    private static JsonElement? ToJsonElement(object? args)
    {
        switch (args)
        {
            case null:
                return null;
            case JsonElement element:
                return element.ValueKind == JsonValueKind.Undefined ? null : element;
            default:
                return JsonSerializer.SerializeToElement(args);
        }
    }

    private static void InvokeProgress(Action<SessionProgressEvent>? onProgress, SessionProgressEvent progress)
    {
        if (onProgress is null)
        {
            return;
        }

        try
        {
            onProgress(progress);
        }
        catch
        {
            // 进度回调来自 UI：异常不能影响动作结果（响应还在后面等着）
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

    private enum AttemptKind
    {
        Response = 0,
        Timeout = 1,
        HostDown = 2,
        Canceled = 3,
    }

    private readonly struct AttemptOutcome
    {
        private AttemptOutcome(
            AttemptKind kind, SessionResponse? response, string code, string error, string? requestId = null)
        {
            Kind = kind;
            Response = response;
            Code = code;
            Error = error;
            RequestId = requestId;
        }

        public AttemptKind Kind { get; }

        public SessionResponse? Response { get; }

        public string Code { get; }

        public string Error { get; }

        /// <summary>本次尝试发出的请求 id（超时收口要用它发 <c>cancel</c>）；请求没发出去时为 <c>null</c>。</summary>
        public string? RequestId { get; }

        public static AttemptOutcome FromResponse(SessionResponse response)
            => new(AttemptKind.Response, response, response.Code, response.Error ?? string.Empty);

        public static AttemptOutcome Timeout(string requestId, string error)
            => new(AttemptKind.Timeout, null, SessionErrorCodes.Timeout, error, requestId);

        public static AttemptOutcome HostDown(string error)
            => new(AttemptKind.HostDown, null, SessionErrorCodes.HostDown, error);

        public static AttemptOutcome Canceled(string error)
            => new(AttemptKind.Canceled, null, SessionErrorCodes.Canceled, error);
    }

    /// <summary>「通知 worker 停止某动作」没拿到应答的原因。</summary>
    private enum StopNotifyFailure
    {
        /// <summary>拿到了同 id 应答。</summary>
        None = 0,

        /// <summary>会话本就未连上（没有可通知的对象）。</summary>
        NotConnected = 1,

        /// <summary><c>cancel</c> 行没写出去。</summary>
        SendFailed = 2,

        /// <summary>宽限期内读到 EOF：worker 已自行退出/断开。</summary>
        Disconnected = 3,

        /// <summary>宽限期内没等到同 id 应答。</summary>
        GraceExpired = 4,
    }

    /// <summary><see cref="NotifyStopAndAwaitGraceAsync"/> 的返回值。</summary>
    private readonly struct StopNotifyResult
    {
        private StopNotifyResult(SessionResponse? response, StopNotifyFailure failure, string? detail)
        {
            Response = response;
            Failure = failure;
            Detail = detail;
        }

        /// <summary>宽限期内收到的第一条同 id 应答（<see cref="Failure"/> 为 <see cref="StopNotifyFailure.None"/> 时非空）。</summary>
        public SessionResponse? Response { get; }

        /// <summary>没拿到应答的原因。</summary>
        public StopNotifyFailure Failure { get; }

        /// <summary>补充信息（<see cref="StopNotifyFailure.SendFailed"/> 时为异常信息）。</summary>
        public string? Detail { get; }

        public static StopNotifyResult FromResponse(SessionResponse response)
            => new(response, StopNotifyFailure.None, null);

        public static StopNotifyResult Failed(StopNotifyFailure failure, string? detail = null)
            => new(null, failure, detail);
    }
}
