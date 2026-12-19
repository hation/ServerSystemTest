using System.Globalization;
using System.Text.Json.Nodes;
using ServerRestore.Core.Discovery;
using ServerRestore.Core.Model;
using ServerRestore.Core.Transport;

namespace ServerRestore.Core.Collect;

/// <summary>
/// 启动域采集：读 System 的 <c>Boot</c> 对象得到启动顺序与启动项，启动模式的口径与 BIOS 域一致
/// （见 <see cref="BootModeReader"/>）。
/// <para>
/// 启动顺序取 <c>Boot.BootOrder</c>；标准字段为空时退回 BIOS 属性的 <c>BootOrder1..N</c>（H3C 实测位置），
/// 两处都取不到才给空列表。启动项取 <c>BootOptions</c> 集合（先用 System 或 Boot 里的链接，
/// 没有链接才退回 <c>{SystemPath}/BootOptions</c> 的标准位置）。缺省一律给空列表而不是 null，
/// 取不到启动项不影响启动域成立；单个启动项读不到时仍以资源路径占位，保住启动项数量事实。
/// </para>
/// <para>
/// System 资源不可读、或启动模式/顺序/启动项一概没有时整域 <see cref="Result{T}.Missing"/>，
/// 不返回"看起来成功但全空"的结果，也不把通道异常抛给编排层。
/// </para>
/// </summary>
public sealed class BootCollector : ISectionCollector<BootSection>
{
    /// <summary>BIOS 属性里启动顺序的键前缀，实际键形如 <c>BootOrder1</c>。</summary>
    private const string OrderAttributePrefix = "BootOrder";

    public string Domain => "boot";

    public async Task<Result<BootSection>> CollectAsync(
        IRedfishClient client,
        RedfishResources resources,
        CancellationToken ct)
    {
        ArgumentNullException.ThrowIfNull(client);
        ArgumentNullException.ThrowIfNull(resources);

        JsonNode? system;
        try
        {
            system = await client.GetAsync(resources.SystemPath, ct).ConfigureAwait(false);
        }
        catch (RedfishException ex)
        {
            return Missing("order", $"不可读：{ex.Message}");
        }

        if (system is not JsonObject systemObject)
        {
            return Missing("order", $"不可读：GET {resources.SystemPath} 不存在（404）");
        }

        var boot = systemObject["Boot"] as JsonObject;

        var attributes = await BiosCollector
            .ReadAttributesAsync(client, resources.BiosPath, ct)
            .ConfigureAwait(false);
        var mode = (attributes is null ? null : BootModeReader.FromAttributes(attributes)) ??
                   BootModeReader.FromOverride(boot);

        var order = ReadOrder(boot);
        if (order.Count == 0 && attributes is not null)
        {
            // 标准字段为空时才回退：H3C 把启动顺序放在 BIOS 属性 BootOrder1..N 里
            order = ReadOrderFromAttributes(attributes);
        }

        var entries = await ReadEntriesAsync(client, systemObject, boot, resources.SystemPath, ct).ConfigureAwait(false);

        if (mode is null && order.Count == 0 && entries.Count == 0)
        {
            return Missing("order", $"为空：GET {resources.SystemPath} 未给出启动模式、BootOrder 或启动项");
        }

        return Result<BootSection>.Ok(new BootSection(mode, order, entries));
    }

    /// <summary>启动顺序：<c>Boot.BootOrder</c> 里的非空字符串，按原顺序；缺失给空列表。</summary>
    private static IReadOnlyList<string> ReadOrder(JsonObject? boot)
    {
        if (boot?["BootOrder"] is not JsonArray array)
        {
            return Array.Empty<string>();
        }

        var order = new List<string>();
        foreach (var node in array)
        {
            if (node is JsonValue value && value.TryGetValue<string>(out var text) && !string.IsNullOrWhiteSpace(text))
            {
                order.Add(text.Trim());
            }
        }

        return order;
    }

