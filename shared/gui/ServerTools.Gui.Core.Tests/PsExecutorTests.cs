using System.Diagnostics;
using System.Text.Json;
using ServerTools.Gui.Core.Ps;
using ServerTools.Gui.Core.Session;

namespace ServerTools.Gui.Core.Tests;

/// <summary>
/// T4.3 Step 2b：执行器抽象（<see cref="ProcessPsExecutor"/>/<see cref="SessionPsExecutor"/>）的用例。
/// <para><b>进程模式一律用假进程</b>（<see cref="FakeHostedProcess"/> 通过 internal 的
/// <see cref="IProcessLauncher"/> 注入）：真实 <c>powershell.exe</c> 单次冷启动就是几百毫秒，
/// 而且 CI 上偶发被杀（超时用例尤甚），既慢又不稳。</para>
/// <para>会话模式沿用 <see cref="FakePipeWorker"/> 扮演 ps1 worker（与 <c>PowerShellSessionTests</c> 同一套假件），
/// 报文同样手写 JSON 字面量。</para>
/// </summary>
public sealed class PsExecutorTests
{
    // ============================ 进程模式 ============================

    [Fact]
    public async Task ProcessPsExecutor_正常退出_Ok为真且耗时行先于完成投出()
    {
        var launcher = new FakeProcessLauncher(process =>
        {
            process.EmitStdOut("hello");
            process.EmitStdOut("world");
            process.TryExit(0);
        });
        using var executor = new ProcessPsExecutor(launcher);
        var lines = new LineSink();

        var execution = executor.Start(NewProcessRequest(), lines.Add, null);
        var outcome = await execution.Completion.WaitAsync(TimeSpan.FromSeconds(10));

        Assert.Equal(PsExecutionKind.Process, outcome.Kind);
        Assert.True(outcome.Ok, outcome.Error);
        Assert.Equal(0, outcome.ExitCode);
        Assert.Equal(SessionErrorCodes.Ok, outcome.Code);
        Assert.Null(outcome.ResultPath); // 进程模式不猜结果文件路径
        Assert.False(outcome.TimedOut);
        Assert.False(outcome.Canceled);

        var snapshot = lines.Snapshot();
        Assert.Contains("hello", snapshot);
        Assert.Contains("world", snapshot);
        Assert.Contains(snapshot, line => line.Contains("耗时", StringComparison.Ordinal));

        // 耗时行必须「先于」Completion 投出：完成后再等一小会儿不应再有新行
        await Task.Delay(80);
        Assert.Equal(snapshot.Length, lines.Snapshot().Length);
    }

    [Fact]
    public async Task ProcessPsExecutor_非零退出_Code为EPROCEXIT且退出码原样()
    {
        var launcher = new FakeProcessLauncher(process => process.TryExit(3));
        using var executor = new ProcessPsExecutor(launcher);

        var execution = executor.Start(NewProcessRequest(), null, null);
        var outcome = await execution.Completion.WaitAsync(TimeSpan.FromSeconds(10));

        Assert.False(outcome.Ok);
        Assert.Equal(ProcessErrorCodes.ExitNonZero, outcome.Code);
        Assert.Equal(3, outcome.ExitCode);
        Assert.False(outcome.TimedOut);
        Assert.False(outcome.Canceled);
    }

    [Fact]
    public async Task ProcessPsExecutor_超时_Kill进程树且Code为ETIMEOUT()
    {
        var launcher = new FakeProcessLauncher(_ => { }); // 永不退出
        using var executor = new ProcessPsExecutor(launcher);

        var execution = executor.Start(NewProcessRequest(timeoutMs: 200), null, null);
        var outcome = await execution.Completion.WaitAsync(TimeSpan.FromSeconds(10));

        Assert.True(outcome.TimedOut);
        Assert.False(outcome.Ok);
        Assert.Equal(SessionErrorCodes.Timeout, outcome.Code);
        var process = Assert.Single(launcher.Started);
        Assert.True(process.KillCount > 0, "超时必须杀进程树，不能留下孤儿 powershell.exe");
        Assert.True(process.Disposed, "进程句柄必须在结束前释放");
        Assert.Equal(-1, outcome.ExitCode); // 假进程被 Kill 后回 -1
    }

