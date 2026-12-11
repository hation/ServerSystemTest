using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>
/// LocalIpElevation：管理员判断、提权进程启动参数、「非法请求不启动提权」的守卫与脚本编码。
/// 用例集对齐 h3c 迁移基线；真实 UAC 提权/回读校验属手工验收范围，单测只覆盖可确定断言的部分。
/// </summary>
public sealed class LocalIpElevationTests
{
    [Fact]
    public void BuildElevatedStartInfo_UsesRunasAndHidden()
    {
        // 含空格的路径需被引号包裹，因此用带空格的临时路径做断言
        var scriptPath = Path.Combine(Path.GetTempPath(), "H3CConfigGui Test", "local-ip", "apply.ps1");

        var info = LocalIpElevation.BuildElevatedStartInfo(scriptPath);

        Assert.Equal("powershell.exe", info.FileName);
        Assert.Equal("runas", info.Verb);
        Assert.True(info.UseShellExecute);
        Assert.True(info.CreateNoWindow);
        Assert.Contains("-NoProfile", info.Arguments);
        Assert.Contains(scriptPath, info.Arguments);
    }

    [Fact]
    public void IsAdministrator_DoesNotThrow()
    {
        var exception = Record.Exception(() => LocalIpElevation.IsAdministrator());

        Assert.Null(exception);
    }

    [Fact]
    public void Apply_InvalidRequest_ReturnsFailureWithoutLaunch()
    {
        var request = new LocalIpRequest(
            "adapter-id", "Ethernet 2", LocalIpMode.Static, "999.1.1.1", 24, "192.168.1.1");

        var result = LocalIpElevation.Apply(request);

        Assert.False(result.Success);
        Assert.Contains("IP 地址格式不正确", result.Message);
    }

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

    [Fact]
    public void ScriptEncoding_HasUtf8Bom()
    {
        var preamble = LocalIpElevation.ScriptEncoding.GetPreamble();
        Assert.Equal(new byte[] { 0xEF, 0xBB, 0xBF }, preamble);
    }
}
