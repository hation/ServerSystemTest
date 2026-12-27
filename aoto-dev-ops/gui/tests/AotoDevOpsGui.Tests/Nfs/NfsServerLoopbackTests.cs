using System.Buffers.Binary;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using AotoDevOpsGui.Core.Nfs;

namespace AotoDevOpsGui.Tests.Nfs;

/// <summary>测试用高端口分配器：从 21049 起探测 TCP+UDP 同时空闲的端口。</summary>
internal static class LoopbackPortAllocator
{
    private static readonly object Gate = new();
    private static int _nextPort = 21049;

    public static int AllocatePort()
    {
        lock (Gate)
        {
            for (var attempt = 0; attempt < 500; attempt++)
            {
                var port = _nextPort++;
                if (port > 60000)
                {
                    _nextPort = 21049;
                    port = _nextPort++;
                }

                if (IsPortFreeCore(port))
                {
                    return port;
                }
            }
        }

        throw new InvalidOperationException("无法分配空闲测试端口。");
    }

    public static bool IsPortFree(int port)
    {
        lock (Gate)
        {
            return IsPortFreeCore(port);
        }
    }

    public static bool IsTcpPortFree(int port)
    {
        lock (Gate)
        {
            TcpListener? tcp = null;
            try
            {
                tcp = new TcpListener(IPAddress.Loopback, port);
                tcp.Server.ExclusiveAddressUse = true;
                tcp.Start();
                return true;
            }
            catch (SocketException)
            {
                return false;
            }
            catch (InvalidOperationException)
            {
                return false;
            }
            finally
            {
                try
                {
                    tcp?.Stop();
                }
                catch
                {
                    // 忽略释放异常
                }
            }
        }
    }

    private static bool IsPortFreeCore(int port)
    {
        TcpListener? tcp = null;
        try
        {
            tcp = new TcpListener(IPAddress.Loopback, port);
            tcp.Server.ExclusiveAddressUse = true;
            tcp.Start();
            using var udp = new Socket(AddressFamily.InterNetwork, SocketType.Dgram, ProtocolType.Udp);
            udp.ExclusiveAddressUse = true;
            udp.Bind(new IPEndPoint(IPAddress.Loopback, port));
            return true;
        }
        catch (SocketException)
        {
            return false;
        }
        catch (InvalidOperationException)
        {
            return false;
        }
        finally
        {
            try
            {
                tcp?.Stop();
            }
            catch
            {
                // 忽略释放异常
            }
        }
    }
}

internal sealed record LoopbackRpcReply(uint Xid, uint AcceptStat, byte[] Results);

/// <summary>自写最小 ONC RPC 客户端（TCP record marking / UDP 单包），不依赖任何第三方 NFS 客户端。</summary>
internal static class LoopbackRpc
{
    public static byte[] BuildCall(uint xid, uint program, uint version, uint procedure, byte[]? args = null)
    {
        var writer = new XdrWriter();
        writer.WriteUInt(xid);
        writer.WriteUInt(0); // CALL
        writer.WriteUInt(2); // rpcvers
        writer.WriteUInt(program);
        writer.WriteUInt(version);
        writer.WriteUInt(procedure);
        writer.WriteUInt(0); // cred AUTH_NONE
        writer.WriteUInt(0); // cred length
        writer.WriteUInt(0); // verf AUTH_NONE
        writer.WriteUInt(0); // verf length
        if (args is { Length: > 0 })
        {
            writer.WriteFixedOpaque(args);
        }

        return writer.ToArray();
    }

    public static async Task WriteRecordAsync(Stream stream, byte[] message, CancellationToken ct = default)
    {
        var header = new byte[4];
        BinaryPrimitives.WriteUInt32BigEndian(header, 0x80000000u | (uint)message.Length);
        await stream.WriteAsync(header, ct);
        await stream.WriteAsync(message, ct);
        await stream.FlushAsync(ct);
    }

    public static async Task WriteFragmentedRecordAsync(Stream stream, byte[] message, int fragmentSize, CancellationToken ct = default)
    {
        var offset = 0;
        while (offset < message.Length)
        {
            var length = Math.Min(fragmentSize, message.Length - offset);
            var last = offset + length >= message.Length;
            var header = new byte[4];
            BinaryPrimitives.WriteUInt32BigEndian(header, (last ? 0x80000000u : 0u) | (uint)length);
            await stream.WriteAsync(header, ct);
            await stream.WriteAsync(message.AsMemory(offset, length), ct);
            offset += length;
        }

        await stream.FlushAsync(ct);
    }

    public static async Task<byte[]> ReadRecordAsync(Stream stream, CancellationToken ct = default)
    {
        using var buffer = new MemoryStream();
        var header = new byte[4];
        while (true)
        {
            await ReadExactAsync(stream, header, ct);
            var value = BinaryPrimitives.ReadUInt32BigEndian(header);
            var last = (value & 0x80000000u) != 0;
            var length = (int)(value & 0x7FFFFFFFu);
            var fragment = new byte[length];
            await ReadExactAsync(stream, fragment, ct);
            buffer.Write(fragment);
            if (last)
            {
                break;
            }
        }

        return buffer.ToArray();
    }

    public static LoopbackRpcReply ParseReply(byte[] reply, uint expectedXid)
    {
        Assert.True(reply.Length >= 24, $"RPC 回复过短：{reply.Length}");
        Assert.Equal(expectedXid, ReadUInt(reply, 0));
        Assert.Equal(1u, ReadUInt(reply, 4));  // REPLY
        Assert.Equal(0u, ReadUInt(reply, 8));  // MSG_ACCEPTED
        Assert.Equal(0u, ReadUInt(reply, 12)); // verf AUTH_NONE
        Assert.Equal(0u, ReadUInt(reply, 16)); // verf length
        return new LoopbackRpcReply(expectedXid, ReadUInt(reply, 20), reply[24..]);
    }

    public static byte[] HandleArgs(byte[] handle) => new XdrWriter().WriteOpaque(handle).ToArray();

    public static byte[] ReadArgs(byte[] handle, ulong offset, uint count)
        => new XdrWriter().WriteOpaque(handle).WriteULong(offset).WriteUInt(count).ToArray();

    public static byte[] ReaddirArgs(byte[] handle, ulong cookie, uint count)
        => new XdrWriter()
            .WriteOpaque(handle)
            .WriteULong(cookie)
            .WriteFixedOpaque(new byte[8])
            .WriteUInt(count)
            .ToArray();

