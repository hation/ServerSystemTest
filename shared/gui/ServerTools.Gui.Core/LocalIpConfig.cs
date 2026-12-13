using System.Globalization;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;

namespace ServerTools.Gui.Core;

/// <summary>本机 IP 配置模式：静态地址 / DHCP 自动获取。</summary>
public enum LocalIpMode
{
    Static,
    Dhcp,
}

/// <summary>本机网卡快照（供「设置本机IP」弹窗展示与默认网卡选择）；全部字段只读。</summary>
public sealed record NetworkAdapterInfo(
    string Id, string Name, string Description, string MacAddress, string StatusText,
    bool IsUp, bool IsLoopback, bool IsDhcpEnabled, string Ipv4, int PrefixLength, string Gateway)
{
    /// <summary>是否为以太网（有线物理）网卡：排除无线/回环/隧道与虚拟网卡。</summary>
    public bool IsEthernet { get; init; }
}

/// <summary>应用本机 IP 的请求：目标网卡 + 模式 + 静态参数（<see cref="LocalIpMode.Dhcp"/> 时静态参数被忽略）。</summary>
public sealed record LocalIpRequest(
    string AdapterId, string AdapterName, LocalIpMode Mode, string Ip, int PrefixLength, string Gateway);

/// <summary>应用结果：<see cref="Success"/> 为 true 表示所有 netsh 命令退出码为 0。</summary>
public sealed record LocalIpApplyResult(bool Success, string Message, IReadOnlyList<string> Outputs);

/// <summary>
/// 本机 IP 配置核心逻辑（纯逻辑，无 UI 依赖）：
/// <list type="bullet">
/// <item>读取本机网卡（<see cref="System.Net.NetworkInformation"/>），单网卡异常跳过，绝不抛；</item>
/// <item>输入校验（IPv4/前缀/网关同网段）与前缀↔掩码换算；</item>
/// <item>生成 netsh 命令与 PowerShell 5.1 提权脚本（单引号安全转义）；</item>
/// <item>解析提权执行结果 JSON；</item>
/// <item>按 HDM 地址/品牌默认 BMC 网段挑选默认网卡。</item>
/// </list>
/// </summary>
public static class LocalIpConfig
{
    /// <summary>各品牌 BMC/HDM 默认可达网段的常见管理 IP，用于默认网卡选择。</summary>
    public static IReadOnlyList<string> KnownBmcIps { get; } = new[]
    {
        "192.168.1.2",
        "192.168.0.120",
        "192.168.1.100",
        "192.168.0.100",
        "192.168.2.100",
        "192.168.2.101",
        "192.168.70.125",
    };

    // ────────────────────────────── 网卡读取 ──────────────────────────────

    /// <summary>读取本机所有网卡；单块网卡读取失败仅跳过，整体绝不抛。</summary>
    public static IReadOnlyList<NetworkAdapterInfo> ReadAdapters()
    {
        var list = new List<NetworkAdapterInfo>();
        NetworkInterface[] all;
        try { all = NetworkInterface.GetAllNetworkInterfaces(); }
        catch { return list; }

        foreach (var nic in all)
        {
            try { list.Add(ReadAdapter(nic)); }
            catch { /* 单网卡异常跳过，不影响其余网卡 */ }
        }
        return list;
    }

    private static NetworkAdapterInfo ReadAdapter(NetworkInterface nic)
    {
        var ipv4 = "";
        var prefix = 0;
        var gateway = "";
        try
        {
            var props = nic.GetIPProperties();
            foreach (var unicast in props.UnicastAddresses)
            {
                if (unicast.Address.AddressFamily != AddressFamily.InterNetwork) { continue; }
                ipv4 = unicast.Address.ToString();
                var computed = MaskToPrefix(unicast.IPv4Mask.ToString());
                prefix = computed < 0 ? 0 : computed;
                break;
            }
            foreach (var gw in props.GatewayAddresses)
            {
                if (gw.Address.AddressFamily != AddressFamily.InterNetwork) { continue; }
                gateway = gw.Address.ToString();
                break;
            }
        }
        catch (NetworkInformationException) { /* 网卡被拔出/禁用时可能抛，保留默认值 */ }

        var isDhcpEnabled = false;
        try
        {
            if (OperatingSystem.IsWindows())
            {
                var v4 = nic.GetIPProperties().GetIPv4Properties();
                if (v4 != null) { isDhcpEnabled = v4.IsDhcpEnabled; }
            }
        }
        catch { /* 部分虚拟网卡不支持 IPv4 属性，忽略 */ }

        return new NetworkAdapterInfo(
            nic.Id,
            nic.Name,
            nic.Description,
            nic.GetPhysicalAddress().ToString(),
            StatusTextOf(nic.OperationalStatus),
            nic.OperationalStatus == OperationalStatus.Up,
            nic.NetworkInterfaceType == NetworkInterfaceType.Loopback || ipv4.StartsWith("127.", StringComparison.Ordinal),
            isDhcpEnabled,
            ipv4,
            prefix,
            gateway)
        {
            IsEthernet = IsEthernetAdapter(nic),
        };
    }

