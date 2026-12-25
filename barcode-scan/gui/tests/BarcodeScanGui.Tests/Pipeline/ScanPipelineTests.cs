using System.Collections.Concurrent;
using System.Diagnostics;
using BarcodeScanGui.Core.Models;
using BarcodeScanGui.Core.Pipeline;
using BarcodeScanGui.Core.Scanning;
using ZXing;
using ZXing.QrCode;

namespace BarcodeScanGui.Tests.Pipeline;

public class ScanPipelineTests
{
    private const string FakeText = "PIPE-QR-0001";
    private const int QrSide = 300;
    private const long FakeElapsedMs = 42;
    private static readonly TimeSpan Timeout = TimeSpan.FromSeconds(10);

    [Fact]
    public async Task Scan_FourJobs_ReportsFourResultsAndLeavesPendingZero()
    {
        var results = new ConcurrentQueue<ScanResult>();
        var pipeline = new ScanPipeline(
            2,
            async (job, ct) =>
            {
                await Task.Delay(50, ct);
                return OkOutcome($"TASK-{job.UploadOrder}");
            },
            results.Enqueue);

        try
        {
            for (var order = 1; order <= 4; order++)
            {
                pipeline.Enqueue(Job(order));
            }

            await pipeline.WaitIdleAsync(CancellationToken.None);

            Assert.Equal(0, pipeline.PendingCount);
            Assert.Equal(4, results.Count);

            var byOrder = results.ToDictionary(result => result.UploadOrder);
            Assert.Equal(new[] { 1, 2, 3, 4 }, byOrder.Keys.OrderBy(order => order).ToArray());

            foreach (var order in new[] { 1, 2, 3, 4 })
            {
                var result = byOrder[order];
                Assert.Equal($"img{order}.jpg", result.ImageName);
                Assert.Equal(ScanStatus.Ok, result.Status);
                Assert.Null(result.ErrorMessage);
                Assert.Equal(FakeElapsedMs, result.ElapsedMs);
                Assert.Single(result.Hits);
                Assert.Equal($"TASK-{order}", result.Hits[0].Text);
            }
        }
        finally
        {
            await pipeline.DisposeAsync();
        }
    }

    [Fact]
    public async Task Scan_GatedJobs_ReportsCompletionOrderCarryingUploadOrder()
    {
        var gates = new ConcurrentDictionary<int, TaskCompletionSource<bool>>();
        for (var order = 1; order <= 3; order++)
        {
            gates[order] = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        }

        var started = new SemaphoreSlim(0);
        var reportedSignal = new SemaphoreSlim(0);
        var reported = new List<int>();
        var pipeline = new ScanPipeline(
            2,
            async (job, ct) =>
            {
                started.Release();
                await gates[job.UploadOrder].Task.WaitAsync(ct);
                return OkOutcome($"TASK-{job.UploadOrder}");
            },
            result =>
            {
                lock (reported)
                {
                    reported.Add(result.UploadOrder);
                }

                reportedSignal.Release();
            });

        try
        {
            for (var order = 1; order <= 3; order++)
            {
                pipeline.Enqueue(Job(order));
            }

            Assert.Equal(3, pipeline.PendingCount);

            Assert.True(await started.WaitAsync(Timeout));
            Assert.True(await started.WaitAsync(Timeout));
            Assert.Equal(3, pipeline.PendingCount);

            gates[2].SetResult(true);
            Assert.True(await reportedSignal.WaitAsync(Timeout));
            Assert.Equal(new[] { 2 }, Snapshot(reported));

            gates[1].SetResult(true);
            Assert.True(await reportedSignal.WaitAsync(Timeout));
            Assert.Equal(new[] { 2, 1 }, Snapshot(reported));

            Assert.True(await started.WaitAsync(Timeout));

            gates[3].SetResult(true);
            Assert.True(await reportedSignal.WaitAsync(Timeout));
            Assert.Equal(new[] { 2, 1, 3 }, Snapshot(reported));

            await pipeline.WaitIdleAsync(CancellationToken.None);
            Assert.Equal(0, pipeline.PendingCount);
            Assert.Equal(new[] { 2, 1, 3 }, Snapshot(reported));
        }
        finally
        {
            await pipeline.DisposeAsync();
        }
    }

