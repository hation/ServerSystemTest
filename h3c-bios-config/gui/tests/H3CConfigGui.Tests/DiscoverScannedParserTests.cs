using H3CConfigGui.Core;

namespace H3CConfigGui.Tests;

/// <summary>DiscoverParser 的 <c>scanned[]</c> 明细解析：全部扫描 IP（成功/失败）与登录地址。</summary>
public class DiscoverScannedParserTests
{
    private static string TempJson(string json)
    {
        var path = Path.Combine(Path.GetTempPath(), $"discover-scanned-{Guid.NewGuid():N}.json");
        File.WriteAllText(path, json);
        return path;
    }

    [Fact]
    public void Parse_ScannedArray_MapsStatusAndLoginBase()
    {
        var path = TempJson("""
        {
          "success": true,
          "count": 1,
          "scanned": [
            { "ip": "192.168.1.2", "port": 443, "status": "已发现", "found": true, "authRequired": false,
              "vendor": "H3C", "product": "R4930", "serial": "SN1", "source": "subnet" },
            { "ip": "192.168.1.3", "port": 80, "status": "未响应", "found": false, "authRequired": false,
              "vendor": "", "product": "", "serial": "", "source": "subnet" }
          ]
        }
        """);
        try
        {
            var result = DiscoverParser.Parse(path);
            Assert.Equal(2, result.Scanned.Count);
            Assert.True(result.Scanned[0].Found);
            Assert.Equal("https://192.168.1.2", result.Scanned[0].LoginBase);
            Assert.Equal("网段", result.Scanned[0].SourceText);
            Assert.False(result.Scanned[1].Found);
            Assert.Equal("http://192.168.1.3:80", result.Scanned[1].LoginBase);
        }
        finally
        {
            File.Delete(path);
        }
    }
}