    /// <summary>
    /// 虚拟/软件网卡标记（大小写不敏感 <c>Contains</c>）：连接名或描述命中任一标记即不视为有线物理网卡。
    /// 本类自带一份，避免依赖其它组件的标记表（各自演进而导致的漂移）。
    /// 说明：<c>Virtual</c> 已覆盖绝大多数 "Virtual ..." 命名的虚拟卡（如 AnyConnect 的
    /// "Virtual Miniport Adapter"、Palo Alto 的 "PANGP Virtual Ethernet Adapter"、VirtualBox 等），
    /// 其余条目为便于阅读与现场排障而显式保留。
    /// </summary>
    private static readonly string[] VirtualAdapterMarkers =
    {
        "Hyper-V",
        "vEthernet",
        "VMware",
        "VirtualBox",
        "Virtual",
        "WSL",
        "Loopback",
        "Bluetooth",
        "TAP-",
        "Tunnel",
        "VPN",
        "WireGuard",
        "Tailscale",
        "ZeroTier",
        "Wi-Fi Direct",
        "Multiplexor",
        "AnyConnect",
        "PANGP",
        "Pulse Secure",
        "Juniper",
        "虚拟",
    };

    /// <summary>网卡类型判定：只认 <see cref="NetworkInterfaceType.Ethernet"/> 与 <see cref="NetworkInterfaceType.GigabitEthernet"/>。</summary>
    internal static bool IsEthernetType(NetworkInterfaceType type)
        => type == NetworkInterfaceType.Ethernet || type == NetworkInterfaceType.GigabitEthernet;

    /// <summary>
    /// 网卡名称/描述判定：连接名与描述都不命中虚拟网卡标记时才视为有线物理网卡（纯函数，便于单测）。
    /// <paramref name="name"/> 与 <paramref name="description"/> 均为空（或空白）时视为无法判断，按非虚拟处理（返回 true）。
    /// </summary>
    internal static bool IsEthernetName(string? name, string? description)
        => !IsVirtualAdapterName(name) && !IsVirtualAdapterName(description);

    /// <summary>连接名/描述是否命中虚拟网卡标记（大小写不敏感 <c>Contains</c>）；空值视为不命中。</summary>
    internal static bool IsVirtualAdapterName(string? name)
        => !string.IsNullOrWhiteSpace(name)
           && VirtualAdapterMarkers.Any(marker => name!.Contains(marker, StringComparison.OrdinalIgnoreCase));

    /// <summary>是否为以太网（有线物理）网卡：仅 Ethernet/GigabitEthernet 且名称与描述都不匹配虚拟网卡标记。</summary>
    internal static bool IsEthernetAdapter(NetworkInterface? nic)
        => nic != null
           && IsEthernetType(nic.NetworkInterfaceType)
           && IsEthernetName(nic.Name, nic.Description);

    /// <summary>运行状态中文文案。</summary>
    private static string StatusTextOf(OperationalStatus status) => status switch
    {
        OperationalStatus.Up => "已连接",
        OperationalStatus.Down => "未连接",
        OperationalStatus.Testing => "正在检测",
        OperationalStatus.Dormant => "休眠",
        OperationalStatus.NotPresent => "不存在",
        OperationalStatus.LowerLayerDown => "底层断开",
        OperationalStatus.Unknown => "未知",
        _ => status.ToString(),
    };

