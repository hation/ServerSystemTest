using System.Text.RegularExpressions;

namespace H3CConfigGui.Core;

/// <summary>
/// 日志流打码：与 Config 参数装配同一正则族，专用于 ps1 stdout 流入行再打码
/// （防脚本回显 -Pass / -IpmiPass 密码）。用于日志流——命令预览 / cmdlog 落盘同样复用本类。
/// </summary>
public static class LogRedactor
{
    private static readonly Regex PassRegex = new(@"(-Pass\s+)(?:'[^']*(?:''[^']*)*'|\S+)", RegexOptions.Compiled);
    private static readonly Regex IpmiPassRegex = new(@"(-IpmiPass\s+)(?:'[^']*(?:''[^']*)*'|\S+)", RegexOptions.Compiled);

    /// <summary>打码流入行中的 -Pass / -IpmiPass 及其值 → ***；无密码行原样返回。</summary>
    public static string RedactLine(string line)
        => IpmiPassRegex.Replace(PassRegex.Replace(line, "${1}***"), "${1}***");
}
