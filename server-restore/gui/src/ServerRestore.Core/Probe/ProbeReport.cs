using ServerRestore.Core.Discovery;

namespace ServerRestore.Core.Probe;

/// <summary>
/// 能力三态（设计文档 9.2）：<see cref="Native"/> 有可执行通道且已实测；
/// <see cref="Degraded"/> 有通道但覆盖不全；<see cref="Unavailable"/> 无通道或未实现。
/// <para>
/// M1 探测只产出 <see cref="Native"/> / <see cref="Unavailable"/>（读能力要么可读、要么给出原因），
/// <see cref="Degraded"/> 留给 M2 起的"部分覆盖"场景。
/// </para>
/// </summary>
public enum CapabilityState
{
    Native,
    Degraded,
    Unavailable,
}

/// <summary>
/// 单项能力的探测结论。<see cref="Via"/> 是通道（M1 只读，可读项统一为 <c>redfish</c>）；
/// 不可用时 <see cref="Reason"/> 必须写明为什么（能力缺失不能当成失败，也不能只给状态不给原因）。
/// </summary>
/// <param name="Name">能力名，与设计文档一致，如 <c>bios.read</c> / <c>raid.delete_vd</c>。</param>
/// <param name="State">三态结论。</param>
/// <param name="Via">可执行通道；不可用时为 <see langword="null"/>。</param>
/// <param name="Reason">不可用/降级的原因；可用时为 <see langword="null"/>。</param>
public sealed record CapabilityResult(string Name, CapabilityState State, string? Via, string? Reason);

/// <summary>
/// 能力探测报告：一台机器的身份、定位到的资源与全部能力结论。
/// <para>
/// <see cref="Brand"/> 为 <c>UNKNOWN</c> 表示品牌没识别出来；此时 <see cref="Resources"/> 为
/// <see langword="null"/>，能力全部不可用并带原因——报告本身仍然有效，不是异常。
/// </para>
/// </summary>
/// <param name="Host">调用方给的 BMC 地址（原样回填，便于界面显示）。</param>
/// <param name="Brand">品牌名（来自 brand json）或 <c>UNKNOWN</c>。</param>
/// <param name="Model">System 资源的 <c>Model</c>；读不到为 <see langword="null"/>。</param>
/// <param name="Serial">System 资源的 <c>SerialNumber</c>；读不到为 <see langword="null"/>。</param>
/// <param name="Resources">定位到的资源路径；定位失败为 <see langword="null"/>。</param>
/// <param name="Capabilities">全部能力结论，顺序稳定。</param>
public sealed record ProbeReport(
    string Host,
    string Brand,
    string? Model,
    string? Serial,
    RedfishResources? Resources,
    IReadOnlyList<CapabilityResult> Capabilities)
{
    /// <summary>
    /// 身份已读到且资源已定位（可以继续采集）时为 <see langword="true"/>；
    /// <see langword="false"/> 表示这份报告只是"为什么做不了"的原因（连不上 / 品牌不识 / 定位失败）。
    /// 调用方按这个信号决定退出码，不要去比 <see cref="Brand"/> 的字面量。
    /// </summary>
    public bool Succeeded { get; init; }
}