    [Fact]
    public async Task Scan_DecodeThrows_ReportsDecodeErrorAndKeepsOtherJobsOk()
    {
        const string boom = "模拟解码失败";
        var results = new List<ScanResult>();
        var pipeline = new ScanPipeline(
            2,
            async (job, ct) =>
            {
                await Task.Yield();
                if (job.UploadOrder == 2)
                {
                    throw new InvalidOperationException(boom);
                }

                return OkOutcome($"TASK-{job.UploadOrder}");
            },
            result =>
            {
                lock (results)
                {
                    results.Add(result);
                }
            });

        try
        {
            for (var order = 1; order <= 4; order++)
            {
                pipeline.Enqueue(Job(order));
            }

            await pipeline.WaitIdleAsync(CancellationToken.None);

            Assert.Equal(4, results.Count);
            Assert.Equal(0, pipeline.PendingCount);

            var failed = Assert.Single(results, result => result.UploadOrder == 2);
            Assert.Equal("img2.jpg", failed.ImageName);
            Assert.Equal(ScanStatus.DecodeError, failed.Status);
            Assert.Equal(boom, failed.ErrorMessage);
            Assert.Empty(failed.Hits);

            var succeeded = results.Where(result => result.UploadOrder != 2).ToList();
            Assert.Equal(new[] { 1, 3, 4 }, succeeded.Select(result => result.UploadOrder).OrderBy(order => order).ToArray());
            Assert.All(succeeded, result =>
            {
                Assert.Equal(ScanStatus.Ok, result.Status);
                Assert.Null(result.ErrorMessage);
                Assert.Single(result.Hits);
            });
        }
        finally
        {
            await pipeline.DisposeAsync();
        }
    }

    [Fact]
    public async Task CancelPending_DropsQueuedJobsAndKeepsRunningJobCounting()
    {
        var started = new SemaphoreSlim(0);
        var release = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        var results = new List<ScanResult>();
        var pipeline = new ScanPipeline(
            1,
            async (job, ct) =>
            {
                started.Release();
                await release.Task.WaitAsync(ct);
                return OkOutcome("RUNNING");
            },
            result =>
            {
                lock (results)
                {
                    results.Add(result);
                }
            });

        try
        {
            for (var order = 1; order <= 3; order++)
            {
                pipeline.Enqueue(Job(order));
            }

            Assert.True(await started.WaitAsync(Timeout));
            Assert.Equal(3, pipeline.PendingCount);

            pipeline.CancelPending();
            Assert.Equal(1, pipeline.PendingCount);

            release.SetResult(true);
            await pipeline.WaitIdleAsync(CancellationToken.None);

            Assert.Equal(0, pipeline.PendingCount);
            var single = Assert.Single(results);
            Assert.Equal(1, single.UploadOrder);
            Assert.Equal(ScanStatus.Ok, single.Status);
        }
        finally
        {
            await pipeline.DisposeAsync();
        }
    }

    [Fact]
    public async Task WaitIdleAsync_TokenCanceled_ThrowsOperationCanceledException()
    {
        var gate = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        var results = new List<ScanResult>();
        var pipeline = new ScanPipeline(
            1,
            async (job, ct) =>
            {
                await gate.Task.WaitAsync(ct);
                return OkOutcome("LATE");
            },
            result =>
            {
                lock (results)
                {
                    results.Add(result);
                }
            });

        try
        {
            pipeline.Enqueue(Job(1));
            Assert.Equal(1, pipeline.PendingCount);

            using var cts = new CancellationTokenSource();
            cts.CancelAfter(TimeSpan.FromMilliseconds(50));

            await Assert.ThrowsAnyAsync<OperationCanceledException>(() => pipeline.WaitIdleAsync(cts.Token));
        }
        finally
        {
            gate.SetResult(true);
            await pipeline.WaitIdleAsync(CancellationToken.None);
            await pipeline.DisposeAsync();
        }

        Assert.Equal(0, pipeline.PendingCount);
        Assert.Single(results);
    }

