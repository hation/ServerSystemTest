using System.Text.Json;

namespace H3CFruGui.Core;

/// <summary>
/// result.json <c>devices</c> 数组解析（<c>-Action List</c> 产物，GUI 设备下拉数据源）。
/// 容错与 <see cref="ResultParser"/> 同风格：文件缺失、非法 JSON、非对象根、devices 缺失/非数组 → 空列表，绝不抛；
/// 数组内非对象项跳过，缺键或非字符串值给空串。
/// </summary>
public static class DeviceListParser
{
    /// <summary>解析 resultPath 的 devices；任何异常输入都返回空列表（不抛）。</summary>
    public static IReadOnlyList<FruDeviceInfo> Parse(string resultPath)
    {
        if (string.IsNullOrEmpty(resultPath) || !File.Exists(resultPath)) { return Array.Empty<FruDeviceInfo>(); }

        string text;
        try { text = File.ReadAllText(resultPath); }
        catch (IOException) { return Array.Empty<FruDeviceInfo>(); }
        if (string.IsNullOrWhiteSpace(text)) { return Array.Empty<FruDeviceInfo>(); }

        try
        {
            // 去 BOM：PowerShell 5.1 Set-Content -Encoding UTF8 文件带 \uFEFF
            using var doc = JsonDocument.Parse(text.TrimStart('\uFEFF'));
            return ParseDevices(doc.RootElement);
        }
        catch (JsonException) { return Array.Empty<FruDeviceInfo>(); }
    }

    /// <summary>
    /// 从已解析的 result.json 根对象取 devices（<see cref="ResultParser.Parse"/> 复用同一实现，避免二次读盘与逻辑分叉）。
    /// 仅接受对象根 + 数组型 devices；其余一律空列表。
    /// </summary>
    internal static IReadOnlyList<FruDeviceInfo> ParseDevices(JsonElement root)
    {
        var list = new List<FruDeviceInfo>();
        if (root.ValueKind != JsonValueKind.Object ||
            !root.TryGetProperty("devices", out var el) ||
            el.ValueKind != JsonValueKind.Array)
        {
            return list;
        }

        foreach (var item in el.EnumerateArray())
        {
            if (item.ValueKind != JsonValueKind.Object) { continue; }
            list.Add(new FruDeviceInfo(
                ResultParser.Int(item, "id"),
                ResultParser.Str(item, "name"),
                ResultParser.Str(item, "boardMfg"),
                ResultParser.Str(item, "boardProduct"),
                ResultParser.Str(item, "boardSerial")));
        }
        return list;
    }
}
