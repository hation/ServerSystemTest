using System.Text;
using AotoDevOpsGui.Core.Nfs;

namespace AotoDevOpsGui.Tests.Nfs;

public sealed class NfsProtocolTests
{
    [Fact]
    public void XdrWriter_WriteUInt_IsBigEndianAndAligned()
    {
        var w = new XdrWriter();
        w.WriteUInt(0x01020304);

        Assert.Equal(new byte[] { 0x01, 0x02, 0x03, 0x04 }, w.ToArray());
    }

    [Fact]
    public void XdrWriter_WriteInt_AndULong()
    {
        var w = new XdrWriter();
        w.WriteInt(-1);
        w.WriteULong(0x0102030405060708UL);

        var bytes = w.ToArray();
        Assert.Equal(12, bytes.Length);
        Assert.Equal(new byte[] { 0xFF, 0xFF, 0xFF, 0xFF }, bytes[..4]);
        Assert.Equal(new byte[] { 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08 }, bytes[4..12]);
    }

    [Fact]
    public void XdrWriter_OpaqueAndString_AreLengthPrefixedAndPadded()
    {
        var w = new XdrWriter();
        w.WriteOpaque(new byte[] { 1, 2, 3 });
        w.WriteUInt(0xAABBCCDD);
        w.WriteString("中");
        w.WriteUInt(0x11223344);

        var bytes = w.ToArray();
        // opaque: len(4) + 3 bytes + 1 pad = 8
        // uint: 4
        // string: len(4) + 3 bytes + 1 pad = 8
        // uint: 4
        Assert.Equal(24, bytes.Length);
        Assert.Equal(3u, ReadUInt(bytes, 0));
        Assert.Equal(new byte[] { 1, 2, 3, 0 }, bytes[4..8]);
        Assert.Equal(0xAABBCCDDu, ReadUInt(bytes, 8));
        Assert.Equal(3u, ReadUInt(bytes, 12));
        Assert.Equal(new byte[] { 0xE4, 0xB8, 0xAD, 0 }, bytes[16..20]);
        Assert.Equal(0x11223344u, ReadUInt(bytes, 20));
    }

    [Fact]
    public void XdrWriter_FixedOpaque_IsPaddedWithoutLength()
    {
        var w = new XdrWriter();
        w.WriteFixedOpaque(new byte[] { 9, 8 });
        w.WriteUInt(7);

        var bytes = w.ToArray();
        Assert.Equal(8, bytes.Length);
        Assert.Equal(new byte[] { 9, 8, 0, 0 }, bytes[..4]);
        Assert.Equal(7u, ReadUInt(bytes, 4));
    }

    [Fact]
    public void XdrReader_RoundTripsAllTypes()
    {
        var w = new XdrWriter();
        w.WriteUInt(42);
        w.WriteInt(-42);
        w.WriteULong(0x1122334455667788UL);
        w.WriteBool(true);
        w.WriteBool(false);
        w.WriteOpaque(new byte[] { 5, 6, 7 });
        w.WriteString("hello");
        w.WriteFixedOpaque(new byte[] { 1, 2, 3, 4, 5 });
        w.WriteUInt(99);

        var r = new XdrReader(w.ToArray());
        Assert.Equal(42u, r.ReadUInt());
        Assert.Equal(-42, r.ReadInt());
        Assert.Equal(0x1122334455667788UL, r.ReadULong());
        Assert.True(r.ReadBool());
        Assert.False(r.ReadBool());
        Assert.Equal(new byte[] { 5, 6, 7 }, r.ReadOpaque());
        Assert.Equal("hello", r.ReadString());
        Assert.Equal(new byte[] { 1, 2, 3, 4, 5 }, r.ReadFixedOpaque(5));
        Assert.Equal(99u, r.ReadUInt());
        Assert.Equal(0, r.Remaining);
    }

    [Fact]
    public void XdrReader_TruncatedUInt_ThrowsInvalidDataException()
    {
        Assert.Throws<InvalidDataException>(() => new XdrReader(new byte[] { 1, 2, 3 }).ReadUInt());
    }

