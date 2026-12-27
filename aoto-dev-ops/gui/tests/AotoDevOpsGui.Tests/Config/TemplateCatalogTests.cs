using AotoDevOpsGui.Core.Config;

namespace AotoDevOpsGui.Tests.Config;

public sealed class TemplateCatalogTests
{
    [Fact]
    public void ListFiltersByOsAndExcludesLegacyAndInvalidFiles()
    {
        using var temp = new TempDirectory();
        temp.WriteText("kylin-a.template", "kylin a");
        temp.WriteText("kylin-b.template", "kylin b");
        temp.WriteText("windows-x.template", "windows x");
        temp.WriteText("kylin-ks.template", "legacy kylin");
        temp.WriteText("windows-autounattend.template", "legacy windows");
        temp.WriteText("note.txt", "not a template");
        temp.WriteText("foo-bar.template", "bad prefix");

        Assert.Equal(
            new[] { "kylin-a", "kylin-b" },
            TemplateCatalog.List(temp.Path, "kylin"));
        Assert.Equal(
            new[] { "windows-x" },
            TemplateCatalog.List(temp.Path, "windows"));
        Assert.Equal(
            new[] { "kylin-a", "kylin-b", "windows-x" },
            TemplateCatalog.List(temp.Path, string.Empty));
    }

    [Fact]
    public void ListOsFilterIsCaseInsensitive()
    {
        using var temp = new TempDirectory();
        temp.WriteText("KYLIN-A.TEMPLATE", "kylin a");
        temp.WriteText("windows-x.template", "windows x");

        Assert.Equal(
            new[] { "KYLIN-A" },
            TemplateCatalog.List(temp.Path, "Kylin"));
        Assert.Equal(
            new[] { "windows-x" },
            TemplateCatalog.List(temp.Path, "WINDOWS"));
    }

    [Fact]
    public void ListMissingOrBlankDirectoryReturnsEmpty()
    {
        using var temp = new TempDirectory();
        var missing = Path.Combine(temp.Path, "no-such-dir");

        Assert.Empty(TemplateCatalog.List(missing, "kylin"));
        Assert.Empty(TemplateCatalog.List(null, "kylin"));
        Assert.Empty(TemplateCatalog.List("   ", "kylin"));
    }

    [Fact]
    public void DefaultForReturnsDefaultsAndEmptyForUnknownOs()
    {
        Assert.Equal("kylin-v10sp3-desktop", TemplateCatalog.DefaultFor("kylin"));
        Assert.Equal("kylin-v10sp3-desktop", TemplateCatalog.DefaultFor("KYLIN"));
        Assert.Equal("windows-server2022", TemplateCatalog.DefaultFor("windows"));
        Assert.Equal("windows-server2022", TemplateCatalog.DefaultFor(" Windows "));
        Assert.Equal(string.Empty, TemplateCatalog.DefaultFor("other"));
        Assert.Equal(string.Empty, TemplateCatalog.DefaultFor(string.Empty));
        Assert.Equal(string.Empty, TemplateCatalog.DefaultFor(null!));
    }

    private sealed class TempDirectory : IDisposable
    {
        public TempDirectory()
        {
            Path = System.IO.Path.Combine(
                System.IO.Path.GetTempPath(),
                "AotoDevOpsGuiTests",
                Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(Path);
        }

        public string Path { get; }

        public void WriteText(string name, string content)
        {
            File.WriteAllText(System.IO.Path.Combine(Path, name), content);
        }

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
                // 测试清理失败不掩盖断言结果
            }
        }
    }
}