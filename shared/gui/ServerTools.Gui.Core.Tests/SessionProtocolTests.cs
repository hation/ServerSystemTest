using ServerTools.Gui.Core.Session;

namespace ServerTools.Gui.Core.Tests;

/// <summary>
/// 常驻会话协议（T4.1）桩测试：全部用固定 JSON 字面量回放，覆盖
/// 「正常 / 超时 / 崩溃(EOF) / 过期(EBADSESSION) / 关闭」五条分支与非法行容错。
/// 刻意不用「自己 Encode 再 Decode」来造输入——那只能证明编码器和解码器犯了同一个错。
/// </summary>
public sealed class SessionProtocolTests
{
    // ---- 固定回放报文（等价于 ps1 侧 Session-Host.ps1 实际会写出的行）----

    private const string RequestLine =
        """{"id":"r-001","action":"fru.Show","args":{"base":"10.1.2.3","user":"admin"},"timeoutMs":60000}""";

    private const string OkResponseLine =
        """{"id":"r-001","ok":true,"code":"OK","resultPath":"C:\\out\\E20261217_101500\\result.json"}""";

    private const string StageEventLine =
        """{"id":"r-001","type":"stage","stage":"connect"}""";

    private const string TimerEventLine =
        """{"id":"r-001","type":"timer","stage":"http:GET /redfish/v1/","data":{"ms":117,"status":200,"exit":0}}""";

    private const string HostDownResponseLine =
        """{"id":"r-002","ok":false,"code":"EHOSTDOWN","error":"主机不可达：连接被拒绝。"}""";

    private const string BadSessionResponseLine =
        """{"id":"r-003","ok":false,"code":"EBADSESSION","error":"会话已失效，重登后仍返回登录页。"}""";

    private const string TimeoutResponseLine =
        """{"id":"r-004","ok":false,"code":"ETIMEOUT","error":"动作超时，已收尾。"}""";

    private const string CloseResponseLine =
        """{"id":"c-001","ok":true,"code":"OK"}""";

    // ---- 正常往返 ----

    [Fact]
    public void Decode_Request_KeepsAllFields()
    {
        var result = SessionJsonLines.TryDecode(RequestLine);

        Assert.True(result.Ok, "固定请求报文应解码成功：" + result.Error);
        Assert.Equal(SessionMessageKind.Request, result.Message!.Kind);

        var request = result.Message.Request!;
        Assert.Equal("r-001", request.Id);
        Assert.Equal("fru.Show", request.Action);
        Assert.Equal(60000, request.TimeoutMs);
        Assert.Equal("10.1.2.3", request.Args!.Value.GetProperty("base").GetString());
        Assert.Equal("admin", request.Args!.Value.GetProperty("user").GetString());
    }

    [Fact]
    public void Decode_OkResponse_CarriesResultPath()
    {
        var result = SessionJsonLines.TryDecode(OkResponseLine);

        Assert.True(result.Ok, "固定成功响应应解码成功：" + result.Error);
        Assert.Equal(SessionMessageKind.Response, result.Message!.Kind);

        var response = result.Message.Response!;
        Assert.Equal("r-001", response.Id);
        Assert.True(response.Ok, "ok=true 应保持为 true。");
        Assert.Equal(SessionErrorCodes.Ok, response.Code);
        Assert.Equal(@"C:\out\E20261217_101500\result.json", response.ResultPath);
        Assert.Null(response.Error);
    }

    [Fact]
    public void Decode_StageEvent_IsProgress()
    {
        var result = SessionJsonLines.TryDecode(StageEventLine);

        Assert.True(result.Ok, "固定 stage 事件应解码成功：" + result.Error);
        Assert.Equal(SessionMessageKind.Progress, result.Message!.Kind);

        var progress = result.Message.Progress!;
        Assert.Equal("r-001", progress.Id);
        Assert.Equal("stage", progress.Type);
        Assert.Equal("connect", progress.Stage);
        Assert.Null(progress.Data);
    }

