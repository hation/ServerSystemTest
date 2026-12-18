using System.Text.Json.Nodes;

namespace ServerRestore.Core.Transport;

/// <summary>
/// 只读 Redfish 通道：唯一的读取入口。M1 采集只允许 GET，写操作属于后续里程碑的另一条通道，
/// 因此这里不提供任何 Post/Patch/Put/Delete 方法。
/// 实现持有 HTTP 连接池，调用方（采集器/向导）负责在换设备或退出时 Dispose。
/// </summary>
public interface IRedfishClient : IDisposable
{
    /// <summary>
    /// GET 一个 Redfish 资源并解析为 <see cref="JsonNode"/>。
    /// 404 返回 <see langword="null"/>（设备没有这块，不是错误）；其他非 2xx、超时、连接失败、响应不是合法 JSON 抛 <see cref="RedfishException"/>。
    /// </summary>
    /// <param name="path">Redfish 资源路径，以 <c>/</c> 起，如 <c>/redfish/v1/Systems/1</c>。</param>
    /// <param name="ct">调用方取消令牌；取消时抛 <see cref="OperationCanceledException"/>（不算超时，不重试）。</param>
    Task<JsonNode?> GetAsync(string path, CancellationToken ct);
}
