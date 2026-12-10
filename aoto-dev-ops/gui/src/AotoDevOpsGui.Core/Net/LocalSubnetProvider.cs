using System.Diagnostics;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;

namespace AotoDevOpsGui.Core.Net;

/// <summary>
/// 枚举本机物理网卡的 IPv4 地址并归一到 /24，供发现页回填扫描范围。
/// 虚拟适配器（Hyper-V/VMware/VirtualBox/WSL/Bluetooth 等）不参与；无网卡时返回空列表而不抛异常。
/// </summary>
public static class LocalSubnetProvider
{
    private static readonly string[] VirtualAdapterMarkers =
    {
        "Hyper-V",
        "VMware",
        "VirtualBox",
        "WSL",
        "vEthernet",
        "Loopback",
        "Bluetooth",
    };

    public static IReadOnlyList<string> GetLocalSubnets()
    {
        var subnets = new List<string>();

        try
        {
            foreach (var nic in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (nic.OperationalStatus != OperationalStatus.Up
                    || nic.NetworkInterfaceType == NetworkInterfaceType.Loopback
                    || IsVirtualAdapter(nic.Name)
                    || IsVirtualAdapter(nic.Description))
                {
                    continue;
                }

                foreach (var unicast in nic.GetIPProperties().UnicastAddresses)
                {
                    var address = unicast.Address;
                    if (address.AddressFamily != AddressFamily.InterNetwork || IPAddress.IsLoopback(address))
                    {
                        continue;
                    }

                    var subnet = ToSlash24(address);
                    if (!subnets.Contains(subnet, StringComparer.Ordinal))
                    {
                        subnets.Add(subnet);
                    }
                }
            }
        }
        catch (Exception ex)
        {
            Debug.WriteLine($"枚举本机网段失败，按空列表处理：{ex.Message}");
            return Array.Empty<string>();
        }

        return subnets;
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
