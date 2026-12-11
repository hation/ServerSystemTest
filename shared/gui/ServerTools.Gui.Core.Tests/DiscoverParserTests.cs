using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>
/// DiscoverParser：解析统一发现契约（command/ranges/candidates[]/scanned[]/summary）。
/// 候选为超集字段（h3c+aoto），scanned[].state 四枚举，容忍横幅/缺字段/非法输入（返回 null，不抛）。
/// </summary>
public sealed class DiscoverParserTests
{
    private const string ContractJson = """
        {
          "command": "discover",
          "ranges": ["10.20.30.0/24", "192.168.1.2/32"],
          "candidates": [
            {
              "ip": "10.20.30.21", "port": 443, "brand": "H3C",
              "base": "https://10.20.30.21", "source": "subnet", "authRequired": false,
              "scheme": "https", "user": "admin", "product": "H3C UniServer", "serial": "CN123456", "vendor": "H3C"
            }
          ],
          "scanned": [
            { "target": "10.20.30.21:443", "ip": "10.20.30.21", "port": 443, "state": "open", "brand": "H3C", "reason": "" },
            { "target": "10.20.30.22:443", "ip": "10.20.30.22", "port": 443, "state": "closed", "brand": "", "reason": "未响应" },
            { "target": "10.20.30.23:443", "ip": "10.20.30.23", "port": 443, "state": "filtered", "brand": "H3C", "reason": "品牌不匹配" },
            { "target": "10.20.30.24:443", "ip": "10.20.30.24", "port": 443, "state": "error", "brand": "", "reason": "未扫描（超时）" }
          ],
          "summary": { "hosts": 254, "targets": 508, "open": 1, "candidates": 1, "elapsedSec": 41.3 }
        }
        """;

    private static string TempJson(string json)
    {
        var path = Path.Combine(Path.GetTempPath(), $"discover-shared-{Guid.NewGuid():N}.json");
        File.WriteAllText(path, json);
        return path;
    }

    // 统一契约超集：全部字段（含 scheme/user/product/serial/vendor）解析到位。
    [Fact]
    public void Parse_Contract_PopulatesAllSupersetFields()
    {
        var r = DiscoverParser.Parse(ContractJson);

        Assert.NotNull(r);
        Assert.Equal("discover", r!.Command);
        Assert.Equal(new[] { "10.20.30.0/24", "192.168.1.2/32" }, r.Ranges);

        var c = Assert.Single(r.Candidates);
        Assert.Equal("10.20.30.21", c.Ip);
        Assert.Equal(443, c.Port);
        Assert.Equal("H3C", c.Brand);
        Assert.Equal("https://10.20.30.21", c.Base);
        Assert.Equal("subnet", c.Source);
        Assert.False(c.AuthRequired);
        Assert.Equal("https", c.Scheme);
        Assert.Equal("admin", c.User);
        Assert.Equal("H3C UniServer", c.Product);
        Assert.Equal("CN123456", c.Serial);
        Assert.Equal("H3C", c.Vendor);
    }

    [Fact]
    public void Parse_Contract_PopulatesSummary()
    {
        var r = DiscoverParser.Parse(ContractJson);

        Assert.NotNull(r!.Summary);
        Assert.Equal(254, r.Summary!.Hosts);
        Assert.Equal(508, r.Summary.Targets);
        Assert.Equal(1, r.Summary.Open);
        Assert.Equal(1, r.Summary.Candidates);
        Assert.Equal(41.3, r.Summary.ElapsedSec);
    }

    // scanned[].state 四枚举（open/closed/filtered/error）。
    [Fact]
    public void Parse_Scanned_AllFourStates()
    {
        var r = DiscoverParser.Parse(ContractJson)!;

        Assert.Equal(4, r.Scanned.Count);
        Assert.Equal(new[] { "open", "closed", "filtered", "error" }, r.Scanned.Select(s => s.State));

        var open = r.Scanned[0];
        Assert.Equal("10.20.30.21:443", open.Target);
        Assert.Equal("10.20.30.21", open.Ip);
        Assert.Equal(443, open.Port);
        Assert.Equal("H3C", open.Brand);
        Assert.Equal("", open.Reason);

        Assert.Equal("未响应", r.Scanned[1].Reason);
        Assert.Equal("品牌不匹配", r.Scanned[2].Reason);
        Assert.Equal("未扫描（超时）", r.Scanned[3].Reason);
    }