    [Fact]
    public void XdrReader_OpaqueLengthGreaterThanRemaining_ThrowsInvalidDataException()
    {
        // length = 100, only 4 bytes of data present
        var data = new byte[] { 0, 0, 0, 100, 1, 2, 3, 4 };
        Assert.Throws<InvalidDataException>(() => new XdrReader(data).ReadOpaque());
    }

    [Fact]
    public void XdrReader_OpaqueHugeLength_ThrowsInvalidDataException()
    {
        var data = new byte[] { 0xFF, 0xFF, 0xFF, 0xFF };
        Assert.Throws<InvalidDataException>(() => new XdrReader(data).ReadOpaque());
    }

    [Fact]
    public void XdrReader_MissingPadding_ThrowsInvalidDataException()
    {
        // length 1 + 1 data byte, but no 3 padding bytes
        var data = new byte[] { 0, 0, 0, 1, 0xAA };
        Assert.Throws<InvalidDataException>(() => new XdrReader(data).ReadOpaque());
    }

    [Fact]
    public void XdrReader_FixedOpaqueTooLong_ThrowsInvalidDataException()
    {
        var data = new byte[] { 1, 2, 3, 4 };
        Assert.Throws<InvalidDataException>(() => new XdrReader(data).ReadFixedOpaque(5));
        Assert.Throws<InvalidDataException>(() => new XdrReader(data).ReadFixedOpaque(-1));
    }

    [Fact]
    public void XdrReader_StringTruncated_ThrowsInvalidDataException()
    {
        var data = new byte[] { 0, 0, 0, 10, (byte)'a' };
        Assert.Throws<InvalidDataException>(() => new XdrReader(data).ReadString());
    }

    [Fact]
    public void RpcMessage_TryParseCall_ParsesValidCall()
    {
        var message = BuildCall(0x11223344, 100003, 3, 1, args: new byte[] { 0xDE, 0xAD, 0xBE, 0xEF });

        var ok = RpcCall.TryParseCall(message, out var call, out var error);

        Assert.True(ok);
        Assert.Null(error);
        Assert.NotNull(call);
        Assert.Equal(0x11223344u, call!.Xid);
        Assert.Equal(100003u, call.Program);
        Assert.Equal(3u, call.Version);
        Assert.Equal(1u, call.Procedure);
        Assert.Equal(new byte[] { 0xDE, 0xAD, 0xBE, 0xEF }, call.Args);
    }

    [Fact]
    public void RpcMessage_TryParseCall_AcceptsAuthUnixAndEmptyArgs()
    {
        var message = BuildCall(7, 100005, 3, 0, credFlavor: 1, credBody: new byte[12]);

        var ok = RpcCall.TryParseCall(message, out var call, out var error);

        Assert.True(ok, error);
        Assert.NotNull(call);
        Assert.Empty(call!.Args);
    }

    [Fact]
    public void RpcMessage_TryParseCall_RejectsReplyMessageType()
    {
        var message = new XdrWriter()
            .WriteUInt(1)
            .WriteUInt(1) // REPLY
            .WriteUInt(0)
            .ToArray();

        var ok = RpcCall.TryParseCall(message, out var call, out var error);

        Assert.False(ok);
        Assert.Null(call);
        Assert.False(string.IsNullOrWhiteSpace(error));
    }

    [Fact]
    public void RpcMessage_TryParseCall_RejectsWrongRpcVersion()
    {
        var message = new XdrWriter()
            .WriteUInt(1)
            .WriteUInt(0) // CALL
            .WriteUInt(1) // rpcvers != 2
            .WriteUInt(100003)
            .WriteUInt(3)
            .WriteUInt(0)
            .WriteUInt(0).WriteUInt(0)
            .WriteUInt(0).WriteUInt(0)
            .ToArray();

        var ok = RpcCall.TryParseCall(message, out _, out var error);

        Assert.False(ok);
        Assert.False(string.IsNullOrWhiteSpace(error));
    }

