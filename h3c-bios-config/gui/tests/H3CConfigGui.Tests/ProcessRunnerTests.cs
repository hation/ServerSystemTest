using System.Text;
using H3CConfigGui.Core;

namespace H3CConfigGui.Tests;

/// <summary>ProcessRunner：子进程双侧 UTF-8 编码 + 重定向约定（经内部 BuildStartInfo 断言，不真启动进程）。</summary>
public class ProcessRunnerTests
{
    [Fact]
    public void BuildStartInfo_SetsUtf8EncodingForBothStreams()
    {
        var psi = ProcessRunner.BuildStartInfo(@"C:\scripts\H3C-Config.ps1", "-Pass 'a b c' -Yes");
        Assert.Equal(Encoding.UTF8, psi.StandardOutputEncoding);
        Assert.Equal(Encoding.UTF8, psi.StandardErrorEncoding);
    }

    [Fact]
    public void BuildStartInfo_RedirectsStreamsWithoutShellWindow()
    {
        var psi = ProcessRunner.BuildStartInfo("demo.ps1", "-Yes");
        Assert.True(psi.RedirectStandardOutput);
        Assert.True(psi.RedirectStandardError);
        Assert.False(psi.UseShellExecute);
        Assert.True(psi.CreateNoWindow);
    }
}