    [Fact]
    public async Task DisposeAsync_DrainsQueuedJobsBeforeWorkersExit()
    {
        var results = new ConcurrentQueue<ScanResult>();
        var pipeline = new ScanPipeline(
            1,
            async (job, ct) =>
            {
                await Task.Delay(20, ct);
                return OkOutcome($"TASK-{job.UploadOrder}");
            },
            results.Enqueue);

        for (var order = 1; order <= 3; order++)
        {
            pipeline.Enqueue(Job(order));
        }

        await pipeline.DisposeAsync();

        Assert.Equal(3, results.Count);
        Assert.Equal(new[] { 1, 2, 3 }, results.Select(result => result.UploadOrder).OrderBy(order => order).ToArray());
        Assert.All(results, result => Assert.Equal(ScanStatus.Ok, result.Status));
        Assert.Equal(0, pipeline.PendingCount);
    }

    [Fact]
    public async Task Scan_RealDecoder_MapsHitsIntoOkResult()
    {
        var pixels = EncodeQr(FakeText);
        var results = new ConcurrentQueue<ScanResult>();
        var pipeline = new ScanPipeline(
            2,
            (job, ct) => Task.FromResult(BarcodeDecoder.Decode(pixels, QrSide, QrSide, QrSide * 4)),
            results.Enqueue);

        try
        {
            pipeline.Enqueue(Job(1));
            pipeline.Enqueue(Job(2));
            await pipeline.WaitIdleAsync(CancellationToken.None);

            Assert.Equal(0, pipeline.PendingCount);
            Assert.Equal(new[] { 1, 2 }, results.Select(result => result.UploadOrder).OrderBy(order => order).ToArray());
            Assert.All(results, result =>
            {
                Assert.Equal(ScanStatus.Ok, result.Status);
                Assert.Null(result.ErrorMessage);
                Assert.True(result.ElapsedMs >= 0);
                Assert.Single(result.Hits);
                Assert.Equal(FakeText, result.Hits[0].Text);
                Assert.Equal("QR_CODE", result.Hits[0].Format);
            });
        }
        finally
        {
            await pipeline.DisposeAsync();
        }
    }

    [Fact]
    public async Task Scan_PropagatesJobBatchIdIntoResult()
    {
        var results = new ConcurrentQueue<ScanResult>();
        var pipeline = new ScanPipeline(
            2,
            async (job, ct) =>
            {
                await Task.Yield();
                return OkOutcome("BATCH");
            },
            results.Enqueue);

        try
        {
            pipeline.Enqueue(Job(1, "20261223-140509"));
            pipeline.Enqueue(Job(2, "20261223-150000"));

            await pipeline.WaitIdleAsync(CancellationToken.None);

            Assert.Equal(0, pipeline.PendingCount);
            Assert.Equal(2, results.Count);
            var byOrder = results.ToDictionary(result => result.UploadOrder);
            Assert.Equal("20261223-140509", byOrder[1].BatchId);
            Assert.Equal("20261223-150000", byOrder[2].BatchId);
        }
        finally
        {
            await pipeline.DisposeAsync();
        }
    }

    [Fact]
    public async Task DisposeAsync_AbandonInFlight_ReturnsWithoutWaitingAndDropsLateResult()
    {
        var started = new SemaphoreSlim(0);
        var gate = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        var results = new ConcurrentQueue<ScanResult>();
        var pipeline = new ScanPipeline(
            1,
            async (job, ct) =>
            {
                started.Release();
                await gate.Task.WaitAsync(ct);
                return OkOutcome("LATE");
            },
            results.Enqueue);

        pipeline.Enqueue(Job(1, "20261223-140509"));
        pipeline.Enqueue(Job(2, "20261223-140509"));
        Assert.True(await started.WaitAsync(Timeout));
        Assert.Equal(2, pipeline.PendingCount);

        var stopwatch = Stopwatch.StartNew();
        await pipeline.DisposeAsync(abandonInFlight: true);
        stopwatch.Stop();

        // 放弃等待：立即返回，不再等那张在途解码；排队项已被取消，只剩在途的 1 张。
        Assert.True(stopwatch.Elapsed < TimeSpan.FromSeconds(1), $"释放耗时 {stopwatch.Elapsed}");
        Assert.Equal(1, pipeline.PendingCount);
        Assert.Empty(results);

        gate.SetResult(true);
        await pipeline.WaitIdleAsync(CancellationToken.None);

        // 迟到的识别结果不再回调（避免关窗后把结果写进已切换的批次）。
        Assert.Equal(0, pipeline.PendingCount);
        Assert.Empty(results);
    }

