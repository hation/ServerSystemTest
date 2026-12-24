using System.Threading.Channels;
using BarcodeScanGui.Core.Models;
using BarcodeScanGui.Core.Scanning;

namespace BarcodeScanGui.Core.Pipeline;

public sealed class ScanPipeline : IAsyncDisposable
{
    /// <summary>在途像素预算默认值（64MP）：多张高分辨率图同时解码时按 <c>宽×高</c> 加权排队，避免内存峰值随并发线性增长。</summary>
    public const long DefaultPixelBudget = 64_000_000;

    private const int MaxWorkerCount = 8;

    private readonly Channel<UploadJob> _channel;
    private readonly Func<UploadJob, CancellationToken, Task<DecodeOutcome>> _decode;
    private readonly Action<ScanResult> _onResult;
    private readonly Task[] _workers;
    private readonly object _pendingLock = new();
    private readonly SemaphoreSlim? _budgetAvailable;
    private readonly long _pixelBudgetCapacity;
    private readonly Func<UploadJob, long>? _pixelCost;
    private readonly CancellationTokenSource _budgetCancel = new();
    private readonly object _budgetLock = new();
    private TaskCompletionSource? _idleSignal;
    private long _inFlightPixels;
    private int _budgetWaiters;
    private int _pending;
    private int _disposed;
    private int _abandon;

    /// <param name="pixelBudget">在途像素预算（单位：像素），默认 <see cref="DefaultPixelBudget"/>。</param>
    /// <param name="pixelCost">每张图的像素数（<c>宽×高</c>）；为 <c>null</c> 时不做预算限制（旧行为）。</param>
    public ScanPipeline(
        int workerCount,
        Func<UploadJob, CancellationToken, Task<DecodeOutcome>> decode,
        Action<ScanResult> onResult,
        long pixelBudget = DefaultPixelBudget,
        Func<UploadJob, long>? pixelCost = null)
    {
        if (workerCount < 1)
        {
            throw new ArgumentOutOfRangeException(nameof(workerCount), workerCount, "workerCount 必须大于 0。");
        }

        ArgumentNullException.ThrowIfNull(decode);
        ArgumentNullException.ThrowIfNull(onResult);

        _decode = decode;
        _onResult = onResult;
        _pixelCost = pixelCost;
        if (pixelCost is not null)
        {
            // 单张图超过预算时按整份预算独占（否则永远等不到足够的许可而死锁）。
            // 注意：SemaphoreSlim 不支持"按权重获取"，这里用「锁内记账 + 信号量唤醒」实现加权预算。
            _pixelBudgetCapacity = Math.Max(1, pixelBudget);
            _budgetAvailable = new SemaphoreSlim(0, int.MaxValue);
        }

        _channel = Channel.CreateUnbounded<UploadJob>(new UnboundedChannelOptions
        {
            SingleReader = false,
            SingleWriter = false,
        });

        _workers = new Task[workerCount];
        for (var i = 0; i < _workers.Length; i++)
        {
            _workers[i] = Task.Run(WorkerLoopAsync);
        }
    }

    public static int DefaultWorkerCount(int processorCount) => Math.Clamp(processorCount, 2, MaxWorkerCount);

    public int PendingCount => Volatile.Read(ref _pending);

    /// <summary>当前在途解码占用的像素数（未启用预算时恒为 0）。</summary>
    public long InFlightPixels => Interlocked.Read(ref _inFlightPixels);

    public void Enqueue(UploadJob job)
    {
        ArgumentNullException.ThrowIfNull(job);

        lock (_pendingLock)
        {
            if (!_channel.Writer.TryWrite(job))
            {
                throw new ObjectDisposedException(nameof(ScanPipeline));
            }

            _pending++;
            if (_pending == 1)
            {
                _idleSignal = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            }
        }
    }

    public async Task WaitIdleAsync(CancellationToken ct)
    {
        while (true)
        {
            var idleTask = Task.CompletedTask;
            lock (_pendingLock)
            {
                if (_pending == 0)
                {
                    return;
                }

                idleTask = _idleSignal!.Task;
            }

            await idleTask.WaitAsync(ct).ConfigureAwait(false);
        }
    }

    public void CancelPending()
    {
        var dropped = 0;
        while (_channel.Reader.TryRead(out _))
        {
            dropped++;
        }

        if (dropped == 0)
        {
            return;
        }

        TaskCompletionSource? signal = null;
        lock (_pendingLock)
        {
            _pending -= dropped;
            if (_pending == 0)
            {
                signal = _idleSignal;
                _idleSignal = null;
            }
        }

        signal?.TrySetResult();
    }

    /// <summary>正常释放：丢弃排队任务，等在途解码跑完（回调照常上报）。</summary>
    public ValueTask DisposeAsync() => DisposeCoreAsync(abandonInFlight: false);

