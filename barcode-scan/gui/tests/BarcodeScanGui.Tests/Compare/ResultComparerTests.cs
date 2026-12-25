using BarcodeScanGui.Core.Compare;

namespace BarcodeScanGui.Tests.Compare;

public class ResultComparerTests
{
    private static ScannerImportResult Scanner() => new(
        new[] { "ABC123", "GHI789", "DEF456" },
        new[] { "Sheet1!A" },
        3,
        1,
        new Dictionary<string, string>
        {
            ["ABC123"] = "Sheet1!A2",
            ["GHI789"] = "Sheet2!B3",
            ["DEF456"] = "Sheet1!A3",
        });

    private static ComparisonCode Code(string text, params string[] sources) => new(text, sources);

    [Fact]
    public void Compare_StrictCase_ReportsMatchedMissingAndExtra()
    {
        var ours = new[] { Code("ABC123", "a.jpg"), Code("DEF456", "b.jpg"), Code("abc123", "c.jpg") };

        var result = ResultComparer.Compare(ours, Scanner(), new ComparisonOptions());

        Assert.Equal(3, result.ScannerTotal);
        Assert.Equal(3, result.OursTotal);
        Assert.Equal(2, result.MatchedCount);
        Assert.Equal(new[] { "ABC123", "DEF456" }, result.Matched.Select(item => item.Text).ToArray());
        Assert.Equal(new[] { "GHI789" }, result.MissingInOurs.Select(item => item.Text).ToArray());
        Assert.Equal("Sheet2!B3", result.MissingInOurs[0].ScannerLocation);
        Assert.Empty(result.MissingInOurs[0].Sources);
        Assert.Equal(new[] { "abc123" }, result.ExtraInOurs.Select(item => item.Text).ToArray());
        Assert.Null(result.ExtraInOurs[0].ScannerLocation);
        Assert.Equal(new[] { "c.jpg" }, result.ExtraInOurs[0].Sources);
        Assert.Equal("Sheet1!A2", result.Matched[0].ScannerLocation);
    }

    [Fact]
    public void Compare_IgnoreCase_MergesCaseVariantsAndKeepsSources()
    {
        var ours = new[] { Code("ABC123", "a.jpg"), Code("DEF456", "b.jpg"), Code("abc123", "c.jpg") };

        var result = ResultComparer.Compare(ours, Scanner(), new ComparisonOptions(IgnoreCase: true));

        Assert.Equal(3, result.ScannerTotal);
        Assert.Equal(2, result.OursTotal);
        Assert.Equal(2, result.MatchedCount);
        Assert.Equal(new[] { "a.jpg", "c.jpg" }, result.Matched[0].Sources);
        Assert.Equal(new[] { "GHI789" }, result.MissingInOurs.Select(item => item.Text).ToArray());
        Assert.Empty(result.ExtraInOurs);
    }

    [Fact]
    public void Compare_PlaceholderAndBlankTexts_AreExcluded()
    {
        var ours = new[] { Code("—", "x.jpg"), Code("  ", "y.jpg"), Code("ZZZ999", "z.jpg") };
        var scanner = new ScannerImportResult(new[] { "—", "ABC123" }, new[] { "Sheet1!A" }, 1, 1, null);

        var result = ResultComparer.Compare(ours, scanner, new ComparisonOptions());

        Assert.Equal(1, result.ScannerTotal);
        Assert.Equal(1, result.OursTotal);
        Assert.Equal(0, result.MatchedCount);
        Assert.Equal(new[] { "ABC123" }, result.MissingInOurs.Select(item => item.Text).ToArray());
        Assert.Equal(new[] { "ZZZ999" }, result.ExtraInOurs.Select(item => item.Text).ToArray());
    }

    [Fact]
    public void Compare_DuplicateScannerCodes_KeepFirstLocationAndCountOnce()
    {
        var scanner = new ScannerImportResult(
            new[] { "ABC123", "ABC123" },
            new[] { "Sheet1!A" },
            2,
            1,
            new Dictionary<string, string> { ["ABC123"] = "Sheet1!A2" });

        var result = ResultComparer.Compare(new[] { Code("ABC123", "a.jpg") }, scanner, new ComparisonOptions());

        Assert.Equal(1, result.ScannerTotal);
        Assert.Equal(1, result.MatchedCount);
        Assert.Empty(result.MissingInOurs);
        Assert.Equal("Sheet1!A2", result.Matched[0].ScannerLocation);
    }

    [Fact]
    public void Compare_ZeroWidthAndSurroundingSpaces_AreNormalized()
    {
        var ours = new[] { Code(" ABC123\u200B ", "a.jpg") };

        var result = ResultComparer.Compare(ours, Scanner(), new ComparisonOptions());

        Assert.Equal("ABC123", result.Matched[0].Text);
        Assert.Equal(1, result.MatchedCount);
        Assert.Empty(result.ExtraInOurs);
    }
}
