namespace BarcodeScanGui.Core.Http;

public static class QueryString
{
    public static IReadOnlyDictionary<string, string> Parse(string rawQuery)
    {
        var result = new Dictionary<string, string>(StringComparer.Ordinal);
        if (string.IsNullOrEmpty(rawQuery))
        {
            return result;
        }

        foreach (var pair in rawQuery.Split('&'))
        {
            if (pair.Length == 0)
            {
                continue;
            }

            var equalsIndex = pair.IndexOf('=');
            var rawKey = equalsIndex < 0 ? pair : pair[..equalsIndex];
            var rawValue = equalsIndex < 0 ? string.Empty : pair[(equalsIndex + 1)..];

            var key = Decode(rawKey);
            if (key.Length == 0 || result.ContainsKey(key))
            {
                continue;
            }

            result[key] = Decode(rawValue);
        }

        return result;
    }

    private static string Decode(string value) =>
        Uri.UnescapeDataString(value.Replace('+', ' '));
}
