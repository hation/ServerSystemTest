using System.Text;

namespace BarcodeScanGui.Core.Compare;

/// <summary>本工具识别出的一个码及其来源图片（<c>来源图片</c> 列去掉 <c>#序号</c> 后缀）。</summary>
public sealed record ComparisonCode(string Text, IReadOnlyList<string> Sources);

/// <summary>对比中的一条码：<paramref name="ScannerLocation"/> 为扫描枪文件里的首个位置（本工具多出时为 <c>null</c>）。</summary>
public sealed record ComparisonItem(string Text, string? ScannerLocation, IReadOnlyList<string> Sources);

/// <summary>
/// 对比结果：<see cref="MissingInOurs"/> = 扫描枪有、图片方案没有（漏识别）；
/// <see cref="ExtraInOurs"/> = 图片方案有、扫描枪没有（可能误读）。
/// </summary>
public sealed record ComparisonResult(
    int ScannerTotal,
    int OursTotal,
    int MatchedCount,
    IReadOnlyList<ComparisonItem> MissingInOurs,
    IReadOnlyList<ComparisonItem> ExtraInOurs,
    IReadOnlyList<ComparisonItem> Matched);

public sealed record ComparisonOptions(bool IgnoreCase = false);

/// <summary>
/// 两侧按归一化键匹配（trim、去零宽字符，可选忽略大小写）；顺序稳定：漏识别按扫描枪读取顺序，
/// 多出与已匹配按本工具传入顺序。占位文本 <c>—</c> 一律排除。
/// </summary>
public static class ResultComparer
{
    private const string Placeholder = "—";

    public static ComparisonResult Compare(
        IReadOnlyList<ComparisonCode> ours,
        ScannerImportResult scanner,
        ComparisonOptions options)
    {
        ArgumentNullException.ThrowIfNull(ours);
        ArgumentNullException.ThrowIfNull(scanner);
        options ??= new ComparisonOptions();

        var scannerEntries = BuildScannerEntries(scanner, options.IgnoreCase);
        var oursEntries = BuildOursEntries(ours, options.IgnoreCase);

        var matched = new List<ComparisonItem>();
        var missing = new List<ComparisonItem>();
        var extra = new List<ComparisonItem>();

        foreach (var oursEntry in oursEntries)
        {
            if (scannerEntries.TryGetValue(oursEntry.Key, out var scannerEntry))
            {
                matched.Add(new ComparisonItem(oursEntry.Value.Text, scannerEntry.Location, oursEntry.Value.Sources));
            }
            else
            {
                extra.Add(new ComparisonItem(oursEntry.Value.Text, null, oursEntry.Value.Sources));
            }
        }

        foreach (var key in BuildScannerKeys(scanner, options.IgnoreCase))
        {
            if (oursEntries.ContainsKey(key))
            {
                continue;
            }

            var entry = scannerEntries[key];
            missing.Add(new ComparisonItem(entry.Text, entry.Location, Array.Empty<string>()));
        }

        return new ComparisonResult(
            scannerEntries.Count,
            oursEntries.Count,
            matched.Count,
            missing,
            extra,
            matched);
    }

    private static Dictionary<string, (string Text, string? Location)> BuildScannerEntries(
        ScannerImportResult scanner,
        bool ignoreCase)
    {
        var entries = new Dictionary<string, (string Text, string? Location)>(StringComparer.Ordinal);
        var locationByKey = new Dictionary<string, string>(StringComparer.Ordinal);
        if (scanner.Locations is not null)
        {
            foreach (var pair in scanner.Locations)
            {
                var key = Normalize(pair.Key, ignoreCase);
                if (key.Length > 0 && !locationByKey.ContainsKey(key))
                {
                    locationByKey[key] = pair.Value;
                }
            }
        }

        foreach (var code in scanner.Codes ?? Array.Empty<string>())
        {
            var key = Normalize(code, ignoreCase);
            if (key.Length == 0 || IsPlaceholder(key) || entries.ContainsKey(key))
            {
                continue;
            }

            entries[key] = (CleanText(code), locationByKey.TryGetValue(key, out var location) ? location : null);
        }

        return entries;
    }

    private static IReadOnlyList<string> BuildScannerKeys(ScannerImportResult scanner, bool ignoreCase)
    {
        var keys = new List<string>();
        var seen = new HashSet<string>(StringComparer.Ordinal);
        foreach (var code in scanner.Codes ?? Array.Empty<string>())
        {
            var key = Normalize(code, ignoreCase);
            if (key.Length == 0 || IsPlaceholder(key) || !seen.Add(key))
            {
                continue;
            }

            keys.Add(key);
        }

        return keys;
    }

    private static Dictionary<string, (string Text, IReadOnlyList<string> Sources)> BuildOursEntries(
        IReadOnlyList<ComparisonCode> ours,
        bool ignoreCase)
    {
        var entries = new Dictionary<string, (string Text, List<string> Sources)>(StringComparer.Ordinal);
        var order = new List<string>();

        foreach (var code in ours)
        {
            if (code is null)
            {
                continue;
            }

            var key = Normalize(code.Text, ignoreCase);
            if (key.Length == 0 || IsPlaceholder(key))
            {
                continue;
            }

            if (!entries.TryGetValue(key, out var entry))
            {
                entry = (CleanText(code.Text), new List<string>());
                entries[key] = entry;
                order.Add(key);
            }

            foreach (var source in code.Sources ?? Array.Empty<string>())
            {
                if (string.IsNullOrWhiteSpace(source))
                {
                    continue;
                }

                var trimmed = source.Trim();
                if (!entry.Sources.Contains(trimmed, StringComparer.Ordinal))
                {
                    entry.Sources.Add(trimmed);
                }
            }
        }

        var result = new Dictionary<string, (string Text, IReadOnlyList<string> Sources)>(StringComparer.Ordinal);
        foreach (var key in order)
        {
            var entry = entries[key];
            result[key] = (entry.Text, entry.Sources);
        }

        return result;
    }

    private static bool IsPlaceholder(string text) =>
        text is Placeholder or "-" or "–" or "－";

    private static string Normalize(string? text, bool ignoreCase)
    {
        var cleaned = CleanText(text);
        return ignoreCase ? cleaned.ToUpperInvariant() : cleaned;
    }

    /// <summary>展示用文本：去掉首尾空白与零宽/软连字符，避免用户复制到看不见的字符。</summary>
    private static string CleanText(string? text)
    {
        if (string.IsNullOrEmpty(text))
        {
            return string.Empty;
        }

        var builder = new StringBuilder(text.Length);
        foreach (var ch in text)
        {
            if (ch is >= '\u200B' and <= '\u200F' or '\u2060' or '\uFEFF' or '\u00AD')
            {
                continue;
            }

            builder.Append(ch);
        }

        return builder.ToString().Trim();
    }
}