    [Fact]
    public void Decode_TimerEvent_KeepsExtraData()
    {
        var result = SessionJsonLines.TryDecode(TimerEventLine);

        Assert.True(result.Ok, "固定 timer 事件应解码成功：" + result.Error);
        Assert.Equal(SessionMessageKind.Progress, result.Message!.Kind);

        var progress = result.Message.Progress!;
        Assert.Equal("timer", progress.Type);
        Assert.Equal("http:GET /redfish/v1/", progress.Stage);
        Assert.Equal(117, progress.Data!.Value.GetProperty("ms").GetInt32());
        Assert.Equal(200, progress.Data!.Value.GetProperty("status").GetInt32());
    }

    [Fact]
    public void Decode_FailedResponse_KeepsCodeAndChineseError()
    {
        var result = SessionJsonLines.TryDecode(HostDownResponseLine);

        Assert.True(result.Ok, "固定失败响应应解码成功：" + result.Error);

        var response = result.Message!.Response!;
        Assert.False(response.Ok, "ok=false 应保持为 false。");
        Assert.Equal(SessionErrorCodes.HostDown, response.Code);
        Assert.Equal("主机不可达：连接被拒绝。", response.Error);
        Assert.Null(response.ResultPath);
    }

    [Fact]
    public void Decode_BadSession_IsRecognized()
    {
        var result = SessionJsonLines.TryDecode(BadSessionResponseLine);

        Assert.True(result.Ok, "固定过期响应应解码成功：" + result.Error);
        Assert.Equal(SessionErrorCodes.BadSession, result.Message!.Response!.Code);
        Assert.Contains("会话已失效", result.Message.Response!.Error);
    }

    [Fact]
    public void Decode_ToleratesCrLfAndBom()
    {
        // ps1 侧若用 Out-File/Set-Content 直接写管道，行尾会带 \r、首行可能带 BOM，必须容忍
        var result = SessionJsonLines.TryDecode("\uFEFF" + CloseResponseLine + "\r");

        Assert.True(result.Ok, "带 BOM 与 CRLF 的行应解码成功：" + result.Error);
        Assert.Equal("c-001", result.Message!.Response!.Id);
    }

    // ---- 编码：锁定线格式（逐字比较，不经过解码）----

    [Fact]
    public void Encode_Request_IsSingleLineWithFixedFieldOrder()
    {
        var line = SessionJsonLines.Encode(new SessionRequest
        {
            Id = "r-001",
            Action = "fru.Show",
            TimeoutMs = 60000,
        });

        Assert.True(
            """{"id":"r-001","action":"fru.Show","timeoutMs":60000}""" == line,
            "请求线格式应为固定字段顺序、args 为空时整字段省略，实际：" + line);
    }

    [Fact]
    public void Encode_Response_OmitsNullFields()
    {
        var line = SessionJsonLines.Encode(new SessionResponse
        {
            Id = "r-001",
            Ok = true,
        });

        Assert.True(
            """{"id":"r-001","ok":true,"code":"OK"}""" == line,
            "响应应省略 resultPath/error 空字段，实际：" + line);
    }

    [Fact]
    public void Encode_ProgressEvent_IsSingleLine()
    {
        var line = SessionJsonLines.Encode(new SessionProgressEvent
        {
            Id = "r-001",
            Type = "stage",
            Stage = "connect",
        });

        Assert.True(
            """{"id":"r-001","type":"stage","stage":"connect"}""" == line,
            "进度事件应为单行且省略空 data，实际：" + line);
        Assert.False(line.Contains('\n') || line.Contains('\r'), "编码结果不得含物理换行。");
    }

