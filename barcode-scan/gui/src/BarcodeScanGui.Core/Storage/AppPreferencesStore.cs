using System.Text.Json;

namespace BarcodeScanGui.Core.Storage;

/// <summary>
/// 偏好持久化：单个 JSON 文件（camelCase：<c>imageRetentionDays</c> / <c>batchRetentionDays</c> /
/// <c>autoCleanupEnabled</c> / <c>maxEdge</c> / <c>saveOriginals</c> / <c>autoExport</c>）。
/// 只存纯配置，不含凭据。约定：文件缺失/空/非法 JSON/IO 异常 → <see cref="AppPreferences.Default"/>；
/// 读到非法值按 <see cref="AppPreferences.Normalize"/> 归一；写入先写 <c>.tmp</c> 再覆盖，避免留下半截文件。
/// </summary>
public sealed class AppPreferencesStore
{
    public const string FolderName = "BarcodeScanGui";
    public const string FileName = "preferences.json";

    private static readonly JsonSerializerOptions Options = new()
    {
        WriteIndented = true,
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        PropertyNameCaseInsensitive = true,
    };

    private readonly string _filePath;

    /// <param name="filePath">偏好文件路径；父目录不存在时写入会自动创建。</param>
    public AppPreferencesStore(string filePath)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(filePath);
        _filePath = filePath;
    }

    /// <summary>默认路径：<c>%AppData%\BarcodeScanGui\preferences.json</c>。</summary>
    public static string DefaultFilePath => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
        FolderName,
        FileName);

    /// <summary>读取偏好；任何缺失/损坏/IO 异常都回退默认值，读到后统一归一。</summary>
    public AppPreferences Load()
    {
        try
        {
            if (!File.Exists(_filePath))
            {
                return AppPreferences.Default;
            }

            var text = File.ReadAllText(_filePath).TrimStart('\uFEFF');
            if (string.IsNullOrWhiteSpace(text))
            {
                return AppPreferences.Default;
            }

            var preferences = JsonSerializer.Deserialize<AppPreferences>(text, Options);
            return preferences?.Normalize() ?? AppPreferences.Default;
        }
        catch (JsonException)
        {
            return AppPreferences.Default;
        }
        catch (IOException)
        {
            return AppPreferences.Default;
        }
        catch (UnauthorizedAccessException)
        {
            return AppPreferences.Default;
        }
        catch (NotSupportedException)
        {
            return AppPreferences.Default;
        }
        catch (ArgumentException)
        {
            return AppPreferences.Default;
        }
    }

    /// <summary>写入偏好：先写 <c>.tmp</c> 再 <see cref="File.Move(string, string, bool)"/> 覆盖，自动创建父目录。</summary>
    public void Save(AppPreferences value)
    {
        ArgumentNullException.ThrowIfNull(value);

        var directory = Path.GetDirectoryName(_filePath);
        if (!string.IsNullOrEmpty(directory))
        {
            Directory.CreateDirectory(directory);
        }

        var temporary = _filePath + ".tmp";
        File.WriteAllText(temporary, JsonSerializer.Serialize(value, Options));
        File.Move(temporary, _filePath, overwrite: true);
    }
}
