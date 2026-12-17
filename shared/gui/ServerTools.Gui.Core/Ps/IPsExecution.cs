namespace ServerTools.Gui.Core.Ps;

/// <summary>
/// 一次已提交的动作（<see cref="IPsExecutor.Start"/> 的返回值）：通过 <see cref="Completion"/> 取结果、
/// 通过 <see cref="Stop"/> 请求中止。
/// <para>为什么把「提交」与「等待」拆开：GUI 需要在动作运行期间保持界面响应，并在用户点「取消」时
/// 立刻有可操作的对象；如果用返回 <c>Task</c> 的单一方法，取消只能靠外部 <c>CancellationToken</c>，
/// 而取消的语义（杀进程树 / 发 cancel 行）必须由具体执行器决定。</para>
/// </summary>
public interface IPsExecution : IDisposable
{
    /// <summary>动作结果；只完成一次。<b>调用前不会抛出</b>（失败也以 <see cref="PsActionOutcome"/> 表达）。</summary>
    Task<PsActionOutcome> Completion { get; }

    /// <summary>请求中止（杀进程树 / 发会话 cancel）；返回是否真的发出了中止请求
    /// （动作已结束、或已请求过中止时返回 <c>false</c>）。本方法不阻塞。</summary>
    bool Stop();
}