    [Fact]
    public void EncodeUtf8_HasNoBom()
    {
        // 直接钉死编码实例本身：Encoding.UTF8 的 preamble 是 3 字节 EF BB BF，
        // 所以一旦实现被换回 Encoding.UTF8，下面这条断言立刻变红（而不是像"首字节不是 0xEF"那样永远为绿）。
        Assert.Equal(0, SessionJsonLines.Utf8NoBom.GetPreamble().Length);

        var line = SessionJsonLines.Encode(new SessionResponse { Id = "c-001", Ok = true });
        var bytes = SessionJsonLines.EncodeUtf8(line);

        // 首字节必须是 '{'：这同时排除了 BOM（BOM 会让首字节变成 0xEF），
        // 所以这里只需一条断言，不必再单独写「前三字节不是 EF BB BF」。
        Assert.Equal((byte)'{', bytes[0]);
    }

    [Fact]
    public void EncodeUtf8_WritesNoPreambleToStream()
    {
        var line = SessionJsonLines.Encode(new SessionResponse { Id = "c-001", Ok = true });

        using var stream = new MemoryStream();
        using (var writer = new StreamWriter(stream, SessionJsonLines.Utf8NoBom, 1024, leaveOpen: true))
        {
            writer.Write(line);
        }

        var written = stream.ToArray();

        // 流里应恰好只有正文：一旦编码器开始写 preamble（换回 Encoding.UTF8），长度会多 3 字节
        Assert.Equal((byte)'{', written[0]);
        Assert.Equal(SessionJsonLines.Utf8NoBom.GetBytes(line).Length, written.Length);
    }

    [Fact]
    public void EncodeUtf8Line_EndsWithSingleNewline()
    {
        var line = SessionJsonLines.Encode(new SessionResponse { Id = "c-001", Ok = true });
        var bytes = SessionJsonLines.EncodeUtf8Line(line);

        Assert.Equal((byte)'\n', bytes[^1]);
        Assert.Equal(SessionJsonLines.Utf8NoBom.GetBytes(line).Length + 1, bytes.Length);
        Assert.Equal(1, bytes.Count(b => b == (byte)'\n'));
    }

    // ---- 非法行：返回失败而不是抛异常 ----

    [Theory]
    [InlineData("", SessionErrorCodes.EmptyLine)]
    [InlineData("   ", SessionErrorCodes.EmptyLine)]
    [InlineData("\uFEFF", SessionErrorCodes.EmptyLine)]
    [InlineData("not-json", SessionErrorCodes.BadJson)]
    [InlineData("[1,2,3]", SessionErrorCodes.BadJson)]
    [InlineData("""{"action":"fru.Show"}""", SessionErrorCodes.MissingId)]
    [InlineData("""{"id":123,"action":"fru.Show"}""", SessionErrorCodes.MissingId)]
    [InlineData("""{"id":"a b","action":"fru.Show"}""", SessionErrorCodes.MissingId)]
    [InlineData("""{"id":"r-1"}""", SessionErrorCodes.BadKind)]
    [InlineData("""{"id":"r-1","type":"weird","stage":"x"}""", SessionErrorCodes.BadRequest)]
    [InlineData("""{"id":"r-1","action":"fru.Show","timeoutMs":99999999}""", SessionErrorCodes.BadRequest)]
    [InlineData("""{"id":"r-1","action":"fru.Show","args":"oops"}""", SessionErrorCodes.BadRequest)]
    // 字段类型与协议不符 → EBADJSON（不是 EBADREQ）：反序列化阶段就抛，走不到「按 kind 校验取值」那一步。
    // 这三条是设计稿 §2.4 判码表的钉子，T4.2 的 ps1 侧必须按同一张表判。
    [InlineData("""{"id":"r-1","action":123}""", SessionErrorCodes.BadJson)]
    [InlineData("""{"id":"r-1","ok":"true"}""", SessionErrorCodes.BadJson)]
    [InlineData("""{"id":"r-1","action":"fru.Show","timeoutMs":"60000"}""", SessionErrorCodes.BadJson)]
    public void Decode_InvalidLine_ReturnsFailureWithoutThrowing(string line, string expectedCode)
    {
        var result = SessionJsonLines.TryDecode(line);

        Assert.False(result.Ok, "非法行必须解码失败：" + line);
        Assert.True(expectedCode == result.ErrorCode, $"期望失败码 {expectedCode}，实际 {result.ErrorCode}；说明：{result.Error}");
        Assert.Null(result.Message);
    }

