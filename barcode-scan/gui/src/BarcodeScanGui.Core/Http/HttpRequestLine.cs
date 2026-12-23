namespace BarcodeScanGui.Core.Http;

public record HttpRequestLine(string Method, string Path, string RawQuery, bool IsMalformed)
{
    private static readonly HashSet<string> KnownMethods = new(StringComparer.Ordinal)
    {
        "GET",
        "POST",
        "HEAD",
        "PUT",
        "DELETE",
        "OPTIONS",
        "PATCH",
        "TRACE",
        "CONNECT",
    };

    public static HttpRequestLine Parse(string line)
    {
        ArgumentNullException.ThrowIfNull(line);

        var tokens = line.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
        if (tokens.Length < 2)
        {
            return Malformed();
        }

        var method = tokens[0].ToUpperInvariant();
        if (!KnownMethods.Contains(method))
        {
            return new HttpRequestLine(method, string.Empty, string.Empty, true);
        }

        var target = tokens[1];
        var queryIndex = target.IndexOf('?');
        var path = queryIndex < 0 ? target : target[..queryIndex];
        var rawQuery = queryIndex < 0 ? string.Empty : target[(queryIndex + 1)..];

        var hasVersion = tokens.Length == 3
            && tokens[2].StartsWith("HTTP/", StringComparison.OrdinalIgnoreCase);

        return new HttpRequestLine(method, path, rawQuery, !hasVersion);
    }

    private static HttpRequestLine Malformed() =>
        new(string.Empty, string.Empty, string.Empty, true);
}