    private static async Task ReadExactAsync(Stream stream, byte[] buffer, CancellationToken ct)
    {
        var read = 0;
        while (read < buffer.Length)
        {
            var n = await stream.ReadAsync(buffer.AsMemory(read, buffer.Length - read), ct);
            if (n == 0)
            {
                throw new EndOfStreamException("连接已被服务端关闭。");
            }

            read += n;
        }
    }

    private static uint ReadUInt(byte[] bytes, int offset)
    {
        return ((uint)bytes[offset] << 24)
            | ((uint)bytes[offset + 1] << 16)
            | ((uint)bytes[offset + 2] << 8)
            | bytes[offset + 3];
    }
}

internal sealed class LoopbackTcpClient : IDisposable
{
    private readonly TcpClient _client;
    private readonly NetworkStream _stream;
    private uint _xid;

    public LoopbackTcpClient(int port)
    {
        _client = new TcpClient();
        _client.Connect(IPAddress.Loopback, port);
        _client.NoDelay = true;
        _stream = _client.GetStream();
    }

    public async Task<LoopbackRpcReply> CallAsync(
        uint program,
        uint version,
        uint procedure,
        byte[]? args = null,
        CancellationToken ct = default)
    {
        var xid = ++_xid;
        var message = LoopbackRpc.BuildCall(xid, program, version, procedure, args);
        await LoopbackRpc.WriteRecordAsync(_stream, message, ct);
        var reply = await LoopbackRpc.ReadRecordAsync(_stream, ct);
        return LoopbackRpc.ParseReply(reply, xid);
    }

    public async Task<LoopbackRpcReply> CallFragmentedAsync(
        uint program,
        uint version,
        uint procedure,
        byte[]? args,
        int fragmentSize,
        CancellationToken ct = default)
    {
        var xid = ++_xid;
        var message = LoopbackRpc.BuildCall(xid, program, version, procedure, args);
        await LoopbackRpc.WriteFragmentedRecordAsync(_stream, message, fragmentSize, ct);
        var reply = await LoopbackRpc.ReadRecordAsync(_stream, ct);
        return LoopbackRpc.ParseReply(reply, xid);
    }

    public Task SendRawAsync(byte[] message, CancellationToken ct = default)
        => LoopbackRpc.WriteRecordAsync(_stream, message, ct);

    public void Dispose()
    {
        _stream.Dispose();
        _client.Dispose();
    }
}

public sealed class NfsServerLoopbackTests : IAsyncLifetime
{
    private const string ExportName = "osdeploy";

    private readonly string _root;
    private readonly byte[] _sampleIso;
    private readonly List<NfsServer> _servers = new();

