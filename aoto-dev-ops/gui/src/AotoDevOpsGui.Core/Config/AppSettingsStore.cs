using System.Text;
using System.Text.Json;
using AotoDevOpsGui.Core.Logging;

namespace AotoDevOpsGui.Core.Config;

/// <summary>
/// <c>%AppData%\AotoDevOpsGui\settings.json</c> 的读写：原子写入、缺省/损坏时回退默认值。
/// </summary>
public sealed class AppSettingsStore
{
    public const string FileName = "settings.json";

    private static readonly JsonSerializerOptions SerializerOptions = new()
    {
        WriteIndented = true,
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
    };

    private readonly string _settingsPath;

    public AppSettingsStore(string? settingsPath = null)
    {
        _settingsPath = string.IsNullOrWhiteSpace(settingsPath)
            ? DefaultPath
            : Path.GetFullPath(settingsPath);
    }

    public static string DefaultPath => Path.Combine(AppLogger.DirectoryPath, FileName);

    public string SettingsPath => _settingsPath;

    public static AppSettings CreateDefaults() => new()
    {
        PowerShellPath = AppSettings.DefaultPowerShellPath,
        OutputDirectory = AppSettings.CreateDefaultOutputDirectory(),
    };

    public AppSettings Load()
    {
        var defaults = CreateDefaults();
        if (!File.Exists(_settingsPath))
        {
            return defaults;
        }

        try
        {
            var json = File.ReadAllText(_settingsPath, Encoding.UTF8);
            var loaded = JsonSerializer.Deserialize<AppSettings>(json, SerializerOptions);
            if (loaded is null)
            {
                return defaults;
            }

            Normalize(loaded, defaults);
            return loaded;
        }
        catch (Exception ex) when (ex is JsonException or IOException or UnauthorizedAccessException or NotSupportedException)
        {
            return defaults;
        }
    }

    public void Save(AppSettings settings)
    {
        ArgumentNullException.ThrowIfNull(settings);

        var directory = Path.GetDirectoryName(_settingsPath);
        if (!string.IsNullOrEmpty(directory))
        {
            Directory.CreateDirectory(directory);
        }

        var json = JsonSerializer.Serialize(settings, SerializerOptions);
        var tempPath = _settingsPath + ".tmp-" + Guid.NewGuid().ToString("N");
        File.WriteAllText(tempPath, json, new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));

        try
        {
            if (File.Exists(_settingsPath))
            {
                File.Replace(tempPath, _settingsPath, destinationBackupFileName: null);
            }
            else
            {
                File.Move(tempPath, _settingsPath);
            }
        }
        finally
        {
            if (File.Exists(tempPath))
            {
                File.Delete(tempPath);
            }
        }
    }

    private static void Normalize(AppSettings loaded, AppSettings defaults)
    {
        loaded.CliPath = Clean(loaded.CliPath);
        loaded.PowerShellPath = Clean(loaded.PowerShellPath, defaults.PowerShellPath);
        loaded.OutputDirectory = Clean(loaded.OutputDirectory, defaults.OutputDirectory);
        loaded.HostsCsvPath = Clean(loaded.HostsCsvPath);
        loaded.CredentialsFile = Clean(loaded.CredentialsFile);
        loaded.BmcUserName = Clean(loaded.BmcUserName);
        loaded.LastSelectedBrand = Clean(loaded.LastSelectedBrand);
        loaded.BrandsDirectory = Clean(loaded.BrandsDirectory);
        loaded.LastPlanPath = Clean(loaded.LastPlanPath);
        loaded.LastOutputDir = Clean(loaded.LastOutputDir);
    }

    private static string Clean(string? value, string fallback = "") =>
        string.IsNullOrWhiteSpace(value) ? fallback : value.Trim();
}
