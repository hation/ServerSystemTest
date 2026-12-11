using System.Diagnostics;
using System.Globalization;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace ServerTools.Gui.Core;

/// <summary>
/// 共享 JSON 读取辅助（单一职责：文本 → 强类型对象）。
/// 从可能带前置 PowerShell 横幅/BOM/日志行的文本中提取末尾顶层 JSON 对象，并容错反序列化：
/// 未知字段忽略、缺失字段取默认、值类型不匹配按原样降级，失败一律返回 <c>null</c>（不抛）。
/// 供 <see cref="DiscoverParser"/> 等复用。
/// </summary>
public static class JsonResultParser
{
    private static readonly JsonSerializerOptions Options = CreateOptions();

    private static readonly JsonDocumentOptions DocumentOptions = new()
    {
        AllowTrailingCommas = true,
        CommentHandling = JsonCommentHandling.Skip,
    };

    /// <summary>提取末尾顶层 JSON 对象并反序列化为 <typeparamref name="T"/>；无对象/非法内容时返回 <c>null</c>（不抛）。</summary>
    public static T? TryParse<T>(string? text)
        where T : class
    {
        var json = FindLastJsonObject(text);
        if (json is null)
        {
            return null;
        }

        try
        {
            return JsonSerializer.Deserialize<T>(json, Options);
        }
        catch (JsonException)
        {
            return null;
        }
    }

    /// <summary>
    /// 提取文本末尾的顶层 JSON 对象字符串：末尾非空白字符须为 <c>}</c>，从末尾做括号配对（忽略字符串内的括号），
    /// 配对区间内容须为合法对象。无法配对/内容非法时返回 <c>null</c>而非抛出。
    /// </summary>
    public static string? FindLastJsonObject(string? text)
    {
        var source = text ?? string.Empty;
        var close = LastNonWhitespaceIndex(source);
        if (close < 0 || source[close] != '}')
        {
            return null;
        }

        var open = FindMatchingOpen(source, close);
        if (open < 0)
        {
            return null;
        }

        var candidate = source.Substring(open, close - open + 1);
        return IsValidJsonObject(candidate) ? candidate : null;
    }

    private static JsonSerializerOptions CreateOptions()
    {
        var options = new JsonSerializerOptions
        {
            PropertyNameCaseInsensitive = true,
            NumberHandling = JsonNumberHandling.AllowReadingFromString,
            AllowTrailingCommas = true,
            ReadCommentHandling = JsonCommentHandling.Skip,
        };
        options.Converters.Add(new TolerantStringConverter());
        options.Converters.Add(new TolerantInt32Converter());
        options.Converters.Add(new TolerantBooleanConverter());
        return options;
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

    /// <summary>值类型不匹配时按原样降级为字符串（数字/布尔/null → 文本），避免整条结果解析失败。</summary>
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

            Debug.WriteLine($"发现 JSON 字段类型不符合预期，按 0 处理：{root.GetRawText()}");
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

            Debug.WriteLine($"发现 JSON 字段类型不符合预期，按 false 处理：{root.GetRawText()}");
            return false;
        }

        public override void Write(Utf8JsonWriter writer, bool value, JsonSerializerOptions options)
            => writer.WriteBooleanValue(value);
    }
}