    /// <summary>
    /// 启动顺序兜底：H3C 实测把顺序放在 BIOS 属性 <c>BootOrder1..N</c>（值是 <c>Hard Disk</c>/<c>Network</c> 这类），
    /// 按后缀数字序号排序（<c>BootOrder10</c> 排在 <c>BootOrder3</c> 之后），空值跳过；没有这类键给空列表。
    /// </summary>
    private static IReadOnlyList<string> ReadOrderFromAttributes(IReadOnlyDictionary<string, string> attributes)
    {
        var order = new SortedDictionary<int, string>();
        foreach (var (key, value) in attributes)
        {
            if (key.Length <= OrderAttributePrefix.Length ||
                !key.StartsWith(OrderAttributePrefix, StringComparison.Ordinal) ||
                !int.TryParse(
                    key.AsSpan(OrderAttributePrefix.Length),
                    NumberStyles.None,
                    CultureInfo.InvariantCulture,
                    out var index))
            {
                continue;
            }

            if (!string.IsNullOrWhiteSpace(value))
            {
                order[index] = value.Trim();
            }
        }

        return order.Values.ToList();
    }

    /// <summary>
    /// 启动项：<c>BootOptions</c> 集合成员 → 逐个读 <c>DisplayName</c> / <c>BootOptionEnabled</c>。
    /// 集合与单个启动项都读不到时给空列表/占位，不抛异常。
    /// </summary>
    private static async Task<IReadOnlyList<BootEntry>> ReadEntriesAsync(
        IRedfishClient client,
        JsonObject system,
        JsonObject? boot,
        string systemPath,
        CancellationToken ct)
    {
        var collectionPath = Link(system, "BootOptions") ??
                             Link(boot, "BootOptions") ??
                             $"{systemPath.TrimEnd('/')}/BootOptions";

        JsonNode? collection;
        try
        {
            collection = await client.GetAsync(collectionPath, ct).ConfigureAwait(false);
        }
        catch (RedfishException)
        {
            return Array.Empty<BootEntry>();
        }

        if (collection is not JsonObject collectionObject ||
            collectionObject["Members"] is not JsonArray members)
        {
            return Array.Empty<BootEntry>();
        }

        var entries = new List<BootEntry>();
        foreach (var member in members)
        {
            var path = member is JsonObject entry ? Text(entry, "@odata.id") : null;
            if (path is null)
            {
                continue;
            }

            JsonNode? option = null;
            try
            {
                option = await client.GetAsync(path, ct).ConfigureAwait(false);
            }
            catch (RedfishException)
            {
                // 单个启动项读不到：下面按占位处理，启动项数量事实不丢
            }

            entries.Add(option is JsonObject optionObject
                // 名字依次退回 BootOptionReference、资源路径；启用状态缺失按启用（Redfish 默认为启用）
                ? new BootEntry(
                    Text(optionObject, "DisplayName") ?? Text(optionObject, "BootOptionReference") ?? path,
                    Boolean(optionObject, "BootOptionEnabled") ?? true)
                : new BootEntry(path, false));
        }

        return entries;
    }

    private Result<BootSection> Missing(string field, string because) => Result<BootSection>.Missing($"{Domain}.{field} {because}");

    /// <summary>读子资源链接 <c>{"@odata.id":"..."}</c>；没有该链接时返回 null。</summary>
    private static string? Link(JsonObject? obj, string name) =>
        obj?[name] is JsonObject target ? Text(target, "@odata.id") : null;

    /// <summary>读字符串字段：非字符串、空串与纯空白都算"没采到"，返回 null（去掉首尾空白）。</summary>
    private static string? Text(JsonObject obj, string name)
    {
        if (obj[name] is not JsonValue value || !value.TryGetValue<string>(out var text))
        {
            return null;
        }

        return string.IsNullOrWhiteSpace(text) ? null : text.Trim();
    }

    /// <summary>读布尔字段：非布尔或缺失返回 null（不把字符串 "true" 当布尔）。</summary>
    private static bool? Boolean(JsonObject obj, string name) =>
        obj[name] is JsonValue value && value.TryGetValue<bool>(out var flag) ? flag : null;
}
