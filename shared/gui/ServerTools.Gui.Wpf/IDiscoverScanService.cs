using ServerTools.Gui.Core;

namespace ServerTools.Gui.Wpf;

/// <summary>
/// 一次扫描请求：扫描账号、口令、扫描范围（用户原始输入，逗号分隔）与超时秒数。
/// 口令仅在内存中从弹窗传递到执行器，执行器负责在落盘命令日志前打码，绝不落明文。
/// </summary>
/// <param name="User">扫描账号。</param>
/// <param name="Password">扫描口令（可空；无口令时为空/<c>null</c>）。</param>
/// <param name="Ranges">扫描范围（用户原始输入文本拆分项，未经规范化）。</param>
/// <param name="TimeoutSec">单次探测超时秒数。</param>
public sealed record DiscoverScanRequest(string User, string? Password, IReadOnlyList<string> Ranges, int TimeoutSec)
{
    /// <summary>覆写 ToString 以脱敏，避免口令经 record 自动 ToString 泄露（Password 恒以 *** 呈现）。</summary>
    public override string ToString()
        => $"{nameof(DiscoverScanRequest)} {{ " +
           $"{nameof(User)} = {User}, {nameof(Password)} = ***, " +
           $"{nameof(Ranges)} = {Ranges}, {nameof(TimeoutSec)} = {TimeoutSec} }}";
}

/// <summary>
/// 发现扫描执行器：由各壳（Config/Fru）实现，负责壳专属的脚本路径、ps1 参数构造、
/// 通过 <see cref="ProcessRunner"/> 跑脚本、命令日志落盘（打码）以及把 result.json
/// 解析为统一模型 <see cref="DiscoverResult"/>。
/// 共享弹窗 <see cref="ScanRangeDialog"/> 只依赖本接口，不感知壳专属的 ArgsBuilder / ScriptPaths。
/// </summary>
public interface IDiscoverScanService
{
    /// <summary>发现脚本绝对路径（弹窗仅用于存在性检查与缺失提示，不负责执行）。</summary>
    string DiscoverScriptPath { get; }

    /// <summary>
    /// 执行一次扫描并返回统一的发现结果：未发现或解析失败返回 <c>null</c>。
    /// 取消/超时由实现方通过 KillTree 终止子进程；实现方须在写命令日志前打码。
    /// </summary>
    Task<DiscoverResult?> ScanAsync(DiscoverScanRequest request, CancellationToken ct);
}
