using System.Diagnostics;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using AotoDevOpsGui.Core.Models;

namespace AotoDevOpsGui.Core.Parsing;

/// <summary>
/// 按字节偏移增量读取 journal.jsonl。构造时记录基线，retry 不会重放基线之前的旧行；
/// 只消费以 <c>\n</c> 结尾的完整行，半行留到下次；文件被截断/重建时自动从头重读。
/// </summary>
public sealed class JournalTailer
{
    private static readonly JsonSerializerOptions Options = new()
    {
        PropertyNameCaseInsensitive = true,
        NumberHandling = JsonNumberHandling.AllowReadingFromString,
    };

    private readonly string _path;
    private long _offset;

    public JournalTailer(string path)
    {
        if (string.IsNullOrWhiteSpace(path))
        {
            throw new ArgumentException("journal 路径不能为空。", nameof(path));
        }

        _path = Path.GetFullPath(path);
        _offset = ComputeBaseline(_path);
    }

    /// <summary>返回基线之后新出现的完整行；解析失败的行写诊断后跳过。</summary>
    public IReadOnlyList<JournalEntry> ReadNew()
    {
        if (!File.Exists(_path))
        {
            return Array.Empty<JournalEntry>();
        }

        byte[] buffer;
        int read;

        try
        {
            using var stream = new FileStream(_path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
            var length = stream.Length;
            if (length < _offset)
            {
                // 文件被截断或重建，旧偏移失效。
                _offset = 0;
            }

            if (length == _offset)
            {
                return Array.Empty<JournalEntry>();
            }

            var remaining = (int)Math.Min(length - _offset, int.MaxValue);
            buffer = new byte[remaining];
            stream.Position = _offset;
            read = 0;
            while (read < buffer.Length)
            {
                var count = stream.Read(buffer, read, buffer.Length - read);
                if (count == 0)
                {
                    break;
                }

                read += count;
            }
        }
        catch (IOException)
        {
            return Array.Empty<JournalEntry>();
        }
        catch (UnauthorizedAccessException)
        {
            return Array.Empty<JournalEntry>();
        }

        if (read == 0)
        {
            return Array.Empty<JournalEntry>();
        }

        var lastNewline = Array.LastIndexOf(buffer, (byte)'\n', read - 1);
        if (lastNewline < 0)
        {
            // 只有半行，等待下一次写入。
            return Array.Empty<JournalEntry>();
        }

        var consumed = lastNewline + 1;
        _offset += consumed;

        var text = Encoding.UTF8.GetString(buffer, 0, consumed);
        var entries = new List<JournalEntry>();
        foreach (var rawLine in text.Split('\n'))
        {
            var line = rawLine.TrimEnd('\r').TrimStart('\uFEFF');
            if (line.Length == 0)
            {
                continue;
            }

            try
            {
                var entry = JsonSerializer.Deserialize<JournalEntry>(line, Options);
                if (entry is not null)
                {
                    entries.Add(entry);
                }
            }
            catch (JsonException ex)
            {
                Debug.WriteLine($"journal 行解析失败，已跳过：{ex.Message}");
            }
        }

        return entries;
    }

    /// <summary>把当前文件末尾重新设为基线；之后只读取新追加的行。</summary>
    public void Reset()
    {
        _offset = ComputeBaseline(_path);
    }

    private static long ComputeBaseline(string path)
    {
        try
        {
            using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
            var length = stream.Length;
            if (length == 0)
            {
                return 0;
            }

            stream.Position = length - 1;
            if (stream.ReadByte() == '\n')
            {
                return length;
            }

            // 构造时已存在半行：基线退到该行行首，等它被写完整后再消费，避免永久丢弃。
            var buffer = new byte[4096];
            var position = length;
            while (position > 0)
            {
                var chunk = (int)Math.Min(buffer.Length, position);
                position -= chunk;
                stream.Position = position;
                var read = stream.Read(buffer, 0, chunk);
                for (var i = read - 1; i >= 0; i--)
                {
                    if (buffer[i] == (byte)'\n')
                    {
                        return position + i + 1;
                    }
                }
            }

            return 0;
        }
        catch (IOException)
        {
            return 0;
        }
        catch (UnauthorizedAccessException)
        {
            return 0;
        }
    }
}
