namespace ServerTools.Gui.Core.Session;

/// <summary>一次「读一行」的结果：三态（成行 / 流结束 / 协议错误），而不是用异常表达正常分支。</summary>
public readonly struct SessionReadResult
{
    private SessionReadResult(bool ok, bool eof, string? line, string errorCode, string error)
    {
        Ok = ok;
        Eof = eof;
        Line = line;
        ErrorCode = errorCode;
        Error = error;
    }

    /// <summary>是否读到一条完整行。</summary>
    public bool Ok { get; }

    /// <summary>对端已关闭（EOF）；此时 <see cref="Line"/> 必为 <c>null</c>（半行不交给上层）。</summary>
    public bool Eof { get; }

    /// <summary>成行的文本（不含行尾 <c>\n</c>，可能保留尾随 <c>\r</c>，由解码器容忍）。</summary>
    public string? Line { get; }

    /// <summary>协议错误码（如 <see cref="SessionErrorCodes.LineTooLong"/>）；正常时为空串。</summary>
    public string ErrorCode { get; }

    /// <summary>协议错误说明；正常时为空串。</summary>
    public string Error { get; }

    /// <summary>成行结果。</summary>
    public static SessionReadResult Success(string line) => new(true, false, line, string.Empty, string.Empty);

    /// <summary>流结束。</summary>
    public static SessionReadResult EndOfStream() => new(false, true, null, string.Empty, string.Empty);

    /// <summary>协议错误（该行被丢弃，会话可继续）。</summary>
    public static SessionReadResult Failure(string errorCode, string error)
        => new(false, false, null, errorCode, error);
}

/// <summary>
/// 会话管道传输层（GUI 侧 = 命名管道<b>服务端</b>）。
/// 只负责「建管道 / 等连入 / 逐行读写 / 关闭」，不认识消息语义：
/// 编解码、id 匹配、错误码语义全部在 <see cref="PowerShellSession"/> 里。
/// 抽成接口是为了让会话层能在测试里用进程内的假 worker 驱动，而不必真起 powershell。
/// </summary>
public interface ISessionTransport : IDisposable
{
    /// <summary>裸管道名（不含 <c>\\.\pipe\</c> 前缀）。</summary>
    string PipeName { get; }

    /// <summary>worker 是否已连入且管道仍可用。</summary>
    bool IsConnected { get; }

    /// <summary>
    /// 等待 worker 连入，最多等 <paramref name="timeoutMs"/>；超时或取消即关闭本管道并抛
    /// <see cref="SessionTransportException"/>（不留半开的管道句柄）。
    /// </summary>
    Task WaitForConnectionAsync(int timeoutMs, CancellationToken cancellationToken);

    /// <summary>读一行（行缓冲：遇 <c>\n</c> 才成行，容忍 <c>\r\n</c>；超长行判协议错误并丢弃到行尾）。</summary>
    Task<SessionReadResult> ReadLineAsync(CancellationToken cancellationToken);

    /// <summary>写一行（自动补行尾 <c>\n</c>，UTF-8 无 BOM）。</summary>
    Task WriteLineAsync(string line, CancellationToken cancellationToken);
}

/// <summary>传输层失败：管道建不起来、握手超时、读写时对端已断开。错误码只用于写日志与上层判断。</summary>
public sealed class SessionTransportException : Exception
{
    /// <summary>构造。</summary>
    public SessionTransportException(string errorCode, string message, Exception? innerException = null)
        : base(message, innerException)
    {
        ErrorCode = errorCode;
    }

    /// <summary>失败码（见 <see cref="SessionErrorCodes"/>）。</summary>
    public string ErrorCode { get; }
}
