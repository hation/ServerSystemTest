using System.Globalization;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using ServerRestore.Core.Discovery;
using ServerRestore.Core.Model;
using ServerRestore.Core.Transport;

namespace ServerRestore.Core.Collect;

/// <summary>
/// RAID 域采集：只采"有没有 VD、VD 的级别、VD 成员盘槽位"这三类可还原事实，
/// 容量、条带、缓存与读写策略一概不采（产品决策）。
/// <para>
/// 资源链条：Storage 集合 → 控制器 → <c>Volumes</c> 集合 → 卷 → <c>Links.Drives</c> → 物理盘。
/// 槽位依次取物理盘的 <c>Oem.*.Slot</c>、<c>Id</c> 尾号、<c>Location</c> 里的数字；三者都解析不出时
/// 该 VD 仍以空槽位列表记下级别，绝不编造槽位。物理盘只记槽位与状态。
/// </para>
/// <para>
/// 没有 Storage 链接、Storage/控制器/卷资源不可读时整域 <see cref="Result{T}.Missing"/>（原因写明哪条资源不可读），
/// 不把通道异常抛给编排层；<c>Volumes</c> 不存在或集合为空表示"这台机器没有逻辑盘"，
/// 返回 Ok + 空 VD 列表。只发 GET。
/// </para>
/// </summary>
public sealed class RaidCollector : ISectionCollector<RaidSection>
{
    /// <summary>物理盘 Id 里显式的槽位语义，如 <c>Disk.Bay.10:Enclosure.0</c> 的 10。</summary>
    private static readonly Regex BaySlotPattern = new(
        @"(?:Bay|Slot)[.\-_: ]*(\d+)",
        RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);

    private static readonly Regex DigitRunPattern = new(@"\d+", RegexOptions.CultureInvariant);

    public string Domain => "raid";

    public async Task<Result<RaidSection>> CollectAsync(
        IRedfishClient client,
        RedfishResources resources,
        CancellationToken ct)
    {
        ArgumentNullException.ThrowIfNull(client);
        ArgumentNullException.ThrowIfNull(resources);

        if (resources.StoragePath is not { } storagePath)
        {
            return Missing("storage", "为空：System 没有 Storage 链接");
        }

        JsonNode? storage;
        try
        {
            storage = await client.GetAsync(storagePath, ct).ConfigureAwait(false);
        }
        catch (RedfishException ex)
        {
            // 一个域的通道故障只是"这个域采不到"，不能抛出去打断其它域
            return Missing("storage", $"不可读：{ex.Message}");
        }

        if (storage is not JsonObject storageObject)
        {
            return Missing("storage", $"不可读：GET {storagePath} 不存在（404）");
        }

        if (storageObject["Members"] is not JsonArray members)
        {
            return Missing("storage", "为空：Storage 集合没有 Members");
        }

        // 同一块物理盘可能既被控制器 Drives 列到、又被 VD 的 Links.Drives 引用，按路径缓存避免重复 GET
        var drives = new Dictionary<string, JsonObject?>(StringComparer.OrdinalIgnoreCase);
        var controllers = new List<RaidController>();
        for (var index = 0; index < members.Count; index++)
        {
            if (MemberPath(members[index]) is not { } controllerPath)
            {
                continue;
            }

            var controller = await ReadControllerAsync(client, controllerPath, index, storageObject, drives, ct)
                .ConfigureAwait(false);
            if (!controller.IsOk)
            {
                return Result<RaidSection>.Missing(controller.Error!);
            }

            controllers.Add(controller.Value);
        }

        return Result<RaidSection>.Ok(new RaidSection(controllers));
    }

    /// <summary>读一张控制器：型号、Volumes 里的 VD、Drives 里的物理盘、外部配置标记。</summary>
    private async Task<Result<RaidController>> ReadControllerAsync(
        IRedfishClient client,
        string path,
        int index,
        JsonObject storage,
        Dictionary<string, JsonObject?> drives,
        CancellationToken ct)
    {
        JsonNode? node;
        try
        {
            node = await client.GetAsync(path, ct).ConfigureAwait(false);
        }
        catch (RedfishException ex)
        {
            return Result<RaidController>.Missing(MissingReason("controller", $"不可读：{ex.Message}"));
        }

        if (node is not JsonObject controller)
        {
            return Result<RaidController>.Missing(MissingReason("controller", $"不可读：GET {path} 不存在（404）"));
        }

        var vds = await ReadVolumesAsync(client, controller, drives, ct).ConfigureAwait(false);
        if (!vds.IsOk)
        {
            return Result<RaidController>.Missing(vds.Error!);
        }

        var pds = await ReadPhysicalDrivesAsync(client, controller, drives, ct).ConfigureAwait(false);

        return Result<RaidController>.Ok(new RaidController(
            index,
            Text(controller, "Model") ?? string.Empty,
            vds.Value,
            pds,
            HasForeign(storage, controller)));
    }