    [Theory]
    [InlineData(1, 2)]
    [InlineData(2, 2)]
    [InlineData(4, 4)]
    [InlineData(6, 6)]
    [InlineData(8, 8)]
    [InlineData(12, 8)]
    [InlineData(64, 8)]
    public void DefaultWorkerCount_ClampsBetweenTwoAndEight(int processorCount, int expected)
    {
        Assert.Equal(expected, ScanPipeline.DefaultWorkerCount(processorCount));
    }

    [Fact]
    public async Task Scan_PixelBudget_LimitsInFlightLargeImagesAndReportsInOrder()
    {
        const long budget = ScanPipeline.DefaultPixelBudget; // 64MP
        const long cost = 32_000_000;                        // 每张 32MP：预算只容得下 2 张

        var gates = new ConcurrentDictionary<int, TaskCompletionSource<bool>>();
        for (var order = 1; order <= 3; order++)
        {
            gates[order] = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        }

        var started = new SemaphoreSlim(0);
        var reportedSignal = new SemaphoreSlim(0);
        var startedOrders = new ConcurrentQueue<int>();
        var reported = new List<int>();
        var concurrent = 0;
        var maxConcurrent = 0;
        var sync = new object();

        var pipeline = new ScanPipeline(
            3,
            async (job, ct) =>
            {
                lock (sync)
                {
                    concurrent++;
                    maxConcurrent = Math.Max(maxConcurrent, concurrent);
                }

                startedOrders.Enqueue(job.UploadOrder);
                started.Release();
                try
                {
                    await gates[job.UploadOrder].Task.WaitAsync(ct);
                    return OkOutcome($"TASK-{job.UploadOrder}");
                }
                finally
                {
                    lock (sync)
                    {
                        concurrent--;
                    }
                }
            },
            result =>
            {
                lock (reported)
                {
                    reported.Add(result.UploadOrder);
                }

                reportedSignal.Release();
            },
            budget,
            _ => cost);

        try
        {
            for (var order = 1; order <= 3; order++)
            {
                pipeline.Enqueue(Job(order));
            }

            Assert.Equal(3, pipeline.PendingCount);

            Assert.True(await started.WaitAsync(Timeout));
            Assert.True(await started.WaitAsync(Timeout));

            // 第 3 张的 w*h 申请不到预算，只能排队等在途的任意一张跑完。
            Assert.False(await started.WaitAsync(TimeSpan.FromMilliseconds(300)));
            Assert.Equal(2, maxConcurrent);
            Assert.Equal(2 * cost, pipeline.InFlightPixels);
            Assert.Equal(3, pipeline.PendingCount);

            Assert.True(startedOrders.TryDequeue(out var first));
            Assert.True(startedOrders.TryDequeue(out var second));

            gates[first].SetResult(true);
            Assert.True(await reportedSignal.WaitAsync(Timeout));
            Assert.Equal(new[] { first }, Snapshot(reported));

            // 腾出的 32MP 预算交给第 3 张，同时在途仍是 2 张。
            Assert.True(await started.WaitAsync(Timeout));
            Assert.True(startedOrders.TryDequeue(out var third));
            Assert.Equal(2, maxConcurrent);
            Assert.Equal(2 * cost, pipeline.InFlightPixels);

            gates[second].SetResult(true);
            Assert.True(await reportedSignal.WaitAsync(Timeout));
            gates[third].SetResult(true);
            Assert.True(await reportedSignal.WaitAsync(Timeout));

            await pipeline.WaitIdleAsync(CancellationToken.None);
            Assert.Equal(0, pipeline.PendingCount);
            Assert.Equal(0, pipeline.InFlightPixels);
            Assert.Equal(2, maxConcurrent);
            Assert.Equal(new[] { first, second, third }, Snapshot(reported));
        }
        finally
        {
            foreach (var gate in gates.Values)
            {
                gate.TrySetResult(true);
            }

            await pipeline.WaitIdleAsync(CancellationToken.None);
            await pipeline.DisposeAsync();
        }
    }