    [Fact]
    public void RpcMessage_TryParseCall_RejectsTruncatedMessage()
    {
        var full = BuildCall(1, 100003, 3, 0);
        var truncated = full[..^4];

        var ok = RpcCall.TryParseCall(truncated, out _, out var error);

        Assert.False(ok);
        Assert.False(string.IsNullOrWhiteSpace(error));
    }

    [Fact]
    public void RpcMessage_TryParseCall_RejectsUnsupportedAuthFlavor()
    {
        var message = BuildCall(1, 100003, 3, 0, credFlavor: 6);

        var ok = RpcCall.TryParseCall(message, out _, out var error);

        Assert.False(ok);
        Assert.False(string.IsNullOrWhiteSpace(error));
    }

    [Fact]
    public void RpcMessage_TryParseCall_RejectsOversizedAuthBody()
    {
        var message = BuildCall(1, 100003, 3, 0, credFlavor: 1, credBody: new byte[404]);

        var ok = RpcCall.TryParseCall(message, out _, out _);

        Assert.False(ok);
    }

    [Fact]
    public void RpcMessage_TryParseCall_RejectsNullOrEmpty()
    {
        Assert.False(RpcCall.TryParseCall(Array.Empty<byte>(), out _, out var error));
        Assert.False(string.IsNullOrWhiteSpace(error));

        Assert.False(RpcCall.TryParseCall(null!, out _, out _));
    }

    [Fact]
    public void RpcMessage_BuildReply_HasAcceptedHeaderAndResults()
    {
        var reply = RpcCall.BuildReply(0xA1B2C3D4, new byte[] { 1, 2, 3, 4 });

        Assert.Equal(28, reply.Length);
        Assert.Equal(0xA1B2C3D4u, ReadUInt(reply, 0));
        Assert.Equal(1u, ReadUInt(reply, 4));  // REPLY
        Assert.Equal(0u, ReadUInt(reply, 8));  // MSG_ACCEPTED
        Assert.Equal(0u, ReadUInt(reply, 12)); // verf AUTH_NONE
        Assert.Equal(0u, ReadUInt(reply, 16)); // verf len
        Assert.Equal(0u, ReadUInt(reply, 20)); // SUCCESS
        Assert.Equal(new byte[] { 1, 2, 3, 4 }, reply[24..28]);
    }

    [Fact]
    public void RpcMessage_BuildAcceptedReply_MatchesBuildReply()
    {
        var results = new byte[] { 9, 8, 7, 6, 5, 4, 3, 2 };

        Assert.Equal(
            RpcCall.BuildReply(5, results),
            RpcCall.BuildAcceptedReply(5, results));
    }

    [Fact]
    public void RpcMessage_BuildProgUnavailable_HasStatOne()
    {
        var reply = RpcCall.BuildProgUnavailable(11);

        Assert.Equal(24, reply.Length);
        Assert.Equal(11u, ReadUInt(reply, 0));
        Assert.Equal(1u, ReadUInt(reply, 4));
        Assert.Equal(0u, ReadUInt(reply, 8));
        Assert.Equal(0u, ReadUInt(reply, 12));
        Assert.Equal(0u, ReadUInt(reply, 16));
        Assert.Equal(1u, ReadUInt(reply, 20));
    }

    [Fact]
    public void RpcMessage_BuildProgMismatch_HasStatTwoAndRange()
    {
        var reply = RpcCall.BuildProgMismatch(12, 3, 3);

        Assert.Equal(32, reply.Length);
        Assert.Equal(12u, ReadUInt(reply, 0));
        Assert.Equal(1u, ReadUInt(reply, 4));
        Assert.Equal(2u, ReadUInt(reply, 20));
        Assert.Equal(3u, ReadUInt(reply, 24));
        Assert.Equal(3u, ReadUInt(reply, 28));
    }

    [Fact]
    public void RpcMessage_BuildProcUnavailable_HasStatThree()
    {
        var reply = RpcCall.BuildProcUnavailable(13);

        Assert.Equal(24, reply.Length);
        Assert.Equal(13u, ReadUInt(reply, 0));
        Assert.Equal(1u, ReadUInt(reply, 4));
        Assert.Equal(3u, ReadUInt(reply, 20));
    }

