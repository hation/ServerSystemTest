namespace ServerTools.Gui.Core.Session;

/// <summary>一行文本被判定成的种类。</summary>
public enum SessionLineKind
{
    /// <summary>无法解析（非法 JSON、缺 id、未知 type 等），只丢这一行。</summary>
    Unparsable = 0,

    /// <summary>响应：含 <c>ok</c> 字段。</summary>
    Response = 1,

    /// <summary>进度事件：含 <c>type</c> 字段。</summary>
    Progress = 2,
}

/// <summary>
/// 单行路由结果。<see cref="SessionLineKind"/> 为 <see cref="SessionLineKind.Response"/> 时
/// <see cref="Response"/> 非空，为 <see cref="SessionLineKind.Progress"/> 时 <see cref="Progress"/> 非空。
/// </summary>
public readonly struct SessionLineRoute
{
    private SessionLineRoute(
        SessionLineKind kind, SessionResponse? response, SessionProgressEvent? progress, string errorCode, string error)
    {
        Kind = kind;
        Response = response;
        Progress = progress;
        ErrorCode = errorCode;
        Error = error;
    }

    /// <summary>判定结果。</summary>
    public SessionLineKind Kind { get; }

    /// <summary>响应体（仅 <see cref="SessionLineKind.Response"/>）。</summary>
    public SessionResponse? Response { get; }

    /// <summary>进度事件体（仅 <see cref="SessionLineKind.Progress"/>）。</summary>
    public SessionProgressEvent? Progress { get; }

    /// <summary>无法解析时的失败码（见 <see cref="SessionErrorCodes"/>）；成功时为空串。</summary>
    public string ErrorCode { get; }

    /// <summary>无法解析时的中文说明；成功时为空串。</summary>
    public string Error { get; }

    internal static SessionLineRoute ForResponse(SessionResponse response)
        => new(SessionLineKind.Response, response, null, string.Empty, string.Empty);

    internal static SessionLineRoute ForProgress(SessionProgressEvent progress)
        => new(SessionLineKind.Progress, null, progress, string.Empty, string.Empty);

    internal static SessionLineRoute Unparsable(string errorCode, string error)
        => new(SessionLineKind.Unparsable, null, null, errorCode, error);
}

/// <summary>
/// 把管道上的一行文本分类成「响应 / 进度事件 / 无法解析」，交给上层决定如何处理。
/// 这里<b>只做分类</b>：不做 id 匹配、不做错误码语义判断、不碰会话状态——
/// 那些属于 <see cref="PowerShellSession"/>，混进来会让「一行非法 JSON 该不该断会话」这类判断散落两处。
/// </summary>
public static class SessionLineRouter
{
    /// <summary>解码并分类一行；永不抛异常（非法行返回 <see cref="SessionLineKind.Unparsable"/>）。</summary>
    public static SessionLineRoute Route(string? line)
    {
        var decoded = SessionJsonLines.TryDecode(line);
        if (!decoded.Ok || decoded.Message is null)
        {
            return SessionLineRoute.Unparsable(decoded.ErrorCode, decoded.Error);
        }

        return decoded.Message.Kind switch
        {
            SessionMessageKind.Response when decoded.Message.Response is not null
                => SessionLineRoute.ForResponse(decoded.Message.Response),
            SessionMessageKind.Progress when decoded.Message.Progress is not null
                => SessionLineRoute.ForProgress(decoded.Message.Progress),
            // GUI 侧不应收到「请求」：那是自己发出去的方向，收到就当非法行丢弃（可能是对端回显写错）
            _ => SessionLineRoute.Unparsable(
                SessionErrorCodes.BadKind,
                $"GUI 侧不应收到 {decoded.Message.Kind} 消息（只允许响应或进度事件）。"),
        };
    }
}