    // 缺 scheme/user/product/serial/vendor 时应为空串（不得为 null）。
    [Fact]
    public void Parse_MissingOptionalCandidateFields_EmptyStrings()
    {
        var json = """
            {
              "command": "discover",
              "candidates": [
                { "ip": "10.0.0.10", "port": 443, "brand": "H3C", "base": "https://10.0.0.10", "source": "cache", "authRequired": true }
              ]
            }
            """;

        var c = Assert.Single(DiscoverParser.Parse(json)!.Candidates);

        Assert.Equal("", c.Scheme);
        Assert.Equal("", c.User);
        Assert.Equal("", c.Product);
        Assert.Equal("", c.Serial);
        Assert.Equal("", c.Vendor);
        Assert.Equal("H3C", c.Brand);
        Assert.True(c.AuthRequired);
    }

    [Fact]
    public void Parse_Contract_NoRangesScannedSummary_AreEmptyOrNull()
    {
        var r = DiscoverParser.Parse("""{ "command": "discover", "candidates": [] }""")!;

        Assert.Empty(r.Ranges);
        Assert.Empty(r.Candidates);
        Assert.Empty(r.Scanned);
        Assert.Null(r.Summary);
    }

    // fromFile=true：读取文件路径。
    [Fact]
    public void Parse_FromFile_ReadsFile()
    {
        var path = TempJson(ContractJson);
        try
        {
            var r = DiscoverParser.Parse(path, fromFile: true);

            Assert.NotNull(r);
            Assert.Equal("discover", r!.Command);
            Assert.Single(r.Candidates);
        }
        finally
        {
            File.Delete(path);
        }
    }

    [Fact]
    public void Parse_FromFile_MissingFile_ReturnsNull()
        => Assert.Null(DiscoverParser.Parse(
            Path.Combine(Path.GetTempPath(), $"no-such-shared-{Guid.NewGuid():N}.json"), fromFile: true));

    // 兼容旧 h3c result.json（仅有 vendor、无 brand）。
    [Fact]
    public void Parse_LegacyH3cJson_VendorOnlyField()
    {
        var json = """
            {
              "success": true, "count": 1,
              "candidates": [
                { "base": "https://10.0.0.10", "ip": "10.0.0.10", "port": 443, "scheme": "https", "user": "admin", "vendor": "H3C", "product": "HDM", "serial": "SN12345", "authRequired": true, "source": "history" }
              ]
            }
            """;

        var c = Assert.Single(DiscoverParser.Parse(json)!.Candidates);

        Assert.Equal("H3C", c.Vendor);
        Assert.Equal("HDM", c.Product);
        Assert.Equal("SN12345", c.Serial);
        Assert.True(c.AuthRequired);
    }

    // 前置 PowerShell 横幅/日志行：应提取末尾 JSON 对象。
    [Fact]
    public void Parse_JsonWithBanner_PicksLastObject()
    {
        var text = "PS> Invoke-HdmDiscovery.ps1 -Json\n某日志行\n" + ContractJson;

        var r = DiscoverParser.Parse(text);

        Assert.NotNull(r);
        Assert.Equal("discover", r!.Command);
        Assert.Single(r.Candidates);
    }

    // 非法/空 JSON → null（不抛）。
    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    [InlineData("not-json {{{")]
    [InlineData("{ \"unterminated\": ")]
    [InlineData("[1,2,3]")]
    public void Parse_InvalidOrEmpty_ReturnsNull(string input)
        => Assert.Null(DiscoverParser.Parse(input));
}