    public NfsServerLoopbackTests()
    {
        _root = Path.Combine(Path.GetTempPath(), "aoto-nfs-loopback-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(_root);
        Directory.CreateDirectory(Path.Combine(_root, "sub"));
        _sampleIso = MakeBytes(128 * 1024, 251);
        File.WriteAllBytes(Path.Combine(_root, "sample.iso"), _sampleIso);
        File.WriteAllBytes(Path.Combine(_root, "sub", "answer.img"), MakeBytes(4096, 17));
        File.WriteAllBytes(Path.Combine(_root, "udp-big.bin"), MakeBytes(256 * 1024, 199));
    }

    public Task InitializeAsync() => Task.CompletedTask;

    public async Task DisposeAsync()
    {
        foreach (var server in _servers)
        {
            try
            {
                await server.DisposeAsync();
            }
            catch
            {
                // 忽略释放异常
            }
        }

        try
        {
            Directory.Delete(_root, recursive: true);
        }
        catch
        {
            // 临时目录清理失败不影响测试结果
        }
    }

    [Fact]
    public async Task Tcp_EndToEnd_PortmapMountNfsReadAndReaddir()
    {
        var (_, nfsPort, mountPort, rpcbindPort, logs) = await StartServerAsync();
        using var rpcbind = new LoopbackTcpClient(rpcbindPort);
        using var mount = new LoopbackTcpClient(mountPort);
        using var nfs = new LoopbackTcpClient(nfsPort);

        // portmap GETPORT：MOUNT v3 TCP -> mountPort
        var getMount = await rpcbind.CallAsync(
            NfsProtocol.RpcProgramPortmap,
            2,
            3,
            new XdrWriter()
                .WriteUInt(NfsProtocol.RpcProgramMount)
                .WriteUInt(3)
                .WriteUInt(6)
                .WriteUInt(0)
                .ToArray());
        Assert.Equal(0u, getMount.AcceptStat);
        Assert.Equal((uint)mountPort, ReadFirstUInt(getMount.Results));

        // portmap GETPORT：NFS v3 TCP -> nfsPort
        var getNfs = await rpcbind.CallAsync(
            NfsProtocol.RpcProgramPortmap,
            2,
            3,
            new XdrWriter()
                .WriteUInt(NfsProtocol.RpcProgramNfs)
                .WriteUInt(3)
                .WriteUInt(6)
                .WriteUInt(0)
                .ToArray());
        Assert.Equal(0u, getNfs.AcceptStat);
        Assert.Equal((uint)nfsPort, ReadFirstUInt(getNfs.Results));

        var portmapNull = await rpcbind.CallAsync(NfsProtocol.RpcProgramPortmap, 2, 0);
        Assert.Equal(0u, portmapNull.AcceptStat);
        Assert.Empty(portmapNull.Results);

        var portmapDump = await rpcbind.CallAsync(NfsProtocol.RpcProgramPortmap, 2, 4);
        Assert.Equal(0u, portmapDump.AcceptStat);
        Assert.Equal(new byte[] { 0, 0, 0, 0 }, portmapDump.Results);

        // MOUNT NULL
        var mountNull = await mount.CallAsync(NfsProtocol.RpcProgramMount, 3, 0);
        Assert.Equal(0u, mountNull.AcceptStat);
        Assert.Empty(mountNull.Results);

        // MOUNT MNT /osdeploy
        var mnt = await mount.CallAsync(
            NfsProtocol.RpcProgramMount,
            3,
            1,
            new XdrWriter().WriteString("/" + ExportName).ToArray());
        Assert.Equal(0u, mnt.AcceptStat);
        var mntReply = ParseMntReply(mnt.Results);
        Assert.Equal(NfsProtocol.Mount3Ok, mntReply.Status);
        var rootHandle = mntReply.Handle;
        Assert.Equal(32, rootHandle.Length);
        Assert.Equal(new[] { 0, 1 }, mntReply.Flavors);

        // NFS NULL
        var nfsNull = await nfs.CallAsync(NfsProtocol.RpcProgramNfs, 3, 0);
        Assert.Equal(0u, nfsNull.AcceptStat);
        Assert.Empty(nfsNull.Results);

        // NFS GETATTR 根目录
        var rootAttrReply = await nfs.CallAsync(
            NfsProtocol.RpcProgramNfs,
            3,
            1,
            LoopbackRpc.HandleArgs(rootHandle));
        Assert.Equal(0u, rootAttrReply.AcceptStat);
        var rootAttr = ParseAttrReply(rootAttrReply.Results);
        Assert.Equal(NfsProtocol.FtypeDir, rootAttr.Type);

        // NFS LOOKUP sample.iso
        var lookupReply = await nfs.CallAsync(
            NfsProtocol.RpcProgramNfs,
            3,
            3,
            new XdrWriter().WriteOpaque(rootHandle).WriteString("sample.iso").ToArray());
        Assert.Equal(0u, lookupReply.AcceptStat);
        var lookup = ParseLookupReply(lookupReply.Results);
        Assert.Equal(NfsProtocol.Nfs3Ok, lookup.Status);
        var fileHandle = lookup.Handle;
        Assert.Equal(32, fileHandle.Length);

        // NFS GETATTR 文件
        var fileAttrReply = await nfs.CallAsync(
            NfsProtocol.RpcProgramNfs,
            3,
            1,
            LoopbackRpc.HandleArgs(fileHandle));
        Assert.Equal(0u, fileAttrReply.AcceptStat);
        var fileAttr = ParseAttrReply(fileAttrReply.Results);
        Assert.Equal(NfsProtocol.FtypeReg, fileAttr.Type);
        Assert.Equal((ulong)_sampleIso.Length, fileAttr.Size);

        // NFS READ 分块读完整 128KB 文件，逐字节一致
        using var collected = new MemoryStream();
        ulong offset = 0;
        while (true)
        {
            var readReply = await nfs.CallAsync(
                NfsProtocol.RpcProgramNfs,
                3,
                6,
                LoopbackRpc.ReadArgs(fileHandle, offset, 32 * 1024));
            Assert.Equal(0u, readReply.AcceptStat);
            var read = ParseReadReply(readReply.Results);
            Assert.Equal(NfsProtocol.Nfs3Ok, read.Status);
            var data = read.Data;

            collected.Write(data);
            offset += (ulong)data.Length;
            if (read.Eof)
            {
                break;
            }

            Assert.True(data.Length > 0, "未到 EOF 却返回空数据，可能陷入死循环。");
        }

        Assert.Equal((ulong)_sampleIso.Length, offset);
        Assert.Equal(_sampleIso, collected.ToArray());

        // NFS READDIR 根目录
        var readdirReply = await nfs.CallAsync(
            NfsProtocol.RpcProgramNfs,
            3,
            16,
            LoopbackRpc.ReaddirArgs(rootHandle, 0, 8192));
        Assert.Equal(0u, readdirReply.AcceptStat);
        var names = ParseReaddirNames(readdirReply.Results);

        Assert.Contains("sample.iso", names);
        Assert.Contains("sub", names);

        // 日志行格式与关键内容
        var snapshot = Snapshot(logs);
        Assert.NotEmpty(snapshot);
        var pattern = new Regex(@"^\d{2}:\d{2}:\d{2}\.\d{3} (tcp|udp) \S+ prog=\d+ ver=\d+ proc=\d+ -> .+$");
        Assert.All(snapshot, line => Assert.Matches(pattern, line));
        Assert.Contains(snapshot, line => line.Contains("prog=100000") && line.Contains("proc=3") && line.Contains($"-> port={mountPort}"));
        Assert.Contains(snapshot, line => line.Contains("prog=100000") && line.Contains("proc=3") && line.Contains($"-> port={nfsPort}"));
        Assert.Contains(snapshot, line => line.Contains("prog=100005") && line.Contains("proc=1") && line.EndsWith("-> ok", StringComparison.Ordinal));
        Assert.Contains(snapshot, line => line.Contains("prog=100003") && line.Contains("proc=6") && line.EndsWith("-> ok", StringComparison.Ordinal));
    }

    [Fact]
    public async Task Udp_Null_ReturnsResponse()
    {
        var (_, nfsPort, _, rpcbindPort, _) = await StartServerAsync();
        using var udp = new Socket(AddressFamily.InterNetwork, SocketType.Dgram, ProtocolType.Udp);
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(5));

        // NFS NULL over UDP
        var call = LoopbackRpc.BuildCall(0xABC001, NfsProtocol.RpcProgramNfs, 3, 0);
        await udp.SendToAsync(call, SocketFlags.None, new IPEndPoint(IPAddress.Loopback, nfsPort), cts.Token);
        var buffer = new byte[65535];
        var result = await udp.ReceiveFromAsync(
            buffer,
            SocketFlags.None,
            new IPEndPoint(IPAddress.Any, 0),
            cts.Token);
        var parsed = LoopbackRpc.ParseReply(buffer.AsSpan(0, result.ReceivedBytes).ToArray(), 0xABC001);
        Assert.Equal(0u, parsed.AcceptStat);
        Assert.Empty(parsed.Results);

        // portmap GETPORT over UDP -> nfsPort
        var getPortCall = LoopbackRpc.BuildCall(
            0xABC002,
            NfsProtocol.RpcProgramPortmap,
            2,
            3,
            new XdrWriter()
                .WriteUInt(NfsProtocol.RpcProgramNfs)
                .WriteUInt(3)
                .WriteUInt(17)
                .WriteUInt(0)
                .ToArray());
        await udp.SendToAsync(getPortCall, SocketFlags.None, new IPEndPoint(IPAddress.Loopback, rpcbindPort), cts.Token);
        var result2 = await udp.ReceiveFromAsync(
            buffer,
            SocketFlags.None,
            new IPEndPoint(IPAddress.Any, 0),
            cts.Token);
        var parsed2 = LoopbackRpc.ParseReply(buffer.AsSpan(0, result2.ReceivedBytes).ToArray(), 0xABC002);
        Assert.Equal(0u, parsed2.AcceptStat);
        Assert.Equal((uint)nfsPort, ReadFirstUInt(parsed2.Results));
    }

