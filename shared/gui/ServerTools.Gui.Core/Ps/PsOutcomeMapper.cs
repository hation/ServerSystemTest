using ServerTools.Gui.Core.Session;

namespace ServerTools.Gui.Core.Ps;

/// <summary>
/// 执行结果 → UI/日志决策的纯函数集合：<b>无 I/O、无状态</b>，便于单测与复用。
/// <para>为什么不把这些判断写在执行器里：同一个 <see cref="PsActionOutcome"/> 会被日志面板、
/// 任务编排、重试策略三方消费，判断散落在三处必然漂移（尤其「超时是否等于会话该重建」这类语义）。</para>
/// </summary>
public static class PsOutcomeMapper
{
    /// <summary>
    /// 把结果码映射成给日志面板的中文短句。已知码只回中文短语（细节在
    /// <see cref="PsActionOutcome.Error"/> 里，需要时另行展示）；未知码回退成 <c>Code：Error</c>。
    /// </summary>
    /// <param name="outcome">执行结果（不可为 <c>null</c>）。</param>
    public static string DescribeFailure(PsActionOutcome outcome)
    {
        ArgumentNullException.ThrowIfNull(outcome);

        var text = outcome.Code switch
        {
            SessionErrorCodes.Ok => "成功",
            SessionErrorCodes.Timeout => "动作超时",
            SessionErrorCodes.HostDown => "worker 已断开",
            SessionErrorCodes.Canceled => "已取消",
            SessionErrorCodes.BadSession => "登录态失效，需要重新登录",
            SessionErrorCodes.BadRequest => "请求非法（动作名或参数不被接受）",
            SessionErrorCodes.Internal => "脚本内部错误",
            ProcessErrorCodes.ExitNonZero => "脚本非零退出",
            _ => null,
        };

        if (text is not null)
        {
            return text;
        }

        return string.IsNullOrWhiteSpace(outcome.Error) ? outcome.Code : $"{outcome.Code}：{outcome.Error}";
    }

    /// <summary>
    /// 该结果码是否意味着「会话已经不可信、应当重建」（丢掉 worker 与管道，下次动作重新冷启动）。
    /// <para>返回 <c>true</c>：<c>EBADSESSION</c>（登录态失效）、<c>EHOSTDOWN</c>（worker 已断开）、
    /// <c>EINTERNAL</c>（worker 内部异常兜底，状态未知）。</para>
    /// <para>返回 <c>false</c>：<c>ETIMEOUT</c>——超时只说明「这次没等到应答」，worker 可能还在跑被放弃的动作，
    /// 重建/杀掉是 <see cref="PowerShellSession"/> 自己的收口动作，不是「重建会话」这个上层决策；
    /// <c>ECANCELED</c>（worker 仍健康，可直接复用）、<c>EBADREQ</c>（请求非法，与 worker 无关）。</para>
    /// </summary>
    /// <param name="code">结果码（可为 <c>null</c>，返回 <c>false</c>）。</param>
    public static bool ShouldRecreateSession(string? code) => code switch
    {
        SessionErrorCodes.BadSession => true,
        SessionErrorCodes.HostDown => true,
        SessionErrorCodes.Internal => true,
        _ => false,
    };

    /// <summary>
    /// 是否为「协议层成功但结果文件缺失」：<see cref="PsActionOutcome.Ok"/> 为 <c>true</c> 而
    /// <see cref="PsActionOutcome.HasResultFile"/> 为 <c>false</c>。
    /// 这类结果必须交回调用方走既有「结果缺失」路径，不能直接判绿。
    /// <para><b>适用范围</b>：仅适用于协议约定产出 <c>result.json</c> 的动作。
    /// <c>bios.ListCatalog</c> 这类纯本地动作不产出结果文件，对它调用本方法恒为 <c>true</c>，
    /// <b>不要用它判红</b>（该动作的成功与否只看 <see cref="PsActionOutcome.Ok"/> 与退出码）。</para>
    /// </summary>
    /// <param name="outcome">执行结果（不可为 <c>null</c>）。</param>
    public static bool IsMissingResult(PsActionOutcome outcome)
    {
        ArgumentNullException.ThrowIfNull(outcome);
        return outcome.Ok && !outcome.HasResultFile;
    }
}
