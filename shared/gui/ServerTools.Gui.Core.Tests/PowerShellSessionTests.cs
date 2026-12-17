using System.Diagnostics;
using System.Text.Json;
using ServerTools.Gui.Core.Session;

namespace ServerTools.Gui.Core.Tests;

/// <summary>
/// <see cref="PowerShellSession"/> 的测试：全部用进程内假 worker（<see cref="FakePipeWorker"/> 扮演 ps1），
/// 不启动真实 powershell、不占端口、不留孤儿进程。每条用例用唯一管道名（含 Guid），可并行无关。
/// <para>报文用<b>手写 JSON 字面量</b>而不是用 <c>SessionJsonLines.Encode</c> 造：否则编码器和解码器
/// 犯同一个错时测试照样绿（同 <c>SessionProtocolTests</c> 的理由）。</para>
/// </summary>
public sealed class PowerShellSessionTests
{
    private static SessionHostOptions NewOptions() => new()
    {
        ScriptDirectory = "unused",
        GuiProcessId = 1,
        SessionId = Guid.NewGuid(),
        IdleTimeoutMs = 0, // 关掉空闲计时器：空闲分支不在本步用例范围
        StartTimeoutMs = 3000,
        ActionTimeoutMs = 5000,
    };

    // ---- 报文构造（手写，见类注释）----

    private static string OkLine(string id, string resultPath)
        => $"{{\"id\":\"{id}\",\"ok\":true,\"code\":\"OK\",\"resultPath\":\"{resultPath}\"}}";

    private static string FailLine(string id, string code, string error)
        => $"{{\"id\":\"{id}\",\"ok\":false,\"code\":\"{code}\",\"error\":\"{error}\"}}";

    private static string StageLine(string id, string stage)
        => $"{{\"id\":\"{id}\",\"type\":\"stage\",\"stage\":\"{stage}\"}}";

    private static string TimerLine(string id, string step, int ms)
        => $"{{\"id\":\"{id}\",\"type\":\"timer\",\"stage\":\"{step}\",\"data\":{{\"ms\":{ms}}}}}";

    private static string RequestId(string requestLine)
    {
        using var document = JsonDocument.Parse(requestLine);
        return document.RootElement.GetProperty("id").GetString()!;
    }

    /// <summary>用例脚手架：假 launcher 记录 + 诊断回调收集。</summary>
    private sealed class Harness : IDisposable
    {
        private readonly List<string> _diagnostics = new();

        public Harness(SessionHostOptions? options = null, int? cancelGraceMs = null)
        {
            Options = options ?? NewOptions();
            Session = new PowerShellSession(
                Options,
                pipeName => Launchers.Create(pipeName),
                message =>
                {
                    lock (_diagnostics)
                    {
                        _diagnostics.Add(message);
                    }
                },
                cancelGraceMs ?? SessionProtocol.CancelGraceMs);
        }

        public SessionHostOptions Options { get; }

        public FakeLauncherRecorder Launchers { get; } = new();

        public PowerShellSession Session { get; }

        public string[] Diagnostics
        {
            get
            {
                lock (_diagnostics)
                {
                    return _diagnostics.ToArray();
                }
            }
        }

        public async Task<FakeSessionLauncher> WaitForLauncherAsync(int index = 0, int timeoutMs = 5000)
        {
            var stopwatch = Stopwatch.StartNew();
            while (stopwatch.ElapsedMilliseconds < timeoutMs)
            {
                if (Launchers.Count > index)
                {
                    return Launchers[index];
                }

                await Task.Delay(10);
            }

            throw new TimeoutException($"第 {index + 1} 个假 worker 未启动。");
        }

        public void Dispose() => Session.Dispose();
    }