    [Fact]
    public async Task Mount_OutOfBounds_ReturnsNonZeroStatus()
    {
        var (_, _, mountPort, _, _) = await StartServerAsync();
        using var mount = new LoopbackTcpClient(mountPort);

        foreach (var path in new[] { "/../", "/osdeploy/../secret", "/etc/passwd", "/osdeploy/../../windows" })
        {
            var reply = await mount.CallAsync(
                NfsProtocol.RpcProgramMount,
                3,
                1,
                new XdrWriter().WriteString(path).ToArray());
            Assert.Equal(0u, reply.AcceptStat);
            var status = ReadFirstUInt(reply.Results);
            Assert.NotEqual(NfsProtocol.Mount3Ok, status);
            Assert.Equal(NfsProtocol.Mount3ErrAcces, status);
        }

        // 导出根下文件路径仍可挂载
        var fileMnt = await mount.CallAsync(
            NfsProtocol.RpcProgramMount,
            3,
            1,
            new XdrWriter().WriteString("/osdeploy/sample.iso").ToArray());
        Assert.Equal(NfsProtocol.Mount3Ok, ReadFirstUInt(fileMnt.Results));
    }

    [Fact]
    public async Task RpcbindPortZero_DoesNotBindPortmapper()
    {
        // 先尝试独占 111（TCP+UDP）：若成功，RpcbindPort=0 的服务端能启动即证明未尝试绑定 111
        TcpListener? tcpHolder = null;
        Socket? udpHolder = null;
        try
        {
            try
            {
                var tcp = new TcpListener(IPAddress.Loopback, 111);
                tcp.Server.ExclusiveAddressUse = true;
                tcp.Start();
                tcpHolder = tcp;

                var udp = new Socket(AddressFamily.InterNetwork, SocketType.Dgram, ProtocolType.Udp);
                udp.ExclusiveAddressUse = true;
                udp.Bind(new IPEndPoint(IPAddress.Loopback, 111));
                udpHolder = udp;
            }
            catch (Exception ex) when (ex is SocketException or InvalidOperationException)
            {
                // 本机 111 已被其它进程占用，无法用占位证明；继续验证服务端不依赖 111 启动
                try
                {
                    tcpHolder?.Stop();
                }
                catch
                {
                    // 忽略
                }

                tcpHolder = null;
                udpHolder?.Dispose();
                udpHolder = null;
            }

            var (_, nfsPort, _, _, logs) = await StartServerAsync(disableRpcbind: true);
            using var nfs = new LoopbackTcpClient(nfsPort);
            var nullReply = await nfs.CallAsync(NfsProtocol.RpcProgramNfs, 3, 0);
            Assert.Equal(0u, nullReply.AcceptStat);
            Assert.Empty(nullReply.Results);

            // portmapper 未启用时，portmap 程序应返回 PROG_UNAVAILABLE
            var portmapReply = await nfs.CallAsync(NfsProtocol.RpcProgramPortmap, 2, 0);
            Assert.Equal(1u, portmapReply.AcceptStat);

            // 未向 111 发起任何请求日志（也未监听 111）
            Assert.DoesNotContain(Snapshot(logs), line => line.Contains("prog=100000") && line.EndsWith("-> ok", StringComparison.Ordinal));
        }
        finally
        {
            try
            {
                tcpHolder?.Stop();
            }
            catch
            {
                // 忽略
            }

            try
            {
                udpHolder?.Dispose();
            }
            catch
            {
                // 忽略
            }
        }
    }

    [Fact]
    public async Task TcpPortConflict_ThrowsWithPortNumber_AndReleasesOtherPorts()
    {
        var nfsPort = LoopbackPortAllocator.AllocatePort();
        var mountPort = LoopbackPortAllocator.AllocatePort();
        var rpcbindPort = LoopbackPortAllocator.AllocatePort();
        var blocker = new TcpListener(IPAddress.Loopback, mountPort);
        blocker.Server.ExclusiveAddressUse = true;
        blocker.Start();
        try
        {
            var server = new NfsServer(new NfsServerOptions
            {
                RootPath = _root,
                ExportName = ExportName,
                BindAddress = "127.0.0.1",
                NfsPort = nfsPort,
                MountPort = mountPort,
                RpcbindPort = rpcbindPort,
            });

            var ex = await Assert.ThrowsAsync<InvalidOperationException>(() => server.StartAsync(CancellationToken.None));
            Assert.Contains(mountPort.ToString(), ex.Message);
            await server.DisposeAsync();

            Assert.True(LoopbackPortAllocator.IsPortFree(nfsPort), "绑定失败后应释放已监听的 NFS 端口。");
            Assert.True(LoopbackPortAllocator.IsPortFree(rpcbindPort), "绑定失败后应释放已监听的 rpcbind 端口。");
        }
        finally
        {
            blocker.Stop();
        }
    }

    [Fact]
    public async Task UdpPortConflict_ThrowsWithPortNumber_AndReleasesTcpPort()
    {
        var nfsPort = LoopbackPortAllocator.AllocatePort();
        var mountPort = LoopbackPortAllocator.AllocatePort();
        var blocker = new Socket(AddressFamily.InterNetwork, SocketType.Dgram, ProtocolType.Udp);
        blocker.ExclusiveAddressUse = true;
        blocker.Bind(new IPEndPoint(IPAddress.Loopback, nfsPort));
        try
        {
            var server = new NfsServer(new NfsServerOptions
            {
                RootPath = _root,
                ExportName = ExportName,
                BindAddress = "127.0.0.1",
                NfsPort = nfsPort,
                MountPort = mountPort,
                RpcbindPort = 0,
            });

            var ex = await Assert.ThrowsAsync<InvalidOperationException>(() => server.StartAsync(CancellationToken.None));
            Assert.Contains(nfsPort.ToString(), ex.Message);
            await server.DisposeAsync();

            Assert.True(LoopbackPortAllocator.IsTcpPortFree(nfsPort), "UDP 绑定失败后应释放已绑定的 TCP 端口。");
            Assert.True(LoopbackPortAllocator.IsPortFree(mountPort), "UDP 绑定失败后不应残留其它端口。");
        }
        finally
        {
            blocker.Dispose();
        }
    }

