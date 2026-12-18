namespace ServerRestore.Core.Model;

/// <summary>BMC 域：账号、网络、服务开关，用于回放。</summary>
public sealed record BmcSection(
    IReadOnlyList<BmcUser> Users,
    BmcNetwork Network,
    IReadOnlyDictionary<string, bool> Services);

public sealed record BmcUser(string Name, string Role, bool Enabled);

public sealed record BmcNetwork(string Ip, bool Dhcp);
