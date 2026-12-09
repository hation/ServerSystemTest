using AotoDevOpsGui.Core.Cli;

namespace AotoDevOpsGui.Tests.Cli;

public class ArgsBuilderTests
{
    [Fact]
    public void QuotesValueTokens()
    {
        Assert.Equal("-User 'admin' -Json", ArgsBuilder.Join(new[] { "-User", "admin", "-Json" }));
    }

    [Fact]
    public void DoublesInnerSingleQuotes()
    {
        Assert.Equal("'O''Brien'", ArgsBuilder.Join(new[] { "O'Brien" }));
    }

    [Fact]
    public void JoinsEmptyListToEmptyString()
    {
        Assert.Equal(string.Empty, ArgsBuilder.Join(Array.Empty<string>()));
    }

    [Fact]
    public void QuotesValuesWithSpacesAndChinese()
    {
        const string path = @"C:\Program Files\批量 安装\plan.json";

        Assert.Equal($"'{path}'", ArgsBuilder.Join(new[] { path }));
    }

    [Fact]
    public void QuotesEmptyValue()
    {
        Assert.Equal("''", ArgsBuilder.Join(new[] { string.Empty }));
    }
}
