namespace ServerTools.Gui.Core.Session;

/// <summary>
/// 常驻会话的生命周期状态。状态迁移的<b>判定</b>集中在本枚举配合 <see cref="SessionStateMachine"/> 的纯函数里，
/// 真正的进程/管道/定时器动作留给 T4.3：这样五条分支（正常/超时/崩溃/过期/关闭）可以先用桩测试钉死，
/// 再接真实管道时只剩「谁触发哪个 Trigger」的连线工作。
/// </summary>
public enum SessionState
{
    /// <summary>无进程。首次动作时冷启动；也是「空闲超时主动关闭」后的落点（风险清单 7）。</summary>
    Cold = 0,

    /// <summary>进程已启动、管道尚未握手。连接成功才允许跨动作复用。</summary>
    Starting = 1,

    /// <summary>已握手、空闲。只有此状态可以派发动作（串行执行，不并发）。</summary>
    Ready = 2,

    /// <summary>有 1 个动作在执行。</summary>
    Busy = 3,

    /// <summary>已发出 cancel，等待应答（宽限期 <see cref="SessionProtocol.CancelGraceMs"/>）。</summary>
    Cancelling = 4,

    /// <summary>管道 EOF、退出码非 0、取消超时被强杀，或收到 <see cref="SessionErrorCodes.BadSession"/>。
    /// 会话不可复用，下一次动作自动冷启动（对调用方透明）。</summary>
    Faulted = 5,

    /// <summary>已按 <c>close</c> 关闭或 GUI 退出/卸载。终态。</summary>
    Closed = 6,
}

/// <summary>引起状态迁移的事件。</summary>
public enum SessionTrigger
{
    /// <summary>调用方要执行动作，而当前无进程：开始冷启动。</summary>
    StartRequested = 0,

    /// <summary>管道握手完成（读循环已就绪）。</summary>
    HandshakeOk = 1,

    /// <summary>进程启动失败/握手超时。</summary>
    StartFailed = 2,

    /// <summary>动作已写入管道。</summary>
    ActionDispatched = 3,

    /// <summary>收到该动作的响应（无论 ok 真假，业务失败不影响会话健康度）。</summary>
    ResponseReceived = 4,

    /// <summary>响应带 <see cref="SessionErrorCodes.BadSession"/>：会话已失效，必须冷启动。</summary>
    ResponseBadSession = 5,

    /// <summary>本地 <c>timeoutMs</c> 到期仍未收到响应。</summary>
    LocalTimeout = 6,

    /// <summary>收到 cancel 的应答（<see cref="SessionErrorCodes.Canceled"/> 或任意响应）。</summary>
    CancelAcknowledged = 7,

    /// <summary>cancel 后宽限期到期仍无应答：Kill 整进程树。</summary>
    CancelExpired = 8,

    /// <summary>管道读端 EOF。</summary>
    PipeEof = 9,

    /// <summary>进程退出码非 0。</summary>
    ExitNonZero = 10,

    /// <summary>空闲超过阈值，主动关闭以释放凭据/内存（避免「先失败再重登」比冷启动更慢）。</summary>
    IdleExpired = 11,

    /// <summary>调用方要求关闭（GUI 退出、切换主机、AppDomain 卸载）。</summary>
    CloseRequested = 12,

    /// <summary>把 <see cref="SessionState.Faulted"/> 复位为 <see cref="SessionState.Cold"/>，允许再次冷启动。</summary>
    Reset = 13,
}

/// <summary>
/// 会话结局分类：把「响应 + 管道状态 + 退出码」压成调用方唯一需要分支的枚举。
/// 判定<b>顺序</b>是有语义的（见 <see cref="Classify"/>），不能随意重排。
/// </summary>
public enum SessionOutcome
{
    /// <summary>协议层成功（业务结论仍需读 result.json）。会话可继续复用。</summary>
    Success = 0,

