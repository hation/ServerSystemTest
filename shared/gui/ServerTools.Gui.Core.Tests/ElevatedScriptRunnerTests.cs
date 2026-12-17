using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>
/// ElevatedScriptRunner：提权启动参数构造（runas + UseShellExecute、-File 脚本、token 引号规则）。
/// 真实 UAC 提权/等待/超时属手工验收范围，单测只覆盖可确定断言的部分。
/// </summary>
public sealed class ElevatedScriptRunnerTests
{
    [Fact]
    public void BuildStartInfo_UsesRunas()
    {
        var psi = ElevatedScriptRunner.BuildStartInfo(@"C:\x\s.ps1", new[] { "-Json" });

        Assert.Equal("powershell.exe", psi.FileName);
        Assert.Equal("runas", psi.Verb);
        Assert.True(psi.UseShellExecute);
        Assert.True(psi.CreateNoWindow);
        Assert.Contains("-File", psi.Arguments);
        Assert.Contains(@"C:\x\s.ps1", psi.Arguments);
    }

    [Fact]
    public void BuildStartInfo_KeepsMultiValueCommaToken()
    {
        // 多值 token 为「单 token 逗号分隔」，不得被拆解
        var psi = ElevatedScriptRunner.BuildStartInfo(@"C:\x\s.ps1", new[] { "-ClientKeywords", "H3C,HPE" });

        Assert.Contains("H3C,HPE", psi.Arguments);
        Assert.DoesNotContain("H3C HPE", psi.Arguments);
    }

    [Fact]
    public void BuildStartInfo_QuotesTokensContainingWhitespace()
    {
        // OutDir 等路径可能含空格，需以双引号包裹为单个 token
        var psi = ElevatedScriptRunner.BuildStartInfo(@"C:\x\s.ps1", new[] { "-OutDir", @"C:\a b\out" });

        Assert.Contains("\"C:\\a b\\out\"", psi.Arguments);
    }
}