    [Fact]
    public void Decode_NullLine_ReturnsFailure()
    {
        var result = SessionJsonLines.TryDecode(null);

        Assert.False(result.Ok, "null 行必须解码失败。");
        Assert.Equal(SessionErrorCodes.EmptyLine, result.ErrorCode);
    }

    [Fact]
    public void Decode_LineWithPhysicalNewline_ReturnsFailure()
    {
        var result = SessionJsonLines.TryDecode("{\"id\":\"r-1\",\"action\":\"a\"}\n{\"id\":\"r-2\",\"ok\":true}");

        Assert.False(result.Ok, "行内物理换行必须判失败（说明对端把两条消息写成了一行）。");
        Assert.Equal(SessionErrorCodes.MultiLine, result.ErrorCode);
    }

    [Fact]
    public void Decode_OverlongLine_ReturnsFailure()
    {
        var line = "{\"id\":\"r-1\",\"action\":\"a\",\"args\":{\"blob\":\"" + new string('x', SessionProtocol.MaxLineChars) + "\"}}";

        var result = SessionJsonLines.TryDecode(line);

        Assert.False(result.Ok, "超长行必须判失败而不是尝试解析。");
        Assert.Equal(SessionErrorCodes.LineTooLong, result.ErrorCode);
    }

    // ---- 五条分支：正常 / 超时 / 崩溃(EOF) / 过期 / 关闭 ----

    [Fact]
    public void Outcome_Normal_IsSuccessAndSessionReusable()
    {
        var response = SessionJsonLines.TryDecode(OkResponseLine).Message!.Response!;

        var outcome = SessionStateMachine.Classify(response, pipeClosed: false, exitCode: 0, closeRequested: false);

        Assert.Equal(SessionOutcome.Success, outcome);
        Assert.False(SessionStateMachine.RequiresSessionReset(outcome), "正常成功后会话应可继续复用。");
    }

    [Fact]
    public void Outcome_Timeout_IsTimeoutAndDoesNotResetSession()
    {
        var response = SessionJsonLines.TryDecode(TimeoutResponseLine).Message!.Response!;

        var outcome = SessionStateMachine.Classify(response, pipeClosed: false, exitCode: 0, closeRequested: false);

        Assert.Equal(SessionOutcome.Timeout, outcome);
        Assert.False(
            SessionStateMachine.RequiresSessionReset(outcome),
            "worker 已回 ETIMEOUT 说明它收尾完仍在服务，重建会话只会多一次登录。");
    }

    [Fact]
    public void Outcome_PipeEof_IsCrashAndRequiresColdStart()
    {
        // 崩溃的判定不看响应：读端 EOF 就足够（即使这之前刚收到过一条正常响应）
        var outcome = SessionStateMachine.Classify(response: null, pipeClosed: true, exitCode: null, closeRequested: false);

        Assert.Equal(SessionOutcome.Crashed, outcome);
        Assert.True(SessionStateMachine.RequiresSessionReset(outcome), "EOF/非零退出码后必须丢弃会话。");
    }

    [Fact]
    public void Outcome_NonZeroExit_IsCrash()
    {
        var response = SessionJsonLines.TryDecode(OkResponseLine).Message!.Response!;

        var outcome = SessionStateMachine.Classify(response, pipeClosed: false, exitCode: 1, closeRequested: false);

        Assert.Equal(SessionOutcome.Crashed, outcome);
    }

    [Fact]
    public void Outcome_BadSession_IsExpiredEvenIfWorkerExitsAfterwards()
    {
        var response = SessionJsonLines.TryDecode(BadSessionResponseLine).Message!.Response!;

        // worker 回完 EBADSESSION 就自退（EOF=true）时，也应报「过期」而不是「崩溃」，否则排查方向会被带偏
        var outcome = SessionStateMachine.Classify(response, pipeClosed: true, exitCode: 0, closeRequested: false);

        Assert.Equal(SessionOutcome.SessionExpired, outcome);
        Assert.True(SessionStateMachine.RequiresSessionReset(outcome), "EBADSESSION 必须冷启动。");
    }

