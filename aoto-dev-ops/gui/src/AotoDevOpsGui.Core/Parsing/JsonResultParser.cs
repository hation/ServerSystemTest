using System.Diagnostics;
using System.Globalization;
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
    /// 从末尾向前做括号配对（忽略字符串内的括号），返回最后一个可解析的 JSON 对象。
    /// </summary>
    public static string FindLastJsonObject(string? text)
    {
        var source = text ?? string.Empty;
        var close = source.LastIndexOf('}');

        while (close >= 0)
        {
            var open = FindMatchingOpen(source, close);
            if (open >= 0)
            {
                var candidate = source.Substring(open, close - open + 1);
                if (IsValidJsonObject(candidate))
                {
                    return candidate;
                }
            }

            close = source.LastIndexOf('}', close - 1);
        }

        throw new CliResultParseException(source, "未找到完整的 JSON 对象。");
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

/// <summary>CLI 输出无法解析为 JSON；<see cref="RawOutput"/> 保留前 4KB 供 UI 展示。</summary>
public sealed class CliResultParseException : Exception
{
    public CliResultParseException(string rawOutput, string detail, Exception? innerException = null)
        : base(BuildMessage(rawOutput, detail), innerException)
    {
        RawOutput = Truncate(rawOutput ?? string.Empty);
    }

    /// <summary>原始输出的前 <see cref="JsonResultParser.RawOutputLimit"/> 个字符。</summary>
    public string RawOutput { get; }

    private static string BuildMessage(string rawOutput, string detail)
    {
        var preview = Truncate(rawOutput ?? string.Empty);
        return $"无法解析 CLI JSON 输出：{detail}{Environment.NewLine}原始输出（最多 {JsonResultParser.RawOutputLimit} 字符）：{preview}";
    }

    private static string Truncate(string value)
        => value.Length <= JsonResultParser.RawOutputLimit ? value : value[..JsonResultParser.RawOutputLimit];
}
