using H3CConfigGui.Core;

namespace H3CConfigGui.Tests;

public class ArgsBuilderTests
{
    [Fact]
    public void JoinArgs_PlainArgs_StayUnquoted()
    {
        var s = ArgsBuilder.JoinArgs(new[] { "-Yes", "-Level", "3" });
        Assert.Equal("-Yes -Level 3", s);
    }

    [Fact]
    public void JoinArgs_MultiDevList_IsQuoted()
    {
        // "3,5" 含逗号，PS 裸传会被解析成数组，必须单引号包裹
        var s = ArgsBuilder.JoinArgs(new[] { "-DevList", "3,5" });
        Assert.Equal("-DevList '3,5'", s);
    }

    [Fact]
    public void JoinArgs_ValueWithSingleQuote_DoublesQuote()
    {
        var s = ArgsBuilder.JoinArgs(new[] { "-Batch", "A'B" });
        Assert.Equal("-Batch 'A''B'", s);
    }
}