    [Fact]
    public async Task ProcessPsExecutor_Stop_取消并杀掉进程树()
    {
        var launcher = new FakeProcessLauncher(_ => { });
        using var executor = new ProcessPsExecutor(launcher);

        var execution = executor.Start(NewProcessRequest(timeoutMs: 0), null, null);
        await WaitUntilAsync(() => launcher.Started.Length == 1, "动作未提交到假进程");

        Assert.True(execution.Stop(), "首次 Stop 应真的发出中止");
        Assert.False(execution.Stop(), "重复 Stop 应返回 false");

        var outcome = await execution.Completion.WaitAsync(TimeSpan.FromSeconds(10));

        Assert.True(outcome.Canceled);
        Assert.False(outcome.Ok);
        Assert.False(outcome.TimedOut);
        Assert.Equal(SessionErrorCodes.Canceled, outcome.Code);
        Assert.True(launcher.Started[0].KillCount > 0);
    }

    [Fact]
    public async Task ProcessPsExecutor_stderr以ERR前缀进日志()
    {
        var launcher = new FakeProcessLauncher(process =>
        {
            process.EmitStdErr("boom");
            process.EmitStdOut("done");
            process.TryExit(1);
        });
        using var executor = new ProcessPsExecutor(launcher);
        var lines = new LineSink();

        var execution = executor.Start(NewProcessRequest(), lines.Add, null);
        await execution.Completion.WaitAsync(TimeSpan.FromSeconds(10));

        var snapshot = lines.Snapshot();
        Assert.Contains("[ERR] boom", snapshot);
        Assert.Contains(snapshot, line => line == "done");
    }

    [Fact]
    public async Task ProcessPsExecutor_Dispose后_在飞动作被中止且不留下进程()
    {
        var launcher = new FakeProcessLauncher(_ => { });
        var executor = new ProcessPsExecutor(launcher);

        var execution = executor.Start(NewProcessRequest(timeoutMs: 0), null, null);
        await WaitUntilAsync(() => launcher.Started.Length == 1, "动作未提交到假进程");

        executor.Dispose();
        var outcome = await execution.Completion.WaitAsync(TimeSpan.FromSeconds(10));

        Assert.True(outcome.Canceled);
        Assert.True(launcher.Started[0].KillCount > 0);
        Assert.Throws<ObjectDisposedException>(() => executor.Start(NewProcessRequest(), null, null));
    }

    // ============================ 会话模式 ============================

    [Fact]
    public async Task SessionPsExecutor_正常应答_Kind为Session且结果字段透传()
    {
        using var harness = new SessionHarness();
        var fallbackLauncher = new FakeProcessLauncher(process => process.TryExit(0));
        using var fallback = new ProcessPsExecutor(fallbackLauncher);
        using var executor = new SessionPsExecutor(harness.Session, fallback, harness.Diagnostic);

        var execution = executor.Start(
            PsActionRequest.ForSession(PsVerbs.FruShow, new { Base = "10.1.2.3" }, 5000),
            harness.Line,
            null);

        var worker = (await harness.WaitForWorkerAsync()).Worker;
        var requestLine = await worker.ReadLineAsync();
        Assert.NotNull(requestLine);
        await worker.WriteLineAsync(OkLine(RequestId(requestLine!), @"C:\out\result.json"));

        var outcome = await execution.Completion.WaitAsync(TimeSpan.FromSeconds(15));

        Assert.Equal(PsExecutionKind.Session, executor.Kind);
        Assert.Equal(PsExecutionKind.Session, outcome.Kind);
        Assert.Equal(-1, outcome.ExitCode); // 协议层没有退出码
        Assert.True(outcome.Ok, outcome.Error);
        Assert.Equal(@"C:\out\result.json", outcome.ResultPath);
        Assert.False(outcome.AutoRestarted);
        Assert.False(outcome.FellBackToProcess);
        Assert.Empty(fallbackLauncher.Started); // 会话可用时绝不碰一次性进程
    }

