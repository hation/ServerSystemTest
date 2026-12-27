using System.Text;

namespace AotoDevOpsGui.Core.Nfs;

/// <summary>
/// NFSv3（程序 100003，版本 3）只读子集：
/// NULL / GETATTR / LOOKUP / ACCESS / READ / READDIR / READDIRPLUS / FSSTAT / FSINFO / PATHCONF / COMMIT；
/// 写类过程统一返回 ROFS。
/// </summary>
public sealed class Nfs3Handler : IDisposable
{
    private const uint SupportedVersion = 3;

    private const uint ProcNull = 0;
    private const uint ProcGetAttr = 1;
    private const uint ProcSetAttr = 2;
    private const uint ProcLookup = 3;
    private const uint ProcAccess = 4;
    private const uint ProcReadLink = 5;
    private const uint ProcRead = 6;
    private const uint ProcWrite = 7;
    private const uint ProcCreate = 8;
    private const uint ProcMkdir = 9;
    private const uint ProcSymlink = 10;
    private const uint ProcMknod = 11;
    private const uint ProcRemove = 12;
    private const uint ProcRmdir = 13;
    private const uint ProcRename = 14;
    private const uint ProcLink = 15;
    private const uint ProcReaddir = 16;
    private const uint ProcReaddirPlus = 17;
    private const uint ProcFsStat = 18;
    private const uint ProcFsInfo = 19;
    private const uint ProcPathConf = 20;
    private const uint ProcCommit = 21;

    // ACCESS3 位
    private const uint AccessRead = 0x0001;
    private const uint AccessLookup = 0x0002;
    private const uint AccessExecute = 0x0020;

    private static readonly byte[] CommitVerifier = "NFS3RD01"u8.ToArray();

    private readonly NfsPathResolver _resolver;
    private readonly NfsFileHandleStore _handles;
    private readonly Action<string>? _log;
    private readonly object _streamLock = new();
    private readonly Dictionary<string, FileStream> _streams = new(StringComparer.OrdinalIgnoreCase);
    private bool _disposed;

    public Nfs3Handler(NfsPathResolver resolver, NfsFileHandleStore handles, Action<string>? log = null)
    {
        _resolver = resolver ?? throw new ArgumentNullException(nameof(resolver));
        _handles = handles ?? throw new ArgumentNullException(nameof(handles));
        _log = log;
    }

    /// <summary>释放缓存的只读文件流；可安全重复调用。</summary>
    public void Dispose()
    {
        lock (_streamLock)
        {
            if (_disposed)
            {
                return;
            }

            _disposed = true;
            foreach (var stream in _streams.Values)
            {
                try
                {
                    stream.Dispose();
                }
                catch (IOException)
                {
                    // 释放阶段忽略关闭异常
                }
            }

            _streams.Clear();
        }
    }

    public byte[] Handle(RpcCall call)
    {
        if (call.Program != NfsProtocol.RpcProgramNfs)
        {
            return RpcMessage.BuildProgUnavailable(call.Xid);
        }

        if (call.Version != SupportedVersion)
        {
            return RpcMessage.BuildProgMismatch(call.Xid, SupportedVersion, SupportedVersion);
        }

        try
        {
            return call.Procedure switch
            {
                ProcNull => RpcMessage.BuildReply(call.Xid, Array.Empty<byte>()),
                ProcGetAttr => HandleGetAttr(call),
                ProcLookup => HandleLookup(call),
                ProcAccess => HandleAccess(call),
                ProcReadLink => ErrorReply(call.Xid, NfsProtocol.Nfs3ErrInval, PostOpAttrNone()),
                ProcRead => HandleRead(call),
                ProcReaddir => HandleReaddir(call, plus: false),
                ProcReaddirPlus => HandleReaddir(call, plus: true),
                ProcFsStat => HandleFsStat(call),
                ProcFsInfo => HandleFsInfo(call),
                ProcPathConf => HandlePathConf(call),
                ProcCommit => HandleCommit(call),
                ProcSetAttr or ProcWrite or ProcCreate or ProcMkdir or ProcSymlink or ProcMknod
                    or ProcRemove or ProcRmdir or ProcRename or ProcLink
                    => WriteLikeFail(call.Xid, call.Procedure, NfsProtocol.Nfs3ErrRofs),
                _ => RpcMessage.BuildProcUnavailable(call.Xid),
            };
        }
        catch (InvalidDataException ex)
        {
            _log?.Invoke($"nfs proc={call.Procedure} 参数解析失败：{ex.Message}");
            return ErrorReplyForProcedure(call.Procedure, call.Xid, NfsProtocol.Nfs3ErrInval);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or ArgumentException or NotSupportedException)
        {
            _log?.Invoke($"nfs proc={call.Procedure} 处理失败：{ex.Message}");
            return ErrorReplyForProcedure(call.Procedure, call.Xid, NfsProtocol.Nfs3ErrIo);
        }
    }

