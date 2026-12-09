using H3CFruGui.Core;

namespace H3CFruGui.Tests;

/// <summary>
/// LocalIpElevation 的可确定断言部分：提权脚本必须以 UTF-8 BOM 写入，
/// 否则 Windows PowerShell 5.1 会按 ANSI 解析导致中文网卡名乱码。
/// </summary>
public class LocalIpElevationTests
{
    [Fact]
    public void WriteScript_EmitsUtf8BomAndRoundTripsChinese()
    {
        var path = Path.Combine(Path.GetTempPath(), "h3c-writescript-" + Guid.NewGuid().ToString("N") + ".ps1");
        try
        {
            LocalIpElevation.WriteScript(path, "# 中文适配器 '以太网 2'");

            var bytes = File.ReadAllBytes(path);
            Assert.True(bytes.Length >= 3);
            Assert.Equal(new byte[] { 0xEF, 0xBB, 0xBF }, bytes[..3]);
            Assert.Contains("以太网 2", File.ReadAllText(path));
        }
        finally
        {
            if (File.Exists(path)) { File.Delete(path); }
        }
    }
}