    [Fact]
    public async Task AllowedIps_RejectsUnlistedSource_AndAcceptsListed()
    {
        // 不在列表内：TCP 关闭连接、UDP 忽略，并记录 rejected 日志
        var (_, rejectedPort, _, _, rejectedLogs) = await StartServerAsync(allowedIps: new[] { "10.255.255.1" });
        Assert.Null(await TryTcpNullAsync(rejectedPort));
        Assert.False(await UdpReceivesAsync(rejectedPort, 0xAC01));

        var rejectedSnapshot = await WaitForLogAsync(
            rejectedLogs,
            lines => lines.Count(l => l.EndsWith("-> rejected", StringComparison.Ordinal)) >= 2);
        var rejectedLines = rejectedSnapshot
            .Where(l => l.EndsWith("-> rejected", StringComparison.Ordinal))
            .ToList();
        Assert.True(rejectedLines.Count >= 2, "TCP 与 UDP 拒绝来源均应产生 rejected 日志。");
        Assert.Contains(rejectedLines, l => l.Contains(" tcp ") && l.Contains("prog=0 ver=0 proc=0 -> rejected"));
        Assert.Contains(rejectedLines, l => l.Contains(" udp ") && l.Contains("prog=0 ver=0 proc=0 -> rejected"));
        var pattern = new Regex(@"^\d{2}:\d{2}:\d{2}\.\d{3} (tcp|udp) \S+ prog=\d+ ver=\d+ proc=\d+ -> rejected$");
        Assert.All(rejectedLines, line => Assert.Matches(pattern, line));

        // 在列表内：TCP 与 UDP 均正常响应
        var (_, allowedPort, _, _, _) = await StartServerAsync(allowedIps: new[] { "127.0.0.1" });
        var tcpReply = await TryTcpNullAsync(allowedPort);
        Assert.NotNull(tcpReply);
        Assert.Equal(0u, tcpReply!.AcceptStat);
        Assert.True(await UdpReceivesAsync(allowedPort, 0xAC02));
    }

    [Fact]
    public async Task Tcp_FragmentedRecordMarking_ReassemblesMultipleFragments()
    {
        var (_, nfsPort, mountPort, _, logs) = await StartServerAsync();
        using var nfs = new LoopbackTcpClient(nfsPort);

        // NFS NULL（40 字节）按 8 字节拆成 5 片（前 4 片 last=0，末片 last=1）
        var nullReply = await nfs.CallFragmentedAsync(NfsProtocol.RpcProgramNfs, 3, 0, null, 8);
        Assert.Equal(0u, nullReply.AcceptStat);
        Assert.Empty(nullReply.Results);

        // 带参数请求跨多片重组：MOUNT MNT /osdeploy 按 6 字节分片
        using var mount = new LoopbackTcpClient(mountPort);
        var mntReply = await mount.CallFragmentedAsync(
            NfsProtocol.RpcProgramMount,
            3,
            1,
            new XdrWriter().WriteString("/" + ExportName).ToArray(),
            6);
        Assert.Equal(0u, mntReply.AcceptStat);
        var parsed = ParseMntReply(mntReply.Results);
        Assert.Equal(NfsProtocol.Mount3Ok, parsed.Status);
        Assert.Equal(32, parsed.Handle.Length);

        // 同一连接后续普通请求仍正常
        var followUp = await nfs.CallAsync(NfsProtocol.RpcProgramNfs, 3, 0);
        Assert.Equal(0u, followUp.AcceptStat);
        Assert.Contains(
            Snapshot(logs),
            l => l.Contains("prog=100003") && l.Contains("proc=0") && l.EndsWith("-> ok", StringComparison.Ordinal));
        Assert.Contains(
            Snapshot(logs),
            l => l.Contains("prog=100005") && l.Contains("proc=1") && l.EndsWith("-> ok", StringComparison.Ordinal));
    }

    [Fact]
    public async Task Udp_LargeReply_IsSkippedAndServerStaysHealthy()
    {
        var (_, nfsPort, mountPort, _, logs) = await StartServerAsync(disableRpcbind: true);
        byte[] fileHandle;
        using (var mount = new LoopbackTcpClient(mountPort))
        {
            var mnt = await mount.CallAsync(
                NfsProtocol.RpcProgramMount,
                3,
                1,
                new XdrWriter().WriteString("/" + ExportName + "/udp-big.bin").ToArray());
            Assert.Equal(0u, mnt.AcceptStat);
            var parsed = ParseMntReply(mnt.Results);
            Assert.Equal(NfsProtocol.Mount3Ok, parsed.Status);
            fileHandle = parsed.Handle;
        }

        using var udp = new Socket(AddressFamily.InterNetwork, SocketType.Dgram, ProtocolType.Udp);
        var endpoint = new IPEndPoint(IPAddress.Loopback, nfsPort);

        // 64KB READ 的 UDP 应答超过 60KB：跳过发送且不应崩溃
        var bigRead = LoopbackRpc.BuildCall(
            0xBEEF01,
            NfsProtocol.RpcProgramNfs,
            3,
            6,
            LoopbackRpc.ReadArgs(fileHandle, 0, 65536));
        await udp.SendToAsync(bigRead, SocketFlags.None, endpoint);
        Assert.False(await UdpHasReplyAsync(udp, TimeSpan.FromMilliseconds(600)));

        // 服务仍可用：4KB READ 走 UDP 正常返回
        var smallRead = LoopbackRpc.BuildCall(
            0xBEEF02,
            NfsProtocol.RpcProgramNfs,
            3,
            6,
            LoopbackRpc.ReadArgs(fileHandle, 0, 4096));
        await udp.SendToAsync(smallRead, SocketFlags.None, endpoint);
        var buffer = new byte[65535];
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(3));
        var received = await udp.ReceiveFromAsync(
            buffer,
            SocketFlags.None,
            new IPEndPoint(IPAddress.Any, 0),
            cts.Token);
        var parsedSmall = LoopbackRpc.ParseReply(buffer.AsSpan(0, received.ReceivedBytes).ToArray(), 0xBEEF02);
        Assert.Equal(0u, parsedSmall.AcceptStat);
        var read = ParseReadReply(parsedSmall.Results);
        Assert.Equal(NfsProtocol.Nfs3Ok, read.Status);
        Assert.Equal(4096u, read.Count);
        Assert.Equal(4096, read.Data.Length);

        // UDP NULL 小请求保持正常
        Assert.True(await UdpReceivesAsync(nfsPort, 0xBEEF03));

