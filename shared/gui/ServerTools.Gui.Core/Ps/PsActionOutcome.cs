using ServerTools.Gui.Core.Session;

namespace ServerTools.Gui.Core.Ps;

/// <summary>动作实际走的执行路径。</summary>
public enum PsExecutionKind
{
    /// <summary>一次性 <c>powershell.exe</c>（历史路径，也是会话冷启动失败后的降级路径）。</summary>
    Process = 0,

    /// <summary>常驻会话 worker（T4 之后的默认路径）。</summary>
    Session = 1,
}

/// <summary>
/// 一次动作的执行结果（与执行路径无关的统一形状）。
/// <para><b>关键语义</b>：<see cref="Ok"/> 只代表<b>协议层/进程层</b>成功（会话收到了 <c>ok=true</c> 的响应，
/// 或进程退出码为 0），<b>业务结论一律读 <see cref="ResultPath"/> 指向的 <c>result.json</c></b>。
/// 历史事故：断言只到 <c>ok</c> 不到 result.json，导致业务全失败仍判绿。</para>
/// </summary>
public sealed class PsActionOutcome
{
    /// <summary>动作名（见 <see cref="PsVerbs"/>）。</summary>
    public required string Action { get; init; }

    /// <summary>实际执行路径。</summary>
    public required PsExecutionKind Kind { get; init; }

    /// <summary>进程退出码（进程模式为真实值；会话模式恒为 <c>-1</c>，因为协议层没有退出码）。</summary>
    public int ExitCode { get; init; } = -1;

    /// <summary>协议层/进程层是否成功（<b>不代表</b>业务成功，见类型注释）。</summary>
    public bool Ok { get; init; }

    /// <summary>结果码：成功为 <see cref="SessionErrorCodes.Ok"/>；失败为 <see cref="SessionErrorCodes"/> 或
    /// <see cref="ProcessErrorCodes"/> 中的值。</summary>
    public string Code { get; init; } = SessionErrorCodes.Ok;

    /// <summary><c>result.json</c> 绝对路径（会话模式透传）；进程模式为 <c>null</c>——
    /// 一次性进程的结果文件路径由调用方既有逻辑决定，执行器不猜。</summary>
    public string? ResultPath { get; init; }

    /// <summary>中文错误说明（直接进日志面板）；成功时为 <c>null</c>。</summary>
    public string? Error { get; init; }

    /// <summary>是否因超时被终止。</summary>
    public bool TimedOut { get; init; }

    /// <summary>是否因调用方 <see cref="IPsExecution.Stop"/>（或取消）被终止。</summary>
    public bool Canceled { get; init; }

    /// <summary>是否发生过会话层的「重启 + 重放」（会话模式透传，只对只读动作可能为 <c>true</c>）。</summary>
    public bool AutoRestarted { get; init; }

    /// <summary>是否因「会话冷启动失败」降级为一次性进程（本次结果由降级路径给出）。</summary>
    public bool FellBackToProcess { get; init; }

    /// <summary>从启动到结束的耗时（含冷启动、重启重放、杀进程树）。</summary>
    public TimeSpan Duration { get; init; }

    /// <summary>结果文件是否真的存在（<see cref="ResultPath"/> 非空且文件存在）。
    /// <b>判绿请用本属性而不是 <see cref="Ok"/></b>，见类型注释。
    /// <para><b>适用范围</b>：只对「约定产出 <c>result.json</c> 的动作」有意义。像 <c>bios.ListCatalog</c>
    /// （纯本地动作，只列配置目录、ps1 侧不落结果文件）这类动作本属性恒为 <c>false</c>，
    /// <b>不能用它判红</b>——否则会把正常完成当成「结果缺失」。</para></summary>
    public bool HasResultFile => !string.IsNullOrEmpty(ResultPath) && File.Exists(ResultPath);

    /// <summary>标记「本次结果来自冷启动失败后的降级路径」，其余字段原样保留。</summary>
    internal PsActionOutcome WithFellBackToProcess()
        => new()
        {
            Action = Action,
            Kind = Kind,
            ExitCode = ExitCode,
            Ok = Ok,
            Code = Code,
            ResultPath = ResultPath,
            Error = Error,
            TimedOut = TimedOut,
            Canceled = Canceled,
            AutoRestarted = AutoRestarted,
            FellBackToProcess = true,
            Duration = Duration,
        };
}

/// <summary>
/// 进程模式专用错误码。<b>仅本地使用，永不上管道</b>（与 <see cref="SessionErrorCodes.LineTooLong"/> 同类）：
/// 一次性进程没有协议约定，这些码只用于在 GUI 内部区分「脚本非零退出」与「会话/协议层失败」。
/// </summary>
public static class ProcessErrorCodes
{
    /// <summary>脚本非零退出（进程模式的失败默认原因）。</summary>
    public const string ExitNonZero = "EPROCEXIT";
}
