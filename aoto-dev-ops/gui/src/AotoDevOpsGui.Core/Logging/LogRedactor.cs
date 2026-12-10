using System.Text.RegularExpressions;

namespace AotoDevOpsGui.Core.Logging;

/// <summary>
/// 日志脱敏兜底：把命令行/日志文本中的口令替换为 <c>***</c>。
/// 仅做模式匹配，不解析语法；所有落盘日志写入前必须经过本类。
/// </summary>
public static class LogRedactor
{
    private const string Mask = "***";

    private static readonly Regex[] Patterns =
    {
        new(@"-Pass\s+'[^']*'", RegexOptions.Compiled),
        new(@"-NewPass\s+'[^']*'", RegexOptions.Compiled),
        new(@"pass(?:word)?\s*=\s*[^&;\s]+", RegexOptions.Compiled | RegexOptions.IgnoreCase),
        new(@"cifs://[^:]+:[^@]+@", RegexOptions.Compiled),
        new(@"-Pass\s+""[^""]*""", RegexOptions.Compiled),
        new(@"-NewPass\s+""[^""]*""", RegexOptions.Compiled),
        new(@"""(?:pass|password|newPassword)""\s*:\s*""[^""]*""", RegexOptions.Compiled | RegexOptions.IgnoreCase),
        // 无引号形式；排除 $env: 变量引用（cmdlog 只记录变量名 + ***，不含明文）
        new(@"-Pass\s+(?<!['""])[^\s'""$]+", RegexOptions.Compiled),
        new(@"-NewPass\s+(?<!['""])[^\s'""$]+", RegexOptions.Compiled),
    };

    /// <summary>返回脱敏后的新字符串；无口令时不改动原文本。</summary>
    public static string Redact(string text)
    {
        if (string.IsNullOrEmpty(text))
        {
            return text;
        }

        var result = text;
        foreach (var pattern in Patterns)
        {
            result = pattern.Replace(result, Mask);
        }

        return result;
    }
}