    [Fact]
    public async Task SessionPsExecutor_重启重放_AutoRestarted透传()
    {
        using var harness = new SessionHarness();
        using var executor = new SessionPsExecutor(harness.Session, null, harness.Diagnostic);

        var execution = executor.Start(
            PsActionRequest.ForSession(PsVerbs.FruShow, new { Base = "10.1.2.3" }, 5000),
            harness.Line,
            null);

        var first = await harness.WaitForWorkerAsync(0);
        Assert.NotNull(await first.Worker.ReadLineAsync());
        first.Worker.Close(); // worker 崩掉：只读动作允许重启重放

        var second = await harness.WaitForWorkerAsync(1);
        var replayLine = await second.Worker.ReadLineAsync();
        Assert.NotNull(replayLine);
        await second.Worker.WriteLineAsync(OkLine(RequestId(replayLine!), @"C:\out\replay.json"));

        var outcome = await execution.Completion.WaitAsync(TimeSpan.FromSeconds(20));

        Assert.Equal(PsExecutionKind.Session, outcome.Kind);
        Assert.True(outcome.Ok, outcome.Error);
        Assert.True(outcome.AutoRestarted);
        Assert.Equal(@"C:\out\replay.json", outcome.ResultPath);
    }

    [Fact]
    public async Task SessionPsExecutor_冷启动失败_降级为一次性进程且之后不再尝试会话()
    {
        var sessionLaunchAttempts = 0;
        using var session = new PowerShellSession(
            NewSessionOptions(),
            _ =>
            {
                Interlocked.Increment(ref sessionLaunchAttempts);
                throw new InvalidOperationException("worker 起不来（模拟缺脚本/被杀）");
            },
            null);
        var fallbackLauncher = new FakeProcessLauncher(process => process.TryExit(0));
        using var fallback = new ProcessPsExecutor(fallbackLauncher);
        var diagnostics = new LineSink();
        using var executor = new SessionPsExecutor(session, fallback, diagnostics.Add);

        var request = PsActionRequest
            .ForSession(PsVerbs.FruSet, new { Base = "10.1.2.3" }, 5000)
            .WithProcessTarget(@"C:\app\scripts\Fru-Config.ps1", new PsArgs().Add("Base", "10.1.2.3"));

        var first = executor.Start(request, null, null);
        var firstOutcome = await first.Completion.WaitAsync(TimeSpan.FromSeconds(20));

        Assert.True(firstOutcome.FellBackToProcess);
        Assert.Equal(PsExecutionKind.Process, firstOutcome.Kind);
        Assert.True(firstOutcome.Ok, firstOutcome.Error);
        Assert.Equal(0, firstOutcome.ExitCode);
        Assert.Equal(1, sessionLaunchAttempts);
        Assert.Single(fallbackLauncher.Started);
        Assert.Contains(diagnostics.Snapshot(), line => line.Contains("降级", StringComparison.Ordinal));
        Assert.Contains(
            diagnostics.Snapshot(),
            line => line.Contains("H3C_PS_SESSION=off", StringComparison.Ordinal));

        // 第 2 次：永久直连 fallback，不再尝试冷启动会话
        var second = executor.Start(request, null, null);
        var secondOutcome = await second.Completion.WaitAsync(TimeSpan.FromSeconds(10));

        Assert.True(secondOutcome.FellBackToProcess);
        Assert.Equal(PsExecutionKind.Process, secondOutcome.Kind);
        Assert.True(secondOutcome.Ok, secondOutcome.Error);
        Assert.Equal(1, sessionLaunchAttempts);
        Assert.Equal(2, fallbackLauncher.Started.Length);
    }

