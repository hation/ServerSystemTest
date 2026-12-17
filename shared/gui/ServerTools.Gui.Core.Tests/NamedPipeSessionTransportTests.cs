using System.Diagnostics;
using System.IO.Pipes;
using System.Text;
using ServerTools.Gui.Core.Session;

namespace ServerTools.Gui.Core.Tests;

/// <summary>
/// 进程内假 worker：用 <see cref="NamedPipeClientStream"/> 连同一个管道名，扮演 ps1 侧的 <c>Session-Host.ps1</c>。
/// 只做「收发文本行」，不含任何协议语义——语义由各测试自己写死 JSON 字面量来驱动。
/// </summary>
internal sealed class FakePipeWorker : IDisposable
{
    private readonly NamedPipeClientStream _client;
    private readonly StreamReader _reader;
    private readonly StreamWriter _writer;
    private readonly List<string> _received = new();
    private readonly object _sync = new();

    private FakePipeWorker(NamedPipeClientStream client)
    {
        _client = client;
        _reader = new StreamReader(client, new UTF8Encoding(encoderShouldEmitUTF8Identifier: false), false, 4096, leaveOpen: true);
        _writer = new StreamWriter(client, new UTF8Encoding(encoderShouldEmitUTF8Identifier: false), 4096, leaveOpen: true)
        {
            AutoFlush = true,
            NewLine = "\n",
        };
    }

    /// <summary>已收到的请求行（按到达顺序）。</summary>
    public IReadOnlyList<string> Received
    {
        get
        {
            lock (_sync)
            {
                return _received.ToArray();
            }
        }
    }

    /// <summary>连入指定管道；超时抛 <see cref="TimeoutException"/>。</summary>
    public static async Task<FakePipeWorker> ConnectAsync(string pipeName, int timeoutMs = 5000)
    {
        var client = new NamedPipeClientStream(".", pipeName, PipeDirection.InOut, PipeOptions.Asynchronous);
        using var cts = new CancellationTokenSource(timeoutMs);
        await client.ConnectAsync(cts.Token).ConfigureAwait(false);
        return new FakePipeWorker(client);
    }

    /// <summary>读一行；超时返回 <c>null</c>。读到的行同时记入 <see cref="Received"/>。</summary>
    public async Task<string?> ReadLineAsync(int timeoutMs = 5000)
    {
        using var cts = new CancellationTokenSource(timeoutMs);
        var line = await _reader.ReadLineAsync(cts.Token).ConfigureAwait(false);
        if (line is not null)
        {
            lock (_sync)
            {
                _received.Add(line);
            }
        }

        return line;
    }

    /// <summary>写一行（自动补 <c>\n</c>）。</summary>
    public Task WriteLineAsync(string line) => _writer.WriteLineAsync(line);

    /// <summary>写原始文本（用于制造超长行、半行等畸形输入）。</summary>
    public Task WriteRawAsync(string raw) => _writer.WriteAsync(raw);

    /// <summary>断开（模拟 worker 崩掉/被强杀）。</summary>
    public void Close()
    {
        try
        {
            _client.Dispose();
        }
        catch
        {
            // 已关闭
        }
    }

    public void Dispose()
    {
        try
        {
            _writer.Dispose();
            _reader.Dispose();
        }
        catch
        {
            // 流已随管道关闭
        }

        Close();
    }
}

/// <summary>按启动次数记录假 launcher，供断言「到底重启了几次」。</summary>
internal sealed class FakeLauncherRecorder
{
    private readonly List<FakeSessionLauncher> _items = new();

    public int Count
    {
        get
        {
            lock (_items)
            {
                return _items.Count;
            }
        }
    }

    public FakeSessionLauncher this[int index]
    {
        get
        {
            lock (_items)
            {
                return _items[index];
            }
        }
    }

    public FakeSessionLauncher Create(string pipeName)
    {
        var launcher = new FakeSessionLauncher(pipeName);
        lock (_items)
        {
            _items.Add(launcher);
        }

        return launcher;
    }
}

/// <summary>
/// 假 worker 进程：连入管道后什么都不做，等测试驱动。退出语义由测试显式调用
/// <see cref="FakePipeWorker.Close"/> 或 <see cref="Kill"/> 触发。
/// </summary>
internal sealed class FakeSessionLauncher : ISessionHostLauncher
{
    private readonly FakePipeWorker? _worker;

    public FakeSessionLauncher(string pipeName)
    {
        _worker = FakePipeWorker.ConnectAsync(pipeName, 5000).GetAwaiter().GetResult();
    }

    /// <summary>已连入的假 worker（构造时同步连入，失败即抛）。</summary>
    public FakePipeWorker Worker => _worker!;

    public bool HasExited { get; private set; }

    public int ExitCode { get; private set; } = -1;

