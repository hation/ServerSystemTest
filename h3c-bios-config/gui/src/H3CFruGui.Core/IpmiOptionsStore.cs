using System.Text.Json;

namespace H3CFruGui.Core;

/// <summary>
/// IPMI 配置持久化（不含密码：密码走凭据管理器，<see cref="IpmiOptions.Pass"/> 恒不落盘/恒为 null）。
/// 文件缺失/空/非法 JSON → 默认 <see cref="IpmiOptions"/>（Enabled=true, Port=623）。
/// </summary>
public class IpmiOptionsStore
{
    private readonly string _filePath;

    public IpmiOptionsStore(string filePath)
    {
        _filePath = filePath;
    }

    /// <summary>读取配置；非法 JSON / 缺字段容错回退默认值；Pass 恒为 null（不持久化）。</summary>
    public IpmiOptions Load()
    {
        if (!File.Exists(_filePath)) { return Default(); }
        try
        {
            var text = File.ReadAllText(_filePath).TrimStart('\uFEFF');
            if (string.IsNullOrWhiteSpace(text)) { return Default(); }
            using var doc = JsonDocument.Parse(text);
            if (doc.RootElement.ValueKind != JsonValueKind.Object) { return Default(); }

            var tool = GetString(doc.RootElement, "Tool");
            var user = GetString(doc.RootElement, "User");
            var port = GetInt(doc.RootElement, "Port") ?? 623;
            var enabled = GetBool(doc.RootElement, "Enabled") ?? true;
            return new IpmiOptions(tool, user, null, port, enabled, Preferred: GetBool(doc.RootElement, "Preferred") ?? false);
        }
        catch (JsonException) { return Default(); }
    }

    /// <summary>保存配置：Pass 不落盘（写入 Pass=null）。</summary>
    public void Save(IpmiOptions options)
    {
        var dir = Path.GetDirectoryName(_filePath);
        if (!string.IsNullOrEmpty(dir)) { Directory.CreateDirectory(dir); }
        var persisted = new IpmiOptions(options.Tool, options.User, null, options.Port, options.Enabled, options.Preferred);
        File.WriteAllText(_filePath, JsonSerializer.Serialize(persisted));
    }

    private static IpmiOptions Default() => new(null, null, null);

    /// <summary>大小写不敏感取属性（容忍手写/外部工具写入不同大小写）。</summary>
    private static JsonElement? GetProperty(JsonElement root, string name)
    {
        foreach (var p in root.EnumerateObject())
        {
            if (string.Equals(p.Name, name, StringComparison.OrdinalIgnoreCase)) { return p.Value; }
        }
        return null;
    }

    private static string? GetString(JsonElement root, string name)
    {
        var v = GetProperty(root, name);
        return v is JsonElement el && el.ValueKind == JsonValueKind.String ? el.GetString() : null;
    }

    private static int? GetInt(JsonElement root, string name)
    {
        var v = GetProperty(root, name);
        return v is JsonElement el && el.ValueKind == JsonValueKind.Number && el.TryGetInt32(out var i) ? i : null;
    }

    private static bool? GetBool(JsonElement root, string name)
    {
        var v = GetProperty(root, name);
        return v switch
        {
            JsonElement el when el.ValueKind == JsonValueKind.True => true,
            JsonElement el when el.ValueKind == JsonValueKind.False => false,
            _ => null,
        };
    }
}