    [Fact]
    public async Task ExecuteAsync_SendsRequestLine_AndReturnsResponse()
    {
        using var harness = new Harness();

        var task = harness.Session.ExecuteAsync(
            PsVerbs.FruShow,
            new { Base = "10.1.2.3", User = "admin" },
            5000,
            null,
            CancellationToken.None);

        var worker = (await harness.WaitForLauncherAsync()).Worker;
        var requestLine = await worker.ReadLineAsync();
        Assert.NotNull(requestLine);

        using (var request = JsonDocument.Parse(requestLine!))
        {
            Assert.Equal(PsVerbs.FruShow, request.RootElement.GetProperty("action").GetString());
            Assert.Equal("10.1.2.3", request.RootElement.GetProperty("args").GetProperty("Base").GetString());
            Assert.Equal("admin", request.RootElement.GetProperty("args").GetProperty("User").GetString());
            Assert.Equal(5000, request.RootElement.GetProperty("timeoutMs").GetInt32());
        }

        var id = RequestId(requestLine!);
        await worker.WriteLineAsync(OkLine(id, "result-ok.json"));

        var result = await task.WaitAsync(TimeSpan.FromSeconds(10));

        Assert.True(result.Ok, result.Error);
        Assert.Equal(SessionErrorCodes.Ok, result.Code);
        Assert.Equal("result-ok.json", result.ResultPath);
        Assert.False(result.AutoRestarted);
        Assert.Single(worker.Received);
    }

    [Fact]
    public async Task ExecuteAsync_ProgressEventsBeforeResponse_AreDeliveredWithoutDisturbingMatch()
    {
        using var harness = new Harness();
        var events = new List<SessionProgressEvent>();

        var task = harness.Session.ExecuteAsync(
            PsVerbs.FruShow, null, 5000, progress => { lock (events) { events.Add(progress); } }, CancellationToken.None);

        var worker = (await harness.WaitForLauncherAsync()).Worker;
        var requestLine = await worker.ReadLineAsync();
        Assert.NotNull(requestLine);
        var id = RequestId(requestLine!);

        await worker.WriteLineAsync(StageLine(id, "connect"));
        await worker.WriteLineAsync(TimerLine(id, "http:GET /redfish/v1/", 117));
        await worker.WriteLineAsync(OkLine(id, "result-progress.json"));

        var result = await task.WaitAsync(TimeSpan.FromSeconds(10));

        Assert.True(result.Ok, result.Error);
        Assert.Equal("result-progress.json", result.ResultPath);
        Assert.Equal(2, events.Count);
        Assert.Equal("stage", events[0].Type);
        Assert.Equal("connect", events[0].Stage);
        Assert.Equal("timer", events[1].Type);
        Assert.Equal(117, events[1].Data!.Value.GetProperty("ms").GetInt32());
    }

    [Fact]
    public async Task ExecuteAsync_IgnoresResponsesWithForeignId()
    {
        using var harness = new Harness();

        var task = harness.Session.ExecuteAsync(PsVerbs.FruShow, null, 5000, null, CancellationToken.None);

        var worker = (await harness.WaitForLauncherAsync()).Worker;
        var requestLine = await worker.ReadLineAsync();
        Assert.NotNull(requestLine);
        var id = RequestId(requestLine!);

        // 乱序/串台：别人的响应、别人的进度事件都必须被丢弃，只认当前 id
        await worker.WriteLineAsync(OkLine("someone-else", "wrong.json"));
        await worker.WriteLineAsync(StageLine("someone-else", "connect"));
        await worker.WriteLineAsync(OkLine(id, "right.json"));

        var result = await task.WaitAsync(TimeSpan.FromSeconds(10));

        Assert.True(result.Ok, result.Error);
        Assert.Equal("right.json", result.ResultPath);
        Assert.Contains(harness.Diagnostics, d => d.Contains("id 不匹配"));
    }