    /// <summary>
    /// VD 列表：<c>Volumes</c> 可以是集合链接、内联集合或内联数组。链接声明了但读不到时整域失败，
    /// 不能把"读不到"当成"没有 VD"；<c>Volumes</c> 压根不存在或集合为空才是真的没有逻辑盘。
    /// </summary>
    private async Task<Result<IReadOnlyList<VirtualDrive>>> ReadVolumesAsync(
        IRedfishClient client,
        JsonObject controller,
        Dictionary<string, JsonObject?> drives,
        CancellationToken ct)
    {
        var members = InlineVolumes(controller);
        if (members is null)
        {
            if (VolumesLink(controller) is not { } volumesPath)
            {
                return Result<IReadOnlyList<VirtualDrive>>.Ok(Array.Empty<VirtualDrive>());
            }

            JsonNode? collection;
            try
            {
                collection = await client.GetAsync(volumesPath, ct).ConfigureAwait(false);
            }
            catch (RedfishException ex)
            {
                return Result<IReadOnlyList<VirtualDrive>>.Missing(
                    MissingReason("volumes", $"不可读：{ex.Message}"));
            }

            if (collection is not JsonObject collectionObject || collectionObject["Members"] is not JsonArray readMembers)
            {
                return Result<IReadOnlyList<VirtualDrive>>.Missing(
                    MissingReason("volumes", $"不可读：GET {volumesPath} 不存在（404）"));
            }

            members = readMembers;
        }

        var vds = new List<VirtualDrive>();
        foreach (var member in members)
        {
            var path = MemberPath(member);
            JsonObject? volume = member is JsonObject inline && IsVolume(inline) ? inline : null;
            if (volume is null)
            {
                if (path is null)
                {
                    continue;
                }

                JsonNode? node;
                try
                {
                    node = await client.GetAsync(path, ct).ConfigureAwait(false);
                }
                catch (RedfishException ex)
                {
                    return Result<IReadOnlyList<VirtualDrive>>.Missing(
                        MissingReason("volumes", $"不可读：{ex.Message}"));
                }

                if (node is not JsonObject fetched)
                {
                    return Result<IReadOnlyList<VirtualDrive>>.Missing(
                        MissingReason("volumes", $"不可读：GET {path} 不存在（404）"));
                }

                volume = fetched;
            }

            vds.Add(new VirtualDrive(
                Text(volume, "Id") ?? LastSegment(path) ?? string.Empty,
                Text(volume, "RAIDType") ?? Text(volume, "VolumeType") ?? string.Empty,
                await ReadSlotsAsync(client, volume, drives, ct).ConfigureAwait(false)));
        }

        return Result<IReadOnlyList<VirtualDrive>>.Ok(vds);
    }

    /// <summary>成员盘槽位：取 <c>Links.Drives</c> 指向的物理盘；单块盘读不到或解析不出时跳过，不编造槽位。</summary>
    private static async Task<IReadOnlyList<int>> ReadSlotsAsync(
        IRedfishClient client,
        JsonObject volume,
        Dictionary<string, JsonObject?> drives,
        CancellationToken ct)
    {
        if (volume["Links"] is not JsonObject links || links["Drives"] is not JsonArray references)
        {
            return Array.Empty<int>();
        }

        var slots = new List<int>();
        foreach (var reference in references)
        {
            var drive = await ReadDriveAsync(client, reference, drives, ct).ConfigureAwait(false);
            if (drive is not null && Slot(drive) is { } slot)
            {
                slots.Add(slot);
            }
        }

        return slots;
    }

    /// <summary>物理盘：控制器 <c>Drives</c> 里的每块盘记槽位与状态；槽位解析不出的盘无法定位，跳过。</summary>
    private static async Task<IReadOnlyList<PhysicalDrive>> ReadPhysicalDrivesAsync(
        IRedfishClient client,
        JsonObject controller,
        Dictionary<string, JsonObject?> drives,
        CancellationToken ct)
    {
        if (controller["Drives"] is not JsonArray references)
        {
            return Array.Empty<PhysicalDrive>();
        }

        var pds = new List<PhysicalDrive>();
        foreach (var reference in references)
        {
            var drive = await ReadDriveAsync(client, reference, drives, ct).ConfigureAwait(false);
            if (drive is not null && Slot(drive) is { } slot)
            {
                pds.Add(new PhysicalDrive(slot, State(drive)));
            }
        }

        return pds;
    }

