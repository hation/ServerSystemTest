using System.Text.Json;

namespace ServerTools.Gui.Core;

/// <summary>登录界面记忆：上次使用的主机、用户名以及「记住密码」勾选状态。只存界面记忆，绝不存密码。</summary>
public sealed class LoginPreferences
{
    /// <summary>上次使用的主机。</summary>
    public string LastHost { get; set; } = "";

    /// <summary>上次使用的用户名。</summary>
    public string LastUser { get; set; } = "";

    /// <summary>「记住密码」是否勾选（密码本身交给凭据存储加密保存）。</summary>
    public bool RememberPassword { get; set; }
}

/// <summary>
/// 登录界面记忆持久化：单个 JSON 文件（camelCase：<c>lastHost</c> / <c>lastUser</c> / <c>rememberPassword</c>）。
/// 只存界面记忆，绝不存密码。
/// 约定：文件缺失/空/非法 JSON/IO/权限异常 → 默认值（空串 / false），绝不抛异常；缺字段按默认值补齐。
/// </summary>
public sealed class LoginPreferencesStore
{
    private static readonly JsonSerializerOptions Options = new()
    {
        WriteIndented = true,
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        PropertyNameCaseInsensitive = true,
    };

    private readonly string _filePath;

    /// <param name="filePath">记忆文件路径（父目录不存在时写入会自动创建）。</param>
    public LoginPreferencesStore(string filePath)
    {
        _filePath = filePath;
    }

    /// <summary>读取记忆；文件缺失/空/非法 JSON/IO/权限异常 → 默认值。</summary>
    public LoginPreferences Load()
    {
        try
        {
            if (!File.Exists(_filePath)) { return new LoginPreferences(); }

            var text = File.ReadAllText(_filePath).TrimStart('\uFEFF');
            if (string.IsNullOrWhiteSpace(text)) { return new LoginPreferences(); }

            var prefs = JsonSerializer.Deserialize<LoginPreferences>(text, Options);
            if (prefs == null) { return new LoginPreferences(); }

            prefs.LastHost ??= "";
            prefs.LastUser ??= "";
            return prefs;
        }
        catch (JsonException) { return new LoginPreferences(); }
        catch (IOException) { return new LoginPreferences(); }
        catch (UnauthorizedAccessException) { return new LoginPreferences(); }
        catch (System.Security.SecurityException) { return new LoginPreferences(); }
        catch (NotSupportedException) { return new LoginPreferences(); }   /* 路径格式不受支持 */
        catch (ArgumentException) { return new LoginPreferences(); }       /* 路径含非法字符 */
    }

    /// <summary>写入记忆（自动创建父目录，原子替换）。</summary>
    public void Save(LoginPreferences prefs)
    {
        var dir = Path.GetDirectoryName(_filePath);
        if (!string.IsNullOrEmpty(dir)) { Directory.CreateDirectory(dir); }

        var tmpPath = _filePath + ".tmp";
        File.WriteAllText(tmpPath, JsonSerializer.Serialize(prefs, Options));
        File.Move(tmpPath, _filePath, overwrite: true);
    }
}
