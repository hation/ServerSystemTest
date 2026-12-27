using System.Buffers.Binary;
using System.Collections.Concurrent;
using System.Globalization;
using System.Net;
using System.Net.Sockets;

namespace AotoDevOpsGui.Core.Nfs;

/// <summary>NFS 服务端配置。</summary>
public sealed class NfsServerOptions
{
    public string RootPath { get; set; } = string.Empty;

    public string ExportName { get; set; } = string.Empty;

    public string BindAddress { get; set; } = "0.0.0.0";

    public string[] AllowedIps { get; set; } = Array.Empty<string>();

    public int NfsPort { get; set; } = 2049;

    public int MountPort { get; set; } = 20048;

    public int RpcbindPort { get; set; } = 111;

    public Action<string>? Log { get; set; }
}

/// <summary>
/// 只读 NFSv3 网络服务端：同时监听 NfsPort / MountPort / RpcbindPort 的 TCP 与 UDP。
/// TCP 使用 record marking（4 字节长度头，最高位为末片标志），每连接独立循环处理多条消息；
/// UDP 为单包请求/应答。RpcbindPort &lt;= 0 时不监听 portmapper。
/// </summary>
public sealed class NfsServer : IAsyncDisposable
{
    private const uint LastFragmentFlag = 0x80000000u;
    private const int MaxRecordSize = 4 * 1024 * 1024;
    private const int UdpBufferSize = 65535;
    private const int MaxUdpReplySize = 60 * 1024;

    private readonly NfsServerOptions _options;
    private readonly object _stateLock = new();
    private readonly List<TcpListener> _tcpListeners = new();
    private readonly List<Socket> _udpSockets = new();
    private readonly List<Task> _loops = new();
    private readonly ConcurrentDictionary<TcpClient, byte> _clients = new();
    private readonly ConcurrentDictionary<Task, byte> _clientTasks = new();

    private IPAddress _bindAddress = IPAddress.Any;
    private HashSet<IPAddress>? _allowedIps;
    private NfsFileHandleStore? _handles;
    private PortmapHandler? _portmap;
    private MountHandler? _mount;
    private Nfs3Handler? _nfs;
    private CancellationTokenSource? _cts;
    private int _started;
    private Task? _stopTask;

    public NfsServer(NfsServerOptions options)
    {
        _options = options ?? throw new ArgumentNullException(nameof(options));
    }

    public async Task StartAsync(CancellationToken ct)
    {
        lock (_stateLock)
        {
            if (_started != 0)
            {
                throw new InvalidOperationException("NFS 服务端已启动。");
            }

            _started = 1;
        }

        try
        {
            ValidateOptions();

            _bindAddress = ParseBindAddress(_options.BindAddress);
            _allowedIps = ParseAllowedIps(_options.AllowedIps);

            var resolver = new NfsPathResolver(_options.RootPath, _options.ExportName);
            _handles = new NfsFileHandleStore();
            _portmap = new PortmapHandler(_options.MountPort, _options.NfsPort);
            _mount = new MountHandler(resolver, _handles, _options.MountPort, _options.NfsPort);
            _nfs = new Nfs3Handler(resolver, _handles, _options.Log);
            _cts = CancellationTokenSource.CreateLinkedTokenSource(ct);

            BindPort(_options.NfsPort);
            BindPort(_options.MountPort);
            if (_options.RpcbindPort > 0)
            {
                BindPort(_options.RpcbindPort);
            }

            var token = _cts.Token;
            foreach (var listener in _tcpListeners)
            {
                var current = listener;
                _loops.Add(Task.Run(() => AcceptTcpLoopAsync(current, token), CancellationToken.None));
            }

            foreach (var socket in _udpSockets)
            {
                var current = socket;
                _loops.Add(Task.Run(() => UdpLoopAsync(current, token), CancellationToken.None));
            }

            await Task.CompletedTask.ConfigureAwait(false);
        }
        catch
        {
            await StopAsync().ConfigureAwait(false);
            throw;
        }
    }

