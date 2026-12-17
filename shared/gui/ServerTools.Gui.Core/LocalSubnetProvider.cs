using System.Diagnostics;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;

namespace ServerTools.Gui.Core;

/// <summary>
/// 枚举本机网卡的 IPv4 地址并归一到 /24，供发现页回填扫描范围。
/// 行为对齐 H3C-Redfish-Lib.ps1 的 Get-HdmDiscoverySubnets：
/// 排除回环(127.*)/APIPA(169.254.*)与虚拟网卡，按 /24 去重；
/// 无 IPv4 默认网关的网段（直连 BMC 的典型特征）排在前面，有网关的排后面。
/// 此外按需求进一步排除无线网卡（Wireless80211）。
/// 说明：PowerShell 版按 Get-NetIPAddress 的 AddressState=Preferred 过滤，
/// .NET 的 NetworkInterface 无等价属性，故此处以"网卡 OperationalStatus == Up 且存在 IPv4 单播地址"
/// 作为近似替代（避免纳入断连网卡的残留地址）；任何异常都返回空列表而非抛出。
/// </summary>
public static class LocalSubnetProvider
{
    private static readonly string[] VirtualAdapterMarkers =
    {
        "Hyper-V",
        "VMware",
        "VirtualBox",
        "WSL",
        "Bluetooth",
        "Loopback",
    };

    public static IReadOnlyList<string> GetLocalSubnets()
    {
        var candidates = new List<(string Subnet, bool HasGateway)>();

        try
        {
            foreach (var nic in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (nic.OperationalStatus != OperationalStatus.Up)
                {
                    continue;
                }

                if (nic.NetworkInterfaceType == NetworkInterfaceType.Wireless80211)
                {
                    continue;
                }

                if (IsVirtualAdapter(nic.Name) || IsVirtualAdapter(nic.Description))
                {
                    continue;
                }

                try
                {
                    var props = nic.GetIPProperties();
                    var hasGateway = HasIpv4Gateway(props);

                    foreach (var address in props.UnicastAddresses)
                    {
                        if (address.Address.AddressFamily != AddressFamily.InterNetwork
                            || IPAddress.IsLoopback(address.Address)
                            || IsApipa(address.Address))
                        {
                            continue;
                        }

                        candidates.Add((ToSlash24(address.Address), hasGateway));
                    }
                }
                catch
                {
                    // 单块网卡属性读取失败：跳过该网卡，不影响其余网卡。
                }
            }
        }
        catch (Exception ex)
        {
            Debug.WriteLine($"枚举本机网段失败，按空列表处理：{ex.Message}");
            return Array.Empty<string>();
        }

        return OrderPreferringNoGateway(candidates);
    }

    /// <summary>按"无网关优先"对候选网段去重并排序（纯函数，便于测试）。</summary>
    public static IReadOnlyList<string> OrderPreferringNoGateway(
        IEnumerable<(string Subnet, bool HasGateway)> candidates)
    {
        var preferred = new List<string>();
        var fallback = new List<string>();
        var seen = new HashSet<string>(StringComparer.Ordinal);

        foreach (var (subnet, hasGateway) in candidates)
        {
            if (string.IsNullOrWhiteSpace(subnet) || !seen.Add(subnet))
            {
                continue;
            }

            (hasGateway ? fallback : preferred).Add(subnet);
        }

        preferred.AddRange(fallback);
        return preferred;
    }

    private static bool HasIpv4Gateway(IPInterfaceProperties props)
    {
        foreach (var gateway in props.GatewayAddresses)
        {
            if (gateway.Address.AddressFamily == AddressFamily.InterNetwork)
            {
                return true;
            }
        }

        return false;
    }

    private static bool IsApipa(IPAddress address)
    {
        var bytes = address.GetAddressBytes();
        return bytes.Length == 4 && bytes[0] == 169 && bytes[1] == 254;
    }

    public static bool IsVirtualAdapter(string name)
    {
        if (string.IsNullOrWhiteSpace(name))
        {
            return false;
        }

        return VirtualAdapterMarkers.Any(
            marker => name.Contains(marker, StringComparison.OrdinalIgnoreCase));
    }

    public static string ToSlash24(IPAddress address)
    {
        var bytes = address.GetAddressBytes();
        return $"{bytes[0]}.{bytes[1]}.{bytes[2]}.0/24";
    }
}
