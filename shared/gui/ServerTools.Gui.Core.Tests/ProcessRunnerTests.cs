using System.Diagnostics;
using System.Text;
using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>
/// ProcessRunner：耗时行展示（仅日志，不改变 StdOut / 退出码 / 超时语义）。
/// 正常结束 → <c>耗时 1234ms（exit=0）</c>；超时 → <c>耗时 …ms（已超时终止）</c>；取消 → <c>耗时 …ms（已取消）</c>。
/// <para>启动方式：<see cref="ProcessRunner.StartPs1"/> 默认写临时 run.ps1 后以 <c>-File</c> 启动，参数串经子进程
/// 环境变量 <c>H3C_PS_ARGS</c> 传入（临时脚本正文不含 <c>-Pass</c>）；进程退出时临时目录被删除，故用例会断言
/// <b>本次调用</b>建的那个临时目录已不存在。设 <c>H3C_PS_START=command</c> 可回退内联 <c>-Command</c>，
/// 构造函数统一清空该变量、<see cref="Dispose"/> 复原，避免环境残留把默认路径的用例带到回退分支。</para>
/// </summary>
public sealed class ProcessRunnerTests : IDisposable
{
    private readonly string _tempDir;
    private readonly string? _originalStartMode;

    public ProcessRunnerTests()
    {
        _tempDir = Path.Combine(Path.GetTempPath(), "ServerToolsGuiCoreProcessRunnerTests", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(_tempDir);

        // 环境里若残留 H3C_PS_START=command，默认路径的断言会全部走回退分支：进用例前清空，Dispose 时恢复。
        _originalStartMode = Environment.GetEnvironmentVariable(ProcessRunner.StartModeVariable);
        Environment.SetEnvironmentVariable(ProcessRunner.StartModeVariable, null);
    }

    public void Dispose()
    {
        Environment.SetEnvironmentVariable(ProcessRunner.StartModeVariable, _originalStartMode);
        try { Directory.Delete(_tempDir, recursive: true); } catch (IOException) { } catch (UnauthorizedAccessException) { }
    }

    // ---- 纯格式化 ----
    [Fact]
    public void FormatDurationLine_NormalExit_ShowsExitCode()
    {
        var line = ProcessRunner.FormatDurationLine(TimeSpan.FromMilliseconds(1234), 0, timedOut: false, canceled: false);

        Assert.Equal("耗时 1234ms（exit=0）", line);
    }

    [Fact]
    public void FormatDurationLine_TimedOut_IsMarked()
    {
        var line = ProcessRunner.FormatDurationLine(TimeSpan.FromMilliseconds(30500), -1, timedOut: true, canceled: false);

        Assert.Contains("已超时终止", line);
        Assert.Contains("30500ms", line);
    }

    [Fact]
    public void FormatDurationLine_Canceled_IsMarked()
    {
        var line = ProcessRunner.FormatDurationLine(TimeSpan.FromMilliseconds(800), -1, timedOut: false, canceled: true);

        Assert.Contains("已取消", line);
    }

    // ---- RunAsync：三种结束路径都补耗时行，且不污染 StdOut ----
    [Fact]
    public async Task RunAsync_NormalExit_EmitsDurationLine()
    {
        var stdoutLines = new List<string>();

        var result = await ProcessRunner.RunAsync(
            "cmd.exe",
            new[] { "/c", "exit", "3" },
            new ProcessRunnerOptions
            {
                Timeout = TimeSpan.FromSeconds(30),
                OnStdOut = stdoutLines.Add,
            },
            CancellationToken.None);

        Assert.Equal(3, result.ExitCode);
        Assert.Contains(stdoutLines, line => line.Contains("耗时") && line.Contains("exit=3"));
        // 耗时行只是日志：不进 StdOut，也不影响退出码
        Assert.DoesNotContain("耗时", result.StdOut);
    }

    [Fact]
    public async Task RunAsync_Timeout_EmitsDurationLineMarkedTimedOut()
    {
        var stdoutLines = new List<string>();

        var result = await ProcessRunner.RunAsync(
            "powershell.exe",
            new[] { "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", "Start-Sleep -Seconds 30" },
            new ProcessRunnerOptions
            {
                Timeout = TimeSpan.FromSeconds(1),
                OnStdOut = stdoutLines.Add,
            },
            CancellationToken.None);

        Assert.True(result.TimedOut);
        Assert.Contains(stdoutLines, line => line.Contains("耗时") && line.Contains("已超时终止"));
    }

    [Fact]
    public async Task RunAsync_Canceled_EmitsDurationLineMarkedCanceled()
    {
        var stdoutLines = new List<string>();

        using var cts = new CancellationTokenSource(TimeSpan.FromMilliseconds(500));

        var result = await ProcessRunner.RunAsync(
            "powershell.exe",
            new[] { "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", "Start-Sleep -Seconds 30" },
            new ProcessRunnerOptions
            {
                Timeout = TimeSpan.FromSeconds(30),
                OnStdOut = stdoutLines.Add,
            },
            cts.Token);

        Assert.True(result.Canceled);
        Assert.Contains(stdoutLines, line => line.Contains("耗时") && line.Contains("已取消"));
    }

    // ---- 回调异常不得影响结果返回 ----
    [Fact]
    public async Task RunAsync_ThrowingOutputCallback_StillReturnsResult()
    {
        var result = await ProcessRunner.RunAsync(
            "cmd.exe",
            new[] { "/c", "exit", "0" },
            new ProcessRunnerOptions
            {
                Timeout = TimeSpan.FromSeconds(30),
                OnStdOut = _ => throw new InvalidOperationException("回调故障"),
            },
            CancellationToken.None);

        Assert.Equal(0, result.ExitCode);
        Assert.False(result.TimedOut);
    }

    // ---- StartPs1：退出即经 onOutput 补耗时行（在 onExit 之前）----
    [Fact]
    public async Task StartPs1_OnExit_EmitsDurationLineBeforeExitCallback()
    {
        var script = WriteScript("exit 0");
        var lines = new List<string>();
        var order = new List<string>();
        var exited = new TaskCompletionSource<int>(TaskCreationOptions.RunContinuationsAsynchronously);

        using var proc = ProcessRunner.StartPs1(
            script,
            "",
            onOutput: line =>
            {
                lock (lines) { lines.Add(line); }
                lock (order) { order.Add("output"); }
            },
            onExit: code =>
            {
                lock (order) { order.Add("exit"); }
                exited.TrySetResult(code);
            });

        var exitCode = await exited.Task.WaitAsync(TimeSpan.FromSeconds(60));

        Assert.Equal(0, exitCode);
        Assert.Contains(lines, line => line.Contains("耗时") && line.Contains("exit=0"));
        Assert.Equal("output", order[^2]);
        Assert.Equal("exit", order[^1]);
    }

    /// <summary>写入带 UTF-8 BOM 的临时脚本，避免 PowerShell 5.1 按 ANSI 解析中文。</summary>
    private string WriteScript(string content)
    {
        var path = Path.Combine(_tempDir, $"run-{Guid.NewGuid():N}.ps1");
        File.WriteAllText(path, content, new UTF8Encoding(encoderShouldEmitUTF8Identifier: true));
        return path;
    }

    // ---- 启动开关：默认走 -File（临时 run.ps1），参数只经环境变量传递 ----
    [Fact]
    public void BuildStartInfo_DefaultPath_UsesFileModeAndPassesArgsByEnvironment()
    {
        const string arguments = "-Action Show -Json -Yes";

        var psi = ProcessRunner.BuildStartInfo(@"C:\tools\scripts\H3C-FRU.ps1", arguments, out var tempDir);

        try
        {
            // 默认路径是 -File：runner 路径双引号包裹，命令行里不再有 -Command 与内联命令
            Assert.StartsWith(ProcessRunner.Ps1FileSwitches + " \"", psi.Arguments);
            Assert.Equal(
                "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File",
                ProcessRunner.Ps1FileSwitches);
            Assert.Contains("run.ps1\"", psi.Arguments);
            Assert.DoesNotContain("-Command", psi.Arguments);
            Assert.DoesNotContain("[Console]::OutputEncoding", psi.Arguments);
            // 参数串绝不出现在命令行（避免 -Pass 出现在进程命令行里被他人读到）
            Assert.DoesNotContain(arguments, psi.Arguments);

            // 开关顺序固定（-File 必须是最后一个开关）
            var order = new[] { "-NoLogo", "-NoProfile", "-NonInteractive", "-ExecutionPolicy Bypass", "-File" };
            var last = -1;
            foreach (var token in order)
            {
                var idx = psi.Arguments.IndexOf(token, StringComparison.Ordinal);
                Assert.True(idx > last, $"开关 {token} 缺失或顺序被打乱：{psi.Arguments}");
                last = idx;
            }

            // 参数只经环境变量传给子进程
            Assert.True(psi.Environment.TryGetValue(ProcessRunner.ArgsVariable, out var envArgs));
            Assert.Equal(arguments, envArgs);

            // 重定向 / 双侧 UTF-8 / 无窗口不变
            Assert.True(psi.RedirectStandardOutput);
            Assert.True(psi.RedirectStandardError);
            Assert.True(psi.CreateNoWindow);
            Assert.False(psi.UseShellExecute);
            Assert.Equal(Encoding.UTF8, psi.StandardOutputEncoding);
            Assert.Equal(Encoding.UTF8, psi.StandardErrorEncoding);

            // 回退常量保持原值（H3C_PS_START=command 仍可切回内联 -Command）
            Assert.Equal(
                "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command",
                ProcessRunner.Ps1Switches);

            // 临时目录与 run.ps1 确实生成
            Assert.NotNull(tempDir);
            Assert.True(File.Exists(Path.Combine(tempDir!, "run.ps1")));
        }
        finally
        {
            ProcessRunner.TryDeleteTempDirectory(tempDir);
        }
    }

    [Fact]
    public void BuildStartInfo_ScriptPathWithSpacesAndQuotes_KeepsQuotingIntact()
    {
        const string scriptPath = @"C:\Program Files\it's tools\H3C-FRU.ps1";
        const string arguments = "-Base 'https://10.0.0.12' -Pass 'p@ss w0rd' -Set '资产=服务器 一' -Yes";

        var psi = ProcessRunner.BuildStartInfo(scriptPath, arguments, out var tempDir);

        try
        {
            Assert.NotNull(tempDir);
            var runnerPath = Path.Combine(tempDir!, "run.ps1");
            var body = File.ReadAllText(runnerPath, Encoding.UTF8);

            // 正文里的路径：单引号包裹 + 内部单引号翻倍（与原 -Command 内联的转义一致）
            Assert.Contains("$target = 'C:\\Program Files\\it''s tools\\H3C-FRU.ps1'", body);
            Assert.Contains("[Console]::OutputEncoding=[Text.Encoding]::UTF8;", body);
            Assert.Contains("$env:" + ProcessRunner.ArgsVariable, body);
            Assert.Contains("Invoke-Expression", body);
            Assert.Contains("exit $code", body);

            // 安全断言：参数串（尤其 -Pass 明文）绝不出现在临时脚本正文里
            Assert.DoesNotContain(arguments, body);
            Assert.DoesNotContain("-Pass", body);
            Assert.DoesNotContain("p@ss w0rd", body);

            // 参数串只出现在子进程环境变量里
            Assert.True(psi.Environment.TryGetValue(ProcessRunner.ArgsVariable, out var envArgs));
            Assert.Equal(arguments, envArgs);

            // 正文必须写成 UTF-8 with BOM：否则 PowerShell 5.1 按 ANSI 解析，中文乱码
            var bytes = File.ReadAllBytes(runnerPath);
            Assert.True(bytes.Length > 3);
            Assert.Equal(0xEF, bytes[0]);
            Assert.Equal(0xBB, bytes[1]);
            Assert.Equal(0xBF, bytes[2]);
        }
        finally
        {
            ProcessRunner.TryDeleteTempDirectory(tempDir);
        }
    }

    // ---- 回退开关：H3C_PS_START=command（忽略大小写与首尾空白）回到内联 -Command ----
    [Fact]
    public void BuildStartInfo_StartModeCommand_FallsBackToInlineCommand()
    {
        const string arguments = "-Action Show -Json -Yes";
        string? tempDir = null;

        try
        {
            Environment.SetEnvironmentVariable(ProcessRunner.StartModeVariable, " COMMAND ");

            var psi = ProcessRunner.BuildStartInfo(@"C:\tools\H3C-FRU.ps1", arguments, out tempDir);

            Assert.Null(tempDir);
            // 回退串必须逐字等于常量（常量本身也全文断言，防止开关顺序/内容被悄悄改动）
            Assert.Equal(
                "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command",
                ProcessRunner.Ps1Switches);
            Assert.StartsWith(ProcessRunner.Ps1Switches + " \"", psi.Arguments);
            Assert.Contains("-Command", psi.Arguments);
            Assert.DoesNotContain("-File", psi.Arguments);
            // 回退路径参数仍内联，且不设环境变量
            Assert.Contains(arguments, psi.Arguments);
            Assert.False(psi.Environment.TryGetValue(ProcessRunner.ArgsVariable, out _));
        }
        finally
        {
            // 构造函数已把开关清空，这里恢复到「清空」状态；真正的原值由 Dispose 还原
            Environment.SetEnvironmentVariable(ProcessRunner.StartModeVariable, null);
            ProcessRunner.TryDeleteTempDirectory(tempDir);
        }
    }

    // ---- -File 模式：进程结束后临时 run.ps1 目录必须被删掉（%TEMP% 不留残留）----
    [Fact]
    public async Task StartPs1_OnExit_DeletesTempRunnerDirectory()
    {
        var script = WriteScript("exit 0");
        var exited = new TaskCompletionSource<int>(TaskCreationOptions.RunContinuationsAsynchronously);

        using var proc = ProcessRunner.StartPs1(script, "", onExit: code => exited.TrySetResult(code));

        // 只盯「本次调用」建的那个目录：不再对 %TEMP%\ServerToolsGuiPs1 做全目录快照再 Except(before)，
        // 那会把开发者机器上同时开着的真实 GUI / 另一个测试实例新建的目录当成本次残留而误报。
        var runnerDirectory = RunnerDirectoryOf(proc);
        Assert.NotNull(runnerDirectory);
        var directory = runnerDirectory!;

        var exitCode = await exited.Task.WaitAsync(TimeSpan.FromSeconds(60));
        Assert.Equal(0, exitCode);

        // Exited 里先清目录再回调，正常已删；仍轮询等待（上限 30s）以免与删除赛跑
        var deadline = DateTime.UtcNow + TimeSpan.FromSeconds(30);
        while (Directory.Exists(directory))
        {
            if (DateTime.UtcNow > deadline)
            {
                Assert.Fail("临时 run.ps1 目录未清理：" + directory);
            }

            await Task.Delay(50);
        }
    }

    // ---- 退出码逐值透传：run.ps1 必须把目标脚本的 $LASTEXITCODE 原样带出 ----
    [Fact]
    public async Task StartPs1_NonZeroExitCode_IsPassedThroughVerbatim()
    {
        var script = WriteScript("exit 7");

        var lines = new List<string>();
        var exited = new TaskCompletionSource<int>(TaskCreationOptions.RunContinuationsAsynchronously);

        using var proc = ProcessRunner.StartPs1(
            script,
            "",
            onOutput: line => { lock (lines) { lines.Add(line); } },
            onExit: code => exited.TrySetResult(code));

        var exitCode = await exited.Task.WaitAsync(TimeSpan.FromSeconds(60));

        // 旧内联 -Command 路径在脚本 exit 7 时只会给出 1，这里锁住「逐值透传」不回退
        Assert.Equal(7, exitCode);
        Assert.Contains(lines, line => line.Contains("耗时") && line.Contains("exit=7"));
    }

    // ---- 脚本抛异常：退出码 1，错误文本带 [ERR] 前缀进日志 ----
    [Fact]
    public async Task StartPs1_ScriptThrows_ExitCodeIsOneAndErrorLineIsPrefixed()
    {
        var script = WriteScript("throw 'boom'");

        var lines = new List<string>();
        var exited = new TaskCompletionSource<int>(TaskCreationOptions.RunContinuationsAsynchronously);

        using var proc = ProcessRunner.StartPs1(
            script,
            "",
            onOutput: line => { lock (lines) { lines.Add(line); } },
            onExit: code => exited.TrySetResult(code));

        var exitCode = await exited.Task.WaitAsync(TimeSpan.FromSeconds(60));

        Assert.Equal(1, exitCode);
        // 异常由 run.ps1 的 Invoke-Expression 透传到 stderr，经 ErrorDataReceived 加 [ERR] 前缀
        Assert.Contains(lines, line => line.StartsWith("[ERR] ") && line.Contains("boom"));
    }

    // ---- 参数走环境变量 + Invoke-Expression 回放：特殊字符必须原样到达脚本 ----
    [Fact]
    public async Task StartPs1_ArgsWithDollarQuoteAndChinese_ReachScriptUnchanged()
    {
        var script = WriteScript("Write-Output ($args -join '|'); Write-Output ('ENV=[' + $env:H3C_PS_ARGS + ']')");
        // 覆盖 $ / 单引号 / 中文 / 空格：这些字符最容易被引号转义或变量插值改坏
        const string arguments = "-Action Show -Pass 'p@ss$w''0rd' -Set '资产=服务器 一' -Yes";

        var lines = new List<string>();
        var exited = new TaskCompletionSource<int>(TaskCreationOptions.RunContinuationsAsynchronously);

        using var proc = ProcessRunner.StartPs1(
            script,
            arguments,
            onOutput: line => { lock (lines) { lines.Add(line); } },
            onExit: code => exited.TrySetResult(code));

        var exitCode = await exited.Task.WaitAsync(TimeSpan.FromSeconds(60));

        Assert.Equal(0, exitCode);
        // -Pass 的值是 p@ss$w'0rd；$ 不被插值、单引号按 PowerShell 规则还原为一个
        Assert.Contains(lines, line => line == "-Action|Show|-Pass|p@ss$w'0rd|-Set|资产=服务器 一|-Yes");
        // 用后即清：run.ps1 取到参数后已删除环境变量，目标脚本及其派生子进程拿不到明文（ENV=[]）
        Assert.Contains("ENV=[]", lines);
    }

    /// <summary>从命令行里的 <c>-File "…\run.ps1"</c> 反解「本次调用」建的临时目录；
    /// 回退到内联 <c>-Command</c>（无临时目录）时返回 <c>null</c>。</summary>
    private static string? RunnerDirectoryOf(Process proc)
    {
        var arguments = proc.StartInfo.Arguments;
        var switchesAt = arguments.IndexOf(ProcessRunner.Ps1FileSwitches, StringComparison.Ordinal);
        if (switchesAt < 0)
        {
            return null;
        }

        var quoteStart = arguments.IndexOf('"', switchesAt);
        if (quoteStart < 0)
        {
            return null;
        }

        var quoteEnd = arguments.IndexOf('"', quoteStart + 1);
        if (quoteEnd < 0)
        {
            return null;
        }

        return Path.GetDirectoryName(arguments.Substring(quoteStart + 1, quoteEnd - quoteStart - 1));
    }

    // ---- 无密码参数调用（GUI 常态）：参数原样到达脚本，不产生交互，能拿到预期输出 ----
    [Fact]
    public async Task StartPs1_NoPasswordArgument_RunsNormallyAndReturnsOutput()
    {
        var script = WriteScript("Write-Output ('ok:' + ($args -join ','))");
        const string arguments = "-Action Show -Json -Yes";
        Assert.DoesNotContain("-Pass", arguments);

        var lines = new List<string>();
        var exited = new TaskCompletionSource<int>(TaskCreationOptions.RunContinuationsAsynchronously);

        using var proc = ProcessRunner.StartPs1(
            script,
            arguments,
            onOutput: line => { lock (lines) { lines.Add(line); } },
            onExit: code => exited.TrySetResult(code));

        var exitCode = await exited.Task.WaitAsync(TimeSpan.FromSeconds(60));

        Assert.Equal(0, exitCode);
        Assert.Contains(lines, line => line.Contains("ok:-Action,Show,-Json,-Yes"));
    }

    // ---- -NonInteractive 兜底：脚本内 Read-Host 不再永久等待 stdin，而是立即报错返回 ----
    [Fact]
    public async Task StartPs1_ReadHost_FailsFastInsteadOfHanging()
    {
        var script = WriteScript("Read-Host 'p'");

        var lines = new List<string>();
        var exited = new TaskCompletionSource<int>(TaskCreationOptions.RunContinuationsAsynchronously);

        using var proc = ProcessRunner.StartPs1(
            script,
            "",
            onOutput: line => { lock (lines) { lines.Add(line); } },
            onExit: code => exited.TrySetResult(code));

        // 交互被禁止 → 子进程必须很快结束（旧行为会一直等 stdin，超时即证明回归）；
        // 报错文案随系统语言变化，这里只断言「Read-Host 报错」这一事实。
        var exitCode = await exited.Task.WaitAsync(TimeSpan.FromSeconds(30));

        Assert.Contains(lines, line => line.StartsWith("[ERR]") && line.Contains("Read-Host"));
        // 明确断言具体退出码，不做「exit=<拿到的值>」式同义反复。
        // Read-Host 在 PS 5.1 下是「非终止性错误」：脚本继续往下走，$LASTEXITCODE 仍为 $null → run.ps1 按 0 退出，
        // 与旧 -Command 路径一致（这里锁的是「立即返回且退出码稳定」，不是「报错必为 1」）。
        Assert.Contains(lines, line => line.Contains("耗时") && line.Contains("exit=0"));
        Assert.Equal(0, exitCode);
    }
}
