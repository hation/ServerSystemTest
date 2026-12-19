using System.Security.Cryptography;
using System.Text;

namespace ServerRestore.Core.Store;

/// <summary>
/// 文件名净化：快照目录名直接用设备上报的机型/序列号（不可信输入），必须挡住路径分隔符、
/// Windows 保留设备名与超长名，但中文原样保留（现场机型名多为中文，换成拼音或哈希会让人找不到机器）。
/// </summary>
public static class PathSafe
{
    /// <summary>净化后为空时的占位名。</summary>
    public const string Unknown = "UNKNOWN";

    /// <summary>单段目录名上限：超长名截断后接短哈希，既保留可读前缀又留足余量避开长路径限制。</summary>
    internal const int MaxNameLength = 64;

    private const int HashLength = 8;

    /// <summary>Windows 文件名非法字符；控制字符一并替换（肉眼不可见，留在路径里排查困难）。</summary>
    private static readonly char[] Invalid = { '/', '\\', ':', '*', '?', '"', '<', '>', '|' };

    /// <summary>Windows 保留设备名：这些名字建目录/建文件会失败或指向设备。</summary>
    private static readonly HashSet<string> ReservedNames = new(StringComparer.OrdinalIgnoreCase)
    {
        "CON", "PRN", "AUX", "NUL",
        "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9",
        "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9",
    };

    /// <summary>
    /// 把设备上报的任意文本折成可作单级目录名的字符串：非法字符 → <c>_</c>，中文保留；
    /// 首尾空白与结尾的点会被去掉（Windows 建目录时会静默丢弃它们，留着会让两个不同机型落到同一目录）；
    /// 超长名截断并追加稳定短哈希；命中保留设备名时加 <c>_</c> 前缀。净化后为空返回 <see cref="Unknown"/>。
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
        if (sanitized.Length == 0)
        {
            return Unknown;
        }

        if (sanitized.Length > MaxNameLength)
        {
            sanitized = Shorten(sanitized);
        }

        return IsReserved(sanitized) ? "_" + sanitized : sanitized;
    }

    /// <summary>保留原名前半段 + <c>-</c> + 8 位 SHA-256 短哈希（跨进程稳定，且不同长名不会截成同一目录）。</summary>
    private static string Shorten(string name)
    {
        var head = name[..(MaxNameLength - HashLength - 1)];
        if (char.IsHighSurrogate(head[^1]))
        {
            // 别把代理对（emoji 等）截成半个字符
            head = head[..^1];
        }

        return $"{head}-{ShortHash(name)}";
    }

    private static string ShortHash(string text) =>
        Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(text)))[..HashLength].ToLowerInvariant();

    /// <summary>Windows 按"第一个点之前的部分"判定保留名：<c>CON</c>、<c>con.txt</c>、<c>Nul</c> 都不合法。</summary>
    private static bool IsReserved(string name) => ReservedNames.Contains(name.Split('.')[0]);
}