    /// <summary>业务失败（<c>EHOSTDOWN</c>/<c>EBADREQ</c>/<c>EINTERNAL</c> 等）。会话仍健康。</summary>
    Failed = 1,

    /// <summary>超时（<c>ETIMEOUT</c>）：结果不可用，按失败上报。</summary>
    Timeout = 2,

    /// <summary>被显式取消（<c>ECANCELED</c>）。</summary>
    Canceled = 3,

    /// <summary>会话过期（<c>EBADSESSION</c>）：丢弃会话，下次冷启动。</summary>
    SessionExpired = 4,

    /// <summary>崩溃：管道 EOF 或退出码非 0。丢弃会话，下次冷启动。</summary>
    Crashed = 5,

    /// <summary>按 close 正常收尾（有应答或直接 EOF 都算）。</summary>
    Closed = 6,
}

/// <summary>
/// 会话状态机与结局判定的纯函数集合（无状态、无 IO、无时钟依赖），供 T4.3 的运行时直接调用，
/// 也让「五条分支」可以在没有进程的情况下被单测覆盖。
/// </summary>
public static class SessionStateMachine
{
    /// <summary>
    /// 迁移表：返回 <c>true</c> 并给出下一个状态；非法迁移返回 <c>false</c> 且 <paramref name="next"/> 保持原值。
    /// 「非法」不是异常：真实管道上重入/乱序事件一定会出现（例如 EOF 与响应几乎同时到达），
    /// 运行时应记一行日志后忽略，而不是让 GUI 崩掉。
    /// </summary>
    public static bool TryTransition(SessionState current, SessionTrigger trigger, out SessionState next)
    {
        next = current;

        if (current == SessionState.Closed)
        {
            // 终态：关闭后任何事件都不再改变状态，只能新建会话
            return false;
        }

        switch (current)
        {
            case SessionState.Cold:
                next = trigger switch
                {
                    SessionTrigger.StartRequested => SessionState.Starting,
                    SessionTrigger.CloseRequested => SessionState.Closed,
                    _ => current,
                };
                break;

            case SessionState.Starting:
                next = trigger switch
                {
                    SessionTrigger.HandshakeOk => SessionState.Ready,
                    SessionTrigger.StartFailed => SessionState.Faulted,
                    SessionTrigger.PipeEof => SessionState.Faulted,
                    SessionTrigger.ExitNonZero => SessionState.Faulted,
                    SessionTrigger.CloseRequested => SessionState.Closed,
                    _ => current,
                };
                break;

            case SessionState.Ready:
                next = trigger switch
                {
                    SessionTrigger.ActionDispatched => SessionState.Busy,
                    SessionTrigger.PipeEof => SessionState.Faulted,
                    SessionTrigger.ExitNonZero => SessionState.Faulted,
                    SessionTrigger.IdleExpired => SessionState.Cold,
                    SessionTrigger.CloseRequested => SessionState.Closed,
                    _ => current,
                };
                break;

            case SessionState.Busy:
                next = trigger switch
                {
                    SessionTrigger.ResponseReceived => SessionState.Ready,
                    // 业务失败（EHOSTDOWN/EBADREQ/EINTERNAL）走 ResponseReceived；只有 EBADSESSION 要丢会话
                    SessionTrigger.ResponseBadSession => SessionState.Faulted,
                    SessionTrigger.LocalTimeout => SessionState.Cancelling,
                    // Busy 收到关闭请求：先取消动作（写主机的动作必须停在其安全边界，不能直接掐进程），
                    // 运行时同时记 closePending=true；应答到达后把 CloseRequested 再投一次 → Cancelling 分支 → Closed
                    SessionTrigger.CloseRequested => SessionState.Cancelling,
                    SessionTrigger.PipeEof => SessionState.Faulted,
                    SessionTrigger.ExitNonZero => SessionState.Faulted,
                    _ => current,
                };
                break;

            case SessionState.Cancelling:
                next = trigger switch
                {
                    SessionTrigger.CancelAcknowledged => SessionState.Ready,
                    // 关闭待办（closePending）在应答回来后重投 CloseRequested：直接进 Closed，
                    // 不经过 Ready——否则排队中的下一个动作可能插进「正在关闭」的会话里
                    SessionTrigger.CloseRequested => SessionState.Closed,
                    SessionTrigger.CancelExpired => SessionState.Faulted,
                    SessionTrigger.PipeEof => SessionState.Faulted,
                    SessionTrigger.ExitNonZero => SessionState.Faulted,
                    _ => current,
                };
                break;

            case SessionState.Faulted:
                next = trigger switch
                {
                    SessionTrigger.Reset => SessionState.Cold,
                    SessionTrigger.CloseRequested => SessionState.Closed,
                    _ => current,
                };
                break;

            default:
                return false;
        }

        return next != current;
    }

