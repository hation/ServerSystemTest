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

    public static Snapshot Deserialize(string json)
    {
        var snapshot = JsonSerializer.Deserialize<Snapshot>(json, Options)
            ?? throw new JsonException("快照 JSON 为 null，无法反序列化");

        return Validate(snapshot);
    }

    /// <summary>
    /// 浅校验：截断或手改坏的文件会让某些域/列表反序列化成 null，这里按"文件损坏"处理，
    /// 而不是返回一个"看着采集成功、实际什么都没采到"的空快照（那会被下游当成 0 失败）。
    /// 先校验 meta 及其三个清单，再校验各域。
    /// </summary>
    private static Snapshot Validate(Snapshot snapshot)
    {
        if (snapshot.Meta is null)
        {
            throw Incomplete("meta");
        }

        if (snapshot.Meta.ChannelsUsed is null)
        {
            throw Incomplete("meta.channels_used");
        }

        if (snapshot.Meta.Unknowns is null)
        {
            throw Incomplete("meta.unknowns");
        }

        if (snapshot.Meta.Warnings is null)
        {
            throw Incomplete("meta.warnings");
        }

        if (snapshot.Identity is null)
        {
            throw Incomplete("identity");
        }

        if (snapshot.Firmware is null)
        {
            throw Incomplete("firmware");
        }

        if (snapshot.Bios is null)
        {
            throw Incomplete("bios");
        }

        if (snapshot.Boot is null)
        {
            throw Incomplete("boot");
        }

        if (snapshot.Raid is null)
        {
            throw Incomplete("raid");
        }

        if (snapshot.Bmc is null)
        {
            throw Incomplete("bmc");
        }

        return snapshot;
    }

    private static JsonException Incomplete(string field) => new($"快照结构不完整：{field}");
}
