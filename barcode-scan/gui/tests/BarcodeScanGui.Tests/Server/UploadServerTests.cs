using System.Net;
using System.Net.Http;
using System.Net.Sockets;
using System.Text;
using BarcodeScanGui.Core.Export;
using BarcodeScanGui.Core.Pipeline;
using BarcodeScanGui.Core.Server;

namespace BarcodeScanGui.Tests.Server;

public class UploadServerTests
{
    private const string Token = "testtoken123";
    private const string Html = "<html><body><h1>上传</h1></body></html>";

    [Fact]
    public async Task GetPage_WithWrongToken_Returns403AndNoHtml()
    {
        await using var harness = await StartAsync();

        using var response = await harness.Client.GetAsync("/?t=wrongtoken123");
        var body = await response.Content.ReadAsStringAsync();

        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
        Assert.DoesNotContain("<html", body);
    }

    [Fact]
    public async Task GetPage_WithCorrectToken_ReturnsUploadPage()
    {
        await using var harness = await StartAsync();

        using var response = await harness.Client.GetAsync("/?t=" + Token);
        var body = await response.Content.ReadAsStringAsync();

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.Equal("text/html; charset=utf-8", response.Content.Headers.ContentType?.ToString());
        Assert.Equal(Html, body);
    }

    [Fact]
    public async Task Ping_ReturnsOkJson()
    {
        await using var harness = await StartAsync();

        using var response = await harness.Client.GetAsync("/ping?t=" + Token);
        var body = await response.Content.ReadAsStringAsync();

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.Equal("{\"ok\":true}", body);
    }

    [Fact]
    public async Task Upload_WithSeq_SavesNormalizedFileAndReportsOrder()
    {
        await using var harness = await StartAsync();
        var payload = Enumerable.Range(0, 100).Select(i => (byte)i).ToArray();

        using var response = await PostAsync(harness, "/upload?t=" + Token + "&name=IMG_0001.JPG&seq=3", payload);
        var body = await response.Content.ReadAsStringAsync();

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.Contains("\"name\":\"IMG_0001.jpg\"", body);

        var savedPath = Path.Combine(harness.ImagesDirectory, "IMG_0001.jpg");
        Assert.True(File.Exists(savedPath));
        Assert.Equal(payload, await File.ReadAllBytesAsync(savedPath));

        var job = Assert.Single(harness.Uploaded);
        Assert.Equal(savedPath, job.FilePath);
        Assert.Equal("IMG_0001.jpg", job.ImageName);
        Assert.Equal(3, job.UploadOrder);
    }

    [Fact]
    public async Task Upload_DuplicateName_SavesUniqueFileAndKeepsOriginal()
    {
        await using var harness = await StartAsync();
        var first = Enumerable.Repeat((byte)0x11, 100).ToArray();
        var second = Enumerable.Repeat((byte)0x22, 100).ToArray();

        using var firstResponse = await PostAsync(harness, "/upload?t=" + Token + "&name=IMG_0001.JPG&seq=1", first);
        var firstBody = await firstResponse.Content.ReadAsStringAsync();
        Assert.Equal(HttpStatusCode.OK, firstResponse.StatusCode);
        Assert.Contains("\"name\":\"IMG_0001.jpg\"", firstBody);

        using var secondResponse = await PostAsync(harness, "/upload?t=" + Token + "&name=IMG_0001.JPG&seq=2", second);
        var secondBody = await secondResponse.Content.ReadAsStringAsync();
        Assert.Equal(HttpStatusCode.OK, secondResponse.StatusCode);
        Assert.Contains("\"name\":\"IMG_0001 (2).jpg\"", secondBody);

        Assert.Equal(first, await File.ReadAllBytesAsync(Path.Combine(harness.ImagesDirectory, "IMG_0001.jpg")));
        Assert.Equal(second, await File.ReadAllBytesAsync(Path.Combine(harness.ImagesDirectory, "IMG_0001 (2).jpg")));
        Assert.Equal(2, harness.Uploaded.Count);
    }

