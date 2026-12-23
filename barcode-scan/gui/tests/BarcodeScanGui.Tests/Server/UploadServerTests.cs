using System.Net;
using System.Net.Http;
using System.Net.Sockets;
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