    [Fact]
    public async Task SessionPsExecutor_动作已发出后超时_不降级也不重放()
    {
        using var harness = new SessionHarness();
        var fallbackLauncher = new FakeProcessLauncher(process => process.TryExit(0));
        using var fallback = new ProcessPsExecutor(fallbackLauncher);
        using var executor = new SessionPsExecutor(harness.Session, fallback, harness.Diagnostic);

        // 写动作 + 只有 300ms：worker 收下请求后故意不回包
        var request = PsActionRequest
            .ForSession(PsVerbs.FruSet, new { Base = "10.1.2.3" }, 300)
            .WithProcessTarget(@"C:\app\scripts\Fru-Config.ps1", new PsArgs().Add("Base", "10.1.2.3"));

        var execution = executor.Start(request, null, null);
        var launcher = await harness.WaitForWorkerAsync(0);
        Assert.NotNull(await launcher.Worker.ReadLineAsync());

        var outcome = await execution.Completion.WaitAsync(TimeSpan.FromSeconds(20));

        Assert.False(outcome.Ok);
        Assert.Equal(SessionErrorCodes.Timeout, outcome.Code);
        Assert.True(outcome.TimedOut);
        Assert.Equal(PsExecutionKind.Session, outcome.Kind);
        Assert.False(outcome.FellBackToProcess); // 动作已发出：绝不降级重放
        Assert.Empty(fallbackLauncher.Started);
        Assert.Equal(1, harness.Launchers.Count); // 写动作不重启重放
    }

    /// <summary>
    /// 覆盖缺口（P3）：<b>「已连上 → 请求已写出 → 断链」得到 <c>EHOSTDOWN</c> 时绝不降级</b>。
    /// 既有用例只覆盖了「已发出后超时」，那条断言不了「断链场景会不会顺手降级重跑」；
    /// 这里用写动作 <c>fru.Set</c> + 主动断链，同时钉住「不降级」和「不重放」两件事。
    /// </summary>
    [Fact]
    public async Task SessionPsExecutor_动作已发出后断链_不降级也不重放()
    {
        using var harness = new SessionHarness();
        var fallbackLauncher = new FakeProcessLauncher(process => process.TryExit(0));
        using var fallback = new ProcessPsExecutor(fallbackLauncher);
        using var executor = new SessionPsExecutor(harness.Session, fallback, harness.Diagnostic);

        var request = PsActionRequest
            .ForSession(PsVerbs.FruSet, new { Base = "10.1.2.3" }, 30000)
            .WithProcessTarget(@"C:\app\scripts\Fru-Config.ps1", new PsArgs().Add("Base", "10.1.2.3"));

        var execution = executor.Start(request, harness.Line, null);
        var launcher = await harness.WaitForWorkerAsync(0);
        Assert.NotNull(await launcher.Worker.ReadLineAsync()); // 已连上，且请求已经写出

        launcher.Worker.Close(); // 断链（worker 崩溃/被杀），不是超时

        var outcome = await execution.Completion.WaitAsync(TimeSpan.FromSeconds(20));

        Assert.False(outcome.Ok);
        Assert.Equal(SessionErrorCodes.HostDown, outcome.Code);
        Assert.Equal(PsExecutionKind.Session, outcome.Kind);
        Assert.False(outcome.FellBackToProcess); // 请求可能已被执行：绝不降级重跑
        Assert.Empty(fallbackLauncher.Started);
        Assert.Equal(1, harness.Launchers.Count); // 写动作也不重启重放
    }

    [Fact]
    public async Task SessionPsExecutor_Stop_取消会话请求()
    {
        using var harness = new SessionHarness();
        using var executor = new SessionPsExecutor(harness.Session, null, harness.Diagnostic);

        var execution = executor.Start(
            PsActionRequest.ForSession(PsVerbs.FruShow, new { Base = "10.1.2.3" }, 0),
            harness.Line,
            null);

        var launcher = await harness.WaitForWorkerAsync(0);
        Assert.NotNull(await launcher.Worker.ReadLineAsync());
        Assert.True(execution.Stop());

        var outcome = await execution.Completion.WaitAsync(TimeSpan.FromSeconds(20));

        Assert.True(outcome.Canceled);
        Assert.False(outcome.Ok);
        Assert.Equal(SessionErrorCodes.Canceled, outcome.Code);
    }

