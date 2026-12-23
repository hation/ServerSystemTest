using System.Threading.Channels;
using BarcodeScanGui.Core.Models;
using BarcodeScanGui.Core.Scanning;

namespace BarcodeScanGui.Core.Pipeline;

public sealed class ScanPipeline : IAsyncDisposable
{
    private readonly Channel<UploadJob> _channel;
    private readonly Func<UploadJob, CancellationToken, Task<DecodeOutcome>> _decode;
    private readonly Action<ScanResult> _onResult;
    private readonly Task[] _workers;
    private readonly object _pendingLock = new();
    private TaskCompletionSource? _idleSignal;
    private int _pending;
    private int _disposed;

    public ScanPipeline(
        int workerCount,
        Func<UploadJob, CancellationToken, Task<DecodeOutcome>> decode,
        Action<ScanResult> onResult)
    {
        if (workerCount < 1)
        {
            throw new ArgumentOutOfRangeException(nameof(workerCount), workerCount, "workerCount 必须大于 0。");
        }

        ArgumentNullException.ThrowIfNull(decode);
        ArgumentNullException.ThrowIfNull(onResult);

        _decode = decode;
        _onResult = onResult;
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

    public static int DefaultWorkerCount(int processorCount) => Math.Clamp(processorCount / 2, 2, 6);

    public int PendingCount => Volatile.Read(ref _pending);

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

    public async ValueTask DisposeAsync()
    {
        if (Interlocked.Exchange(ref _disposed, 1) == 1)
        {
            return;
        }

        _channel.Writer.TryComplete();
        await Task.WhenAll(_workers).ConfigureAwait(false);
    }

    private async Task WorkerLoopAsync()
    {
        await foreach (var job in _channel.Reader.ReadAllAsync().ConfigureAwait(false))
        {
            var result = await DecodeAsync(job).ConfigureAwait(false);

            try
            {
                _onResult(result);
            }
            catch (Exception)
            {
                // 回调由调用方提供，其异常不得终止 worker。
            }

            OnJobReported();
        }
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
                outcome.ElapsedMs);
        }
        catch (Exception ex)
        {
            return new ScanResult(
                job.ImageName,
                job.UploadOrder,
                ScanStatus.DecodeError,
                Array.Empty<BarcodeHit>(),
                ex.Message,
                0);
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
