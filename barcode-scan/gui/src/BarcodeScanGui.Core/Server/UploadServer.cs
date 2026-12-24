using System.Globalization;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using BarcodeScanGui.Core.Http;
using BarcodeScanGui.Core.Network;
using BarcodeScanGui.Core.Pipeline;

namespace BarcodeScanGui.Core.Server;

/// <summary>
/// 局域网极简 HTTP/1.1 上传服务：TcpListener + 自写请求行/头解析，不依赖 HttpListener 的 URL ACL。
/// 每个连接独立在任务池中处理，accept 循环只在独立 Task 中跑，避免一个慢请求阻塞其它请求。
/// </summary>
public sealed class UploadServer : IAsyncDisposable
{
    private const int MaxHeaderBytes = 16 * 1024;
    private const int UploadBufferSize = 64 * 1024;
    private const int MaxDrainBytes = 2 * 1024 * 1024;
    private const int RejectDrainMaxBytes = 8 * 1024 * 1024;
    private const int StopGraceSeconds = 5;
    private static readonly TimeSpan DrainTimeout = TimeSpan.FromMilliseconds(500);
    private static readonly TimeSpan RejectDrainTimeout = TimeSpan.FromSeconds(5);
    private const string OkJson = "{\"ok\":true}";
    private const string HtmlContentType = "text/html; charset=utf-8";
    private const string TextContentType = "text/plain; charset=utf-8";
    private const string JsonContentType = "application/json; charset=utf-8";

    private static readonly byte[] HeaderTerminator = Encoding.ASCII.GetBytes("\r\n\r\n");

    private readonly UploadServerOptions _options;
    private readonly Action<UploadJob> _onUploaded;
    private readonly Action _onDone;

    // 单一临界区保证 MakeUnique 与落盘之间不会有第二个线程抢同一路径。
    private readonly object _fileLock = new();

    // 在途连接任务，StopAsync/DisposeAsync 时统一取消并等待。
    private readonly object _connectionLock = new();
    private readonly List<Task> _connectionTasks = new();

    private TcpListener? _listener;
    private CancellationTokenSource? _cancellation;
    private Task? _acceptLoop;
    private int _port;
    private int _autoSequence;
    private long _receivedBytes;
    private int _activeRequests;
    private volatile bool _stopping;
    private bool _disposed;

    public UploadServer(UploadServerOptions options, Action<UploadJob> onUploaded, Action onDone)
    {
        _options = options ?? throw new ArgumentNullException(nameof(options));
        _onUploaded = onUploaded ?? throw new ArgumentNullException(nameof(onUploaded));
        _onDone = onDone ?? throw new ArgumentNullException(nameof(onDone));
    }

    /// <summary>实际监听端口，<see cref="StartAsync"/> 成功后才有值；停止后归零。</summary>
    public int Port => Volatile.Read(ref _port);

    /// <summary>已成功落盘的字节总数（界面统计用）。</summary>
    public long ReceivedBytes => Interlocked.Read(ref _receivedBytes);

    /// <summary>
    /// 在途请求数：报文头解析成功后 +1、请求结束 -1（含异常/取消/超时路径）。
    /// 导出前用它确认「慢速上传仍在传输」时不要放行，避免漏图；浏览器空闲连接不计入。
    /// </summary>
    public int ActiveRequestCount => Volatile.Read(ref _activeRequests);

    public Task StartAsync()
    {
        ObjectDisposedException.ThrowIf(_disposed, this);

        if (_listener is not null)
        {
            throw new InvalidOperationException("服务已启动");
        }

        Directory.CreateDirectory(_options.ImagesDirectory);

        var address = ParseBindAddress(_options.BindAddress);
        var listener = Bind(address);

        _stopping = false;
        _listener = listener;
        Interlocked.Exchange(ref _port, ((IPEndPoint)listener.LocalEndpoint).Port);

        _cancellation = new CancellationTokenSource();
        var token = _cancellation.Token;
        _acceptLoop = Task.Run(() => AcceptLoopAsync(listener, token), CancellationToken.None);

        return Task.CompletedTask;
    }

