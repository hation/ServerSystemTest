using System.Buffers.Binary;
using System.Security.Cryptography;
using System.Text;

namespace AotoDevOpsGui.Core.Nfs;

/// <summary>NFSv3 <c>fattr3</c> 属性编码（84 字节）。</summary>
public static class NfsAttributes
{
    private const uint FileMode = 0x81A4; // 0100644
    private const uint DirectoryMode = 0x41ED; // 040755
    private const ulong DirectorySize = 4096;

    /// <summary>
    /// 按 NFSv3 fattr3 字段顺序编码：
    /// type/mode/nlink/uid/gid/size/used/rdev(2×uint)/fsid/fileid/atime/mtime/ctime（RFC 1813 §3.3.1）。
    /// atime 取最后访问时间，mtime 取最后写入时间，ctime 取创建时间。
    /// </summary>
    public static byte[] BuildFattr3(string fullPath, string relativePath, bool isDirectory)
    {
        var size = GetSize(fullPath, isDirectory);
        var (atime, mtime, ctime) = GetTimesUtc(fullPath, isDirectory);
        var atimeSeconds = ToNfsSeconds(atime);
        var mtimeSeconds = ToNfsSeconds(mtime);
        var ctimeSeconds = ToNfsSeconds(ctime);

        var writer = new XdrWriter(84);
        writer.WriteUInt(isDirectory ? NfsProtocol.FtypeDir : NfsProtocol.FtypeReg);
        writer.WriteUInt(isDirectory ? DirectoryMode : FileMode);
        writer.WriteUInt(isDirectory ? 2u : 1u);
        writer.WriteUInt(0); // uid
        writer.WriteUInt(0); // gid
        writer.WriteULong(size);
        writer.WriteULong(size);
        writer.WriteUInt(0); // rdev.specdata1
        writer.WriteUInt(0); // rdev.specdata2
        writer.WriteULong(1UL); // fsid
        writer.WriteULong(GetFileId(relativePath));
        writer.WriteUInt(atimeSeconds); // atime.seconds
        writer.WriteUInt(0);            // atime.nseconds
        writer.WriteUInt(mtimeSeconds); // mtime.seconds
        writer.WriteUInt(0);            // mtime.nseconds
        writer.WriteUInt(ctimeSeconds); // ctime.seconds
        writer.WriteUInt(0);            // ctime.nseconds
        return writer.ToArray();
    }

    /// <summary>fileid 取 SHA256(relativePath) 前 8 字节（大端 ulong），与文件句柄同源。</summary>
    public static ulong GetFileId(string relativePath)
    {
        var hash = SHA256.HashData(Encoding.UTF8.GetBytes(relativePath ?? string.Empty));
        return BinaryPrimitives.ReadUInt64BigEndian(hash.AsSpan(0, 8));
    }

    private static ulong GetSize(string fullPath, bool isDirectory)
    {
        if (isDirectory)
        {
            return DirectorySize;
        }

        try
        {
            var info = new FileInfo(fullPath);
            return info.Exists ? (ulong)info.Length : 0UL;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or NotSupportedException)
        {
            return 0UL;
        }
    }

    private static (DateTime Atime, DateTime Mtime, DateTime Ctime) GetTimesUtc(string fullPath, bool isDirectory)
    {
        try
        {
            var atime = isDirectory
                ? Directory.GetLastAccessTimeUtc(fullPath)
                : File.GetLastAccessTimeUtc(fullPath);
            var mtime = isDirectory
                ? Directory.GetLastWriteTimeUtc(fullPath)
                : File.GetLastWriteTimeUtc(fullPath);
            var ctime = isDirectory
                ? Directory.GetCreationTimeUtc(fullPath)
                : File.GetCreationTimeUtc(fullPath);
            return (ToUtc(atime), ToUtc(mtime), ToUtc(ctime));
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or ArgumentException)
        {
            return (DateTime.UnixEpoch, DateTime.UnixEpoch, DateTime.UnixEpoch);
        }
    }

    private static DateTime ToUtc(DateTime value)
    {
        return value.Kind == DateTimeKind.Utc ? value : value.ToUniversalTime();
    }

    private static uint ToNfsSeconds(DateTime utc)
    {
        var seconds = new DateTimeOffset(utc).ToUnixTimeSeconds();
        if (seconds <= 0)
        {
            return 0;
        }

        return seconds > uint.MaxValue ? uint.MaxValue : (uint)seconds;
    }
}