    public string StandardErrorTail => string.Empty;

    /// <summary>标记「worker 自己退出了」，用于断言异常退出分支。</summary>
    public void MarkExited(int exitCode = 1)
    {
        HasExited = true;
        ExitCode = exitCode;
    }

    public void Kill()
    {
        HasExited = true;
        _worker?.Close();
    }

    public bool WaitForExit(int milliseconds) => true;

    public void Dispose() => Kill();
}

/// <summary>
/// <see cref="NamedPipeSessionTransport"/> 的测试：只验证「建管道 / 等连入 / 行缓冲 / 超长行 / 关闭」。
/// 全部用唯一管道名（含 Guid），不占端口、不依赖外部进程。
/// </summary>
public sealed class NamedPipeSessionTransportTests
{
    private static string NewPipeName()
        => SessionProtocol.BuildPipeName(Environment.ProcessId, Guid.NewGuid());

    [Fact]
    public async Task WaitForConnectionAsync_TimesOut_AndReleasesPipeName()
    {
        var pipeName = NewPipeName();
        var transport = new NamedPipeSessionTransport(pipeName);
        var stopwatch = Stopwatch.StartNew();

        var ex = await Assert.ThrowsAsync<SessionTransportException>(
            () => transport.WaitForConnectionAsync(300, CancellationToken.None));
        stopwatch.Stop();

        Assert.Equal(SessionErrorCodes.Timeout, ex.ErrorCode);
        Assert.True(stopwatch.Elapsed < TimeSpan.FromSeconds(10), $"超时应立即失败，实际 {stopwatch.Elapsed}。");
        Assert.False(transport.IsConnected);

        // 超时必须把管道句柄放掉：否则同名管道实例还挂着「等连入」，第二次冷启动建不出来
        using var second = new NamedPipeSessionTransport(pipeName);
        var connect = FakePipeWorker.ConnectAsync(pipeName);
        await second.WaitForConnectionAsync(3000, CancellationToken.None);
        using var worker = await connect;
        Assert.True(second.IsConnected);

        transport.Dispose();
        transport.Dispose(); // 幂等
    }

    [Fact]
    public async Task ReadLineAsync_SplitsOnNewline_AndAcceptsCrLf()
    {
        var pipeName = NewPipeName();
        using var transport = new NamedPipeSessionTransport(pipeName);
        var connect = FakePipeWorker.ConnectAsync(pipeName);
        await transport.WaitForConnectionAsync(3000, CancellationToken.None);
        using var worker = await connect;

        await worker.WriteRawAsync("{\"id\":\"a\"}\r\n{\"id\":\"b\"}\n");

        using var cts = new CancellationTokenSource(5000);
        var first = await transport.ReadLineAsync(cts.Token);
        var second = await transport.ReadLineAsync(cts.Token);

        Assert.True(first.Ok);
        Assert.Equal("{\"id\":\"a\"}\r", first.Line);
        Assert.True(second.Ok);
        Assert.Equal("{\"id\":\"b\"}", second.Line);
    }

    [Fact]
    public async Task ReadLineAsync_OversizeLine_ReportsProtocolError_AndKeepsGoing()
    {
        var pipeName = NewPipeName();
        using var transport = new NamedPipeSessionTransport(pipeName);
        var connect = FakePipeWorker.ConnectAsync(pipeName);
        await transport.WaitForConnectionAsync(3000, CancellationToken.None);
        using var worker = await connect;

        var tooLong = "{\"id\":\"" + new string('x', SessionProtocol.MaxLineChars) + "\"}";
        // 65KB 超过管道缓冲：必须与读并行，否则「写完再读」会互相等死
        var writeTask = worker.WriteRawAsync(tooLong + "\n{\"id\":\"after\"}\n");

        using var cts = new CancellationTokenSource(10000);
        var oversize = await transport.ReadLineAsync(cts.Token);
        var next = await transport.ReadLineAsync(cts.Token);
        await writeTask;

        Assert.False(oversize.Ok);
        Assert.False(oversize.Eof);
        Assert.Equal(SessionErrorCodes.LineTooLong, oversize.ErrorCode);
        Assert.Null(oversize.Line);

        // 超长行被整行丢弃后，下一行必须完好（不能把尾巴当新行，也不能卡住）
        Assert.True(next.Ok);
        Assert.Equal("{\"id\":\"after\"}", next.Line);
    }

    [Fact]
    public async Task ReadLineAsync_WorkerDisconnects_ReturnsEof_WithoutPartialLine()
    {
        var pipeName = NewPipeName();
        using var transport = new NamedPipeSessionTransport(pipeName);
        var connect = FakePipeWorker.ConnectAsync(pipeName);
        await transport.WaitForConnectionAsync(3000, CancellationToken.None);
        var worker = await connect;

        await worker.WriteRawAsync("{\"id\":\"half\"}"); // 半行，无 \n
        worker.Close();

        using var cts = new CancellationTokenSource(5000);
        var result = await transport.ReadLineAsync(cts.Token);

        Assert.True(result.Eof);
        Assert.Null(result.Line); // 半行不交给上层
    }