    /// <summary>按 <see cref="NetworkAdapterInfo.Id"/> 查找网卡（忽略大小写）。</summary>
    public static NetworkAdapterInfo? FindAdapter(IReadOnlyList<NetworkAdapterInfo> adapters, string id)
        => adapters.FirstOrDefault(a => string.Equals(a.Id, id, StringComparison.OrdinalIgnoreCase));

    // ──────────────────────────── IPv4/掩码工具 ────────────────────────────

    /// <summary>解析点分十进制 IPv4 为 32 位整数；只接受严格四段、每段 0-255，不接受简写/非法字符。</summary>
    public static bool TryParseIpv4(string text, out uint value)
    {
        value = 0;
        if (string.IsNullOrWhiteSpace(text)) { return false; }

        var parts = text.Trim().Split('.');
        if (parts.Length != 4) { return false; }

        var result = 0u;
        foreach (var part in parts)
        {
            if (!byte.TryParse(part, NumberStyles.None, CultureInfo.InvariantCulture, out var octet)) { return false; }
            result = (result << 8) | octet;
        }
        value = result;
        return true;
    }

    /// <summary>点分掩码转前缀长度；非法掩码（非连续 1）返回 -1。</summary>
    public static int MaskToPrefix(string mask)
    {
        if (!TryParseIpv4(mask, out var value)) { return -1; }

        var prefix = 0;
        var sawZero = false;
        for (var bit = 31; bit >= 0; bit--)
        {
            if (((value >> bit) & 1) == 1)
            {
                if (sawZero) { return -1; }
                prefix++;
            }
            else
            {
                sawZero = true;
            }
        }
        return prefix;
    }

    /// <summary>前缀长度转点分掩码；越界按 0/32 截断。</summary>
    public static string PrefixToMask(int prefix)
    {
        if (prefix <= 0) { return "0.0.0.0"; }
        if (prefix >= 32) { return "255.255.255.255"; }
        return FormatIpv4(0xFFFFFFFFu << (32 - prefix));
    }

    private static string FormatIpv4(uint value)
        => $"{(value >> 24) & 0xFF}.{(value >> 16) & 0xFF}.{(value >> 8) & 0xFF}.{value & 0xFF}";

    // ─────────────────────────────── 输入校验 ───────────────────────────────

    /// <summary>校验请求：通过返回 null，否则返回中文错误文案。</summary>
    public static string? Validate(LocalIpRequest request)
    {
        if (request == null) { return "请求不能为空"; }
        if (string.IsNullOrWhiteSpace(request.AdapterName)) { return "请选择要设置的网卡"; }
        if (request.Mode == LocalIpMode.Dhcp) { return null; } // DHCP 忽略 IP/掩码/网关

        if (!TryParseIpv4(request.Ip, out var ip)) { return "IP 地址格式不正确"; }
        if (ip == 0) { return "IP 地址不能为 0.0.0.0"; }
        if ((ip & 0xFF000000u) == 0x7F000000u) { return "IP 地址不能是回环地址（127.x.x.x）"; }
        if (ip == 0xFFFFFFFFu) { return "IP 地址不能是广播地址 255.255.255.255"; }
        if ((ip & 0xFF000000u) >= 0xE0000000u) { return "IP 地址不能是多播或保留地址（224.0.0.0 及以上）"; }

        if (request.PrefixLength < 1 || request.PrefixLength > 30)
        {
            return "子网前缀长度必须在 1-30 之间（不支持 /31、/32）";
        }

        if (!string.IsNullOrWhiteSpace(request.Gateway))
        {
            if (!TryParseIpv4(request.Gateway, out var gateway)) { return "网关地址格式不正确"; }
            if (!SameSubnet(ip, gateway, request.PrefixLength)) { return "网关必须与本机 IP 位于同网段"; }
        }

        return null;
    }

    private static bool SameSubnet(uint a, uint b, int prefix)
    {
        if (prefix < 0 || prefix > 32) { return false; }
        var mask = prefix == 0 ? 0u : 0xFFFFFFFFu << (32 - prefix);
        return (a & mask) == (b & mask);
    }

    // ────────────────────────────── 默认网卡选择 ──────────────────────────────

