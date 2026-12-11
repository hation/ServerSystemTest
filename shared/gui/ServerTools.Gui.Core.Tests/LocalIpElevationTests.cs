using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>LocalIpElevation：执行层守卫与脚本编码（不涉及真实提权/网络）。</summary>
public sealed class LocalIpElevationTests
{
    [Fact]
    public void IsAdministrator_DoesNotThrow()
    {
        var result = LocalIpElevation.IsAdministrator();
        Assert.True(result || !result);
    }

    [Fact]
    public void ScriptEncoding_HasUtf8Bom()
    {
        var preamble = LocalIpElevation.ScriptEncoding.GetPreamble();
        Assert.Equal(new byte[] { 0xEF, 0xBB, 0xBF }, preamble);
    }
}
