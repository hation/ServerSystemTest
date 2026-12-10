using AotoDevOpsGui.Core.Config;

namespace AotoDevOpsGui.Tests.Config;

public sealed class PlanOutputValidatorTests
{
    [Fact]
    public void ReturnsTrueWhenDirectoryDoesNotExist()
    {
        using var temp = new TempDirectory();
        var output = Path.Combine(temp.Path, "not-created");

        Assert.True(PlanOutputValidator.IsUsable(output));
    }

    [Fact]
    public void ReturnsTrueForEmptyExistingDirectory()
    {
        using var temp = new TempDirectory();
        var output = Path.Combine(temp.Path, "empty");
        Directory.CreateDirectory(output);

        Assert.True(PlanOutputValidator.IsUsable(output));
    }

    [Fact]
    public void ReturnsFalseWhenDirectoryHasFiles()
    {
        using var temp = new TempDirectory();
        var output = Path.Combine(temp.Path, "used");
        Directory.CreateDirectory(output);
        File.WriteAllText(Path.Combine(output, "plan.json"), "{}");

        Assert.False(PlanOutputValidator.IsUsable(output));
    }

    [Fact]
    public void ReturnsFalseWhenDirectoryHasSubDirectories()
    {
        using var temp = new TempDirectory();
        var output = Path.Combine(temp.Path, "used");
        Directory.CreateDirectory(Path.Combine(output, "nested"));

        Assert.False(PlanOutputValidator.IsUsable(output));
    }

    [Fact]
    public void ReturnsFalseWhenPathIsExistingFile()
    {
        using var temp = new TempDirectory();
        var file = Path.Combine(temp.Path, "file.txt");
        File.WriteAllText(file, "x");

        Assert.False(PlanOutputValidator.IsUsable(file));
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("   ")]
    public void ReturnsFalseWhenPathIsEmpty(string? output)
    {
        Assert.False(PlanOutputValidator.IsUsable(output));
    }

    [Fact]
    public void ReturnsFalseForInvalidPath()
    {
        Assert.False(PlanOutputValidator.IsUsable("\0bad"));
    }

    private sealed class TempDirectory : IDisposable
    {
        public TempDirectory()
        {
            Path = System.IO.Path.Combine(
                System.IO.Path.GetTempPath(),
                "AotoDevOpsGuiPlanOutputTests",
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
