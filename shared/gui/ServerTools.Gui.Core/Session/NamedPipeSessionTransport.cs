using System.IO.Pipes;
using System.Text;

namespace ServerTools.Gui.Core.Session;

/// <summary>
/// GUI 侧的命名管道服务端实现：<see cref="NamedPipeServerStream"/>（<see cref="PipeDirection.InOut"/>、异步、单实例）。
/// <para>三条硬性约定，全部落在这里，不指望上层补救：</para>
/// <list type="number">
/// <item><b>行缓冲读</b>：遇 <c>\n</c> 才成行（可跨多次 Read），容忍 <c>\r\n</c>；EOF 时残留的半行直接丢弃，
/// 绝不把半行交给上层——半行交上去会被解码器判 <c>EBADJSON</c>，把「对端断开」误报成「对端乱写」。</item>
/// <item><b>超长行</b>：累计字符数超过 <see cref="SessionProtocol.MaxLineChars"/> 即返回
/// <see cref="SessionErrorCodes.LineTooLong"/>，并在后续字节里一直丢弃到下一个 <c>\n</c>，
/// 既不无限占内存，也不会让一行的尾巴被当成下一行。</item>
/// <item><b>不写 BOM</b>：UTF-8 编码显式 <c>new UTF8Encoding(false)</c>（与 ps1 侧对齐，见设计稿 §9）。</item>
/// </list>
/// </summary>
public sealed class NamedPipeSessionTransport : ISessionTransport
{
    private const int DefaultBufferBytes = 4096;

    private readonly NamedPipeServerStream _pipe;
    private readonly Decoder _decoder;
    private readonly byte[] _byteBuffer;
    private readonly char[] _charBuffer;
    private readonly StringBuilder _pending = new();
    private readonly SemaphoreSlim _readLock = new(1, 1);
    private readonly SemaphoreSlim _writeLock = new(1, 1);
    private readonly int _maxLineChars;

    private bool _eof;
    private bool _discarding;
    private bool _disposed;

    /// <summary>
    /// 创建并开始监听管道。此时 worker 尚未连入——<see cref="WaitForConnectionAsync"/> 负责等待。
    /// 同名管道已被占用时构造函数抛 <see cref="IOException"/>（这是期望行为：管道名重复本身就是缺陷）。
    /// </summary>
    /// <param name="pipeName">裸管道名（不含 <c>\\.\pipe\</c>）。</param>
    /// <param name="maxLineChars">单行字符数上限。</param>
    /// <param name="bufferBytes">读写缓冲字节数。</param>
    public NamedPipeSessionTransport(
        string pipeName,
        int maxLineChars = SessionProtocol.MaxLineChars,
        int bufferBytes = DefaultBufferBytes)
    {
        if (string.IsNullOrWhiteSpace(pipeName))
        {
            throw new ArgumentException("管道名不能为空。", nameof(pipeName));
        }

        PipeName = pipeName;
        _maxLineChars = maxLineChars > 0 ? maxLineChars : SessionProtocol.MaxLineChars;
        _byteBuffer = new byte[bufferBytes > 0 ? bufferBytes : DefaultBufferBytes];
        _charBuffer = new char[_byteBuffer.Length];
        // 与 SessionJsonLines 使用同一个「不写 BOM」编码实例：两侧 BOM 处理只有一处定义
        _decoder = SessionJsonLines.Utf8NoBom.GetDecoder();
        _pipe = new NamedPipeServerStream(
            pipeName,
            PipeDirection.InOut,
            maxNumberOfServerInstances: 1,
            PipeTransmissionMode.Byte,
            PipeOptions.Asynchronous,
            _byteBuffer.Length,
            _byteBuffer.Length);
    }

    /// <inheritdoc />
    public string PipeName { get; }

    /// <inheritdoc />
    public bool IsConnected
    {
        get
        {
            try
            {
                return !_disposed && _pipe.IsConnected;
            }
            catch (ObjectDisposedException)
            {
                return false;
            }
        }
    }

    /// <inheritdoc />
    public async Task WaitForConnectionAsync(int timeoutMs, CancellationToken cancellationToken)
    {
        ObjectDisposedException.ThrowIf(_disposed, this);

        var waitMs = timeoutMs > 0 ? timeoutMs : SessionHostOptions.DefaultStartTimeoutMs;
        using var linked = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        var connectTask = _pipe.WaitForConnectionAsync(linked.Token);
        var timeoutTask = Task.Delay(waitMs, linked.Token);

        var finished = await Task.WhenAny(connectTask, timeoutTask).ConfigureAwait(false);
        if (finished == connectTask)
        {
            linked.Cancel(); // 收掉 timeoutTask，避免残留计时器
            try
            {
                await connectTask.ConfigureAwait(false);
                return;
            }
            catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
            {
                Dispose();
                throw;
            }
            catch (Exception ex)
            {
                Dispose();
                throw new SessionTransportException(
                    SessionErrorCodes.HostDown, $"等待 worker 连入管道失败：{ex.Message}", ex);
            }
        }

        linked.Cancel();
        // 超时分支不会再 await connectTask：必须显式观察它，否则它若以异常结束就是「未观察的任务异常」
        _ = connectTask.ContinueWith(
            static task => _ = task.Exception,
            CancellationToken.None,
            TaskContinuationOptions.OnlyOnFaulted | TaskContinuationOptions.ExecuteSynchronously,
            TaskScheduler.Default);
        // 超时即关管道：否则同名管道实例会一直挂着「等连入」状态，下一次冷启动建不出来
        Dispose();
        throw new SessionTransportException(
            SessionErrorCodes.Timeout, $"等待 worker 连入管道超时（{waitMs}ms）：{PipeName}");
    }

