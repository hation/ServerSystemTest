using System.Text.Json;
using H3CFruGui.Core;

namespace H3CFruGui.Tests;

/// <summary>DiscoverParser：解析 H3C-Discover.ps1 result.json（success/count/candidates/selected/error），缺字段容错、非法输入不抛。</summary>
public class DiscoverParserTests
{
    private static string TempJson(string json)
    {
        var path = Path.Combine(Path.GetTempPath(), $"discover-result-{Guid.NewGuid():N}.json");
        File.WriteAllText(path, json);
        return path;
    }

    private const string SingleCandidateJson = """
        {
          "success": true,
          "action": "Discover",
          "count": 1,
          "candidates": [
            {
              "base": "https://10.0.0.10",
              "ip": "10.0.0.10",
              "port": 443,
              "scheme": "https",
              "user": "admin",
              "vendor": "H3C",
              "product": "HDM",
              "serial": "SN12345",
              "authRequired": true,
              "source": "history"
            }
          ],
          "selected": {
              "base": "https://10.0.0.10",
              "ip": "10.0.0.10",
              "port": 443,
              "scheme": "https",
              "user": "admin",
              "vendor": "H3C",
              "product": "HDM",
              "serial": "SN12345",
              "authRequired": true,
              "source": "history"
          },
          "error": null
        }
        """;

    [Fact]
    public void Parse_ValidSingleCandidate_PopulatesAllFieldsAndSelected()
    {
        var r = DiscoverParser.Parse(TempJson(SingleCandidateJson));

        Assert.True(r.Success);
        Assert.Equal(1, r.Count);
        Assert.Single(r.Candidates);
        Assert.Null(r.Error);

        var c = r.Candidates[0];
        Assert.Equal("https://10.0.0.10", c.Base);
        Assert.Equal("10.0.0.10", c.Ip);
        Assert.Equal(443, c.Port);
        Assert.Equal("https", c.Scheme);
        Assert.Equal("admin", c.User);
        Assert.Equal("H3C", c.Vendor);
        Assert.Equal("HDM", c.Product);
        Assert.Equal("SN12345", c.Serial);
        Assert.True(c.AuthRequired);
        Assert.Equal("history", c.Source);

        Assert.NotNull(r.Selected);
        Assert.Equal("https://10.0.0.10", r.Selected.Base);
        Assert.Equal("admin", r.Selected.User);
    }

    [Fact]
    public void Parse_MultipleCandidates_SelectedIsNull()
    {
        var json = """
            {
              "success": true,
              "count": 2,
              "candidates": [
                { "base": "https://10.0.0.10", "ip": "10.0.0.10", "port": 443, "scheme": "https", "user": "admin", "vendor": "H3C", "product": "HDM", "serial": "SN1", "authRequired": true, "source": "history" },
                { "base": "https://10.0.0.11", "ip": "10.0.0.11", "port": 443, "scheme": "https", "user": "admin", "vendor": "H3C", "product": "HDM", "serial": "SN2", "authRequired": false, "source": "neighbor" }
              ],
              "selected": null,
              "error": null
            }
            """;
        var r = DiscoverParser.Parse(TempJson(json));

        Assert.True(r.Success);
        Assert.Equal(2, r.Count);
        Assert.Equal(2, r.Candidates.Count);
        Assert.Null(r.Selected);
    }

    [Fact]
    public void Parse_ZeroCandidates_SuccessFalseWithError()
    {
        var json = """
            {
              "success": false,
              "count": 0,
              "candidates": [],
              "selected": null,
              "error": "未发现 BMC：请确认已直连管理口/同网段"
            }
            """;
        var r = DiscoverParser.Parse(TempJson(json));

        Assert.False(r.Success);
        Assert.Equal(0, r.Count);
        Assert.Empty(r.Candidates);
        Assert.Null(r.Selected);
        Assert.Contains("未发现 BMC", r.Error ?? "");
    }

