using System.Diagnostics;
using AotoDevOpsGui.Core.Nfs;

namespace AotoDevOpsGui.Tests.Nfs;

public sealed class NfsTestFixture : IDisposable
{
    public const string ExportName = "osdeploy";
    public const int MountPort = 20048;
    public const int NfsPort = 2049;

    public string Root { get; }
    public NfsPathResolver Resolver { get; }
    public NfsFileHandleStore Handles { get; } = new();
    public byte[] RootHandle { get; }
    public byte[] FileHandle { get; }
    public byte[] SubHandle { get; }
    public byte[] SubFileHandle { get; }
    public byte[] BigFileHandle { get; }
    public PortmapHandler Portmap { get; }
    public MountHandler Mount { get; }
    public Nfs3Handler Nfs { get; }

    public byte[] IsoBytes { get; }
    public byte[] BigBytes { get; }
    public byte[] AnswerBytes { get; }

    public NfsTestFixture()
    {
        Root = Path.Combine(Path.GetTempPath(), "aoto-nfs-handlers-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(Root);
        Directory.CreateDirectory(Path.Combine(Root, "sub"));

        IsoBytes = MakeBytes(4096, 251);
        BigBytes = MakeBytes(1_200_000, 253);
        AnswerBytes = MakeBytes(1024, 257);

        File.WriteAllBytes(Path.Combine(Root, "Kylin.iso"), IsoBytes);
        File.WriteAllBytes(Path.Combine(Root, "big.bin"), BigBytes);
        File.WriteAllBytes(Path.Combine(Root, "sub", "answer.img"), AnswerBytes);

        Resolver = new NfsPathResolver(Root, ExportName);
        RootHandle = Handles.GetOrCreate("");
        FileHandle = Handles.GetOrCreate("Kylin.iso");
        SubHandle = Handles.GetOrCreate("sub");
        SubFileHandle = Handles.GetOrCreate("sub/answer.img");
        BigFileHandle = Handles.GetOrCreate("big.bin");
        Portmap = new PortmapHandler(MountPort, NfsPort);
        Mount = new MountHandler(Resolver, Handles, MountPort, NfsPort);
        Nfs = new Nfs3Handler(Resolver, Handles);
    }

    public void Dispose()
    {
        Nfs.Dispose();
        try
        {
            Directory.Delete(Root, recursive: true);
        }
        catch
        {
            // 临时目录清理失败不影响测试结果
        }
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

public sealed class NfsHandlersTests : IClassFixture<NfsTestFixture>
{
    private const uint Xid = 0x12345678;

    private readonly NfsTestFixture _f;

    public NfsHandlersTests(NfsTestFixture fixture)
    {
        _f = fixture;
    }

    // ---------------- portmapper ----------------

    [Fact]
    public void Portmap_Null_ReturnsEmptySuccess()
    {
        var reply = _f.Portmap.Handle(Call(NfsProtocol.RpcProgramPortmap, 2, 0));

        var results = Results(reply, 0);
        Assert.Empty(results);
    }

    [Theory]
    [InlineData(NfsProtocol.RpcProgramMount, 3, 6, NfsTestFixture.MountPort)]
    [InlineData(NfsProtocol.RpcProgramMount, 3, 17, NfsTestFixture.MountPort)]
    [InlineData(NfsProtocol.RpcProgramNfs, 3, 6, NfsTestFixture.NfsPort)]
    [InlineData(NfsProtocol.RpcProgramNfs, 3, 17, NfsTestFixture.NfsPort)]
    [InlineData(NfsProtocol.RpcProgramNfs, 2, 6, 0)]
    [InlineData(999999, 3, 6, 0)]
    [InlineData(NfsProtocol.RpcProgramNfs, 3, 1, 0)]
    public void Portmap_GetPort_ReturnsRegisteredPortOrZero(uint program, uint version, uint protocol, int expectedPort)
    {
        var args = new XdrWriter()
            .WriteUInt(program)
            .WriteUInt(version)
            .WriteUInt(protocol)
            .WriteUInt(0)
            .ToArray();

        var reply = _f.Portmap.Handle(Call(NfsProtocol.RpcProgramPortmap, 2, 3, args));

        var results = Results(reply, 0);
        Assert.Equal(4, results.Length);
        Assert.Equal((uint)expectedPort, new XdrReader(results).ReadUInt());
    }

    [Fact]
    public void Portmap_Dump_ReturnsEmptyList()
    {
        // portmap v2: NULL=0, SET=1, UNSET=2, GETPORT=3, DUMP=4, CALLIT=5
        var reply = _f.Portmap.Handle(Call(NfsProtocol.RpcProgramPortmap, 2, 4));

        var results = Results(reply, 0);
        Assert.Equal(new byte[] { 0, 0, 0, 0 }, results);
    }

    [Fact]
    public void Portmap_UnsetProcedure_ReturnsProcUnavailable()
    {
        var reply = _f.Portmap.Handle(Call(NfsProtocol.RpcProgramPortmap, 2, 2));

        Results(reply, 3);
    }

    [Fact]
    public void Portmap_UnknownProcedure_ReturnsProcUnavailable()
    {
        var reply = _f.Portmap.Handle(Call(NfsProtocol.RpcProgramPortmap, 2, 99));

        Results(reply, 3);
    }

    [Fact]
    public void Portmap_VersionMismatch_ReturnsProgMismatch()
    {
        var reply = _f.Portmap.Handle(Call(NfsProtocol.RpcProgramPortmap, 1, 0));

        var results = Results(reply, 2);
        var r = new XdrReader(results);
        Assert.Equal(2u, r.ReadUInt());
        Assert.Equal(2u, r.ReadUInt());
    }

    // ---------------- MOUNT v3 ----------------

    [Fact]
    public void Mount_Null_ReturnsEmptySuccess()
    {
        var reply = _f.Mount.Handle(Call(NfsProtocol.RpcProgramMount, 3, 0));

        Assert.Empty(Results(reply, 0));
    }

    [Theory]
    [InlineData("/", "")]
    [InlineData("", "")]
    [InlineData("/osdeploy", "")]
    [InlineData("/osdeploy/Kylin.iso", "Kylin.iso")]
    [InlineData("/osdeploy/sub/answer.img", "sub/answer.img")]
    public void Mount_Mnt_RootAndFilePaths_SucceedWith32ByteHandle(string dirPath, string expectedRelative)
    {
        var args = new XdrWriter().WriteString(dirPath).ToArray();

        var reply = _f.Mount.Handle(Call(NfsProtocol.RpcProgramMount, 3, 1, args));

        var results = Results(reply, 0);
        var r = new XdrReader(results);
        Assert.Equal((uint)NfsProtocol.Mount3Ok, r.ReadUInt());
        var handle = r.ReadOpaque();
        Assert.Equal(32, handle.Length);
        Assert.Equal("NFS3"u8.ToArray(), handle[..4]);
        Assert.Equal(2u, r.ReadUInt());
        Assert.Equal(0, r.ReadInt());
        Assert.Equal(1, r.ReadInt());
        Assert.Equal(0, r.Remaining);

        Assert.True(_f.Handles.TryGetPath(handle, out var resolved));
        Assert.Equal(expectedRelative, resolved);
    }

    [Theory]
    [InlineData("/osdeploy/../etc")]
    [InlineData("/osdeploy/..")]
    [InlineData("/other")]
    [InlineData("/osdeploy\\Kylin.iso")]
    [InlineData("osdeploy/Kylin.iso")]
    public void Mount_Mnt_TraversalOrForeignPath_ReturnsAcces(string dirPath)
    {
        var args = new XdrWriter().WriteString(dirPath).ToArray();

        var reply = _f.Mount.Handle(Call(NfsProtocol.RpcProgramMount, 3, 1, args));

        var results = Results(reply, 0);
        Assert.Equal(4, results.Length);
        Assert.Equal((uint)NfsProtocol.Mount3ErrAcces, new XdrReader(results).ReadUInt());
    }

    [Fact]
    public void Mount_Mnt_MissingPath_ReturnsNoEnt()
    {
        var args = new XdrWriter().WriteString("/osdeploy/missing.iso").ToArray();

        var reply = _f.Mount.Handle(Call(NfsProtocol.RpcProgramMount, 3, 1, args));

        var results = Results(reply, 0);
        Assert.Equal(4, results.Length);
        Assert.Equal((uint)NfsProtocol.Mount3ErrNoEnt, new XdrReader(results).ReadUInt());
    }

    [Theory]
    [InlineData(new byte[0])]
    [InlineData(new byte[] { 0, 0, 0, 10, 1, 2 })]
    [InlineData(new byte[] { 0xFF, 0xFF, 0xFF, 0xFF })]
    public void Mount_Mnt_MalformedArgs_DoesNotThrow(byte[] args)
    {
        var reply = _f.Mount.Handle(Call(NfsProtocol.RpcProgramMount, 3, 1, args));

        var results = Results(reply, 0);
        Assert.Equal(4, results.Length);
        Assert.Equal((uint)NfsProtocol.Mount3ErrServerFault, new XdrReader(results).ReadUInt());
    }

    [Fact]
    public void Mount_Umount_ReturnsOk()
    {
        var args = new XdrWriter().WriteString("/osdeploy").ToArray();

        var reply = _f.Mount.Handle(Call(NfsProtocol.RpcProgramMount, 3, 3, args));

        var results = Results(reply, 0);
        Assert.Equal(new byte[] { 0, 0, 0, 0 }, results);
    }

    [Fact]
    public void Mount_Export_ReturnsEmptyList()
    {
        var reply = _f.Mount.Handle(Call(NfsProtocol.RpcProgramMount, 3, 5));

        var results = Results(reply, 0);
        Assert.Equal(new byte[] { 0, 0, 0, 0 }, results);
    }

    [Fact]
    public void Mount_UnknownProcedure_ReturnsProcUnavailable()
    {
        var reply = _f.Mount.Handle(Call(NfsProtocol.RpcProgramMount, 3, 4));

        Results(reply, 3);
    }

    [Fact]
    public void Mount_VersionMismatch_ReturnsProgMismatch()
    {
        var reply = _f.Mount.Handle(Call(NfsProtocol.RpcProgramMount, 1, 0));

        var results = Results(reply, 2);
        var r = new XdrReader(results);
        Assert.Equal(3u, r.ReadUInt());
        Assert.Equal(3u, r.ReadUInt());
    }

    // ---------------- NFSv3 ----------------

    [Fact]
    public void Nfs_Null_ReturnsEmptySuccess()
    {
        var reply = _f.Nfs.Handle(Call(NfsProtocol.RpcProgramNfs, 3, 0));

        Assert.Empty(Results(reply, 0));
    }

    [Fact]
    public void Nfs_GetAttr_FileAndDirectory()
    {
        var fileReply = _f.Nfs.Handle(Call(NfsProtocol.RpcProgramNfs, 3, 1, HandleArgs(_f.FileHandle)));
        var fileResults = Results(fileReply, 0);
        Assert.Equal(88, fileResults.Length);
        var fr = new XdrReader(fileResults);
        Assert.Equal(0u, fr.ReadUInt());
        Assert.Equal((uint)NfsProtocol.FtypeReg, fr.ReadUInt());
        Assert.Equal(0x81A4u, fr.ReadUInt());
        Assert.Equal(1u, fr.ReadUInt());
        Assert.Equal(0u, fr.ReadUInt());
        Assert.Equal(0u, fr.ReadUInt());
        Assert.Equal((ulong)_f.IsoBytes.Length, fr.ReadULong());

        var dirReply = _f.Nfs.Handle(Call(NfsProtocol.RpcProgramNfs, 3, 1, HandleArgs(_f.RootHandle)));
        var dirResults = Results(dirReply, 0);
        var dr = new XdrReader(dirResults);
        Assert.Equal(0u, dr.ReadUInt());
        Assert.Equal((uint)NfsProtocol.FtypeDir, dr.ReadUInt());
        Assert.Equal(0x41EDu, dr.ReadUInt());
    }

    [Fact]
    public void Nfs_GetAttr_UnknownHandle_ReturnsNoEntWithoutBody()
    {
        var reply = _f.Nfs.Handle(Call(NfsProtocol.RpcProgramNfs, 3, 1, HandleArgs(UnknownHandle())));

        var results = Results(reply, 0);
        Assert.Equal(4, results.Length);
        Assert.Equal((uint)NfsProtocol.Nfs3ErrNoEnt, new XdrReader(results).ReadUInt());
    }

    [Theory]
    [InlineData(new byte[0])]
    [InlineData(new byte[] { 0, 0, 0, 5, 1, 2, 3, 4 })]
    public void Nfs_GetAttr_MalformedArgs_ReturnsInvalWithoutThrowing(byte[] args)
    {
        var reply = _f.Nfs.Handle(Call(NfsProtocol.RpcProgramNfs, 3, 1, args));

        var results = Results(reply, 0);
        Assert.Equal(4, results.Length);
        Assert.Equal((uint)NfsProtocol.Nfs3ErrInval, new XdrReader(results).ReadUInt());
    }

    [Fact]
    public void Nfs_Lookup_FileAndDirectory_Success()
    {
        var fileReply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            3,
            LookupArgs(_f.RootHandle, "Kylin.iso")));
        var fileResults = Results(fileReply, 0);
        var fr = new XdrReader(fileResults);
        Assert.Equal(0u, fr.ReadUInt());
        var handle = fr.ReadOpaque();
        Assert.Equal(_f.FileHandle, handle);
        Assert.True(fr.ReadBool()); // obj_attributes
        Assert.Equal((uint)NfsProtocol.FtypeReg, fr.ReadUInt());
        var objAttr = fr.ReadFixedOpaque(80);
        Assert.Equal(80, objAttr.Length);
        Assert.True(fr.ReadBool()); // dir_attributes
        Assert.Equal((uint)NfsProtocol.FtypeDir, fr.ReadUInt());
        Assert.Equal(80, fr.ReadFixedOpaque(80).Length);
        Assert.Equal(0, fr.Remaining);

        var dirReply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            3,
            LookupArgs(_f.RootHandle, "sub")));
        var dr = new XdrReader(Results(dirReply, 0));
        Assert.Equal(0u, dr.ReadUInt());
        Assert.Equal(_f.SubHandle, dr.ReadOpaque());
    }

    [Theory]
    [InlineData("")]
    [InlineData(".")]
    [InlineData("..")]
    [InlineData("../etc")]
    [InlineData("sub/answer.img")]
    [InlineData("sub\\answer.img")]
    [InlineData("C:foo")]
    public void Nfs_Lookup_InvalidName_ReturnsAccesWithPostOpAttrFalse(string name)
    {
        var reply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            3,
            LookupArgs(_f.RootHandle, name)));

        var results = Results(reply, 0);
        Assert.Equal(8, results.Length);
        var r = new XdrReader(results);
        Assert.Equal((uint)NfsProtocol.Nfs3ErrAcces, r.ReadUInt());
        Assert.False(r.ReadBool());
        Assert.Equal(0, r.Remaining);
    }

    [Fact]
    public void Nfs_Lookup_Missing_ReturnsNoEntWithPostOpAttrFalse()
    {
        var reply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            3,
            LookupArgs(_f.RootHandle, "missing.iso")));

        var results = Results(reply, 0);
        var r = new XdrReader(results);
        Assert.Equal((uint)NfsProtocol.Nfs3ErrNoEnt, r.ReadUInt());
        Assert.False(r.ReadBool());
        Assert.Equal(0, r.Remaining);
    }

    [Fact]
    public void Nfs_Lookup_OnFile_ReturnsNotDir()
    {
        var reply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            3,
            LookupArgs(_f.FileHandle, "Kylin.iso")));

        var results = Results(reply, 0);
        var r = new XdrReader(results);
        Assert.Equal((uint)NfsProtocol.Nfs3ErrNotDir, r.ReadUInt());
        Assert.False(r.ReadBool());
        Assert.Equal(0, r.Remaining);
    }

    [Fact]
    public void Nfs_Lookup_TruncatedArgs_ReturnsInvalWithPostOpAttrFalse()
    {
        var reply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            3,
            HandleArgs(_f.RootHandle)));

        var results = Results(reply, 0);
        var r = new XdrReader(results);
        Assert.Equal((uint)NfsProtocol.Nfs3ErrInval, r.ReadUInt());
        Assert.False(r.ReadBool());
        Assert.Equal(0, r.Remaining);
    }

    [Fact]
    public void Nfs_Lookup_NameTooLong_ReturnsNameTooLongWithPostOpAttrFalse()
    {
        var name = new string('a', 256);
        var reply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            3,
            LookupArgs(_f.RootHandle, name)));

        var results = Results(reply, 0);
        Assert.Equal(8, results.Length);
        var r = new XdrReader(results);
        Assert.Equal((uint)NfsProtocol.Nfs3ErrNameTooLong, r.ReadUInt());
        Assert.False(r.ReadBool());
        Assert.Equal(0, r.Remaining);
    }

    [Fact]
    public void Nfs_LookupAndMount_RejectJunctionUnderExportRoot()
    {
        var root = Path.Combine(Path.GetTempPath(), "aoto-nfs-junction-" + Guid.NewGuid().ToString("N"));
        var outside = Path.Combine(Path.GetTempPath(), "aoto-nfs-outside-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(root);
        Directory.CreateDirectory(outside);
        var junction = Path.Combine(root, "linkdir");
        try
        {
            File.WriteAllText(Path.Combine(outside, "secret.txt"), "secret");
            if (!TryCreateJunction(junction, outside))
            {
                return; // 当前环境无法创建 junction，跳过该断言
            }

            var resolver = new NfsPathResolver(root, "osdeploy");
            var handles = new NfsFileHandleStore();
            var rootHandle = handles.GetOrCreate("");
            using var nfs = new Nfs3Handler(resolver, handles);

            var lookupReply = nfs.Handle(Call(
                NfsProtocol.RpcProgramNfs,
                3,
                3,
                LookupArgs(rootHandle, "linkdir")));
            var lookupResults = Results(lookupReply, 0);
            var lookup = new XdrReader(lookupResults);
            var lookupStatus = lookup.ReadUInt();
            Assert.True(
                lookupStatus == NfsProtocol.Nfs3ErrAcces || lookupStatus == NfsProtocol.Nfs3ErrNoEnt,
                $"LOOKUP 应拒绝 junction，实际状态 {lookupStatus}");
            Assert.False(lookup.ReadBool());
            Assert.Equal(0, lookup.Remaining);

            var mount = new MountHandler(resolver, handles, NfsTestFixture.MountPort, NfsTestFixture.NfsPort);
            var mntReply = mount.Handle(Call(
                NfsProtocol.RpcProgramMount,
                3,
                1,
                new XdrWriter().WriteString("/osdeploy/linkdir").ToArray()));
            var mntResults = Results(mntReply, 0);
            Assert.Equal(4, mntResults.Length);
            Assert.Equal((uint)NfsProtocol.Mount3ErrAcces, new XdrReader(mntResults).ReadUInt());
        }
        finally
        {
            try
            {
                if (Directory.Exists(junction))
                {
                    Directory.Delete(junction);
                }
            }
            catch
            {
                // 清理失败忽略
            }

            try
            {
                Directory.Delete(root, recursive: true);
            }
            catch
            {
                // 清理失败忽略
            }

            try
            {
                Directory.Delete(outside, recursive: true);
            }
            catch
            {
                // 清理失败忽略
            }
        }
    }

    [Fact]
    public void Nfs_Access_FileGrantsOnlyRead()
    {
        // 请求 READ|LOOKUP|MODIFY|DELETE|EXECUTE = 0x37
        var args = new XdrWriter().WriteOpaque(_f.FileHandle).WriteUInt(0x37).ToArray();

        var reply = _f.Nfs.Handle(Call(NfsProtocol.RpcProgramNfs, 3, 4, args));

        var results = Results(reply, 0);
        var r = new XdrReader(results);
        Assert.Equal(0u, r.ReadUInt());
        Assert.True(r.ReadBool());
        Assert.Equal((uint)NfsProtocol.FtypeReg, r.ReadUInt());
        Assert.Equal(80, r.ReadFixedOpaque(80).Length);
        var access = r.ReadUInt();
        Assert.Equal(0x01u, access); // 普通文件（mode 0x81A4）仅授予 READ
        Assert.Equal(0u, access & 0x02u); // LOOKUP 不授予
        Assert.Equal(0u, access & 0x04u); // MODIFY 不授予
        Assert.Equal(0u, access & 0x10u); // DELETE 不授予
        Assert.Equal(0u, access & 0x20u); // EXECUTE 不授予
        Assert.Equal(0, r.Remaining);
    }

    [Fact]
    public void Nfs_Access_DirectoryGrantsReadLookupExecute()
    {
        var args = new XdrWriter().WriteOpaque(_f.RootHandle).WriteUInt(0x37).ToArray();

        var reply = _f.Nfs.Handle(Call(NfsProtocol.RpcProgramNfs, 3, 4, args));

        var results = Results(reply, 0);
        var r = new XdrReader(results);
        Assert.Equal(0u, r.ReadUInt());
        Assert.True(r.ReadBool());
        Assert.Equal((uint)NfsProtocol.FtypeDir, r.ReadUInt());
        Assert.Equal(80, r.ReadFixedOpaque(80).Length);
        var access = r.ReadUInt();
        Assert.Equal(0x23u, access); // READ|LOOKUP|EXECUTE
        Assert.Equal(0u, access & 0x04u); // MODIFY 不授予
        Assert.Equal(0u, access & 0x10u); // DELETE 不授予
        Assert.Equal(0, r.Remaining);
    }

    [Fact]
    public void Nfs_Access_UnknownHandle_ReturnsNoEntWithPostOpAttrFalse()
    {
        var args = new XdrWriter().WriteOpaque(UnknownHandle()).WriteUInt(1).ToArray();

        var reply = _f.Nfs.Handle(Call(NfsProtocol.RpcProgramNfs, 3, 4, args));

        var r = new XdrReader(Results(reply, 0));
        Assert.Equal((uint)NfsProtocol.Nfs3ErrNoEnt, r.ReadUInt());
        Assert.False(r.ReadBool());
        Assert.Equal(0, r.Remaining);
    }

    [Fact]
    public void Nfs_Read_FullFile_ReturnsExactBytesAndEof()
    {
        var reply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            6,
            ReadArgs(_f.FileHandle, 0, 8192)));

        var read = ParseReadOk(Results(reply, 0));
        Assert.Equal((uint)_f.IsoBytes.Length, read.Count);
        Assert.True(read.Eof);
        Assert.Equal(_f.IsoBytes, read.Data);
    }

    [Fact]
    public void Nfs_Read_PartialAndTail()
    {
        var middleReply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            6,
            ReadArgs(_f.FileHandle, 100, 50)));
        var middle = ParseReadOk(Results(middleReply, 0));
        Assert.Equal(50u, middle.Count);
        Assert.False(middle.Eof);
        Assert.Equal(_f.IsoBytes[100..150], middle.Data);

        var tailReply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            6,
            ReadArgs(_f.FileHandle, (ulong)_f.IsoBytes.Length - 10, 50)));
        var tail = ParseReadOk(Results(tailReply, 0));
        Assert.Equal(10u, tail.Count);
        Assert.True(tail.Eof);
        Assert.Equal(_f.IsoBytes[^10..], tail.Data);
    }

    [Fact]
    public void Nfs_Read_OffsetBeyondEnd_ReturnsEmptyDataAndEof()
    {
        var reply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            6,
            ReadArgs(_f.FileHandle, (ulong)_f.IsoBytes.Length, 4096)));

        var read = ParseReadOk(Results(reply, 0));
        Assert.Equal(0u, read.Count);
        Assert.True(read.Eof);
        Assert.Empty(read.Data);

        var hugeOffsetReply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            6,
            ReadArgs(_f.FileHandle, ulong.MaxValue, 4096)));
        var huge = ParseReadOk(Results(hugeOffsetReply, 0));
        Assert.Equal(0u, huge.Count);
        Assert.True(huge.Eof);
        Assert.Empty(huge.Data);
    }

    [Fact]
    public void Nfs_Read_CountGreaterThanOneMegabyte_IsCappedAt1MB()
    {
        var reply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            6,
            ReadArgs(_f.BigFileHandle, 0, 2_000_000)));

        var read = ParseReadOk(Results(reply, 0));
        Assert.Equal(1_048_576u, read.Count);
        Assert.False(read.Eof);
        Assert.Equal(1_048_576, read.Data.Length);
        Assert.Equal(_f.BigBytes[..1_048_576], read.Data);
    }

    [Fact]
    public void Nfs_Read_Directory_ReturnsIsDirWithPostOpAttrFalse()
    {
        var reply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            6,
            ReadArgs(_f.RootHandle, 0, 100)));

        var results = Results(reply, 0);
        var r = new XdrReader(results);
        Assert.Equal((uint)NfsProtocol.Nfs3ErrIsDir, r.ReadUInt());
        Assert.False(r.ReadBool());
        Assert.Equal(0, r.Remaining);
    }

    [Fact]
    public void Nfs_Read_UnknownHandle_ReturnsNoEntWithPostOpAttrFalse()
    {
        var reply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            6,
            ReadArgs(UnknownHandle(), 0, 100)));

        var r = new XdrReader(Results(reply, 0));
        Assert.Equal((uint)NfsProtocol.Nfs3ErrNoEnt, r.ReadUInt());
        Assert.False(r.ReadBool());
        Assert.Equal(0, r.Remaining);
    }

    [Theory]
    [InlineData(new byte[0])]
    [InlineData(new byte[] { 0, 0, 0, 4, 1, 2, 3, 4 })]
    public void Nfs_Read_TruncatedArgs_ReturnsInvalWithPostOpAttrFalse(byte[] args)
    {
        var reply = _f.Nfs.Handle(Call(NfsProtocol.RpcProgramNfs, 3, 6, args));

        var r = new XdrReader(Results(reply, 0));
        Assert.Equal((uint)NfsProtocol.Nfs3ErrInval, r.ReadUInt());
        Assert.False(r.ReadBool());
        Assert.Equal(0, r.Remaining);
    }

    [Theory]
    [InlineData(2, 12)]  // SETATTR: status + wcc_data
    [InlineData(7, 12)]  // WRITE: status + wcc_data
    [InlineData(8, 12)]  // CREATE: status + wcc_data
    [InlineData(9, 12)]  // MKDIR: status + wcc_data
    [InlineData(10, 12)] // SYMLINK: status + wcc_data
    [InlineData(11, 12)] // MKNOD: status + wcc_data
    [InlineData(12, 12)] // REMOVE: status + wcc_data
    [InlineData(13, 12)] // RMDIR: status + wcc_data
    [InlineData(14, 20)] // RENAME: status + source_wcc + target_wcc
    [InlineData(15, 16)] // LINK: status + post_op_attr + linkdir_wcc
    public void Nfs_WriteLikeProcedures_ReturnRofsWithSpecFailureBody(uint procedure, int expectedLength)
    {
        var reply = _f.Nfs.Handle(Call(NfsProtocol.RpcProgramNfs, 3, procedure, new byte[16]));

        var results = Results(reply, 0);
        Assert.Equal(expectedLength, results.Length);
        Assert.Equal((uint)NfsProtocol.Nfs3ErrRofs, new XdrReader(results).ReadUInt());
        Assert.All(results[4..], b => Assert.Equal(0, b));
    }

    [Fact]
    public void Nfs_ReadLink_ReturnsInvalWithPostOpAttrFalse()
    {
        var reply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            5,
            HandleArgs(_f.FileHandle)));

        var results = Results(reply, 0);
        var r = new XdrReader(results);
        Assert.Equal((uint)NfsProtocol.Nfs3ErrInval, r.ReadUInt());
        Assert.False(r.ReadBool());
        Assert.Equal(0, r.Remaining);
    }

    [Fact]
    public void Nfs_Readdir_ListsSortedEntries()
    {
        var reply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            16,
            ReaddirArgs(_f.RootHandle, 0, 8192)));

        var listing = ParseReaddirOk(Results(reply, 0));
        Assert.Equal(new[] { "Kylin.iso", "big.bin", "sub" }, listing.Select(e => e.Name).ToArray());
        Assert.Equal(new ulong[] { 1, 2, 3 }, listing.Select(e => e.Cookie).ToArray());
        Assert.Equal(NfsAttributes.GetFileId("Kylin.iso"), listing[0].FileId);
        Assert.Equal(NfsAttributes.GetFileId("sub"), listing[2].FileId);
    }

    [Fact]
    public void Nfs_Readdir_CookiePagination()
    {
        var secondReply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            16,
            ReaddirArgs(_f.RootHandle, 1, 8192)));
        var second = ParseReaddirOk(Results(secondReply, 0));
        Assert.Equal(new[] { "big.bin", "sub" }, second.Select(e => e.Name).ToArray());

        var lastReply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            16,
            ReaddirArgs(_f.RootHandle, 3, 8192)));
        var last = ParseReaddirOk(Results(lastReply, 0));
        Assert.Empty(last);
    }

    [Fact]
    public void Nfs_ReaddirPlus_IncludesAttributesAndHandles()
    {
        var reply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            17,
            ReaddirArgs(_f.RootHandle, 0, 16384)));

        var results = Results(reply, 0);
        var r = new XdrReader(results);
        Assert.Equal(0u, r.ReadUInt());
        Assert.True(r.ReadBool());
        Assert.Equal(84, r.ReadFixedOpaque(84).Length);
        Assert.Equal(8, r.ReadFixedOpaque(8).Length);

        var names = new List<string>();
        while (true)
        {
            if (!r.ReadBool())
            {
                break;
            }

            var fileId = r.ReadULong();
            var name = r.ReadString();
            var cookie = r.ReadULong();
            Assert.True(r.ReadBool()); // name_attributes
            var attr = new XdrReader(r.ReadFixedOpaque(84));
            var type = attr.ReadUInt();
            Assert.True(r.ReadBool()); // name_handle
            var handle = r.ReadOpaque();
            Assert.Equal(32, handle.Length);
            Assert.Equal(NfsAttributes.GetFileId(name), fileId);
            Assert.True(cookie >= 1);
            Assert.True(type is NfsProtocol.FtypeReg or NfsProtocol.FtypeDir);
            names.Add(name);
        }

        Assert.Equal(0, r.Remaining);
        Assert.Equal(new[] { "Kylin.iso", "big.bin", "sub" }, names.ToArray());
    }

    [Theory]
    [InlineData(16u)]
    [InlineData(17u)]
    public void Nfs_Readdir_CountZero_ReturnsEmptyList(uint procedure)
    {
        var reply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            procedure,
            ReaddirArgs(_f.RootHandle, 0, 0)));

        var results = Results(reply, 0);
        var names = procedure == 16
            ? ParseReaddirOk(results).Select(e => e.Name).ToArray()
            : ParseReaddirPlusOk(results).Select(e => e.Name).ToArray();
        Assert.Empty(names);
    }

    [Fact]
    public void Nfs_Readdir_SmallCount_TruncatesAndResumesByCookie()
    {
        // 三条目录项 + 终止符共 100 字节：80 字节只能容纳前两条（36+32+4=72），"sub" 需凭 cookie 续读
        const uint smallCount = 80;
        var firstReply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            16,
            ReaddirArgs(_f.RootHandle, 0, smallCount)));
        var firstResults = Results(firstReply, 0);
        var first = ParseReaddirOk(firstResults);
        Assert.Equal(new[] { "Kylin.iso", "big.bin" }, first.Select(e => e.Name).ToArray());
        Assert.True((ulong)(firstResults.Length - 100) <= smallCount, "目录项字节数不应超过 count");

        var resumeReply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            16,
            ReaddirArgs(_f.RootHandle, first[^1].Cookie, smallCount)));
        var resumeResults = Results(resumeReply, 0);
        var resume = ParseReaddirOk(resumeResults);
        Assert.Equal(new[] { "sub" }, resume.Select(e => e.Name).ToArray());
        Assert.True((ulong)(resumeResults.Length - 100) <= smallCount);
    }

    [Fact]
    public void Nfs_ReaddirPlus_SmallCount_TruncatesAndResumesByCookie()
    {
        const uint smallCount = 200;
        var firstReply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            17,
            ReaddirArgs(_f.RootHandle, 0, smallCount)));
        var firstResults = Results(firstReply, 0);
        var first = ParseReaddirPlusOk(firstResults);
        Assert.Equal(new[] { "Kylin.iso" }, first.Select(e => e.Name).ToArray());
        Assert.True((ulong)(firstResults.Length - 100) <= smallCount, "目录项字节数不应超过 count");

        var resumeReply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            17,
            ReaddirArgs(_f.RootHandle, first[^1].Cookie, 1000)));
        var resume = ParseReaddirPlusOk(Results(resumeReply, 0));
        Assert.Equal(new[] { "big.bin", "sub" }, resume.Select(e => e.Name).ToArray());
    }

    [Fact]
    public void Nfs_Readdir_TruncatedArgs_ReturnsInvalWithPostOpAttrFalse()
    {
        var reply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            16,
            HandleArgs(_f.RootHandle)));

        var r = new XdrReader(Results(reply, 0));
        Assert.Equal((uint)NfsProtocol.Nfs3ErrInval, r.ReadUInt());
        Assert.False(r.ReadBool());
        Assert.Equal(0, r.Remaining);
    }

    [Fact]
    public void Nfs_FsStat_ReturnsExpectedLayout()
    {
        var reply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            18,
            HandleArgs(_f.RootHandle)));

        var results = Results(reply, 0);
        Assert.Equal(144, results.Length);
        var r = new XdrReader(results);
        Assert.Equal(0u, r.ReadUInt());
        Assert.True(r.ReadBool());
        Assert.Equal((uint)NfsProtocol.FtypeDir, r.ReadUInt());
        Assert.Equal(80, r.ReadFixedOpaque(80).Length);
        var tbytes = r.ReadULong();
        var fbytes = r.ReadULong();
        var abytes = r.ReadULong();
        var tfiles = r.ReadULong();
        var ffiles = r.ReadULong();
        var afiles = r.ReadULong();
        var invarsec = r.ReadUInt();
        Assert.True(tbytes > 0);
        Assert.True(fbytes <= tbytes);
        Assert.True(abytes <= fbytes);
        Assert.True(ffiles <= tfiles);
        Assert.True(afiles <= ffiles);
        Assert.Equal(0u, invarsec);
        Assert.Equal(0, r.Remaining);
    }

    [Fact]
    public void Nfs_FsInfo_ReturnsExpectedFields()
    {
        var reply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            19,
            HandleArgs(_f.RootHandle)));

        var results = Results(reply, 0);
        Assert.Equal(140, results.Length);
        var r = new XdrReader(results);
        Assert.Equal(0u, r.ReadUInt());
        Assert.True(r.ReadBool());
        Assert.Equal(84, r.ReadFixedOpaque(84).Length);
        Assert.Equal(1_048_576u, r.ReadUInt());
        Assert.Equal(65_536u, r.ReadUInt());
        Assert.Equal(4_096u, r.ReadUInt());
        Assert.Equal(0u, r.ReadUInt());
        Assert.Equal(0u, r.ReadUInt());
        Assert.Equal(0u, r.ReadUInt());
        Assert.Equal(8_192u, r.ReadUInt());
        Assert.Equal(0x7FFFFFFFFFFFFFFFUL, r.ReadULong());
        Assert.Equal(0u, r.ReadUInt());
        Assert.Equal(1u, r.ReadUInt());
        Assert.Equal(0x0000001Bu, r.ReadUInt());
        Assert.Equal(0, r.Remaining);
    }

    [Fact]
    public void Nfs_PathConf_ReturnsExpectedFields()
    {
        var reply = _f.Nfs.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            20,
            HandleArgs(_f.RootHandle)));

        var results = Results(reply, 0);
        Assert.Equal(116, results.Length);
        var r = new XdrReader(results);
        Assert.Equal(0u, r.ReadUInt());
        Assert.True(r.ReadBool());
        Assert.Equal(84, r.ReadFixedOpaque(84).Length);
        Assert.Equal(32_000u, r.ReadUInt());
        Assert.Equal(255u, r.ReadUInt());
        Assert.True(r.ReadBool()); // no_trunc
        Assert.True(r.ReadBool()); // chown_restricted
        Assert.True(r.ReadBool()); // case_insensitive
        Assert.True(r.ReadBool()); // case_preserving
        Assert.Equal(0, r.Remaining);
    }

    [Fact]
    public void Nfs_Commit_ReturnsOkWithVerf()
    {
        var args = new XdrWriter()
            .WriteOpaque(_f.FileHandle)
            .WriteULong(0)
            .WriteUInt(0)
            .ToArray();

        var reply = _f.Nfs.Handle(Call(NfsProtocol.RpcProgramNfs, 3, 21, args));

        var results = Results(reply, 0);
        Assert.Equal(20, results.Length);
        var r = new XdrReader(results);
        Assert.Equal(0u, r.ReadUInt());
        Assert.False(r.ReadBool()); // pre_op_attr.sizechanged
        Assert.False(r.ReadBool()); // post_op_attr.attributes_follow
        Assert.Equal(8, r.ReadFixedOpaque(8).Length);
        Assert.Equal(0, r.Remaining);
    }

    [Theory]
    [InlineData(16u)]
    [InlineData(17u)]
    [InlineData(18u)]
    [InlineData(19u)]
    [InlineData(20u)]
    public void Nfs_DirectoryAndFsProcedures_UnknownHandle_ReturnNoEntWithPostOpAttrFalse(uint procedure)
    {
        var args = procedure is 16 or 17
            ? ReaddirArgs(UnknownHandle(), 0, 4096)
            : HandleArgs(UnknownHandle());

        var reply = _f.Nfs.Handle(Call(NfsProtocol.RpcProgramNfs, 3, procedure, args));

        var r = new XdrReader(Results(reply, 0));
        Assert.Equal((uint)NfsProtocol.Nfs3ErrNoEnt, r.ReadUInt());
        Assert.False(r.ReadBool());
        Assert.Equal(0, r.Remaining);
    }

    [Fact]
    public void Nfs_FsInfo_EmptyArgs_ReturnsInvalWithPostOpAttrFalse()
    {
        var reply = _f.Nfs.Handle(Call(NfsProtocol.RpcProgramNfs, 3, 19, Array.Empty<byte>()));

        var r = new XdrReader(Results(reply, 0));
        Assert.Equal((uint)NfsProtocol.Nfs3ErrInval, r.ReadUInt());
        Assert.False(r.ReadBool());
        Assert.Equal(0, r.Remaining);
    }

    [Fact]
    public void Nfs_VersionMismatch_ReturnsProgMismatch()
    {
        var reply = _f.Nfs.Handle(Call(NfsProtocol.RpcProgramNfs, 2, 0));

        var results = Results(reply, 2);
        var r = new XdrReader(results);
        Assert.Equal(3u, r.ReadUInt());
        Assert.Equal(3u, r.ReadUInt());
    }

    [Fact]
    public void Nfs_UnknownProcedure_ReturnsProcUnavailable()
    {
        var reply = _f.Nfs.Handle(Call(NfsProtocol.RpcProgramNfs, 3, 99));

        Results(reply, 3);
    }

    [Fact]
    public void Nfs_Dispose_IsIdempotentAndReleasesCachedStreams()
    {
        var resolver = new NfsPathResolver(_f.Root, NfsTestFixture.ExportName);
        var handles = new NfsFileHandleStore();
        var fileHandle = handles.GetOrCreate("Kylin.iso");
        var handler = new Nfs3Handler(resolver, handles);

        var readReply = handler.Handle(Call(
            NfsProtocol.RpcProgramNfs,
            3,
            6,
            ReadArgs(fileHandle, 0, 64)));
        var read = ParseReadOk(Results(readReply, 0));
        Assert.Equal(64, read.Data.Length);

        handler.Dispose();
        handler.Dispose(); // 重复释放安全
    }

    // ---------------- helpers ----------------

    private static RpcCall Call(uint program, uint version, uint procedure, byte[]? args = null)
    {
        return new RpcCall
        {
            Xid = Xid,
            Program = program,
            Version = version,
            Procedure = procedure,
            Args = args ?? Array.Empty<byte>(),
        };
    }

    private static byte[] Results(byte[] reply, uint expectedAcceptStat)
    {
        Assert.True(reply.Length >= 24, $"RPC 回复过短：{reply.Length}");
        Assert.Equal(Xid, ReadUInt(reply, 0));
        Assert.Equal(1u, ReadUInt(reply, 4));  // REPLY
        Assert.Equal(0u, ReadUInt(reply, 8));  // MSG_ACCEPTED
        Assert.Equal(0u, ReadUInt(reply, 12)); // verf AUTH_NONE
        Assert.Equal(0u, ReadUInt(reply, 16)); // verf len
        Assert.Equal(expectedAcceptStat, ReadUInt(reply, 20));
        return reply[24..];
    }

    private static byte[] HandleArgs(byte[] handle)
    {
        return new XdrWriter().WriteOpaque(handle).ToArray();
    }

    private static byte[] LookupArgs(byte[] dirHandle, string name)
    {
        return new XdrWriter().WriteOpaque(dirHandle).WriteString(name).ToArray();
    }

    private static byte[] ReadArgs(byte[] handle, ulong offset, uint count)
    {
        return new XdrWriter()
            .WriteOpaque(handle)
            .WriteULong(offset)
            .WriteUInt(count)
            .ToArray();
    }

    private static byte[] ReaddirArgs(byte[] handle, ulong cookie, uint count)
    {
        return new XdrWriter()
            .WriteOpaque(handle)
            .WriteULong(cookie)
            .WriteFixedOpaque(new byte[8])
            .WriteUInt(count)
            .ToArray();
    }

    private static byte[] UnknownHandle()
    {
        var handle = new byte[32];
        "NFS3"u8.CopyTo(handle);
        handle[31] = 0x7F;
        return handle;
    }

    private static (uint Count, bool Eof, byte[] Data) ParseReadOk(byte[] results)
    {
        var r = new XdrReader(results);
        Assert.Equal(0u, r.ReadUInt());
        Assert.True(r.ReadBool());
        Assert.Equal(84, r.ReadFixedOpaque(84).Length);
        var count = r.ReadUInt();
        var eof = r.ReadBool();
        var data = r.ReadOpaque();
        Assert.Equal(0, r.Remaining);
        Assert.Equal(count, (uint)data.Length);
        return (count, eof, data);
    }

    private static List<(ulong FileId, string Name, ulong Cookie)> ParseReaddirOk(byte[] results)
    {
        var r = new XdrReader(results);
        Assert.Equal(0u, r.ReadUInt());
        Assert.True(r.ReadBool());
        Assert.Equal(84, r.ReadFixedOpaque(84).Length);
        Assert.Equal(8, r.ReadFixedOpaque(8).Length);

        var entries = new List<(ulong, string, ulong)>();
        while (true)
        {
            if (!r.ReadBool())
            {
                break;
            }

            var fileId = r.ReadULong();
            var name = r.ReadString();
            var cookie = r.ReadULong();
            entries.Add((fileId, name, cookie));
        }

        Assert.Equal(0, r.Remaining);
        return entries;
    }

    private static List<(ulong FileId, string Name, ulong Cookie)> ParseReaddirPlusOk(byte[] results)
    {
        var r = new XdrReader(results);
        Assert.Equal(0u, r.ReadUInt());
        Assert.True(r.ReadBool());
        Assert.Equal(84, r.ReadFixedOpaque(84).Length);
        Assert.Equal(8, r.ReadFixedOpaque(8).Length);

        var entries = new List<(ulong, string, ulong)>();
        while (true)
        {
            if (!r.ReadBool())
            {
                break;
            }

            var fileId = r.ReadULong();
            var name = r.ReadString();
            var cookie = r.ReadULong();
            Assert.True(r.ReadBool()); // name_attributes
            var attr = new XdrReader(r.ReadFixedOpaque(84));
            var type = attr.ReadUInt();
            Assert.True(r.ReadBool()); // name_handle
            var handle = r.ReadOpaque();
            Assert.Equal(32, handle.Length);
            Assert.Equal(NfsAttributes.GetFileId(name), fileId);
            Assert.True(type is NfsProtocol.FtypeReg or NfsProtocol.FtypeDir);
            entries.Add((fileId, name, cookie));
        }

        Assert.Equal(0, r.Remaining);
        return entries;
    }

    private static bool TryCreateJunction(string linkPath, string targetPath)
    {
        try
        {
            var psi = new ProcessStartInfo("cmd.exe", $"/c mklink /J \"{linkPath}\" \"{targetPath}\"")
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
            };
            using var process = Process.Start(psi);
            if (process is null)
            {
                return false;
            }

            if (!process.WaitForExit(5000))
            {
                try
                {
                    process.Kill();
                }
                catch
                {
                    // 忽略终止异常
                }

                return false;
            }

            return process.ExitCode == 0 && Directory.Exists(linkPath);
        }
        catch
        {
            return false;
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
