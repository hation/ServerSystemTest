using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace ServerTools.Gui.Core.Session;

/// <summary>
/// JSON Lines 编解码：一条消息 = 一行 JSON，物理行内不允许出现裸 CR/LF，BOM-less UTF-8。
/// 两个方向的约定不对称，这是刻意的：
/// <list type="bullet">
/// <item>编码端（本类 <c>Encode*</c>）对「已定型的消息对象」只做序列化，出问题直接抛：
/// 那是程序缺陷，静默降级会让写端和读端悄悄说两套话。</item>
/// <item>解码端（<see cref="TryDecode"/>）对「对端写出来的任意一行」永不抛：非法行返回失败结果，
/// 由调用方决定丢弃还是记日志（T4.3 容错的前提）。</item>
/// </list>
/// </summary>
public static class SessionJsonLines
{
    /// <summary>
    /// 共享序列化选项：
    /// <list type="bullet">
    /// <item><c>WhenWritingNull</c>：<c>args</c>/<c>resultPath</c>/<c>error</c>/<c>data</c> 为空时整字段省略。
    /// 这是<b>本实现的选择，不是「与 ps1 一致」</b>——实测 PS 5.1 的 <c>ConvertTo-Json</c> 会写出 <c>"resultPath":null</c>
    /// 而不是省略，所以读端必须把「字段缺失」与「显式 null」同等对待（见 <see cref="TryDecode"/>）。</item>
    /// <item><c>UnsafeRelaxedJsonEscaping</c>：错误文案是中文，避免变成 <c>\u4f1a\u8bdd</c> 噪音；
    /// 该选项只放宽 HTML 敏感字符，CR/LF 等控制字符仍按 JSON 规范转义，不影响「一行一消息」。</item>
    /// </list>
    /// </summary>
    private static readonly JsonSerializerOptions Options = new()
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
        WriteIndented = false,
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
    };

    /// <summary>
    /// 唯一允许使用的 UTF-8 编码实例：<b>不写 BOM</b>。
    /// 提成字段（而不是在 <see cref="EncodeUtf8"/> 里 <c>new</c> 一个）就是为了让测试能直接断言
    /// <c>Utf8NoBom.GetPreamble().Length == 0</c>——若哪天有人换回 <see cref="Encoding.UTF8"/>，
    /// 该断言立刻变红（<c>Encoding.UTF8</c> 的 preamble 是 3 字节 <c>EF BB BF</c>）。
    /// </summary>
    internal static readonly Encoding Utf8NoBom = new UTF8Encoding(encoderShouldEmitUTF8Identifier: false);

    /// <summary>编码请求；返回值不含行尾换行（写端自行补 <c>\n</c>）。</summary>
    public static string Encode(SessionRequest request)
    {
        ArgumentNullException.ThrowIfNull(request);
        return FinishLine(JsonSerializer.Serialize(request, Options));
    }

    /// <summary>编码响应；返回值不含行尾换行。</summary>
    public static string Encode(SessionResponse response)
    {
        ArgumentNullException.ThrowIfNull(response);
        return FinishLine(JsonSerializer.Serialize(response, Options));
    }

    /// <summary>编码进度事件；返回值不含行尾换行。</summary>
    public static string Encode(SessionProgressEvent progress)
    {
        ArgumentNullException.ThrowIfNull(progress);
        return FinishLine(JsonSerializer.Serialize(progress, Options));
    }

    /// <summary>
    /// 把一行消息转成可直接写进管道的字节：UTF-8 且 <b>不带 BOM</b>，<b>不含行尾换行</b>。
    /// 手动构造 <see cref="UTF8Encoding"/>（<c>encoderShouldEmitUTF8Identifier: false</c>）而不是用
    /// <see cref="Encoding.UTF8"/>，是因为后者会在流开头写 BOM，ps1 侧首行解析就会带上 <c>\uFEFF</c>。
    /// 写管道请优先用 <see cref="EncodeUtf8Line"/>——漏补 <c>\n</c> 会让两条消息粘成一行。
    /// </summary>
    public static byte[] EncodeUtf8(string line)
    {
        ArgumentNullException.ThrowIfNull(line);
        return Utf8NoBom.GetBytes(line);
    }

    /// <summary>
    /// 把一行消息转成「带行尾 <c>\n</c>」的可写字节：写管道应当只调用这个方法，
    /// 从 API 上消除「忘记补换行导致下一条消息粘在同一行」的可能。
    /// 行尾统一用 <c>\n</c>（不是 <c>\r\n</c>），读端按 <c>\n</c> 切行并剥离 <c>\r</c>，两侧都兼容。
    /// </summary>
    public static byte[] EncodeUtf8Line(string line)
    {
        ArgumentNullException.ThrowIfNull(line);
        return Utf8NoBom.GetBytes(FinishLine(line) + "\n");
    }

    /// <summary>
    /// 解码一行。失败时返回 <see cref="SessionDecodeResult.Failure"/>（不抛异常），
    /// 失败码见 <see cref="SessionErrorCodes"/> 的 <c>EEMPTY</c>/<c>EMULTILINE</c>/<c>ELINETOOLONG</c>/
    /// <c>EBADJSON</c>/<c>EMISSINGID</c>/<c>EBADKIND</c>/<c>EBADREQ</c>。
    /// </summary>
    /// <param name="line">一行文本；行尾 <c>\r</c>、开头 <c>\uFEFF</c> 会被容忍并剥离。</param>
    public static SessionDecodeResult TryDecode(string? line)
    {
        if (line is null)
        {
            return SessionDecodeResult.Failure(SessionErrorCodes.EmptyLine, "空行：消息不能为空。");
        }

        var text = line.TrimStart('\uFEFF').TrimEnd('\r');

        // 先判长度：超长行不应进入任何解析器（对端异常时可能是几十 MB 的畸形行）
        if (text.Length > SessionProtocol.MaxLineChars)
        {
            return SessionDecodeResult.Failure(
                SessionErrorCodes.LineTooLong,
                $"单行超过上限：{text.Length} > {SessionProtocol.MaxLineChars} 字符。");
        }

        if (text.Contains('\r') || text.Contains('\n'))
        {
            return SessionDecodeResult.Failure(
                SessionErrorCodes.MultiLine, "行内出现物理换行：JSON Lines 要求一条消息恰好占一行。");
        }

        if (text.Trim().Length == 0)
        {
            return SessionDecodeResult.Failure(SessionErrorCodes.EmptyLine, "空行：消息不能为空。");
        }

        JsonDocument document;
        try
        {
            document = JsonDocument.Parse(text);
        }
        catch (JsonException ex)
        {
            return SessionDecodeResult.Failure(SessionErrorCodes.BadJson, $"非法 JSON：{ex.Message}");
        }

        using (document)
        {
            var root = document.RootElement;
            if (root.ValueKind != JsonValueKind.Object)
            {
                return SessionDecodeResult.Failure(SessionErrorCodes.BadJson, "消息根节点必须是 JSON 对象。");
            }

            if (!root.TryGetProperty("id", out var idElement) || idElement.ValueKind != JsonValueKind.String)
            {
                return SessionDecodeResult.Failure(SessionErrorCodes.MissingId, "缺少字符串字段 id。");
            }

            var id = idElement.GetString() ?? string.Empty;
            if (!IsValidId(id))
            {
                return SessionDecodeResult.Failure(
                    SessionErrorCodes.MissingId, "id 非法：要求 1..64 个 [A-Za-z0-9_-] 字符。");
            }

            // 判定顺序固定为 action → ok → type：三类字段互斥，顺序只在生成方写错时才生效，
            // 此时按「更像请求」优先，可以少一次无谓的会话重置。
            if (root.TryGetProperty("action", out _))
            {
                return DecodeRequest(text);
            }

            if (root.TryGetProperty("ok", out _))
            {
                return DecodeResponse(text);
            }

            if (root.TryGetProperty("type", out _))
            {
                return DecodeProgress(text);
            }

            return SessionDecodeResult.Failure(
                SessionErrorCodes.BadKind, "无法判别消息类型：需要 action、ok 或 type 之一。");
        }
    }

    /// <summary>判断 <c>id</c> 是否合规：非空、长度 ≤ 64、仅 <c>[A-Za-z0-9_-]</c>。
    /// 限制字符集是为了让它能安全出现在日志行与 ps1 的字符串比较里，不需要再转义。</summary>
    public static bool IsValidId(string? id)
    {
        if (string.IsNullOrEmpty(id) || id.Length > 64)
        {
            return false;
        }

        foreach (var c in id)
        {
            var valid = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-';
            if (!valid)
            {
                return false;
            }
        }

        return true;
    }

    private static SessionDecodeResult DecodeRequest(string text)
    {
        var request = TryDeserialize<SessionRequest>(text);
        if (request is null)
        {
            return SessionDecodeResult.Failure(SessionErrorCodes.BadJson, "请求字段类型不符合协议（action/timeoutMs/args）。");
        }

        if (string.IsNullOrWhiteSpace(request.Action))
        {
            return SessionDecodeResult.Failure(SessionErrorCodes.BadRequest, "action 不能为空。");
        }

        if (request.TimeoutMs < 0 || request.TimeoutMs > SessionProtocol.MaxTimeoutMs)
        {
            return SessionDecodeResult.Failure(
                SessionErrorCodes.BadRequest,
                $"timeoutMs 超出范围：0..{SessionProtocol.MaxTimeoutMs}（0 表示用默认值）。");
        }

        if (request.Args is { } args && args.ValueKind != JsonValueKind.Object)
        {
            return SessionDecodeResult.Failure(SessionErrorCodes.BadRequest, "args 必须是 JSON 对象。");
        }

        return SessionDecodeResult.Success(new SessionMessage
        {
            Kind = SessionMessageKind.Request,
            Request = request,
        });
    }

    private static SessionDecodeResult DecodeResponse(string text)
    {
        var response = TryDeserialize<SessionResponse>(text);
        if (response is null)
        {
            return SessionDecodeResult.Failure(SessionErrorCodes.BadJson, "响应字段类型不符合协议（ok/code/resultPath/error）。");
        }

        // 显式写 "code": null 时反序列化会给出 null，这里归一成 OK，避免下游 switch 空引用
        var normalized = string.IsNullOrWhiteSpace(response.Code)
            ? response with { Code = SessionErrorCodes.Ok }
            : response;

        return SessionDecodeResult.Success(new SessionMessage
        {
            Kind = SessionMessageKind.Response,
            Response = normalized,
        });
    }

    private static SessionDecodeResult DecodeProgress(string text)
    {
        var progress = TryDeserialize<SessionProgressEvent>(text);
        if (progress is null)
        {
            return SessionDecodeResult.Failure(SessionErrorCodes.BadJson, "进度事件字段类型不符合协议（type/stage/data）。");
        }

        if (progress.Type is not ("stage" or "timer"))
        {
            return SessionDecodeResult.Failure(
                SessionErrorCodes.BadRequest, $"进度事件 type 非法：{progress.Type}（只允许 stage 或 timer）。");
        }

        if (string.IsNullOrWhiteSpace(progress.Stage))
        {
            return SessionDecodeResult.Failure(SessionErrorCodes.BadRequest, "进度事件 stage 不能为空。");
        }

        return SessionDecodeResult.Success(new SessionMessage
        {
            Kind = SessionMessageKind.Progress,
            Progress = progress,
        });
    }

    private static T? TryDeserialize<T>(string text)
        where T : class
    {
        try
        {
            return JsonSerializer.Deserialize<T>(text, Options);
        }
        catch (JsonException)
        {
            return null;
        }
    }

    /// <summary>
    /// 编码收尾：把「必须一行」这条约束变成可执行的检查，而不是只写在文档里。
    /// 序列化器本应把 CR/LF 转义成 <c>\r</c>/<c>\n</c>，一旦有人加了自定义转换器把它写回原字符，
    /// 这里立刻暴露，避免对端把一条消息读成两条。
    /// </summary>
    private static string FinishLine(string line)
    {
        if (line.Contains('\r') || line.Contains('\n'))
        {
            throw new InvalidOperationException("协议编码结果不得含物理换行（一条消息必须恰好一行）。");
        }

        if (line.Length > SessionProtocol.MaxLineChars)
        {
            throw new InvalidOperationException(
                $"协议编码结果超过单行上限：{line.Length} > {SessionProtocol.MaxLineChars} 字符。");
        }

        return line;
    }
}
