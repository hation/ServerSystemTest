namespace AotoDevOpsGui.Core.Runtime;

/// <summary>
/// 跨页互斥的全局忙碌标记：计划生成、安装/重试/清理与 BMC 账号操作共享同一份状态。
/// 同一时刻只允许一个破坏性任务运行；<see cref="TryBegin"/> 原子抢占，<see cref="End"/> 复位。
/// </summary>
public sealed class BusyCoordinator
{
    private int _busy;

    /// <summary>当前是否有任务占用。</summary>
    public bool IsBusy => Volatile.Read(ref _busy) != 0;

    /// <summary>忙碌状态变化时触发；事件可能来自非 UI 线程，订阅方自行封送。</summary>
    public event EventHandler? BusyChanged;

    /// <summary>尝试占用；已有任务占用时返回 <c>false</c>。</summary>
    public bool TryBegin()
    {
        if (Interlocked.CompareExchange(ref _busy, 1, 0) != 0)
        {
            return false;
        }

        RaiseChanged();
        return true;
    }

    /// <summary>释放占用；未占用时无操作，重复调用安全。</summary>
    public void End()
    {
        if (Interlocked.Exchange(ref _busy, 0) != 0)
        {
            RaiseChanged();
        }
    }

    private void RaiseChanged() => BusyChanged?.Invoke(this, EventArgs.Empty);
}