    [Fact]
    public async Task Scan_PixelBudget_SingleImageOverBudgetRunsAlone()
    {
        const long budget = 64_000_000;
        const long oversize = 100_000_000; // 单张已超预算：按整份预算独占

        var gates = new ConcurrentDictionary<int, TaskCompletionSource<bool>>();
        gates[1] = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        gates[2] = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);

        var started = new SemaphoreSlim(0);
        var reportedSignal = new SemaphoreSlim(0);
        var startedOrders = new ConcurrentQueue<int>();
        var reported = new List<int>();
        var concurrent = 0;
        var maxConcurrent = 0;
        var sync = new object();

        var pipeline = new ScanPipeline(
            2,
            async (job, ct) =>
            {
                lock (sync)
                {
                    concurrent++;
                    maxConcurrent = Math.Max(maxConcurrent, concurrent);
                }

                startedOrders.Enqueue(job.UploadOrder);
                started.Release();
                try
                {
                    await gates[job.UploadOrder].Task.WaitAsync(ct);
                    return OkOutcome($"TASK-{job.UploadOrder}");
                }
                finally
                {
                    lock (sync)
                    {
                        concurrent--;
                    }
                }
            },
            result =>
            {
                lock (reported)
                {
                    reported.Add(result.UploadOrder);
                }

                reportedSignal.Release();
            },
            budget,
            _ => oversize);