    public Task StopAsync()
    {
        lock (_stateLock)
        {
            _stopTask ??= StopCoreAsync();
            return _stopTask;
        }
    }

    private async Task StopCoreAsync()
    {
        var cts = _cts;
        try
        {
            cts?.Cancel();
        }
        catch (ObjectDisposedException)
        {
            // 已释放则忽略
        }

        foreach (var listener in _tcpListeners)
        {
            try
            {
                listener.Stop();
            }
            catch (SocketException)
            {
                // 忽略关闭异常
            }
            catch (ObjectDisposedException)
            {
                // 忽略关闭异常
            }
        }

        foreach (var socket in _udpSockets)
        {
            try
            {
                socket.Dispose();
            }
            catch (ObjectDisposedException)
            {
                // 忽略关闭异常
            }
        }

        foreach (var client in _clients.Keys)
        {
            try
            {
                client.Close();
            }
            catch (ObjectDisposedException)
            {
                // 忽略关闭异常
            }
            catch (SocketException)
            {
                // 忽略关闭异常
            }
        }

        var pending = new List<Task>(_loops.Count + _clientTasks.Count);
        pending.AddRange(_loops);
        pending.AddRange(_clientTasks.Keys);
        if (pending.Count > 0)
        {
            try
            {
                await Task.WhenAll(pending).WaitAsync(TimeSpan.FromSeconds(5)).ConfigureAwait(false);
            }
            catch (Exception)
            {
                // 停止阶段忽略连接/取消异常，确保后续释放继续执行
            }
        }

        _tcpListeners.Clear();
        _udpSockets.Clear();
        _loops.Clear();
        _clients.Clear();
        _clientTasks.Clear();

        cts?.Dispose();
        _cts = null;

        var nfs = Interlocked.Exchange(ref _nfs, null);
        nfs?.Dispose();
    }

    public async ValueTask DisposeAsync()
    {
        await StopAsync().ConfigureAwait(false);
    }

    // ---------------- 绑定 ----------------

    private void BindPort(int port)
    {
        BindTcp(port);
        BindUdp(port);
    }

    private void BindTcp(int port)
    {
        TcpListener? listener = null;
        try
        {
            listener = new TcpListener(_bindAddress, port);
            listener.Server.ExclusiveAddressUse = true;
            if (_bindAddress.AddressFamily == AddressFamily.InterNetworkV6 && _bindAddress.Equals(IPAddress.IPv6Any))
            {
                listener.Server.DualMode = true;
            }

            listener.Start();
        }
        catch (Exception ex) when (ex is SocketException or ArgumentException or InvalidOperationException)
        {
            try
            {
                listener?.Stop();
            }
            catch
            {
                // 忽略释放异常
            }

            throw new InvalidOperationException($"无法监听 TCP 端口 {port}：{ex.Message}", ex);
        }

        _tcpListeners.Add(listener);
    }

    private void BindUdp(int port)
    {
        var socket = new Socket(_bindAddress.AddressFamily, SocketType.Dgram, ProtocolType.Udp);
        try
        {
            socket.ExclusiveAddressUse = true;
            if (_bindAddress.AddressFamily == AddressFamily.InterNetworkV6 && _bindAddress.Equals(IPAddress.IPv6Any))
            {
                socket.DualMode = true;
            }

            socket.Bind(new IPEndPoint(_bindAddress, port));
        }
        catch (Exception ex) when (ex is SocketException or ArgumentException)
        {
            socket.Dispose();
            throw new InvalidOperationException($"无法监听 UDP 端口 {port}：{ex.Message}", ex);
        }

        _udpSockets.Add(socket);
    }

    // ---------------- TCP ----------------

