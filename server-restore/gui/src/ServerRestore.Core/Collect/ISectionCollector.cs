using ServerRestore.Core.Discovery;
using ServerRestore.Core.Transport;

namespace ServerRestore.Core.Collect;

/// <summary>
/// 单个快照域的采集器。一个域一次只读采集，返回域数据或"缺失原因"。
/// <para>
/// 硬规则：采集失败一律折成 <see cref="Result{T}.Missing"/>（原因写成 <c>域名.字段 为空/不可读</c>，由编排层写入
/// <c>unknowns</c>），不得返回空字符串冒充成功，也不得抛异常打断其他域；调用方取消照常抛
/// <see cref="OperationCanceledException"/>。
/// </para>
/// </summary>
/// <typeparam name="T">域模型，如 <c>IdentitySection</c>。</typeparam>
public interface ISectionCollector<T>
{
    /// <summary>域标识，与快照域划分一致（<c>identity</c> / <c>firmware</c> / <c>bios</c> …）。</summary>
    string Domain { get; }

    /// <summary>只读采集该域（只发 GET）。</summary>
    /// <param name="client">只读 Redfish 通道，生命周期由调用方管理。</param>
    /// <param name="resources">资源定位结果，采集器只拼子路径，不自己找资源。</param>
    /// <param name="ct">调用方取消令牌。</param>
    Task<Result<T>> CollectAsync(IRedfishClient client, RedfishResources resources, CancellationToken ct);
}