    [Fact]
    public async Task ExecuteAsync_NoResponse_SynthesizesTimeout_WithoutHanging()
    {
        // 宽限期注入 1200ms（生产恒为 SessionProtocol.CancelGraceMs = 5s）：本用例只验顺序，不真等 5s。
        // 取值留足高负载余量：太小会让「宽限期内无应答」被机器抖动误判。
        using var harness = new Harness(cancelGraceMs: 1200);

        // 写动作：超时后不允许自动重放，避免「超时后偷偷再写一次」
        var task = harness.Session.ExecuteAsync(PsVerbs.FruSet, null, 700, null, CancellationToken.None);

        var launcher = await harness.WaitForLauncherAsync();
        Assert.NotNull(await launcher.Worker.ReadLineAsync()); // 吃掉请求，故意不回包

        // P1-1：超时后必须先发 cancel（id 复用超时请求的 id），而不是立刻杀掉 worker
        var cancelLine = await launcher.Worker.ReadLineAsync(10000);
        Assert.NotNull(cancelLine);

        var stopwatch = Stopwatch.StartNew();
        var result = await task.WaitAsync(TimeSpan.FromSeconds(15));
        stopwatch.Stop();

        Assert.False(result.Ok);
        Assert.Equal(SessionErrorCodes.Timeout, result.Code);
        Assert.False(result.AutoRestarted);
        Assert.True(stopwatch.Elapsed < TimeSpan.FromSeconds(10), $"超时应立即返回，实际 {stopwatch.Elapsed}。");
        Assert.Equal(1, harness.Launchers.Count);
        Assert.True(launcher.HasExited, "宽限期满仍无应答必须强杀 worker。");
    }

    [Fact]
    public async Task ExecuteAsync_WorkerDisconnects_SynthesizesHostDown()
    {
        using var harness = new Harness();

        var task = harness.Session.ExecuteAsync(PsVerbs.FruSet, null, 5000, null, CancellationToken.None);

        var launcher = await harness.WaitForLauncherAsync();
        Assert.NotNull(await launcher.Worker.ReadLineAsync());
        launcher.Worker.Close(); // worker 崩掉

        var result = await task.WaitAsync(TimeSpan.FromSeconds(10));

        Assert.False(result.Ok);
        Assert.Equal(SessionErrorCodes.HostDown, result.Code);
        Assert.False(result.AutoRestarted);
        Assert.Equal(1, harness.Launchers.Count);
    }

    [Fact]
    public async Task ExecuteAsync_ReadOnlyAction_AfterHostDown_RestartsAndReplaysOnce()
    {
        using var harness = new Harness();

        var task = harness.Session.ExecuteAsync(PsVerbs.FruShow, null, 5000, null, CancellationToken.None);

        var first = await harness.WaitForLauncherAsync(0);
        Assert.NotNull(await first.Worker.ReadLineAsync());
        first.Worker.Close();

        var second = await harness.WaitForLauncherAsync(1);
        var replayed = await second.Worker.ReadLineAsync();
        Assert.NotNull(replayed);
        using (var request = JsonDocument.Parse(replayed!))
        {
            Assert.Equal(PsVerbs.FruShow, request.RootElement.GetProperty("action").GetString());
        }

        await second.Worker.WriteLineAsync(OkLine(RequestId(replayed!), "replay.json"));

        var result = await task.WaitAsync(TimeSpan.FromSeconds(10));

        Assert.True(result.Ok, result.Error);
        Assert.True(result.AutoRestarted, "只读动作应该重启重放 1 次。");
        Assert.Equal("replay.json", result.ResultPath);
        Assert.Single(first.Worker.Received);   // 每个 worker 只收到 1 次请求
        Assert.Single(second.Worker.Received);  // 只重放 1 次，没有第 3 个 worker
        Assert.Equal(2, harness.Launchers.Count);
    }

    [Fact]
    public async Task ExecuteAsync_WriteAction_AfterHostDown_DoesNotReplay()
    {
        using var harness = new Harness();

        var task = harness.Session.ExecuteAsync(PsVerbs.BiosApply, new { Base = "10.1.2.3" }, 5000, null, CancellationToken.None);

        var first = await harness.WaitForLauncherAsync(0);
        Assert.NotNull(await first.Worker.ReadLineAsync());
        first.Worker.Close();

        var result = await task.WaitAsync(TimeSpan.FromSeconds(10));

        Assert.False(result.Ok);
        Assert.Equal(SessionErrorCodes.HostDown, result.Code);
        Assert.False(result.AutoRestarted, "写动作绝不允许自动重放。");
        Assert.Equal(1, harness.Launchers.Count);
        Assert.Single(first.Worker.Received);
    }

