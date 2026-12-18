using System.Text.Json.Nodes;
using ServerRestore.Core.Discovery;
using ServerRestore.Core.Model;
using ServerRestore.Core.Transport;

namespace ServerRestore.Core.Collect;

/// <summary>
/// 固件域采集：BIOS 版本优先取 System 的 <c>BiosVersion</c>，取不到再读 <c>Bios</c> 资源的 <c>Version</c>；
/// BMC 版本取 Manager 的 <c>FirmwareVersion</c>。
/// <para>
/// 两者任一缺失即整域 <see cref="Result{T}.Missing"/>（原因写明哪个字段、哪条资源不可读），
/// 不返回空串冒充成功，也不把通道异常抛给编排层。RAID 卡型号在 M1 由 RAID 域单独采集，这里按模型约定留空串。
/// </para>
/// </summary>
public sealed class FirmwareCollector : ISectionCollector<FirmwareSection>
{
    public string Domain => "firmware";

    public async Task<Result<FirmwareSection>> CollectAsync(
        IRedfishClient client,
        RedfishResources resources,
        CancellationToken ct)
    {
        ArgumentNullException.ThrowIfNull(client);
        ArgumentNullException.ThrowIfNull(resources);

        var bios = await ReadBiosAsync(client, resources, ct).ConfigureAwait(false);
        if (!bios.IsOk)
        {
            return Result<FirmwareSection>.Missing(bios.Error!);
        }

        var bmc = await ReadBmcAsync(client, resources.ManagerPath, ct).ConfigureAwait(false);
        if (!bmc.IsOk)
        {
            return Result<FirmwareSection>.Missing(bmc.Error!);
        }

        return Result<FirmwareSection>.Ok(new FirmwareSection(bios.Value, bmc.Value, string.Empty));
    }

    /// <summary>BIOS 版本：System 的 <c>BiosVersion</c> → Bios 资源的 <c>Version</c>；都没有则 Missing。</summary>
    private async Task<Result<string>> ReadBiosAsync(
        IRedfishClient client,
        RedfishResources resources,
        CancellationToken ct)
    {
        JsonNode? system;
        try
        {
            system = await client.GetAsync(resources.SystemPath, ct).ConfigureAwait(false);
        }
        catch (RedfishException ex)
        {
            return Result<string>.Missing(MissingReason("bios", $"不可读：{ex.Message}"));
        }

        if (system is not JsonObject systemObject)
        {
            return Result<string>.Missing(
                MissingReason("bios", $"不可读：GET {resources.SystemPath} 不存在（404）"));
        }

        var version = Text(systemObject, "BiosVersion");
        if (version is not null)
        {
            return Result<string>.Ok(version);
        }

        if (resources.BiosPath is not { } biosPath)
        {
            // 定位阶段就没发现 Bios 链接：这台机器没有第二条路子拿 BIOS 版本
            return Result<string>.Missing(MissingReason("bios", "为空：System 无 BiosVersion 且没有 Bios 链接"));
        }

        JsonNode? biosResource;
        try
        {
            biosResource = await client.GetAsync(biosPath, ct).ConfigureAwait(false);
        }
        catch (RedfishException ex)
        {
            return Result<string>.Missing(MissingReason("bios", $"不可读：{ex.Message}"));
        }

        if (biosResource is not JsonObject biosObject)
        {
            return Result<string>.Missing(MissingReason("bios", $"不可读：GET {biosPath} 不存在（404）"));
        }

        version = Text(biosObject, "Version");
        return version is null
            ? Result<string>.Missing(MissingReason("bios", $"为空：GET {biosPath} 未给出 Version"))
            : Result<string>.Ok(version);
    }

    /// <summary>BMC 版本：Manager 的 <c>FirmwareVersion</c>；Manager 不可读或字段为空则 Missing。</summary>
    private async Task<Result<string>> ReadBmcAsync(IRedfishClient client, string managerPath, CancellationToken ct)
    {
        JsonNode? manager;
        try
        {
            manager = await client.GetAsync(managerPath, ct).ConfigureAwait(false);
        }
        catch (RedfishException ex)
        {
            return Result<string>.Missing(MissingReason("bmc", $"不可读：{ex.Message}"));
        }

        if (manager is not JsonObject managerObject)
        {
            return Result<string>.Missing(MissingReason("bmc", $"不可读：GET {managerPath} 不存在（404）"));
        }

        var version = Text(managerObject, "FirmwareVersion");
        return version is null
            ? Result<string>.Missing(MissingReason("bmc", "为空"))
            : Result<string>.Ok(version);
    }

    private string MissingReason(string field, string because) => $"{Domain}.{field} {because}";

    /// <summary>读字符串字段：非字符串、空串与纯空白都算"没采到"，返回 null（去掉首尾空白）。</summary>
    private static string? Text(JsonObject obj, string name)
    {
        if (obj[name] is not JsonValue value || !value.TryGetValue<string>(out var text))
        {
            return null;
        }

        return string.IsNullOrWhiteSpace(text) ? null : text.Trim();
    }
}