    [Fact]
    public async Task Upload_BodyOverLimit_Returns413AndSavesNothing()
    {
        await using var harness = await StartAsync(maxBodyBytes: 1024);
        var payload = new byte[2048];

        using var response = await PostAsync(harness, "/upload?t=" + Token + "&name=IMG_0002.JPG&seq=1", payload);

        Assert.Equal(HttpStatusCode.RequestEntityTooLarge, response.StatusCode);
        Assert.Empty(Directory.GetFiles(harness.ImagesDirectory));
        Assert.Empty(harness.Uploaded);
    }

    [Fact]
    public async Task Upload_WithWrongToken_Returns403AndSavesNothing()
    {
        await using var harness = await StartAsync();

        using var response = await PostAsync(harness, "/upload?t=wrongtoken123&name=IMG_0003.JPG&seq=1", new byte[100]);

        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
        Assert.Empty(Directory.GetFiles(harness.ImagesDirectory));
        Assert.Empty(harness.Uploaded);
    }

    [Fact]
    public async Task Done_InvokesCallbackOnce()
    {
        await using var harness = await StartAsync();

        using var response = await PostAsync(harness, "/done?t=" + Token, Array.Empty<byte>());
        var body = await response.Content.ReadAsStringAsync();

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.Equal("{\"ok\":true}", body);
        Assert.Equal(1, harness.DoneCount);
    }

    [Fact]
    public async Task GetUnknownPath_Returns404()
    {
        await using var harness = await StartAsync();

        using var response = await harness.Client.GetAsync("/nope?t=" + Token);

        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
    }

    [Fact]
    public async Task PostToRoot_Returns405()
    {
        await using var harness = await StartAsync();

        using var response = await PostAsync(harness, "/?t=" + Token, Array.Empty<byte>());

        Assert.Equal(HttpStatusCode.MethodNotAllowed, response.StatusCode);
    }

    [Fact]
    public async Task StopAsync_ReleasesPortAndServerCanRestart()
    {
        await using var harness = await StartAsync();
        var firstPort = harness.Server.Port;
        Assert.True(firstPort > 0);

        await harness.Server.StopAsync();
        Assert.Equal(0, harness.Server.Port);

        // 停止后旧端口不再有监听者：连接应被拒绝。
        await Assert.ThrowsAnyAsync<SocketException>(async () =>
        {
            using var probe = new TcpClient();
            await probe.ConnectAsync(IPAddress.Loopback, firstPort);
        });

        await harness.Server.StartAsync();
        Assert.True(harness.Server.Port > 0);

        using var client = new HttpClient { Timeout = TimeSpan.FromSeconds(10) };
        using var response = await client.GetAsync("http://127.0.0.1:" + harness.Server.Port + "/ping?t=" + Token);
        var body = await response.Content.ReadAsStringAsync();

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.Equal("{\"ok\":true}", body);
    }

    [Fact]
    public async Task Ping_WithWrongToken_Returns403()
    {
        await using var harness = await StartAsync();

        using var response = await harness.Client.GetAsync("/ping?t=wrongtoken123");

        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }

    [Fact]
    public async Task Done_WithWrongToken_Returns403AndNoCallback()
    {
        await using var harness = await StartAsync();

        using var response = await PostAsync(harness, "/done?t=wrongtoken123", Array.Empty<byte>());

        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
        Assert.Equal(0, harness.DoneCount);
    }

    [Fact]
    public async Task Upload_ChunkedWithoutContentLength_Returns400AndSavesNothing()
    {
        await using var harness = await StartAsync();

        var content = new ByteArrayContent(new byte[100]);
        content.Headers.ContentLength = null;
        using var request = new HttpRequestMessage(
            HttpMethod.Post,
            "/upload?t=" + Token + "&name=IMG_0100.JPG")
        {
            Content = content,
        };
        request.Headers.TransferEncodingChunked = true;

        using var response = await harness.Client.SendAsync(request);

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
        Assert.Empty(Directory.GetFiles(harness.ImagesDirectory));
        Assert.Empty(harness.Uploaded);
    }

    [Fact]
    public async Task Upload_ZeroLengthBody_Returns400AndSavesNothing()
    {
        await using var harness = await StartAsync();

        using var response = await PostAsync(
            harness,
            "/upload?t=" + Token + "&name=IMG_0101.JPG",
            Array.Empty<byte>());

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
        Assert.Empty(Directory.GetFiles(harness.ImagesDirectory));
        Assert.Empty(harness.Uploaded);
    }

