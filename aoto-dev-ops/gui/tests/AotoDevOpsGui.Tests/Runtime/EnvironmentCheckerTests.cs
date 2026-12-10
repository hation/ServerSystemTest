using AotoDevOpsGui.Core.Config;
using AotoDevOpsGui.Core.Runtime;

namespace AotoDevOpsGui.Tests.Runtime;

public sealed class EnvironmentCheckerTests
{
    private readonly EnvironmentChecker _checker = new();

    [Fact]
    public void ReportsOkForValidSettings()
    {
        using var temp = new TempDirectory();
        var settings = CreateValidSettings(temp);

        var report = _checker.Check(settings);

        Assert.True(report.AllOk, BuildFailureSummary(report));
        Assert.All(report.Items, item => Assert.True(item.Ok, $"{item.Name}: {item.Detail}"));
    }

    [Fact]
    public void MissingCliFailsWithActionableDetail()
    {
        using var temp = new TempDirectory();
        var settings = CreateValidSettings(temp);
        settings.CliPath = Path.Combine(temp.Path, "missing", "Batch-OSDeploy.ps1");

        var report = _checker.Check(settings);
        var item = report.Items.Single(i => i.Name.Contains("CLI", StringComparison.Ordinal));

        Assert.False(item.Ok);
        Assert.Contains("Batch-OSDeploy.ps1", item.Detail, StringComparison.Ordinal);
        Assert.False(report.AllOk);
    }

    [Fact]
    public void MissingPowerShellFails()
    {
        using var temp = new TempDirectory();
        var settings = CreateValidSettings(temp);
        settings.PowerShellPath = Path.Combine(temp.Path, "not-a-powershell.exe");

        var report = _checker.Check(settings);
        var item = report.Items.Single(i => i.Name.Contains("PowerShell", StringComparison.Ordinal));

        Assert.False(item.Ok);
        Assert.Contains("powershell", item.Detail, StringComparison.OrdinalIgnoreCase);
        Assert.False(report.AllOk);
    }

    [Fact]
    public void UnwritableOutputDirectoryFails()
    {
        using var temp = new TempDirectory();
        var settings = CreateValidSettings(temp);
        var blockerFile = Path.Combine(temp.Path, "blocker.txt");
        File.WriteAllText(blockerFile, "not a directory");
        settings.OutputDirectory = Path.Combine(blockerFile, "nested");

        var report = _checker.Check(settings);
        var item = report.Items.Single(i => i.Name.Contains("输出目录", StringComparison.Ordinal));

        Assert.False(item.Ok);
        Assert.Contains("不可写", item.Detail, StringComparison.Ordinal);
        Assert.False(report.AllOk);
    }

    [Fact]
    public void EmptyPathsFailInsteadOfThrowing()
    {
        var report = _checker.Check(new AppSettings());

        Assert.False(report.AllOk);
        Assert.Contains(report.Items, i => !i.Ok);
    }

    private static AppSettings CreateValidSettings(TempDirectory temp)
    {
        var scriptPath = Path.Combine(temp.Path, "Batch-OSDeploy.ps1");
        File.WriteAllText(scriptPath, "# cli");

        return new AppSettings
        {
            CliPath = scriptPath,
            PowerShellPath = "powershell.exe",
            OutputDirectory = Path.Combine(temp.Path, "outputs"),
        };
    }

    private static string BuildFailureSummary(EnvironmentReport report) =>
        string.Join("; ", report.Items.Where(i => !i.Ok).Select(i => $"{i.Name}: {i.Detail}"));

    private sealed class TempDirectory : IDisposable
    {
        public TempDirectory()
        {
            Path = System.IO.Path.Combine(
                System.IO.Path.GetTempPath(),
                "AotoDevOpsGuiEnvironmentCheckerTests",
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
