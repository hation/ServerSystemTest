namespace AotoDevOpsGui.Core.Nfs;

/// <summary>
/// 只读 NFSv3 / MOUNTv3 / portmap v2 协议常量（RFC 1813 / RFC 1833 / RFC 5531）。
/// </summary>
public static class NfsProtocol
{
    public const uint RpcProgramPortmap = 100000;
    public const uint RpcProgramMount = 100005;
    public const uint RpcProgramNfs = 100003;
    public const uint RpcVersion = 2;

    // NFSv3 状态码
    public const uint Nfs3Ok = 0;
    public const uint Nfs3ErrNoEnt = 2;
    public const uint Nfs3ErrIo = 5;
    public const uint Nfs3ErrAcces = 13;
    public const uint Nfs3ErrNotDir = 20;
    public const uint Nfs3ErrIsDir = 21;
    public const uint Nfs3ErrInval = 22;
    public const uint Nfs3ErrRofs = 30;
    public const uint Nfs3ErrNotSupp = 45;
    public const uint Nfs3ErrNameTooLong = 63;

    // ftype3
    public const uint FtypeReg = 1;
    public const uint FtypeDir = 2;

    // MOUNTv3 状态码
    public const uint Mount3Ok = 0;
    public const uint Mount3ErrNoEnt = 2;
    public const uint Mount3ErrAcces = 13;
    public const uint Mount3ErrNotDir = 20;
    public const uint Mount3ErrServerFault = 10006;

    /// <summary>READ 单次返回上限（1MB）。</summary>
    public const uint MaxReadSize = 1024 * 1024;

    /// <summary>NFSv3 单个文件名字节上限。</summary>
    public const int MaxNameLength = 255;
}