    [Fact]
    public async Task Upload_TwentyConcurrentSameName_AllFilesUniqueAndIntact()
    {
        await using var harness = await StartAsync();

        var tasks = Enumerable.Range(0, 20).Select(index => UploadOneAsync(harness, index)).ToArray();
        var statuses = await Task.WhenAll(tasks);

        Assert.All(statuses, status => Assert.Equal(HttpStatusCode.OK, status));

        var files = Directory.GetFiles(harness.ImagesDirectory);
        var names = files.Select(Path.GetFileName).ToArray();

        Assert.Equal(20, files.Length);
        Assert.Equal(20, names.Distinct(StringComparer.OrdinalIgnoreCase).Count());
        Assert.Contains("IMG_0200.jpg", names);
        Assert.Equal(20, harness.Uploaded.Count);
        Assert.Equal(
            Enumerable.Range(1, 20).ToArray(),
            harness.Uploaded.Select(job => job.UploadOrder).OrderBy(order => order).ToArray());

        // 无覆盖：每个文件内容都等于它自己那次上传的字节（用不同填充值区分 20 次上传）。
        for (var index = 0; index < 20; index++)
        {
            var expected = Enumerable.Repeat((byte)(index + 1), 64).ToArray();
            Assert.Contains(files, file => File.ReadAllBytes(file).SequenceEqual(expected));
        }
    }

    [Fact]
    public async Task OversizedRequestHead_Returns431()
    {
        await using var harness = await StartAsync();

        using var client = new TcpClient();
        await client.ConnectAsync(IPAddress.Loopback, harness.Server.Port);
        await using var stream = client.GetStream();

        var builder = new StringBuilder("GET /ping?t=" + Token + " HTTP/1.1\r\n");
        // 约 18KB 头部（> 服务端 16KB 上限），控制在单次 socket 发送窗口内，避免客户端写失败。
        for (var i = 0; i < 360; i++)
        {
            builder.Append("X-Pad-").Append(i).Append(": ").Append(new string('a', 40)).Append("\r\n");
        }

        builder.Append("\r\n");
        await stream.WriteAsync(Encoding.ASCII.GetBytes(builder.ToString()));

        using var reader = new StreamReader(stream, Encoding.ASCII);
        var statusLine = await reader.ReadLineAsync();

        Assert.NotNull(statusLine);
        Assert.Contains("431", statusLine);
    }

    [Fact]
    public async Task ExportSettle_WaitsForStillTransferringUpload()
    {
        await using var harness = await StartAsync();
        var settleWindow = TimeSpan.FromMilliseconds(100);
        var payload = Enumerable.Repeat((byte)0x33, 8192).ToArray();

        using var client = new TcpClient();
        await client.ConnectAsync(IPAddress.Loopback, harness.Server.Port);
        await using var stream = client.GetStream();

        // 报文头 + 一小段 body：模拟 20MB 照片在 Wi-Fi 上还没传完（已落盘计数当然一直不变）。
        var head = "POST /upload?t=" + Token + "&name=SLOW_0001.JPG&seq=1 HTTP/1.1\r\n"
            + "Host: 127.0.0.1\r\n"
            + "Content-Length: " + payload.Length + "\r\n\r\n";
        await stream.WriteAsync(Encoding.ASCII.GetBytes(head));
        await stream.WriteAsync(payload.AsMemory(0, 256));

        await WaitUntilAsync(() => harness.Server.ActiveRequestCount == 1, TimeSpan.FromSeconds(5));

        var settle = ExportSettle.WaitAsync(
            _ => Task.CompletedTask,
            () => harness.Uploaded.Count,
            () => 0,
            () => harness.Server.ActiveRequestCount,
            settleWindow,
            CancellationToken.None);

        // 上传没结束前不允许放行（静默窗口已过去 3 倍仍必须等待）。
        await Task.Delay(settleWindow * 3);
        Assert.False(settle.IsCompleted);

        await stream.WriteAsync(payload.AsMemory(256));
        using var reader = new StreamReader(stream, Encoding.ASCII);
        var statusLine = await reader.ReadLineAsync();
        Assert.NotNull(statusLine);
        Assert.Contains("200", statusLine);

        await settle.WaitAsync(TimeSpan.FromSeconds(10));

        Assert.Equal(0, harness.Server.ActiveRequestCount);
        Assert.Single(harness.Uploaded);
        Assert.True(File.Exists(Path.Combine(harness.ImagesDirectory, "SLOW_0001.jpg")));
    }