    [Fact]
    public async Task ExecuteAsync_Cancellation_SendsCancelLine_AndEndsAsCanceled()
    {
        using var harness = new Harness();
        using var cts = new CancellationTokenSource();

        var task = harness.Session.ExecuteAsync(PsVerbs.FruShow, null, 60000, null, cts.Token);

        var worker = (await harness.WaitForLauncherAsync()).Worker;
        var requestLine = await worker.ReadLineAsync();
        Assert.NotNull(requestLine);
        var id = RequestId(requestLine!);

        cts.Cancel();

        var cancelLine = await worker.ReadLineAsync(10000);
        Assert.NotNull(cancelLine);
        using (var cancel = JsonDocument.Parse(cancelLine!))
        {
            // 形状以 Session-Host.ps1 的 Handle-PsiInterruptLine 为准：action=cancel 且 id 复用被取消动作的 id
            Assert.Equal(SessionProtocol.ActionCancel, cancel.RootElement.GetProperty("action").GetString());
            Assert.Equal(id, cancel.RootElement.GetProperty("id").GetString());
        }

        await worker.WriteLineAsync(FailLine(id, SessionErrorCodes.Canceled, "动作已取消"));

        var result = await task.WaitAsync(TimeSpan.FromSeconds(15));

        Assert.False(result.Ok);
        Assert.Equal(SessionErrorCodes.Canceled, result.Code);
        Assert.False(result.AutoRestarted);
    }

    [Fact]
    public async Task ExecuteAsync_OversizeLineFromWorker_IsReportedAndSkipped()
    {
        using var harness = new Harness();

        var task = harness.Session.ExecuteAsync(PsVerbs.FruSet, null, 15000, null, CancellationToken.None);

        var worker = (await harness.WaitForLauncherAsync()).Worker;
        var requestLine = await worker.ReadLineAsync();
        Assert.NotNull(requestLine);
        var id = RequestId(requestLine!);

        // 超过单行上限的畸形行：必须当协议错误上报并丢弃，不能让会话崩掉或卡死
        await worker.WriteRawAsync("{\"id\":\"" + new string('y', SessionProtocol.MaxLineChars + 64) + "\"}\n");
        await worker.WriteLineAsync(OkLine(id, "after-oversize.json"));

        var result = await task.WaitAsync(TimeSpan.FromSeconds(20));

        Assert.True(result.Ok, result.Error);
        Assert.Equal("after-oversize.json", result.ResultPath);
        Assert.Contains(harness.Diagnostics, d => d.Contains(SessionErrorCodes.LineTooLong));
    }

    /// <summary>
    /// P1 回归：<b>Dispose 之后绝不允许再冷启动 worker</b>。
    /// <para>构造要点：动作是只读的（<c>fru.Show</c>），且「worker 已连上、请求已写出、响应还没回来」时调 Dispose
    /// ——Dispose 关掉管道后，在飞动作会读到 EOF 变成 <c>EHOSTDOWN</c>，正是旧实现里
    /// 「只读动作 → 允许重启重放 → 在 EnsureStartedAsync 里拉起第二个 worker」那条路径。
    /// 没有 <c>_disposed</c> 守卫时本用例会看到 2 个 launcher（第二个 worker 还会把请求再收一遍）。</para>
    /// </summary>
    [Fact]
    public async Task Dispose_在飞动作不会拉起第二个worker()
    {
        using var harness = new Harness();

        var task = harness.Session.ExecuteAsync(PsVerbs.FruShow, null, 5000, null, CancellationToken.None);

        var launcher = await harness.WaitForLauncherAsync(0);
        Assert.NotNull(await launcher.Worker.ReadLineAsync()); // 收到请求但故意不回包：动作挂在读响应上

        harness.Session.Dispose();

        // ③ 兜底防挂死：Dispose 之后动作必须尽快收口，不能等满 5000ms 超时
        var result = await task.WaitAsync(TimeSpan.FromSeconds(10));

        Assert.False(result.Ok);
        Assert.Equal(SessionErrorCodes.HostDown, result.Code);
        Assert.False(result.AutoRestarted, "Dispose 之后不允许再重启重放。");
        Assert.Equal(1, harness.Launchers.Count);  // ① 不会出现第二个 worker
        Assert.Single(launcher.Worker.Received);   // ② 请求也没有被重放
    }