        try
        {
            pipeline.Enqueue(Job(1));
            pipeline.Enqueue(Job(2));

            Assert.True(await started.WaitAsync(Timeout));
            Assert.False(await started.WaitAsync(TimeSpan.FromMilliseconds(300)));
            Assert.Equal(1, maxConcurrent);
            Assert.Equal(budget, pipeline.InFlightPixels);

            Assert.True(startedOrders.TryDequeue(out var first));

            gates[first].SetResult(true);
            Assert.True(await reportedSignal.WaitAsync(Timeout));
            Assert.Equal(new[] { first }, Snapshot(reported));

            Assert.True(await started.WaitAsync(Timeout));
            Assert.True(startedOrders.TryDequeue(out var second));
            gates[second].SetResult(true);
            Assert.True(await reportedSignal.WaitAsync(Timeout));

            await pipeline.WaitIdleAsync(CancellationToken.None);
            Assert.Equal(0, pipeline.PendingCount);
            Assert.Equal(0, pipeline.InFlightPixels);
            Assert.Equal(1, maxConcurrent);
            Assert.Equal(new[] { first, second }, Snapshot(reported));
        }
        finally
        {
            foreach (var gate in gates.Values)
            {
                gate.TrySetResult(true);
            }

            await pipeline.WaitIdleAsync(CancellationToken.None);
            await pipeline.DisposeAsync();
        }
    }

    [Fact]
    public async Task DisposeAsync_AbandonInFlight_WhileWaitingForPixelBudget_ReturnsAndLeavesPendingZero()
    {
        const long budget = ScanPipeline.DefaultPixelBudget; // 64MP
        const long cost = 32_000_000;                        // 每张 32MP：预算只够 2 张，第 3 张必须等预算

        var gates = new ConcurrentDictionary<int, TaskCompletionSource<bool>>();
        for (var order = 1; order <= 3; order++)
        {
            gates[order] = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        }

        var started = new SemaphoreSlim(0);
        var results = new ConcurrentQueue<ScanResult>();
        var pipeline = new ScanPipeline(
            3,
            async (job, ct) =>
            {
                started.Release();
                await gates[job.UploadOrder].Task.WaitAsync(ct);
                return OkOutcome($"TASK-{job.UploadOrder}");
            },
            results.Enqueue,
            budget,
            _ => cost);

        // 前 2 张拿到预算在解码，第 3 张卡在预算等待上；此时调用放弃式释放。
        for (var order = 1; order <= 3; order++)
        {
            pipeline.Enqueue(Job(order));
        }

        Assert.True(await started.WaitAsync(Timeout));
        Assert.True(await started.WaitAsync(Timeout));
        Assert.False(await started.WaitAsync(TimeSpan.FromMilliseconds(300), CancellationToken.None));
        Assert.Equal(2 * cost, pipeline.InFlightPixels);
        Assert.Equal(3, pipeline.PendingCount);

        var stopwatch = Stopwatch.StartNew();
        await pipeline.DisposeAsync(abandonInFlight: true);
        stopwatch.Stop();

        // ① 等预算的那张必须被取消唤醒，释放不能挂在它身上。
        Assert.True(stopwatch.Elapsed < TimeSpan.FromSeconds(3), $"释放耗时 {stopwatch.Elapsed}");

        foreach (var gate in gates.Values)
        {
            gate.TrySetResult(true);
        }

        // ② 不永挂：在途两张跑完后 WaitIdleAsync 必须在超时内完成；③ 队列计数归零。
        await pipeline.WaitIdleAsync(CancellationToken.None).WaitAsync(TimeSpan.FromSeconds(3));
        Assert.Equal(0, pipeline.PendingCount);
        Assert.Equal(0, pipeline.InFlightPixels);

        // 放弃在途后迟到的结果不再回调。
        Assert.Empty(results);
    }

    [Fact]
    public async Task JobStarted_RaisedOnlyAfterPixelBudgetGrantedAndOncePerJob()
    {
        const long budget = ScanPipeline.DefaultPixelBudget; // 64MP
        const long cost = 32_000_000;                        // 每张 32MP：只容得下 2 张同时解码

        var gates = new ConcurrentDictionary<int, TaskCompletionSource<bool>>();
        for (var order = 1; order <= 3; order++)
        {
            gates[order] = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        }

        var decodeStarted = new SemaphoreSlim(0);
        var jobStarted = new SemaphoreSlim(0);
        var startedCount = 0;
        var decodeStartedOrders = new ConcurrentQueue<int>();
        var results = new ConcurrentQueue<ScanResult>();

        var pipeline = new ScanPipeline(
            3,
            async (job, ct) =>
            {
                decodeStartedOrders.Enqueue(job.UploadOrder);
                decodeStarted.Release();
                await gates[job.UploadOrder].Task.WaitAsync(ct);
                return OkOutcome($"TASK-{job.UploadOrder}");
            },
            results.Enqueue,
            budget,
            _ => cost);

        pipeline.JobStarted += (_, _) =>
        {
            Interlocked.Increment(ref startedCount);
            jobStarted.Release();
        };

        try
        {
            for (var order = 1; order <= 3; order++)
            {
                pipeline.Enqueue(Job(order));
            }

            Assert.True(await jobStarted.WaitAsync(Timeout));
            Assert.True(await jobStarted.WaitAsync(Timeout));
            Assert.True(await decodeStarted.WaitAsync(Timeout));
            Assert.True(await decodeStarted.WaitAsync(Timeout));
            Assert.Equal(2, Volatile.Read(ref startedCount));

            // 第 3 张还卡在预算等待上：JobStarted 不得在拿到预算前提前触发。
            Assert.False(await jobStarted.WaitAsync(TimeSpan.FromMilliseconds(300)));
            Assert.Equal(2, Volatile.Read(ref startedCount));
            Assert.Equal(2 * cost, pipeline.InFlightPixels);
            Assert.Equal(3, pipeline.PendingCount);

            Assert.True(decodeStartedOrders.TryDequeue(out var first));
            Assert.True(decodeStartedOrders.TryDequeue(out var second));

            // 腾出一份预算后，第 3 张才拿到预算并触发 JobStarted。
            gates[first].SetResult(true);
            Assert.True(await jobStarted.WaitAsync(Timeout));
            Assert.True(await decodeStarted.WaitAsync(Timeout));
            Assert.Equal(3, Volatile.Read(ref startedCount));

            gates[second].SetResult(true);
            Assert.True(decodeStartedOrders.TryDequeue(out var third));
            gates[third].SetResult(true);

            await pipeline.WaitIdleAsync(CancellationToken.None);

            // 每个任务只触发一次，3 个任务共 3 次。
            Assert.Equal(3, Volatile.Read(ref startedCount));
            Assert.Equal(0, pipeline.PendingCount);
            Assert.Equal(0, pipeline.InFlightPixels);
            Assert.Equal(3, results.Count);
        }
        finally
        {
            foreach (var gate in gates.Values)
            {
                gate.TrySetResult(true);
            }

            await pipeline.WaitIdleAsync(CancellationToken.None).WaitAsync(TimeSpan.FromSeconds(5));
            await pipeline.DisposeAsync();
        }
    }

    [Fact]
    public async Task Idle_TwoWorkersFinishTogether_RaisesOnceAndStopsRecognitionClock()
    {
        var gates = new ConcurrentDictionary<int, TaskCompletionSource<bool>>();
        for (var order = 1; order <= 2; order++)
        {
            gates[order] = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        }

        var started = new SemaphoreSlim(0);
        var idleSignal = new SemaphoreSlim(0);
        var idleCount = 0;
        var clock = new RecognitionClock();
        var results = new ConcurrentQueue<ScanResult>();

        var pipeline = new ScanPipeline(
            2,
            async (job, ct) =>
            {
                started.Release();
                await gates[job.UploadOrder].Task.WaitAsync(ct);
                return OkOutcome($"TASK-{job.UploadOrder}");
            },
            results.Enqueue);

        // 与 ScanSession 相同接法：解码开始累加、管线空闲停表。
        pipeline.JobStarted += (_, _) => clock.NotifyDecodeStarted();
        pipeline.Idle += (_, _) =>
        {
            Interlocked.Increment(ref idleCount);
            clock.NotifyIdle();
            idleSignal.Release();
        };

        try
        {
            pipeline.Enqueue(Job(1));
            pipeline.Enqueue(Job(2));

            Assert.True(await started.WaitAsync(Timeout));
            Assert.True(await started.WaitAsync(Timeout));
            Assert.True(clock.IsRunning);

            // 两个 worker 同时收尾：若「pending 减到 0」不在锁内判定，两边都会以为还有在途而漏停表。
            await Task.WhenAll(
                Task.Run(() => gates[1].SetResult(true)),
                Task.Run(() => gates[2].SetResult(true)));

            await pipeline.WaitIdleAsync(CancellationToken.None).WaitAsync(Timeout);
            Assert.True(await idleSignal.WaitAsync(Timeout), "pending 归零后没有触发 Idle");

            Assert.Equal(0, pipeline.PendingCount);
            Assert.Equal(2, results.Count);
            Assert.False(clock.IsRunning);

            // 并发收尾只能有一次归零通知：多一次 Idle 就会把新一轮的计时提前停掉。
            Assert.Equal(1, Volatile.Read(ref idleCount));
        }
        finally
        {
            foreach (var gate in gates.Values)
            {
                gate.TrySetResult(true);
            }

            await pipeline.WaitIdleAsync(CancellationToken.None).WaitAsync(TimeSpan.FromSeconds(5));
            await pipeline.DisposeAsync();
        }
    }

    [Fact]
    public async Task CancelPending_DropsQueuedJobsAndStopsRecognitionClockWhenInFlightDrains()
    {
        var gate = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        var started = new SemaphoreSlim(0);
        var idleSignal = new SemaphoreSlim(0);
        var clock = new RecognitionClock();
        var results = new ConcurrentQueue<ScanResult>();

        var pipeline = new ScanPipeline(
            1,
            async (job, ct) =>
            {
                started.Release();
                await gate.Task.WaitAsync(ct);
                return OkOutcome("RUNNING");
            },
            results.Enqueue);

        pipeline.JobStarted += (_, _) => clock.NotifyDecodeStarted();
        pipeline.Idle += (_, _) =>
        {
            clock.NotifyIdle();
            idleSignal.Release();
        };

        try
        {
            for (var order = 1; order <= 3; order++)
            {
                pipeline.Enqueue(Job(order));
            }

            Assert.True(await started.WaitAsync(Timeout));
            Assert.Equal(3, pipeline.PendingCount);
            Assert.True(clock.IsRunning);

            // 排队中的 2 张被丢弃：pending 由 3 减到 1，仍在跑的那张继续计时。
            pipeline.CancelPending();
            Assert.Equal(1, pipeline.PendingCount);

            gate.SetResult(true);
            await pipeline.WaitIdleAsync(CancellationToken.None).WaitAsync(Timeout);
            Assert.True(await idleSignal.WaitAsync(Timeout), "pending 归零后没有触发 Idle");

            Assert.Equal(0, pipeline.PendingCount);
            Assert.False(clock.IsRunning);
            Assert.Single(results);
        }
        finally
        {
            gate.TrySetResult(true);
            await pipeline.WaitIdleAsync(CancellationToken.None).WaitAsync(TimeSpan.FromSeconds(5));
            await pipeline.DisposeAsync();
        }
    }

    [Fact]
    public async Task Idle_EnqueuedAfterIdle_RestartsRecognitionClock()
    {
        var gates = new ConcurrentDictionary<int, TaskCompletionSource<bool>>();
        for (var order = 1; order <= 2; order++)
        {
            gates[order] = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        }

        var started = new SemaphoreSlim(0);
        var idleSignal = new SemaphoreSlim(0);
        var idleCount = 0;
        var clock = new RecognitionClock();
        var results = new ConcurrentQueue<ScanResult>();

        var pipeline = new ScanPipeline(
            1,
            async (job, ct) =>
            {
                started.Release();
                await gates[job.UploadOrder].Task.WaitAsync(ct);
                return OkOutcome($"TASK-{job.UploadOrder}");
            },
            results.Enqueue);

        pipeline.JobStarted += (_, _) => clock.NotifyDecodeStarted();
        pipeline.Idle += (_, _) =>
        {
            Interlocked.Increment(ref idleCount);
            clock.NotifyIdle();
            idleSignal.Release();
        };

        try
        {
            pipeline.Enqueue(Job(1));
            Assert.True(await started.WaitAsync(Timeout));
            Assert.True(clock.IsRunning);

            gates[1].SetResult(true);
            await pipeline.WaitIdleAsync(CancellationToken.None).WaitAsync(Timeout);
            Assert.True(await idleSignal.WaitAsync(Timeout), "第一张收尾后没有触发 Idle");
            Assert.False(clock.IsRunning);

            // 空闲后又入队一张：新一轮 JobStarted 必须让时钟重新跑起来，收尾后再停（而不是停在第一轮的 0）。
            pipeline.Enqueue(Job(2));
            Assert.True(await started.WaitAsync(Timeout));
            Assert.True(clock.IsRunning);

            gates[2].SetResult(true);
            await pipeline.WaitIdleAsync(CancellationToken.None).WaitAsync(Timeout);
            Assert.True(await idleSignal.WaitAsync(Timeout), "第二张收尾后没有触发 Idle");

            Assert.Equal(2, Volatile.Read(ref idleCount));
            Assert.Equal(0, pipeline.PendingCount);
            Assert.Equal(2, results.Count);
            Assert.False(clock.IsRunning);
        }
        finally
        {
            foreach (var gate in gates.Values)
            {
                gate.TrySetResult(true);
            }

            await pipeline.WaitIdleAsync(CancellationToken.None).WaitAsync(TimeSpan.FromSeconds(5));
            await pipeline.DisposeAsync();
        }
    }

    private static UploadJob Job(int order, string batchId = "") =>
        new UploadJob($@"C:\fake\images\img{order}.jpg", $"img{order}.jpg", order, batchId);

    private static DecodeOutcome OkOutcome(string text) =>
        new DecodeOutcome(
            ScanStatus.Ok,
            new[] { new BarcodeHit(text, "QR_CODE", 1, 10, 20, 100, 100) },
            FakeElapsedMs,
            false);

    private static int[] Snapshot(List<int> list)
    {
        lock (list)
        {
            return list.ToArray();
        }
    }

    private static byte[] EncodeQr(string text)
    {
        var writer = new BarcodeWriterPixelData
        {
            Format = BarcodeFormat.QR_CODE,
            Options = new QrCodeEncodingOptions
            {
                Width = QrSide,
                Height = QrSide,
                Margin = 4,
                CharacterSet = "UTF-8",
            },
        };

        var pixelData = writer.Write(text);

        Assert.Equal(QrSide, pixelData.Width);
        Assert.Equal(QrSide, pixelData.Height);
        Assert.Equal(QrSide * QrSide * 4, pixelData.Pixels.Length);
        return pixelData.Pixels;
    }
}
