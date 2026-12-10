using System.Text.RegularExpressions;

namespace ServerTools.Gui.Core;

/// <summary>
/// 日志流打码：与各工具参数装配同一正则族，专用于 ps1 stdout 流入行再打码
/// （防脚本回显 -Pass / -IpmiPass 密码）。用于日志流——命令预览 / cmdlog 落盘同样复用本类。
/// </summary>
public static class LogRedactor
{
    private static readonly Regex PassRegex = new(@"(-Pass\s+)(?:'[^']*(?:''[^']*)*'|\S+)", RegexOptions.Compiled);
    private static readonly Regex IpmiPassRegex = new(@"(-IpmiPass\s+)(?:'[^']*(?:''[^']*)*'|\S+)", RegexOptions.Compiled);

    /// <summary>打码流入行中的 -Pass / -IpmiPass 及其值 → ***；无密码行原样返回。</summary>
    public static string RedactLine(string line)
        => IpmiPassRegex.Replace(PassRegex.Replace(line, "${1}***"), "${1}***");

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