    /// <summary>P2 回归：显式超时超过协议上限时，<b>发上线的是上限值</b>（否则 ps1 回 EBADREQ 全灭），且留诊断。</summary>
    [Fact]
    public async Task ExecuteAsync_显式超时超过上限_按上限发出并留诊断()
    {
        using var harness = new Harness();
        var requested = SessionProtocol.MaxTimeoutMs + 60_000;

        var task = harness.Session.ExecuteAsync(PsVerbs.FruShow, null, requested, null, CancellationToken.None);

        var worker = (await harness.WaitForLauncherAsync()).Worker;
        var requestLine = await worker.ReadLineAsync();
        Assert.NotNull(requestLine);
        using (var request = JsonDocument.Parse(requestLine!))
        {
            Assert.Equal(SessionProtocol.MaxTimeoutMs, request.RootElement.GetProperty("timeoutMs").GetInt32());
        }

        await worker.WriteLineAsync(OkLine(RequestId(requestLine!), "clamped.json"));
        var result = await task.WaitAsync(TimeSpan.FromSeconds(10));

        Assert.True(result.Ok, result.Error);
        Assert.Contains(harness.Diagnostics, d => d.Contains("超过协议上限", StringComparison.Ordinal));
        Assert.Contains(
            harness.Diagnostics,
            d => d.Contains(requested.ToString(), StringComparison.Ordinal)
                 && d.Contains(SessionProtocol.MaxTimeoutMs.ToString(), StringComparison.Ordinal));
    }

    /// <summary>P2 回归：<see cref="SessionHostOptions.ActionTimeoutMs"/> 配成超范围时同样要 clamp（否则全局全灭）。</summary>
    [Fact]
    public async Task ExecuteAsync_配置的默认超时超过上限_按上限发出并留诊断()
    {
        var options = new SessionHostOptions
        {
            ScriptDirectory = "unused",
            GuiProcessId = 1,
            SessionId = Guid.NewGuid(),
            IdleTimeoutMs = 0,
            StartTimeoutMs = 3000,
            ActionTimeoutMs = SessionProtocol.MaxTimeoutMs + 500_000,
        };
        using var harness = new Harness(options);

        // timeoutMs = 0 → 走 ActionTimeoutMs 分支
        var task = harness.Session.ExecuteAsync(PsVerbs.FruShow, null, 0, null, CancellationToken.None);

        var worker = (await harness.WaitForLauncherAsync()).Worker;
        var requestLine = await worker.ReadLineAsync();
        Assert.NotNull(requestLine);
        using (var request = JsonDocument.Parse(requestLine!))
        {
            Assert.Equal(SessionProtocol.MaxTimeoutMs, request.RootElement.GetProperty("timeoutMs").GetInt32());
        }

        await worker.WriteLineAsync(OkLine(RequestId(requestLine!), "clamped-default.json"));
        var result = await task.WaitAsync(TimeSpan.FromSeconds(10));

        Assert.True(result.Ok, result.Error);
        Assert.Contains(harness.Diagnostics, d => d.Contains("超过协议上限", StringComparison.Ordinal));
        Assert.Contains(harness.Diagnostics, d => d.Contains("ActionTimeoutMs", StringComparison.Ordinal));
    }

