namespace AotoDevOpsGui.Core.Runtime;

/// <summary><see cref="ProcessRunner"/> 的可选执行参数。</summary>
public sealed class ProcessRunnerOptions
{
    /// <summary>工作目录；为空时继承当前进程目录。</summary>
    public string? WorkingDirectory { get; set; }

    /// <summary>追加到子进程环境变量（覆盖同名变量）。</summary>
    public IDictionary<string, string>? Environment { get; set; }

    /// <summary>超时时间；为 <c>null</c> 表示不设超时（长安装由 CLI 参数控制）。</summary>
    public TimeSpan? Timeout { get; set; }

    /// <summary>标准输出逐行回调。</summary>
    public Action<string>? OnStdOut { get; set; }

    /// <summary>标准错误逐行回调。</summary>
    public Action<string>? OnStdErr { get; set; }
}
