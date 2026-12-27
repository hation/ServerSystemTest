using System.Buffers.Binary;
using System.Text;

namespace AotoDevOpsGui.Core.Nfs;

/// <summary>XDR（RFC 4506）大端解码器；数据不足、长度非法或越界时抛出 <see cref="InvalidDataException"/>。</summary>
public ref struct XdrReader
{
    private readonly ReadOnlySpan<byte> _data;
    private int _position;

    public XdrReader(ReadOnlySpan<byte> data)
    {
        _data = data;
        _position = 0;
    }

    public int Remaining => _data.Length - _position;

    public int Position => _position;

    public uint ReadUInt()
    {
        if (Remaining < 4)
        {
            throw new InvalidDataException("XDR 数据不足：无法读取 uint。");
        }

        var value = BinaryPrimitives.ReadUInt32BigEndian(_data.Slice(_position, 4));
        _position += 4;
        return value;
    }

    public int ReadInt() => unchecked((int)ReadUInt());

    public ulong ReadULong()
    {
        if (Remaining < 8)
        {
            throw new InvalidDataException("XDR 数据不足：无法读取 ulong。");
        }

        var value = BinaryPrimitives.ReadUInt64BigEndian(_data.Slice(_position, 8));
        _position += 8;
        return value;
    }

    public bool ReadBool() => ReadUInt() != 0;

    public byte[] ReadOpaque()
    {
        var length = ReadUInt();
        if (length > int.MaxValue)
        {
            throw new InvalidDataException("XDR opaque 长度超出范围。");
        }

        var len = (int)length;
        var padded = ((long)len + 3) & ~3L;
        if (padded > Remaining)
        {
            throw new InvalidDataException("XDR opaque 数据被截断。");
        }

        var result = _data.Slice(_position, len).ToArray();
        _position += (int)padded;
        return result;
    }

    public string ReadString() => Encoding.UTF8.GetString(ReadOpaque());

    public byte[] ReadFixedOpaque(int length)
    {
        if (length < 0)
        {
            throw new InvalidDataException("XDR 定长数据长度非法。");
        }

        var padded = ((long)length + 3) & ~3L;
        if (padded > Remaining)
        {
            throw new InvalidDataException("XDR 定长数据被截断。");
        }

        var result = _data.Slice(_position, length).ToArray();
        _position += (int)padded;
        return result;
    }
}
