using System.Text;

namespace BarcodeScanGui.Core.Server;

/// <summary>
/// 上传页模板占位替换（<c>{{token}}</c> / <c>{{maxEdge}}</c>）。
/// 纯字符串处理放在 Core，便于在无 WPF 的测试进程里验证；页面本身仍以 URL query 为准。
/// </summary>
public static class UploadPageTemplate
{
    public const string TokenPlaceholder = "{{token}}";
    public const string MaxEdgePlaceholder = "{{maxEdge}}";

    /// <summary>
    /// 把占位符替换为 JS 字符串字面量内容；<paramref name="token"/> / <paramref name="maxEdge"/> 为空时替换为空串，
    /// 页面运行时会回退到 <c>location.search</c> 中的 <c>t</c> / <c>maxEdge</c>。
    /// </summary>
    public static string Render(string template, string? token = null, string? maxEdge = null)
    {
        ArgumentNullException.ThrowIfNull(template);

        return template
            .Replace(TokenPlaceholder, EscapeJsString(token), StringComparison.Ordinal)
            .Replace(MaxEdgePlaceholder, EscapeJsString(maxEdge), StringComparison.Ordinal);
    }

    private static string EscapeJsString(string? value)
    {
        if (string.IsNullOrEmpty(value))
        {
            return string.Empty;
        }

        var builder = new StringBuilder(value.Length);
        foreach (var ch in value)
        {
            switch (ch)
            {
                case '\\':
                    builder.Append("\\\\");
                    break;
                case '"':
                    builder.Append("\\\"");
                    break;
                case '\r':
                    builder.Append("\\r");
                    break;
                case '\n':
                    builder.Append("\\n");
                    break;
                // 防止值里出现 </script> 提前闭合内联脚本。
                case '<':
                    builder.Append("\\u003c");
                    break;
                // U+2028/U+2029 在 JS 字符串字面量中非法，必须转义成 \u2028/\u2029。
                case '\u2028':
                    builder.Append("\\u2028");
                    break;
                case '\u2029':
                    builder.Append("\\u2029");
                    break;
                default:
                    builder.Append(ch);
                    break;
            }
        }

        return builder.ToString();
    }
}
