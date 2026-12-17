using System.Text;
using AotoDevOpsGui.Core.Cli;
using ServerTools.Gui.Core;

namespace AotoDevOpsGui.Tests.Cli;

public sealed class PowerShellInvokerTests : IDisposable
{
    private const string SentinelSecret = "SENTINEL-SECRET-8f3a";
    private const string SentinelNewSecret = "SENTINEL-NEW-SECRET-1c7d";

    private const string FakeCliScript = """
        param([Parameter(ValueFromRemainingArguments = $true)]$Rest)
        [Console]::OutputEncoding = [Text.Encoding]::UTF8
        $target = $env:AOTO_INVOKER_TEST_OUT
        if (-not [string]::IsNullOrEmpty($target)) {
            $text = 'SECRET=' + $env:AOTO_GUI_SECRET + [Environment]::NewLine + 'NEW=' + $env:AOTO_GUI_NEW_SECRET
            [IO.File]::WriteAllText($target, $text, (New-Object System.Text.UTF8Encoding($false)))
        }
        if (-not [string]::IsNullOrEmpty($env:AOTO_INVOKER_TEST_STDERR)) {
            [Console]::Error.WriteLine($env:AOTO_INVOKER_TEST_STDERR)
        }
        $lines = 1
        if (-not [string]::IsNullOrEmpty($env:AOTO_INVOKER_TEST_LINES)) { $lines = [int]$env:AOTO_INVOKER_TEST_LINES }
        for ($i = 1; $i -le $lines; $i++) { Write-Output ('line-' + $i) }
        Write-Output '{"ok":true}'
        $code = 0
        if (-not [string]::IsNullOrEmpty($env:AOTO_INVOKER_TEST_EXIT)) { $code = [int]$env:AOTO_INVOKER_TEST_EXIT }
        exit $code
        """;

    private readonly string _tempDir;
    private readonly string _runnerRoot;
    private readonly string _cmdLogPath;
    private readonly string _envOutputPath;
    private readonly string _fakeCliPath;

