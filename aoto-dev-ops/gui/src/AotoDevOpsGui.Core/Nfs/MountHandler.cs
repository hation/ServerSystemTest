namespace AotoDevOpsGui.Core.Nfs;

/// <summary>
/// MOUNT（程序 100005，版本 3）只读子集：NULL / MNT / UMOUNT / EXPORT。
/// MNT 同时接受导出根与导出根下的文件路径。
/// </summary>
public sealed class MountHandler
{
    private const uint SupportedVersion = 3;
    private const uint ProcNull = 0;
    private const uint ProcMnt = 1;
    private const uint ProcUmount = 3;
    private const uint ProcExport = 5;
    private const int MaxMountPathLength = 1024;

    private readonly NfsPathResolver _resolver;
    private readonly NfsFileHandleStore _handles;

    public MountHandler(NfsPathResolver resolver, NfsFileHandleStore handles, int mountPort, int nfsPort)
    {
        _resolver = resolver ?? throw new ArgumentNullException(nameof(resolver));
        _handles = handles ?? throw new ArgumentNullException(nameof(handles));
        MountPort = mountPort;
        NfsPort = nfsPort;
    }

    public int MountPort { get; }

    public int NfsPort { get; }

    public byte[] Handle(RpcCall call)
    {
        if (call.Program != NfsProtocol.RpcProgramMount)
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
            ProcMnt => HandleMnt(call),
            ProcUmount => HandleUmount(call),
            ProcExport => RpcMessage.BuildReply(call.Xid, new XdrWriter(4).WriteUInt(0).ToArray()),
            _ => RpcMessage.BuildProcUnavailable(call.Xid),
        };
    }

    private byte[] HandleMnt(RpcCall call)
    {
        string dirPath;
        try
        {
            var reader = new XdrReader(call.Args);
            dirPath = reader.ReadString();
        }
        catch (InvalidDataException)
        {
            return StatusReply(call.Xid, NfsProtocol.Mount3ErrServerFault);
        }

        if (dirPath.Length > MaxMountPathLength)
        {
            return StatusReply(call.Xid, NfsProtocol.Mount3ErrAcces);
        }

        if (!_resolver.TryResolveMount(dirPath, out var relativePath))
        {
            return StatusReply(call.Xid, NfsProtocol.Mount3ErrAcces);
        }

        string fullPath;
        try
        {
            fullPath = _resolver.GetFullPath(relativePath);
        }
        catch (ArgumentException)
        {
            return StatusReply(call.Xid, NfsProtocol.Mount3ErrAcces);
        }

        if (!Directory.Exists(fullPath) && !File.Exists(fullPath))
        {
            return StatusReply(call.Xid, NfsProtocol.Mount3ErrNoEnt);
        }

        var handle = _handles.GetOrCreate(relativePath);
        var writer = new XdrWriter(52);
        writer.WriteUInt(NfsProtocol.Mount3Ok);
        writer.WriteOpaque(handle);
        writer.WriteUInt(2); // auth_flavors 数量
        writer.WriteInt(0);  // AUTH_NONE
        writer.WriteInt(1);  // AUTH_UNIX
        return RpcMessage.BuildReply(call.Xid, writer.ToArray());
    }

    private static byte[] HandleUmount(RpcCall call)
    {
        try
        {
            var reader = new XdrReader(call.Args);
            _ = reader.ReadString();
        }
        catch (InvalidDataException)
        {
            return StatusReply(call.Xid, NfsProtocol.Mount3ErrServerFault);
        }

        return StatusReply(call.Xid, NfsProtocol.Mount3Ok);
    }

    private static byte[] StatusReply(uint xid, uint status)
    {
        return RpcMessage.BuildReply(xid, new XdrWriter(4).WriteUInt(status).ToArray());
    }
}