    /// <summary>
    /// 选择默认网卡：优先与 <paramref name="hdmHost"/> 同网段（按网卡前缀计算）；
    /// 其次与任一 <see cref="KnownBmcIps"/> 同网段；再次第一块已连接/有 IPv4/非回环网卡；最后第一块非回环网卡。
    /// </summary>
    public static string? SelectDefaultAdapterId(IReadOnlyList<NetworkAdapterInfo> adapters, string hdmHost)
    {
        if (adapters == null || adapters.Count == 0) { return null; }

        if (TryParseIpv4(hdmHost, out var hdm))
        {
            foreach (var adapter in adapters)
            {
                if (adapter.IsLoopback || !TryParseIpv4(adapter.Ipv4, out var ip)) { continue; }
                if (SameSubnet(ip, hdm, UsablePrefix(adapter.PrefixLength))) { return adapter.Id; }
            }
        }

        foreach (var adapter in adapters)
        {
            if (adapter.IsLoopback || !TryParseIpv4(adapter.Ipv4, out var ip)) { continue; }
            foreach (var known in KnownBmcIps)
            {
                if (TryParseIpv4(known, out var bmc) && SameSubnet(ip, bmc, UsablePrefix(adapter.PrefixLength)))
                {
                    return adapter.Id;
                }
            }
        }

        foreach (var adapter in adapters)
        {
            if (adapter.IsUp && !adapter.IsLoopback && !string.IsNullOrEmpty(adapter.Ipv4)) { return adapter.Id; }
        }

        foreach (var adapter in adapters)
        {
            if (!adapter.IsLoopback) { return adapter.Id; }
        }

        return null;
    }

    private static int UsablePrefix(int prefix) => prefix is >= 1 and <= 32 ? prefix : 24;

    // ────────────────────────────── netsh 命令 ──────────────────────────────

    /// <summary>生成 netsh 命令（静态：<c>set address name="X" static ip mask gateway</c>；DHCP：<c>set address name="X" dhcp</c>）。</summary>
    public static IReadOnlyList<string> BuildNetshCommands(LocalIpRequest request)
        => BuildNetshArgumentList(request).Select(args => "netsh " + string.Join(" ", args)).ToList();

    /// <summary>把命令拆成 netsh 参数数组（适配器名保持 <c>name="X"</c> 单参数形式，避免空格被拆开）。</summary>
    private static IReadOnlyList<string[]> BuildNetshArgumentList(LocalIpRequest request)
    {
        var name = request.AdapterName ?? "";
        var nameArg = "name=\"" + name + "\"";

        if (request.Mode == LocalIpMode.Dhcp)
        {
            return new[] { new[] { "interface", "ipv4", "set", "address", nameArg, "dhcp" } };
        }

        var args = new List<string>
        {
            "interface", "ipv4", "set", "address", nameArg,
            "static", request.Ip, PrefixToMask(request.PrefixLength),
        };
        if (!string.IsNullOrWhiteSpace(request.Gateway)) { args.Add(request.Gateway); }
        return new[] { args.ToArray() };
    }

    // ─────────────────────────────── 提权脚本 ───────────────────────────────

    /// <summary>
    /// 生成 PowerShell 5.1 提权脚本：逐条执行 netsh、捕获合并输出（<c>2>&amp;1</c>）与 <c>$LASTEXITCODE</c>，
    /// 最终把 <c>{ Success; Outputs; Error }</c> 以 UTF-8 写入 <paramref name="resultPath"/>。
    /// 所有字面量使用单引号，内部单引号翻倍转义。
    /// </summary>
    public static string BuildElevationScript(LocalIpRequest request, string resultPath)
    {
        var commands = BuildNetshArgumentList(request);
        var sb = new StringBuilder();
        sb.AppendLine("#requires -Version 5.1");
        sb.AppendLine("$ErrorActionPreference = 'Continue'");
        sb.AppendLine($"$resultPath = {PsLiteral(resultPath)}");
        sb.AppendLine("$outputs = New-Object System.Collections.ArrayList");
        sb.AppendLine("$allOk = $true");
        sb.AppendLine("$errorText = ''");
        sb.AppendLine();

        for (var i = 0; i < commands.Count; i++)
        {
            var n = i + 1;
            sb.AppendLine($"# 执行第 {n} 条 netsh 命令");
            sb.AppendLine($"$cmdArgs{n} = {PsArgumentArray(commands[i], request.AdapterName)}");
            sb.AppendLine($"$out{n} = (& netsh.exe @cmdArgs{n} 2>&1 | Out-String).Trim()");
            sb.AppendLine($"$code{n} = $LASTEXITCODE");
            sb.AppendLine($"[void]$outputs.Add((\"[exit=\" + $code{n} + \"] \" + $out{n}).Trim())");
            sb.AppendLine($"if ($code{n} -ne 0) {{ $allOk = $false; $errorText = $out{n} }}");
            sb.AppendLine();
        }

        sb.AppendLine("$result = [ordered]@{");
        sb.AppendLine("  Success = $allOk");
        sb.AppendLine("  Outputs = @($outputs)");
        sb.AppendLine("  Error = $errorText");
        sb.AppendLine("}");
        sb.AppendLine("$json = ConvertTo-Json -InputObject $result -Depth 5");
        sb.AppendLine("[System.IO.File]::WriteAllText($resultPath, $json, (New-Object System.Text.UTF8Encoding($false)))");
        return sb.ToString();
    }