    public PowerShellInvokerTests()
    {
        _tempDir = Path.Combine(Path.GetTempPath(), "AotoDevOpsGuiInvokerTests", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(_tempDir);
        _runnerRoot = Path.Combine(_tempDir, "runner-temp");
        Directory.CreateDirectory(_runnerRoot);
        _cmdLogPath = Path.Combine(_tempDir, "cmdlog.txt");
        _envOutputPath = Path.Combine(_tempDir, "env-output.txt");
        _fakeCliPath = Path.Combine(_tempDir, "fake-cli.ps1");
        File.WriteAllText(_fakeCliPath, FakeCliScript, new UTF8Encoding(true));
    }

    [Fact]
    public async Task InjectsSecretsThroughEnvironmentAndReturnsOutput()
    {
        var invoker = CreateInvoker();
        var stdoutLines = new List<string>();
        var options = CreateOptions(("AOTO_INVOKER_TEST_OUT", _envOutputPath));
        options.OnStdOut = stdoutLines.Add;

        var result = await invoker.InvokeAsync(
            _fakeCliPath,
            "discover",
            new[] { "-User", "admin", "-Json" },
            SentinelSecret,
            SentinelNewSecret,
            options,
            CancellationToken.None);

        Assert.Equal(0, result.ExitCode);
        Assert.Contains("\"ok\":true", result.StdOut);
        Assert.Contains(stdoutLines, line => line.Contains("\"ok\":true"));

        var written = File.ReadAllText(_envOutputPath);
        Assert.Contains($"SECRET={SentinelSecret}", written);
        Assert.Contains($"NEW={SentinelNewSecret}", written);

        Assert.Empty(Directory.GetDirectories(_runnerRoot));
    }

    [Fact]
    public async Task CmdLogIsRedactedAndContainsNoSecret()
    {
        var invoker = CreateInvoker();

        var result = await invoker.InvokeAsync(
            _fakeCliPath,
            "install",
            new[] { "-Plan", Path.Combine(_tempDir, "plan.json"), "-Json" },
            SentinelSecret,
            SentinelNewSecret,
            CreateOptions(),
            CancellationToken.None);

        Assert.Equal(0, result.ExitCode);

        var log = File.ReadAllText(_cmdLogPath);
        Assert.Contains("***", log);
        Assert.Contains("install", log);
        Assert.Contains("$env:AOTO_GUI_SECRET", log);
        Assert.Contains("$env:AOTO_GUI_NEW_SECRET", log);
        Assert.DoesNotContain(SentinelSecret, log);
        Assert.DoesNotContain(SentinelNewSecret, log);
    }

    [Fact]
    public async Task CmdLogContainsDurationLine()
    {
        var invoker = CreateInvoker();

        var result = await invoker.InvokeAsync(
            _fakeCliPath,
            "status",
            new[] { "-Json" },
            null,
            null,
            CreateOptions(),
            CancellationToken.None);

        Assert.Equal(0, result.ExitCode);

        var lines = File.ReadAllLines(_cmdLogPath);
        Assert.Contains(lines, line => line.StartsWith("耗时 ") && line.Contains("ms（exit=0）"));
    }

    [Fact]
    public void RunnerScriptReferencesEnvironmentVariablesInsteadOfSecrets()
    {
        var script = PowerShellInvoker.BuildRunnerScript(
            @"C:\cli\Batch-OSDeploy.ps1",
            "bmc-account",
            new[] { "-Plan", @"C:\p\plan.json", "-Json" },
            SentinelSecret,
            SentinelNewSecret);

        Assert.Contains("$env:AOTO_GUI_SECRET", script);
        Assert.Contains("$env:AOTO_GUI_NEW_SECRET", script);
        Assert.Contains("-Pass", script);
        Assert.Contains("-NewPass", script);
        Assert.DoesNotContain(SentinelSecret, script);
        Assert.DoesNotContain(SentinelNewSecret, script);
    }

    [Fact]
    public void RunnerScriptOmitsPassWhenSecretsAreEmpty()
    {
        var script = PowerShellInvoker.BuildRunnerScript(
            @"C:\cli\Batch-OSDeploy.ps1",
            "status",
            new[] { "-Plan", @"C:\p\plan.json", "-Json" },
            null,
            string.Empty);

        Assert.DoesNotContain("-Pass", script);
        Assert.DoesNotContain("-NewPass", script);
    }

    [Fact]
    public async Task ExitCodeTwoThrowsCliCommandException()
    {
        var client = new BatchCliClient(_fakeCliPath, CreateInvoker());
        var options = CreateOptions(
            ("AOTO_INVOKER_TEST_EXIT", "2"),
            ("AOTO_INVOKER_TEST_STDERR", "bad arguments"));

        var exception = await Assert.ThrowsAsync<CliCommandException>(
            () => client.DiscoverAsync("admin", Array.Empty<string>(), SentinelSecret, options, CancellationToken.None));

        Assert.Equal("discover", exception.Command);
        Assert.Equal(2, exception.ExitCode);
        Assert.Contains("bad arguments", exception.StdErr);
        Assert.Empty(Directory.GetDirectories(_runnerRoot));
    }

    [Fact]
    public async Task ExitCodeTwoExceptionMessageIsRedacted()
    {
        var client = new BatchCliClient(_fakeCliPath, CreateInvoker());
        var options = CreateOptions(
            ("AOTO_INVOKER_TEST_EXIT", "2"),
            ("AOTO_INVOKER_TEST_STDERR", $"bad arguments pass={SentinelSecret}"));

        var exception = await Assert.ThrowsAsync<CliCommandException>(
            () => client.DiscoverAsync("admin", Array.Empty<string>(), SentinelSecret, options, CancellationToken.None));

        Assert.Contains("bad arguments", exception.Message);
        Assert.Contains("***", exception.Message);
        Assert.DoesNotContain(SentinelSecret, exception.Message);
        Assert.DoesNotContain(SentinelSecret, exception.StdErr);
        Assert.DoesNotContain(SentinelSecret, exception.ToString());
    }

    [Fact]
    public async Task OutputCallbackExceptionsDoNotKillProcessOrLoseOutput()
    {
        var options = CreateOptions(
            ("AOTO_INVOKER_TEST_LINES", "5"),
            ("AOTO_INVOKER_TEST_STDERR", "warn line"));
        var stdoutCallbacks = 0;
        options.OnStdOut = _ =>
        {
            stdoutCallbacks++;
            throw new InvalidOperationException("stdout 回调故障");
        };
        options.OnStdErr = _ => throw new InvalidOperationException("stderr 回调故障");

        var result = await CreateInvoker().InvokeAsync(
            _fakeCliPath,
            "discover",
            new[] { "-Json" },
            null,
            null,
            options,
            CancellationToken.None);

        Assert.Equal(0, result.ExitCode);
        Assert.True(stdoutCallbacks >= 5, $"stdout 回调应被调用至少 5 次，实际 {stdoutCallbacks} 次。");
        for (var i = 1; i <= 5; i++)
        {
            Assert.Contains($"line-{i}", result.StdOut);
        }

        Assert.Contains("\"ok\":true", result.StdOut);
        Assert.Contains("warn line", result.StdErr);
    }

    [Fact]
    public async Task NonTwoExitCodesAreReturnedToCaller()
    {
        var client = new BatchCliClient(_fakeCliPath, CreateInvoker());
        var options = CreateOptions(
            ("AOTO_INVOKER_TEST_EXIT", "1"),
            ("AOTO_INVOKER_TEST_STDERR", "host failed"));

        var result = await client.StatusAsync("plan.json", options, CancellationToken.None);

        Assert.Equal(1, result.ExitCode);
        Assert.Contains("host failed", result.StdErr);
    }

    private PowerShellInvoker CreateInvoker()
        => new(cmdLogPath: _cmdLogPath, tempRoot: _runnerRoot);

    private static ProcessRunnerOptions CreateOptions(params (string Key, string Value)[] variables)
    {
        var options = new ProcessRunnerOptions
        {
            Timeout = TimeSpan.FromSeconds(60),
            Environment = new Dictionary<string, string?>(),
        };

        foreach (var (key, value) in variables)
        {
            options.Environment[key] = value;
        }

        return options;
    }

    public void Dispose()
    {
        try
        {
            if (Directory.Exists(_tempDir))
            {
                Directory.Delete(_tempDir, recursive: true);
            }
        }
        catch
        {
            // 测试清理失败不掩盖断言结果。
        }
    }
}
