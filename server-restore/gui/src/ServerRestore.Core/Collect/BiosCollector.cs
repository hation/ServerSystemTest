using System.Globalization;
using System.Text.Json.Nodes;
using ServerRestore.Core.Discovery;
using ServerRestore.Core.Model;
using ServerRestore.Core.Transport;

namespace ServerRestore.Core.Collect;

/// <summary>
/// BIOS 域采集：读 Bios 资源的 <c>Attributes</c>，逐键扁平化成字符串，并从中取出启动模式与安全启动。
/// <para>
/// 扁平化的硬要求是"类型稳定"：同一属性在不同固件下可能是 <c>true</c> / <c>"true"</c>、<c>1</c> / <c>1.0</c> /
/// <c>"1"</c>，扁平化后必须完全一致（布尔统一 <c>"true"/"false"</c>，数字统一不变文化表示），
/// 否则 T12 的 diff 会把同一台机器的同一属性误判成"变了"。
/// </para>
/// <para>
/// 没有 Bios 链接、资源不可读或 <c>Attributes</c> 为空时整域 <see cref="Result{T}.Missing"/>，
/// 不返回空字典冒充成功，也不把通道异常抛给编排层。启动模式取不到时为 <see langword="null"/>（允许，不算失败）。
/// </para>
/// </summary>
public sealed class BiosCollector : ISectionCollector<BiosSection>
{
    // 各固件对"安全启动"的键名不同，按顺序取第一个存在的
    private static readonly string[] SecureBootKeys = { "SecureBoot", "SecureBootStatus" };

    public string Domain => "bios";

    public async Task<Result<BiosSection>> CollectAsync(
        IRedfishClient client,
        RedfishResources resources,
        CancellationToken ct)
    {
        ArgumentNullException.ThrowIfNull(client);
        ArgumentNullException.ThrowIfNull(resources);

        if (resources.BiosPath is not { } biosPath)
        {
            return Missing("attributes", "为空：System 没有 Bios 链接");
        }

        JsonNode? bios;
        try
        {
            bios = await client.GetAsync(biosPath, ct).ConfigureAwait(false);
        }
        catch (RedfishException ex)
        {
            // 一个域的通道故障只是"这个域采不到"，不能抛出去打断其它域
            return Missing("attributes", $"不可读：{ex.Message}");
        }

        if (bios is not JsonObject biosObject)
        {
            return Missing("attributes", $"不可读：GET {biosPath} 不存在（404）");
        }

        if (biosObject["Attributes"] is not JsonObject attributes)
        {
            return Missing("attributes", "为空：Bios 资源没有 Attributes");
        }

        var flattened = Flatten(attributes);
        if (flattened.Count == 0)
        {
            return Missing("attributes", "为空：Attributes 没有任何可扁平化的键");
        }

        // 启动模式以属性里的键为准；属性没有时退回 System 的 Boot 覆盖项，保证与 boot.mode 口径一致
        var mode = BootModeReader.FromAttributes(flattened) ??
                   await BootModeReader.ReadOverrideAsync(client, resources.SystemPath, ct).ConfigureAwait(false);

        return Result<BiosSection>.Ok(new BiosSection(mode, FirstValue(flattened, SecureBootKeys), flattened));
    }

    /// <summary>
    /// 尽量读 Bios 资源的属性并扁平化：没有 Bios 链接、读不到、<c>Attributes</c> 为空都返回
    /// <see langword="null"/>（启动域只需要它来定启动模式，取不到不算失败）。
    /// </summary>
    internal static async Task<IReadOnlyDictionary<string, string>?> ReadAttributesAsync(
        IRedfishClient client,
        string? biosPath,
        CancellationToken ct)
    {
        if (biosPath is null)
        {
            return null;
        }

        JsonNode? bios;
        try
        {
            bios = await client.GetAsync(biosPath, ct).ConfigureAwait(false);
        }
        catch (RedfishException)
        {
            return null;
        }

        if (bios is not JsonObject biosObject || biosObject["Attributes"] is not JsonObject attributes)
        {
            return null;
        }

        var flattened = Flatten(attributes);
        return flattened.Count == 0 ? null : flattened;
    }

    /// <summary>
    /// 属性字典扁平化：布尔 → <c>"true"/"false"</c>，整数 → 不变文化的十进制，小数 → 不变文化数字
    /// （<c>1.0</c> 归一成 <c>"1"</c>），字符串原样保留；值为 <c>null</c> 的键丢弃。
    /// </summary>
    internal static IReadOnlyDictionary<string, string> Flatten(JsonObject attributes)
    {
        var flattened = new Dictionary<string, string>(StringComparer.Ordinal);
        foreach (var (key, node) in attributes)
        {
            if (Text(node) is { } text)
            {
                flattened[key] = text;
            }
        }

        return flattened;
    }

    private Result<BiosSection> Missing(string field, string because) => Result<BiosSection>.Missing($"{Domain}.{field} {because}");

    /// <summary>按候选键顺序取第一个非空值；都没有返回 null。</summary>
    private static string? FirstValue(IReadOnlyDictionary<string, string> attributes, IReadOnlyList<string> keys)
    {
        foreach (var key in keys)
        {
            if (attributes.TryGetValue(key, out var value) && !string.IsNullOrWhiteSpace(value))
            {
                return value.Trim();
            }
        }

        return null;
    }

    /// <summary>把一个 JSON 值折成字符串；<see langword="null"/> 表示该值无法/无需扁平化。</summary>
    private static string? Text(JsonNode? node)
    {
        if (node is JsonObject or JsonArray)
        {
            // 属性理论上都是标量；遇到复合值保留其 JSON 文本，至少不丢信息
            return node.ToJsonString();
        }

        if (node is not JsonValue value)
        {
            return null;
        }

        // 先试字符串，避免 JSON 里的 "1"/"true" 被当成数字或布尔
        if (value.TryGetValue<string>(out var text))
        {
            return text;
        }

        if (value.TryGetValue<bool>(out var flag))
        {
            return flag ? "true" : "false";
        }

        if (value.TryGetValue<long>(out var number))
        {
            return number.ToString(CultureInfo.InvariantCulture);
        }

        return value.TryGetValue<double>(out var real)
            ? real.ToString("R", CultureInfo.InvariantCulture)
            : value.ToJsonString();
    }
}
