using System.Net;
using System.Net.Http.Headers;
using System.Reflection;
using System.Text;
using ServerRestore.Core.Transport;

namespace ServerRestore.Tests;

public class RedfishClientTests
{
    private static readonly Uri BaseUri = new("https://192.0.2.10");

    [Fact]
    public async Task Sends_basic_auth_and_parses_json()
    {
        var handler = StubHttpHandler.Status(HttpStatusCode.OK, """{"Model":"UniServer R4970 G7"}""");
        using var client = CreateClient(handler);

        var node = await client.GetAsync("/redfish/v1/Systems/1", CancellationToken.None);

        Assert.Equal("UniServer R4970 G7", node!["Model"]!.GetValue<string>());
        var request = Assert.Single(handler.Requests);
        Assert.Equal("https://192.0.2.10/redfish/v1/Systems/1", request.Url);
        Assert.NotNull(request.Authorization);
        Assert.Equal("Basic", request.Authorization!.Scheme);
        Assert.Equal(Convert.ToBase64String(Encoding.UTF8.GetBytes("admin:Pa55w0rd")), request.Authorization.Parameter);
    }

    [Fact]
    public async Task Returns_null_on_404()
    {
        var handler = StubHttpHandler.Status(HttpStatusCode.NotFound);
        using var client = CreateClient(handler);

        var node = await client.GetAsync("/redfish/v1/Systems/2", CancellationToken.None);

        Assert.Null(node);
        // 404 是"设备没这块"的正常答复，不重试
        Assert.Single(handler.Requests);
    }

    [Fact]
    public async Task Retries_500_then_throws()
    {
        var handler = StubHttpHandler.Status(HttpStatusCode.InternalServerError);
        using var client = CreateClient(handler, retries: 2);

        var ex = await Assert.ThrowsAsync<RedfishException>(
            () => client.GetAsync("/redfish/v1/Systems", CancellationToken.None));

        Assert.Equal(500, ex.StatusCode);
        Assert.Equal(3, handler.Requests.Count); // retries + 1 次尝试
        Assert.DoesNotContain("Pa55w0rd", ex.Message); // 异常消息不得带口令
    }

    [Fact]
    public async Task Throws_on_timeout()
    {
        var handler = new StubHttpHandler(async (_, ct) =>
        {
            await Task.Delay(TimeSpan.FromSeconds(10), ct);
            return StubHttpHandler.Ok("{}");
        });
        using var client = CreateClient(handler, retries: 0, timeout: TimeSpan.FromMilliseconds(150));

        var ex = await Assert.ThrowsAsync<RedfishException>(
            () => client.GetAsync("/redfish/v1", CancellationToken.None));

        Assert.Null(ex.StatusCode);
        Assert.Single(handler.Requests);
    }

    [Fact]
    public async Task Only_get_requests_are_issued_and_no_write_method_is_exposed()
    {
        var handler = StubHttpHandler.Status(HttpStatusCode.OK, "{}");
        using var client = CreateClient(handler);

        await client.GetAsync("/redfish/v1", CancellationToken.None);

        Assert.Equal(HttpMethod.Get, Assert.Single(handler.Requests).Method);

        // 接口成员集合相等：比"写动词前缀黑名单"严，能拦住 ExecuteActionAsync（Redfish Actions 就是 POST）、
        // CreateSessionAsync、SetBiosAttributeAsync 这类不叫 Post/Put/Patch/Delete 的写操作。
        // .NET 8 下接口的 GetMethods() 只返回自身声明的成员，继承来的 Dispose 不在其中，所以这里要求恰好是 GetAsync。
        Assert.Equal(new[] { "GetAsync" }, typeof(IRedfishClient).GetMethods().Select(m => m.Name).ToArray());

        // 具体类型上再补一层：防止在 RedfishClient 上偷偷加写方法绕过接口，同时确认释放入口在
        var concreteNames = typeof(RedfishClient)
            .GetMethods(BindingFlags.Public | BindingFlags.Instance | BindingFlags.Static)
            .Select(m => m.Name)
            .ToArray();
        Assert.DoesNotContain(concreteNames, IsWriteVerb);
        Assert.Contains("Dispose", concreteNames);
    }