    // ============================ 纯函数 / 工厂 / 请求 ============================

    [Fact]
    public void PsOutcomeMapper_中文文案与重建会话判定与结果缺失()
    {
        Assert.Equal("动作超时", PsOutcomeMapper.DescribeFailure(NewOutcome(SessionErrorCodes.Timeout)));
        Assert.Equal("worker 已断开", PsOutcomeMapper.DescribeFailure(NewOutcome(SessionErrorCodes.HostDown)));
        Assert.Equal("已取消", PsOutcomeMapper.DescribeFailure(NewOutcome(SessionErrorCodes.Canceled)));
        Assert.Equal("登录态失效，需要重新登录", PsOutcomeMapper.DescribeFailure(NewOutcome(SessionErrorCodes.BadSession)));
        Assert.Equal("请求非法（动作名或参数不被接受）", PsOutcomeMapper.DescribeFailure(NewOutcome(SessionErrorCodes.BadRequest)));
        Assert.Equal("脚本内部错误", PsOutcomeMapper.DescribeFailure(NewOutcome(SessionErrorCodes.Internal)));
        Assert.Equal("脚本非零退出", PsOutcomeMapper.DescribeFailure(NewOutcome(ProcessErrorCodes.ExitNonZero)));
        Assert.Equal(
            "EWEIRD：怪错误",
            PsOutcomeMapper.DescribeFailure(new PsActionOutcome
            {
                Action = PsVerbs.FruShow,
                Kind = PsExecutionKind.Session,
                Code = "EWEIRD",
                Error = "怪错误",
            }));

        // 三真：登录态失效 / worker 断开 / 内部错误兜底
        Assert.True(PsOutcomeMapper.ShouldRecreateSession(SessionErrorCodes.BadSession));
        Assert.True(PsOutcomeMapper.ShouldRecreateSession(SessionErrorCodes.HostDown));
        Assert.True(PsOutcomeMapper.ShouldRecreateSession(SessionErrorCodes.Internal));

        // 三假：超时（worker 可能在跑，由会话层自己收口）/ 取消 / 请求非法
        Assert.False(PsOutcomeMapper.ShouldRecreateSession(SessionErrorCodes.Timeout));
        Assert.False(PsOutcomeMapper.ShouldRecreateSession(SessionErrorCodes.Canceled));
        Assert.False(PsOutcomeMapper.ShouldRecreateSession(SessionErrorCodes.BadRequest));

        // 结果缺失：ok=true 但没有 result.json → 必须交回「结果缺失」路径
        Assert.True(PsOutcomeMapper.IsMissingResult(NewOutcome(SessionErrorCodes.Ok, ok: true)));
        var temp = Path.GetTempFileName();
        try
        {
            Assert.False(PsOutcomeMapper.IsMissingResult(new PsActionOutcome
            {
                Action = PsVerbs.FruShow,
                Kind = PsExecutionKind.Session,
                Ok = true,
                Code = SessionErrorCodes.Ok,
                ResultPath = temp,
            }));
        }
        finally
        {
            File.Delete(temp);
        }
    }

    [Fact]
    public void PsExecutorFactory_按环境变量选择执行器()
    {
        var original = Environment.GetEnvironmentVariable(SessionHostOptions.SessionSwitchVariable);
        try
        {
            Environment.SetEnvironmentVariable(SessionHostOptions.SessionSwitchVariable, "off");
            using (var executor = PsExecutorFactory.Create())
            {
                Assert.Equal(PsExecutionKind.Process, executor.Kind);
            }

            Environment.SetEnvironmentVariable(SessionHostOptions.SessionSwitchVariable, null);
            using (var executor = PsExecutorFactory.Create())
            {
                Assert.Equal(PsExecutionKind.Session, executor.Kind);
            }

            Environment.SetEnvironmentVariable(SessionHostOptions.SessionSwitchVariable, "on");
            using (var executor = PsExecutorFactory.Create())
            {
                Assert.Equal(PsExecutionKind.Session, executor.Kind);
            }

            using (var executor = PsExecutorFactory.CreateProcessOnly())
            {
                Assert.Equal(PsExecutionKind.Process, executor.Kind);
            }
        }
        finally
        {
            // 环境变量是进程级共享状态：必须还原，避免污染同进程其它用例
            Environment.SetEnvironmentVariable(SessionHostOptions.SessionSwitchVariable, original);
        }
    }

