using AotoDevOpsGui.Core.Models;
using AotoDevOpsGui.Core.Parsing;
using ServerTools.Gui.Core;
using JsonResultParser = AotoDevOpsGui.Core.Parsing.JsonResultParser;

namespace AotoDevOpsGui.Tests.Parsing;

public sealed class JsonResultParserTests
{
    [Fact]
    public void ParsesDiscoverGoldenSample()
    {
        var result = JsonResultParser.Parse<DiscoverResult>(ReadFixture("discover.json"));

        Assert.Equal(2, result.Candidates.Count);
        Assert.Equal("192.0.2.11", result.Candidates[0].Ip);
        Assert.Equal(443, result.Candidates[0].Port);
        Assert.Equal("H3C", result.Candidates[0].Brand);
        Assert.Equal("https://192.0.2.11", result.Candidates[0].Base);
        Assert.Equal("mock", result.Candidates[0].Source);
    }

    [Fact]
    public void ParsesPrepareGoldenSample()
    {
        var result = JsonResultParser.Parse<PrepareResult>(ReadFixture("prepare.json"));

        Assert.Equal("20261210-064850", result.PlanId);
        Assert.False(string.IsNullOrWhiteSpace(result.PlanPath));
        Assert.Equal(2, result.Hosts);
        Assert.Equal(2, result.Allowed);
    }

    [Fact]
    public void ParsesInstallGoldenSample()
    {
        var result = JsonResultParser.Parse<InstallBatchResult>(ReadFixture("install.json"));

        Assert.Equal("20261210-064850", result.PlanId);
        Assert.False(string.IsNullOrWhiteSpace(result.PlanPath));
        Assert.Equal(2, result.Total);
        Assert.Equal(1, result.Done);
        Assert.Equal(1, result.Failed);
        Assert.Equal(0, result.Skipped);
        Assert.Equal(2, result.Resumed);
        Assert.Equal(2, result.Results.Count);
        Assert.Equal("192.168.1.12", result.Results[0].Ip);
        Assert.Equal("FAILED(NEEDS_CONFIRMATION)", result.Results[0].State);
        Assert.False(result.Results[0].Ok);
        Assert.Equal("DONE_UNVERIFIED", result.Results[1].State);
        Assert.True(result.Results[1].Ok);
        Assert.EndsWith("summary.csv", result.SummaryCsv);
        Assert.EndsWith("summary.md", result.SummaryMd);
    }

    [Fact]
    public void ParsesStatusGoldenSample()
    {
        var result = JsonResultParser.Parse<StatusResult>(ReadFixture("status.json"));

        Assert.Equal("20261210-064850", result.PlanId);
        Assert.Equal(2, result.Total);
        Assert.Equal(1, result.Done);
        Assert.Equal(1, result.Failed);
        Assert.Equal(0, result.Skipped);
        Assert.Equal(2, result.JournalCount);
        Assert.Equal(2, result.Hosts.Count);
        Assert.Equal("node-012", result.Hosts[0].Hostname);
        Assert.Equal("FAILED(NEEDS_CONFIRMATION)", result.Hosts[0].State);
        Assert.Equal(1, result.Hosts[0].Attempts);
        Assert.Equal("DONE_UNVERIFIED", result.Hosts[1].State);
    }

    [Fact]
    public void ParsesCleanupGoldenSample()
    {
        var result = JsonResultParser.Parse<CleanupResult>(ReadFixture("cleanup.json"));

        Assert.Equal("20261210-064850", result.PlanId);
        Assert.Equal(2, result.Cleaned);
        Assert.Equal(0, result.Failed);
        Assert.Equal(2, result.Results.Count);
        Assert.Equal("192.168.1.12", result.Results[0].Ip);
        Assert.True(result.Results[0].Ok);
        Assert.Equal("CLEANED", result.Results[0].State);
    }

    [Fact]
    public void ParsesBmcAccountGoldenSample()
    {
        var result = JsonResultParser.Parse<BmcAccountResult>(ReadFixture("bmc-account.json"));

        Assert.Equal("20261210-064850", result.PlanId);
        Assert.Equal("EnsureOps", result.Action);
        Assert.Equal("Administrator", result.Role);
        Assert.Equal(2, result.Total);
        Assert.Equal(2, result.Ok);
        Assert.Equal(0, result.Failed);
        Assert.Equal(2, result.Results.Count);
        Assert.Equal("192.168.1.12", result.Results[0].Ip);
        Assert.True(result.Results[0].Ok);
        Assert.Equal("created", result.Results[0].Action);
    }

    [Fact]
    public void MatchesPropertyNamesCaseInsensitively()
    {
        const string json = """
            {"COMMAND":"discover","CANDIDATES":[{"IP":"10.0.0.1","PORT":"443","BRAND":"H3C"}]}
            """;

        var result = JsonResultParser.Parse<DiscoverResult>(json);

        Assert.Single(result.Candidates);
        Assert.Equal("10.0.0.1", result.Candidates[0].Ip);
        Assert.Equal(443, result.Candidates[0].Port);
    }

    [Fact]
    public void ToleratesUnknownFields()
    {
        const string json = """
            {"command":"prepare","planId":"p1","planPath":"C:\\out\\plan-p1.json","hosts":1,"allowed":1,"futureField":{"nested":true}}
            """;

        var result = JsonResultParser.Parse<PrepareResult>(json);

        Assert.Equal("p1", result.PlanId);
        Assert.Equal(1, result.Hosts);
    }

    [Fact]
    public void MissingFieldsUseDefaults()
    {
        var result = JsonResultParser.Parse<DiscoverResult>("""{"command":"discover"}""");

        Assert.NotNull(result.Candidates);
        Assert.Empty(result.Candidates);
    }

