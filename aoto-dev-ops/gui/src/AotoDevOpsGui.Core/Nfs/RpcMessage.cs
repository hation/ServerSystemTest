namespace AotoDevOpsGui.Core.Nfs;

/// <summary>解析后的 ONC RPC CALL 消息。</summary>
public sealed class RpcCall
{
    public uint Xid { get; init; }

    public uint Program { get; init; }

    public uint Version { get; init; }

    public uint Procedure { get; init; }

    public byte[] Args { get; init; } = Array.Empty<byte>();

    public static bool TryParseCall(byte[]? message, out RpcCall? call, out string? error)
        => RpcMessage.TryParseCall(message, out call, out error);

    public static byte[] BuildReply(uint xid, byte[]? results)
        => RpcMessage.BuildReply(xid, results);

    public static byte[] BuildAcceptedReply(uint xid, byte[]? results)
        => RpcMessage.BuildAcceptedReply(xid, results);

    public static byte[] BuildProgUnavailable(uint xid)
        => RpcMessage.BuildProgUnavailable(xid);

    public static byte[] BuildProgMismatch(uint xid, uint low, uint high)
        => RpcMessage.BuildProgMismatch(xid, low, high);

    public static byte[] BuildProcUnavailable(uint xid)
        => RpcMessage.BuildProcUnavailable(xid);
}

/// <summary>ONC RPC（RFC 5531）报文解析与应答构造（AUTH_NONE 应答）。</summary>
public static class RpcMessage
{
    private const uint MsgCall = 0;
    private const uint MsgReply = 1;
    private const uint MsgAccepted = 0;
    private const uint AcceptSuccess = 0;
    private const uint AcceptProgUnavailable = 1;
    private const uint AcceptProgMismatch = 2;
    private const uint AcceptProcUnavailable = 3;
    private const uint AuthNull = 0;
    private const uint AuthUnix = 1;
    private const uint MaxAuthBodyLength = 400;

    /// <summary>解析 RPC CALL；结构非法、截断、非 CALL 或认证类型不支持时返回 false。</summary>
    public static bool TryParseCall(byte[]? message, out RpcCall? call, out string? error)
    {
        call = null;
        error = null;
        if (message is null || message.Length == 0)
        {
            error = "RPC 消息为空。";
            return false;
        }

        try
        {
            var reader = new XdrReader(message);
            var xid = reader.ReadUInt();
            var messageType = reader.ReadUInt();
            if (messageType != MsgCall)
            {
                error = $"不是 RPC CALL 消息（msg_type={messageType}）。";
                return false;
            }

            var rpcVersion = reader.ReadUInt();
            if (rpcVersion != NfsProtocol.RpcVersion)
            {
                error = $"不支持的 RPC 版本：{rpcVersion}。";
                return false;
            }

            var program = reader.ReadUInt();
            var version = reader.ReadUInt();
            var procedure = reader.ReadUInt();

            if (!TrySkipAuth(ref reader, out error))
            {
                return false;
            }

            if (!TrySkipAuth(ref reader, out error))
            {
                return false;
            }

            var args = message.AsSpan(reader.Position).ToArray();
            call = new RpcCall
            {
                Xid = xid,
                Program = program,
                Version = version,
                Procedure = procedure,
                Args = args,
            };
            return true;
        }
        catch (InvalidDataException ex)
        {
            error = ex.Message;
            return false;
        }
    }

    /// <summary>构造 MSG_ACCEPTED + SUCCESS 应答：xid + REPLY + accepted + AUTH_NONE verf + accept_stat + results。</summary>
    public static byte[] BuildReply(uint xid, byte[]? results) => BuildAccepted(xid, AcceptSuccess, results);

    /// <summary>同 <see cref="BuildReply"/>，语义化别名。</summary>
    public static byte[] BuildAcceptedReply(uint xid, byte[]? results) => BuildAccepted(xid, AcceptSuccess, results);

    public static byte[] BuildProgUnavailable(uint xid) => BuildAccepted(xid, AcceptProgUnavailable, null);

    public static byte[] BuildProgMismatch(uint xid, uint low, uint high)
    {
        var results = new XdrWriter(8).WriteUInt(low).WriteUInt(high).ToArray();
        return BuildAccepted(xid, AcceptProgMismatch, results);
    }

    public static byte[] BuildProcUnavailable(uint xid) => BuildAccepted(xid, AcceptProcUnavailable, null);

    private static bool TrySkipAuth(ref XdrReader reader, out string? error)
    {
        error = null;
        var flavor = reader.ReadUInt();
        if (flavor != AuthNull && flavor != AuthUnix)
        {
            error = $"不支持的认证类型：{flavor}。";
            return false;
        }

        var length = reader.ReadUInt();
        if (length > MaxAuthBodyLength)
        {
            error = $"认证体过长：{length}。";
            return false;
        }

        reader.ReadFixedOpaque((int)length);
        return true;
    }

    private static byte[] BuildAccepted(uint xid, uint acceptStat, byte[]? results)
    {
        var writer = new XdrWriter(24 + (results?.Length ?? 0));
        writer.WriteUInt(xid);
        writer.WriteUInt(MsgReply);
        writer.WriteUInt(MsgAccepted);
        writer.WriteUInt(AuthNull); // verf.flavor
        writer.WriteUInt(0);        // verf.length
        writer.WriteUInt(acceptStat);
        if (results is { Length: > 0 })
        {
            writer.WriteFixedOpaque(results);
        }

        return writer.ToArray();
    }
}
