namespace ServerTools.Gui.Core;

/// <summary>
/// HDM 地址归一化：地址栏 / 地址记忆 / 脚本参数只保留裸地址 <c>host[:port]</c>，
/// 去掉 <c>http://</c>/<c>https://</c> 前缀与尾斜杠、去空白、统一小写。
/// 语义与脚本 <c>Get-NormalizedHost</c> 一致（<c>H3CFruGui.Core.FruArgsBuilder.NormalizeHost/NormalizeHosts</c> 已委托本类）。
/// </summary>
public static class HostNormalizer
{
    /// <summary>规范化单个地址：去首尾空白、去 <c>http(s)://</c> 前缀（忽略大小写）、去尾斜杠、小写。</summary>
    public static string Normalize(string? address)
    {
        var s = (address ?? string.Empty).Trim();
        if (s.StartsWith("https://", StringComparison.OrdinalIgnoreCase)) { s = s["https://".Length..]; }
        else if (s.StartsWith("http://", StringComparison.OrdinalIgnoreCase)) { s = s["http://".Length..]; }
        return s.TrimEnd('/').ToLowerInvariant();
    }

    /// <summary>批量规范化（地址记忆列表用）：逐项 <see cref="Normalize"/>，丢弃空串，
    /// 按 <see cref="StringComparer.OrdinalIgnoreCase"/> 去重并保持首次出现顺序。</summary>
    public static IReadOnlyList<string> NormalizeAll(IEnumerable<string>? hosts)
    {
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var result = new List<string>();
        foreach (var raw in hosts ?? Array.Empty<string>())
        {
            var host = Normalize(raw);
            if (host.Length == 0) { continue; }
            if (seen.Add(host)) { result.Add(host); }
        }
        return result;
    }
}
