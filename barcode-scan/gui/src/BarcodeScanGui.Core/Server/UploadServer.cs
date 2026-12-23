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
    private const long MaxBufferedBodyBytes = 64L * 1024 * 1024;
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

    private TcpListener? _listener;
    private CancellationTokenSource? _cancellation;
    private Task? _acceptLoop;
    private int _port;
    private int _autoSequence;
    private long _receivedBytes;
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

        if (listener is null)
        {
            cancellation?.Dispose();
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
                return;
            }

            _ = Task.Run(() => HandleClientAsync(client, cancellationToken), CancellationToken.None);
        }
    }

    private async Task HandleClientAsync(TcpClient client, CancellationToken cancellationToken)
    {
        using (client)
        {
            try
            {
                client.NoDelay = true;
                using var stream = client.GetStream();

                var head = await ReadRequestHeadAsync(stream, cancellationToken).ConfigureAwait(false);
                if (head is null)
                {
                    return;
                }

                await DispatchAsync(stream, head, cancellationToken).ConfigureAwait(false);
            }
            catch (Exception)
            {
                // 单个请求的异常（客户端中断、落盘失败等）不外抛，避免影响 accept 循环与进程稳定性。
            }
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
        if (head.ContentLength < 0)
        {
            await WriteAsync(stream, 400, TextContentType, "Content-Length 无效", cancellationToken).ConfigureAwait(false);
            return;
        }

        // 超限立即拒绝，不读 body、不落盘。
        if (head.ContentLength > _options.MaxBodyBytes || head.ContentLength > MaxBufferedBodyBytes)
        {
            await WriteAsync(stream, 413, TextContentType, "文件过大", cancellationToken).ConfigureAwait(false);
            return;
        }

        var body = await ReadBodyAsync(stream, head.PreReadBody, (int)head.ContentLength, cancellationToken)
            .ConfigureAwait(false);

        var rawName = query.TryGetValue("name", out var name) ? name : string.Empty;
        var normalizedName = FileNameNormalizer.Normalize(rawName);

        string savedName;
        string savedPath;
        lock (_fileLock)
        {
            savedName = FileNameNormalizer.MakeUnique(normalizedName, EnumerateExistingNames());
            savedPath = Path.Combine(_options.ImagesDirectory, savedName);

            // lock 内不能 await：这里用同步写，保证「选名 + 落盘」在同一临界区内完成。
            File.WriteAllBytes(savedPath, body);
        }

        Interlocked.Add(ref _receivedBytes, body.Length);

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

    private static async Task<byte[]> ReadBodyAsync(
        Stream stream,
        byte[] preRead,
        int contentLength,
        CancellationToken cancellationToken)
    {
        var body = new byte[contentLength];
        var copied = Math.Min(preRead.Length, contentLength);
        if (copied > 0)
        {
            Array.Copy(preRead, body, copied);
        }

        var remaining = contentLength - copied;
        if (remaining > 0)
        {
            await stream.ReadExactlyAsync(body.AsMemory(copied, remaining), cancellationToken).ConfigureAwait(false);
        }

        return body;
    }

    private static async Task<RequestHead?> ReadRequestHeadAsync(Stream stream, CancellationToken cancellationToken)
    {
        var buffer = new byte[8192];
        using var collected = new MemoryStream();

        while (true)
        {
            var read = await stream.ReadAsync(buffer.AsMemory(), cancellationToken).ConfigureAwait(false);
            if (read == 0)
            {
                return null;
            }

            collected.Write(buffer, 0, read);
            if (collected.Length > MaxHeaderBytes)
            {
                return null;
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

            return ParseHead(headText, leftover);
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

        long contentLength = 0;
        if (headers.TryGetValue("Content-Length", out var rawLength))
        {
            contentLength = long.TryParse(rawLength, NumberStyles.Integer, CultureInfo.InvariantCulture, out var parsed)
                ? parsed
                : -1;
        }

        return new RequestHead(requestLine, contentLength, preReadBody);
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
        _ => "Error",
    };

    private sealed record RequestHead(HttpRequestLine Line, long ContentLength, byte[] PreReadBody);
}