    // ---------------- 过程实现 ----------------

    private byte[] HandleGetAttr(RpcCall call)
    {
        var reader = new XdrReader(call.Args);
        var handle = reader.ReadOpaque();
        if (!TryResolveHandle(handle, out var entry) || !entry.Exists)
        {
            // GETATTR3resfail 无响应体
            return StatusOnly(call.Xid, NfsProtocol.Nfs3ErrNoEnt);
        }

        var attributes = NfsAttributes.BuildFattr3(entry.FullPath, entry.RelativePath, entry.IsDirectory);
        var writer = new XdrWriter(4 + attributes.Length);
        writer.WriteUInt(NfsProtocol.Nfs3Ok);
        writer.WriteFixedOpaque(attributes);
        return RpcMessage.BuildReply(call.Xid, writer.ToArray());
    }

    private byte[] HandleLookup(RpcCall call)
    {
        var reader = new XdrReader(call.Args);
        var dirHandle = reader.ReadOpaque();
        var name = reader.ReadString();

        if (!TryResolveHandle(dirHandle, out var dir) || !dir.Exists)
        {
            return ErrorReply(call.Xid, NfsProtocol.Nfs3ErrNoEnt, PostOpAttrNone());
        }

        if (!dir.IsDirectory)
        {
            return ErrorReply(call.Xid, NfsProtocol.Nfs3ErrNotDir, PostOpAttrNone());
        }

        if (Encoding.UTF8.GetByteCount(name) > NfsProtocol.MaxNameLength)
        {
            return ErrorReply(call.Xid, NfsProtocol.Nfs3ErrNameTooLong, PostOpAttrNone());
        }

        if (!_resolver.TryResolveChild(dir.RelativePath, name, out var childRelative, out var childIsDirectory))
        {
            var status = NfsPathResolver.IsValidName(name)
                ? NfsProtocol.Nfs3ErrNoEnt
                : NfsProtocol.Nfs3ErrAcces;
            return ErrorReply(call.Xid, status, PostOpAttrNone());
        }

        string childFullPath;
        try
        {
            childFullPath = _resolver.GetFullPath(childRelative);
        }
        catch (ArgumentException)
        {
            return ErrorReply(call.Xid, NfsProtocol.Nfs3ErrAcces, PostOpAttrNone());
        }

        var childHandle = _handles.GetOrCreate(childRelative);
        var writer = new XdrWriter(216);
        writer.WriteUInt(NfsProtocol.Nfs3Ok);
        writer.WriteOpaque(childHandle);
        WritePostOpAttr(writer, childFullPath, childRelative, childIsDirectory);
        WritePostOpAttr(writer, dir.FullPath, dir.RelativePath, dir.IsDirectory);
        return RpcMessage.BuildReply(call.Xid, writer.ToArray());
    }