    /// <summary>按链接读物理盘（带缓存）；内联对象直接用，读不到返回 null。</summary>
    private static async Task<JsonObject?> ReadDriveAsync(
        IRedfishClient client,
        JsonNode? reference,
        Dictionary<string, JsonObject?> drives,
        CancellationToken ct)
    {
        if (reference is not JsonObject entry)
        {
            return null;
        }

        if (Text(entry, "@odata.id") is not { } path)
        {
            return entry;
        }

        if (drives.TryGetValue(path, out var cached))
        {
            return cached;
        }

        JsonNode? node = null;
        try
        {
            node = await client.GetAsync(path, ct).ConfigureAwait(false);
        }
        catch (RedfishException)
        {
            // 单块盘读不到只是这个槽位未知，不影响 VD 的级别事实
        }

        var drive = node as JsonObject;
        drives[path] = drive;
        return drive;
    }

    private Result<RaidSection> Missing(string field, string because) =>
        Result<RaidSection>.Missing(MissingReason(field, because));

    private string MissingReason(string field, string because) => $"{Domain}.{field} {because}";

    /// <summary>内联的 Volumes：直接是数组，或是带 <c>Members</c> 的内联集合；都不是返回 null。</summary>
    private static JsonArray? InlineVolumes(JsonObject controller)
    {
        return controller["Volumes"] switch
        {
            JsonArray array => array,
            JsonObject collection when collection["Members"] is JsonArray members => members,
            _ => null,
        };
    }

    /// <summary>Volumes 集合链接 <c>{"@odata.id":"..."}</c>；没有链接返回 null。</summary>
    private static string? VolumesLink(JsonObject controller) =>
        controller["Volumes"] is JsonObject volumes ? Text(volumes, "@odata.id") : null;

    /// <summary>集合成员是否已经是卷本身（内联了级别或 Links），而不是一个纯链接。</summary>
    private static bool IsVolume(JsonObject member) =>
        member["RAIDType"] is not null || member["VolumeType"] is not null || member["Links"] is not null;

    /// <summary>
    /// 槽位解析顺序：<c>Oem.*.Slot</c> → <c>Id</c> 里 <c>Bay</c>/<c>Slot</c> 后跟的数字 →
    /// <c>Location.PartLocation.LocationOrdinalValue</c> → 仅当 <c>Id</c> 只有一段数字时的尾号；
    /// 都解析不出返回 null（调用方按"槽位未知"处理），不猜。
    /// </summary>
    private static int? Slot(JsonObject drive) =>
        Number(FindOem(drive, "Slot")) ??
        (Text(drive, "Id") is { } id ? SlotFromId(id) : null) ??
        SlotFromLocation(drive["Location"]);

    /// <summary>
    /// 从物理盘 <c>Id</c> 取槽位：<c>Disk.Bay.10:Enclosure.0</c> 取 10，而不是末尾的 0；
    /// 没有 <c>Bay</c>/<c>Slot</c> 语义时，只有 Id 里恰好一段数字才把尾号当槽位（<c>Disk.1</c> → 1）。
    /// 多段数字（如 <c>...0-1:RAID...1-1</c>）的尾号并不是槽位，返回 null。
    /// </summary>
    private static int? SlotFromId(string id)
    {
        var bay = BaySlotPattern.Match(id);
        if (bay.Success &&
            int.TryParse(bay.Groups[1].Value, NumberStyles.None, CultureInfo.InvariantCulture, out var slot))
        {
            return slot;
        }

        return DigitRunPattern.Matches(id).Count == 1 ? TrailingNumber(id) : null;
    }

    /// <summary>物理盘 <c>Location</c> 的标准槽位：<c>PartLocation.LocationOrdinalValue</c>（数组取第一个有值的）。</summary>
    private static int? SlotFromLocation(JsonNode? location)
    {
        return location switch
        {
            JsonArray array => array.OfType<JsonObject>().Select(Ordinal).FirstOrDefault(slot => slot is not null),
            JsonObject entry => Ordinal(entry),
            _ => null,
        };

        static int? Ordinal(JsonObject entry) =>
            entry["PartLocation"] is JsonObject part ? Number(part["LocationOrdinalValue"]) : null;
    }

    /// <summary>物理盘状态：标准 <c>Status.State</c>，其次 OEM 的 <c>State</c>；取不到留空串。</summary>
    private static string State(JsonObject drive) =>
        (drive["Status"] is JsonObject status ? Text(status, "State") : null) ??
        Text(FindOem(drive, "State")) ??
        string.Empty;

    /// <summary>在资源的 <c>Oem</c> 下逐层找指定名字的属性（厂商键 → 属性，最多再下探两层）。</summary>
    private static JsonNode? FindOem(JsonObject resource, string name) =>
        resource["Oem"] is JsonObject oem ? Find(oem, name, 0) : null;

