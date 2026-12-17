using System.Text;
using System.Text.Json;

namespace ServerTools.Gui.Core;

/// <summary>
/// 保留表持久化：单文件 JSON <c>{ "reservations": [ { "mac": "...", "ip": "..." } ] }</c>。
/// 约定：写入采用原子替换（临时文件 + <see cref="File.Replace(string, string, string)"/>／
/// <see cref="File.Move(string, string)"/>），避免中断留下半截文件；
/// 读取容错（文件缺失/空/非法 JSON/坏行一律跳过，绝不抛），按 MAC 去重（大小写不敏感）。
/// 仅保存 MAC/IP，不含任何口令。
/// </summary>
public static class DhcpReservationStore
{
    private static readonly JsonSerializerOptions Options = new()
    {
        WriteIndented = true,
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        PropertyNameCaseInsensitive = true,
    };

    /// <summary>默认路径：<c>%LOCALAPPDATA%\ServerTools\dhcp-reservations.json</c>。</summary>
    public static string DefaultPath() => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "ServerTools", "dhcp-reservations.json");

    /// <summary>读取保留表；文件缺失/空/非法/坏行 → 跳过（不抛），按 MAC 去重。</summary>
    public static IReadOnlyList<DhcpReservation> Load(string path)
    {
        if (string.IsNullOrWhiteSpace(path) || !File.Exists(path))
        {
            return Array.Empty<DhcpReservation>();
        }

        string text;
        try
        {
            text = File.ReadAllText(path).TrimStart('\uFEFF');
        }
        catch (IOException) { return Array.Empty<DhcpReservation>(); }
        catch (UnauthorizedAccessException) { return Array.Empty<DhcpReservation>(); }

        if (string.IsNullOrWhiteSpace(text))
        {
            return Array.Empty<DhcpReservation>();
        }

        try
        {
            using var document = JsonDocument.Parse(text);
            if (document.RootElement.ValueKind != JsonValueKind.Object
                || !TryGetProperty(document.RootElement, "reservations", out var array)
                || array.ValueKind != JsonValueKind.Array)
            {
                return Array.Empty<DhcpReservation>();
            }

            var result = new List<DhcpReservation>();
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var element in array.EnumerateArray())
            {
                if (element.ValueKind != JsonValueKind.Object) { continue; }

                var mac = ReadString(element, "mac")?.Trim();
                var ip = ReadString(element, "ip")?.Trim();
                if (string.IsNullOrWhiteSpace(mac) || string.IsNullOrWhiteSpace(ip)) { continue; }
                if (!seen.Add(mac)) { continue; }

                result.Add(new DhcpReservation(mac, ip));
            }

            return result;
        }
        catch (JsonException) { return Array.Empty<DhcpReservation>(); }
    }

    /// <summary>原子写入保留表（按 MAC 去重、自动创建父目录）。</summary>
    public static void Save(string path, IReadOnlyList<DhcpReservation> reservations)
    {
        var payload = JsonSerializer.Serialize(
            new ReservationFile { Reservations = Dedupe(reservations) }, Options);

        var dir = Path.GetDirectoryName(path);
        if (!string.IsNullOrEmpty(dir)) { Directory.CreateDirectory(dir); }

        var temp = $"{path}.{Guid.NewGuid():N}.tmp";
        try
        {
            File.WriteAllText(temp, payload, new UTF8Encoding(false));
            if (File.Exists(path))
            {
                File.Replace(temp, path, null);
            }
            else
            {
                File.Move(temp, path);
            }
        }
        finally
        {
            if (File.Exists(temp)) { File.Delete(temp); }
        }
    }

    private static IReadOnlyList<DhcpReservation> Dedupe(IReadOnlyList<DhcpReservation> reservations)
    {
        if (reservations is null || reservations.Count == 0)
        {
            return Array.Empty<DhcpReservation>();
        }

        var result = new List<DhcpReservation>(reservations.Count);
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var item in reservations)
        {
            if (item is null || string.IsNullOrWhiteSpace(item.Mac)) { continue; }

            var mac = item.Mac.Trim();
            if (!seen.Add(mac)) { continue; }

            result.Add(new DhcpReservation(mac, (item.Ip ?? string.Empty).Trim()));
        }

        return result;
    }

    private static bool TryGetProperty(JsonElement obj, string name, out JsonElement value)
    {
        foreach (var property in obj.EnumerateObject())
        {
            if (string.Equals(property.Name, name, StringComparison.OrdinalIgnoreCase))
            {
                value = property.Value;
                return true;
            }
        }

        value = default;
        return false;
    }

    private static string? ReadString(JsonElement obj, string name)
        => TryGetProperty(obj, name, out var value) && value.ValueKind == JsonValueKind.String
            ? value.GetString()
            : null;

    private sealed class ReservationFile
    {
        public IReadOnlyList<DhcpReservation> Reservations { get; init; } = Array.Empty<DhcpReservation>();
    }
}
