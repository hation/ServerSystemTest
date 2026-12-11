using H3CFruGui.Core;

namespace H3CFruGui.Tests;

/// <summary>ScanRangeParser：扫描范围输入规范化（三/四段补全、保留 CIDR、去重、按中英文分隔符拆分）。</summary>
public class ScanRangeParserTests
{
    [Fact]
    public void Parse_ThreeOctets_ExpandsToSlash24()
        => Assert.Equal(new[] { "192.168.1.0/24" }, ScanRangeParser.Parse("192.168.1"));

    [Fact]
    public void Parse_FourOctets_ExpandsToSlash32()
        => Assert.Equal(new[] { "10.0.0.10/32" }, ScanRangeParser.Parse("10.0.0.10"));

    [Fact]
    public void Parse_CidrKeptAndDuplicatesRemoved()
        => Assert.Equal(new[] { "10.0.0.0/24", "192.168.1.0/24" },
            ScanRangeParser.Parse("10.0.0.0/24, 10.0.0.0/24；192.168.1"));

    [Fact]
    public void SplitRaw_SplitsCommaChineseCommaSemicolon()
        => Assert.Equal(new[] { "192.168.1", "192.168.2", "10.0.0.0/24" },
            ScanRangeParser.SplitRaw("192.168.1,192.168.2；10.0.0.0/24"));

    [Fact]
    public void Parse_Empty_ReturnsEmpty()
        => Assert.Empty(ScanRangeParser.Parse("  "));
}
