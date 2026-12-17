using System.Globalization;

namespace ServerTools.Gui.Core;

/// <summary>
/// 把 <see cref="DhcpDiscoverRequest"/> 拼成 <c>Invoke-HdmDhcpDiscovery.ps1</c> 的参数列表。
/// 返回扁平 token 列表：每个开关与每个取值各占一个元素；
/// 路径参数一律经 <see cref="Path.GetFullPath(string)"/> 归一为绝对路径（提权后工作目录会变化）；
/// <c>-ServerIp</c>/<c>-ReservationsFile</c> 为空时不传；
/// 多值参数以「单 token 逗号分隔」传递（PS5.1 <c>-File</c> 绑定限制，脚本内部 <c>-split ','</c> 展开）：
/// <c>-ClientKeywords</c> 为过滤后关键字的 <c>string.Join(",", ...)</c>；
/// <c>-Reservations</c> 为各条 <c>"MAC=IP"</c>（MAC 归一大写冒号）的 <c>string.Join(",", ...)</c>；
/// <c>-KeepListening</c> 仅在 <see cref="DhcpDiscoverRequest.KeepListening"/> 为真时加入。
/// 口令不随命令行传递（走环境变量由脚本读取）。
/// </summary>
public static class DhcpArgsBuilder
{
    public static IReadOnlyList<string> Build(
        DhcpDiscoverRequest request, string outDir, string stopFile, string statePath,
        string? reservationsFile, string libDir)
    {
        var args = new List<string>
        {
            "-InterfaceIndex", request.InterfaceIndex.ToString(CultureInfo.InvariantCulture),
        };

        if (!string.IsNullOrWhiteSpace(request.InterfaceAlias))
        {
            args.Add("-InterfaceAlias");
            args.Add(request.InterfaceAlias);
        }

        if (!string.IsNullOrWhiteSpace(request.ServerIp))
        {
            args.Add("-ServerIp");
            args.Add(request.ServerIp);
        }

        args.Add("-PoolStart");
        args.Add(request.PoolStart);
        args.Add("-PoolEnd");
        args.Add(request.PoolEnd);
        args.Add("-PrefixLength");
        args.Add(request.PrefixLength.ToString(CultureInfo.InvariantCulture));
        args.Add("-TimeoutSec");
        args.Add(request.TimeoutSec.ToString(CultureInfo.InvariantCulture));

        if (request.KeepListening)
        {
            args.Add("-KeepListening");
        }

        if (!string.IsNullOrWhiteSpace(request.User))
        {
            args.Add("-User");
            args.Add(request.User);
        }

        if (request.ClientKeywords is { Count: > 0 })
        {
            var keywords = request.ClientKeywords
                .Where(keyword => !string.IsNullOrWhiteSpace(keyword))
                .Select(keyword => keyword.Trim())
                .ToArray();
            if (keywords.Length > 0)
            {
                args.Add("-ClientKeywords");
                args.Add(string.Join(",", keywords));
            }
        }

        if (request.Reservations is { Count: > 0 })
        {
            var pairs = request.Reservations
                .Select(reservation => $"{NormalizeMac(reservation.Mac)}={reservation.Ip}")
                .ToArray();
            args.Add("-Reservations");
            args.Add(string.Join(",", pairs));
        }

        if (!string.IsNullOrWhiteSpace(reservationsFile))
        {
            args.Add("-ReservationsFile");
            args.Add(Path.GetFullPath(reservationsFile));
        }

        args.Add("-StopFile");
        args.Add(Path.GetFullPath(stopFile));
        args.Add("-StatePath");
        args.Add(Path.GetFullPath(statePath));
        args.Add("-Json");
        args.Add("-OutDir");
        args.Add(Path.GetFullPath(outDir));
        args.Add("-LibDir");
        args.Add(Path.GetFullPath(libDir));

        return args;
    }

    /// <summary>MAC 归一化：分隔符 <c>-</c> → <c>:</c>，并转为大写（与脚本 <c>ConvertTo-HdmMacCanonical</c> 一致）。</summary>
    private static string NormalizeMac(string mac) => (mac ?? string.Empty).Replace('-', ':').ToUpperInvariant();
}