    /// <summary>
    /// P3 覆盖缺口：取消后<b>宽限期内没有应答 → 强杀 worker</b>。
    /// 宽限期用 internal 构造注入 1200ms（生产恒为 <see cref="SessionProtocol.CancelGraceMs"/>），不真等 5s。
    /// </summary>
    [Fact]
    public async Task ExecuteAsync_取消宽限期内无应答_强杀worker()
    {
        using var harness = new Harness(cancelGraceMs: 1200);
        using var cts = new CancellationTokenSource();

        var task = harness.Session.ExecuteAsync(PsVerbs.FruShow, null, 60000, null, cts.Token);

        var launcher = await harness.WaitForLauncherAsync(0);
        Assert.NotNull(await launcher.Worker.ReadLineAsync());

        cts.Cancel();

        // 吃掉 cancel 行但故意不回包：宽限期内等不到同 id 应答
        var cancelLine = await launcher.Worker.ReadLineAsync(10000);
        Assert.NotNull(cancelLine);
        using (var cancel = JsonDocument.Parse(cancelLine!))
        {
            Assert.Equal(SessionProtocol.ActionCancel, cancel.RootElement.GetProperty("action").GetString());
        }

        var stopwatch = Stopwatch.StartNew();
        var result = await task.WaitAsync(TimeSpan.FromSeconds(15));
        stopwatch.Stop();

        Assert.False(result.Ok);
        Assert.Equal(SessionErrorCodes.Canceled, result.Code);
        Assert.Contains("强制关闭", result.Error);
        Assert.True(launcher.HasExited, "宽限期到必须强杀 worker。");
        Assert.Equal(1, harness.Launchers.Count); // 取消不触发重启重放
        Assert.True(stopwatch.Elapsed < TimeSpan.FromSeconds(10), $"应尽快收口，实际 {stopwatch.Elapsed}。");
    }

    /// <summary>
    /// P1-1 回归：动作超时后<b>不能立刻杀 worker</b>，必须先发 <c>cancel</c>（id 与超时请求一致）并给宽限。
    /// <para>宽限内 worker 回同 id 应答（ps1 对被停住的动作回 <c>ECANCELED</c>）→ 会话保持：不重启、不 Kill；
    /// 结论仍是 <c>ETIMEOUT</c>（cancel 应答不能被当成写动作的成功），写动作也不会被重放。</para>
    /// </summary>
    [Fact]
    public async Task ExecuteAsync_超时先发cancel_宽限内收到应答则保持会话不重启()
    {
        using var harness = new Harness(cancelGraceMs: 5000);

        // 首请求超时取 1500ms：这个预算同时覆盖「请求写入管道」与「等应答」两步（计时在 WriteLineAsync 之前就起），
        // 300ms 在满载机器上会让写还没完成就判超时（取消的是写而不是在等应答），用例随机失败。语义与断言不变。
        // 写动作：超时收口时既要发 cancel，也绝不能借 cancel 应答「重放/当成成功」
        var task = harness.Session.ExecuteAsync(PsVerbs.FruSet, null, 1500, null, CancellationToken.None);

        var launcher = await harness.WaitForLauncherAsync(0);
        var requestLine = await launcher.Worker.ReadLineAsync();
        Assert.NotNull(requestLine);
        var requestId = RequestId(requestLine!);

        // 故意不回包：等它超时，随后管道上必须出现 cancel，且 id 复用超时请求的 id
        var cancelLine = await launcher.Worker.ReadLineAsync(10000);
        Assert.NotNull(cancelLine);
        using (var cancel = JsonDocument.Parse(cancelLine!))
        {
            Assert.Equal(SessionProtocol.ActionCancel, cancel.RootElement.GetProperty("action").GetString());
            Assert.Equal(requestId, cancel.RootElement.GetProperty("id").GetString());
        }

        // 宽限内回「动作已被停住」：worker 收尾完毕，会话仍可信
        await launcher.Worker.WriteLineAsync(FailLine(requestId, SessionErrorCodes.Canceled, "动作已被停住"));

        var result = await task.WaitAsync(TimeSpan.FromSeconds(15));

        // 结论仍是「超时」（硬件侧可能还在动），但会话保留：不重启、不重放、不把 cancel 应答当成功
        Assert.False(result.Ok, "cancel 应答不能被当成写动作的成功结果。");
        Assert.Equal(SessionErrorCodes.Timeout, result.Code);
        Assert.Null(result.ResultPath);
        Assert.Contains("会话保留", result.Error);
        Assert.False(result.AutoRestarted, "写动作绝不允许自动重放。");
        Assert.False(launcher.HasExited, "宽限内收到应答时 worker 必须保留（会话不重建）。");
        Assert.Equal(1, harness.Launchers.Count);
        Assert.Equal(2, launcher.Worker.Received.Count); // 原始请求 + 一条 cancel，没有第三条重放

        // 日志要能区分「用户取消」与「动作超时」
        Assert.Contains(harness.Diagnostics, d => d.Contains("动作超时", StringComparison.Ordinal));
        Assert.DoesNotContain(harness.Diagnostics, d => d.Contains("用户取消", StringComparison.Ordinal));

        // P2-3：会话保留后必须还能正常服务下一次请求（「宽限成功」唯一未覆盖的后续路径）。
        // ps1 对被停动作会先后发两条同 id 应答（ECANCELED + cancel 自身的 OK），这里把迟到的
        // 「cancel OK」补发出来：它必须按「id 不匹配」被丢弃，不得污染下一次请求的结果。
        await launcher.Worker.WriteLineAsync(OkLine(requestId, "cancel-ack-residual.json"));

        var nextTask = harness.Session.ExecuteAsync(PsVerbs.FruShow, null, 5000, null, CancellationToken.None);
        var nextRequestLine = await launcher.Worker.ReadLineAsync(10000);
        Assert.NotNull(nextRequestLine);
        var nextId = RequestId(nextRequestLine!);
        Assert.NotEqual(requestId, nextId);
        await launcher.Worker.WriteLineAsync(OkLine(nextId, "next-after-kept.json"));

        var nextResult = await nextTask.WaitAsync(TimeSpan.FromSeconds(10));

        Assert.True(nextResult.Ok, nextResult.Error);              // ① 新请求拿到自己的应答，没有被残留行顶掉
        Assert.Equal("next-after-kept.json", nextResult.ResultPath);
        Assert.Equal(1, harness.Launchers.Count);                  // ② 会话保留：没有重建 worker
        Assert.Equal(3, launcher.Worker.Received.Count);           // ③ 只多收 1 行（原始请求 + cancel + 本次请求）
        Assert.Contains(harness.Diagnostics, d => d.Contains("id 不匹配", StringComparison.Ordinal));
    }

