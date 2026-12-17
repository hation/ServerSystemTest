using AotoDevOpsGui.Core.Cli;

namespace AotoDevOpsGui.Tests.Cli;

public sealed class CliArgBuilderBatchTests
{
    private readonly CliArgBuilder _builder = new();

    [Fact]
    public void BuildBiosApply_IncludesPlanConfigPathOutputDirJson()
    {
        var args = _builder.BuildBiosApply("admin", @"C:\t\plan.json", @"C:\t\bios.json", @"C:\t\out");

        Assert.Equal(
            new[] { "-Plan", @"C:\t\plan.json", "-User", "admin", "-ConfigPath", @"C:\t\bios.json", "-OutputDir", @"C:\t\out", "-Json" },
            args);
    }

    [Fact]
    public void BuildBiosApply_OmitsOutputDirWhenBlank()
    {
        var args = _builder.BuildBiosApply("admin", @"C:\t\plan.json", @"C:\t\bios.json");

        Assert.Equal(
            new[] { "-Plan", @"C:\t\plan.json", "-User", "admin", "-ConfigPath", @"C:\t\bios.json", "-Json" },
            args);
    }

    [Fact]
    public void BuildFruSet_IncludesPlanFruSetOutputDirJson()
    {
        var args = _builder.BuildFruSet("admin", @"C:\t\plan.json", "ProductName=H3C", @"C:\t\out");

        Assert.Equal(
            new[] { "-Plan", @"C:\t\plan.json", "-User", "admin", "-FruSet", "ProductName=H3C", "-OutputDir", @"C:\t\out", "-Json" },
            args);
    }

    [Fact]
    public void BuildFruSet_EmptyFruSet_Throws()
        => Assert.Throws<CliValidationException>(() => _builder.BuildFruSet("admin", @"C:\t\plan.json", "  ", null));

    [Fact]
    public void BuildBiosApply_RelativePlan_Throws()
        => Assert.Throws<CliValidationException>(() => _builder.BuildBiosApply("admin", "plan.json", @"C:\t\b.json", null));

    [Fact]
    public void BuildBiosApply_RequiresUser()
        => Assert.Throws<CliValidationException>(() => _builder.BuildBiosApply("  ", @"C:\t\plan.json", @"C:\t\b.json", null));
}
