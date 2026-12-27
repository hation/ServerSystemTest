using ServerTools.Gui.Core;

namespace AotoDevOpsGui.Core.Models;

/// <summary>
/// 把 <see cref="DiscoverResult"/> 转成结果表行：<c>scanned</c> 为空时由候选合成行（兼容旧 CLI），
/// 否则按 <c>ip+port</c> 关联候选后只保留候选行；默认勾选 H3C 与 XorcoreBMC。
/// </summary>
public static class DiscoverRowBuilder
{
    public static IReadOnlyList<DiscoverRow> Build(DiscoverResult result)
    {
        if (result is null)
        {
            throw new ArgumentNullException(nameof(result));
        }

        var candidates = result.Candidates ?? Array.Empty<DiscoverCandidate>();
        var scanned = result.Scanned ?? Array.Empty<DiscoverScan>();

        if (scanned.Count == 0)
        {
            return candidates.Select(FromCandidate).ToArray();
        }

        return scanned.Select(scan =>
        {
            var candidate = candidates.FirstOrDefault(
                c => c.Ip == scan.Ip && c.Port == scan.Port);

            return FromScan(scan, candidate);
        }).Where(row => row.IsCandidate).ToArray();
    }

    private static DiscoverRow FromCandidate(DiscoverCandidate candidate)
        => new()
        {
            Target = $"{candidate.Ip}:{candidate.Port}",
            Ip = candidate.Ip,
            Port = candidate.Port,
            Brand = candidate.Brand,
            Base = candidate.Base,
            Source = candidate.Source,
            State = "open",
            Reason = string.Empty,
            StatusText = MapStatus("open"),
            IsCandidate = true,
            CanSelect = true,
            IsSelected = IsAutoSelectedBrand(candidate.Brand),
        };

    private static DiscoverRow FromScan(DiscoverScan scan, DiscoverCandidate? candidate)
        => new()
        {
            Target = string.IsNullOrEmpty(scan.Target) ? $"{scan.Ip}:{scan.Port}" : scan.Target,
            Ip = candidate?.Ip ?? scan.Ip,
            Port = candidate?.Port ?? scan.Port,
            Brand = candidate?.Brand ?? scan.Brand,
            Base = candidate?.Base ?? string.Empty,
            Source = candidate?.Source ?? string.Empty,
            State = scan.State,
            Reason = scan.Reason,
            StatusText = MapStatus(scan.State),
            IsCandidate = candidate is not null,
            CanSelect = candidate is not null,
            IsSelected = candidate is not null && IsAutoSelectedBrand(candidate.Brand),
        };

    private static string MapStatus(string state)
        => state.Trim().ToLowerInvariant() switch
        {
            "open" => "开放",
            "closed" => "关闭",
            "filtered" => "已过滤",
            _ => "异常",
        };

    /// <summary>可默认勾选的品牌：H3C 与中科可控（XorcoreBMC）。</summary>
    private static bool IsAutoSelectedBrand(string brand)
        => string.Equals(brand, "H3C", StringComparison.OrdinalIgnoreCase)
            || string.Equals(brand, "XorcoreBMC", StringComparison.OrdinalIgnoreCase);
}