    [Fact]
    public void Outcome_CloseResponseWithEof_IsClosed()
    {
        var response = SessionJsonLines.TryDecode(CloseResponseLine).Message!.Response!;

        var outcome = SessionStateMachine.Classify(response, pipeClosed: true, exitCode: 0, closeRequested: true);

        Assert.Equal(SessionOutcome.Closed, outcome);
        Assert.True(SessionStateMachine.RequiresSessionReset(outcome), "关闭后会话不可复用。");
    }

    [Fact]
    public void Outcome_CloseWithoutResponseButEof_IsClosed()
    {
        // worker 收到 close 直接 exit，没来得及回应答：仍是正常关闭，不应报崩溃
        var outcome = SessionStateMachine.Classify(response: null, pipeClosed: true, exitCode: 0, closeRequested: true);

        Assert.Equal(SessionOutcome.Closed, outcome);
    }

    [Fact]
    public void Outcome_HostDown_IsFailedNotExpired()
    {
        var response = SessionJsonLines.TryDecode(HostDownResponseLine).Message!.Response!;

        var outcome = SessionStateMachine.Classify(response, pipeClosed: false, exitCode: 0, closeRequested: false);

        Assert.Equal(SessionOutcome.Failed, outcome);
        Assert.False(SessionStateMachine.RequiresSessionReset(outcome), "主机不可达不是会话问题，重建也连不上。");
    }

    // ---- 状态机迁移 ----

    [Fact]
    public void State_ColdToReadyToBusyAndBack()
    {
        Assert.True(SessionStateMachine.TryTransition(SessionState.Cold, SessionTrigger.StartRequested, out var starting));
        Assert.Equal(SessionState.Starting, starting);

        Assert.True(SessionStateMachine.TryTransition(starting, SessionTrigger.HandshakeOk, out var ready));
        Assert.Equal(SessionState.Ready, ready);

        Assert.True(SessionStateMachine.TryTransition(ready, SessionTrigger.ActionDispatched, out var busy));
        Assert.Equal(SessionState.Busy, busy);

        Assert.True(SessionStateMachine.TryTransition(busy, SessionTrigger.ResponseReceived, out var afterResponse));
        Assert.Equal(SessionState.Ready, afterResponse);
    }

    [Fact]
    public void State_LocalTimeoutGoesThroughCancellingAndExpiresToFaulted()
    {
        Assert.True(SessionStateMachine.TryTransition(SessionState.Busy, SessionTrigger.LocalTimeout, out var cancelling));
        Assert.Equal(SessionState.Cancelling, cancelling);

        Assert.True(SessionStateMachine.TryTransition(cancelling, SessionTrigger.CancelAcknowledged, out var ready));
        Assert.Equal(SessionState.Ready, ready);

        // 5s 宽限期到期 → 强杀整进程树并标记失效
        Assert.True(SessionStateMachine.TryTransition(cancelling, SessionTrigger.CancelExpired, out var faulted));
        Assert.Equal(SessionState.Faulted, faulted);

        Assert.True(SessionStateMachine.TryTransition(faulted, SessionTrigger.Reset, out var cold));
        Assert.Equal(SessionState.Cold, cold);
    }

