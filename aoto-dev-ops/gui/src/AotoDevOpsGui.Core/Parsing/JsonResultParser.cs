using System.Diagnostics;
using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace AotoDevOpsGui.Core.Parsing;

/// <summary>
/// 从 CLI 标准输出中提取最后一个完整 JSON 对象并反序列化为强类型结果。
/// 前置 PowerShell 横幅、BOM、日志行均可容忍；未知字段忽略，缺失字段取默认值。
/// </summary>
public static class JsonResultParser
{
    internal const int RawOutputLimit = 4096;

    private static readonly JsonSerializerOptions Options = new()
    {
        PropertyNameCaseInsensitive = true,
        NumberHandling = JsonNumberHandling.AllowReadingFromString,
        AllowTrailingCommas = true,
        ReadCommentHandling = JsonCommentHandling.Skip,
    };

    static JsonResultParser()
    {
        Options.Converters.Add(new TolerantStringConverter());
        Options.Converters.Add(new TolerantInt32Converter());
        Options.Converters.Add(new TolerantBooleanConverter());
    }

    private static readonly JsonDocumentOptions DocumentOptions = new()
    {
        AllowTrailingCommas = true,
        CommentHandling = JsonCommentHandling.Skip,
    };

    /// <summary>解析 CLI 输出；失败时抛出 <see cref="CliResultParseException"/>。</summary>
    public static T Parse<T>(string? stdout)
        where T : class
    {
        var text = stdout ?? string.Empty;
        var json = FindLastJsonObject(text);

        try
        {
            var result = JsonSerializer.Deserialize<T>(json, Options);
            if (result is null)
            {
                throw new CliResultParseException(text, "JSON 反序列化结果为 null。");
            }

            return result;
        }
        catch (JsonException ex)
        {
            throw new CliResultParseException(text, ex.Message, ex);
        }
    }

    /// <summary>
    /// 提取 stdout 末尾的 JSON 对象：末尾非空白字符必须是 <c>}</c>，配对出的候选 <c>{</c> 必须位于第 0 列，
    /// 再从末尾做括号配对（忽略字符串内的括号）。截断、配对失败或不在第 0 列时直接报错，
    /// 不向前回退到日志里的 <c>{}</c>、也不接受缩进的嵌套对象被当成本体。
    /// </summary>
    public static string FindLastJsonObject(string? text)
    {
        var source = text ?? string.Empty;
        var close = LastNonWhitespaceIndex(source);
        if (close < 0 || source[close] != '}')
        {
            throw new CliResultParseException(source, "输出末尾没有完整的 JSON 对象（可能被截断）。");
        }

        var open = FindMatchingOpen(source, close);
        if (open < 0)
        {
            throw new CliResultParseException(source, "输出末尾的 JSON 括号不配对（可能被截断）。");
        }

        if (!StartsAtColumnZero(source, open))
        {
            throw new CliResultParseException(source, "输出末尾的 JSON 不是第 0 列的顶层对象（可能被截断）。");
        }

        var candidate = source.Substring(open, close - open + 1);
        if (!IsValidJsonObject(candidate))
        {
            throw new CliResultParseException(source, "输出末尾的 JSON 内容无效（可能被截断）。");
        }

        return candidate;
    }

    /// <summary>
    /// 候选 <c>{</c> 必须是字符串开头（允许开头有一个 BOM）或紧跟在换行之后，即位于第 0 列。
    /// 真实 CLI 的 <c>ConvertTo-Json</c> 输出是缩进多行，内层对象的 <c>{</c> 带前导空格；
    /// 这类候选一律视为被截断的嵌套对象。
    /// </summary>
    private static bool StartsAtColumnZero(string text, int openIndex)
    {
        if (openIndex == 0)
        {
            return true;
        }

        if (openIndex == 1 && text[0] == '\uFEFF')
        {
            return true;
        }

        return text[openIndex - 1] is '\n' or '\r';
    }

    private static int LastNonWhitespaceIndex(string text)
    {
        for (var i = text.Length - 1; i >= 0; i--)
        {
            if (!char.IsWhiteSpace(text[i]))
            {
                return i;
            }
        }

        return -1;
    }

    private static int FindMatchingOpen(string text, int closeIndex)
    {
        var depth = 0;
        var inString = false;

        for (var i = closeIndex; i >= 0; i--)
        {
            var c = text[i];

            if (c == '"' && !IsEscaped(text, i))
            {
                inString = !inString;
                continue;
            }

            if (inString)
            {
                continue;
            }

            if (c == '}')
            {
                depth++;
            }
            else if (c == '{')
            {
                depth--;
                if (depth == 0)
                {
                    return i;
                }
            }
        }

        return -1;
    }