    public async Task StopAsync()
    {
        var listener = _listener;
        var cancellation = _cancellation;
        var acceptLoop = _acceptLoop;

        _listener = null;
        _cancellation = null;
        _acceptLoop = null;
        _stopping = true;

        if (listener is null)
        {
            cancellation?.Dispose();
            await AwaitConnectionsAsync().ConfigureAwait(false);
            Interlocked.Exchange(ref _port, 0);
            return;
        }

        try
        {
            cancellation?.Cancel();
            listener.Stop();

            if (acceptLoop is not null)
            {
                await acceptLoop.ConfigureAwait(false);
            }
        }
        catch (OperationCanceledException)
        {
        }
        catch (ObjectDisposedException)
        {
        }
        finally
        {
            cancellation?.Dispose();
            await AwaitConnectionsAsync().ConfigureAwait(false);
            Interlocked.Exchange(ref _port, 0);
        }
    }

    public async ValueTask DisposeAsync()
    {
        if (_disposed)
        {
            return;
        }

        _disposed = true;
        await StopAsync().ConfigureAwait(false);
    }

    private async Task AwaitConnectionsAsync()
    {
        Task[] pending;
        lock (_connectionLock)
        {
            pending = _connectionTasks.ToArray();
            _connectionTasks.Clear();
        }

        if (pending.Length == 0)
        {
            return;
        }

        // 有界等待：连接侧 token 已被取消，正常会立刻结束；卡住的也不无限等。
        try
        {
            await Task.WhenAll(pending).WaitAsync(TimeSpan.FromSeconds(StopGraceSeconds)).ConfigureAwait(false);
        }
        catch (Exception)
        {
        }
    }

    private static IPAddress ParseBindAddress(string? bindAddress)
    {
        if (string.IsNullOrWhiteSpace(bindAddress))
        {
            return IPAddress.Any;
        }

        if (IPAddress.TryParse(bindAddress.Trim(), out var address))
        {
            return address;
        }

        throw new InvalidOperationException("无效的监听地址: " + bindAddress);
    }

    private TcpListener Bind(IPAddress address)
    {
        // StartPort <= 0 交给系统分配临时端口，主要给测试用，避免固定端口被并发用例抢占。
        if (_options.StartPort <= 0)
        {
            var ephemeral = new TcpListener(address, 0);
            ephemeral.Start();
            return ephemeral;
        }

        var port = PortSelector.Pick(
            _options.StartPort,
            _options.PortAttempts,
            candidate => IsPortFree(address, candidate));

        if (port <= 0)
        {
            throw new InvalidOperationException("端口被占用");
        }

        var listener = new TcpListener(address, port);
        try
        {
            listener.Start();
            return listener;
        }
        catch (SocketException ex)
        {
            listener.Stop();
            throw new InvalidOperationException("端口被占用", ex);
        }
    }

    private static bool IsPortFree(IPAddress address, int port)
    {
        var probe = new TcpListener(address, port);
        try
        {
            probe.Start();
            return true;
        }
        catch (SocketException)
        {
            return false;
        }
        finally
        {
            probe.Stop();
        }
    }

    private async Task AcceptLoopAsync(TcpListener listener, CancellationToken cancellationToken)
    {
        while (!cancellationToken.IsCancellationRequested)
        {
            TcpClient client;
            try
            {
                client = await listener.AcceptTcpClientAsync(cancellationToken).ConfigureAwait(false);
            }
            catch (OperationCanceledException)
            {
                return;
            }
            catch (ObjectDisposedException)
            {
                return;
            }
            catch (SocketException)
            {
                // 只有"本服务主动停止"才算正常退出；其它 SocketException（瞬时故障）继续服务，
                // 加一点退避避免错误态下热循环。
                if (_stopping || cancellationToken.IsCancellationRequested)
                {
                    return;
                }

                await Task.Delay(50, CancellationToken.None).ConfigureAwait(false);
                continue;
            }

            var task = Task.Run(() => HandleClientAsync(client, cancellationToken), CancellationToken.None);
            lock (_connectionLock)
            {
                _connectionTasks.RemoveAll(t => t.IsCompleted);
                _connectionTasks.Add(task);
            }
        }
    }

