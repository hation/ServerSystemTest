using System.Text.Json.Nodes;

namespace ServerRestore.Core.Transport;

/// <summary>
/// 只读通道的缓存装饰器：一次采集内协调多个域采集器，同一路径只发一次 GET。
/// <para>
/// 多域会重复读同一资源（身份/固件/启动都读 System，BIOS/启动都读 Bios），不去重就是成倍的 GET，
/// 既慢又容易触发 BMC 的请求限流。这里按路径缓存，<b>成功值与 404 的 null 都缓存</b>
/// （两者都是"设备给出的确定答案"），异常一律不缓存（通道故障/超时/401 不代表"没有这块"，
/// 下次读取必须重新发请求）。并发调用同一路径共享同一次 GET，不会因为并行采集而重复发请求。
/// </para>
/// <para>不实现写方法，也不拥有内层客户端：连接生命周期由调用方管理。</para>
/// </summary>
internal sealed class CachedRedfishClient : IRedfishClient
{
    private readonly IRedfishClient _inner;
    private readonly Dictionary<string, Lazy<Task<JsonNode?>>> _cache = new(StringComparer.OrdinalIgnoreCase);
    private readonly object _gate = new();

    public CachedRedfishClient(IRedfishClient inner)
    {
        ArgumentNullException.ThrowIfNull(inner);
        _inner = inner;
    }

    public Task<JsonNode?> GetAsync(string path, CancellationToken ct)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(path);

        Lazy<Task<JsonNode?>> pending;
        lock (_gate)
        {
            if (!_cache.TryGetValue(path, out var cached))
            {
                cached = new Lazy<Task<JsonNode?>>(() => FetchAsync(path, ct));
                _cache[path] = cached;
            }

            pending = cached;
        }

        // 在锁外取 Value：首次调用才真正发 GET，并发调用拿到的都是同一个任务
        return pending.Value;
    }

    private async Task<JsonNode?> FetchAsync(string path, CancellationToken ct)
    {
        try
        {
            return await _inner.GetAsync(path, ct).ConfigureAwait(false);
        }
        catch
        {
            // 失败不进缓存，下次重新 GET（调用方取消也走这里：异常不会留在缓存里）
            lock (_gate)
            {
                _cache.Remove(path);
            }

            throw;
        }
    }

    /// <summary>不拥有内层客户端：连接由调用方释放，这里不做任何事。</summary>
    public void Dispose()
    {
    }
}
