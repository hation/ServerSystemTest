using System.Text.RegularExpressions;

namespace ServerTools.Gui.Core;

/// <summary>
/// 日志流打码：与各工具参数装配同一正则族，专用于 ps1 stdout 流入行再打码
/// （防脚本回显 -Pass / -IpmiPass / -NewPass 等口令）。
/// 模式为 h3c 与 aoto 两实现的<b>并集（超集）</b>：h3c 的 -Pass/-IpmiPass（保留开关名）连同
/// aoto 的 -Pass/-NewPass（引号/无引号）、<c>pass(?:word)?=</c>、<c>cifs://user:pass@</c>、
/// JSON 口令字段；任一方原有模式都不丢失。用于日志流——命令预览 / cmdlog 落盘同样复用本类。
/// </summary>
public static class LogRedactor
{
    private const string Mask = "***";

    /// <summary>
    /// 口令取值：单引号（含 '' 转义）、双引号、无引号。
    /// 无引号分支用负向先行断言排除 <c>$env:</c> 等 PowerShell 变量引用（aoto 契约：原样保留变量名，
    /// 不落明文），其余无引号取值仍<b>完整</b>打码、不留 <c>$</c> 之后的明文尾巴。
    /// </summary>
    private const string Value = "(?:'[^']*(?:''[^']*)*'|\"[^\"]*\"|(?!\\$env:)\\S+)";

    /// <summary>(正则, 替换模板)：开关型保留开关名（<c>${1}***</c>），其余整体打码。</summary>
    private static readonly (Regex Pattern, string Replacement)[] Patterns =
    {
        // h3c 参数族（保留开关名）
        (new(@"(-Pass\s+)" + Value, RegexOptions.Compiled), "${1}" + Mask),
        (new(@"(-IpmiPass\s+)" + Value, RegexOptions.Compiled), "${1}" + Mask),
        // aoto 参数族（保留开关名）
        (new(@"(-NewPass\s+)" + Value, RegexOptions.Compiled), "${1}" + Mask),
        // key=value 形式（aoto 原模式，大小写不敏感）
        (new(@"pass(?:word)?\s*=\s*[^&;\s]+", RegexOptions.Compiled | RegexOptions.IgnoreCase), Mask),
        // cifs://user:pass@host（aoto 原模式）
        (new(@"cifs://[^:]+:[^@]+@", RegexOptions.Compiled), Mask),
        // JSON 口令字段（aoto 原模式，大小写不敏感）
        (new(@"""(?:pass|password|newPassword)""\s*:\s*""[^""]*""", RegexOptions.Compiled | RegexOptions.IgnoreCase), Mask),
    };

    /// <summary>打码流入行中的口令（-Pass/-IpmiPass/-NewPass、pass(?:word)?=、cifs://、JSON 口令字段）→ ***；无口令行原样返回。</summary>
    public static string RedactLine(string line)
    {
        var result = line;
        foreach (var (pattern, replacement) in Patterns)
        {
            result = pattern.Replace(result, replacement);
        }

        return result;
    }

    /// <summary>逐行调用 <see cref="RedactLine"/> 打码整段文本（按 '\n' 切分、保留 '\r\n'，不改动无口令内容）。</summary>
    public static string Redact(string text)
    {
        if (string.IsNullOrEmpty(text))
        {
            return text;
        }

        var lines = text.Split('\n');
        for (var i = 0; i < lines.Length; i++)
        {
            lines[i] = RedactLine(lines[i]);
        }

        return string.Join('\n', lines);
    }
}
