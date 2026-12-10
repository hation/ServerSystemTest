using AotoDevOpsGui.Core.Config;
using AotoDevOpsGui.Core.Logging;

namespace AotoDevOpsGui.Tests.Config;

public sealed class AppSettingsStoreTests
{
    [Fact]
    public void DefaultPathLivesUnderAppData()
    {
        Assert.Equal(
            Path.Combine(AppLogger.DirectoryPath, "settings.json"),
            AppSettingsStore.DefaultPath);
    }

    [Fact]
    public void LoadReturnsDefaultsWhenFileIsMissing()
    {
        using var temp = new TempDirectory();
        var store = new AppSettingsStore(Path.Combine(temp.Path, "settings.json"));

        var settings = store.Load();

        Assert.Equal("powershell.exe", settings.PowerShellPath);
        Assert.False(string.IsNullOrWhiteSpace(settings.OutputDirectory));
        Assert.Equal(string.Empty, settings.CliPath);
    }

    [Fact]
    public void SaveThenLoadRoundTripsAllFields()
    {
        using var temp = new TempDirectory();
        var store = new AppSettingsStore(Path.Combine(temp.Path, "settings.json"));
        var settings = new AppSettings
        {
            CliPath = @"C:\ops\Batch-OSDeploy.ps1",
            PowerShellPath = @"C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe",
            OutputDirectory = @"C:\ops\outputs\run-1",
            HostsCsvPath = @"C:\ops\config\hosts.csv",
            CredentialsFile = @"C:\ops\config\credentials.json",
            BmcUserName = "opsuser",
            LastSelectedBrand = "h3c",
            BrandsDirectory = @"C:\ops\gui\brands",
            LastPlanPath = @"C:\ops\outputs\run-1\plan-20261210-120000.json",
            LastOutputDir = @"C:\ops\outputs\run-1",
        };

        store.Save(settings);
        var loaded = store.Load();

        Assert.Equal(settings.CliPath, loaded.CliPath);
        Assert.Equal(settings.PowerShellPath, loaded.PowerShellPath);
        Assert.Equal(settings.OutputDirectory, loaded.OutputDirectory);
        Assert.Equal(settings.HostsCsvPath, loaded.HostsCsvPath);
        Assert.Equal(settings.CredentialsFile, loaded.CredentialsFile);
        Assert.Equal(settings.BmcUserName, loaded.BmcUserName);
        Assert.Equal(settings.LastSelectedBrand, loaded.LastSelectedBrand);
        Assert.Equal(settings.BrandsDirectory, loaded.BrandsDirectory);
        Assert.Equal(settings.LastPlanPath, loaded.LastPlanPath);
        Assert.Equal(settings.LastOutputDir, loaded.LastOutputDir);

        var json = File.ReadAllText(store.SettingsPath);
        Assert.Contains("\"lastPlanPath\"", json, StringComparison.Ordinal);
        Assert.Contains("\"lastOutputDir\"", json, StringComparison.Ordinal);
        Assert.DoesNotContain("password", json, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public void LoadTrimsRememberedPlanPathAndOutputDirectory()
    {
        using var temp = new TempDirectory();
        var filePath = Path.Combine(temp.Path, "settings.json");
        File.WriteAllText(
            filePath,
            """
            { "lastPlanPath": "  C:\\ops\\plan.json  ", "lastOutputDir": "  C:\\ops\\out  " }
            """);
        var store = new AppSettingsStore(filePath);

        var loaded = store.Load();

        Assert.Equal(@"C:\ops\plan.json", loaded.LastPlanPath);
        Assert.Equal(@"C:\ops\out", loaded.LastOutputDir);
    }

    [Fact]
    public void SavedFileNeverContainsPasswordFields()
    {
        using var temp = new TempDirectory();
        var filePath = Path.Combine(temp.Path, "settings.json");
        var store = new AppSettingsStore(filePath);

        store.Save(new AppSettings
        {
            CliPath = @"C:\ops\Batch-OSDeploy.ps1",
            BmcUserName = "opsuser",
        });

        var json = File.ReadAllText(filePath);
        Assert.DoesNotContain("password", json, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("\"pass\"", json, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public void LoadReturnsDefaultsWhenFileIsCorrupt()
    {
        using var temp = new TempDirectory();
        var filePath = Path.Combine(temp.Path, "settings.json");
        File.WriteAllText(filePath, "{ this is not json ");
        var store = new AppSettingsStore(filePath);

        var settings = store.Load();

        Assert.Equal("powershell.exe", settings.PowerShellPath);
        Assert.False(string.IsNullOrWhiteSpace(settings.OutputDirectory));
    }

    [Fact]
    public void SaveReplacesPreviousContent()
    {
        using var temp = new TempDirectory();
        var filePath = Path.Combine(temp.Path, "settings.json");
        var store = new AppSettingsStore(filePath);

        store.Save(new AppSettings { BmcUserName = "first" });
        store.Save(new AppSettings { BmcUserName = "second" });

        Assert.Equal("second", store.Load().BmcUserName);
    }

    private sealed class TempDirectory : IDisposable
    {
        public TempDirectory()
        {
            Path = System.IO.Path.Combine(
                System.IO.Path.GetTempPath(),
                "AotoDevOpsGuiAppSettingsTests",
                Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(Path);
        }

        public string Path { get; }

        public void Dispose()
        {
            try
            {
                if (Directory.Exists(Path))
                {
                    Directory.Delete(Path, recursive: true);
                }
            }
            catch (IOException)
            {
            }
            catch (UnauthorizedAccessException)
            {
            }
        }
    }
}
