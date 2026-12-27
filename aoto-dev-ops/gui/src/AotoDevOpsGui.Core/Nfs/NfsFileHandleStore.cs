using System.Collections.Concurrent;
using System.Security.Cryptography;
using System.Text;

namespace AotoDevOpsGui.Core.Nfs;

/// <summary>
/// NFSv3 文件句柄表：32 字节句柄 = 魔数 <c>NFS3</c> + SHA256(relativePath) 前 28 字节；
/// 内存哈希表从句柄反查相对路径（进程重启后失效）。
/// </summary>
public sealed class NfsFileHandleStore
{
    private const int HandleLength = 32;
    private const int HashLength = 28;

    private static readonly byte[] Magic = "NFS3"u8.ToArray();
    private readonly ConcurrentDictionary<string, string> _handleToPath = new(StringComparer.Ordinal);

    public byte[] GetOrCreate(string relativePath)
    {
        var path = relativePath ?? string.Empty;
        var handle = BuildHandle(path);
        _handleToPath[Convert.ToHexString(handle)] = path;
        return handle;
    }

    public bool TryGetPath(byte[] handle, out string relativePath)
    {
        relativePath = string.Empty;
        if (handle is null || handle.Length != HandleLength)
        {
            return false;
        }

        if (handle[0] != Magic[0] || handle[1] != Magic[1] || handle[2] != Magic[2] || handle[3] != Magic[3])
        {
            return false;
        }

        if (!_handleToPath.TryGetValue(Convert.ToHexString(handle), out var path))
        {
            return false;
        }

        relativePath = path;
        return true;
    }

    private static byte[] BuildHandle(string relativePath)
    {
        var hash = SHA256.HashData(Encoding.UTF8.GetBytes(relativePath));
        var handle = new byte[HandleLength];
        Magic.CopyTo(handle, 0);
        Array.Copy(hash, 0, handle, Magic.Length, HashLength);
        return handle;
    }
}
