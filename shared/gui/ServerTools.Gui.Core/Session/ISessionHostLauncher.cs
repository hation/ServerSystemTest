namespace ServerTools.Gui.Core.Session;

/// <summary>
/// worker 进程的生命周期封装。抽成接口只为让会话层的「重启 / 强杀 / 退出码」分支能在测试里被驱动，
/// 生产实现只有 <see cref="ProcessSessionHostLauncher"/> 一个。
/// <para>关键约束：这里的 stdout/stderr <b>永远不进协议解码器</b>。协议只走命名管道，
/// 子进程输出只用于日志与诊断——混用会让一行 ps1 的 <c>Write-Host</c> 变成一条「非法响应」。</para>
/// </summary>
public interface ISessionHostLauncher : IDisposable
{
    /// <summary>进程是否已退出（已 Kill 时视为退出）。</summary>
    bool HasExited { get; }

    /// <summary>退出码；未退出时为 -1。</summary>
    int ExitCode { get; }

    /// <summary>stderr 末尾若干行，用 <c>\n</c> 连接（无内容时为空串）。</summary>
    string StandardErrorTail { get; }

    /// <summary>强杀整棵进程树（幂等）。</summary>
    void Kill();

    /// <summary>等待进程退出；返回是否在期限内退出。</summary>
    bool WaitForExit(int milliseconds);
}