    /// <summary>把 netsh 参数数组写成 PS 数组；<c>name="X"</c> 用适配器名单引号字面量拼接，确保引号安全。</summary>
    private static string PsArgumentArray(string[] args, string adapterName)
    {
        var pieces = args.Select(arg =>
            arg.StartsWith("name=\"", StringComparison.Ordinal)
                ? "('name=\"' + " + PsLiteral(adapterName) + " + '\"')"
                : PsLiteral(arg));
        return "@(" + string.Join(", ", pieces) + ")";
    }

    private static string PsLiteral(string value) => "'" + (value ?? "").Replace("'", "''") + "'";

    // ────────────────────────────── 结果解析 ──────────────────────────────

    /// <summary>解析提权脚本结果 JSON：UAC 取消（1223）单独提示；解析失败回带原始输出；绝不抛。</summary>
    public static LocalIpApplyResult ParseElevationResult(string? json, int exitCode)
    {
        if (exitCode == 1223)
        {
            return new LocalIpApplyResult(false, "已取消管理员授权，未做任何修改", Array.Empty<string>());
        }

        if (string.IsNullOrWhiteSpace(json))
        {
            return new LocalIpApplyResult(false, "未获取到执行结果（可能未成功提权）", Array.Empty<string>());
        }

        try
        {
            using var doc = JsonDocument.Parse(json.TrimStart('\uFEFF'));
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object)
            {
                return new LocalIpApplyResult(false, "执行结果格式不正确：" + json, Array.Empty<string>());
            }

            var success = root.TryGetProperty("Success", out var s) && s.ValueKind == JsonValueKind.True;
            var outputs = ReadOutputs(root);
            var error = root.TryGetProperty("Error", out var e) && e.ValueKind == JsonValueKind.String
                ? e.GetString() ?? ""
                : "";

            if (success)
            {
                return new LocalIpApplyResult(true, "已应用本机 IP 配置", outputs);
            }

            var message = string.IsNullOrWhiteSpace(error) ? "应用本机 IP 配置失败" : error;
            return new LocalIpApplyResult(false, message, outputs);
        }
        catch (JsonException)
        {
            return new LocalIpApplyResult(false, "执行结果解析失败：" + json, Array.Empty<string>());
        }
    }

    private static IReadOnlyList<string> ReadOutputs(JsonElement root)
    {
        var outputs = new List<string>();
        if (!root.TryGetProperty("Outputs", out var el)) { return outputs; }

        if (el.ValueKind == JsonValueKind.Array)
        {
            foreach (var item in el.EnumerateArray())
            {
                if (item.ValueKind == JsonValueKind.String) { outputs.Add(item.GetString() ?? ""); }
            }
        }
        else if (el.ValueKind == JsonValueKind.String)
        {
            outputs.Add(el.GetString() ?? "");
        }
        return outputs;
    }

    // ────────────────────────────── 生效判定 ──────────────────────────────

    /// <summary>应用后重新读取的网卡是否已达到请求目标：静态比对 IP+前缀，DHCP 只要求已启用 DHCP。</summary>
    public static bool MatchesRequest(NetworkAdapterInfo adapter, LocalIpRequest request)
    {
        if (request.Mode == LocalIpMode.Dhcp) { return adapter.IsDhcpEnabled; }
        return string.Equals(adapter.Ipv4, request.Ip, StringComparison.Ordinal)
               && adapter.PrefixLength == request.PrefixLength;
    }
}
