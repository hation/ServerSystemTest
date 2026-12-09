using AotoDevOpsGui.Core.Logging;

namespace AotoDevOpsGui.Core.Cli;

/// <summary>参数校验失败：路径为空、并发数非法等，调用方应提示用户修正后重试。</summary>
public sealed class CliValidationException : Exception
{
    public CliValidationException(string message)
        : base(message)
    {
    }
}

/// <summary>
/// CLI 以退出码 2 结束（参数/计划/环境等可修正错误），消息中只包含命令名、退出码与脱敏后的 stderr。
/// </summary>
public sealed class CliCommandException : Exception
{
    private const int StdErrPreviewLimit = 2048;

    public CliCommandException(string command, int exitCode, string? stdErr)
        : base(BuildMessage(command, exitCode, stdErr))
    {
        Command = command;
        ExitCode = exitCode;
        StdErr = LogRedactor.Redact(stdErr ?? string.Empty);
    }

    /// <summary>CLI 子命令，例如 <c>install</c>。</summary>
    public string Command { get; }

    /// <summary>CLI 原始退出码。</summary>
    public int ExitCode { get; }

    /// <summary>CLI 标准错误（已脱敏，口令替换为 <c>***</c>）。</summary>
    public string StdErr { get; }

    private static string BuildMessage(string command, int exitCode, string? stdErr)
    {
        // stderr 可能回显用户输入的口令，进入异常消息前必须脱敏。
        var detail = string.IsNullOrWhiteSpace(stdErr)
            ? "(无 stderr)"
            : LogRedactor.Redact(stdErr).Trim();

        if (detail.Length > StdErrPreviewLimit)
        {
            detail = detail[..StdErrPreviewLimit] + "...";
        }

        return $"CLI 命令 '{command}' 失败（退出码 {exitCode}）：{detail}";
    }
}