    private byte[] HandleAccess(RpcCall call)
    {
        var reader = new XdrReader(call.Args);
        var handle = reader.ReadOpaque();
        var requested = reader.ReadUInt();

        if (!TryResolveHandle(handle, out var entry) || !entry.Exists)
        {
            return ErrorReply(call.Xid, NfsProtocol.Nfs3ErrNoEnt, PostOpAttrNone());
        }

        // 只读导出：不授予 MODIFY / EXTEND / DELETE；普通文件无执行位，仅授予 READ
        var allowed = entry.IsDirectory
            ? AccessRead | AccessLookup | AccessExecute
            : AccessRead;
        var granted = requested & allowed;

        var writer = new XdrWriter(96);
        writer.WriteUInt(NfsProtocol.Nfs3Ok);
        WritePostOpAttr(writer, entry.FullPath, entry.RelativePath, entry.IsDirectory);
        writer.WriteUInt(granted);
        return RpcMessage.BuildReply(call.Xid, writer.ToArray());
    }

    private byte[] HandleRead(RpcCall call)
    {
        var reader = new XdrReader(call.Args);
        var handle = reader.ReadOpaque();
        var offset = reader.ReadULong();
        var requestedCount = reader.ReadUInt();

        if (!TryResolveHandle(handle, out var entry) || !entry.Exists)
        {
            return ErrorReply(call.Xid, NfsProtocol.Nfs3ErrNoEnt, PostOpAttrNone());
        }

        if (entry.IsDirectory)
        {
            return ErrorReply(call.Xid, NfsProtocol.Nfs3ErrIsDir, PostOpAttrNone());
        }

        var count = Math.Min(requestedCount, NfsProtocol.MaxReadSize);
        byte[] data;
        bool eof;
        try
        {
            var length = (ulong)new FileInfo(entry.FullPath).Length;
            if (count == 0)
            {
                data = Array.Empty<byte>();
                eof = offset >= length;
            }
            else if (offset >= length)
            {
                data = Array.Empty<byte>();
                eof = true;
            }
            else
            {
                var remaining = length - offset;
                var toRead = (int)Math.Min((ulong)count, remaining);
                data = ReadFromStream(entry.FullPath, (long)offset, toRead);
                eof = offset + (ulong)data.Length >= length;
            }
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or NotSupportedException)
        {
            _log?.Invoke($"read 失败 {entry.RelativePath}: {ex.Message}");
            return ErrorReply(call.Xid, NfsProtocol.Nfs3ErrIo, PostOpAttrNone());
        }

        var writer = new XdrWriter(128 + data.Length);
        writer.WriteUInt(NfsProtocol.Nfs3Ok);
        WritePostOpAttr(writer, entry.FullPath, entry.RelativePath, entry.IsDirectory);
        writer.WriteUInt((uint)data.Length);
        writer.WriteBool(eof);
        writer.WriteOpaque(data);
        return RpcMessage.BuildReply(call.Xid, writer.ToArray());
    }

