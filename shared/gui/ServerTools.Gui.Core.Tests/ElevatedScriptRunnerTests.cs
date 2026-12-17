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

    [Fact]
    public void Run_WithPreCancelledToken_ReturnsCancelledWithoutThrowing()
    {
        // 已取消的 token：不启动任何进程（不走 runas 弹窗），直接返回取消结果，且绝不抛出。
        using var cts = new CancellationTokenSource();
        cts.Cancel();

        var result = ElevatedScriptRunner.Run(
            @"C:\x\s.ps1", Array.Empty<string>(), @"C:\x\result.json",
            TimeSpan.FromSeconds(1), @"C:\x\stop.flag", cts.Token);

        Assert.True(result.Cancelled);
        Assert.False(result.Started);
        Assert.False(result.TimedOut);
    }
}