    [Fact]
    public void Parse_MissingCandidateFields_DefaultsApplied()
    {
        var json = """
            {
              "success": true,
              "count": 1,
              "candidates": [
                { "base": "https://10.0.0.10", "ip": "10.0.0.10" }
              ],
              "error": null
            }
            """;
        var r = DiscoverParser.Parse(TempJson(json));

        var c = r.Candidates[0];
        Assert.Equal("https://10.0.0.10", c.Base);
        Assert.Equal("10.0.0.10", c.Ip);
        Assert.Equal(0, c.Port);          // 缺 → 默认 0
        Assert.Equal("", c.Scheme);       // 缺 → 默认 ""
        Assert.Equal("", c.User);
        Assert.Equal("", c.Vendor);
        Assert.Equal("", c.Product);
        Assert.Equal("", c.Serial);
        Assert.False(c.AuthRequired);     // 缺 → 默认 false
        Assert.Equal("", c.Source);
        Assert.NotNull(r.Selected);
    }

    [Fact]
    public void Parse_MissingCount_UsesCandidateCount()
    {
        var json = """
            {
              "success": true,
              "candidates": [
                { "base": "https://10.0.0.10", "ip": "10.0.0.10", "port": 443, "scheme": "https", "user": "admin", "vendor": "H3C", "product": "HDM", "serial": "SN1", "authRequired": true, "source": "history" }
              ]
            }
            """;
        var r = DiscoverParser.Parse(TempJson(json));

        Assert.Equal(1, r.Count);
        Assert.NotNull(r.Selected); // count 容错为 1 → selected 非空
    }

    [Fact]
    public void Parse_InvalidJson_NoThrow_SuccessFalse()
    {
        var r = DiscoverParser.Parse(TempJson("not-json {{{"));

        Assert.False(r.Success);
        Assert.Equal(0, r.Count);
        Assert.Empty(r.Candidates);
        Assert.Null(r.Selected);
    }

    [Fact]
    public void Parse_MissingFile_NoThrow_SuccessFalse()
    {
        var r = DiscoverParser.Parse(Path.Combine(Path.GetTempPath(), "no-such-result.json"));

        Assert.False(r.Success);
        Assert.Equal(0, r.Count);
        Assert.Empty(r.Candidates);
        Assert.Null(r.Selected);
    }

    [Fact]
    public void Parse_CandidateWithPasswordKeys_CandidateHasNoPasswordField()
    {
        // 契约铁律：候选绝不含密码键——即使输入混入 password/ipmiPass，解析出的候选也不含这些字段
        var json = """
            {
              "success": true,
              "count": 1,
              "candidates": [
                { "base": "https://10.0.0.10", "ip": "10.0.0.10", "port": 443, "scheme": "https", "user": "admin", "vendor": "H3C", "product": "HDM", "serial": "SN1", "authRequired": true, "source": "history", "password": "secret", "ipmiPass": "ipmi-secret" }
              ]
            }
            """;
        var r = DiscoverParser.Parse(TempJson(json));

        var serialized = JsonSerializer.Serialize(r.Candidates);
        Assert.DoesNotContain("password", serialized, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("ipmiPass", serialized, StringComparison.OrdinalIgnoreCase);
        Assert.Single(r.Candidates); // 候选本身仍正常解析
    }

    [Fact]
    public void Parse_ScannedItems_PopulatesRowsAndLoginBase()
    {
        const string json = """
        {"success":true,"count":1,"candidates":[],"scanned":[
          {"ip":"10.0.0.10","port":443,"status":"ok","found":true,"authRequired":false,
           "vendor":"H3C","product":"HDM","serial":"SN1","source":"subnet"},
          {"ip":"10.0.0.11","port":80,"status":"timeout","found":false,"authRequired":false,
           "vendor":"","product":"","serial":"","source":"subnet"}]}
        """;
        var r = DiscoverParser.Parse(TempJson(json));

        Assert.Equal(2, r.Scanned.Count);
        Assert.Equal("https://10.0.0.10", r.Scanned[0].LoginBase);
        Assert.Equal("http://10.0.0.11:80", r.Scanned[1].LoginBase);
        Assert.Equal("网段", r.Scanned[0].SourceText);
        Assert.False(r.Scanned[1].Found);
    }

    [Fact]
    public void Parse_WithoutScanned_ReturnsEmptyList()
        => Assert.Empty(DiscoverParser.Parse(TempJson("""{"success":true,"count":0,"candidates":[]}""")).Scanned);
}
