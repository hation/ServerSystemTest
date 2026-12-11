using System.Text.Json;
using ServerTools.Gui.Core;

namespace H3CConfigGui.Core;

/// <summary>
/// 配置状态持久化：UTF-8 JSON 落盘。文件缺失/空/非法 JSON → 默认状态（<c>Reboot=false</c>、空列表）。
/// 落盘时 <see cref="ConfigState.AccountPasswords"/> 的每个值经 <see cref="SecretProtector"/> 加密，
/// 读取时解密还原；磁盘上不含明文密码。
/// </summary>
public class ConfigStateStore
{
    private static readonly JsonSerializerOptions Options = new() { WriteIndented = true };

    private readonly string _path;

    public ConfigStateStore(string path)
    {
        _path = path;
    }

    /// <summary>读取配置状态；缺失/空/非法 JSON → 默认状态。</summary>
    public ConfigState Load()
    {
        if (!File.Exists(_path)) { return new ConfigState(); }
        try
        {
            var text = File.ReadAllText(_path).TrimStart('\uFEFF');
            if (string.IsNullOrWhiteSpace(text)) { return new ConfigState(); }
            var file = JsonSerializer.Deserialize<ConfigStateFile>(text);
            if (file == null) { return new ConfigState(); }

            var state = new ConfigState
            {
                Hosts = file.Hosts ?? new List<string>(),
                LastHost = file.LastHost ?? "",
                LastUser = file.LastUser ?? "",
                LastScanRanges = file.LastScanRanges ?? new List<string>(),
                LastExcelPath = file.LastExcelPath ?? "",
                Reboot = file.Reboot,
                Items = file.Items ?? new List<ConfigStateItem>()
            };
            foreach (var kv in file.AccountPasswords ?? new Dictionary<string, string>())
            {
                state.AccountPasswords[kv.Key] = SecretProtector.Unprotect(kv.Value);
            }
            return state;
        }
        catch (JsonException)
        {
            return new ConfigState();
        }
        catch (IOException)
        {
            return new ConfigState();
        }
    }

    /// <summary>保存配置状态（密码加密后落盘）。</summary>
    public void Save(ConfigState state)
    {
        var file = new ConfigStateFile
        {
            Hosts = state.Hosts,
            LastHost = state.LastHost,
            LastUser = state.LastUser,
            LastScanRanges = state.LastScanRanges,
            LastExcelPath = state.LastExcelPath,
            Reboot = state.Reboot,
            Items = state.Items
        };
        foreach (var kv in state.AccountPasswords)
        {
            file.AccountPasswords[kv.Key] = SecretProtector.Protect(kv.Value);
        }

        var dir = Path.GetDirectoryName(_path);
        if (!string.IsNullOrEmpty(dir)) { Directory.CreateDirectory(dir); }
        File.WriteAllText(_path, JsonSerializer.Serialize(file, Options));
    }

    private sealed class ConfigStateFile
    {
        public List<string> Hosts { get; set; } = new();
        public string LastHost { get; set; } = "";
        public string LastUser { get; set; } = "";
        public List<string> LastScanRanges { get; set; } = new();
        public string LastExcelPath { get; set; } = "";
        public bool Reboot { get; set; }
        public List<ConfigStateItem> Items { get; set; } = new();
        public Dictionary<string, string> AccountPasswords { get; set; } = new();
    }
}
