using System.Text;

namespace BarcodeScanGui.Core.Http;

public static class FileNameNormalizer
{
    private const int MaxBodyLength = 60;
    private const string FallbackName = "image.jpg";
    private const string Extension = ".jpg";

    private static readonly char[] PathSeparators = { '\\', '/' };
    private static readonly char[] IllegalChars = { '<', '>', ':', '"', '|', '?', '*' };
    private static readonly char[] BodyTrimChars = { ' ', '\t', '.', '_' };

    public static string Normalize(string rawName)
    {
        if (string.IsNullOrWhiteSpace(rawName))
        {
            return FallbackName;
        }

        var flattened = new StringBuilder(rawName.Length);
        foreach (var segment in rawName.Split(PathSeparators))
        {
            var part = segment.Trim();
            if (part.Length == 0 || part == "." || part == "..")
            {
                continue;
            }

            if (flattened.Length > 0)
            {
                flattened.Append('_');
            }

            flattened.Append(part);
        }

        var cleaned = Sanitize(flattened.ToString());
        var dot = cleaned.LastIndexOf('.');
        var body = TrimBody(dot < 0 ? cleaned : cleaned[..dot]);
        if (body.Length > MaxBodyLength)
        {
            body = TrimBody(body[..MaxBodyLength]);
        }

        return body.Length == 0 ? FallbackName : body + Extension;
    }

    public static string MakeUnique(string normalized, IEnumerable<string> existingNames)
    {
        ArgumentNullException.ThrowIfNull(normalized);
        ArgumentNullException.ThrowIfNull(existingNames);

        var taken = new HashSet<string>(existingNames, StringComparer.OrdinalIgnoreCase);
        if (!taken.Contains(normalized))
        {
            return normalized;
        }

        var dot = normalized.LastIndexOf('.');
        var body = dot > 0 ? normalized[..dot] : normalized;
        var extension = dot > 0 ? normalized[dot..] : string.Empty;

        for (var index = 2; ; index++)
        {
            var candidate = body + " (" + index + ")" + extension;
            if (!taken.Contains(candidate))
            {
                return candidate;
            }
        }
    }

    private static string Sanitize(string value)
    {
        var builder = new StringBuilder(value.Length);
        var pendingSeparator = false;

        foreach (var ch in value)
        {
            if (ch < ' ' || ch == '\u007F')
            {
                continue;
            }

            if (ch == '_' || char.IsWhiteSpace(ch) || Array.IndexOf(IllegalChars, ch) >= 0)
            {
                pendingSeparator = builder.Length > 0;
                continue;
            }

            if (pendingSeparator)
            {
                builder.Append('_');
                pendingSeparator = false;
            }

            builder.Append(ch);
        }

        return builder.ToString();
    }

    private static string TrimBody(string value) => value.Trim(BodyTrimChars);
}