    /// <summary>
    /// P1-1 补充：超时且宽限期满仍无应答时，与断链<b>同一收口</b>——强杀旧 worker，
    /// 只读动作允许冷启动新 worker 重放 1 次（写动作不重放，见上一个用例）。
    /// </summary>
    [Fact]
    public async Task ExecuteAsync_超时且宽限期满无应答_强杀后重建并重放一次()
    {
        using var harness = new Harness(cancelGraceMs: 1200);

        // 首请求超时 1500ms（同「超时先发cancel」用例：300ms 会把「请求写入管道」也算进预算而随机失败）；
        // 宽限仍是 1200ms，两次等待上限（15s/20s）都够 1500+1200ms+重建重放，不必放大。
        var task = harness.Session.ExecuteAsync(PsVerbs.FruShow, null, 1500, null, CancellationToken.None);

        var first = await harness.WaitForLauncherAsync(0);
        Assert.NotNull(await first.Worker.ReadLineAsync());

        // 吃掉 cancel 但故意不回包：宽限期内等不到同 id 应答
        var cancelLine = await first.Worker.ReadLineAsync(10000);
        Assert.NotNull(cancelLine);
        using (var cancel = JsonDocument.Parse(cancelLine!))
        {
            Assert.Equal(SessionProtocol.ActionCancel, cancel.RootElement.GetProperty("action").GetString());
        }

        // 宽限期满 → 强杀 → 只读动作冷启动新 worker 重放 1 次
        var second = await harness.WaitForLauncherAsync(1);
        var replayed = await second.Worker.ReadLineAsync(15000);
        Assert.NotNull(replayed);
        using (var request = JsonDocument.Parse(replayed!))
        {
            Assert.Equal(PsVerbs.FruShow, request.RootElement.GetProperty("action").GetString());
        }

        await second.Worker.WriteLineAsync(OkLine(RequestId(replayed!), "after-timeout-replay.json"));

        var result = await task.WaitAsync(TimeSpan.FromSeconds(20));

        Assert.True(result.Ok, result.Error);
        Assert.True(result.AutoRestarted, "只读动作超时后应重启重放 1 次。");
        Assert.Equal("after-timeout-replay.json", result.ResultPath);
        Assert.True(first.HasExited, "宽限期满仍无应答必须强杀旧 worker。");
        Assert.Equal(2, first.Worker.Received.Count);  // 原始请求 + cancel，没有重放
        Assert.Single(second.Worker.Received);         // 只重放 1 次
        Assert.Equal(2, harness.Launchers.Count);
    }

