namespace AotoDevOpsGui.Core.Nfs;

/// <summary>
/// portmapper（程序 100000，版本 2）只读子集：NULL / GETPORT / DUMP。
/// </summary>
public sealed class PortmapHandler
{
    private const uint SupportedVersion = 2;
    private const uint RegisteredProgramVersion = 3;
    private const uint ProcNull = 0;
    private const uint ProcDump = 4;
    private const uint ProcGetPort = 3;
    private const uint ProtoTcp = 6;
    private const uint ProtoUdp = 17;

    public PortmapHandler()
        : this(20048, 2049)
    {
    }

    public PortmapHandler(int mountPort, int nfsPort)
    {
        MountPort = mountPort;
        NfsPort = nfsPort;
    }

    public int MountPort { get; }

    public int NfsPort { get; }

    public byte[] Handle(RpcCall call)
    {
        if (call.Program != NfsProtocol.RpcProgramPortmap)
        {
            return RpcMessage.BuildProgUnavailable(call.Xid);
        }

        if (call.Version != SupportedVersion)
        {
            return RpcMessage.BuildProgMismatch(call.Xid, SupportedVersion, SupportedVersion);
        }

        return call.Procedure switch
        {
            ProcNull => RpcMessage.BuildReply(call.Xid, Array.Empty<byte>()),
            ProcDump => RpcMessage.BuildReply(call.Xid, new XdrWriter(4).WriteUInt(0).ToArray()),
            ProcGetPort => HandleGetPort(call),
            _ => RpcMessage.BuildProcUnavailable(call.Xid),
        };
    }

    private byte[] HandleGetPort(RpcCall call)
    {
        uint port = 0;
        try
        {
            var reader = new XdrReader(call.Args);
            var program = reader.ReadUInt();
            var version = reader.ReadUInt();
            var protocol = reader.ReadUInt();
            _ = reader.ReadUInt(); // 客户端建议端口，忽略

            if ((protocol == ProtoTcp || protocol == ProtoUdp) && version == RegisteredProgramVersion)
            {
                if (program == NfsProtocol.RpcProgramMount)
                {
                    port = (uint)MountPort;
                }
                else if (program == NfsProtocol.RpcProgramNfs)
                {
                    port = (uint)NfsPort;
                }
            }
        }
        catch (InvalidDataException)
        {
            port = 0;
        }

        return RpcMessage.BuildReply(call.Xid, new XdrWriter(4).WriteUInt(port).ToArray());
    }
}
