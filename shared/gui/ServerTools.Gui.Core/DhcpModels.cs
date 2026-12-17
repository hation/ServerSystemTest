namespace ServerTools.Gui.Core;

/// <summary>
/// DHCP 发现请求（GUI → 执行器）。<see cref="Password"/> 仅用于内存传递，绝不写入任何持久化文件
/// （交由执行器经环境变量注入脚本，不随命令行明文传输）。
/// </summary>
public sealed record DhcpDiscoverRequest(
    int InterfaceIndex, string InterfaceAlias, string ServerIp,
    string PoolStart, string PoolEnd, int PrefixLength, int TimeoutSec,
    bool KeepListening, string User, string? Password,
    IReadOnlyList<string> ClientKeywords, IReadOnlyList<DhcpReservation> Reservations);

/// <summary>固定分配（保留地址）：MAC → 固定 IP，BMC 保持 DHCP 不变。</summary>
public sealed record DhcpReservation(string Mac, string Ip);

/// <summary>
/// DHCP 发现结果：统一契约 <see cref="DiscoverResult"/> + 租约/网络信息 +
/// 状态文件路径（供还原失败后的「清理残留」使用）。
/// </summary>
public sealed record DhcpDiscoverOutcome(
    DiscoverResult Result, IReadOnlyList<DhcpLease> Leases, DhcpNetworkInfo Network, string StatePath);

/// <summary>DHCP 发现进度（来源 <c>&lt;OutDir&gt;\progress.json</c> 轮询）。</summary>
public sealed record DhcpProgress(string Phase, double ElapsedSec, int Packets, int Leases, string Message);
