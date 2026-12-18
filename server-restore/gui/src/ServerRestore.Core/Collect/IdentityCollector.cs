using System.Text.Json.Nodes;
using ServerRestore.Core.Discovery;
using ServerRestore.Core.Model;
using ServerRestore.Core.Transport;

namespace ServerRestore.Core.Collect;

/// <summary>
/// 身份域采集：读 System 资源的厂商/机型/序列号，外加 CPU、内存、网卡（R1 判据）。
/// <para>
/// 三段身份字段（vendor/model/serial）是"同机"判定的硬判据，任一缺失或空白即整域
/// <see cref="Result{T}.Missing"/>，绝不返回空串冒充成功；System 资源本身不可读时同样整域缺失。
/// </para>
/// <para>
/// CPU、内存、网卡属于尽力采集：采不到时给空列表 / 0（模型要求列表非 null），不让一块网卡的 5xx
/// 把整机身份丢掉。网卡 MAC 缺失时该网卡仍计入数量，MAC 留空串。
/// </para>
/// </summary>
public sealed class IdentityCollector : ISectionCollector<IdentitySection>
{
    public string Domain => "identity";

    public async Task<Result<IdentitySection>> CollectAsync(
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
            // 一个域的通道故障只是"这个域采不到"，不能抛出去打断其它域
            return Missing("vendor", $"不可读：{ex.Message}");
        }

        if (system is not JsonObject systemObject)
        {
            return Missing("vendor", $"不可读：GET {resources.SystemPath} 不存在（404）");
        }

        var vendor = Text(systemObject, "Manufacturer");
        if (vendor is null)
        {
            return Missing("vendor", "为空");
        }

        var model = Text(systemObject, "Model");
        if (model is null)
        {
            return Missing("model", "为空");
        }

        var serial = Text(systemObject, "SerialNumber");
        if (serial is null)
        {
            return Missing("serial_number", "为空");
        }

        var nics = await ReadNicsAsync(client, systemObject, ct).ConfigureAwait(false);

        return Result<IdentitySection>.Ok(new IdentitySection(
            vendor,
            model,
            serial,
            ReadCpus(systemObject),
            ReadMemoryGb(systemObject),
            nics));
    }

    /// <summary>处理器汇总：Model 为空视为没采到（空列表）；Count 缺失按 0，不编造核数。</summary>
    private static IReadOnlyList<CpuInfo> ReadCpus(JsonObject system)
    {
        if (system["ProcessorSummary"] is not JsonObject summary)
        {
            return Array.Empty<CpuInfo>();
        }

        var model = Text(summary, "Model");
        return model is null ? Array.Empty<CpuInfo>() : new[] { new CpuInfo(model, Integer(summary, "Count")) };
    }

    /// <summary>内存总量取 <c>MemorySummary.TotalSystemMemoryGiB</c>，缺失或非数字时为 0（表示未知）。</summary>
    private static int ReadMemoryGb(JsonObject system)
    {
        return system["MemorySummary"] is JsonObject summary ? Integer(summary, "TotalSystemMemoryGiB") : 0;
    }

    /// <summary>
    /// 网卡：System 的 <c>EthernetInterfaces</c> 链接 → 集合成员 → 逐个读 Name/MACAddress。
    /// 集合读不到给空列表；成员列在集合里但内容不可读时仍以资源路径占位（Name 退回路径、MAC 留空），
    /// 保住网卡数量事实，需由编排层按数量差异判定该域不完整。
    /// </summary>
    private static async Task<IReadOnlyList<NicInfo>> ReadNicsAsync(
        IRedfishClient client,
        JsonObject system,
        CancellationToken ct)
    {
        var collectionPath = Link(system, "EthernetInterfaces");
        if (collectionPath is null)
        {
            return Array.Empty<NicInfo>();
        }

        JsonNode? collection;
        try
        {
            collection = await client.GetAsync(collectionPath, ct).ConfigureAwait(false);
        }
        catch (RedfishException)
        {
            return Array.Empty<NicInfo>();
        }

        if (collection is not JsonObject collectionObject ||
            collectionObject["Members"] is not JsonArray members)
        {
            return Array.Empty<NicInfo>();
        }

        var nics = new List<NicInfo>();
        foreach (var member in members)
        {
            var path = member is JsonObject entry ? Text(entry, "@odata.id") : null;
            if (path is null)
            {
                continue;
            }

            JsonNode? nic = null;
            try
            {
                nic = await client.GetAsync(path, ct).ConfigureAwait(false);
            }
            catch (RedfishException)
            {
                // 单块网卡读不到：下面按占位处理，数量事实不丢
            }

            if (nic is JsonObject nicObject)
            {
                // Name 缺失时退回资源路径，仍能定位是哪块网卡；MAC 缺失留空串
                nics.Add(new NicInfo(Text(nicObject, "Name") ?? path, Text(nicObject, "MACAddress") ?? string.Empty));
            }
            else
            {
                // 成员在集合里但内容不可读：仍占一个位置（Name 退回路径、MAC 留空），
                // 否则网卡数量会静默偏少，R1 按数量/下标比对会假一致或错位
                nics.Add(new NicInfo(path, string.Empty));
            }
        }

        return nics;
    }

    private Result<IdentitySection> Missing(string field, string because) =>
        Result<IdentitySection>.Missing($"{Domain}.{field} {because}");

    /// <summary>读字符串字段：非字符串、空串与纯空白都算"没采到"，返回 null（去掉首尾空白）。</summary>
    private static string? Text(JsonObject obj, string name)
    {
        if (obj[name] is not JsonValue value || !value.TryGetValue<string>(out var text))
        {
            return null;
        }

        return string.IsNullOrWhiteSpace(text) ? null : text.Trim();
    }

    /// <summary>读整数字段：JSON 可能是整数或小数（如 511.5 GiB），缺失或类型不符时返回 0。</summary>
    private static int Integer(JsonObject obj, string name)
    {
        if (obj[name] is not JsonValue value)
        {
            return 0;
        }

        if (value.TryGetValue<int>(out var number))
        {
            return number;
        }

        return value.TryGetValue<double>(out var real) ? (int)Math.Round(real, MidpointRounding.AwayFromZero) : 0;
    }

    /// <summary>读子资源链接 <c>{"@odata.id":"..."}</c>；没有该链接时返回 null。</summary>
    private static string? Link(JsonObject obj, string name) =>
        obj[name] is JsonObject target ? Text(target, "@odata.id") : null;
}
