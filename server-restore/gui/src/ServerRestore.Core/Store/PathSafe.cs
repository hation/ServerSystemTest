using System.Text;

namespace ServerRestore.Core.Store;

/// <summary>
/// 文件名净化：快照目录名直接用设备上报的机型/序列号，必须挡住路径分隔符等非法字符，
/// 但中文原样保留（现场机型名多为中文，换成拼音或哈希会让人找不到机器）。
/// </summary>
public static class PathSafe
{
    /// <summary>净化后为空时的占位名。</summary>
    public const string Unknown = "UNKNOWN";

    /// <summary>Windows 文件名非法字符；控制字符一并替换（肉眼不可见，留在路径里排查困难）。</summary>
    private static readonly char[] Invalid = { '/', '\\', ':', '*', '?', '"', '<', '>', '|' };

    /// <summary>
    /// 把设备上报的任意文本折成可作单级目录名的字符串：非法字符 → <c>_</c>，中文保留。
    /// 首尾空白与结尾的点会被去掉（Windows 建目录时会静默丢弃它们，留着会让两个不同机型落到同一目录）。
    /// 净化后为空返回 <see cref="Unknown"/>。
    /// </summary>
    public static string Sanitize(string? value)
    {
        if (string.IsNullOrWhiteSpace(value))
        {
            return Unknown;
        }

        var builder = new StringBuilder(value.Length);
        foreach (var ch in value)
        {
            builder.Append(char.IsControl(ch) || Invalid.Contains(ch) ? '_' : ch);
        }

        var sanitized = builder.ToString().Trim().TrimEnd('.');
        return sanitized.Length == 0 ? Unknown : sanitized;
    }
}
