namespace ServerTools.Gui.Core;

/// <summary>
/// 统一发现契约解析器：融合 h3c result.json 字段名（vendor/product/serial/scheme/source）与
/// aoto 的 <c>brand/state/reason</c> 到统一模型 <see cref="DiscoverResult"/>。
/// 容错：缺字段给默认、非法/空输入返回 <c>null</c>（绝不抛出）。
/// </summary>
public static class DiscoverParser
{
    /// <summary>
    /// 解析发现输出。
    /// <paramref name="fromFile"/>=<c>true</c> 时 <paramref name="jsonOrPath"/> 为文件路径（缺失/不可读/空 → null）；
    /// 否则视为 stdout 文本（容忍前置横幅/日志行，提取末尾 JSON 对象）。
    /// 非法/空/非对象根 → null。
    /// </summary>
    public static DiscoverResult? Parse(string jsonOrPath, bool fromFile = false)
    {
        if (string.IsNullOrWhiteSpace(jsonOrPath))
        {
            return null;
        }

        string? text;
        if (fromFile)
        {
            if (!File.Exists(jsonOrPath))
            {
                return null;
            }

            try
            {
                text = File.ReadAllText(jsonOrPath);
            }
            catch (IOException)
            {
                return null;
            }
            catch (UnauthorizedAccessException)
            {
                return null;
            }
        }
        else
        {
            text = jsonOrPath;
        }

        if (string.IsNullOrWhiteSpace(text))
        {
            return null;
        }

        var parsed = JsonResultParser.TryParse<DiscoverResult>(text);
        if (parsed is null)
        {
            return null;
        }

        // null 归一：JSON 显式给 null 时回退为空/默认，避免下游 NRE。
        return new DiscoverResult
        {
            Command = parsed.Command ?? string.Empty,
            Mode = string.IsNullOrWhiteSpace(parsed.Mode) ? "scan" : parsed.Mode,
            Ranges = parsed.Ranges ?? Array.Empty<string>(),
            Candidates = parsed.Candidates ?? Array.Empty<DiscoverCandidate>(),
            Scanned = parsed.Scanned ?? Array.Empty<DiscoverScan>(),
            Leases = parsed.Leases ?? Array.Empty<DhcpLease>(),
            Network = parsed.Network,
            Summary = parsed.Summary,
        };
    }
}
