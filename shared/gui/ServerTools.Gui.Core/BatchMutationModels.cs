namespace ServerTools.Gui.Core;

/// <summary>
/// 批量变更请求（GUI → 批量服务）。<see cref="Password"/> 仅用于内存传递，绝不写入任何持久化文件。
/// <see cref="Kind"/> 取值 <c>"bios"</c> / <c>"fru"</c>；<see cref="DeviceId"/> 仅 FRU 批量使用，为空时按 <c>1</c> 处理。
/// </summary>
public sealed record BatchMutationRequest(
    IReadOnlyList<string> Hosts, string Kind, string User, string? Password,
    string? ConfigPath, string? FruSet, int? DeviceId = null)
{
    /// <summary>覆写 ToString 以脱敏，避免口令经 record 自动 ToString 泄露（Password 恒以 *** 呈现）。</summary>
    public override string ToString()
        => $"{nameof(BatchMutationRequest)} {{ " +
           $"{nameof(Hosts)} = {Hosts}, {nameof(Kind)} = {Kind}, {nameof(User)} = {User}, " +
           $"{nameof(Password)} = ***, {nameof(ConfigPath)} = {ConfigPath}, {nameof(FruSet)} = {FruSet}, " +
           $"{nameof(DeviceId)} = {DeviceId} }}";
}

/// <summary>单台主机的批量变更结果；<see cref="Reason"/> 为空表示成功说明，非空表示失败原因。</summary>
public sealed record BatchHostResult(string Host, bool Ok, string Reason);

/// <summary>单台主机的批量变更进度（<see cref="Index"/> 从 1 起，<see cref="Total"/> 为主机总数）。</summary>
public sealed record BatchHostProgress(string Host, int Index, int Total, string Phase);

/// <summary>批量变更汇总结果：逐台结果 + 成功/失败计数 + 总耗时（秒）。</summary>
public sealed record BatchOutcome(IReadOnlyList<BatchHostResult> Results, int Ok, int Failed, double ElapsedSec);