    private byte[] HandleReaddir(RpcCall call, bool plus)
    {
        var reader = new XdrReader(call.Args);
        var handle = reader.ReadOpaque();
        var cookie = reader.ReadULong();
        _ = reader.ReadFixedOpaque(8); // cookieverf
        var maxCount = reader.ReadUInt();

        if (!TryResolveHandle(handle, out var dir) || !dir.Exists)
        {
            return ErrorReply(call.Xid, NfsProtocol.Nfs3ErrNoEnt, PostOpAttrNone());
        }

        if (!dir.IsDirectory)
        {
            return ErrorReply(call.Xid, NfsProtocol.Nfs3ErrNotDir, PostOpAttrNone());
        }

        var names = new List<string>();
        try
        {
            foreach (var path in Directory.EnumerateFileSystemEntries(dir.FullPath))
            {
                var name = Path.GetFileName(path);
                if (string.IsNullOrEmpty(name))
                {
                    continue;
                }

                // 不暴露符号链接/联接点
                try
                {
                    var attributes = File.GetAttributes(path);
                    if ((attributes & FileAttributes.ReparsePoint) != 0)
                    {
                        continue;
                    }
                }
                catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
                {
                    continue;
                }

                names.Add(name);
            }
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            _log?.Invoke($"readdir 失败 {dir.RelativePath}: {ex.Message}");
            return ErrorReply(call.Xid, NfsProtocol.Nfs3ErrIo, PostOpAttrNone());
        }

        names.Sort(StringComparer.Ordinal);
        var start = cookie >= (ulong)names.Count ? names.Count : (int)cookie;

        var writer = new XdrWriter(512);
        writer.WriteUInt(NfsProtocol.Nfs3Ok);
        WritePostOpAttr(writer, dir.FullPath, dir.RelativePath, dir.IsDirectory);
        writer.WriteFixedOpaque(new byte[8]); // cookieverf

        var listStart = writer.Length;
        for (var i = start; i < names.Count; i++)
        {
            var name = names[i];
            var childRelative = string.IsNullOrEmpty(dir.RelativePath)
                ? name
                : dir.RelativePath + "/" + name;
            var childFullPath = Path.Combine(dir.FullPath, name);
            var childIsDirectory = Directory.Exists(childFullPath);

            var paddedName = ((long)Encoding.UTF8.GetByteCount(name) + 3) & ~3L;
            var entrySize = plus
                ? 4 + 8 + 4 + paddedName + 8 + 4 + 84 + 4 + 4 + 32
                : 4 + 8 + 4 + paddedName + 8;
            // 目录项（含终止符 4 字节）总长不得超过客户端给出的 count；count==0 时返回空列表
            if ((ulong)(writer.Length - listStart) + (ulong)entrySize + 4 > maxCount)
            {
                break;
            }

            writer.WriteBool(true);
            writer.WriteULong(NfsAttributes.GetFileId(childRelative));
            writer.WriteString(name);
            writer.WriteULong((ulong)(i + 1));
            if (plus)
            {
                WritePostOpAttr(writer, childFullPath, childRelative, childIsDirectory);
                writer.WriteBool(true);
                writer.WriteOpaque(_handles.GetOrCreate(childRelative));
            }
        }

        writer.WriteBool(false);
        return RpcMessage.BuildReply(call.Xid, writer.ToArray());
    }

    private byte[] HandleFsStat(RpcCall call)
    {
        var reader = new XdrReader(call.Args);
        var handle = reader.ReadOpaque();

        if (!TryResolveHandle(handle, out var entry) || !entry.Exists)
        {
            return ErrorReply(call.Xid, NfsProtocol.Nfs3ErrNoEnt, PostOpAttrNone());
        }

        ulong totalBytes = 0;
        ulong freeBytes = 0;
        ulong availableBytes = 0;
        try
        {
            var root = Path.GetPathRoot(entry.FullPath);
            if (!string.IsNullOrEmpty(root))
            {
                var drive = new DriveInfo(root);
                if (drive.IsReady)
                {
                    totalBytes = (ulong)drive.TotalSize;
                    freeBytes = (ulong)drive.AvailableFreeSpace;
                    availableBytes = (ulong)drive.AvailableFreeSpace;
                }
            }
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or ArgumentException)
        {
            // 无法获取磁盘信息时保留 0
        }

        const ulong totalFiles = 1_000_000UL;
        const ulong freeFiles = 1_000_000UL;

        var writer = new XdrWriter(144);
        writer.WriteUInt(NfsProtocol.Nfs3Ok);
        WritePostOpAttr(writer, entry.FullPath, entry.RelativePath, entry.IsDirectory);
        writer.WriteULong(totalBytes);
        writer.WriteULong(freeBytes);
        writer.WriteULong(availableBytes);
        writer.WriteULong(totalFiles);
        writer.WriteULong(freeFiles);
        writer.WriteULong(freeFiles);
        writer.WriteUInt(0); // invarsec
        return RpcMessage.BuildReply(call.Xid, writer.ToArray());
    }

