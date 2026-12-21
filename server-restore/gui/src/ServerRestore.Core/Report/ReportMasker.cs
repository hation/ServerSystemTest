using System.Text.RegularExpressions;

namespace ServerRestore.Core.Report;

/// <summary>
/// 报告脱敏（<c>--mask</c>）：把 Markdown 报告里的设备标识替换成固定通配，让报告可对外分享而不泄露
/// 序列号 / IP / MAC / 主机名 / BMC 用户名。
/// <para>
/// 纯文本后处理：只对 <see cref="MarkdownReportWriter"/> 产出的字符串做替换，不改动既有渲染逻辑；
/// 同一原值一律掩成同一个占位（固定通配），不做可逆映射，也不联网、不读写文件。
/// </para>
/// <para>
/// 替换顺序敏感：先掩点分 IPv4、带分隔的 MAC、冒号分的 IPv6，再掩主机名（FQDN），最后掩序列号——
/// 让更具体的模式先命中，避免已掩掉的地址/时间戳被后续规则再吃一遍。
/// </para>
/// </summary>
public static class ReportMasker
{
    /// <summary>统一占位符。常规标识（SN / 主机名 / MAC / 用户名 / IPv6）整体掩成它。</summary>
    public const string Placeholder = "***";

    /// <summary>IPv4 保留点分形态，只把每段数字掩掉，便于一眼看出"这里原本是个地址"。</summary>
    private const string Ipv4Mask = "***.***.***.***";

    /// <summary>点分十进制 IPv4。</summary>
    private static readonly Regex Ipv4 = new(
        @"\b(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)\b",
        RegexOptions.Compiled);

    /// <summary>MAC：<c>AA:BB:CC:DD:EE:FF</c> / <c>AA-BB-CC-DD-EE-FF</c>（六组两位十六进制）。</summary>
    private static readonly Regex Mac = new(
        @"(?<![0-9A-Fa-f])(?:[0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}(?![0-9A-Fa-f])",
        RegexOptions.Compiled);

    /// <summary>IPv6：完整八组与 <c>::</c> 压缩形式。</summary>
    private static readonly Regex Ipv6 = new(
        @"(?<![0-9A-Fa-f:])(" +
        @"(?:[0-9A-Fa-f]{1,4}:){7}[0-9A-Fa-f]{1,4}" +
        @"|(?:[0-9A-Fa-f]{1,4}:){1,7}:" +
        @"|(?:[0-9A-Fa-f]{1,4}:){1,6}:[0-9A-Fa-f]{1,4}" +
        @"|(?:[0-9A-Fa-f]{1,4}:){1,5}(?::[0-9A-Fa-f]{1,4}){1,2}" +
        @"|(?:[0-9A-Fa-f]{1,4}:){1,4}(?::[0-9A-Fa-f]{1,4}){1,3}" +
        @"|(?:[0-9A-Fa-f]{1,4}:){1,3}(?::[0-9A-Fa-f]{1,4}){1,4}" +
        @"|(?:[0-9A-Fa-f]{1,4}:){1,2}(?::[0-9A-Fa-f]{1,4}){1,5}" +
        @"|[0-9A-Fa-f]{1,4}:(?::[0-9A-Fa-f]{1,4}){1,6}" +
        @"|:(?:(?::[0-9A-Fa-f]{1,4}){1,7}|:)" +
        @")(?![0-9A-Fa-f:])",
        RegexOptions.Compiled);

    /// <summary>
    /// 主机名：带常见 TLD 的 FQDN。要求常见后缀是为了不误伤报告里的点分标识
    /// （规则编号 <c>r1.identity.model</c>、小节标题 <c>Meta.Unknowns</c> 等最后一节并不是 TLD，不会被掩）。
    /// </summary>
    private static readonly Regex Hostname = new(
        @"\b[a-zA-Z][a-zA-Z0-9-]*(?:\.[a-zA-Z0-9][a-zA-Z0-9-]*)*\." +
        @"(?:com|cn|net|org|io|edu|gov|mil|info|biz|local|lan|intra|internal|corp|home)\b",
        RegexOptions.Compiled);

    /// <summary>
    /// 序列号：H3C 整机/部件 SN（6 位数字 + 字母打头 + 至少 3 位字母数字，如 <c>210235A1XXXX</c>）。
    /// 要求第 7 位起就是字母，才不会误吃快照号里的纯数字时间戳（<c>20260101T080000000</c>）。
    /// </summary>
    private static readonly Regex Serial = new(
        @"\b\d{6}[A-Z][A-Z0-9]{3,}\b",
        RegexOptions.Compiled);

    /// <summary>
    /// BMC 用户名：差异表里 bmc 域 <c>users[*].name</c> 行，掩掉「基线」「当前」两个取值单元。
    /// 用户名没有可枚举的固定特征，按报告结构定位最稳（纯文本规则无法可靠识别任意用户名）。
    /// 只锚行首、不锚行尾：报告按 <c>\r\n</c> 换行，行尾锚点会被行末的 <c>\r</c> 挡掉。
    /// </summary>
    private static readonly Regex UserNameRow = new(
        @"^(\| users(?:\[\d+\])?\.name) \| [^|]* \| [^|]* \| ([^|]*) \|",
        RegexOptions.Compiled | RegexOptions.Multiline);

    /// <summary>对报告正文脱敏：命中即替换成固定通配，未命中的内容原样保留。</summary>
    public static string Mask(string markdown)
    {
        if (string.IsNullOrEmpty(markdown))
        {
            return markdown;
        }

        var result = Ipv4.Replace(markdown, Ipv4Mask);
        result = Mac.Replace(result, Placeholder);
        result = Ipv6.Replace(result, Placeholder);
        result = Hostname.Replace(result, Placeholder);
        result = Serial.Replace(result, Placeholder);
        result = UserNameRow.Replace(result, "$1 | *** | *** | $2 |");
        return result;
    }
}
