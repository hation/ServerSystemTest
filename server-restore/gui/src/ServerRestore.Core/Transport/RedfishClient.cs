using System.Net;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace ServerRestore.Core.Transport;

/// <summary>
/// Redfish 通道异常。<see cref="StatusCode"/> 为 null 表示没拿到 HTTP 状态（超时 / 连接失败 / 响应不是合法 JSON）。
/// 消息只含资源路径与状态，绝不含口令或 Authorization 头。
/// </summary>
public sealed class RedfishException : Exception
{
    public RedfishException(string message, int? statusCode)
        : base(message) => StatusCode = statusCode;

    public RedfishException(string message, int? statusCode, Exception? innerException)
        : base(message, innerException) => StatusCode = statusCode;

    /// <summary>HTTP 状态码；null 表示未拿到响应。</summary>
    public int? StatusCode { get; }
}

/// <summary>
/// 最小只读 Redfish 客户端：Basic 认证 + GET + JSON 解析，5xx 与超时按指数退避重试。
/// 只做"连得上、发得出、收得到"，不认识业务语义，URI 由调用方给（见设计文档 6 分层约束）。
/// </summary>
public sealed class RedfishClient : IRedfishClient
{
    private static readonly TimeSpan InitialBackoff = TimeSpan.FromMilliseconds(200);

    private readonly HttpClient _http;
    private readonly string _baseUrl;
    private readonly TimeSpan _timeout;
    private readonly int _retries;

    /// <param name="baseUri">BMC 地址，只取 scheme://host:port（不参与路径拼接的前缀）。</param>
    /// <param name="user">BMC 用户名。</param>
    /// <param name="password">BMC 口令；只进 Authorization 头，不落盘、不进日志与异常消息。</param>
    /// <param name="skipTlsVerify">true 时接受自签证书（BMC 基本都是自签）。</param>
    /// <param name="timeout">单次尝试的超时（设计默认：Redfish 读 30s）。</param>
    /// <param name="retries">重试次数；总尝试次数 = retries + 1。</param>
    public RedfishClient(Uri baseUri, string user, string password, bool skipTlsVerify, TimeSpan timeout, int retries)
        : this(Validate(baseUri, user, password, timeout, retries), user, password, CreateHandler(skipTlsVerify), timeout, retries)
    {
    }

    /// <summary>测试用：注入 <see cref="HttpMessageHandler"/> 桩，不真连网。</summary>
    internal RedfishClient(HttpMessageHandler handler, Uri baseUri, string user, string password, TimeSpan timeout, int retries)
        : this(Validate(baseUri, user, password, timeout, retries), user, password, handler, timeout, retries)
    {
    }

    private RedfishClient(Uri baseUri, string user, string password, HttpMessageHandler handler, TimeSpan timeout, int retries)
    {
        ArgumentNullException.ThrowIfNull(handler);
        _timeout = timeout;
        _retries = retries;
        _baseUrl = baseUri.GetLeftPart(UriPartial.Authority);
        // 超时由每次尝试的 CancellationTokenSource 控制：HttpClient.Timeout 无法区分"超时"与"调用方取消"，也覆盖不到重试粒度
        _http = new HttpClient(handler, disposeHandler: true) { Timeout = System.Threading.Timeout.InfiniteTimeSpan };
        _http.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue(
            "Basic",
            Convert.ToBase64String(Encoding.UTF8.GetBytes(user + ":" + password)));
        _http.DefaultRequestHeaders.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
    }

    public async Task<JsonNode?> GetAsync(string path, CancellationToken ct)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(path);
        var url = _baseUrl + "/" + path.TrimStart('/');