    private byte[] HandleFsInfo(RpcCall call)
    {
        var reader = new XdrReader(call.Args);
        var handle = reader.ReadOpaque();

        if (!TryResolveHandle(handle, out var entry) || !entry.Exists)
        {
            return ErrorReply(call.Xid, NfsProtocol.Nfs3ErrNoEnt, PostOpAttrNone());
        }

        var writer = new XdrWriter(140);
        writer.WriteUInt(NfsProtocol.Nfs3Ok);
        WritePostOpAttr(writer, entry.FullPath, entry.RelativePath, entry.IsDirectory);
        writer.WriteUInt(1_048_576); // rtmax
        writer.WriteUInt(65_536);    // rtpref
        writer.WriteUInt(4_096);     // rtmult
        writer.WriteUInt(0);         // wtmax（只读）
        writer.WriteUInt(0);         // wtpref
        writer.WriteUInt(0);         // wtmult
        writer.WriteUInt(8_192);     // dtpref
        writer.WriteULong(0x7FFFFFFFFFFFFFFFUL); // maxfilesize
        writer.WriteUInt(0);         // time_delta.seconds
        writer.WriteUInt(1);         // time_delta.nseconds
        writer.WriteUInt(0x0000001B); // properties: LINK|SYMLINK|HOMOGENEOUS|CANSETTIME
        return RpcMessage.BuildReply(call.Xid, writer.ToArray());
    }

    private byte[] HandlePathConf(RpcCall call)
    {
        var reader = new XdrReader(call.Args);
        var handle = reader.ReadOpaque();

        if (!TryResolveHandle(handle, out var entry) || !entry.Exists)
        {
            return ErrorReply(call.Xid, NfsProtocol.Nfs3ErrNoEnt, PostOpAttrNone());
        }

        var writer = new XdrWriter(116);
        writer.WriteUInt(NfsProtocol.Nfs3Ok);
        WritePostOpAttr(writer, entry.FullPath, entry.RelativePath, entry.IsDirectory);
        writer.WriteUInt(32_000); // linkmax
        writer.WriteUInt(255);    // name_max
        writer.WriteBool(true);   // no_trunc
        writer.WriteBool(true);   // chown_restricted
        writer.WriteBool(true);   // case_insensitive
        writer.WriteBool(true);   // case_preserving
        return RpcMessage.BuildReply(call.Xid, writer.ToArray());
    }

    private byte[] HandleCommit(RpcCall call)
    {
        var reader = new XdrReader(call.Args);
        var handle = reader.ReadOpaque();
        _ = reader.ReadULong(); // offset
        _ = reader.ReadUInt();  // count

        if (!TryResolveHandle(handle, out var entry) || !entry.Exists)
        {
            return ErrorReply(call.Xid, NfsProtocol.Nfs3ErrNoEnt, WccNone());
        }

        var writer = new XdrWriter(20);
        writer.WriteUInt(NfsProtocol.Nfs3Ok);
        writer.WriteFixedOpaque(WccNone());
        writer.WriteFixedOpaque(CommitVerifier);
        return RpcMessage.BuildReply(call.Xid, writer.ToArray());
    }

    // ---------------- 文件读取与句柄解析 ----------------

    private bool TryResolveHandle(byte[] handle, out ResolvedEntry entry)
    {
        entry = default;
        if (!_handles.TryGetPath(handle, out var relativePath))
        {
            return false;
        }

        string fullPath;
        try
        {
            fullPath = _resolver.GetFullPath(relativePath);
        }
        catch (ArgumentException)
        {
            return false;
        }

        var isDirectory = Directory.Exists(fullPath);
        var isFile = !isDirectory && File.Exists(fullPath);
        entry = new ResolvedEntry(relativePath, fullPath, isDirectory, isDirectory || isFile);
        return true;
    }

