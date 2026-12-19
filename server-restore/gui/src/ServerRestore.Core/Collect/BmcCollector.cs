using System.Text.Json.Nodes;
using ServerRestore.Core.Discovery;
using ServerRestore.Core.Model;
using ServerRestore.Core.Transport;

namespace ServerRestore.Core.Collect;

/// <summary>
/// BMC 域采集：账号（用户名/角色/启用状态）、管理口网络（地址/DHCP）、服务开关（SSH/HTTPS/IPMI/SNMP）。
/// <para>
/// 安全底线：账号只读 <c>UserName</c>/<c>RoleId</c>/<c>Enabled</c>，绝不读取、记录或落盘任何口令字段；
/// 账号名为空的项（隐藏账号、占位账号）直接跳过，不编造名字。
/// </para>
/// <para>
/// 账号表（<c>AccountService/Accounts</c>）不可读——现场常见的 401/403 权限不足也算——时整域
/// <see cref="Result{T}.Missing"/>，原因写成 <c>bmc.users 不可读：…</c>，不抛异常打断其它域。
/// 网络取 <c>Managers/{id}/EthernetInterfaces</c> 里第一个有 IPv4 地址的管理口；DHCP 开着但还没拿到租约时
/// <c>Ip</c> 为空串、<c>Dhcp</c> 为真，域仍然成立。服务开关只记读得到 <c>ProtocolEnabled</c> 的键，
/// 缺的键不写成 false 冒充真实值。只发 GET。
/// </para>
/// </summary>
public sealed class BmcCollector : ISectionCollector<BmcSection>
{
    private const string DomainName = "bmc";

    /// <summary>回放关注的服务开关；键名转小写，与快照里其它键的写法保持一致。</summary>
    private static readonly string[] ServiceNames = { "SSH", "HTTPS", "IPMI", "SNMP" };

    public string Domain => DomainName;

    public async Task<Result<BmcSection>> CollectAsync(
        IRedfishClient client,
        RedfishResources resources,
        CancellationToken ct)
    {
        ArgumentNullException.ThrowIfNull(client);
        ArgumentNullException.ThrowIfNull(resources);

        var users = await ReadUsersAsync(client, AccountsPath(resources.ManagerPath), ct).ConfigureAwait(false);
        if (!users.IsOk)
        {
            return Result<BmcSection>.Missing(users.Error!);
        }

        var network = await ReadNetworkAsync(client, resources.ManagerPath, ct).ConfigureAwait(false);
        if (!network.IsOk)
        {
            return Result<BmcSection>.Missing(network.Error!);
        }

        var services = await ReadServicesAsync(client, resources.ManagerPath, ct).ConfigureAwait(false);
        if (!services.IsOk)
        {
            return Result<BmcSection>.Missing(services.Error!);
        }

        return Result<BmcSection>.Ok(new BmcSection(users.Value, network.Value, services.Value));
    }

    /// <summary>账号列表：只留用户名非空的账号，角色取 <c>RoleId</c>（取不到留空串），启用状态取 <c>Enabled</c>。</summary>
    private static async Task<Result<IReadOnlyList<BmcUser>>> ReadUsersAsync(
        IRedfishClient client,
        string accountsPath,
        CancellationToken ct)
    {
        var members = await ReadCollectionAsync(client, accountsPath, "users", ct).ConfigureAwait(false);
        if (!members.IsOk)
        {
            return Result<IReadOnlyList<BmcUser>>.Missing(members.Error!);
        }

        var users = new List<BmcUser>();
        foreach (var member in members.Value)
        {
            var (account, failure) = await ReadMemberAsync(client, member, ct).ConfigureAwait(false);
            if (failure is not null)
            {
                return Result<IReadOnlyList<BmcUser>>.Missing(MissingReason("users", failure));
            }

            if (account is null || Text(account, "UserName") is not { } name)
            {
                continue;
            }

            users.Add(new BmcUser(
                name,
                Text(account, "RoleId") ?? string.Empty,
                Bool(account["Enabled"]) ?? false));
        }

        return Result<IReadOnlyList<BmcUser>>.Ok(users);
    }

