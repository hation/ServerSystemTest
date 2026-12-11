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

    // 目录定位：searchUpwards=false 直接拼接（不校验存在性，与 h3c ScriptPaths 一致）。
    [Fact]
    public void LocateDirectory_WhenNotSearchUpwards_CombinesBaseDirectoryEvenIfMissing()
    {
        var locator = new ScriptLocator(searchUpwards: false);

        Assert.Equal(Path.Combine(AppContext.BaseDirectory, "out"), locator.LocateDirectory("out"));
        Assert.Equal(Path.Combine(AppContext.BaseDirectory, "backups"), locator.LocateDirectory("backups"));
    }

    // 目录定位：searchUpwards=true 向上遍历命中父目录。
    [Fact]
    public void LocateDirectory_WhenSearchUpwards_FindsDirectoryInParent()
    {
        using var temp = new TempDirectory();
        var start = Path.Combine(temp.Path, "bin", "Debug", "net8.0");
        Directory.CreateDirectory(start);
        var expected = Path.Combine(temp.Path, "scripts");
        Directory.CreateDirectory(expected);

        var locator = new ScriptLocator(searchUpwards: true);

        Assert.Equal(expected, locator.LocateDirectory("scripts", start));
    }

    [Fact]
    public void LocateDirectory_WhenSearchUpwardsMissing_ReturnsNull()
    {
        using var temp = new TempDirectory();
        var locator = new ScriptLocator(searchUpwards: true);

        Assert.Null(locator.LocateDirectory("MissingDir_" + Guid.NewGuid().ToString("N"), temp.Path));
    }

    // 多候选目录定位（对应 aoto FindBrandsDir：每层按顺序试 brands / gui/brands）。
    [Fact]
    public void LocateDirectory_WithMultipleCandidates_FindsFirstExistingPerLevel()
    {
        using var temp = new TempDirectory();
        var start = Path.Combine(temp.Path, "bin", "net8.0");
        Directory.CreateDirectory(start);
        var expected = Path.Combine(temp.Path, "gui", "brands");
        Directory.CreateDirectory(expected);

        var locator = new ScriptLocator(searchUpwards: true);

        Assert.Equal(expected, locator.LocateDirectory(new[] { "brands", "gui/brands" }, start));
    }

    [Fact]
    public void LocateDirectory_WithMultipleCandidates_NotSearchUpwards_ReturnsFirstCandidate()
    {
        var locator = new ScriptLocator(searchUpwards: false);

        Assert.Equal(
            Path.Combine(AppContext.BaseDirectory, "out"),
            locator.LocateDirectory(new[] { "out", "backups" }));
    }

    // 谓词过滤：同层候选按顺序探测，跳过不满足谓词（缺 *.brand.json）的目录，命中含品牌清单者。
    [Fact]
    public void LocateDirectory_WithPredicate_SkipsDirectoriesMissingBrandJson()
    {
        using var temp = new TempDirectory();
        var start = Path.Combine(temp.Path, "bin", "net8.0");
        Directory.CreateDirectory(start);
        Directory.CreateDirectory(Path.Combine(temp.Path, "brands"));
        var expected = Path.Combine(temp.Path, "gui", "brands");
        Directory.CreateDirectory(expected);
        File.WriteAllText(Path.Combine(expected, "h3c.brand.json"), "{}");

        var locator = new ScriptLocator(searchUpwards: true);

        Assert.Equal(
            expected,
            locator.LocateDirectory(new[] { "brands", "gui/brands" }, start, dir => Directory.EnumerateFiles(dir, "*.brand.json").Any()));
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