    private static JsonNode? Find(JsonObject node, string name, int depth)
    {
        foreach (var (key, value) in node)
        {
            if (key.Equals(name, StringComparison.OrdinalIgnoreCase))
            {
                return value;
            }
        }

        if (depth >= 2)
        {
            return null;
        }

        foreach (var (_, value) in node)
        {
            if (value is JsonObject child && Find(child, name, depth + 1) is { } found)
            {
                return found;
            }
        }

        return null;
    }

    /// <summary>
    /// 外部配置标记：Storage 与控制器（含 Oem、内联 Volumes）里任何键名带 <c>foreign</c> 的标记，
    /// 能判定真假时以它为准；一个都取不到按 false（不臆测有外部配置）。
    /// </summary>
    private static bool HasForeign(params JsonObject[] resources) => resources.Any(ForeignMarker);

    private static bool ForeignMarker(JsonObject resource) => FindFlag(resource, 0) ?? false;

    private static bool? FindFlag(JsonObject node, int depth)
    {
        foreach (var (key, value) in node)
        {
            // 能力位（SupportsForeignConfig 之类）只说明"支持"，不代表当前存在外部配置
            if (key.Contains("support", StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }

            if (key.Contains("foreign", StringComparison.OrdinalIgnoreCase) && Truthy(value) is { } flag)
            {
                return flag;
            }
        }

        if (depth >= 2)
        {
            return null;
        }

        foreach (var (_, value) in node)
        {
            if (value is JsonObject child && FindFlag(child, depth + 1) is { } found)
            {
                return found;
            }
        }

        return null;
    }

    /// <summary>
    /// 把标记值折成布尔：布尔原样，数字非 0 为真；字符串只认明确的正值
    /// （<c>present/foreign/detected/yes/true/1</c>）与明确的负值
    /// （<c>absent/notpresent/disabled/off/unknown/none/no/false/0</c>），
    /// 其它写法返回 null（判定不了），避免把 <c>Absent</c> 判成"有外部配置"。
    /// </summary>
    private static bool? Truthy(JsonNode? node)
    {
        if (node is not JsonValue value)
        {
            return null;
        }

        if (value.TryGetValue<bool>(out var flag))
        {
            return flag;
        }

        if (value.TryGetValue<long>(out var number))
        {
            return number != 0;
        }

        if (!value.TryGetValue<string>(out var text))
        {
            return null;
        }

        var normalized = text.Replace(" ", string.Empty).Replace("_", string.Empty).Trim().ToLowerInvariant();
        return normalized switch
        {
            "present" or "foreign" or "detected" or "yes" or "true" or "1" => true,
            "absent" or "notpresent" or "disabled" or "off" or "unknown" or "none" or "no" or "false" or "0" => false,
            _ => null,
        };
    }

    /// <summary>把 JSON 值读成整数（数字或数字字符串）；其它类型返回 null。</summary>
    private static int? Number(JsonNode? node)
    {
        if (node is not JsonValue value)
        {
            return null;
        }

        if (value.TryGetValue<int>(out var number))
        {
            return number;
        }

        if (value.TryGetValue<double>(out var real))
        {
            return (int)Math.Round(real, MidpointRounding.AwayFromZero);
        }

        return value.TryGetValue<string>(out var text) &&
               int.TryParse(text.Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out var parsed)
            ? parsed
            : null;
    }

    /// <summary>取字符串末尾的连续数字（<c>Disk.0</c> → 0）；没有尾号返回 null。</summary>
    private static int? TrailingNumber(string text)
    {
        var start = text.Length;
        while (start > 0 && char.IsDigit(text[start - 1]))
        {
            start--;
        }

        return start < text.Length &&
               int.TryParse(text.AsSpan(start), NumberStyles.None, CultureInfo.InvariantCulture, out var number)
            ? number
            : null;
    }

    /// <summary>取集合成员的 <c>@odata.id</c>；成员不是对象或没给路径时返回 null。</summary>
    private static string? MemberPath(JsonNode? member) =>
        member is JsonObject entry ? Text(entry, "@odata.id") : null;

    /// <summary>取路径最后一段（如 <c>.../VD.0</c> → <c>VD.0</c>）。</summary>
    private static string? LastSegment(string? path)
    {
        if (path is null)
        {
            return null;
        }

        var trimmed = path.TrimEnd('/');
        var slash = trimmed.LastIndexOf('/');
        return slash >= 0 && slash < trimmed.Length - 1 ? trimmed[(slash + 1)..] : null;
    }

    /// <summary>读字符串字段：非字符串、空串与纯空白都算"没采到"，返回 null（去掉首尾空白）。</summary>
    private static string? Text(JsonObject? obj, string name) => Text(obj?[name]);

    private static string? Text(JsonNode? node)
    {
        if (node is not JsonValue value || !value.TryGetValue<string>(out var text))
        {
            return null;
        }

        return string.IsNullOrWhiteSpace(text) ? null : text.Trim();
    }
}