    private async Task AcceptTcpLoopAsync(TcpListener listener, CancellationToken ct)
    {
        while (!ct.IsCancellationRequested)
        {
            TcpClient client;
            try
            {
                client = await listener.AcceptTcpClientAsync(ct).ConfigureAwait(false);
            }
            catch (OperationCanceledException)
            {
                break;
            }
            catch (ObjectDisposedException)
            {
                break;
            }
            catch (SocketException)
            {
                if (ct.IsCancellationRequested)
                {
                    break;
                }

                continue;
            }
            catch (InvalidOperationException)
            {
                break;
            }

            var remote = client.Client.RemoteEndPoint as IPEndPoint;
            if (!IsAllowed(remote?.Address))
            {
                LogRequest("tcp", FormatPeer(remote), 0, 0, 0, "rejected");
                try
                {
                    client.Close();
                }
                catch
                {
                    // 忽略拒绝连接时的关闭异常
                }

                continue;
            }

            _clients[client] = 0;
            var task = Task.Run(() => HandleTcpClientAsync(client, ct), CancellationToken.None);
            _clientTasks[task] = 0;
            _ = task.ContinueWith(t => _clientTasks.TryRemove(t, out _), CancellationToken.None, TaskContinuationOptions.ExecuteSynchronously, TaskScheduler.Default);
        }
    }

    private async Task HandleTcpClientAsync(TcpClient client, CancellationToken ct)
    {
        try
        {
            using (client)
            {
                client.NoDelay = true;
                var stream = client.GetStream();
                var peer = FormatPeer(client.Client.RemoteEndPoint as IPEndPoint);
                while (!ct.IsCancellationRequested)
                {
                    var message = await ReadRecordMessageAsync(stream, ct).ConfigureAwait(false);
                    if (message is null)
                    {
                        break;
                    }

                    var reply = ProcessMessage(message, "tcp", peer);
                    if (reply is null)
                    {
                        continue;
                    }

                    await WriteRecordMessageAsync(stream, reply, ct).ConfigureAwait(false);
                }
            }
        }
        catch (Exception ex) when (ex is IOException or SocketException or ObjectDisposedException or OperationCanceledException)
        {
            // 连接断开或服务端停止
        }
        finally
        {
            _clients.TryRemove(client, out _);
            try
            {
                client.Close();
            }
            catch
            {
                // 忽略关闭异常
            }
        }
    }

    private static async Task<byte[]?> ReadRecordMessageAsync(Stream stream, CancellationToken ct)
    {
        using var buffer = new MemoryStream();
        var header = new byte[4];
        while (true)
        {
            if (!await TryReadExactAsync(stream, header, ct).ConfigureAwait(false))
            {
                return null;
            }

            var value = BinaryPrimitives.ReadUInt32BigEndian(header);
            var last = (value & LastFragmentFlag) != 0;
            var length = value & ~LastFragmentFlag;
            if (length > MaxRecordSize || (ulong)buffer.Length + length > MaxRecordSize)
            {
                return null;
            }

            var fragment = new byte[length];
            if (length > 0 && !await TryReadExactAsync(stream, fragment, ct).ConfigureAwait(false))
            {
                return null;
            }

            buffer.Write(fragment, 0, fragment.Length);
            if (last)
            {
                return buffer.ToArray();
            }
        }
    }

    private static async Task WriteRecordMessageAsync(Stream stream, byte[] reply, CancellationToken ct)
    {
        var header = new byte[4];
        BinaryPrimitives.WriteUInt32BigEndian(header, LastFragmentFlag | (uint)reply.Length);
        await stream.WriteAsync(header, ct).ConfigureAwait(false);
        if (reply.Length > 0)
        {
            await stream.WriteAsync(reply, ct).ConfigureAwait(false);
        }

        await stream.FlushAsync(ct).ConfigureAwait(false);
    }