        for (var attempt = 0; ; attempt++)
        {
            using var attemptCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            attemptCts.CancelAfter(_timeout);

            try
            {
                using var response = await _http.GetAsync(url, attemptCts.Token).ConfigureAwait(false);
                var status = (int)response.StatusCode;

                if (status == (int)HttpStatusCode.NotFound)
                {
                    return null;
                }

                if (response.IsSuccessStatusCode)
                {
                    var body = await response.Content.ReadAsStringAsync(attemptCts.Token).ConfigureAwait(false);
                    return Parse(body, path, status);
                }

                if (status < 500 || attempt >= _retries)
                {
                    throw new RedfishException(
                        $"Redfish GET {path} 返回 HTTP {status} {response.ReasonPhrase}", status);
                }
            }
            catch (OperationCanceledException) when (!ct.IsCancellationRequested)
            {
                // 本次尝试超时：只对超时可重试
                if (attempt >= _retries)
                {
                    throw new RedfishException(
                        $"Redfish GET {path} 超时（{_timeout.TotalSeconds:0.#}s，共尝试 {attempt + 1} 次）", null);
                }
            }
            catch (HttpRequestException ex)
            {
                throw new RedfishException($"Redfish GET {path} 连接失败：{ex.Message}", null, ex);
            }

            // 指数退避：200ms、400ms、800ms…只在还有下一次尝试时等待
            await Task.Delay(Backoff(attempt), ct).ConfigureAwait(false);
        }
    }

    public void Dispose() => _http.Dispose();

    private static TimeSpan Backoff(int attempt) =>
        TimeSpan.FromMilliseconds(InitialBackoff.TotalMilliseconds * (1 << attempt));

    private static JsonNode? Parse(string body, string path, int status)
    {
        if (string.IsNullOrWhiteSpace(body))
        {
            throw new RedfishException($"Redfish GET {path} 返回空响应体（HTTP {status}）", status);
        }

        try
        {
            return JsonNode.Parse(body);
        }
        catch (JsonException ex)
        {
            // 不把响应体拼进消息：BMC 出错时会夹带 HTML 页面，对排障无价值且可能很长
            throw new RedfishException($"Redfish GET {path} 响应不是合法 JSON（HTTP {status}）", status, ex);
        }
    }

    /// <summary>
    /// 构造参数校验，返回校验后的 baseUri。刻意在创建 <see cref="HttpClientHandler"/> 之前调用：
    /// 参数非法时不会白建连接池（否则异常路径会漏掉一个未释放的 handler）。抽成返回 baseUri 是为了能在
    /// 构造函数链里表达"先校验、再建 handler"的顺序，而不必把 handler 变成可空字段。
    /// </summary>
    private static Uri Validate(Uri baseUri, string user, string password, TimeSpan timeout, int retries)
    {
        ArgumentNullException.ThrowIfNull(baseUri);
        ArgumentNullException.ThrowIfNull(user);
        ArgumentNullException.ThrowIfNull(password);
        if (!baseUri.IsAbsoluteUri || (baseUri.Scheme != Uri.UriSchemeHttps && baseUri.Scheme != Uri.UriSchemeHttp))
        {
            throw new ArgumentException("baseUri 必须是绝对的 http/https 地址", nameof(baseUri));
        }

        // 浏览器地址栏复制来的 https://admin:Pa55w0rd@host 会把明文口令带进请求行与访问日志
        if (!string.IsNullOrEmpty(baseUri.UserInfo))
        {
            throw new ArgumentException("baseUri 不得包含账号口令", nameof(baseUri));
        }

        if (timeout <= TimeSpan.Zero)
        {
            throw new ArgumentOutOfRangeException(nameof(timeout), "timeout 必须为正");
        }

        if (retries < 0)
        {
            throw new ArgumentOutOfRangeException(nameof(retries), "retries 不能为负");
        }

        return baseUri;
    }

    private static HttpClientHandler CreateHandler(bool skipTlsVerify)
    {
        var handler = new HttpClientHandler();
        if (skipTlsVerify)
        {
            handler.ServerCertificateCustomValidationCallback = (_, _, _, _) => true;
        }

        return handler;
    }
}