    [Fact]
    public void TypeMismatchDegradesWithoutThrowing()
    {
        const string json = """
            {"command":"install","total":"2","done":"not-a-number","results":[{"ip":123,"ok":"true","state":456}]}
            """;

        var result = JsonResultParser.Parse<InstallBatchResult>(json);

        Assert.Equal(2, result.Total);
        Assert.Equal(0, result.Done);
        Assert.Single(result.Results);
        Assert.Equal("123", result.Results[0].Ip);
        Assert.True(result.Results[0].Ok);
        Assert.Equal("456", result.Results[0].State);
    }

    [Fact]
    public void ToleratesBomAndLeadingLogLines()
    {
        var text = "\uFEFF[INFO] PowerShell banner\n[INFO] starting\n" + ReadFixture("discover.json") + "\n";

        var result = JsonResultParser.Parse<DiscoverResult>(text);

        Assert.Equal(2, result.Candidates.Count);
    }

    [Fact]
    public void FindsLastJsonObjectIgnoringBracesInsideStrings()
    {
        var json = JsonResultParser.FindLastJsonObject("[INFO] log\n{\"reason\":\"a } b { c\",\"ok\":true}\n");

        Assert.Equal("""{"reason":"a } b { c","ok":true}""", json);
    }

    [Fact]
    public void ThrowsWhenNoJsonObjectPresent()
    {
        var ex = Assert.Throws<CliResultParseException>(() => JsonResultParser.Parse<DiscoverResult>("全部是日志，没有 JSON。"));

        Assert.False(string.IsNullOrWhiteSpace(ex.Message));
    }

    [Fact]
    public void ThrowsAndTruncatesRawOutputForBrokenJson()
    {
        var raw = new string('x', 5000) + "\n{\"command\":\"discover\",\"candidates\":[}";

        var ex = Assert.Throws<CliResultParseException>(() => JsonResultParser.Parse<DiscoverResult>(raw));

        Assert.Equal(4096, ex.RawOutput.Length);
        Assert.Contains(ex.RawOutput, ex.Message);
        Assert.DoesNotContain(new string('x', 4097), ex.Message);
    }

    [Fact]
    public void TruncatesRawOutputByUtf8BytesWithoutSplittingCharacters()
    {
        var raw = new string('中', 2000) + "tail";

        var ex = Assert.Throws<CliResultParseException>(() => JsonResultParser.Parse<DiscoverResult>(raw));

        Assert.Equal(4096 / 3, ex.RawOutput.Length);
        Assert.All(ex.RawOutput, c => Assert.Equal('中', c));
        Assert.DoesNotContain("\uFFFD", ex.RawOutput);
    }

    [Fact]
    public void ThrowsWhenTrailingResultIsTruncatedEvenIfEarlierLogHasBraces()
    {
        const string stdout = "[INFO] cfg={}\n{\"command\":\"discover\",\"candidates\":[";

        Assert.Throws<CliResultParseException>(() => JsonResultParser.Parse<DiscoverResult>(stdout));
    }

    [Fact]
    public void ThrowsWhenTruncationStopsAtNestedObjectClose()
    {
        const string stdout = "{\"command\":\"discover\",\"candidates\":[{\"ip\":\"1\"}";

        Assert.Throws<CliResultParseException>(() => JsonResultParser.Parse<DiscoverResult>(stdout));
    }

    [Fact]
    public void ThrowsWhenCandidateDoesNotStartAtLineStart()
    {
        const string stdout = "[INFO] cfg={\"ip\":\"1\"}";

        Assert.Throws<CliResultParseException>(() => JsonResultParser.Parse<DiscoverResult>(stdout));
    }

    [Fact]
    public void ThrowsWhenIndentedTruncationStopsAtNestedObjectClose()
    {
        var fixture = ReadFixture("discover.json");
        var sourceIndex = fixture.IndexOf("\"source\"", StringComparison.Ordinal);
        var closeIndex = fixture.IndexOf('}', sourceIndex);
        var truncated = fixture[..(closeIndex + 1)];

        Assert.Throws<CliResultParseException>(() => JsonResultParser.Parse<DiscoverResult>(truncated));
    }

    [Fact]
    public void ParsesBomPrefixedTopLevelJsonWithoutLogLines()
    {
        var stdout = "\uFEFF" + ReadFixture("discover.json");

        var result = JsonResultParser.Parse<DiscoverResult>(stdout);

        Assert.Equal(2, result.Candidates.Count);
    }

    [Fact]
    public void ParsesTrailingResultEvenIfEarlierLogHasBraces()
    {
        const string stdout = "[INFO] cfg={}\n{\"command\":\"discover\",\"candidates\":[]}";

        var result = JsonResultParser.Parse<DiscoverResult>(stdout);

        Assert.Empty(result.Candidates);
    }

    [Fact]
    public void ParsesGoldenSampleAfterLogLines()
    {
        var stdout = "[INFO] started\n" + ReadFixture("discover.json");

        var result = JsonResultParser.Parse<DiscoverResult>(stdout);

        Assert.Equal(2, result.Candidates.Count);
    }

    [Fact]
    public void TruncateToleratesLoneSurrogate()
    {
        var raw = new string('中', 2000) + "\uD800tail";

        var ex = Assert.Throws<CliResultParseException>(() => JsonResultParser.Parse<DiscoverResult>(raw));

        Assert.Equal(1365, ex.RawOutput.Length);
    }

    private static string ReadFixture(string name)
    {
        var path = Path.Combine(AppContext.BaseDirectory, "Fixtures", name);
        Assert.True(File.Exists(path), $"缺少金样：{path}");
        return File.ReadAllText(path);
    }
}
