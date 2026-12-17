using ServerTools.Gui.Core.Session;

namespace ServerTools.Gui.Core.Ps;

/// <summary>
/// ps1 动作执行器：三个 GUI 统一的「怎么跑 ps1」抽象。两种实现——
/// <see cref="ProcessPsExecutor"/>（每个动作一个 <c>powershell.exe</c>）与
/// <see cref="SessionPsExecutor"/>（常驻 worker，冷启动失败可降级为一次性进程）。
/// <para>入口只有一处：<see cref="PsExecutorFactory.Create"/>。调用方（Step 3 接线）不得直接 new 具体实现，
/// 否则 <c>H3C_PS_SESSION=off</c> 这个总开关就形同虚设。</para>
/// </summary>
public interface IPsExecutor : IDisposable
{
    /// <summary>本执行器<b>配置</b>的执行路径（会话执行器在降级后仍报 <see cref="PsExecutionKind.Session"/>；
    /// 单次动作究竟走了哪条路请读 <see cref="PsActionOutcome.Kind"/>）。</summary>
    PsExecutionKind Kind { get; }

    /// <summary>
    /// 提交一个动作并<b>立即返回</b>（不在本方法内等待动作结束），结果由 <see cref="IPsExecution.Completion"/> 给出。
    /// </summary>
    /// <param name="request">动作描述。</param>
    /// <param name="onLine">日志面板回调：进程模式的 stdout/stderr 逐行（stderr 带 <c>[ERR] </c> 前缀），
    /// 会话模式的诊断与进度文本。回调异常被吞掉，不影响动作结果。</param>
    /// <param name="onProgress">会话模式的进度事件回调（进程模式无进度事件，会被忽略）。回调异常被吞掉。</param>
    IPsExecution Start(PsActionRequest request, Action<string>? onLine, Action<SessionProgressEvent>? onProgress);
}
