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
    public void Build_DefaultSelectsH3CAndXorcoreBMC()
    {
        var result = new DiscoverResult
        {
            Candidates = new[]
            {
                Candidate("10.9.9.25", "H3C"),
                Candidate("10.9.9.26", "XorcoreBMC"),
                Candidate("10.9.9.27", "Dell"),
            },
            Scanned = new[]
            {
                Scan("10.9.9.25", 443, "open", "H3C"),
                Scan("10.9.9.26", 443, "open", "XorcoreBMC"),
                Scan("10.9.9.27", 443, "open", "Dell"),
            },
        };

        var rows = DiscoverRowBuilder.Build(result);

        var h3c = Assert.Single(rows, r => r.Ip == "10.9.9.25");
        Assert.True(h3c.IsSelected);

        var xorcore = Assert.Single(rows, r => r.Ip == "10.9.9.26");
        Assert.True(xorcore.IsSelected);

        var dell = Assert.Single(rows, r => r.Ip == "10.9.9.27");
        Assert.False(dell.IsSelected);
    }

    [Fact]
    public void Build_DefaultSelectsXorcoreBMCInLegacyResult()
    {
        var result = new DiscoverResult
        {
            Candidates = new[]
            {
                Candidate("10.9.9.26", "xorcorebmc"),
                Candidate("10.9.9.27", "Dell"),
            },
        };

        var rows = DiscoverRowBuilder.Build(result);

        Assert.True(Assert.Single(rows, r => r.Ip == "10.9.9.26").IsSelected);
        Assert.False(Assert.Single(rows, r => r.Ip == "10.9.9.27").IsSelected);
    }

    [Fact]
    public void Build_NullOrEmptyBrandDoesNotThrowAndNotSelected()
    {
        // 旧 CLI 兼容路径（由候选合成行）。
        var legacy = new DiscoverResult
        {
            Candidates = new[]
            {
                Candidate("10.9.9.28", null!),
                Candidate("10.9.9.29", string.Empty),
            },
        };

        var legacyRows = DiscoverRowBuilder.Build(legacy);
        Assert.Equal(2, legacyRows.Count);
        Assert.All(legacyRows, r =>
        {
            Assert.False(r.IsSelected);
            Assert.True(r.CanSelect);
        });

        // 正常路径（候选与扫描行的品牌均为 null / 空串）。
        var result = new DiscoverResult
        {
            Candidates = new[]
            {
                Candidate("10.9.9.28", null!),
                Candidate("10.9.9.29", string.Empty),
                Candidate("10.9.9.30", "H3C"),
            },
            Scanned = new[]
            {
                Scan("10.9.9.28", 443, "open", null!),
                Scan("10.9.9.29", 443, "open", string.Empty),
                Scan("10.9.9.30", 443, "open", "H3C"),
            },
        };

        var rows = DiscoverRowBuilder.Build(result);

        var nullBrand = Assert.Single(rows, r => r.Ip == "10.9.9.28");
        Assert.False(nullBrand.IsSelected);
        Assert.True(nullBrand.CanSelect);

        var emptyBrand = Assert.Single(rows, r => r.Ip == "10.9.9.29");
        Assert.False(emptyBrand.IsSelected);
        Assert.True(emptyBrand.CanSelect);

        Assert.True(Assert.Single(rows, r => r.Ip == "10.9.9.30").IsSelected);
    }

    [Fact]
    public void Build_HidesRowsThatAreNotCandidates()
    {
        var result = new DiscoverResult
        {
            Scanned = new[]
            {
                Scan("10.9.9.23", 443, "closed", string.Empty),
                Scan("10.9.9.24", 443, "filtered", string.Empty),
                Scan("10.9.9.25", 443, "open", string.Empty),
            },
        };

        var rows = DiscoverRowBuilder.Build(result);

        Assert.Empty(rows);
    }

    [Fact]
    public void Build_ReturnsOnlyCandidateRowsWhenMixedWithNonCandidates()
    {
        var result = new DiscoverResult
        {
            Candidates = new[]
            {
                Candidate("10.9.9.21", "H3C"),
                Candidate("10.9.9.26", "XorcoreBMC"),
                Candidate("10.9.9.27", "Dell"),
            },
            Scanned = new[]
            {
                Scan("10.9.9.23", 443, "closed", string.Empty),
                Scan("10.9.9.21", 443, "open", "H3C"),
                Scan("10.9.9.24", 443, "filtered", string.Empty),
                Scan("10.9.9.26", 443, "open", "XorcoreBMC"),
                Scan("10.9.9.25", 443, "open", string.Empty),
                Scan("10.9.9.27", 443, "open", "Dell"),
            },
        };

        var rows = DiscoverRowBuilder.Build(result);

        Assert.Equal(3, rows.Count);
        Assert.All(rows, r =>
        {
            Assert.True(r.IsCandidate);
            Assert.True(r.CanSelect);
            Assert.Equal("开放", r.StatusText);
        });

        Assert.DoesNotContain(rows, r => r.Ip == "10.9.9.23");
        Assert.DoesNotContain(rows, r => r.Ip == "10.9.9.24");
        Assert.DoesNotContain(rows, r => r.Ip == "10.9.9.25");

        Assert.True(Assert.Single(rows, r => r.Ip == "10.9.9.21").IsSelected);
        Assert.True(Assert.Single(rows, r => r.Ip == "10.9.9.26").IsSelected);
        Assert.False(Assert.Single(rows, r => r.Ip == "10.9.9.27").IsSelected);
    }

    [Fact]
    public void Build_ReturnsEmptyWhenAllScannedRowsAreNotCandidates()
    {
        var result = new DiscoverResult
        {
            Candidates = Array.Empty<DiscoverCandidate>(),
            Scanned = new[]
            {
                Scan("10.9.9.23", 443, "closed", string.Empty),
                Scan("10.9.9.24", 443, "filtered", string.Empty),
                Scan("10.9.9.25", 443, "open", string.Empty),
                Scan("10.9.9.26", 80, "open", string.Empty),
            },
        };

        var rows = DiscoverRowBuilder.Build(result);

        Assert.Empty(rows);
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
