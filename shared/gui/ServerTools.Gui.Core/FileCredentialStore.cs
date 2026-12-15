using System.Text.Json;
using System.Text.Json.Serialization;

namespace ServerTools.Gui.Core;

/// <summary>
/// 文件版凭据存储（<see cref="ICredentialStore"/> 落地实现）：单文件 JSON，
/// 形如 <c>{ "10.0.0.10": { "user": "admin", "pass": "&lt;DPAPI Base64&gt;" } }</c>。
/// 磁盘上只有 DPAPI 密文，不含明文口令。
/// 约定：target 匹配大小写不敏感；文件缺失/空/非法 JSON/IO/权限/路径非法一律视为空表，
/// 绝不把异常冒泡到登录页；单条解密失败只让该条口令为空字符串，不影响其它条目。
/// </summary>
public sealed class FileCredentialStore : ICredentialStore
{
    /// <summary>凭据文件专用附加熵（与 config-state.json 的默认熵区分，互不可解）。</summary>
    public const string CredentialsEntropy = "ServerTools.Gui.credentials.v1";

    private static readonly JsonSerializerOptions Options = new()
    {
        WriteIndented = true,
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        PropertyNameCaseInsensitive = true,
    };

    private readonly string _filePath;

    /// <param name="filePath">凭据文件路径（父目录不存在时写入会自动创建）。</param>
    public FileCredentialStore(string filePath)
    {
        _filePath = filePath;
    }

    /// <summary>读取指定目标的凭据（大小写不敏感）；不存在返回 <c>null</c>。</summary>
    public StoredCredential? Read(string target)
    {
        if (target == null) { return null; }

        var entries = LoadOrEmpty();
        return entries.TryGetValue(target, out var entry)
            ? new StoredCredential(entry.User ?? "", SecretProtector.Unprotect(entry.Pass ?? "", CredentialsEntropy))
            : null;
    }

    /// <summary>写入/覆盖指定目标的凭据；<paramref name="pass"/> 为空视为删除（不落空密文）。</summary>
    public void Write(string target, string user, string pass)
    {
        if (target == null) { return; }
        if (string.IsNullOrEmpty(pass)) { Delete(target); return; }

        var entries = LoadOrEmpty();
        // 大小写不敏感的字典：已存在「大小写不同但相等」的键时直接覆盖，不会留下重复条目
        entries[target] = new CredentialEntry
        {
            User = user ?? "",
            Pass = SecretProtector.Protect(pass, CredentialsEntropy),
        };
        Save(entries);
    }

    /// <summary>
    /// 删除指定目标的凭据（大小写不敏感）。无论条目是否存在都会落盘一次，
    /// 从而把「损坏的 JSON 文件」修复成合法空表；<paramref name="target"/> 为 null/空时不写文件。
    /// </summary>
    public void Delete(string target)
    {
        if (string.IsNullOrEmpty(target)) { return; }

        // 不因「没删到条目」提前返回：坏文件只有写回一次才能自愈，否则会一直留在磁盘上
        var entries = LoadOrEmpty();
        entries.Remove(target);
        Save(entries);
    }

    /// <summary>读取整表；文件缺失/空/非法 JSON/IO/权限/路径非法 → 空表（绝不抛异常）。</summary>
    private Dictionary<string, CredentialEntry> LoadOrEmpty()
    {
        var result = new Dictionary<string, CredentialEntry>(StringComparer.OrdinalIgnoreCase);
        try
        {
            if (!File.Exists(_filePath)) { return result; }

            var text = File.ReadAllText(_filePath).TrimStart('\uFEFF');
            if (string.IsNullOrWhiteSpace(text)) { return result; }

            var data = JsonSerializer.Deserialize<Dictionary<string, CredentialEntry>>(text, Options);
            if (data == null) { return result; }

            foreach (var pair in data)
            {
                if (pair.Value == null) { continue; }
                result[pair.Key] = pair.Value;
            }
        }
        catch (JsonException) { /* 损坏文件按空表处理，后续写入可自愈 */ }
        catch (IOException) { /* 被占用/不可读按空表处理 */ }
        catch (UnauthorizedAccessException) { /* 无读取权限按空表处理 */ }
        catch (System.Security.SecurityException) { /* 安全策略拒绝按空表处理 */ }
        catch (NotSupportedException) { /* 路径格式不受支持按空表处理 */ }
        catch (ArgumentException) { /* 路径含非法字符按空表处理 */ }
        return result;
    }

    /// <summary>原子写入：先写 <c>&lt;file&gt;.tmp</c>，再替换正式文件。</summary>
    private void Save(Dictionary<string, CredentialEntry> entries)
    {
        var dir = Path.GetDirectoryName(_filePath);
        if (!string.IsNullOrEmpty(dir)) { Directory.CreateDirectory(dir); }

        var tmpPath = _filePath + ".tmp";
        File.WriteAllText(tmpPath, JsonSerializer.Serialize(entries, Options));
        File.Move(tmpPath, _filePath, overwrite: true);
    }

    /// <summary>单条凭据：用户名 + DPAPI 密文口令。</summary>
    private sealed class CredentialEntry
    {
        [JsonPropertyName("user")]
        public string User { get; set; } = "";

        [JsonPropertyName("pass")]
        public string Pass { get; set; } = "";
    }
}
