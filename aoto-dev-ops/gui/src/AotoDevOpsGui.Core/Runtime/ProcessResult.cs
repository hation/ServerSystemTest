namespace AotoDevOpsGui.Core.Runtime;

/// <summary>一次外部进程执行的结果。</summary>
public sealed record ProcessResult
{
    /// <summary>进程退出码；进程被取消/超时终止时可能为 -1 或非 0。</summary>
    public int ExitCode { get; init; }

    /// <summary>完整标准输出（UTF-8 解码，逐行累积）。</summary>
    public string StdOut { get; init; } = string.Empty;

    /// <summary>完整标准错误（UTF-8 解码，逐行累积）。</summary>
    public string StdErr { get; init; } = string.Empty;

    /// <summary>是否因超时被终止。</summary>
    public bool TimedOut { get; init; }

    /// <summary>是否因 <see cref="CancellationToken"/> 被取消。</summary>
    public bool Canceled { get; init; }

    /// <summary>从启动到结束（含被杀进程树）的耗时。</summary>
    public TimeSpan Duration { get; init; }
}
