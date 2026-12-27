using System.Text;
using AotoDevOpsGui.Core.Models;

namespace AotoDevOpsGui.Core.Config;

/// <summary>hosts.csv 读写与校验；列契约与 CLI <c>Import-BatHostsCsv</c> 一致。</summary>
public sealed class HostsCsvService
{
    /// <summary>已知列（CLI 读取的列）。</summary>
    public static readonly IReadOnlyList<string> KnownColumns = new[]
    {
        "ip",
        "brand",
        "hostname",
        "diskIndex",
        "allowReinstall",
        "note",
        "template",
    };

    public IReadOnlyList<HostEntry> Load(string path)
    {
        if (string.IsNullOrWhiteSpace(path))
        {
            throw new ArgumentException("hosts.csv 路径不能为空。", nameof(path));
        }

        if (!File.Exists(path))
        {
            throw new FileNotFoundException("hosts.csv 不存在。", path);
        }

        return Parse(File.ReadAllText(path, Encoding.UTF8));
    }

    public void Save(string path, IEnumerable<HostEntry> hosts)
    {
        if (string.IsNullOrWhiteSpace(path))
        {
            throw new ArgumentException("hosts.csv 路径不能为空。", nameof(path));
        }

        ArgumentNullException.ThrowIfNull(hosts);

        var entries = hosts.ToList();
        var extraColumns = CollectExtraColumns(entries);
        var fullPath = Path.GetFullPath(path);
        var directory = Path.GetDirectoryName(fullPath);
        if (!string.IsNullOrEmpty(directory))
        {
            Directory.CreateDirectory(directory);
        }

        var tempPath = fullPath + ".tmp-" + Guid.NewGuid().ToString("N");
        try
        {
            using (var writer = new StreamWriter(tempPath, append: false, new UTF8Encoding(encoderShouldEmitUTF8Identifier: true)))
            {
                WriteRow(writer, KnownColumns.Concat(extraColumns));
                foreach (var entry in entries)
                {
                    WriteRow(writer, BuildRowValues(entry, extraColumns));
                }
            }

            if (File.Exists(fullPath))
            {
                File.Replace(tempPath, fullPath, fullPath + ".bak");
            }
            else
            {
                File.Move(tempPath, fullPath);
            }
        }
        finally
        {
            if (File.Exists(tempPath))
            {
                File.Delete(tempPath);
            }
        }
    }

    public IReadOnlyList<string> Validate(IEnumerable<HostEntry> hosts)
    {
        ArgumentNullException.ThrowIfNull(hosts);

        var errors = new List<string>();
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var index = 0;
        foreach (var host in hosts)
        {
            index++;
            var ip = host.Ip?.Trim() ?? string.Empty;
            if (string.IsNullOrEmpty(ip))
            {
                errors.Add($"第 {index} 条主机：IP 不能为空。");
                continue;
            }

            if (!IsValidIpv4(ip))
            {
                errors.Add($"第 {index} 条主机：非法 IPv4 地址：{ip}");
                continue;
            }

            if (!seen.Add(ip))
            {
                errors.Add($"第 {index} 条主机：重复 IP：{ip}");
            }

            var diskRaw = host.DiskIndexRaw?.Trim() ?? string.Empty;
            if (diskRaw.Length > 0 && (!int.TryParse(diskRaw, out var diskIndex) || diskIndex < 0))
            {
                errors.Add($"第 {index} 条主机（{ip}）：非法 diskIndex：{diskRaw}");
            }
        }

        return errors;
    }

    public void WriteTemplate(string path)
    {
        Save(path, Array.Empty<HostEntry>());
    }

    internal static bool IsValidIpv4(string value)
    {
        var parts = value.Split('.');
        if (parts.Length != 4)
        {
            return false;
        }

        foreach (var part in parts)
        {
            if (part.Length == 0)
            {
                return false;
            }

            foreach (var ch in part)
            {
                if (ch < '0' || ch > '9')
                {
                    return false;
                }
            }

            if (!int.TryParse(part, out var number) || number < 0 || number > 255)
            {
                return false;
            }
        }

        return true;
    }

