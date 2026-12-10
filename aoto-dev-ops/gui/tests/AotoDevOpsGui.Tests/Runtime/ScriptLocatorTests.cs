using AotoDevOpsGui.Core.Runtime;

namespace AotoDevOpsGui.Tests.Runtime;

public sealed class ScriptLocatorTests
{
    [Fact]
    public void FindsCliFromNestedBinDirectory()
    {
        using var temp = new TempDirectory();
        var scriptPath = Path.Combine(temp.Path, "Batch-OSDeploy.ps1");
        File.WriteAllText(scriptPath, "# cli");
        var exeDir = Path.Combine(temp.Path, "bin", "Debug", "net8.0-windows");
        Directory.CreateDirectory(exeDir);

        var found = ScriptLocator.FindCli(exeDir);

        Assert.Equal(scriptPath, found);
        Assert.Equal(temp.Path, ScriptLocator.FindCliRoot(exeDir));
    }

    [Fact]
    public void FindsCliInExeDirectory()
    {
        using var temp = new TempDirectory();
        var scriptPath = Path.Combine(temp.Path, "Batch-OSDeploy.ps1");
        File.WriteAllText(scriptPath, "# cli");

        Assert.Equal(scriptPath, ScriptLocator.FindCli(temp.Path));
    }

    [Fact]
    public void ReturnsNullWhenCliIsMissing()
    {
        using var temp = new TempDirectory();

        Assert.Null(ScriptLocator.FindCli(temp.Path));
        Assert.Null(ScriptLocator.FindCliRoot(temp.Path));
        Assert.Null(ScriptLocator.FindCli(string.Empty));
    }

    [Fact]
    public void FindsBrandsDirectoryUpwardsFromExeDirectory()
    {
        using var temp = new TempDirectory();
        var brandsDir = Path.Combine(temp.Path, "gui", "brands");
        Directory.CreateDirectory(brandsDir);
        File.WriteAllText(Path.Combine(brandsDir, "h3c.brand.json"), "{}");
        var exeDir = Path.Combine(temp.Path, "gui", "src", "App", "bin", "Debug");
        Directory.CreateDirectory(exeDir);

        Assert.Equal(brandsDir, ScriptLocator.FindBrandsDir(exeDir));
    }

    [Fact]
    public void ReturnsNullWhenBrandsDirectoryIsMissing()
    {
        using var temp = new TempDirectory();

        Assert.Null(ScriptLocator.FindBrandsDir(temp.Path));
        Assert.Null(ScriptLocator.FindBrandsDir(string.Empty));
    }

    private sealed class TempDirectory : IDisposable
    {
        public TempDirectory()
        {
            Path = System.IO.Path.Combine(
                System.IO.Path.GetTempPath(),
                "AotoDevOpsGuiScriptLocatorTests",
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