    [Fact]
    public void PathResolver_TryResolveMount_AcceptsRootExportAndChildren()
    {
        var root = CreateTempDir();
        try
        {
            var resolver = new NfsPathResolver(root, "osdeploy");

            Assert.True(resolver.TryResolveMount("/", out var r1));
            Assert.Equal("", r1);

            Assert.True(resolver.TryResolveMount("", out var r2));
            Assert.Equal("", r2);

            Assert.True(resolver.TryResolveMount("/osdeploy", out var r3));
            Assert.Equal("", r3);

            Assert.True(resolver.TryResolveMount("/OSDEPLOY/Kylin.iso", out var r4));
            Assert.Equal("Kylin.iso", r4);

            Assert.True(resolver.TryResolveMount("/osdeploy/sub/answer.img", out var r5));
            Assert.Equal("sub/answer.img", r5);
        }
        finally
        {
            Directory.Delete(root, recursive: true);
        }
    }

    [Fact]
    public void PathResolver_TryResolveMount_RejectsTraversalAndForeignPaths()
    {
        var root = CreateTempDir();
        try
        {
            var resolver = new NfsPathResolver(root, "osdeploy");

            Assert.False(resolver.TryResolveMount("/osdeploy/../etc", out _));
            Assert.False(resolver.TryResolveMount("/osdeploy/..", out _));
            Assert.False(resolver.TryResolveMount("/osdeploy/./Kylin.iso", out _));
            Assert.False(resolver.TryResolveMount("/other", out _));
            Assert.False(resolver.TryResolveMount("/etc/passwd", out _));
            Assert.False(resolver.TryResolveMount("/osdeploy\\Kylin.iso", out _));
            Assert.False(resolver.TryResolveMount("/osdeploy/a\\b", out _));
            Assert.False(resolver.TryResolveMount("/osdeploy/C:/Windows", out _));
            Assert.False(resolver.TryResolveMount("osdeploy/Kylin.iso", out _));
        }
        finally
        {
            Directory.Delete(root, recursive: true);
        }
    }

    [Fact]
    public void PathResolver_TryResolveChild_ResolvesExistingFileAndDirectory()
    {
        var root = CreateTempDir();
        try
        {
            File.WriteAllBytes(Path.Combine(root, "Kylin.iso"), new byte[] { 1, 2, 3 });
            Directory.CreateDirectory(Path.Combine(root, "sub"));
            File.WriteAllBytes(Path.Combine(root, "sub", "answer.img"), new byte[] { 4, 5, 6 });
            var resolver = new NfsPathResolver(root, "osdeploy");

            Assert.True(resolver.TryResolveChild("", "Kylin.iso", out var fileRel, out var fileIsDir));
            Assert.Equal("Kylin.iso", fileRel);
            Assert.False(fileIsDir);

            Assert.True(resolver.TryResolveChild("", "sub", out var dirRel, out var dirIsDir));
            Assert.Equal("sub", dirRel);
            Assert.True(dirIsDir);

            Assert.True(resolver.TryResolveChild("sub", "answer.img", out var nestedRel, out var nestedIsDir));
            Assert.Equal("sub/answer.img", nestedRel);
            Assert.False(nestedIsDir);
        }
        finally
        {
            Directory.Delete(root, recursive: true);
        }
    }

    [Fact]
    public void PathResolver_TryResolveChild_RejectsInvalidAndMissingNames()
    {
        var root = CreateTempDir();
        try
        {
            Directory.CreateDirectory(Path.Combine(root, "sub"));
            File.WriteAllBytes(Path.Combine(root, "a..b"), new byte[] { 1 });
            var resolver = new NfsPathResolver(root, "osdeploy");

            Assert.False(resolver.TryResolveChild("", "", out _, out _));
            Assert.False(resolver.TryResolveChild("", "..", out _, out _));
            Assert.False(resolver.TryResolveChild("", ".", out _, out _));
            Assert.False(resolver.TryResolveChild("", "sub/answer.img", out _, out _));
            Assert.False(resolver.TryResolveChild("", "sub\\answer.img", out _, out _));
            Assert.False(resolver.TryResolveChild("", "a..b", out _, out _));
            Assert.False(resolver.TryResolveChild("", "missing.iso", out _, out _));
            Assert.False(resolver.TryResolveChild("missing", "x", out _, out _));
        }
        finally
        {
            Directory.Delete(root, recursive: true);
        }
    }