    /// <summary>
    /// 释放管道。<paramref name="abandonInFlight"/> 为 <c>true</c> 时放弃等待在途解码：
    /// 取消排队任务后立即返回，正在跑的那几张跑完也不再回调（用于关窗/停止时超时兜底）。
    /// </summary>
    public async ValueTask DisposeAsync(bool abandonInFlight)
    {
        await DisposeCoreAsync(abandonInFlight).ConfigureAwait(false);
    }

    private async ValueTask DisposeCoreAsync(bool abandonInFlight)
    {
        if (Interlocked.Exchange(ref _disposed, 1) == 1)
        {
            return;
        }

        if (abandonInFlight)
        {
            Volatile.Write(ref _abandon, 1);
            CancelPending();
            // 放弃在途：唤醒还在等像素预算的 worker，让它们直接退出。
            _budgetCancel.Cancel();
        }

        _channel.Writer.TryComplete();

        if (Volatile.Read(ref _abandon) != 0)
        {
            // 放弃等待：worker 跑完当前一张后读到「管道已结束」自行退出，其迟到结果不再上报。
            return;
        }

        await Task.WhenAll(_workers).ConfigureAwait(false);
    }

    private async Task WorkerLoopAsync()
    {
        await foreach (var job in _channel.Reader.ReadAllAsync().ConfigureAwait(false))
        {
            var allocated = 0L;
            try
            {
                allocated = await AcquirePixelBudgetAsync(job).ConfigureAwait(false);
                var result = await DecodeAsync(job).ConfigureAwait(false);

                if (Volatile.Read(ref _abandon) == 0)
                {
                    try
                    {
                        _onResult(result);
                    }
                    catch (Exception)
                    {
                        // 回调由调用方提供，其异常不得终止 worker。
                    }
                }
            }
            catch (OperationCanceledException) when (_budgetCancel.IsCancellationRequested)
            {
                // 关窗兜底时 worker 立即退出；该任务已出队，必须计入已完成，否则 WaitIdleAsync 永远等不到。
                OnJobReported();
                break;
            }
            finally
            {
                // 异常路径（解码抛错、取消）也必须归还预算，否则后续大图会永久排队。
                ReleasePixelBudget(allocated);
            }

            OnJobReported();
        }
    }

    private async Task<long> AcquirePixelBudgetAsync(UploadJob job)
    {
        var gate = _budgetAvailable;
        var cost = _pixelCost;
        if (gate is null || cost is null)
        {
            return 0;
        }

        var requested = cost(job);
        if (requested <= 0)
        {
            return 0;
        }

        // 单张超过预算时按整份预算独占，避免永远凑不齐许可。
        var weight = Math.Min(requested, _pixelBudgetCapacity);
        while (true)
        {
            lock (_budgetLock)
            {
                if (Interlocked.Read(ref _inFlightPixels) + weight <= _pixelBudgetCapacity)
                {
                    Interlocked.Add(ref _inFlightPixels, weight);
                    return weight;
                }
            }

            // 记一次「有人在等预算」：释放时按等待者数量唤醒，让所有等待者回锁内重新竞争，
            // 否则只唤醒一个会把排队的小图饿死（大图会反复抢走腾出的份额）。
            Interlocked.Increment(ref _budgetWaiters);
            try
            {
                await gate.WaitAsync(_budgetCancel.Token).ConfigureAwait(false);
            }
            finally
            {
                Interlocked.Decrement(ref _budgetWaiters);
            }
        }
    }

    private void ReleasePixelBudget(long allocated)
    {
        if (allocated <= 0 || _budgetAvailable is null)
        {
            return;
        }

        Interlocked.Add(ref _inFlightPixels, -allocated);

        // 唤醒所有等待者重新竞争（可能过唤醒，但每个等待者都会回到锁内重新判断）。
        // 不存在等待者时也至少放 1 个许可，避免刚腾出预算时无人被唤醒（残留许可会被下一个等待者立即消费）。
        _budgetAvailable.Release(Math.Max(1, Volatile.Read(ref _budgetWaiters)));
    }

    private async Task<ScanResult> DecodeAsync(UploadJob job)
    {
        try
        {
            var outcome = await _decode(job, CancellationToken.None).ConfigureAwait(false);
            return new ScanResult(
                job.ImageName,
                job.UploadOrder,
                outcome.Status,
                outcome.Hits,
                null,
                outcome.ElapsedMs,
                job.BatchId);
        }
        catch (Exception ex)
        {
            return new ScanResult(
                job.ImageName,
                job.UploadOrder,
                ScanStatus.DecodeError,
                Array.Empty<BarcodeHit>(),
                ex.Message,
                0,
                job.BatchId);
        }
    }

    private void OnJobReported()
    {
        TaskCompletionSource? signal = null;
        lock (_pendingLock)
        {
            _pending--;
            if (_pending == 0)
            {
                signal = _idleSignal;
                _idleSignal = null;
            }
        }

        signal?.TrySetResult();
    }
}