    private static bool IsEscaped(string text, int index)
    {
        var backslashes = 0;
        for (var i = index - 1; i >= 0 && text[i] == '\\'; i--)
        {
            backslashes++;
        }

        return backslashes % 2 == 1;
    }

    private static bool IsValidJsonObject(string candidate)
    {
        if (candidate.Length == 0 || candidate[0] != '{')
        {
            return false;
        }

        try
        {
            using var document = JsonDocument.Parse(candidate, DocumentOptions);
            return document.RootElement.ValueKind == JsonValueKind.Object;
        }
        catch (JsonException)
        {
            return false;
        }
    }

    /// <summary>值类型不匹配时按原样降级为字符串，避免整条结果解析失败。</summary>
    private sealed class TolerantStringConverter : JsonConverter<string>
    {
        public override string Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
        {
            using var document = JsonDocument.ParseValue(ref reader);
            return document.RootElement.ValueKind switch
            {
                JsonValueKind.String => document.RootElement.GetString() ?? string.Empty,
                JsonValueKind.Null or JsonValueKind.Undefined => string.Empty,
                _ => document.RootElement.GetRawText(),
            };
        }

        public override void Write(Utf8JsonWriter writer, string value, JsonSerializerOptions options)
            => writer.WriteStringValue(value);
    }

    private sealed class TolerantInt32Converter : JsonConverter<int>
    {
        public override int Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
        {
            using var document = JsonDocument.ParseValue(ref reader);
            var root = document.RootElement;
            if (root.ValueKind == JsonValueKind.Number && root.TryGetInt32(out var number))
            {
                return number;
            }

            if (root.ValueKind == JsonValueKind.String
                && int.TryParse(root.GetString(), NumberStyles.Integer, CultureInfo.InvariantCulture, out var parsed))
            {
                return parsed;
            }

            Debug.WriteLine($"CLI JSON 字段类型不符合预期，按 0 处理：{root.GetRawText()}");
            return 0;
        }

        public override void Write(Utf8JsonWriter writer, int value, JsonSerializerOptions options)
            => writer.WriteNumberValue(value);
    }

    private sealed class TolerantBooleanConverter : JsonConverter<bool>
    {
        public override bool Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
        {
            using var document = JsonDocument.ParseValue(ref reader);
            var root = document.RootElement;
            if (root.ValueKind is JsonValueKind.True or JsonValueKind.False)
            {
                return root.GetBoolean();
            }

            if (root.ValueKind == JsonValueKind.String
                && bool.TryParse(root.GetString(), out var parsed))
            {
                return parsed;
            }

            Debug.WriteLine($"CLI JSON 字段类型不符合预期，按 false 处理：{root.GetRawText()}");
            return false;
        }

        public override void Write(Utf8JsonWriter writer, bool value, JsonSerializerOptions options)
            => writer.WriteBooleanValue(value);
    }
}

/// <summary>CLI 输出无法解析为 JSON；<see cref="RawOutput"/> 保留前 4KB（UTF-8 字节）供 UI 展示。</summary>
public sealed class CliResultParseException : Exception
{
    public CliResultParseException(string rawOutput, string detail, Exception? innerException = null)
        : base(BuildMessage(rawOutput, detail), innerException)
    {
        RawOutput = Truncate(rawOutput ?? string.Empty);
    }

    /// <summary>原始输出按 UTF-8 截取前 <see cref="JsonResultParser.RawOutputLimit"/> 字节（不切坏多字节字符）。</summary>
    public string RawOutput { get; }

    private static string BuildMessage(string rawOutput, string detail)
    {
        var preview = Truncate(rawOutput ?? string.Empty);
        return $"无法解析 CLI JSON 输出：{detail}{Environment.NewLine}原始输出（最多 {JsonResultParser.RawOutputLimit} 字节）：{preview}";
    }

    private static string Truncate(string value)
    {
        if (value.Length == 0 || Encoding.UTF8.GetByteCount(value) <= JsonResultParser.RawOutputLimit)
        {
            return value;
        }

        // 用 Encoder 按字节推进；对孤立代理项走替换回退，不会抛异常。
        var chars = value.ToCharArray();
        var buffer = new byte[JsonResultParser.RawOutputLimit];
        Encoding.UTF8.GetEncoder().Convert(
            chars,
            0,
            chars.Length,
            buffer,
            0,
            buffer.Length,
            flush: false,
            out var charsUsed,
            out _,
            out _);

        return value[..charsUsed];
    }
}
