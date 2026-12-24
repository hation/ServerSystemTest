using System.Text.Json;

namespace BarcodeScanGui.Core.Storage;

/// <summary>
/// 偏好持久化：单个 JSON 文件（camelCase：<c>imageRetentionDays</c> / <c>batchRetentionDays</c> /
/// <c>autoCleanupEnabled</c> / <c>maxEdge</c> / <c>saveOriginals</c> / <c>autoExport</c>）。
/// 只存纯配置，不含凭据。约定：文件缺失/空/非法 JSON/IO 异常 → <see cref="AppPreferences.Default"/>；
/// 缺字段按 <see cref="AppPreferences.Default"/> 逐字段补齐（不归零）；读到非法值按 <see cref="AppPreferences.Normalize"/> 归一；
/// 写入先写 <c>.tmp</c> 再覆盖，避免留下半截文件。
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

            var dto = JsonSerializer.Deserialize<AppPreferencesJson>(text, Options);
            return dto?.ToPreferences() ?? AppPreferences.Default;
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

/// <summary>
/// <see cref="AppPreferencesStore"/> 读取用的可空 DTO：旧版/手工编辑的文件缺字段时保持 <c>null</c>，
/// 再逐字段回退 <see cref="AppPreferences.Default"/>（不要静默归零/变成 false）。
/// </summary>
internal sealed class AppPreferencesJson
{
    public int? ImageRetentionDays { get; set; }

    public int? BatchRetentionDays { get; set; }

    public bool? AutoCleanupEnabled { get; set; }

    public int? MaxEdge { get; set; }

    public bool? SaveOriginals { get; set; }

    public bool? AutoExport { get; set; }

    /// <summary>缺字段补默认值，最后统一归一非法值。</summary>
    public AppPreferences ToPreferences()
    {
        var defaults = AppPreferences.Default;
        return new AppPreferences(
            ImageRetentionDays ?? defaults.ImageRetentionDays,
            BatchRetentionDays ?? defaults.BatchRetentionDays,
            AutoCleanupEnabled ?? defaults.AutoCleanupEnabled,
            MaxEdge ?? defaults.MaxEdge,
            SaveOriginals ?? defaults.SaveOriginals,
            AutoExport ?? defaults.AutoExport).Normalize();
    }
}
