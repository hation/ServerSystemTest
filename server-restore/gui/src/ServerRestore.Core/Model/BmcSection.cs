namespace ServerRestore.Core.Model;

/// <summary>BMC 域：账号、网络、服务开关，用于回放。</summary>
public sealed record BmcSection(
    IReadOnlyList<BmcUser> Users,
    BmcNetwork Network,
    // 跨任务契约：服务开关的键为小写协议名 ssh/https/ipmi/snmp，与 Redfish 原始的 SSH/HTTPS/IPMI/SNMP 不同；
    // 采集器按小写写入，下游 diff 与还原规则必须按同一套键查，否则会静默跳过该开关的还原。
    IReadOnlyDictionary<string, bool> Services);

public sealed record BmcUser(string Name, string Role, bool Enabled);

public sealed record BmcNetwork(string Ip, bool Dhcp);