    [Fact]
    public void PsActionRequest_静态工厂产出正确字段()
    {
        var process = PsActionRequest.ForProcess(
            PsVerbs.FruShow,
            @"C:\app\scripts\Fru-Config.ps1",
            new PsArgs().Add("Base", "10.1.2.3").AddSwitch("Json"),
            9000);

        Assert.Equal(PsVerbs.FruShow, process.Action);
        Assert.Equal(@"C:\app\scripts\Fru-Config.ps1", process.ScriptPath);
        Assert.Equal("-Base 10.1.2.3 -Json", process.CommandLine);
        Assert.Equal(9000, process.TimeoutMs);
        Assert.Null(process.ArgsJson);
        Assert.True(process.HasProcessTarget);

        var session = PsActionRequest.ForSession(PsVerbs.BiosPreview, new { Base = "10.1.2.3" }, 0);

        Assert.Equal(PsVerbs.BiosPreview, session.Action);
        Assert.Equal(string.Empty, session.ScriptPath); // 会话请求不带 ps1 路径
        Assert.Equal(string.Empty, session.CommandLine);
        Assert.Equal(0, session.TimeoutMs);
        Assert.NotNull(session.ArgsJson);
        Assert.False(session.HasProcessTarget);

        // 补齐进程目标后：会话参数保留、进程字段就位（冷启动降级的前提）
        var both = session.WithProcessTarget(@"C:\app\scripts\Bios-Config.ps1", new PsArgs().Add("Base", "10.1.2.3"));
        Assert.Equal(PsVerbs.BiosPreview, both.Action);
        Assert.Equal(@"C:\app\scripts\Bios-Config.ps1", both.ScriptPath);
        Assert.Equal("-Base 10.1.2.3", both.CommandLine);
        Assert.NotNull(both.ArgsJson);
        Assert.True(both.HasProcessTarget);
    }

    // ============================ 用例脚手架 ============================

    private static SessionHostOptions NewSessionOptions() => new()
    {
        ScriptDirectory = "unused",
        GuiProcessId = 1,
        SessionId = Guid.NewGuid(),
        IdleTimeoutMs = 0, // 关掉空闲计时器：本步不测空闲回收
        StartTimeoutMs = 3000,
        ActionTimeoutMs = 5000,
    };

    private static PsActionRequest NewProcessRequest(int timeoutMs = 5000)
        => PsActionRequest.ForProcess(
            PsVerbs.FruShow,
            @"C:\app\scripts\Fru-Config.ps1",
            new PsArgs().Add("Base", "10.1.2.3"),
            timeoutMs);

    private static PsActionOutcome NewOutcome(string code, bool ok = false)
        => new()
        {
            Action = PsVerbs.FruShow,
            Kind = PsExecutionKind.Session,
            ExitCode = -1,
            Ok = ok,
            Code = code,
        };

    private static string OkLine(string id, string resultPath)
        => $"{{\"id\":\"{id}\",\"ok\":true,\"code\":\"OK\",\"resultPath\":\"{resultPath.Replace("\\", "\\\\")}\"}}";

    private static string RequestId(string requestLine)
    {
        using var document = JsonDocument.Parse(requestLine);
        return document.RootElement.GetProperty("id").GetString()!;
    }

    private static async Task WaitUntilAsync(Func<bool> condition, string message, int timeoutMs = 5000)
    {
        var stopwatch = Stopwatch.StartNew();
        while (stopwatch.ElapsedMilliseconds < timeoutMs)
        {
            if (condition())
            {
                return;
            }

            await Task.Delay(10);
        }

        throw new TimeoutException(message);
    }

