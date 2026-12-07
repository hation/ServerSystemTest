using System.Globalization;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace H3CFruGui.Core;

/// <summary>备份类型：Field = .json 字段备份；Image = .bin EEPROM 镜像。</summary>
public enum BackupType
{
    Field,
    Image,
}

/// <summary>备份条目：Host/Time/Type 从文件名 <c>&lt;host&gt;-&lt;yyyyMMddHHmmss&gt;-backup.&lt;ext&gt;</c> 解析。</summary>
public record BackupEntry(string Path, string FileName, string Host, DateTime Time, BackupType Type);

/// <summary>
/// 备份文件管理：<see cref="List"/> 扫 <c>backupRoot</c> 下 .json/.bin 备份；
/// <see cref="IsSameHost"/> 用 <see cref="FruArgsBuilder.NormalizeHost"/> 比对备份归属主机（字段备份读文件内 host 字段，镜像读文件名前缀）。
/// 约定：损坏 JSON（字段备份无法解析）跳过；.bin 镜像不做内容校验；文件名不符合命名规则的文件跳过。
/// </summary>
public class BackupManager
{
    private static readonly Regex FileNameRegex = new(
        @"^(?<host>.+)-(?<ts>\d{14})-backup\.(?<ext>json|bin)$", RegexOptions.Compiled);

    private readonly string _backupRoot;

    public BackupManager(string backupRoot)
    {
        _backupRoot = backupRoot;
    }

    /// <summary>生成备份文件名：<c>&lt;host&gt;-&lt;ts&gt;-backup.json|.bin</c>。</summary>
    public string FileName(string host, string ts, BackupType type)
        => $"{host}-{ts}-backup.{(type == BackupType.Image ? "bin" : "json")}";

    /// <summary>列出全部备份（按时间倒序）；目录缺失/为空 → 空列表；损坏字段备份 JSON 与命名不合规文件跳过。</summary>
    public IReadOnlyList<BackupEntry> List()
    {
        if (string.IsNullOrEmpty(_backupRoot) || !Directory.Exists(_backupRoot))
        {
            return Array.Empty<BackupEntry>();
        }

        var entries = new List<BackupEntry>();
        foreach (var file in Directory.EnumerateFiles(_backupRoot)
                     .Where(f => f.EndsWith(".json", StringComparison.OrdinalIgnoreCase) ||
                                 f.EndsWith(".bin", StringComparison.OrdinalIgnoreCase)))
        {
            var entry = TryParseEntry(file);
            if (entry is null) { continue; }
            if (entry.Type == BackupType.Field && !IsValidJson(file)) { continue; }
            entries.Add(entry);
        }
        return entries.OrderByDescending(e => e.Time).ThenBy(e => e.FileName, StringComparer.Ordinal).ToArray();
    }

    /// <summary>备份是否归属给定主机（协议/尾斜杠/大小写差异经 NormalizeHost 归一）。</summary>
    public bool IsSameHost(string file, string host)
    {
        var type = TypeOf(file);
        if (type is null) { return false; }
        var normalized = FruArgsBuilder.NormalizeHost(host);

        if (type == BackupType.Field)
        {
            var backupHost = TryReadHostField(file);
            return backupHost is not null &&
                   string.Equals(FruArgsBuilder.NormalizeHost(backupHost), normalized, StringComparison.Ordinal);
        }

        var parsed = TryParseEntry(file);
        return parsed is not null &&
               string.Equals(FruArgsBuilder.NormalizeHost(parsed.Host), normalized, StringComparison.Ordinal);
    }

    /// <summary>按文件名解析条目；命名不合规或时间戳无法解析 → null。</summary>
    private static BackupEntry? TryParseEntry(string file)
    {
        var m = FileNameRegex.Match(Path.GetFileName(file));
        if (!m.Success) { return null; }
        if (!DateTime.TryParseExact(m.Groups["ts"].Value, "yyyyMMddHHmmss",
                CultureInfo.InvariantCulture, DateTimeStyles.None, out var time))
        {
            return null;
        }
        var type = m.Groups["ext"].Value.Equals("bin", StringComparison.OrdinalIgnoreCase)
            ? BackupType.Image
            : BackupType.Field;
        return new BackupEntry(file, Path.GetFileName(file), m.Groups["host"].Value, time, type);
    }

    /// <summary>字段备份 JSON 可解析性校验（脚本写盘带 UTF8 BOM，去 BOM 后解析）。</summary>
    private static bool IsValidJson(string file)
    {
        try
        {
            using var doc = JsonDocument.Parse(ReadAllText(file));
            return true;
        }
        catch (JsonException) { return false; }
    }

    /// <summary>读字段备份内 host 字段；非对象/缺字段/损坏 JSON → null。</summary>
    private static string? TryReadHostField(string file)
    {
        try
        {
            using var doc = JsonDocument.Parse(ReadAllText(file));
            if (doc.RootElement.ValueKind == JsonValueKind.Object &&
                doc.RootElement.TryGetProperty("host", out var host) &&
                host.ValueKind == JsonValueKind.String)
            {
                return host.GetString();
            }
        }
        catch (JsonException) { /* 损坏 JSON → null */ }
        return null;
    }

    private static BackupType? TypeOf(string file)
    {
        var ext = Path.GetExtension(file);
        return ext.Equals(".json", StringComparison.OrdinalIgnoreCase) ? BackupType.Field
            : ext.Equals(".bin", StringComparison.OrdinalIgnoreCase) ? BackupType.Image
            : null;
    }

    /// <summary>读全部文本并去 UTF8 BOM（脚本 WriteAllText UTF8Encoding($true) 写盘带 BOM）。</summary>
    private static string ReadAllText(string file) => File.ReadAllText(file).TrimStart('\uFEFF');
}
