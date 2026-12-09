using System.Diagnostics;
using System.Text;
using AotoDevOpsGui.Core.Runtime;

namespace AotoDevOpsGui.Tests.Runtime;

public sealed class ProcessRunnerTests : IDisposable
{
    private readonly string _tempDir;

    public ProcessRunnerTests()
    {
        _tempDir = Path.Combine(Path.GetTempPath(), "AotoDevOpsGuiTests", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(_tempDir);
    }

    public void Dispose()
    {
        try { Directory.Delete(_tempDir, recursive: true); } catch { /* 测试清理失败不影响断言 */ }
    }

    [Fact]
    public async Task CapturesUtf8OutputAndExitCode()
    {
        var script = WriteScript("""
            [Console]::OutputEncoding = [Text.Encoding]::UTF8
            Write-Output '安装阶段-中文'
            [Console]::Error.WriteLine('错误输出-中文')
            exit 3
            """);

        var stdoutLines = new List<string>();

        var result = await ProcessRunner.RunAsync(
            "powershell.exe",
            new[] { "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", script },
            new ProcessRunnerOptions
            {
                Timeout = TimeSpan.FromSeconds(30),
                OnStdOut = line => stdoutLines.Add(line),
            },
            CancellationToken.None);

        Assert.False(result.Canceled);
        Assert.False(result.TimedOut);
        Assert.Equal(3, result.ExitCode);
        Assert.Contains("中文", result.StdOut);
        Assert.Contains("中文", result.StdErr);
        Assert.Contains(stdoutLines, line => line.Contains("中文"));
    }

    [Fact]
    public async Task CancellationKillsProcessTreeAndReturnsPromptly()
    {
        var script = WriteScript("Start-Sleep -Seconds 30");

        using var cts = new CancellationTokenSource();
        cts.CancelAfter(TimeSpan.FromSeconds(1));

        var sw = Stopwatch.StartNew();
        var result = await ProcessRunner.RunAsync(
            "powershell.exe",
            new[] { "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", script },
            new ProcessRunnerOptions { Timeout = TimeSpan.FromSeconds(30) },
            cts.Token);
        sw.Stop();

        Assert.True(result.Canceled);
        Assert.False(result.TimedOut);
        Assert.True(sw.Elapsed < TimeSpan.FromSeconds(5), $"取消耗时过长: {sw.Elapsed}");
    }

    [Fact]
    public async Task TimeoutKillsProcessTreeAndMarksTimedOut()
    {
        var script = WriteScript("Start-Sleep -Seconds 30");

        var sw = Stopwatch.StartNew();
        var result = await ProcessRunner.RunAsync(
            "powershell.exe",
            new[] { "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", script },
            new ProcessRunnerOptions { Timeout = TimeSpan.FromSeconds(1) },
            CancellationToken.None);
        sw.Stop();

        Assert.True(result.TimedOut);
        Assert.False(result.Canceled);
        Assert.True(sw.Elapsed < TimeSpan.FromSeconds(5), $"超时耗时过长: {sw.Elapsed}");
    }

    /// <summary>写入带 UTF-8 BOM 的临时脚本，避免 PowerShell 5.1 按 ANSI 解析中文。</summary>
    private string WriteScript(string content)
    {
        var path = Path.Combine(_tempDir, $"run-{Guid.NewGuid():N}.ps1");
        File.WriteAllText(path, content, new UTF8Encoding(encoderShouldEmitUTF8Identifier: true));
        return path;
    }
}
