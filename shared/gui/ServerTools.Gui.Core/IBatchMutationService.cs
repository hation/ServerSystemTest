namespace ServerTools.Gui.Core;

/// <summary>
/// 批量变更服务抽象（各壳在各自 Core 工程实现）：
/// 按 <see cref="BatchMutationRequest"/> 对多台主机串行执行变更，进度经 <paramref name="progress"/> 上报。
/// 仅依赖 Core 的 <see cref="BatchMutationRequest"/>/<see cref="BatchOutcome"/>/<see cref="BatchHostProgress"/>，
/// 不得引用 WPF 或任何壳工程，便于被 <c>net8.0</c> 的测试工程引用。
/// </summary>
public interface IBatchMutationService
{
    /// <summary>对请求中的所有主机串行执行变更；进度经 <paramref name="progress"/> 回调。</summary>
    Task<BatchOutcome> ApplyAsync(
        BatchMutationRequest request, IProgress<BatchHostProgress>? progress, CancellationToken ct);
}