    internal static IReadOnlyList<HostEntry> Parse(string text)
    {
        var rows = ParseCsv(text);
        if (rows.Count == 0)
        {
            return Array.Empty<HostEntry>();
        }

        var header = rows[0];
        var columnIndex = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
        for (var i = 0; i < header.Count; i++)
        {
            var name = header[i].Trim().Trim('\uFEFF');
            if (name.Length == 0)
            {
                continue;
            }

            if (KnownColumns.Contains(name, StringComparer.OrdinalIgnoreCase))
            {
                columnIndex.TryAdd(name, i);
            }
        }

        var result = new List<HostEntry>(Math.Max(0, rows.Count - 1));
        for (var r = 1; r < rows.Count; r++)
        {
            var row = rows[r];
            if (row.All(string.IsNullOrWhiteSpace))
            {
                continue;
            }

            var entry = new HostEntry
            {
                Ip = GetCell(row, columnIndex, "ip").Trim(),
                Brand = GetCell(row, columnIndex, "brand").Trim(),
                Hostname = GetCell(row, columnIndex, "hostname").Trim(),
                DiskIndexRaw = GetCell(row, columnIndex, "diskIndex").Trim(),
                AllowReinstall = ParseBool(GetCell(row, columnIndex, "allowReinstall")),
                Note = GetCell(row, columnIndex, "note").Trim(),
                Template = GetCell(row, columnIndex, "template").Trim(),
            };

            for (var i = 0; i < header.Count && i < row.Count; i++)
            {
                var name = header[i].Trim().Trim('\uFEFF');
                if (name.Length > 0 && !KnownColumns.Contains(name, StringComparer.OrdinalIgnoreCase))
                {
                    entry.Extra[name] = row[i];
                }
            }

            result.Add(entry);
        }

        return result;
    }

    private static List<string> CollectExtraColumns(IReadOnlyList<HostEntry> entries)
    {
        var columns = new List<string>();
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var entry in entries)
        {
            foreach (var name in entry.Extra.Keys)
            {
                if (!KnownColumns.Contains(name, StringComparer.OrdinalIgnoreCase) && seen.Add(name))
                {
                    columns.Add(name);
                }
            }
        }

        return columns;
    }

    private static IReadOnlyList<string> BuildRowValues(HostEntry entry, IReadOnlyList<string> extraColumns)
    {
        var values = new List<string>(KnownColumns.Count + extraColumns.Count)
        {
            entry.Ip ?? string.Empty,
            entry.Brand ?? string.Empty,
            entry.Hostname ?? string.Empty,
            entry.DiskIndexRaw ?? string.Empty,
            entry.AllowReinstall ? "true" : "false",
            entry.Note ?? string.Empty,
            entry.Template ?? string.Empty,
        };

        foreach (var name in extraColumns)
        {
            values.Add(entry.Extra.TryGetValue(name, out var value) ? value : string.Empty);
        }

        return values;
    }

    private static void WriteRow(TextWriter writer, IEnumerable<string> values)
    {
        writer.WriteLine(string.Join(",", values.Select(EscapeCell)));
    }

    private static string EscapeCell(string value)
    {
        if (value.IndexOfAny(new[] { ',', '"', '\r', '\n' }) < 0)
        {
            return value;
        }

        return "\"" + value.Replace("\"", "\"\"", StringComparison.Ordinal) + "\"";
    }

    private static string GetCell(IReadOnlyList<string> row, IReadOnlyDictionary<string, int> index, string name)
    {
        return index.TryGetValue(name, out var i) && i < row.Count ? row[i] : string.Empty;
    }

    private static bool ParseBool(string raw)
    {
        var value = raw.Trim();
        return value.Equals("true", StringComparison.OrdinalIgnoreCase)
            || value == "1"
            || value.Equals("yes", StringComparison.OrdinalIgnoreCase);
    }

    private static List<List<string>> ParseCsv(string text)
    {
        var rows = new List<List<string>>();
        if (string.IsNullOrEmpty(text))
        {
            return rows;
        }

        var row = new List<string>();
        var field = new StringBuilder();
        var inQuotes = false;
        var hasContent = false;

        for (var i = 0; i < text.Length; i++)
        {
            var ch = text[i];
            if (inQuotes)
            {
                if (ch == '"')
                {
                    if (i + 1 < text.Length && text[i + 1] == '"')
                    {
                        field.Append('"');
                        i++;
                    }
                    else
                    {
                        inQuotes = false;
                    }
                }
                else
                {
                    field.Append(ch);
                }

                continue;
            }

            switch (ch)
            {
                case '"':
                    inQuotes = true;
                    hasContent = true;
                    break;
                case ',':
                    row.Add(field.ToString());
                    field.Clear();
                    hasContent = true;
                    break;
                case '\r':
                    if (i + 1 < text.Length && text[i + 1] == '\n')
                    {
                        i++;
                    }

                    row.Add(field.ToString());
                    field.Clear();
                    rows.Add(row);
                    row = new List<string>();
                    hasContent = false;
                    break;
                case '\n':
                    row.Add(field.ToString());
                    field.Clear();
                    rows.Add(row);
                    row = new List<string>();
                    hasContent = false;
                    break;
                default:
                    field.Append(ch);
                    hasContent = true;
                    break;
            }
        }

        if (hasContent || field.Length > 0 || row.Count > 0)
        {
            row.Add(field.ToString());
            rows.Add(row);
        }

        return rows;
    }
}
