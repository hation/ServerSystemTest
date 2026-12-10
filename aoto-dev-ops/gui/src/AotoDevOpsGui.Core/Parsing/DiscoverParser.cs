using AotoDevOpsGui.Core.Models;

namespace AotoDevOpsGui.Core.Parsing;

/// <summary>
/// 解析 <c>discover -Json</c> 输出。新契约带 <c>scanned</c>/<c>ranges</c>/<c>summary</c>；
/// 旧输出只有 <c>candidates</c> 时仍可用，缺失的列表归一为空。
/// </summary>
public static class DiscoverParser
{
    public static DiscoverResult Parse(string? stdout)
    {
        var parsed = JsonResultParser.Parse<DiscoverResult>(stdout);

        return new DiscoverResult
        {
            Candidates = parsed.Candidates ?? Array.Empty<DiscoverCandidate>(),
            Scanned = parsed.Scanned ?? Array.Empty<DiscoverScan>(),
            Ranges = parsed.Ranges ?? Array.Empty<string>(),
            Summary = parsed.Summary,
        };
    }
}