    /// <summary>
    /// 管理口网络：优先取第一个拿到 IPv4 地址的接口；一个地址都没有时 <c>Ip</c> 留空串，
    /// <c>Dhcp</c> 取任何接口报出的 DHCP 状态（DHCP 未拿到租约是正常现象）。
    /// </summary>
    private static async Task<Result<BmcNetwork>> ReadNetworkAsync(
        IRedfishClient client,
        string managerPath,
        CancellationToken ct)
    {
        var interfacesPath = Child(managerPath, "EthernetInterfaces");
        var members = await ReadCollectionAsync(client, interfacesPath, "network", ct).ConfigureAwait(false);
        if (!members.IsOk)
        {
            return Result<BmcNetwork>.Missing(members.Error!);
        }

        var interfaces = new List<JsonObject>();
        foreach (var member in members.Value)
        {
            var (iface, failure) = await ReadMemberAsync(client, member, ct).ConfigureAwait(false);
            if (failure is not null)
            {
                return Result<BmcNetwork>.Missing(MissingReason("network", failure));
            }

            if (iface is not null)
            {
                interfaces.Add(iface);
            }
        }

        foreach (var iface in interfaces)
        {
            if (Address(iface) is { } ip)
            {
                return Result<BmcNetwork>.Ok(new BmcNetwork(ip, DhcpEnabled(iface) ?? false));
            }
        }

        var dhcp = interfaces.Select(DhcpEnabled).FirstOrDefault(flag => flag is not null) ?? false;
        return Result<BmcNetwork>.Ok(new BmcNetwork(string.Empty, dhcp));
    }

    /// <summary>
    /// 服务开关：从 <c>Managers/{id}/NetworkProtocol</c> 读 <c>SSH</c>/<c>HTTPS</c>/<c>IPMI</c>/<c>SNMP</c> 的
    /// <c>ProtocolEnabled</c>；资源里没有该协议或没有该字段时整键不写，不补 false。
    /// </summary>
    private static async Task<Result<IReadOnlyDictionary<string, bool>>> ReadServicesAsync(
        IRedfishClient client,
        string managerPath,
        CancellationToken ct)
    {
        var protocolPath = Child(managerPath, "NetworkProtocol");
        JsonNode? protocols;
        try
        {
            protocols = await client.GetAsync(protocolPath, ct).ConfigureAwait(false);
        }
        catch (RedfishException ex)
        {
            return Result<IReadOnlyDictionary<string, bool>>.Missing(MissingReason("services", $"不可读：{ex.Message}"));
        }

        if (protocols is not JsonObject protocolObject)
        {
            return Result<IReadOnlyDictionary<string, bool>>.Missing(
                MissingReason("services", $"不可读：GET {protocolPath} 不存在（404）"));
        }

        var services = new Dictionary<string, bool>(StringComparer.Ordinal);
        foreach (var name in ServiceNames)
        {
            if (protocolObject[name] is JsonObject protocol && Bool(protocol["ProtocolEnabled"]) is { } enabled)
            {
                // 键为小写协议名是模型层的跨任务契约（见 BmcSection.Services），下游按同一套键查
                services[name.ToLowerInvariant()] = enabled;
            }
        }

        return Result<IReadOnlyDictionary<string, bool>>.Ok(services);
    }

    /// <summary>读一个集合资源并取 <c>Members</c>；不可读、404 或没有 <c>Members</c> 都算该域缺失。</summary>
    private static async Task<Result<JsonArray>> ReadCollectionAsync(
        IRedfishClient client,
        string path,
        string field,
        CancellationToken ct)
    {
        JsonNode? node;
        try
        {
            node = await client.GetAsync(path, ct).ConfigureAwait(false);
        }
        catch (RedfishException ex)
        {
            return Result<JsonArray>.Missing(MissingReason(field, $"不可读：{ex.Message}"));
        }

        if (node is not JsonObject collection)
        {
            return Result<JsonArray>.Missing(MissingReason(field, $"不可读：GET {path} 不存在（404）"));
        }

        return collection["Members"] is JsonArray members
            ? Result<JsonArray>.Ok(members)
            : Result<JsonArray>.Missing(MissingReason(field, $"不可读：GET {path} 没有 Members"));
    }

