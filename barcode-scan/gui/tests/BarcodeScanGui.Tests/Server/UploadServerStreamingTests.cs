using System.Net;
using System.Net.Http;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using BarcodeScanGui.Core.Pipeline;
using BarcodeScanGui.Core.Server;

namespace BarcodeScanGui.Tests.Server;

/// <summary>
/// v2 上传上限与流式落盘的回归：大文件可上传、超限/中断不留半成品、并发不丢文件。
/// </summary>
public class UploadServerStreamingTests
{
    private const string Token = "testtoken123";
    private const string Html = "<html><body><h1>上传</h1></body></html>";

    [Fact]
    public async Task Upload_FortyMegabyteBody_StreamsToDiskAndCanBeReadBack()
    {
        await using var harness = await StartAsync();
        var size = 40L * 1024 * 1024;
        var payload = CreatePayload((int)size, seed: 7);

        using var response = await harness.Client.PostAsync(
            "/upload?t=" + Token + "&name=BIG_0001.JPG&seq=1",
            new ByteArrayContent(payload));

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);

        var savedPath = Path.Combine(harness.ImagesDirectory, "BIG_0001.jpg");
        Assert.True(File.Exists(savedPath));

        // 目录里只能有一个文件：没有 .tmp、没有半成品。
        var saved = Assert.Single(Directory.GetFiles(harness.ImagesDirectory));
        Assert.Equal("BIG_0001.jpg", Path.GetFileName(saved));

        Assert.Equal(size, new FileInfo(savedPath).Length);
        Assert.Equal(Sha256(payload), await Sha256OfFileAsync(savedPath));
        Assert.Equal(size, harness.Server.ReceivedBytes);

