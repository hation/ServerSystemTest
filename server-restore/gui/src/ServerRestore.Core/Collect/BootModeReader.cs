using System.Text.Json.Nodes;
using ServerRestore.Core.Transport;

namespace ServerRestore.Core.Collect;

/// <summary>
/// 启动模式的读取口径，BIOS 域与启动域共用，避免两个域对同一台机器报出互相矛盾的启动模式。
/// <para>
/// 优先 <c>Bios.Attributes</c> 里的启动模式键（H3C 实测为 <c>BootMode</c>，值是 <c>UEFI</c> / <c>Legacy</c>），
/// 其次 System 的 <c>Boot</c> 覆盖项：<c>BootSourceOverrideMode</c> 直接给出启动模式，
/// <c>BootSourceOverrideTarget</c> 只有 <c>Uefi*</c> 形态能推出 <c>UEFI</c>（<c>Pxe</c>/<c>Hdd</c> 这类设备选择推不出模式）。
/// 都取不到时为 <see langword="null"/>——启动模式缺失不算失败。
/// </para>
/// </summary>
internal static class BootModeReader
{
    // 各固件对"启动模式"的键名不同，按顺序取第一个存在的
    private static readonly string[] AttributeKeys = { "BootMode", "BootModeSelect", "BootType" };

    /// <summary>从已扁平化的 BIOS 属性里取启动模式；没有相关键返回 <see langword="null"/>。</summary>
    internal static string? FromAttributes(IReadOnlyDictionary<string, string> attributes)
    {
        foreach (var key in AttributeKeys)
        {
            if (attributes.TryGetValue(key, out var value) && !string.IsNullOrWhiteSpace(value))
            {
                return value.Trim();
            }
        }

        return null;
    }

    /// <summary>从 System 的 <c>Boot</c> 对象取启动模式；没有 <c>Boot</c> 或无从推断时返回 <see langword="null"/>。</summary>
    internal static string? FromOverride(JsonObject? boot)
    {
        if (boot is null)
        {
            return null;
        }

        if (Text(boot, "BootSourceOverrideMode") is { } mode)
        {
            return mode;
        }

        var target = Text(boot, "BootSourceOverrideTarget");
        return target is not null && target.StartsWith("Uefi", StringComparison.OrdinalIgnoreCase) ? "UEFI" : null;
    }

    /// <summary>GET System 读 <c>Boot</c> 覆盖项；读不到（404/通道故障）返回 <see langword="null"/>。</summary>
    internal static async Task<string?> ReadOverrideAsync(
        IRedfishClient client,
        string systemPath,
        CancellationToken ct)
    {
        try
        {
            return await client.GetAsync(systemPath, ct).ConfigureAwait(false) is JsonObject system
                ? FromOverride(system["Boot"] as JsonObject)
                : null;
        }
        catch (RedfishException)
        {
            return null;
        }
    }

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