        var snapshot = await WaitForLogAsync(
            logs,
            lines => lines.Any(l => l.EndsWith("-> too_large", StringComparison.Ordinal)));
        Assert.Contains(
            snapshot,
            l => l.Contains(" udp ") && l.Contains("prog=100003") && l.Contains("proc=6") && l.EndsWith("-> too_large", StringComparison.Ordinal));
        Assert.Contains(
            snapshot,
            l => l.Contains(" udp ") && l.Contains("prog=100003") && l.Contains("proc=6") && l.EndsWith("-> ok", StringComparison.Ordinal));
    }

    [Fact]
    public async Task StopAsync_RepeatedAndConcurrentCalls_AreIdempotent()
    {
        var (server, nfsPort, _, _, _) = await StartServerAsync();
        using var client = new LoopbackTcpClient(nfsPort);

        var first = server.StopAsync();
        var second = server.StopAsync();
        Assert.Same(first, second);
        await Task.WhenAll(first, second);
        await server.StopAsync();
        await server.DisposeAsync();
        await server.DisposeAsync();

        Assert.True(LoopbackPortAllocator.IsPortFree(nfsPort), "重复/并发停止后应释放 NFS 端口。");
    }

    [Fact]
    public async Task Tcp_MalformedCall_IsDroppedAndConnectionStaysUsable()
    {
        var (_, nfsPort, _, _, logs) = await StartServerAsync();
        using var client = new LoopbackTcpClient(nfsPort);

        // 非合法 RPC CALL：丢弃且不回复
        await client.SendRawAsync(new byte[] { 1, 2, 3, 4, 5, 6, 7 });

        // 连接仍可继续处理后续合法请求（读取到的第一个回复应属于本次调用）
        var reply = await client.CallAsync(NfsProtocol.RpcProgramNfs, 3, 0);
        Assert.Equal(0u, reply.AcceptStat);
        Assert.Contains(Snapshot(logs), line => line.EndsWith("-> dropped", StringComparison.Ordinal));
    }

    [Fact]
    public async Task Tcp_RpcDispatch_UnsupportedProgramVersionProcedure()
    {
        var (_, nfsPort, _, _, _) = await StartServerAsync();
        using var nfs = new LoopbackTcpClient(nfsPort);

        var unknownProgram = await nfs.CallAsync(999999, 1, 0);
        Assert.Equal(1u, unknownProgram.AcceptStat);

        var versionMismatch = await nfs.CallAsync(NfsProtocol.RpcProgramNfs, 2, 0);
        Assert.Equal(2u, versionMismatch.AcceptStat);
        var range = ParseProgMismatch(versionMismatch.Results);
        Assert.Equal(3u, range.Low);
        Assert.Equal(3u, range.High);

        var unknownProcedure = await nfs.CallAsync(NfsProtocol.RpcProgramNfs, 3, 99);
        Assert.Equal(3u, unknownProcedure.AcceptStat);
    }

    private async Task<(NfsServer Server, int NfsPort, int MountPort, int RpcbindPort, List<string> Logs)> StartServerAsync(
        string[]? allowedIps = null,
        bool disableRpcbind = false)
    {
        var nfsPort = LoopbackPortAllocator.AllocatePort();
        var mountPort = LoopbackPortAllocator.AllocatePort();
        var rpcbindPort = disableRpcbind ? 0 : LoopbackPortAllocator.AllocatePort();
        var logs = new List<string>();
        var options = new NfsServerOptions
        {
            RootPath = _root,
            ExportName = ExportName,
            BindAddress = "127.0.0.1",
            AllowedIps = allowedIps ?? Array.Empty<string>(),
            NfsPort = nfsPort,
            MountPort = mountPort,
            RpcbindPort = rpcbindPort,
            Log = line =>
            {
                lock (logs)
                {
                    logs.Add(line);
                }
            },
        };

        var server = new NfsServer(options);
        await server.StartAsync(CancellationToken.None);
        _servers.Add(server);
        return (server, nfsPort, mountPort, rpcbindPort, logs);
    }

    private static (uint Type, ulong Size) ParseAttrReply(byte[] results)
    {
        // GETATTR3resok：status + fattr3（无 attributes_follow 布尔）
        var reader = new XdrReader(results);
        Assert.Equal(NfsProtocol.Nfs3Ok, reader.ReadUInt());
        var attr = new XdrReader(reader.ReadFixedOpaque(84));
        Assert.Equal(0, reader.Remaining);
        var type = attr.ReadUInt();
        attr.ReadUInt(); // mode
        attr.ReadUInt(); // nlink
        attr.ReadUInt(); // uid
        attr.ReadUInt(); // gid
        var size = attr.ReadULong();
        return (type, size);
    }

    private static List<string> Snapshot(List<string> logs)
    {
        lock (logs)
        {
            return logs.ToList();
        }
    }

    private static async Task<List<string>> WaitForLogAsync(
        List<string> logs,
        Func<List<string>, bool> predicate,
        int timeoutMs = 2000)
    {
        var deadline = DateTime.UtcNow.AddMilliseconds(timeoutMs);
        while (true)
        {
            var snapshot = Snapshot(logs);
            if (predicate(snapshot) || DateTime.UtcNow >= deadline)
            {
                return snapshot;
            }

            await Task.Delay(25);
        }
    }

    private static async Task<LoopbackRpcReply?> TryTcpNullAsync(int port)
    {
        try
        {
            using var client = new TcpClient();
            await client.ConnectAsync(IPAddress.Loopback, port);
            using var stream = client.GetStream();
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(2));
            var message = LoopbackRpc.BuildCall(0xAC00, NfsProtocol.RpcProgramNfs, 3, 0);
            try
            {
                await LoopbackRpc.WriteRecordAsync(stream, message, cts.Token);
            }
            catch (Exception ex) when (ex is IOException or SocketException or OperationCanceledException)
            {
                return null;
            }

            try
            {
                var reply = await LoopbackRpc.ReadRecordAsync(stream, cts.Token);
                return LoopbackRpc.ParseReply(reply, 0xAC00);
            }
            catch (Exception ex) when (ex is IOException or EndOfStreamException or SocketException or OperationCanceledException)
            {
                return null;
            }
        }
        catch (Exception ex) when (ex is SocketException or IOException or OperationCanceledException)
        {
            return null;
        }
    }

    private static async Task<bool> UdpReceivesAsync(int port, uint xid)
    {
        using var udp = new Socket(AddressFamily.InterNetwork, SocketType.Dgram, ProtocolType.Udp);
        var call = LoopbackRpc.BuildCall(xid, NfsProtocol.RpcProgramNfs, 3, 0);
        await udp.SendToAsync(call, SocketFlags.None, new IPEndPoint(IPAddress.Loopback, port));
        var buffer = new byte[2048];
        using var cts = new CancellationTokenSource(TimeSpan.FromMilliseconds(600));
        try
        {
            var result = await udp.ReceiveFromAsync(
                buffer,
                SocketFlags.None,
                new IPEndPoint(IPAddress.Any, 0),
                cts.Token);
            return result.ReceivedBytes >= 24;
        }
        catch (OperationCanceledException)
        {
            return false;
        }
        catch (SocketException)
        {
            return false;
        }
    }

    private static async Task<bool> UdpHasReplyAsync(Socket udp, TimeSpan timeout)
    {
        var buffer = new byte[65535];
        using var cts = new CancellationTokenSource(timeout);
        try
        {
            await udp.ReceiveFromAsync(
                buffer,
                SocketFlags.None,
                new IPEndPoint(IPAddress.Any, 0),
                cts.Token);
            return true;
        }
        catch (OperationCanceledException)
        {
            return false;
        }
        catch (SocketException)
        {
            return false;
        }
    }

    private static uint ReadFirstUInt(byte[] results)
    {
        var reader = new XdrReader(results);
        Assert.True(reader.Remaining >= 4, $"响应结果过短：{results.Length}");
        return reader.ReadUInt();
    }

    private static (uint Status, byte[] Handle, int[] Flavors) ParseMntReply(byte[] results)
    {
        var reader = new XdrReader(results);
        var status = reader.ReadUInt();
        if (status != NfsProtocol.Mount3Ok)
        {
            return (status, Array.Empty<byte>(), Array.Empty<int>());
        }

        var handle = reader.ReadOpaque();
        var count = reader.ReadUInt();
        var flavors = new int[count];
        for (var i = 0; i < count; i++)
        {
            flavors[i] = reader.ReadInt();
        }

        Assert.Equal(0, reader.Remaining);
        return (status, handle, flavors);
    }

    private static (uint Status, byte[] Handle) ParseLookupReply(byte[] results)
    {
        var reader = new XdrReader(results);
        var status = reader.ReadUInt();
        if (status != NfsProtocol.Nfs3Ok)
        {
            return (status, Array.Empty<byte>());
        }

        return (status, reader.ReadOpaque());
    }

    private static (uint Status, uint Count, bool Eof, byte[] Data) ParseReadReply(byte[] results)
    {
        var reader = new XdrReader(results);
        var status = reader.ReadUInt();
        if (status != NfsProtocol.Nfs3Ok)
        {
            return (status, 0, false, Array.Empty<byte>());
        }

        Assert.True(reader.ReadBool());
        Assert.Equal(84, reader.ReadFixedOpaque(84).Length);
        var count = reader.ReadUInt();
        var eof = reader.ReadBool();
        var data = reader.ReadOpaque();
        Assert.Equal(count, (uint)data.Length);
        Assert.Equal(0, reader.Remaining);
        return (status, count, eof, data);
    }

    private static List<string> ParseReaddirNames(byte[] results)
    {
        var reader = new XdrReader(results);
        Assert.Equal(NfsProtocol.Nfs3Ok, reader.ReadUInt());
        Assert.True(reader.ReadBool());
        Assert.Equal(84, reader.ReadFixedOpaque(84).Length);
        Assert.Equal(8, reader.ReadFixedOpaque(8).Length);
        var names = new List<string>();
        while (reader.ReadBool())
        {
            reader.ReadULong();
            names.Add(reader.ReadString());
            reader.ReadULong();
        }

        Assert.Equal(0, reader.Remaining);
        return names;
    }

    private static (uint Low, uint High) ParseProgMismatch(byte[] results)
    {
        var reader = new XdrReader(results);
        return (reader.ReadUInt(), reader.ReadUInt());
    }

    private static byte[] MakeBytes(int length, int mod)
    {
        var data = new byte[length];
        for (var i = 0; i < length; i++)
        {
            data[i] = (byte)(i % mod);
        }

        return data;
    }
}

