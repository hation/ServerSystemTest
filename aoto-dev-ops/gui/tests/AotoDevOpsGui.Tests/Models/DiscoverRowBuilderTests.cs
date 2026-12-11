using AotoDevOpsGui.Core.Models;
using ServerTools.Gui.Core;

namespace AotoDevOpsGui.Tests.Models;

public sealed class DiscoverRowBuilderTests
{
    [Fact]
    public void Build_DefaultSelectsOnlyH3C()
    {
        var result = new DiscoverResult
        {
            Candidates = new[]
            {
                Candidate("10.9.9.21", "H3C"),
                Candidate("10.9.9.22", "Dell"),
            },
            Scanned = new[]
            {
                Scan("10.9.9.21", 443, "open", "H3C"),
                Scan("10.9.9.22", 443, "open", "Dell"),
            },
        };

        var rows = DiscoverRowBuilder.Build(result);

        var h3c = Assert.Single(rows, r => r.Ip == "10.9.9.21");
        Assert.True(h3c.IsSelected);
        Assert.True(h3c.CanSelect);

        var dell = Assert.Single(rows, r => r.Ip == "10.9.9.22");
        Assert.False(dell.IsSelected);
        Assert.True(dell.CanSelect);
    }

    [Fact]
    public void Build_ClosedAndFilteredRowsCannotSelect()
    {
        var result = new DiscoverResult
        {
            Scanned = new[]
            {
                Scan("10.9.9.23", 443, "closed", string.Empty),
                Scan("10.9.9.24", 443, "filtered", string.Empty),
            },
        };

        var rows = DiscoverRowBuilder.Build(result);

        var closed = Assert.Single(rows, r => r.Ip == "10.9.9.23");
        Assert.False(closed.CanSelect);
        Assert.Equal("关闭", closed.StatusText);

        var filtered = Assert.Single(rows, r => r.Ip == "10.9.9.24");
        Assert.False(filtered.CanSelect);
        Assert.Equal("已过滤", filtered.StatusText);
    }

    [Fact]
    public void Build_LegacyResult_SynthesizesRowsFromCandidates()
    {
        var result = new DiscoverResult
        {
            Candidates = new[]
            {
                Candidate("10.9.9.21", "H3C"),
                Candidate("10.9.9.22", "Dell"),
            },
        };

        var rows = DiscoverRowBuilder.Build(result);

        Assert.Equal(2, rows.Count);
        Assert.All(rows, r =>
        {
            Assert.True(r.IsCandidate);
            Assert.True(r.CanSelect);
            Assert.Equal("开放", r.StatusText);
        });
    }

    private static DiscoverCandidate Candidate(string ip, string brand)
        => new()
        {
            Ip = ip,
            Port = 443,
            Brand = brand,
            Base = $"https://{ip}",
            Source = "subnet",
        };

    private static DiscoverScan Scan(string ip, int port, string state, string brand)
        => new()
        {
            Target = $"{ip}:{port}",
            Ip = ip,
            Port = port,
            State = state,
            Brand = brand,
        };
}
