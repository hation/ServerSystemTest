using System.Text.Encodings.Web;
using System.Text.Json;
using ServerRestore.Core.Model;

namespace ServerRestore.Core.Serialization;

/// <summary>
/// 快照 JSON 的唯一序列化入口：snake_case 属性名，字典键原样保留。
/// 其它地方不要自己 new <see cref="JsonSerializerOptions"/>，需要序列化时走这里。
/// </summary>
public static class SnapshotJson
{
    private static readonly JsonSerializerOptions Options = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.SnakeCaseLower,
        PropertyNameCaseInsensitive = true,
        WriteIndented = true,
        // 快照里有中文机型/告警文案，避免落盘成 \uXXXX 噪音（只放宽 HTML 敏感字符）
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping
    };

    public static string Serialize(Snapshot snapshot) => JsonSerializer.Serialize(snapshot, Options);

    public static Snapshot Deserialize(string json) =>
        JsonSerializer.Deserialize<Snapshot>(json, Options)
        ?? throw new JsonException("快照 JSON 为 null，无法反序列化");
}
