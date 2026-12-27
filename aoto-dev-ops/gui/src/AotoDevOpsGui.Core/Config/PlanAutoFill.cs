using System.Globalization;
using ServerTools.Gui.Core;

namespace AotoDevOpsGui.Core.Config;

/// <summary>share.unc 的主机地址推导结果。</summary>
public sealed record ShareAddressChoice(string Ip, bool UsedFallback, string Reason);

/// <summary>
/// 精简模式自动推导（纯函数，不抛异常）：共享地址挑选、共享 UNC 拼接、输出目录命名、同子网判定。
/// </summary>
public static class PlanAutoFill
{
    public const string DefaultSysUser = "kylin";
    public const string DefaultShareName = "OSDEPLOY";

    private const string NoAdapterReason = "未找到可用的以太网网卡；请在高级设置手填 share.unc";

    /// <summary>按 BMC IP 与本机网卡列表挑选共享主机地址（纯函数，不抛异常）。</summary>
    public static ShareAddressChoice SelectShareAddress(string bmcIp, IReadOnlyList<NetworkAdapterInfo> adapters)
    {
        var candidates = (adapters ?? Array.Empty<NetworkAdapterInfo>())
            .Where(IsCandidate)
            .ToArray();

        if (candidates.Length == 0)
        {
            return new ShareAddressChoice(string.Empty, true, NoAdapterReason);
        }

        var matches = TryParseIpv4(bmcIp, out _)
            ? candidates.Where(a => a.PrefixLength >= 1 && IsSameSubnet(bmcIp, a.Ipv4, a.PrefixLength)).ToArray()
            : Array.Empty<NetworkAdapterInfo>();

        if (matches.Length > 0)
        {
            var pick = Order(matches).First();
            return new ShareAddressChoice(pick.Ipv4, false, string.Empty);
        }

        var fallback = Order(candidates).First();
        return new ShareAddressChoice(
            fallback.Ipv4,
            true,
            $"未找到与 BMC 同网段的以太网网卡，已回退本机地址 {fallback.Ipv4}；若 BMC 挂载失败请在高级设置手填 share.unc");
    }

    /// <summary>拼 \\ip\shareName。</summary>
    public static string BuildShareUnc(string ip, string shareName = DefaultShareName)
        => $@"\\{ip}\{shareName}";

    /// <summary>run-yyyyMMdd-HHmmss；duplicateIndex=0 时无后缀，>0 追加 "-{index+1}"。</summary>
    public static string DeriveRunFolderName(DateTime now, int duplicateIndex)
    {
        var baseName = "run-" + now.ToString("yyyyMMdd-HHmmss", CultureInfo.InvariantCulture);
        return duplicateIndex > 0 ? $"{baseName}-{duplicateIndex + 1}" : baseName;
    }

    /// <summary>同一子网判定（IPv4，按 prefixLength 掩码）。</summary>
    public static bool IsSameSubnet(string ipA, string ipB, int prefixLength)
    {
        if (prefixLength < 1 || prefixLength > 32)
        {
            return false;
        }

        if (!TryParseIpv4(ipA, out var a) || !TryParseIpv4(ipB, out var b))
        {
            return false;
        }

        var mask = prefixLength == 32 ? uint.MaxValue : ~(uint.MaxValue >> prefixLength);
        return (a & mask) == (b & mask);
    }

    private static bool IsCandidate(NetworkAdapterInfo? adapter)
        => adapter is not null
            && adapter.IsUp
            && adapter.IsEthernet
            && !adapter.IsLoopback
            && !string.IsNullOrWhiteSpace(adapter.Ipv4)
            && !adapter.Ipv4.StartsWith("169.254.", StringComparison.Ordinal)
            && adapter.PrefixLength is >= 0 and <= 32;

    /// <summary>有 Gateway 优先，再按 Name 序（Ordinal）。</summary>
    private static IEnumerable<NetworkAdapterInfo> Order(IEnumerable<NetworkAdapterInfo> adapters)
        => adapters
            .OrderByDescending(a => !string.IsNullOrWhiteSpace(a.Gateway))
            .ThenBy(a => a.Name ?? string.Empty, StringComparer.Ordinal);

    private static bool TryParseIpv4(string? text, out uint value)
    {
        value = 0;
        if (string.IsNullOrWhiteSpace(text))
        {
            return false;
        }

        var parts = text.Trim().Split('.');
        if (parts.Length != 4)
        {
            return false;
        }

        uint result = 0;
        foreach (var part in parts)
        {
            if (part.Length == 0 || part.Length > 3)
            {
                return false;
            }

            foreach (var ch in part)
            {
                if (ch < '0' || ch > '9')
                {
                    return false;
                }
            }

            var octet = int.Parse(part, NumberStyles.None, CultureInfo.InvariantCulture);
            if (octet > 255)
            {
                return false;
            }

            result = (result << 8) | (uint)octet;
        }

        value = result;
        return true;
    }
}