    [Theory]
    [InlineData("Kylin.iso", true)]
    [InlineData("sub", true)]
    [InlineData("", false)]
    [InlineData(".", false)]
    [InlineData("..", false)]
    [InlineData("a..b", false)]
    [InlineData("a/b", false)]
    [InlineData("a\\b", false)]
    [InlineData("C:foo", false)]
    [InlineData("trailing.", false)]
    [InlineData("trailing ", false)]
    public void PathResolver_IsValidName_UsesUnifiedSegmentRules(string name, bool expected)
    {
        Assert.Equal(expected, NfsPathResolver.IsValidName(name));
    }

    [Fact]
    public void PathResolver_GetFullPath_CombinesRootAndRejectsEscapes()
    {
        var root = CreateTempDir();
        try
        {
            var resolver = new NfsPathResolver(root, "osdeploy");

            Assert.Equal(Path.GetFullPath(root), resolver.GetFullPath(""));
            Assert.Equal(
                Path.GetFullPath(Path.Combine(root, "sub", "a.iso")),
                resolver.GetFullPath("sub/a.iso"));

            Assert.Throws<ArgumentException>(() => resolver.GetFullPath("../outside"));
            Assert.Throws<ArgumentException>(() => resolver.GetFullPath("sub/../../outside"));
            Assert.Throws<ArgumentException>(() => resolver.GetFullPath("..\\outside"));
        }
        finally
        {
            Directory.Delete(root, recursive: true);
        }
    }

    [Fact]
    public void FileHandleStore_Produces32ByteDeterministicHandlesAndResolvesThem()
    {
        var store = new NfsFileHandleStore();

        var h1 = store.GetOrCreate("Kylin.iso");
        var h2 = store.GetOrCreate("Kylin.iso");
        var rootHandle = store.GetOrCreate("");

        Assert.Equal(32, h1.Length);
        Assert.Equal((byte)'N', h1[0]);
        Assert.Equal((byte)'F', h1[1]);
        Assert.Equal((byte)'S', h1[2]);
        Assert.Equal((byte)'3', h1[3]);
        Assert.Equal(h1, h2);
        Assert.NotEqual(h1, rootHandle);

        Assert.True(store.TryGetPath(h1, out var path));
        Assert.Equal("Kylin.iso", path);
        Assert.True(store.TryGetPath(rootHandle, out var rootPath));
        Assert.Equal("", rootPath);
    }

    [Fact]
    public void FileHandleStore_RejectsUnknownAndMalformedHandles()
    {
        var store = new NfsFileHandleStore();
        store.GetOrCreate("Kylin.iso");

        var unknown = new byte[32];
        "NFS3"u8.CopyTo(unknown);
        unknown[31] = 0x55;

        Assert.False(store.TryGetPath(unknown, out _));
        Assert.False(store.TryGetPath(new byte[31], out _));
        Assert.False(store.TryGetPath(new byte[32], out _)); // 魔数错误
        Assert.False(store.TryGetPath(Array.Empty<byte>(), out _));
    }