    /// <summary>
    /// P2 回归：超时宽限内 worker 回 <c>EBADSESSION</c> → 会话已作废，<b>丢弃当前 worker</b>（下一次动作冷启动），
    /// 但结论仍是 <c>ETIMEOUT</c>：写动作不重放，上层继续提示「硬件侧可能仍在执行」。
    /// <para>若照「其他应答」那样保留 worker，作废的 worker 会被继续复用；若按 EBADSESSION 直接重启，
    /// 只读动作就会被重放——本用例用只读动作把这两条错误收口都钉住。</para>
    /// </summary>
    [Fact]
    public async Task ExecuteAsync_超时宽限内应答EBADSESSION_丢弃worker并仍报超时()
    {
        using var harness = new Harness(cancelGraceMs: 1200);

        // 首请求超时 1500ms（同「超时先发cancel」用例：300ms 会把「请求写入管道」也算进预算而随机失败）；宽限仍是 1200ms。
        var task = harness.Session.ExecuteAsync(PsVerbs.FruShow, null, 1500, null, CancellationToken.None);

        var launcher = await harness.WaitForLauncherAsync(0);
        var requestLine = await launcher.Worker.ReadLineAsync();
        Assert.NotNull(requestLine);
        var requestId = RequestId(requestLine!);

        // 超时收口先发 cancel（id 复用被超时请求的 id），再给宽限
        var cancelLine = await launcher.Worker.ReadLineAsync(10000);
        Assert.NotNull(cancelLine);
        using (var cancel = JsonDocument.Parse(cancelLine!))
        {
            Assert.Equal(SessionProtocol.ActionCancel, cancel.RootElement.GetProperty("action").GetString());
            Assert.Equal(requestId, cancel.RootElement.GetProperty("id").GetString());
        }

        // 宽限内回 EBADSESSION：登录态失效、worker 已不可信
        await launcher.Worker.WriteLineAsync(
            FailLine(requestId, SessionErrorCodes.BadSession, "会话已失效，重登后仍返回登录页。"));

        var result = await task.WaitAsync(TimeSpan.FromSeconds(15));

        Assert.False(result.Ok);
        Assert.Equal(SessionErrorCodes.Timeout, result.Code);           // 结论仍是超时，不是 EBADSESSION
        Assert.Contains(SessionErrorCodes.BadSession, result.Error);     // 但要能看出是 EBADSESSION 收的口
        Assert.Null(result.ResultPath);
        Assert.False(result.AutoRestarted, "只读动作也不许在这一支重放。");
        Assert.True(launcher.HasExited, "EBADSESSION 必须丢弃已作废的 worker。");
        Assert.Equal(1, harness.Launchers.Count);                        // 收口时不重建：下一次动作才冷启动

        // 下一次动作必须冷启动新 worker，且请求真的投给了它
        var nextTask = harness.Session.ExecuteAsync(PsVerbs.FruShow, null, 5000, null, CancellationToken.None);
        var next = await harness.WaitForLauncherAsync(1);
        var nextLine = await next.Worker.ReadLineAsync(10000);
        Assert.NotNull(nextLine);
        using (var request = JsonDocument.Parse(nextLine!))
        {
            Assert.Equal(PsVerbs.FruShow, request.RootElement.GetProperty("action").GetString());
        }

        await next.Worker.WriteLineAsync(OkLine(RequestId(nextLine!), "after-badsession.json"));
        var nextResult = await nextTask.WaitAsync(TimeSpan.FromSeconds(10));

        Assert.True(nextResult.Ok, nextResult.Error);
        Assert.Equal("after-badsession.json", nextResult.ResultPath);
        Assert.Equal(2, harness.Launchers.Count);
        Assert.Single(next.Worker.Received);
    }
}
