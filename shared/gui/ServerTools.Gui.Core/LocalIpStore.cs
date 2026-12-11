using System.Text.Json;
using System.Text.Json.Serialization;

namespace ServerTools.Gui.Core;

/// <summary>IP 预设：地址 + 前缀长度。<see cref="Text"/> 为展示文案（/24 时省略前缀）。</summary>
public sealed record LocalIpPreset(string Ip, int PrefixLength)
{
    /// <summary>展示文案：前缀为 24 时只显示 IP，否则显示 <c>ip/prefix</c>。</summary>
    [JsonIgnore]
    public string Text => PrefixLength == 24 ? Ip : $"{Ip}/{PrefixLength}";
}

/// <summary>网卡原配置备份：恢复「上次设置」所需的最小信息。</summary>
public sealed record LocalIpBackup(
    string AdapterId, string AdapterName, LocalIpMode Mode, string Ip, int PrefixLength,
    string Gateway, string SavedAtUtc);

/// <summary>本机 IP 本地状态：用户预设与按网卡 Id 索引的备份。</summary>
public sealed class LocalIpState
{
    /// <summary>预设列表（最新在前）。</summary>
    public IReadOnlyList<LocalIpPreset> Presets { get; set; } = new List<LocalIpPreset>();

    /// <summary>按 <see cref="LocalIpBackup.AdapterId"/> 索引的备份。</summary>
    public Dictionary<string, LocalIpBackup> Backups { get; set; } = new();
}

/// <summary>
/// 本机 IP 预设/备份持久化：单个 JSON 文件（<c>{ "Presets": [...], "Backups": { ... } }</c>）。
/// 约定：文件缺失/空/非法 JSON 回退默认（预设为内置四值、备份为空），绝不抛异常；
/// 预设与备份的去重、上限等规则由静态方法提供。
/// </summary>
public sealed class LocalIpStore
{
    /// <summary>预设数量上限（保留最新的）。</summary>
    private const int MaxPresets = 12;

    private static readonly JsonSerializerOptions Options = new()
    {
        WriteIndented = true,
        Converters = { new JsonStringEnumConverter() },
    };

    private static readonly LocalIpPreset[] BuiltInPresets =
    {
        new("192.168.1.100", 24),
        new("192.168.0.100", 24),
        new("192.168.2.100", 24),
        new("192.168.70.125", 24),
    };

    private readonly string _filePath;

    public LocalIpStore(string filePath)
    {
        _filePath = filePath;
    }

    /// <summary>内置预设（各品牌默认 BMC 网段）。</summary>
    public static IReadOnlyList<LocalIpPreset> DefaultPresets { get; } = BuiltInPresets;

    /// <summary>读取状态；文件缺失/空/非法 JSON → 默认状态（预设为内置四值、备份为空）。</summary>
    public LocalIpState Load()
    {
        if (!File.Exists(_filePath)) { return CreateDefaultState(); }
        try
        {
            var text = File.ReadAllText(_filePath).TrimStart('\uFEFF');
            if (string.IsNullOrWhiteSpace(text)) { return CreateDefaultState(); }

            var state = JsonSerializer.Deserialize<LocalIpState>(text, Options);
            if (state == null) { return CreateDefaultState(); }

            state.Presets ??= new List<LocalIpPreset>(DefaultPresets);
            state.Backups ??= new Dictionary<string, LocalIpBackup>();
            return state;
        }
        catch (JsonException) { return CreateDefaultState(); }
        catch (IOException) { return CreateDefaultState(); }
    }

    /// <summary>写入状态（自动创建父目录）；序列化缩进、枚举以字符串表示。</summary>
    public void Save(LocalIpState state)
    {
        var dir = Path.GetDirectoryName(_filePath);
        if (!string.IsNullOrEmpty(dir)) { Directory.CreateDirectory(dir); }
        File.WriteAllText(_filePath, JsonSerializer.Serialize(state, Options));
    }

    /// <summary>加入预设：按 <c>Ip + PrefixLength</c> 去重，最新在前，最多保留 12 个。</summary>
    public static IReadOnlyList<LocalIpPreset> AddPreset(
        IReadOnlyList<LocalIpPreset> presets, LocalIpPreset preset)
    {
        var result = new List<LocalIpPreset> { preset };
        if (presets != null)
        {
            foreach (var existing in presets)
            {
                if (existing.Ip == preset.Ip && existing.PrefixLength == preset.PrefixLength) { continue; }
                result.Add(existing);
                if (result.Count >= MaxPresets) { break; }
            }
        }
        return result;
    }

    /// <summary>查找备份：先按网卡 Id，未命中再按连接名（忽略大小写）匹配第一条。</summary>
    public static LocalIpBackup? FindBackup(LocalIpState state, string adapterId, string adapterName)
    {
        if (state?.Backups == null) { return null; }

        if (state.Backups.TryGetValue(adapterId, out var byId)) { return byId; }

        foreach (var backup in state.Backups.Values)
        {
            if (string.Equals(backup.AdapterName, adapterName, StringComparison.OrdinalIgnoreCase))
            {
                return backup;
            }
        }
        return null;
    }

    /// <summary>移除指定网卡的备份（不存在则无操作）。</summary>
    public static void RemoveBackup(LocalIpState state, string adapterId)
    {
        state?.Backups?.Remove(adapterId);
    }

    private static LocalIpState CreateDefaultState() => new()
    {
        Presets = new List<LocalIpPreset>(DefaultPresets),
        Backups = new Dictionary<string, LocalIpBackup>(),
    };
}