    [Fact]
    public async Task ActiveRequestCount_AbortedUpload_DropsBackToZero()
    {
        await using var harness = await StartAsync();

        var client = new TcpClient();
        await client.ConnectAsync(IPAddress.Loopback, harness.Server.Port);
        var stream = client.GetStream();

        var head = "POST /upload?t=" + Token + "&name=ABORT_0001.JPG&seq=1 HTTP/1.1\r\n"
            + "Host: 127.0.0.1\r\n"
            + "Content-Length: 4096\r\n\r\n";
        await stream.WriteAsync(Encoding.ASCII.GetBytes(head));
        await stream.WriteAsync(new byte[128]);
        await WaitUntilAsync(() => harness.Server.ActiveRequestCount == 1, TimeSpan.FromSeconds(5));

        // 客户端断线：请求走异常路径结束，计数必须回落（否则导出前的静默等待会永远等下去）。
        client.Dispose();

        await WaitUntilAsync(() => harness.Server.ActiveRequestCount == 0, TimeSpan.FromSeconds(10));
        Assert.Empty(harness.Uploaded);
    }

    private static async Task WaitUntilAsync(Func<bool> condition, TimeSpan timeout)
    {
        var deadline = DateTime.UtcNow + timeout;
        while (DateTime.UtcNow < deadline)
        {
            if (condition())
            {
                return;
            }

            await Task.Delay(20);
        }

        Assert.True(condition(), "等待服务端状态超时");
    }

    private static async Task<HttpStatusCode> UploadOneAsync(Harness harness, int index)
    {
        var payload = Enumerable.Repeat((byte)(index + 1), 64).ToArray();
        using var response = await PostAsync(
            harness,
            "/upload?t=" + Token + "&name=IMG_0200.JPG&seq=" + (index + 1),
            payload);

        return response.StatusCode;
    }

    private static Task<HttpResponseMessage> PostAsync(Harness harness, string path, byte[] payload) =>
        harness.Client.PostAsync(path, new ByteArrayContent(payload));

    private static async Task<Harness> StartAsync(long maxBodyBytes = 20L * 1024 * 1024)
    {
        var imagesDirectory = Path.Combine(Path.GetTempPath(), "barcode-scan-tests", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(imagesDirectory);

        var harness = new Harness { ImagesDirectory = imagesDirectory };
        var options = new UploadServerOptions(Token, 0, 1, imagesDirectory, Html, maxBodyBytes)
        {
            BindAddress = "127.0.0.1",
        };

        var server = new UploadServer(
            options,
            job =>
            {
                lock (harness.Uploaded)
                {
                    harness.Uploaded.Add(job);
                }
            },
            () => Interlocked.Increment(ref harness.DoneCount));

        await server.StartAsync();

        harness.Server = server;
        harness.Client = new HttpClient
        {
            BaseAddress = new Uri("http://127.0.0.1:" + server.Port + "/"),
            Timeout = TimeSpan.FromSeconds(10),
        };

        return harness;
    }

    private sealed class Harness : IAsyncDisposable
    {
        public UploadServer Server { get; set; } = null!;

        public HttpClient Client { get; set; } = null!;

        public string ImagesDirectory { get; init; } = string.Empty;

        public List<UploadJob> Uploaded { get; } = new();

        public int DoneCount;

        public async ValueTask DisposeAsync()
        {
            Client.Dispose();
            await Server.DisposeAsync();

            try
            {
                Directory.Delete(ImagesDirectory, recursive: true);
            }
            catch (IOException)
            {
            }
            catch (UnauthorizedAccessException)
            {
            }
        }
    }
}