    /// <inheritdoc />
    public async Task<SessionReadResult> ReadLineAsync(CancellationToken cancellationToken)
    {
        ObjectDisposedException.ThrowIf(_disposed, this);

        await _readLock.WaitAsync(cancellationToken).ConfigureAwait(false);
        try
        {
            while (true)
            {
                if (TryTakeLine(out var buffered))
                {
                    return buffered;
                }

                if (_eof)
                {
                    return SessionReadResult.EndOfStream();
                }

                int read;
                try
                {
                    read = await _pipe.ReadAsync(_byteBuffer, cancellationToken).ConfigureAwait(false);
                }
                catch (OperationCanceledException)
                {
                    throw;
                }
                catch (Exception)
                {
                    // 管道断开（对方退出/被 Kill）统一按 EOF 上报：会话层只关心「worker 没了」
                    _eof = true;
                    _pending.Clear();
                    return SessionReadResult.EndOfStream();
                }

                if (read <= 0)
                {
                    _eof = true;
                    // EOF 时的半行不交给上层（不完整的一行没有语义）
                    _pending.Clear();
                    return SessionReadResult.EndOfStream();
                }

                AppendChunk(read);
            }
        }
        finally
        {
            _readLock.Release();
        }
    }

    /// <inheritdoc />
    public async Task WriteLineAsync(string line, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(line);
        ObjectDisposedException.ThrowIf(_disposed, this);

        var bytes = SessionJsonLines.EncodeUtf8Line(line);
        await _writeLock.WaitAsync(cancellationToken).ConfigureAwait(false);
        try
        {
            await _pipe.WriteAsync(bytes, cancellationToken).ConfigureAwait(false);
            await _pipe.FlushAsync(cancellationToken).ConfigureAwait(false);
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception ex)
        {
            throw new SessionTransportException(
                SessionErrorCodes.HostDown, $"写管道失败（worker 可能已退出）：{ex.Message}", ex);
        }
        finally
        {
            _writeLock.Release();
        }
    }

    /// <summary>关闭管道；幂等。不 Dispose 两个信号量：可能在读/写中被等待，提前释放反而制造噪声异常。</summary>
    public void Dispose()
    {
        if (_disposed)
        {
            return;
        }

        _disposed = true;
        try
        {
            _pipe.Dispose();
        }
        catch
        {
            // 关闭期的异常没有补救手段，也不该影响会话收尾
        }
    }

    /// <summary>把刚读到的字节解码后追加进行缓冲（丢弃模式下只找行尾 <c>\n</c>，其余全丢）。</summary>
    private void AppendChunk(int byteCount)
    {
        var chars = _decoder.GetChars(_byteBuffer, 0, byteCount, _charBuffer, 0);
        for (var i = 0; i < chars; i++)
        {
            var c = _charBuffer[i];
            if (_discarding)
            {
                if (c == '\n')
                {
                    _discarding = false;
                }

                continue;
            }

            _pending.Append(c);
        }
    }

    /// <summary>从行缓冲取出一条完整行；超长行返回协议错误并清空缓冲。</summary>
    private bool TryTakeLine(out SessionReadResult result)
    {
        result = default;
        for (var i = 0; i < _pending.Length; i++)
        {
            if (_pending[i] != '\n')
            {
                continue;
            }

            if (i > _maxLineChars)
            {
                _pending.Remove(0, i + 1);
                result = SessionReadResult.Failure(
                    SessionErrorCodes.LineTooLong, $"单行超过上限：>{_maxLineChars} 字符，该行已丢弃。");
                return true;
            }

            var line = _pending.ToString(0, i);
            _pending.Remove(0, i + 1);
            result = SessionReadResult.Success(line);
            return true;
        }

        if (_pending.Length <= _maxLineChars)
        {
            return false;
        }

        // 没有行尾却已超限：整行作废，后续字节一律丢到下一个 \n
        _pending.Clear();
        _discarding = true;
        result = SessionReadResult.Failure(
            SessionErrorCodes.LineTooLong, $"单行超过上限：>{_maxLineChars} 字符，剩余部分已丢弃。");
        return true;
    }
}