    [Fact]
    public void NfsAttributes_BuildFattr3_FileHasExpectedLayoutAndValues()
    {
        var root = CreateTempDir();
        try
        {
            var file = Path.Combine(root, "Kylin.iso");
            File.WriteAllBytes(file, new byte[1234]);
            // 三个时间设成不同值，断言 fattr3 尾部顺序为 atime / mtime / ctime（RFC 1813 §3.3.1）
            var atime = new DateTime(2026, 12, 20, 1, 2, 3, DateTimeKind.Utc);
            var mtime = new DateTime(2026, 12, 25, 4, 5, 6, DateTimeKind.Utc);
            var ctime = new DateTime(2026, 12, 27, 7, 8, 9, DateTimeKind.Utc);
            File.SetLastAccessTimeUtc(file, atime);
            File.SetLastWriteTimeUtc(file, mtime);
            File.SetCreationTimeUtc(file, ctime);

            var attr = NfsAttributes.BuildFattr3(file, "Kylin.iso", isDirectory: false);

            Assert.Equal(84, attr.Length);
            var r = new XdrReader(attr);
            Assert.Equal((uint)NfsProtocol.FtypeReg, r.ReadUInt());
            Assert.Equal(0x81A4u, r.ReadUInt());
            Assert.Equal(1u, r.ReadUInt());
            Assert.Equal(0u, r.ReadUInt()); // uid
            Assert.Equal(0u, r.ReadUInt()); // gid
            Assert.Equal(1234UL, r.ReadULong());
            Assert.Equal(1234UL, r.ReadULong());
            Assert.Equal(0u, r.ReadUInt()); // rdev
            Assert.Equal(0u, r.ReadUInt());
            Assert.Equal(1UL, r.ReadULong()); // fsid
            var fileId = r.ReadULong();
            Assert.Equal(NfsAttributes.GetFileId("Kylin.iso"), fileId);
            var atimeSeconds = (uint)new DateTimeOffset(atime).ToUnixTimeSeconds();
            var mtimeSeconds = (uint)new DateTimeOffset(mtime).ToUnixTimeSeconds();
            var ctimeSeconds = (uint)new DateTimeOffset(ctime).ToUnixTimeSeconds();
            Assert.NotEqual(atimeSeconds, mtimeSeconds);
            Assert.NotEqual(mtimeSeconds, ctimeSeconds);
            Assert.Equal(atimeSeconds, r.ReadUInt());
            Assert.Equal(0u, r.ReadUInt());
            Assert.Equal(mtimeSeconds, r.ReadUInt());
            Assert.Equal(0u, r.ReadUInt());
            Assert.Equal(ctimeSeconds, r.ReadUInt());
            Assert.Equal(0u, r.ReadUInt());
            Assert.Equal(0, r.Remaining);
        }
        finally
        {
            Directory.Delete(root, recursive: true);
        }
    }

    [Fact]
    public void NfsAttributes_BuildFattr3_DirectoryHasDirTypeAndMode()
    {
        var root = CreateTempDir();
        try
        {
            var attr = NfsAttributes.BuildFattr3(root, "", isDirectory: true);
            var r = new XdrReader(attr);

            Assert.Equal((uint)NfsProtocol.FtypeDir, r.ReadUInt());
            Assert.Equal(0x41EDu, r.ReadUInt());
            Assert.Equal(2u, r.ReadUInt());
        }
        finally
        {
            Directory.Delete(root, recursive: true);
        }
    }

    private static byte[] BuildCall(
        uint xid,
        uint program,
        uint version,
        uint procedure,
        byte[]? args = null,
        uint credFlavor = 0,
        byte[]? credBody = null)
    {
        var w = new XdrWriter();
        w.WriteUInt(xid);
        w.WriteUInt(0); // CALL
        w.WriteUInt(2); // rpcvers
        w.WriteUInt(program);
        w.WriteUInt(version);
        w.WriteUInt(procedure);
        w.WriteUInt(credFlavor);
        w.WriteOpaque(credBody ?? Array.Empty<byte>());
        w.WriteUInt(0); // verf AUTH_NONE
        w.WriteOpaque(Array.Empty<byte>());
        if (args is { Length: > 0 })
        {
            w.WriteFixedOpaque(args);
        }

        return w.ToArray();
    }

    private static uint ReadUInt(byte[] bytes, int offset)
    {
        return ((uint)bytes[offset] << 24)
            | ((uint)bytes[offset + 1] << 16)
            | ((uint)bytes[offset + 2] << 8)
            | bytes[offset + 3];
    }

    private static string CreateTempDir()
    {
        var dir = Path.Combine(Path.GetTempPath(), "aoto-nfs-test-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(dir);
        return dir;
    }
}