public sealed class NfsServerHostTests : IDisposable
{
    private readonly string _root;

    public NfsServerHostTests()
    {
        _root = Path.Combine(Path.GetTempPath(), "aoto-nfs-host-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(_root);
        File.WriteAllBytes(Path.Combine(_root, "sample.iso"), new byte[1024]);
    }

    public void Dispose()
    {
        try
        {
            Directory.Delete(_root, recursive: true);
        }
        catch
        {
            // 清理失败忽略
        }
    }

    [Fact]
    public void ParseArguments_SupportsEqualsSpaceAndQuotedValues()
    {
        var readyFile = Path.Combine(_root, "ready.json");
        var logFile = Path.Combine(_root, "nfs.log");
        var args = new[]
        {
            "--nfs-server",
            "--root=\"" + _root + "\"",
            "--export", "OSDEPLOY",
            "--allow=10.0.0.10, 10.0.0.11",
            "--bind", "10.0.0.110",
            "--port=3049",
            "--mount-port", "30048",
            "--rpcbind-port=0",
            "--ready-file=\"" + readyFile + "\"",
            "--log-file", logFile,
        };

        var ok = NfsServerHost.TryParseArguments(args, out var parsed, out var error);

        Assert.True(ok, error);
        Assert.NotNull(parsed);
        Assert.Equal(_root, parsed!.RootPath);
        Assert.Equal("OSDEPLOY", parsed.ExportName);
        Assert.Equal(new[] { "10.0.0.10", "10.0.0.11" }, parsed.AllowedIps.ToArray());
        Assert.Equal("10.0.0.110", parsed.BindAddress);
        Assert.Equal(3049, parsed.NfsPort);
        Assert.Equal(30048, parsed.MountPort);
        Assert.Equal(0, parsed.RpcbindPort);
        Assert.Equal(readyFile, parsed.ReadyFile);
        Assert.Equal(logFile, parsed.LogFile);
    }

    [Fact]
    public void Run_MissingRoot_WritesErrorReadyFileAndReturnsOne()
    {
        var readyFile = Path.Combine(_root, "missing-root-ready.json");
        var exit = NfsServerHost.Run(new[]
        {
            "--nfs-server",
            "--export=OSDEPLOY",
            "--ready-file=" + readyFile,
        });

        Assert.Equal(1, exit);
        Assert.True(File.Exists(readyFile));
        using var doc = JsonDocument.Parse(File.ReadAllText(readyFile));
        Assert.Equal("error", doc.RootElement.GetProperty("status").GetString());
        Assert.False(string.IsNullOrWhiteSpace(doc.RootElement.GetProperty("message").GetString()));
    }

    [Fact]
    public async Task Run_BindFailure_WritesErrorReadyFileAndReturnsOne()
    {
        var nfsPort = LoopbackPortAllocator.AllocatePort();
        var mountPort = LoopbackPortAllocator.AllocatePort();
        var rpcbindPort = LoopbackPortAllocator.AllocatePort();
        var blocker = new TcpListener(IPAddress.Loopback, mountPort);
        blocker.Server.ExclusiveAddressUse = true;
        blocker.Start();
        try
        {
            var readyFile = Path.Combine(_root, "bind-fail.json");
            var logFile = Path.Combine(_root, "bind-fail.log");
            var args = new[]
            {
                "--nfs-server",
                "--root=" + _root,
                "--export=OSDEPLOY",
                "--bind=127.0.0.1",
                $"--port={nfsPort}",
                $"--mount-port={mountPort}",
                $"--rpcbind-port={rpcbindPort}",
                "--ready-file=" + readyFile,
                "--log-file=" + logFile,
            };

            var exit = await Task.Run(() => NfsServerHost.Run(args));

            Assert.Equal(1, exit);
            using var doc = JsonDocument.Parse(File.ReadAllText(readyFile));
            Assert.Equal("error", doc.RootElement.GetProperty("status").GetString());
            Assert.Contains(mountPort.ToString(), doc.RootElement.GetProperty("message").GetString());
            Assert.True(File.Exists(logFile));
            var logBytes = File.ReadAllBytes(logFile);
            Assert.False(IsUtf8Bom(logBytes), "日志文件不应带 UTF-8 BOM。");
        }
        finally
        {
            blocker.Stop();
        }
    }

    [Fact]
    public async Task Run_Success_WritesReadyJsonAndServesNfs_ThenStopsOnCancel()
    {
        var nfsPort = LoopbackPortAllocator.AllocatePort();
        var mountPort = LoopbackPortAllocator.AllocatePort();
        var rpcbindPort = LoopbackPortAllocator.AllocatePort();
        var readyFile = Path.Combine(_root, "ready.json");
        var logFile = Path.Combine(_root, "nfs.log");
        var args = new[]
        {
            "--nfs-server",
            "--root", _root,
            "--export", "OSDEPLOY",
            "--allow=127.0.0.1",
            "--bind=127.0.0.1",
            $"--port={nfsPort}",
            "--mount-port", mountPort.ToString(),
            $"--rpcbind-port={rpcbindPort}",
            "--ready-file", readyFile,
            "--log-file", logFile,
        };

        using var cts = new CancellationTokenSource();
        var task = Task.Run(() => NfsServerHost.RunCore(args, null, cts.Token));
        try
        {
            await WaitForFileAsync(readyFile, TimeSpan.FromSeconds(10));
            var raw = File.ReadAllText(readyFile);
            using var doc = JsonDocument.Parse(raw);
            Assert.Equal("ready", doc.RootElement.GetProperty("status").GetString());
            Assert.Equal(nfsPort, doc.RootElement.GetProperty("port").GetInt32());
            Assert.Equal(mountPort, doc.RootElement.GetProperty("mountPort").GetInt32());
            Assert.Equal(rpcbindPort, doc.RootElement.GetProperty("rpcbindPort").GetInt32());
            Assert.Equal("OSDEPLOY", doc.RootElement.GetProperty("export").GetString());
            Assert.Equal(Path.GetFullPath(_root), doc.RootElement.GetProperty("root").GetString());

            using var client = new LoopbackTcpClient(nfsPort);
            var reply = await client.CallAsync(NfsProtocol.RpcProgramNfs, 3, 0);
            Assert.Equal(0u, reply.AcceptStat);

            cts.Cancel();
            var exit = await task.WaitAsync(TimeSpan.FromSeconds(10));
            Assert.Equal(0, exit);

            var logBytes = File.ReadAllBytes(logFile);
            Assert.False(IsUtf8Bom(logBytes), "日志文件不应带 UTF-8 BOM。");
            var text = Encoding.UTF8.GetString(logBytes);
            Assert.Contains("prog=100003", text);
            Assert.Contains("-> ok", text);
            Assert.True(LoopbackPortAllocator.IsPortFree(nfsPort), "停止后应释放 NFS 端口。");
        }
        finally
        {
            cts.Cancel();
            try
            {
                await task.WaitAsync(TimeSpan.FromSeconds(10));
            }
            catch
            {
                // 忽略清理异常
            }
        }
    }

    [Fact]
    public async Task Run_LogFileUnwritable_StillStartsAndServes()
    {
        var nfsPort = LoopbackPortAllocator.AllocatePort();
        var mountPort = LoopbackPortAllocator.AllocatePort();
        var rpcbindPort = LoopbackPortAllocator.AllocatePort();
        var readyFile = Path.Combine(_root, "ready-unwritable-log.json");
        var unwritableLog = Path.Combine(_root, "log-dir");
        Directory.CreateDirectory(unwritableLog);
        var args = new[]
        {
            "--nfs-server",
            "--root=" + _root,
            "--export=OSDEPLOY",
            "--allow=127.0.0.1",
            "--bind=127.0.0.1",
            $"--port={nfsPort}",
            $"--mount-port={mountPort}",
            $"--rpcbind-port={rpcbindPort}",
            "--ready-file=" + readyFile,
            "--log-file=" + unwritableLog,
        };

        using var cts = new CancellationTokenSource();
        var task = Task.Run(() => NfsServerHost.RunCore(args, null, cts.Token));
        try
        {
            await WaitForFileAsync(readyFile, TimeSpan.FromSeconds(10));
            using var doc = JsonDocument.Parse(File.ReadAllText(readyFile));
            Assert.Equal("ready", doc.RootElement.GetProperty("status").GetString());

            using var client = new LoopbackTcpClient(nfsPort);
            var reply = await client.CallAsync(NfsProtocol.RpcProgramNfs, 3, 0);
            Assert.Equal(0u, reply.AcceptStat);

            cts.Cancel();
            var exit = await task.WaitAsync(TimeSpan.FromSeconds(10));
            Assert.Equal(0, exit);
        }
        finally
        {
            cts.Cancel();
            try
            {
                await task.WaitAsync(TimeSpan.FromSeconds(10));
            }
            catch
            {
                // 忽略清理异常
            }
        }
    }

    private static async Task WaitForFileAsync(string path, TimeSpan timeout)
    {
        var deadline = DateTime.UtcNow + timeout;
        while (DateTime.UtcNow < deadline)
        {
            if (File.Exists(path))
            {
                return;
            }

            await Task.Delay(50);
        }

        Assert.True(File.Exists(path), $"等待 ready 文件超时：{path}");
    }

    private static bool IsUtf8Bom(byte[] bytes)
        => bytes.Length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF;
}
