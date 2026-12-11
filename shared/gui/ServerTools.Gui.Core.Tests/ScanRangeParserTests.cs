using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>ScanRangeParser：扫描网段输入规范化（三/四段补全、分隔、去重、范围判定），行为基准照抄 h3c。</summary>
public sealed class ScanRangeParserTests
{
    // 三/四段 Normalize。
    [Theory]
    [InlineData("192.168.1", "192.168.1.0/24")]
    [InlineData("192.168.1.", "192.168.1.0/24")]
    [InlineData("10.0.0", "10.0.0.0/24")]
    [InlineData("192.168.1.10", "192.168.1.10/32")]
    [InlineData("192.168.1.0/24", "192.168.1.0/24")]
    [InlineData("10.0.0.0/28", "10.0.0.0/28")]
    [InlineData("not-a-cidr", "not-a-cidr")]
    public void Normalize_ProducesExpectedCidr(string input, string expected)
        => Assert.Equal(expected, ScanRangeParser.Normalize(input));

    [Fact]
    public void Parse_SplitsCommasAndDeduplicates()
    {
        var result = ScanRangeParser.Parse(" 10.0.0 , 192.168.1.0/24 ; 10.0.0.0/24 ");
        Assert.Equal(new[] { "10.0.0.0/24", "192.168.1.0/24" }, result);
    }

    [Fact]
    public void Parse_Empty_ReturnsEmpty()
    {
        Assert.Empty(ScanRangeParser.Parse(""));
        Assert.Empty(ScanRangeParser.Parse(null));
    }

    [Fact]
    public void Parse_ThreeOctetPrefix_MapsTo24()
    {
        var result = ScanRangeParser.Parse("192.168.1");
        Assert.Single(result);
        Assert.Equal("192.168.1.0/24", result[0]);
    }

    [Fact]
    public void SplitRaw_KeepsUserInputVerbatim()
    {
        var result = ScanRangeParser.SplitRaw(" 10.0.0 , 192.168.1 ; 10.0.0 ");
        Assert.Equal(new[] { "10.0.0", "192.168.1" }, result);
    }

    [Theory]
    [InlineData("10.0.0", true)]
    [InlineData("10.0.0.", true)]
    [InlineData("192.168.1.10", true)]
    [InlineData("192.168.1.0/24", true)]
    [InlineData("https://192.168.1.10", false)]
    [InlineData("not-a-cidr", false)]
    [InlineData("192.168.1.0/40", false)]
    [InlineData("", false)]
    public void LooksLikeRange_ValidatesIpInput(string input, bool expected)
        => Assert.Equal(expected, ScanRangeParser.LooksLikeRange(input));
}
