namespace ServerTools.Gui.Core;

/// <summary>把脚本发现结果 JSON 解析为 <see cref="DhcpDiscoverOutcome"/>（内部复用 <see cref="DiscoverParser"/>）。</summary>
public static class DhcpOutcomeParser
{
    /// <summary>
    /// 解析发现结果：<paramref name="resultJson"/> 为脚本 stdout 的结果契约 JSON。
    /// 空/非法输入或解析失败 → <c>null</c>（不抛）；成功时保留 <c>leases</c>/<c>network</c> 与状态文件路径。
    /// </summary>
    public static DhcpDiscoverOutcome? Parse(string? resultJson, string statePath)
    {
        var result = DiscoverParser.Parse(resultJson ?? string.Empty);
        if (result is null)
        {
            return null;
        }

        return new DhcpDiscoverOutcome(
            result,
            result.Leases ?? Array.Empty<DhcpLease>(),
            result.Network ?? new DhcpNetworkInfo(),
            statePath);
    }
}