    /// <summary>
    /// 取集合成员本身：内联对象直接用，只有链接时按链接 GET。
    /// 读不到时返回失败原因（由调用方折成该域的 Missing），调用方取消照常抛 <see cref="OperationCanceledException"/>。
    /// </summary>
    private static async Task<(JsonObject? Resource, string? Failure)> ReadMemberAsync(
        IRedfishClient client,
        JsonNode? member,
        CancellationToken ct)
    {
        if (member is not JsonObject entry)
        {
            return (null, "不可读：集合成员不是对象");
        }

        if (Text(entry, "@odata.id") is not { } path)
        {
            return (entry, null);
        }

        JsonNode? node;
        try
        {
            node = await client.GetAsync(path, ct).ConfigureAwait(false);
        }
        catch (RedfishException ex)
        {
            return (null, $"不可读：{ex.Message}");
        }

        return node is JsonObject resource
            ? (resource, null)
            : (null, $"不可读：GET {path} 不存在（404）");
    }

    /// <summary>
    /// 管理口的 IPv4 地址：<c>IPv4Addresses</c> 里第一个非空、非 <c>0.0.0.0</c> 的 <c>Address</c>
    /// （<c>0.0.0.0</c> 是 DHCP 未拿到租约时的占位，等同于没有地址）；都没有返回 null。
    /// </summary>
    private static string? Address(JsonObject iface)
    {
        if (iface["IPv4Addresses"] is not JsonArray addresses)
        {
            return null;
        }

        foreach (var entry in addresses)
        {
            if (entry is JsonObject address && Text(address, "Address") is { } ip && ip != "0.0.0.0")
            {
                return ip;
            }
        }

        return null;
    }

    /// <summary>DHCP 状态：标准写法 <c>DHCPv4.Enabled</c>，个别固件把 <c>DHCPv4</c> 直接写成布尔；都取不到返回 null。</summary>
    private static bool? DhcpEnabled(JsonObject iface) => iface["DHCPv4"] switch
    {
        JsonObject dhcp => Bool(dhcp["Enabled"]),
        JsonValue value => Bool(value),
        _ => null,
    };

    /// <summary>
    /// <c>AccountService/Accounts</c> 的绝对路径：服务根从 Manager 路径推出来
    /// （<c>/redfish/v1/Managers/1</c> → <c>/redfish/v1</c>），不另外硬编码根路径。
    /// </summary>
    private static string AccountsPath(string managerPath)
    {
        var trimmed = managerPath.TrimEnd('/');
        var index = trimmed.LastIndexOf("/Managers/", StringComparison.OrdinalIgnoreCase);
        return index > 0 ? trimmed[..index] + "/AccountService/Accounts" : "/redfish/v1/AccountService/Accounts";
    }

    private static string Child(string parent, string child) => $"{parent.TrimEnd('/')}/{child}";

    private static string MissingReason(string field, string because) => $"{DomainName}.{field} {because}";

    /// <summary>把 JSON 值读成布尔：布尔原样，字符串只认 <c>true</c>/<c>false</c>；其它返回 null（判定不了）。</summary>
    private static bool? Bool(JsonNode? node)
    {
        if (node is not JsonValue value)
        {
            return null;
        }

        if (value.TryGetValue<bool>(out var flag))
        {
            return flag;
        }

        return value.TryGetValue<string>(out var text) && bool.TryParse(text.Trim(), out var parsed)
            ? parsed
            : null;
    }

    /// <summary>读字符串字段：非字符串、空串与纯空白都算"没采到"，返回 null（去掉首尾空白）。</summary>
    private static string? Text(JsonObject? obj, string name) => Text(obj?[name]);

    private static string? Text(JsonNode? node)
    {
        if (node is not JsonValue value || !value.TryGetValue<string>(out var text))
        {
            return null;
        }

        return string.IsNullOrWhiteSpace(text) ? null : text.Trim();
    }
}
