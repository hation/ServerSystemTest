using ServerTools.Gui.Core;

namespace AotoDevOpsGui.Core.Parsing;

/// <summary>批量变更（bios-apply / fru-set）命令的汇总结果。</summary>
public sealed record BatchApplyResult(
    string Command,
    string Kind,
    int Total,
    int Ok,
    int Failed,
    IReadOnlyList<BatchHostResult> Results);

/// <summary>把 bios-apply / fru-set 的 <c>-Json</c> 输出解析为 <see cref="BatchApplyResult"/>。</summary>
public static class BatchApplyParser
{
    /// <summary>解析 CLI 输出；失败时抛出 <see cref="CliResultParseException"/>。</summary>
    public static BatchApplyResult Parse(string? stdout)
        => JsonResultParser.Parse<BatchApplyResult>(stdout);
}