        var job = Assert.Single(harness.Uploaded);
        Assert.Equal(savedPath, job.FilePath);
        Assert.Equal(1, job.UploadOrder);
    }

    [Fact]
    public async Task Upload_BodyOverEightyMegabyteLimit_Returns413AndLeavesNoResidue()
    {
        await using var harness = await StartAsync();

        // 客户端只发头部：服务端按 Content-Length 预判超限，必须立刻 413 且不建文件。
        using var client = new TcpClient();
        await client.ConnectAsync(IPAddress.Loopback, harness.Server.Port);
        await using var stream = client.GetStream();

        var contentLength = UploadLimits.MaxBodyBytes + 1024 * 1024;
        var head = "POST /upload?t=" + Token + "&name=HUGE_0001.JPG&seq=1 HTTP/1.1\r\n"
            + "Host: 127.0.0.1\r\n"
            + "Content-Length: " + contentLength + "\r\n\r\n";
        await stream.WriteAsync(Encoding.ASCII.GetBytes(head));

        using var reader = new StreamReader(stream, Encoding.ASCII);
        var statusLine = await reader.ReadLineAsync();

        Assert.NotNull(statusLine);
        Assert.Contains("413", statusLine);

        Assert.Empty(Directory.GetFiles(harness.ImagesDirectory));
        Assert.Empty(harness.Uploaded);
        Assert.Equal(0L, harness.Server.ReceivedBytes);
    }

    [Fact]
    public async Task Upload_ClientAbortsMidStream_LeavesNoPartialFileAndServerKeepsServing()
    {
        await using var harness = await StartAsync();

        var client = new TcpClient();
        await client.ConnectAsync(IPAddress.Loopback, harness.Server.Port);
        var stream = client.GetStream();

        var head = "POST /upload?t=" + Token + "&name=ABORT_0001.JPG&seq=1 HTTP/1.1\r\n"
            + "Host: 127.0.0.1\r\n"
            + "Content-Length: " + (4 * 1024 * 1024) + "\r\n\r\n";
        await stream.WriteAsync(Encoding.ASCII.GetBytes(head));
        await stream.WriteAsync(new byte[64 * 1024]);

        await WaitUntilAsync(() => harness.Server.ActiveRequestCount == 1, TimeSpan.FromSeconds(5));

        // 客户端只发了一小段就断开：服务端必须删掉已落盘的半成品。
        client.Dispose();

        await WaitUntilAsync(() => harness.Server.ActiveRequestCount == 0, TimeSpan.FromSeconds(10));
        await WaitUntilAsync(
            () => Directory.GetFiles(harness.ImagesDirectory).Length == 0,
            TimeSpan.FromSeconds(10));

        Assert.Empty(Directory.GetFiles(harness.ImagesDirectory));
        Assert.Empty(harness.Uploaded);

        // 后续请求不受影响：连接任务已收尾，监听仍在服务。
        var payload = Enumerable.Repeat((byte)0x5A, 4096).ToArray();
        using var response = await harness.Client.PostAsync(
            "/upload?t=" + Token + "&name=AFTER_0001.JPG&seq=2",
            new ByteArrayContent(payload));

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.Equal(payload, await File.ReadAllBytesAsync(Path.Combine(harness.ImagesDirectory, "AFTER_0001.jpg")));
        Assert.Single(harness.Uploaded);
    }

    [Fact]
    public async Task Upload_EightConcurrentSameName_AllFilesSavedUniqueAndIntact()
    {
        await using var harness = await StartAsync();
        var concurrency = UploadLimits.MaxRequestsInFlight;

        var tasks = Enumerable.Range(0, concurrency)
            .Select(index => UploadOneAsync(harness, index))
            .ToArray();
        var statuses = await Task.WhenAll(tasks);

        Assert.All(statuses, status => Assert.Equal(HttpStatusCode.OK, status));

        var files = Directory.GetFiles(harness.ImagesDirectory);
        var names = files.Select(Path.GetFileName).ToArray();

        Assert.Equal(concurrency, files.Length);
        Assert.Equal(concurrency, names.Distinct(StringComparer.OrdinalIgnoreCase).Count());
        Assert.Contains("BURST_0001.jpg", names);
        Assert.Equal(concurrency, harness.Uploaded.Count);
        Assert.Equal(
            Enumerable.Range(1, concurrency).ToArray(),
            harness.Uploaded.Select(job => job.UploadOrder).OrderBy(order => order).ToArray());

        // 无覆盖：每个文件内容等于它自己那次上传的字节。
        for (var index = 0; index < concurrency; index++)
        {
            var expected = PayloadFor(index);
            Assert.Contains(files, file => File.ReadAllBytes(file).SequenceEqual(expected));
        }
    }

    private static byte[] PayloadFor(int index)
    {
        var payload = new byte[512 * 1024];
        for (var i = 0; i < payload.Length; i++)
        {
            payload[i] = (byte)((index + 1) * 7 + i % 13);
        }

        return payload;
    }

    private static byte[] CreatePayload(int size, int seed)
    {
        var payload = new byte[size];
        var random = new Random(seed);
        random.NextBytes(payload);
        return payload;
    }

    private static byte[] Sha256(byte[] data) => SHA256.HashData(data);

    private static async Task<byte[]> Sha256OfFileAsync(string path)
    {
        await using var file = File.OpenRead(path);
        return await SHA256.HashDataAsync(file);
    }

    private static async Task<HttpStatusCode> UploadOneAsync(Harness harness, int index)
    {
        using var response = await harness.Client.PostAsync(
            "/upload?t=" + Token + "&name=BURST_0001.JPG&seq=" + (index + 1),
            new ByteArrayContent(PayloadFor(index)));

        return response.StatusCode;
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

    private static async Task<Harness> StartAsync()
    {
        var imagesDirectory = Path.Combine(Path.GetTempPath(), "barcode-scan-tests", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(imagesDirectory);

        var harness = new Harness { ImagesDirectory = imagesDirectory };
        var options = new UploadServerOptions(
            Token,
            0,
            1,
            imagesDirectory,
            Html,
            UploadLimits.MaxBodyBytes)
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
            Timeout = TimeSpan.FromSeconds(30),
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
