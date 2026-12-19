using System.Text.Json.Nodes;
using ServerRestore.Core.Brands;
using ServerRestore.Core.Transport;

namespace ServerRestore.Core.Discovery;

/// <summary>
/// 资源定位：把"某个厂商的 BMC 长什么样"这个未知量收敛成一组确定的路径。
/// 三个不假设（来自实测教训）：不假设 URI（<c>Storage</c> vs <c>Storages</c>）、不假设 id（<c>Systems/1</c> vs
/// <c>Systems/System.Embedded.1</c>）、不假设 Bios 链接存在。只发 GET。
/// </summary>
public static class ResourceLocator
{
    private const string SystemsCollection = "/redfish/v1/Systems";
    private const string ManagersCollection = "/redfish/v1/Managers";

    /// <summary>
    /// 依次发现 <c>Systems/{id}</c>、<c>Managers/{id}</c>、Storage(s) 集合与 Bios 链接。
    /// <para>
    /// 关键资源（Systems 集合与成员、Managers 集合与成员、System 资源本身）拿不到时返回
    /// <see cref="Result{T}.Fail"/>，消息里写明已发现哪些、缺哪个，便于现场排障。
    /// Storage 与 Bios 是可选项：探测不到时为 <see langword="null"/>，不算失败。
    /// </para>
    /// <para>
    /// 关键资源读取时的通道异常（超时、5xx、认证失败等原因抛出的 <see cref="RedfishException"/>）折成
    /// <see cref="Result{T}.Fail"/>，调用方（probe/向导）不必再套一层 try；可选资源（Storage）探测中的通道异常
    /// 只让那一个形态作废、继续试下一个形态；调用方取消照常抛 <see cref="OperationCanceledException"/>。
    /// </para>
    /// </summary>
    public static async Task<Result<RedfishResources>> LocateAsync(
        IRedfishClient client,
        BrandProfile brand,
        CancellationToken ct)
    {
        ArgumentNullException.ThrowIfNull(client);
        ArgumentNullException.ThrowIfNull(brand);

        string? systemPath = null;
        string? managerPath = null;
        try
        {
            systemPath = FirstMemberPath(await client.GetAsync(SystemsCollection, ct));
            if (systemPath is null)
            {
                return Fail(Array.Empty<string>(), "Systems", $"GET {SystemsCollection} 未返回任何成员");
            }

            managerPath = FirstMemberPath(await client.GetAsync(ManagersCollection, ct));
            if (managerPath is null)
            {
                return Fail(Discovered(systemPath, null), "Managers", $"GET {ManagersCollection} 未返回任何成员");
            }

            var system = await client.GetAsync(systemPath, ct);
            if (system is null)
            {
                return Fail(Discovered(systemPath, managerPath), "Systems 资源", $"GET {systemPath} 不可读");
            }

            var storagePath = await LocateStorageAsync(client, systemPath, brand.StorageLinks, ct);

            return Result<RedfishResources>.Ok(new RedfishResources(
                systemPath,
                managerPath,
                storagePath,
                LinkPath(system, "Bios")));
        }
        catch (RedfishException ex)
        {
            return Fail(Discovered(systemPath, managerPath), "其余资源", ex.Message);
        }
    }

    /// <summary>按品牌给的顺序探测 Storage 形态，第一个能读到的胜出；都读不到返回 <see langword="null"/>。</summary>
    private static async Task<string?> LocateStorageAsync(
        IRedfishClient client,
        string systemPath,
        IReadOnlyList<string> storageLinks,
        CancellationToken ct)
    {
        foreach (var link in storageLinks)
        {
            if (string.IsNullOrWhiteSpace(link))
            {
                continue;
            }

            var candidate = $"{systemPath.TrimEnd('/')}/{link.Trim('/')}";
            try
            {
                if (await client.GetAsync(candidate, ct) is not null)
                {
                    return candidate;
                }
            }
            catch (RedfishException)
            {
                // 该形态不可用（5xx / 超时 / 空响应体 / 非 JSON）：Storage 是可选资源，
                // 不能因为先试的形态坏了就中断定位，继续试下一个形态。
            }
        }

        return null;
    }

    /// <summary>取集合里第一个成员的 <c>@odata.id</c>；集合缺失、无成员或成员没给路径时返回 <see langword="null"/>。</summary>
    internal static string? FirstMemberPath(JsonNode? collection)
    {
        if (collection is not JsonObject obj || obj["Members"] is not JsonArray members)
        {
            return null;
        }

        foreach (var member in members)
        {
            if (member is JsonObject entry)
            {
                var id = StringValue(entry["@odata.id"]);
                if (!string.IsNullOrWhiteSpace(id))
                {
                    return id;
                }
            }
        }

        return null;
    }

    /// <summary>读资源里的子资源链接，如 <c>{"Bios":{"@odata.id":".../Bios"}}</c>；没有该链接返回 <see langword="null"/>。</summary>
    private static string? LinkPath(JsonNode? resource, string link)
    {
        if (resource is not JsonObject obj || obj[link] is not JsonObject target)
        {
            return null;
        }

        var path = StringValue(target["@odata.id"]);
        return string.IsNullOrWhiteSpace(path) ? null : path;
    }

    private static string? StringValue(JsonNode? node) =>
        node is JsonValue value && value.TryGetValue<string>(out var text) ? text : null;

    private static IReadOnlyList<string> Discovered(string? systemPath, string? managerPath)
    {
        var found = new List<string>();
        if (systemPath is not null)
        {
            found.Add($"Systems={systemPath}");
        }

        if (managerPath is not null)
        {
            found.Add($"Managers={managerPath}");
        }

        return found;
    }

    private static Result<RedfishResources> Fail(IReadOnlyList<string> discovered, string missing, string reason) =>
        Result<RedfishResources>.Fail(
            $"资源定位失败：{reason}；已发现：{(discovered.Count == 0 ? "无" : string.Join("，", discovered))}；缺少：{missing}");
}
