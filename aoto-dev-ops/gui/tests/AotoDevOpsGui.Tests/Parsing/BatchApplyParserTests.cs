using AotoDevOpsGui.Core.Parsing;

namespace AotoDevOpsGui.Tests.Parsing;

public sealed class BatchApplyParserTests
{
    [Fact]
    public void Parse_ValidJson_ReturnsResult()
    {
        var json = "{\"command\":\"fru-set\",\"kind\":\"fru\",\"total\":2,\"ok\":1,\"failed\":1," +
                   "\"results\":[{\"host\":\"10.0.0.12\",\"ok\":true,\"reason\":\"\"},{\"host\":\"10.0.0.13\",\"ok\":false,\"reason\":\"exit 1\"}]}";

        var result = BatchApplyParser.Parse(json);

        Assert.Equal("fru-set", result.Command);
        Assert.Equal("fru", result.Kind);
        Assert.Equal(2, result.Total);
        Assert.Equal(1, result.Ok);
        Assert.Equal(1, result.Failed);
        Assert.Equal(2, result.Results.Count);
        Assert.Equal("10.0.0.12", result.Results[0].Host);
        Assert.True(result.Results[0].Ok);
        Assert.Equal("10.0.0.13", result.Results[1].Host);
        Assert.False(result.Results[1].Ok);
        Assert.Equal("exit 1", result.Results[1].Reason);
    }

    [Fact]
    public void Parse_ToleratesLeadingLogLines()
    {
        var stdout = "[INFO] 开始\n" +
                     "{\"command\":\"bios-apply\",\"kind\":\"bios\",\"total\":1,\"ok\":1,\"failed\":0," +
                     "\"results\":[{\"host\":\"10.0.0.12\",\"ok\":true,\"reason\":\"\"}]}";

        var result = BatchApplyParser.Parse(stdout);

        Assert.Equal("bios-apply", result.Command);
        Assert.Equal("bios", result.Kind);
        Assert.Single(result.Results);
    }

    [Fact]
    public void Parse_WithoutJsonObject_Throws()
    {
        Assert.Throws<CliResultParseException>(() => BatchApplyParser.Parse("全部是日志，没有 JSON。"));
    }

    [Fact]
    public void Parse_Null_Throws()
    {
        Assert.Throws<CliResultParseException>(() => BatchApplyParser.Parse(null));
    }
}