    private byte[] ReadFromStream(string fullPath, long offset, int count)
    {
        if (count <= 0)
        {
            return Array.Empty<byte>();
        }

        var stream = GetStream(fullPath);
        var buffer = new byte[count];
        var total = 0;
        while (total < count)
        {
            var read = RandomAccess.Read(stream.SafeFileHandle, buffer.AsSpan(total, count - total), offset + total);
            if (read <= 0)
            {
                break;
            }

            total += read;
        }

        return total == count ? buffer : buffer[..total];
    }

    private FileStream GetStream(string fullPath)
    {
        lock (_streamLock)
        {
            if (_disposed)
            {
                throw new ObjectDisposedException(nameof(Nfs3Handler));
            }

            if (_streams.TryGetValue(fullPath, out var existing))
            {
                if (existing.CanRead)
                {
                    return existing;
                }

                existing.Dispose();
                _streams.Remove(fullPath);
            }

            var stream = new FileStream(
                fullPath,
                FileMode.Open,
                FileAccess.Read,
                FileShare.ReadWrite | FileShare.Delete,
                bufferSize: 1,
                FileOptions.None);
            _streams[fullPath] = stream;
            return stream;
        }
    }

    // ---------------- 响应构造辅助 ----------------

    private static byte[] StatusOnly(uint xid, uint status)
    {
        return RpcMessage.BuildReply(xid, new XdrWriter(4).WriteUInt(status).ToArray());
    }

    private static byte[] PostOpAttrNone() => new byte[] { 0, 0, 0, 0 };

    private static byte[] WccNone() => new byte[] { 0, 0, 0, 0, 0, 0, 0, 0 };

    private static void WriteWccNone(XdrWriter writer)
    {
        writer.WriteBool(false); // pre_op_attr.sizechanged
        writer.WriteBool(false); // post_op_attr.attributes_follow
    }

    private static void WritePostOpAttr(XdrWriter writer, string fullPath, string relativePath, bool isDirectory)
    {
        writer.WriteBool(true);
        writer.WriteFixedOpaque(NfsAttributes.BuildFattr3(fullPath, relativePath, isDirectory));
    }

    private static byte[] ErrorReply(uint xid, uint status, byte[] body)
    {
        var writer = new XdrWriter(4 + body.Length);
        writer.WriteUInt(status);
        if (body.Length > 0)
        {
            writer.WriteFixedOpaque(body);
        }

        return RpcMessage.BuildReply(xid, writer.ToArray());
    }

    private static byte[] ErrorReplyForProcedure(uint procedure, uint xid, uint status)
    {
        return procedure switch
        {
            ProcGetAttr => StatusOnly(xid, status),
            ProcCommit => ErrorReply(xid, status, WccNone()),
            ProcSetAttr or ProcWrite or ProcCreate or ProcMkdir or ProcSymlink or ProcMknod
                or ProcRemove or ProcRmdir or ProcRename or ProcLink
                => WriteLikeFail(xid, procedure, status),
            _ => ErrorReply(xid, status, PostOpAttrNone()),
        };
    }

    /// <summary>写类过程的失败响应：按 NFSv3 规范带 follows=false 的 post_op_attr / wcc_data。</summary>
    private static byte[] WriteLikeFail(uint xid, uint procedure, uint status)
    {
        var writer = new XdrWriter(20);
        writer.WriteUInt(status);
        switch (procedure)
        {
            case ProcRename:
                WriteWccNone(writer);
                WriteWccNone(writer);
                break;
            case ProcLink:
                writer.WriteBool(false); // post_op_attr file_attributes
                WriteWccNone(writer);
                break;
            default:
                WriteWccNone(writer);
                break;
        }

        return RpcMessage.BuildReply(xid, writer.ToArray());
    }

    private readonly record struct ResolvedEntry(string RelativePath, string FullPath, bool IsDirectory, bool Exists);
}