    private async Task HandleClientAsync(TcpClient client, CancellationToken serviceToken)
    {
        using (client)
        using (var timeout = CancellationTokenSource.CreateLinkedTokenSource(serviceToken))
        {
            var timeoutSeconds = _options.RequestTimeoutSeconds;
            if (timeoutSeconds > 0)
            {
                // 相对 60s 的读超时：客户端半开、只连不发也不会把连接任务挂住。
                timeout.CancelAfter(TimeSpan.FromSeconds(timeoutSeconds));
            }

            var cancellationToken = timeout.Token;
            NetworkStream? stream = null;
            var counted = false;

            try
            {
                client.NoDelay = true;
                stream = client.GetStream();

                var head = await ReadRequestHeadAsync(stream, cancellationToken).ConfigureAwait(false);
                if (head.Status == 431)
                {
                    await WriteAsync(stream, 431, TextContentType, "Request Header Fields Too Large", cancellationToken)
                        .ConfigureAwait(false);
                    return;
                }

                if (head.Request is null)
                {
                    return;
                }

                // 只统计「真实请求」：报文头解析出来后才算在途（进入 +1）。
                // 浏览器预连接/空闲连接不计数，否则导出前的静默等待会被空连接拖到超时。
                Interlocked.Increment(ref _activeRequests);
                counted = true;
                await DispatchAsync(stream, head.Request, cancellationToken).ConfigureAwait(false);
            }
            catch (OperationCanceledException)
            {
                // 服务停止或请求超时：正常收尾，不写响应。
            }
            catch (Exception)
            {
                // 单请求异常不向上抛（否则会影响 accept 循环），但尽力回写 500 让客户端可判读。
                await TryWriteInternalErrorAsync(stream).ConfigureAwait(false);
            }
            finally
            {
                if (counted)
                {
                    Interlocked.Decrement(ref _activeRequests);
                }
            }
        }
    }