    /// <summary>回调可能来自不同线程：加锁收集，取快照断言。</summary>
    private sealed class LineSink
    {
        private readonly List<string> _lines = new();

        public void Add(string line)
        {
            lock (_lines)
            {
                _lines.Add(line);
            }
        }

        public string[] Snapshot()
        {
            lock (_lines)
            {
                return _lines.ToArray();
            }
        }
    }

    /// <summary>会话模式脚手架：假 launcher 记录 + 诊断/日志收集（与 <c>PowerShellSessionTests</c> 同构）。</summary>
    private sealed class SessionHarness : IDisposable
    {
        private readonly LineSink _diagnostics = new();
        private readonly LineSink _lines = new();

        public SessionHarness()
        {
            Session = new PowerShellSession(NewSessionOptions(), pipeName => Launchers.Create(pipeName), Diagnostic);
        }

        public FakeLauncherRecorder Launchers { get; } = new();

        public PowerShellSession Session { get; }

        public void Diagnostic(string message) => _diagnostics.Add(message);

        public void Line(string line) => _lines.Add(line);

        public async Task<FakeSessionLauncher> WaitForWorkerAsync(int index = 0, int timeoutMs = 5000)
        {
            await WaitUntilAsync(() => Launchers.Count > index, $"第 {index + 1} 个假 worker 未启动", timeoutMs);
            return Launchers[index];
        }

        public void Dispose() => Session.Dispose();
    }
}

/// <summary>
/// 假进程：不启动任何真实可执行文件，输出与退出码全由用例驱动。
/// <see cref="Kill"/> 直接按「被杀」收口（退出码 -1），与真实进程被 Kill 后的观感一致。
/// </summary>
internal sealed class FakeHostedProcess : IHostedProcess
{
    private readonly TaskCompletionSource<int> _completion = new(TaskCreationOptions.RunContinuationsAsynchronously);

    internal FakeHostedProcess(ProcessStartInfo startInfo) => StartInfo = startInfo;

    internal ProcessStartInfo StartInfo { get; }

    internal Action<string>? OnStdOut { get; init; }

    internal Action<string>? OnStdErr { get; init; }

    internal int KillCount { get; private set; }

    internal bool Disposed { get; private set; }

    public Task<int> Completion => _completion.Task;

    internal void EmitStdOut(string line) => OnStdOut?.Invoke(line);

    internal void EmitStdErr(string line) => OnStdErr?.Invoke(line);

    internal bool TryExit(int exitCode) => _completion.TrySetResult(exitCode);

    /// <summary>与生产（<c>ProcessPsExecutor</c> 判 <c>HasExited</c> 后 <c>Kill(entireProcessTree: true)</c>）一致：
    /// 已经退出的进程再 <see cref="Kill"/> 返回 <c>false</c>，且不计入 <see cref="KillCount"/>。</summary>
    public bool Kill()
    {
        if (_completion.Task.IsCompleted)
        {
            return false;   // 已退出：没有可杀的进程
        }

        KillCount++;
        _completion.TrySetResult(-1);
        return true;
    }

    public void Dispose() => Disposed = true;
}

/// <summary>假启动点：记录每次 Start（供断言「到底起了几次」），并可选地在启动后执行一段用例行为。</summary>
internal sealed class FakeProcessLauncher : IProcessLauncher
{
    private readonly List<FakeHostedProcess> _started = new();
    private readonly Action<FakeHostedProcess>? _behavior;

    internal FakeProcessLauncher(Action<FakeHostedProcess>? behavior = null) => _behavior = behavior;

    internal FakeHostedProcess[] Started
    {
        get
        {
            lock (_started)
            {
                return _started.ToArray();
            }
        }
    }

    public IHostedProcess Start(ProcessStartInfo startInfo, Action<string> onStdOut, Action<string> onStdErr)
    {
        var process = new FakeHostedProcess(startInfo) { OnStdOut = onStdOut, OnStdErr = onStdErr };
        lock (_started)
        {
            _started.Add(process);
        }

        _behavior?.Invoke(process);
        return process;
    }
}
