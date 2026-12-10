using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>ScriptLocator：两策略（false=BaseDirectory 拼接 / true=向上遍历父目录）。</summary>
public sealed class ScriptLocatorTests
{
    [Fact]
    public void Locate_WhenNotSearchUpwards_CombinesBaseDirectory()
    {
        var name = "ServerTools_" + Guid.NewGuid().ToString("N") + ".ps1";
        var expected = Path.Combine(AppContext.BaseDirectory, name);
        File.WriteAllText(expected, "# test");

        try
        {
            var locator = new ScriptLocator(searchUpwards: false);

            Assert.False(locator.SearchUpwards);
            Assert.Equal(expected, locator.Locate(name));
        }
        finally
        {
            File.Delete(expected);
        }
    }

    [Fact]
    public void Locate_WhenSearchUpwards_FindsInParentDirectory()
    {
        using var temp = new TempDirectory();
        var start = Path.Combine(temp.Path, "bin", "Debug", "net8.0");
        Directory.CreateDirectory(start);

        var name = "ParentScript.ps1";
        var expected = Path.Combine(temp.Path, name);
        File.WriteAllText(expected, "# parent");

        var locator = new ScriptLocator(searchUpwards: true);

        Assert.True(locator.SearchUpwards);
        Assert.Equal(expected, locator.Locate(name, start));
    }

    [Fact]
    public void Locate_WhenSearchUpwardsMissing_ReturnsNull()
    {
        using var temp = new TempDirectory();
        var locator = new ScriptLocator(searchUpwards: true);

        Assert.Null(locator.Locate("DoesNotExist_" + Guid.NewGuid().ToString("N") + ".ps1", temp.Path));
    }

    private sealed class TempDirectory : IDisposable
    {
        public TempDirectory()
        {
            Path = System.IO.Path.Combine(
                System.IO.Path.GetTempPath(),
                "ServerToolsGuiCoreScriptLocatorTests",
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