    private static async Task<bool> TryReadExactAsync(Stream stream, byte[] buffer, CancellationToken ct)
    {
        var read = 0;
        while (read < buffer.Length)
        {
            var n = await stream.ReadAsync(buffer.AsMemory(read, buffer.Length - read), ct).ConfigureAwait(false);
            if (n == 0)
            {
                return false;
            }

            read += n;
        }

        return true;
    }

    // ---------------- UDP ----------------

    private async Task UdpLoopAsync(Socket socket, CancellationToken ct)
    {
        var buffer = new byte[UdpBufferSize];
        var anyEndPoint = new IPEndPoint(
            socket.AddressFamily == AddressFamily.InterNetworkV6 ? IPAddress.IPv6Any : IPAddress.Any,
            0);

        while (!ct.IsCancellationRequested)
        {
            SocketReceiveFromResult received;
            try
            {
                received = await socket.ReceiveFromAsync(
                    buffer.AsMemory(),
                    SocketFlags.None,
                    anyEndPoint,
                    ct).ConfigureAwait(false);
            }
            catch (OperationCanceledException)
            {
                break;
            }
            catch (ObjectDisposedException)
            {
                break;
            }
            catch (SocketException)
            {
                if (ct.IsCancellationRequested)
                {
                    break;
                }

                continue;
            }

            var remote = received.RemoteEndPoint as IPEndPoint;
            if (!IsAllowed(remote?.Address))
            {
                LogRequest("udp", FormatPeer(remote), 0, 0, 0, "rejected");
                continue;
            }

            var message = buffer.AsSpan(0, received.ReceivedBytes).ToArray();
            var reply = ProcessMessage(message, "udp", FormatPeer(remote), MaxUdpReplySize);
            if (reply is null)
            {
                continue;
            }

            try
            {
                await socket.SendToAsync(
                    reply.AsMemory(),
                    SocketFlags.None,
                    received.RemoteEndPoint,
                    ct).ConfigureAwait(false);
            }
            catch (OperationCanceledException)
            {
                break;
            }
            catch (ObjectDisposedException)
            {
                break;
            }
            catch (SocketException)
            {
                // 单个应答发送失败不影响后续请求
            }
        }
    }

    // ---------------- RPC 分发与日志 ----------------

    private byte[]? ProcessMessage(byte[] message, string proto, string peer, int maxReplyLength = 0)
    {
        if (!RpcCall.TryParseCall(message, out var call, out _) || call is null)
        {
            LogRequest(proto, peer, 0, 0, 0, "dropped");
            return null;
        }

        byte[] reply;
        try
        {
            reply = Dispatch(call);
        }
        catch (Exception)
        {
            LogRequest(proto, peer, call.Program, call.Version, call.Procedure, "error");
            return null;
        }

        if (maxReplyLength > 0 && reply.Length > maxReplyLength)
        {
            LogRequest(proto, peer, call.Program, call.Version, call.Procedure, "too_large");
            return null;
        }

        LogRequest(proto, peer, call.Program, call.Version, call.Procedure, DescribeStatus(call, reply));
        return reply;
    }

    private byte[] Dispatch(RpcCall call)
    {
        switch (call.Program)
        {
            case NfsProtocol.RpcProgramPortmap:
                if (_options.RpcbindPort <= 0)
                {
                    return RpcMessage.BuildProgUnavailable(call.Xid);
                }

                return _portmap!.Handle(call);
            case NfsProtocol.RpcProgramMount:
                return _mount!.Handle(call);
            case NfsProtocol.RpcProgramNfs:
                return _nfs!.Handle(call);
            default:
                return RpcMessage.BuildProgUnavailable(call.Xid);
        }
    }