    /// <summary>是否允许派发动作：只有 <see cref="SessionState.Ready"/>。
    /// 与「一看不是 Ready 就重建」相比，这里要求运行时先把 <see cref="SessionState.Busy"/> 排队，
    /// 否则 UI 连点两下会得到两个会话、两条登录。</summary>
    public static bool CanDispatch(SessionState state) => state == SessionState.Ready;

    /// <summary>是否需要冷启动（没进程或进程已不可信）。Faulted 必须先 <see cref="SessionTrigger.Reset"/>。</summary>
    public static bool RequiresColdStart(SessionState state)
        => state is SessionState.Cold or SessionState.Faulted;

    /// <summary>是否终态。</summary>
    public static bool IsTerminal(SessionState state) => state == SessionState.Closed;

    /// <summary>
    /// 判定一次动作的结局。参数含义：<paramref name="response"/> 为收到的响应（未收到为 <c>null</c>），
    /// <paramref name="pipeClosed"/> 为管道是否已 EOF，<paramref name="exitCode"/> 为进程退出码（仍在运行传 <c>null</c>），
    /// <paramref name="closeRequested"/> 表示这是 <c>close</c> 动作的收尾。
    /// <para>
    /// 判定顺序（顺序即语义，改顺序会改变行为）：
    /// ① close 动作 → Closed（close 失败也意味着会话已终结，不值得再复用）；
    /// ② EBADSESSION → SessionExpired（worker 可能回完响应就自退，EOF 不该把它降级成崩溃，否则日志会误导排查方向）；
    /// ③ EOF / 退出码非 0 → Crashed（会话已不可用，即使刚才收到过响应）；
    /// ④ 无响应 → Crashed（调用方用法错误，按会话异常处理）；
    /// ⑤ ok → Success；
    /// ⑥ 按错误码细分 Timeout / Canceled / Failed。
    /// </para>
    /// </summary>
    public static SessionOutcome Classify(
        SessionResponse? response,
        bool pipeClosed,
        int? exitCode,
        bool closeRequested)
    {
        if (closeRequested)
        {
            return SessionOutcome.Closed;
        }

        if (response is not null && response.Code == SessionErrorCodes.BadSession)
        {
            return SessionOutcome.SessionExpired;
        }

        if (pipeClosed || (exitCode is { } code && code != 0))
        {
            return SessionOutcome.Crashed;
        }

        if (response is null)
        {
            return SessionOutcome.Crashed;
        }

        if (response.Ok)
        {
            return SessionOutcome.Success;
        }

        return response.Code switch
        {
            SessionErrorCodes.Timeout => SessionOutcome.Timeout,
            SessionErrorCodes.Canceled => SessionOutcome.Canceled,
            _ => SessionOutcome.Failed,
        };
    }

    /// <summary>
    /// 把结局映射为「是否需要丢弃会话」（下一次动作冷启动）。
    /// 崩溃与过期必须丢弃；超时/取消后 worker 已回响应，会话仍健康。
    /// </summary>
    public static bool RequiresSessionReset(SessionOutcome outcome)
        => outcome is SessionOutcome.Crashed or SessionOutcome.SessionExpired or SessionOutcome.Closed;
}
