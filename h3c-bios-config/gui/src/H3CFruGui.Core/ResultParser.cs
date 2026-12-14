using System.Text.Json;

namespace H3CFruGui.Core;

/// <summary>FRU 字段条目：fields 与 written 通用（written 的 <see cref="Value"/> 取脚本 <c>written[].new</c>，<see cref="OldValue"/> 取 <c>written[].old</c>）。</summary>
public sealed record FruResultField(string Key, string Label, string Value)
{
    public string OldValue { get; init; } = "";
}

/// <summary>result.json 解析结果（GUI 结论唯一来源）；缺字段容错，全部字段有默认值。</summary>
public sealed record FruResult
{
    public bool Success { get; init; }
    public string Action { get; init; } = "";
    public string Mode { get; init; } = "";
    public string Vendor { get; init; } = "";
    public string Verify { get; init; } = "";
    public IReadOnlyList<FruResultField> Written { get; init; } = Array.Empty<FruResultField>();
    public IReadOnlyList<string> Writable { get; init; } = Array.Empty<string>();
    public bool SkippedAssetTag { get; init; }
    public string BackupFile { get; init; } = "";
    public int DeviceId { get; init; }
    public string DeviceName { get; init; } = "";
    public IReadOnlyList<FruDeviceInfo> Devices { get; init; } = Array.Empty<FruDeviceInfo>();
    public IReadOnlyList<FruResultField> Fields { get; init; } = Array.Empty<FruResultField>();

    /// <summary>mode → 修改工具友好标签（GUI 查看页/修改页展示用）。</summary>
    public static string ToolLabel(string? mode) => mode switch
    {
        "Ipmi" => "ipmitool",
        "Web" => "HDM Web 接口",
        "Redfish" => "Redfish",
        "RedfishBmc" => "Redfish（仅资产标签）",
        "RedfishStandard" => "Redfish",
        "RedfishOem" => "Redfish",
        _ => "未知",
    };
}

/// <summary>
/// result.json 解析：<c>success/action/mode/vendor/deviceId/deviceName/devices/verify/written/skippedAssetTag/backupFile/fields</c>。
/// 容错：缺字段给默认（verify=""、deviceName="" / written、devices、fields 为空数组 / deviceId=0）；
/// 文件缺失、非法 JSON、非对象根 → 不抛，Success=false。
/// </summary>
public static class ResultParser
{
    /// <summary>解析 resultPath；任何异常输入都返回默认 FruResult（Success=false），绝不抛。</summary>
    public static FruResult Parse(string resultPath)
    {
        if (string.IsNullOrEmpty(resultPath) || !File.Exists(resultPath)) { return new FruResult(); }

        string text;
        try { text = File.ReadAllText(resultPath); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return new FruResult(); }
        if (string.IsNullOrWhiteSpace(text)) { return new FruResult(); }

        try
        {
            // 去 BOM：PowerShell 5.1 Set-Content -Encoding UTF8 文件带 \uFEFF
            using var doc = JsonDocument.Parse(text.TrimStart('\uFEFF'));
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object) { return new FruResult(); }

            return new FruResult
            {
                Success = root.TryGetProperty("success", out var s) && s.ValueKind == JsonValueKind.True,
                Action = Str(root, "action"),
                Mode = Str(root, "mode"),
                Vendor = Str(root, "vendor"),
                Verify = Str(root, "verify"),
                Written = Items(root, "written", "new"),
                Writable = StrItems(root, "writable"),
                SkippedAssetTag = root.TryGetProperty("skippedAssetTag", out var sat) && sat.ValueKind == JsonValueKind.True,
                BackupFile = Str(root, "backupFile"),
                DeviceId = Int(root, "deviceId"),
                DeviceName = Str(root, "deviceName"),
                Devices = DeviceListParser.ParseDevices(root),
                Fields = Items(root, "fields", "value"),
            };
        }
        catch (JsonException) { return new FruResult(); }
    }

    /// <summary>取字符串属性（缺键/非字符串 → 空串）。<see cref="DeviceListParser"/> 复用同一实现。</summary>
    internal static string Str(JsonElement root, string name)
        => root.TryGetProperty(name, out var el) && el.ValueKind == JsonValueKind.String ? el.GetString() ?? "" : "";

    /// <summary>取整数属性（缺键/非数字/越界 → 0）。<see cref="DeviceListParser"/> 复用同一实现。</summary>
    internal static int Int(JsonElement root, string name)
    {
        if (root.TryGetProperty(name, out var el) && el.ValueKind == JsonValueKind.Number)
        {
            try { return el.GetInt32(); }
            catch (FormatException) { return 0; }
            catch (OverflowException) { return 0; }
        }
        return 0;
    }

    /// <summary>数组字段：{key,label,&lt;valueProp&gt;[,old]}；非对象项跳过，缺键默认空串。</summary>
    private static IReadOnlyList<FruResultField> Items(JsonElement root, string name, string valueProp)
    {
        var list = new List<FruResultField>();
        if (root.TryGetProperty(name, out var el) && el.ValueKind == JsonValueKind.Array)
        {
            foreach (var item in el.EnumerateArray())
            {
                if (item.ValueKind != JsonValueKind.Object) { continue; }
                list.Add(new FruResultField(Str(item, "key"), Str(item, "label"), Str(item, valueProp))
                {
                    OldValue = Str(item, "old"),
                });
            }
        }
        return list;
    }

    /// <summary>字符串数组（如 writable 的可写字段键列表）；非数组/非字符串项跳过。</summary>
    private static IReadOnlyList<string> StrItems(JsonElement root, string name)
    {
        var list = new List<string>();
        if (root.TryGetProperty(name, out var el) && el.ValueKind == JsonValueKind.Array)
        {
            foreach (var item in el.EnumerateArray())
            {
                if (item.ValueKind == JsonValueKind.String) { list.Add(item.GetString() ?? ""); }
            }
        }
        return list;
    }
}