    private static string DescribeStatus(RpcCall call, byte[] reply)
    {
        if (reply.Length < 24)
        {
            return "invalid_reply";
        }

        var acceptStat = BinaryPrimitives.ReadUInt32BigEndian(reply.AsSpan(20, 4));
        if (acceptStat != 0)
        {
            return acceptStat switch
            {
                1 => "prog_unavailable",
                2 => "prog_mismatch",
                3 => "proc_unavailable",
                _ => $"rpc_accept={acceptStat}",
            };
        }

        if (reply.Length <= 24)
        {
            return "ok";
        }

        var first = BinaryPrimitives.ReadUInt32BigEndian(reply.AsSpan(24, 4));
        if (call.Program == NfsProtocol.RpcProgramPortmap)
        {
            return call.Procedure == 3 ? $"port={first}" : "ok";
        }

        return first == 0 ? "ok" : $"status={first}";
    }

    private void LogRequest(string proto, string peer, uint program, uint version, uint procedure, string status)
    {
        var log = _options.Log;
        if (log is null)
        {
            return;
        }

        var line = $"{DateTime.Now.ToString("HH:mm:ss.fff", CultureInfo.InvariantCulture)} {proto} {peer} prog={program} ver={version} proc={procedure} -> {status}";
        try
        {
            log(line);
        }
        catch
        {
            // 日志回调异常不影响服务
        }
    }

    private static string FormatPeer(IPEndPoint? endpoint)
    {
        return endpoint is null ? "unknown" : endpoint.ToString();
    }

    // ---------------- 配置校验 ----------------

    private void ValidateOptions()
    {
        if (string.IsNullOrWhiteSpace(_options.RootPath))
        {
            throw new ArgumentException("导出根目录不能为空。", nameof(_options));
        }

        if (!Directory.Exists(_options.RootPath))
        {
            throw new ArgumentException($"导出根目录不存在：{_options.RootPath}", nameof(_options));
        }

        if (string.IsNullOrWhiteSpace(_options.ExportName))
        {
            throw new ArgumentException("导出名不能为空。", nameof(_options));
        }

        ValidatePort(_options.NfsPort, nameof(_options.NfsPort), allowZero: false);
        ValidatePort(_options.MountPort, nameof(_options.MountPort), allowZero: false);
        ValidatePort(_options.RpcbindPort, nameof(_options.RpcbindPort), allowZero: true);
    }

    private static void ValidatePort(int port, string name, bool allowZero)
    {
        if (allowZero ? port > 65535 : port <= 0 || port > 65535)
        {
            throw new ArgumentOutOfRangeException(name, port, $"{name} 端口非法：{port}（范围 {(allowZero ? "0" : "1")}–65535）。");
        }
    }

    private static IPAddress ParseBindAddress(string? value)
    {
        if (string.IsNullOrWhiteSpace(value) || value.Trim() == "*")
        {
            return IPAddress.Any;
        }

        var text = value.Trim();
        if (string.Equals(text, "localhost", StringComparison.OrdinalIgnoreCase))
        {
            return IPAddress.Loopback;
        }

        if (IPAddress.TryParse(text, out var address))
        {
            return address;
        }

        throw new ArgumentException($"绑定地址非法：{value}");
    }

    private static HashSet<IPAddress> ParseAllowedIps(string[]? allowedIps)
    {
        var result = new HashSet<IPAddress>();
        if (allowedIps is null)
        {
            return result;
        }

        foreach (var raw in allowedIps)
        {
            if (string.IsNullOrWhiteSpace(raw))
            {
                continue;
            }

            if (!IPAddress.TryParse(raw.Trim(), out var address))
            {
                throw new ArgumentException($"允许来源 IP 非法：{raw}");
            }

            result.Add(NormalizeAddress(address));
        }

        return result;
    }

    private bool IsAllowed(IPAddress? address)
    {
        if (_allowedIps is null || _allowedIps.Count == 0)
        {
            return true;
        }

        if (address is null)
        {
            return false;
        }

        return _allowedIps.Contains(NormalizeAddress(address));
    }

    private static IPAddress NormalizeAddress(IPAddress address)
        => address.IsIPv4MappedToIPv6 ? address.MapToIPv4() : address;
}
