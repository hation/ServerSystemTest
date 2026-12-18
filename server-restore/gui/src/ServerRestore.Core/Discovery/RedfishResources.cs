namespace ServerRestore.Core.Discovery;

/// <summary>
/// 定位到的 Redfish 资源路径集合，供后续各个域采集器直接拼接子路径使用。
/// <see cref="SystemPath"/> / <see cref="ManagerPath"/> 是定位成功的必要条件；
/// <see cref="StoragePath"/> / <see cref="BiosPath"/> 允许为 <see langword="null"/>（设备没有这块，不算失败）。
/// </summary>
/// <param name="SystemPath">形如 <c>/redfish/v1/Systems/1</c>，id 取自集合成员，不硬编码。</param>
/// <param name="ManagerPath">形如 <c>/redfish/v1/Managers/1</c>。</param>
/// <param name="StoragePath">命中品牌 <c>storage.links</c> 中某个形态后的集合路径，如 <c>.../Storages</c>。</param>
/// <param name="BiosPath">System 资源里 <c>Bios</c> 链接的 <c>@odata.id</c>；没有则为 <see langword="null"/>。</param>
public sealed record RedfishResources(
    string SystemPath,
    string ManagerPath,
    string? StoragePath,
    string? BiosPath);