    private static async Task TryWriteInternalErrorAsync(Stream? stream)
    {
        if (stream is null)
        {
            return;
        }

        try
        {
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(2));
            await WriteAsync(stream, 500, TextContentType, "Internal Server Error", cts.Token).ConfigureAwait(false);
        }
        catch (Exception)
        {
            // 连接已断/写不出去时只能放弃。
        }
    }

    private async Task DispatchAsync(Stream stream, RequestHead head, CancellationToken cancellationToken)
    {
        var line = head.Line;
        if (line.IsMalformed)
        {
            await WriteAsync(stream, 400, TextContentType, "Bad Request", cancellationToken).ConfigureAwait(false);
            return;
        }

        var query = QueryString.Parse(line.RawQuery);
        var tokenValid = UploadToken.FixedTimeEquals(
            _options.Token,
            query.TryGetValue("t", out var token) ? token : null);

        switch (line.Path)
        {
            case "/":
                if (line.Method != "GET")
                {
                    await WriteAsync(stream, 405, TextContentType, "Method Not Allowed", cancellationToken).ConfigureAwait(false);
                    return;
                }

                if (!tokenValid)
                {
                    await WriteAsync(stream, 403, TextContentType, "token 无效", cancellationToken).ConfigureAwait(false);
                    return;
                }

                await WriteAsync(stream, 200, HtmlContentType, _options.UploadPageHtml ?? string.Empty, cancellationToken)
                    .ConfigureAwait(false);
                return;

            case "/ping":
                if (line.Method != "GET")
                {
                    await WriteAsync(stream, 405, TextContentType, "Method Not Allowed", cancellationToken).ConfigureAwait(false);
                    return;
                }

                if (!tokenValid)
                {
                    await WriteAsync(stream, 403, TextContentType, "token 无效", cancellationToken).ConfigureAwait(false);
                    return;
                }

                await WriteAsync(stream, 200, JsonContentType, OkJson, cancellationToken).ConfigureAwait(false);
                return;

            case "/upload":
                if (line.Method != "POST")
                {
                    await WriteAsync(stream, 405, TextContentType, "Method Not Allowed", cancellationToken).ConfigureAwait(false);
                    return;
                }

                if (!tokenValid)
                {
                    await WriteAsync(stream, 403, TextContentType, "token 无效", cancellationToken).ConfigureAwait(false);
                    return;
                }

                await HandleUploadAsync(stream, head, query, cancellationToken).ConfigureAwait(false);
                return;

            case "/done":
                if (line.Method != "POST")
                {
                    await WriteAsync(stream, 405, TextContentType, "Method Not Allowed", cancellationToken).ConfigureAwait(false);
                    return;
                }

                if (!tokenValid)
                {
                    await WriteAsync(stream, 403, TextContentType, "token 无效", cancellationToken).ConfigureAwait(false);
                    return;
                }

                _onDone();
                await WriteAsync(stream, 200, JsonContentType, OkJson, cancellationToken).ConfigureAwait(false);
                return;

            default:
                await WriteAsync(stream, 404, TextContentType, "Not Found", cancellationToken).ConfigureAwait(false);
                return;
        }
    }

    private async Task HandleUploadAsync(
        Stream stream,
        RequestHead head,
        IReadOnlyDictionary<string, string> query,
        CancellationToken cancellationToken)
    {
        // chunked 请求体不做解析：无法预判大小、也无法在超限时"立即拒绝"，直接拒绝不落盘。
        if (head.IsChunked)
        {
            await WriteAsync(stream, 400, TextContentType, "不支持 Transfer-Encoding: chunked，请使用 Content-Length", cancellationToken)
                .ConfigureAwait(false);
            await DrainRequestBodyAsync(stream, cancellationToken).ConfigureAwait(false);
            return;
        }

        if (head.HasContentLength && head.ContentLength < 0)
        {
            await WriteAsync(stream, 400, TextContentType, "Content-Length 无效", cancellationToken).ConfigureAwait(false);
            await DrainRequestBodyAsync(stream, cancellationToken).ConfigureAwait(false);
            return;
        }

        if (!head.HasContentLength || head.ContentLength == 0)
        {
            await WriteAsync(stream, 400, TextContentType, "Content-Length 缺失或为 0", cancellationToken).ConfigureAwait(false);
            await DrainRequestBodyAsync(stream, cancellationToken).ConfigureAwait(false);
            return;
        }

        // 超限立即拒绝，不读 body、不落盘：按 Content-Length 预判，避免白占磁盘与带宽。
        // 这是唯一的「超限」判定点（请求体读取阶段只按 Content-Length 精确拷贝，不会越界）。
        if (head.ContentLength > _options.MaxBodyBytes)
        {
            await WriteAsync(stream, 413, TextContentType, "文件过大", cancellationToken).ConfigureAwait(false);
            // 先写响应再收尾：按剩余 Content-Length 尽量 drain（有 5 秒与字节上限），
            // 避免浏览器还在传 body 时直接断开导致它读不到 413。
            await DrainRejectedBodyAsync(stream, head.ContentLength - head.PreReadBody.Length, cancellationToken)
                .ConfigureAwait(false);
            return;
        }

        var rawName = query.TryGetValue("name", out var name) ? name : string.Empty;
        var normalizedName = FileNameNormalizer.Normalize(rawName);

        string savedName;
        string savedPath;
        FileStream file;
        lock (_fileLock)
        {
            savedName = FileNameNormalizer.MakeUnique(normalizedName, EnumerateExistingNames());
            savedPath = Path.Combine(_options.ImagesDirectory, savedName);

            // 「选名 + 建文件」必须在同一临界区内：CreateNew 再兜一层，并发同名既不会互相覆盖，
            // 也不会因为文件尚未写完而被后来的请求认为是"不存在"。真正的写盘在锁外进行。
            file = new FileStream(
                savedPath,
                FileMode.CreateNew,
                FileAccess.Write,
                FileShare.None,
                UploadBufferSize,
                FileOptions.Asynchronous | FileOptions.SequentialScan);
        }

        long written;
        try
        {
            written = await WriteBodyToFileAsync(stream, head, file, cancellationToken).ConfigureAwait(false);

            // 回调前关闭文件：调用方拿到路径就要能读到完整内容。
            await file.DisposeAsync().ConfigureAwait(false);
        }
        catch (Exception)
        {
            // 客户端中途断开 / 超时 / 磁盘错误：一律删掉半成品，绝不回调。
            await DiscardPartialFileAsync(file, savedPath).ConfigureAwait(false);
            throw;
        }

        Interlocked.Add(ref _receivedBytes, written);

        var uploadOrder = query.TryGetValue("seq", out var rawSeq)
            && int.TryParse(rawSeq, NumberStyles.Integer, CultureInfo.InvariantCulture, out var seq)
            && seq > 0
                ? seq
                : Interlocked.Increment(ref _autoSequence);

        _onUploaded(new UploadJob(savedPath, savedName, uploadOrder));

        var payload = "{\"ok\":true,\"name\":" + JsonSerializer.Serialize(savedName) + "}";
        await WriteAsync(stream, 200, JsonContentType, payload, cancellationToken).ConfigureAwait(false);
    }

    private IEnumerable<string> EnumerateExistingNames() =>
        Directory.EnumerateFiles(_options.ImagesDirectory)
            .Select(Path.GetFileName)
            .Where(name => name is not null)
            .Select(name => name!);

    /// <summary>拒绝请求体（400）后尽力吸收客户端已在发送的数据，避免其读到连接重置（无长度信息，只看时间预算）。</summary>
    private static Task DrainRequestBodyAsync(Stream stream, CancellationToken cancellationToken) =>
        DrainAsync(stream, long.MaxValue, MaxDrainBytes, DrainTimeout, cancellationToken);

    /// <summary>
    /// 413 预判后的收尾：响应已经写出去，再按 Content-Length 剩余量尽量读完（不超过 5 秒、不超过字节上限），
    /// 让客户端能读到 413 而不是连接重置；超时或超量立即关连接。
    /// </summary>
    private static Task DrainRejectedBodyAsync(Stream stream, long remainingBytes, CancellationToken cancellationToken) =>
        DrainAsync(stream, remainingBytes, RejectDrainMaxBytes, RejectDrainTimeout, cancellationToken);

    private static async Task DrainAsync(
        Stream stream,
        long remainingBytes,
        int maxBytes,
        TimeSpan timeout,
        CancellationToken cancellationToken)
    {
        if (remainingBytes <= 0)
        {
            return;
        }

        try
        {
            using var budget = new CancellationTokenSource(timeout);
            using var linked = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken, budget.Token);
            var buffer = new byte[8192];
            var limit = Math.Min(remainingBytes, maxBytes);
            long total = 0;
            while (total < limit)
            {
                var read = await stream
                    .ReadAsync(buffer.AsMemory(0, (int)Math.Min(buffer.Length, limit - total)), linked.Token)
                    .ConfigureAwait(false);
                if (read == 0)
                {
                    return;
                }

                total += read;
            }
        }
        catch (Exception)
        {
            // drain 只为体面收尾：读超时、客户端已断、被停止取消都直接放弃。
        }
    }

    /// <summary>
    /// 边读边写：头部解析时顺带读到的 body 前缀先落盘，其余按 64KB 分片流式拷贝，
    /// 内存只保留一个分片缓冲区，不随文件体积增长。返回实际落盘字节数。
    /// <para>只按 Content-Length 精确拷贝：Content-Length 超上限的请求已在进入前 413 拒绝，
    /// 因此这里不需要再判越界（头部顺带多读到的字节直接丢弃，连接随后关闭）。</para>
    /// </summary>
    private async Task<long> WriteBodyToFileAsync(
        Stream stream,
        RequestHead head,
        FileStream file,
        CancellationToken cancellationToken)
    {
        var contentLength = head.ContentLength;
        var buffer = new byte[UploadBufferSize];
        long written = 0;

        if (head.PreReadBody.Length > 0)
        {
            // 头部解析顺带多读的前缀可能超过 Content-Length（客户端多发/流水线请求）：只取属于本次请求体的部分。
            var prefix = head.PreReadBody.AsMemory(0, (int)Math.Min(head.PreReadBody.Length, contentLength));
            await file.WriteAsync(prefix, cancellationToken).ConfigureAwait(false);
            written = prefix.Length;
        }

        while (written < contentLength)
        {
            var read = await stream
                .ReadAsync(buffer.AsMemory(0, (int)Math.Min(buffer.Length, contentLength - written)), cancellationToken)
                .ConfigureAwait(false);
            if (read == 0)
            {
                // 客户端提前断开：body 不完整，请求按失败收尾（半成品由调用方删除）。
                throw new EndOfStreamException("请求体未接收完整");
            }

            await file.WriteAsync(buffer.AsMemory(0, read), cancellationToken).ConfigureAwait(false);
            written += read;
        }

        return written;
    }

    /// <summary>关闭并删除上传过程中产生的半成品文件；文件已释放或删除失败都不影响收尾。</summary>
    private static async Task DiscardPartialFileAsync(FileStream file, string path)
    {
        try
        {
            await file.DisposeAsync().ConfigureAwait(false);
        }
        catch (Exception)
        {
            // 已经释放或底层已出错：后面照样尝试删除文件。
        }

        try
        {
            File.Delete(path);
        }
        catch (IOException)
        {
        }
        catch (UnauthorizedAccessException)
        {
        }
    }

    private static async Task<HeadReadResult> ReadRequestHeadAsync(Stream stream, CancellationToken cancellationToken)
    {
        var buffer = new byte[8192];
        using var collected = new MemoryStream();

        while (true)
        {
            var read = await stream.ReadAsync(buffer.AsMemory(), cancellationToken).ConfigureAwait(false);
            if (read == 0)
            {
                return HeadReadResult.None;
            }

            collected.Write(buffer, 0, read);
            if (collected.Length > MaxHeaderBytes)
            {
                // 头部超限显式回 431，不再静默断开。
                return HeadReadResult.TooLarge;
            }

            var all = collected.ToArray();
            var index = IndexOfHeaderTerminator(all);
            if (index < 0)
            {
                continue;
            }

            var headText = Encoding.ASCII.GetString(all, 0, index);
            var leftoverLength = all.Length - index - HeaderTerminator.Length;
            var leftover = new byte[leftoverLength];
            Array.Copy(all, index + HeaderTerminator.Length, leftover, 0, leftoverLength);

            return new HeadReadResult(ParseHead(headText, leftover), 0);
        }
    }

    private static int IndexOfHeaderTerminator(byte[] bytes)
    {
        for (var i = 0; i <= bytes.Length - HeaderTerminator.Length; i++)
        {
            var matched = true;
            for (var j = 0; j < HeaderTerminator.Length; j++)
            {
                if (bytes[i + j] != HeaderTerminator[j])
                {
                    matched = false;
                    break;
                }
            }

            if (matched)
            {
                return i;
            }
        }

        return -1;
    }

    private static RequestHead ParseHead(string headText, byte[] preReadBody)
    {
        var lines = headText.Split("\r\n");
        var requestLine = HttpRequestLine.Parse(lines.Length > 0 ? lines[0] : string.Empty);

        var headers = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        for (var i = 1; i < lines.Length; i++)
        {
            var separator = lines[i].IndexOf(':');
            if (separator <= 0)
            {
                continue;
            }

            var key = lines[i][..separator].Trim();
            var value = lines[i][(separator + 1)..].Trim();
            headers[key] = value;
        }

        var hasContentLength = headers.TryGetValue("Content-Length", out var rawLength);
        long contentLength = 0;
        if (hasContentLength)
        {
            contentLength = long.TryParse(rawLength, NumberStyles.Integer, CultureInfo.InvariantCulture, out var parsed)
                ? parsed
                : -1;
        }

        var isChunked = headers.TryGetValue("Transfer-Encoding", out var transferEncoding)
            && transferEncoding.Contains("chunked", StringComparison.OrdinalIgnoreCase);

        return new RequestHead(requestLine, contentLength, hasContentLength, isChunked, preReadBody);
    }

    private static async Task WriteAsync(
        Stream stream,
        int status,
        string contentType,
        string body,
        CancellationToken cancellationToken)
    {
        var bodyBytes = Encoding.UTF8.GetBytes(body);
        var head = "HTTP/1.1 " + status + " " + ReasonPhrase(status) + "\r\n"
            + "Content-Type: " + contentType + "\r\n"
            + "Content-Length: " + bodyBytes.Length + "\r\n"
            + "Cache-Control: no-store\r\n"
            + "Connection: close\r\n\r\n";

        await stream.WriteAsync(Encoding.ASCII.GetBytes(head), cancellationToken).ConfigureAwait(false);
        if (bodyBytes.Length > 0)
        {
            await stream.WriteAsync(bodyBytes, cancellationToken).ConfigureAwait(false);
        }
    }

    private static string ReasonPhrase(int status) => status switch
    {
        200 => "OK",
        400 => "Bad Request",
        403 => "Forbidden",
        404 => "Not Found",
        405 => "Method Not Allowed",
        413 => "Payload Too Large",
        431 => "Request Header Fields Too Large",
        500 => "Internal Server Error",
        _ => "Error",
    };

    private sealed record RequestHead(
        HttpRequestLine Line,
        long ContentLength,
        bool HasContentLength,
        bool IsChunked,
        byte[] PreReadBody);

    /// <summary>头部读取结果：Status=0 表示正常（Request 可能为 null 表示客户端提前断开），431 表示头部超限。</summary>
    private readonly record struct HeadReadResult(RequestHead? Request, int Status)
    {
        public static readonly HeadReadResult None = new(null, 0);

        public static readonly HeadReadResult TooLarge = new(null, 431);
    }
}
