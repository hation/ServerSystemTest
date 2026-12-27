using System.Buffers.Binary;
using System.Text;

namespace AotoDevOpsGui.Core.Nfs;

/// <summary>XDR（RFC 4506）大端编码器，所有变长数据按 4 字节对齐补齐。</summary>
public sealed class XdrWriter
{
    private readonly MemoryStream _buffer;

    public XdrWriter(int capacity = 256)
    {
        _buffer = new MemoryStream(capacity);
    }

    public int Length => (int)_buffer.Length;

    public XdrWriter WriteUInt(uint value)
    {
        Span<byte> tmp = stackalloc byte[4];
        BinaryPrimitives.WriteUInt32BigEndian(tmp, value);
        _buffer.Write(tmp);
        return this;
    }

    public XdrWriter WriteInt(int value) => WriteUInt(unchecked((uint)value));

    public XdrWriter WriteULong(ulong value)
    {
        Span<byte> tmp = stackalloc byte[8];
        BinaryPrimitives.WriteUInt64BigEndian(tmp, value);
        _buffer.Write(tmp);
        return this;
    }

    public XdrWriter WriteBool(bool value) => WriteUInt(value ? 1u : 0u);

    /// <summary>写入变长 opaque：4 字节长度前缀 + 数据 + 补齐到 4 字节。</summary>
    public XdrWriter WriteOpaque(ReadOnlySpan<byte> value)
    {
        WriteUInt((uint)value.Length);
        WriteFixedOpaque(value);
        return this;
    }

    /// <summary>写入字符串：UTF-8 字节数的长度前缀 + 字节 + 补齐。</summary>
    public XdrWriter WriteString(string value)
    {
        var bytes = Encoding.UTF8.GetBytes(value ?? string.Empty);
        return WriteOpaque(bytes);
    }

    /// <summary>写入定长 opaque：无长度前缀，数据后补齐到 4 字节。</summary>
    public XdrWriter WriteFixedOpaque(ReadOnlySpan<byte> value)
    {
        if (value.Length > 0)
        {
            _buffer.Write(value);
        }

        var pad = (4 - (value.Length & 3)) & 3;
        for (var i = 0; i < pad; i++)
        {
            _buffer.WriteByte(0);
        }

        return this;
    }

    public byte[] ToArray() => _buffer.ToArray();
}
