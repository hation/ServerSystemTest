using System.Diagnostics;

namespace ServerTools.Gui.Core;

/// <summary>
/// 批量变更串行编排器：逐台顺序执行 <paramref name="perHost"/>，单台异常归一为 <see cref="BatchHostResult.Ok"/>=<c>false</c>
/// 并继续下一台（不中断）；每台开始前检查取消，进度经 <see cref="IProgress{T}"/> 上报（Index 从 1 起）。
/// </summary>
public sealed class BatchMutationRunner
{
    /// <summary>
    /// 串行执行批量变更；返回逐台结果与成功/失败计数、总耗时。
    /// 单台委托抛出的异常被捕获并归一为失败结果，不会中断后续主机。
    /// </summary>
    public async Task<BatchOutcome> RunAsync(
        IReadOnlyList<string> hosts,
        Func<string, CancellationToken, Task<BatchHostResult>> perHost,
        IProgress<BatchHostProgress>? progress,
        CancellationToken ct)
    {
        var sw = Stopwatch.StartNew();
        var results = new List<BatchHostResult>(hosts.Count);
        var ok = 0;
        var failed = 0;

        for (var i = 0; i < hosts.Count; i++)
        {
            ct.ThrowIfCancellationRequested();
            progress?.Report(new BatchHostProgress(hosts[i], i + 1, hosts.Count, "start"));

            BatchHostResult r;
            try
            {
                r = await perHost(hosts[i], ct);
            }
            catch (Exception ex)
            {
                r = new BatchHostResult(hosts[i], false, ex.Message);
            }

            results.Add(r);
            if (r.Ok) ok++;
            else failed++;

            progress?.Report(new BatchHostProgress(hosts[i], i + 1, hosts.Count, "done"));
        }

        return new BatchOutcome(results, ok, failed, sw.Elapsed.TotalSeconds);
    }
}