    [Fact]
    public void State_BusyCloseRequestSkipsReadyAndGoesClosed()
    {
        // Busy 下请求关闭：先发 cancel（写主机的动作必须停在其安全边界，不能直接掐进程），运行时同时记 closePending
        Assert.True(SessionStateMachine.TryTransition(SessionState.Busy, SessionTrigger.CloseRequested, out var cancelling));
        Assert.Equal(SessionState.Cancelling, cancelling);
        Assert.False(SessionStateMachine.CanDispatch(cancelling), "关闭待办期间不得派发排队动作。");

        // 应答回来时 closePending 重投 CloseRequested：直接 Closed，不经过 Ready
        // （若中途回到 Ready，CanDispatch 为 true，排队动作就会插进「正在关闭」的会话）
        Assert.True(SessionStateMachine.TryTransition(cancelling, SessionTrigger.CloseRequested, out var closed));
        Assert.Equal(SessionState.Closed, closed);
        Assert.False(SessionStateMachine.CanDispatch(closed), "终态不得派发动作。");
    }

    [Fact]
    public void State_ClosedIsTerminalAndOnlyReadyCanDispatch()
    {
        Assert.False(SessionStateMachine.TryTransition(SessionState.Closed, SessionTrigger.Reset, out var next),
            "Closed 是终态，任何事件都不得把它拉回可复用状态。");
        Assert.Equal(SessionState.Closed, next);

        Assert.True(SessionStateMachine.CanDispatch(SessionState.Ready), "只有 Ready 可以派发动作。");
        foreach (var state in new[] { SessionState.Cold, SessionState.Starting, SessionState.Busy, SessionState.Cancelling, SessionState.Faulted, SessionState.Closed })
        {
            Assert.False(SessionStateMachine.CanDispatch(state), $"{state} 不得派发动作。");
        }

        Assert.True(SessionStateMachine.RequiresColdStart(SessionState.Cold), "Cold 需要冷启动。");
        Assert.True(SessionStateMachine.RequiresColdStart(SessionState.Faulted), "Faulted 需要冷启动。");
        Assert.False(SessionStateMachine.RequiresColdStart(SessionState.Ready), "Ready 不需要冷启动。");
    }

    [Fact]
    public void State_IdleExpiryClosesBackToCold()
    {
        Assert.True(SessionStateMachine.TryTransition(SessionState.Ready, SessionTrigger.IdleExpired, out var cold));
        Assert.Equal(SessionState.Cold, cold);
    }

    // ---- 常量与命名 ----

    [Fact]
    public void Protocol_PipeNameUsesGuiProcessIdAndSessionGuid()
    {
        var name = SessionProtocol.BuildPipeName(4321, Guid.Parse("00112233-4455-6677-8899-aabbccddeeff"));

        Assert.Equal("server-tools-ps-4321-00112233445566778899aabbccddeeff", name);
        Assert.Matches(@"^server-tools-ps-\d+-[0-9a-f]{32}$", name);

        // \\.\pipe\ 前缀由 T4.3 创建 NamedPipeServerStream 时拼；协议层自带会让 GetPipeName() 拿到双重前缀
        Assert.False(name.Contains(@"\\.\pipe\", StringComparison.Ordinal), "管道名不得自带 \\\\.\\pipe\\ 前缀：" + name);
    }

    [Fact]
    public void Protocol_ConstantsArePinned()
    {
        Assert.Equal(5_000, SessionProtocol.CancelGraceMs);
        Assert.Equal(3_000, SessionProtocol.CloseWaitMs);
        Assert.Equal(65_536, SessionProtocol.MaxLineChars);
        Assert.Equal(600_000, SessionProtocol.IdleTimeoutMs);
        Assert.True(SessionProtocol.IdleTimeoutMs > SessionProtocol.CancelGraceMs, "空闲超时阈值必须远大于取消宽限期。");
    }

    [Fact]
    public void Protocol_DefaultTimeoutIsBelowCapAndAboveRebootPolling()
    {
        Assert.True(SessionProtocol.DefaultTimeoutMs > 0, "默认超时必须为正数。");
        Assert.True(SessionProtocol.DefaultTimeoutMs <= SessionProtocol.MaxTimeoutMs, "默认超时不得高于上限。");
        Assert.True(SessionProtocol.MaxTimeoutMs >= 900_000, "上限必须覆盖 900s 重启轮询，否则一键设置（重启）必被误杀。");
    }
}