    [Fact]
    public void Interface_is_disposable_so_the_owner_can_release_connections()
    {
        Assert.Contains(typeof(IDisposable), typeof(IRedfishClient).GetInterfaces());
    }

    [Fact]
    public void Rejects_base_uri_with_user_info()
    {
        // 从浏览器地址栏复制来的 https://admin:Pa55w0rd@host 不能把明文口令带进请求行
        var baseUri = new Uri("https://admin:Pa55w0rd@192.0.2.10");

        var ex = Assert.Throws<ArgumentException>(
            () => new RedfishClient(baseUri, "admin", "Pa55w0rd", skipTlsVerify: true, TimeSpan.FromSeconds(5), retries: 0));

        Assert.Contains("账号口令", ex.Message);
    }

    [Fact]
    public async Task Cancellation_is_not_reported_as_timeout()
    {
        var handler = SlowHandler();
        // retries: 0 让"取消被误判成超时"立刻以 RedfishException 暴露，否则会被退避中的 Task.Delay 掩盖
        using var client = CreateClient(handler, retries: 0, timeout: TimeSpan.FromSeconds(30));
        using var cts = new CancellationTokenSource(TimeSpan.FromMilliseconds(100));

        var ex = await Assert.ThrowsAnyAsync<OperationCanceledException>(
            () => client.GetAsync("/redfish/v1", cts.Token));

        // 调用方取消原样抛出（不能被包成 RedfishException、也不能触发重试）
        Assert.IsNotType<RedfishException>(ex);
        Assert.Single(handler.Requests);
    }

    [Fact]
    public async Task Retries_timeout_then_throws()
    {
        var handler = SlowHandler();
        using var client = CreateClient(handler, retries: 1, timeout: TimeSpan.FromMilliseconds(100));

        var ex = await Assert.ThrowsAsync<RedfishException>(
            () => client.GetAsync("/redfish/v1", CancellationToken.None));

        Assert.Null(ex.StatusCode);
        Assert.Equal(2, handler.Requests.Count); // 超时可重试：retries + 1 次
    }

    private static StubHttpHandler SlowHandler() => new(async (_, ct) =>
    {
        await Task.Delay(TimeSpan.FromSeconds(10), ct);
        return StubHttpHandler.Ok("{}");
    });

    private static bool IsWriteVerb(string name) =>
        name.StartsWith("Post", StringComparison.Ordinal) ||
        name.StartsWith("Put", StringComparison.Ordinal) ||
        name.StartsWith("Patch", StringComparison.Ordinal) ||
        name.StartsWith("Delete", StringComparison.Ordinal);

    private static RedfishClient CreateClient(StubHttpHandler handler, int retries = 0, TimeSpan? timeout = null) =>
        new(handler, BaseUri, "admin", "Pa55w0rd", timeout ?? TimeSpan.FromSeconds(5), retries);

    /// <summary>HttpMessageHandler 桩：不联网，固定策略返回响应并记录收到的请求。</summary>
    private sealed class StubHttpHandler : HttpMessageHandler
    {
        private readonly Func<HttpRequestMessage, CancellationToken, Task<HttpResponseMessage>> _responder;

        public StubHttpHandler(Func<HttpRequestMessage, CancellationToken, Task<HttpResponseMessage>> responder) =>
            _responder = responder;

        public List<CapturedRequest> Requests { get; } = new();

        public static StubHttpHandler Status(HttpStatusCode status, string? body = null) =>
            new((_, _) => Task.FromResult(new HttpResponseMessage(status)
            {
                Content = new StringContent(body ?? string.Empty, Encoding.UTF8, "application/json")
            }));

        public static HttpResponseMessage Ok(string body) => new(HttpStatusCode.OK)
        {
            Content = new StringContent(body, Encoding.UTF8, "application/json")
        };

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
        {
            // 请求消息在 HttpClient 内部会被回收，这里当场快照，测试只读快照
            Requests.Add(new CapturedRequest(
                request.Method,
                request.RequestUri?.AbsoluteUri ?? string.Empty,
                request.Headers.Authorization));

            return await _responder(request, ct);
        }

        public sealed record CapturedRequest(HttpMethod Method, string Url, AuthenticationHeaderValue? Authorization);
    }
}
