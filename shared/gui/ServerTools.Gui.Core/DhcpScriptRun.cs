using System;
using System.Collections.Generic;
using System.Threading;
using System.Threading.Tasks;

namespace ServerTools.Gui.Core;

/// <summary>
/// DHCP 发现脚本运行助手：在提权运行脚本的同时后台轮询 <c>&lt;OutDir&gt;\progress.json</c>，
/// 经 <see cref="DhcpProgressReader"/> 读到与上次不同的进度时 <see cref="IProgress{T}.Report"/> 回报，
/// 使 UI 能在监听窗口内收到脚本写出的真实进度（spec §7.5）。
/// </summary>
public static class DhcpScriptRun
{
    /// <summary>进度轮询间隔（spec 要求刷新 ≤1s，此处 ~200ms）。</summary>
    private static readonly TimeSpan PollInterval = TimeSpan.FromMilliseconds(200);

    /// <summary>脚本返回后等待轮询循环退出的上界，避免收尾挂起。</summary>
    private static readonly TimeSpan PollShutdownBound = TimeSpan.FromSeconds(2);

    /// <summary>
    /// 运行提权脚本，并在运行期间后台轮询 <paramref name="progressPath"/> 回报真实进度。
    /// 运行/取消/返回语义与 <see cref="IElevatedScriptRunner.Run"/> 完全一致：内部仍以
    /// <c>Task.Run(() =&gt; runner.Run(...), ct)</c> 执行，返回值即该次运行结果，取消与异常按现状传播；
    /// 进度相关异常绝不掩盖/覆盖脚本运行本身的异常或返回值。
    /// <paramref name="progress"/> 为 <c>null</c> 或 <paramref name="progressPath"/> 空白时不轮询（只运行脚本）。
    /// </summary>
    public static async Task<ElevatedRunResult> RunWithProgressAsync(
        IElevatedScriptRunner runner, string scriptPath, IReadOnlyList<string> args, string resultPath,
        string? progressPath, TimeSpan grace, string? stopFile,
        IProgress<DhcpProgress>? progress, CancellationToken ct)
    {
        // 最近一次已回报的进度值：轮询与终态 read 共用，仅当读到不同值才回报（避免同值刷屏）。
        DhcpProgress? lastReported = null;
        using var pollingCts = CancellationTokenSource.CreateLinkedTokenSource(ct);

        async Task PollProgressAsync()
        {
            while (true)
            {
                try
                {
                    await Task.Delay(PollInterval, pollingCts.Token);
                }
                catch (OperationCanceledException)
                {
                    return;
                }
                catch
                {
                    return;
                }

                try
                {
                    var p = DhcpProgressReader.Read(progressPath!);
                    if (p is not null && p != lastReported)
                    {
                        lastReported = p;
                        progress!.Report(p);
                    }
                }
                catch
                {
                    // 读取/回报异常不得影响脚本运行。
                }
            }
        }

        var pollingTask = (progress is null || string.IsNullOrWhiteSpace(progressPath))
            ? Task.CompletedTask
            : PollProgressAsync();

        try
        {
            return await Task.Run(() => runner.Run(scriptPath, args, resultPath, grace, stopFile, ct), ct);
        }
        finally
        {
            try
            {
                pollingCts.Cancel();
                await WaitBoundedAsync(pollingTask, PollShutdownBound);

                // 补一次终态 read：脚本退出前写下的最后进度不漏报。
                if (progress is not null && !string.IsNullOrWhiteSpace(progressPath))
                {
                    var final = DhcpProgressReader.Read(progressPath!);
                    if (final is not null && final != lastReported)
                    {
                        lastReported = final;
                        progress.Report(final);
                    }
                }
            }
            catch
            {
                // 进度收尾异常不得掩盖脚本运行的异常或返回值。
            }
        }
    }

    /// <summary>有界等待任务结束；超上界即放弃等待（不抛），避免收尾挂起。</summary>
    private static async Task WaitBoundedAsync(Task task, TimeSpan timeout)
    {
        var completed = await Task.WhenAny(task, Task.Delay(timeout));
        if (completed == task)
        {
            await task;
        }
    }
}