    /// <summary>边界 1：一条正常行被拆成多次写入（多次 Read）时，必须拼回同一行——行缓冲可跨 Read。</summary>
    [Fact]
    public async Task ReadLineAsync_行被拆成多段写入_能拼回整行()
    {
        var pipeName = NewPipeName();
        using var transport = new NamedPipeSessionTransport(pipeName);
        var connect = FakePipeWorker.ConnectAsync(pipeName);
        await transport.WaitForConnectionAsync(3000, CancellationToken.None);
        using var worker = await connect;

        using var cts = new CancellationTokenSource(10000);
        var readTask = transport.ReadLineAsync(cts.Token);

        // 先写半行（不含 \n），留出时间让读侧真的做过一次「读到半行但不成行」的 Read
        await worker.WriteRawAsync("{\"id\":\"spl");
        await Task.Delay(150);
        await worker.WriteRawAsync("it\",\"ok\":true}\n");

        var first = await readTask;

        Assert.True(first.Ok);
        Assert.Equal("{\"id\":\"split\",\"ok\":true}", first.Line);
    }

    /// <summary>
    /// 边界 2：连续两条超长行必须<b>各报一次</b> <c>ELINETOOLONG</c>，且后面的正常行不被吞掉。
    /// 反证点：若「丢弃到下一个 \n」的状态管理写错，第二行会被当成第一行的尾巴直接吞掉（少报一条），
    /// 或者第一行被报两次。
    /// </summary>
    [Fact]
    public async Task ReadLineAsync_连续两条超长行_各报一次错且不吞掉后续正常行()
    {
        var pipeName = NewPipeName();
        using var transport = new NamedPipeSessionTransport(pipeName);
        var connect = FakePipeWorker.ConnectAsync(pipeName);
        await transport.WaitForConnectionAsync(3000, CancellationToken.None);
        using var worker = await connect;

        var tooLong1 = "{\"id\":\"" + new string('x', SessionProtocol.MaxLineChars) + "\"}\n";
        var tooLong2 = "{\"id\":\"" + new string('y', SessionProtocol.MaxLineChars) + "\"}\n";
        // 两条超长行远超 4KB 管道缓冲：必须与读并行写，否则「写完再读」会互相等死
        var writeTask = Task.Run(() => worker.WriteRawAsync(tooLong1 + tooLong2 + "{\"id\":\"after\"}\n"));

        using var cts = new CancellationTokenSource(15000);
        var first = await transport.ReadLineAsync(cts.Token);
        var second = await transport.ReadLineAsync(cts.Token);
        var third = await transport.ReadLineAsync(cts.Token);
        await writeTask;

        Assert.False(first.Ok);
        Assert.Equal(SessionErrorCodes.LineTooLong, first.ErrorCode);
        Assert.False(second.Ok);
        Assert.Equal(SessionErrorCodes.LineTooLong, second.ErrorCode);
        Assert.True(third.Ok);
        Assert.Equal("{\"id\":\"after\"}", third.Line);
    }

    /// <summary>
    /// 边界 3：超长行之后没有 <c>\n</c> 而是直接 EOF——先报一次超长，再报 EOF，
    /// 且丢弃模式下的尾巴绝不能被当成一行交上去。
    /// </summary>
    [Fact]
    public async Task ReadLineAsync_超长行后无换行直接EOF_先报超长再报EOF()
    {
        var pipeName = NewPipeName();
        using var transport = new NamedPipeSessionTransport(pipeName);
        var connect = FakePipeWorker.ConnectAsync(pipeName);
        await transport.WaitForConnectionAsync(3000, CancellationToken.None);
        var worker = await connect;

        // 65KB 无行尾且超过 4KB 管道缓冲：同样必须与读并行写
        var writeTask = Task.Run(() => worker.WriteRawAsync(new string('z', SessionProtocol.MaxLineChars + 64)));

        using var cts = new CancellationTokenSource(10000);
        var oversize = await transport.ReadLineAsync(cts.Token);
        // 继续读既是「等 EOF」，也是替写侧排空管道（不读的话 65KB 永远写不完）
        var afterCloseRead = transport.ReadLineAsync(cts.Token);
        await writeTask;
        worker.Close();

        var afterClose = await afterCloseRead;

        Assert.False(oversize.Ok);
        Assert.False(oversize.Eof);
        Assert.Equal(SessionErrorCodes.LineTooLong, oversize.ErrorCode);
        Assert.True(afterClose.Eof);
        Assert.Null(afterClose.Line);
    }
}
