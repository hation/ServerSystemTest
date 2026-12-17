namespace ServerTools.Gui.Core;

/// <summary>
/// DHCP 发现服务抽象（各壳在各自 Core 工程实现）：驱动提权脚本、回读进度、返回发现结果、清理状态文件。
/// 仅依赖 Task 7 的 Core 模型（<see cref="DhcpDiscoverRequest"/>/<see cref="DhcpDiscoverOutcome"/>/<see cref="DhcpProgress"/>），
/// 不得引用 WPF 或任何壳工程，便于被 <c>net8.0</c> 的测试工程引用。
/// </summary>
public interface IDhcpDiscoverService
{
    /// <summary>执行发现所使用的脚本绝对路径（<c>Invoke-HdmDhcpDiscovery.ps1</c>）。</summary>
    string ScriptPath { get; }

    /// <summary>执行一次 DHCP 发现；取消或失败返回 <c>null</c>。进度经 <paramref name="progress"/> 回调。</summary>
    Task<DhcpDiscoverOutcome?> DiscoverAsync(
        DhcpDiscoverRequest request, IProgress<DhcpProgress>? progress, CancellationToken ct);

    /// <summary>清理指定状态文件（还原网络/退出后）；返回是否清理成功。</summary>
    Task<bool> CleanupAsync(string statePath, CancellationToken ct);
}
