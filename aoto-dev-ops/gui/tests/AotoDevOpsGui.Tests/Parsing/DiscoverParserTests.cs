using AotoDevOpsGui.Core.Models;
using AotoDevOpsGui.Core.Parsing;

namespace AotoDevOpsGui.Tests.Parsing;

public sealed class DiscoverParserTests
{
    [Fact]
    public void Parse_NewContract_ReadsScannedAndSummary()
    {
        var result = DiscoverParser.Parse(ReadFixture("discover-scanned.json"));

        Assert.Equal(2, result.Candidates.Count);
        Assert.Equal(3, result.Scanned.Count);
        Assert.NotNull(result.Summary);
        Assert.Equal(3, result.Summary!.Targets);
        Assert.Equal(3, result.Summary.Hosts);
        Assert.Equal(2, result.Summary.Open);
        Assert.Equal(2, result.Summary.Candidates);
        Assert.Equal(1.5, result.Summary.ElapsedSec);
        Assert.Equal("10.9.9.0/24", Assert.Single(result.Ranges));
    }

    [Fact]
    public void Parse_LegacyJson_LeavesScannedEmpty()
    {
        var result = DiscoverParser.Parse(ReadFixture("discover.json"));

        Assert.Equal(2, result.Candidates.Count);
        Assert.Empty(result.Scanned);
        Assert.Empty(result.Ranges);
        Assert.Null(result.Summary);
    }

    private static string ReadFixture(string name)
    {
        var path = Path.Combine(AppContext.BaseDirectory, "Fixtures", name);
        Assert.True(File.Exists(path), $"缺少金样：{path}");
        return File.ReadAllText(path);
    }
}
