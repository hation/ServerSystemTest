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

/// <summary>备份条目：Host/Time/Type 从文件名解析（字段 <c>&lt;ident&gt;-&lt;yyyyMMddHHmmss&gt;-backup.json</c>，镜像 <c>FRU-&lt;ident&gt;-&lt;yyyyMMddHHmmss&gt;.bin</c>；ident 为 SN 或规范化 host）。</summary>
public record BackupEntry(string Path, string FileName, string Host, DateTime Time, BackupType Type);

/// <summary>
/// 备份文件管理：<see cref="List"/> 扫 <c>backupRoot</c> 下 .json/.bin 备份；
/// <see cref="IsSameHost"/> 比对备份归属（字段备份优先比文件内 <c>sn</c>，无 sn 回退 <c>host</c> 字段；镜像比文件名前缀）。
/// 约定：损坏 JSON（字段备份无法解析）跳过；.bin 镜像不做内容校验；文件名不符合命名规则的文件跳过。
/// 兼容脚本实际命名：字段备份 <c>&lt;ident&gt;-&lt;ts&gt;-backup.json</c>；IPMI 镜像 <c>FRU-&lt;ident&gt;-&lt;ts&gt;.bin</c>。
/// ident 现为产品 SN（旧备份为 IP 主机名），两者都继续解析，不迁移旧文件。
/// </summary>
public class BackupManager
{
    /// <summary>字段备份：<c>&lt;ident&gt;-&lt;ts&gt;-backup.json</c>（GUI FileName(Field) 命名、脚本照写）。</summary>
    private static readonly Regex FieldFileNameRegex = new(
        @"^(?<host>.+)-(?<ts>\d{14})-backup\.json$", RegexOptions.Compiled);

    /// <summary>IPMI 镜像：<c>FRU-&lt;ident&gt;-&lt;ts&gt;.bin</c>（脚本 Backup-IpmiFruImage 自动产出）。</summary>
    private static readonly Regex FruImageFileNameRegex = new(
        @"^FRU-(?<host>.+)-(?<ts>\d{14})\.bin$", RegexOptions.Compiled);

    /// <summary>旧 GUI 命名 <c>&lt;ident&gt;-&lt;ts&gt;-backup.bin</c>（仅解析兼容，不再产出）。</summary>
    private static readonly Regex LegacyImageFileNameRegex = new(
        @"^(?<host>.+)-(?<ts>\d{14})-backup\.bin$", RegexOptions.Compiled);

    /// <summary>脚本 Get-IpmiHostPart 同款非法字符清洗：<c>[^A-Za-z0-9._-]</c> → <c>-</c>。</summary>
    private static readonly Regex InvalidHostCharsRegex = new(
        @"[^A-Za-z0-9._-]", RegexOptions.Compiled);

    private readonly string _backupRoot;

    public BackupManager(string backupRoot)
    {
        _backupRoot = backupRoot;
    }

    /// <summary>
    /// 生成备份文件名：字段 <c>&lt;ident&gt;-&lt;ts&gt;-backup.json</c>；镜像 <c>FRU-&lt;ident&gt;-&lt;ts&gt;.bin</c>。
    /// ident 为产品 SN（或规范化 host），按文件名安全规则清洗：非 <c>[A-Za-z0-9._-]</c> → <c>-</c>、保留大小写、空 → <c>unknown</c>。
    /// </summary>
    public string FileName(string ident, string ts, BackupType type)
        => type == BackupType.Image
            ? $"FRU-{SnPart(ident)}-{ts}.bin"
            : $"{SnPart(ident)}-{ts}-backup.json";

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

    /// <summary>
    /// 备份是否归属当前设备：字段备份优先比文件内 <c>sn</c>（大小写敏感，Ordinal）；备份无 sn 或当前 sn 未知 → 回退 <c>host</c> 比对。
    /// 镜像比对文件名前缀：当前 sn 非空时比 <see cref="SnPart"/>，否则比 <see cref="ImageHostPart"/>（兼容旧 host 命名）。
    /// </summary>
    public bool IsSameHost(string file, string host, string sn)
    {
        var type = TypeOf(file);
        if (type is null) { return false; }

        if (type == BackupType.Field)
        {
            var backupSn = TryReadSnField(file);
            if (!string.IsNullOrEmpty(backupSn) && !string.IsNullOrEmpty(sn))
            {
                return string.Equals(backupSn, sn, StringComparison.Ordinal);
            }

            var backupHost = TryReadHostField(file);
            var normalized = FruArgsBuilder.NormalizeHost(host);
            return backupHost is not null &&
                   string.Equals(FruArgsBuilder.NormalizeHost(backupHost), normalized, StringComparison.Ordinal);
        }

        // 镜像：从文件名前缀 FRU-<ident>- 解析归属标识。SN 命名优先按 SN 比对；
        // 同时保留 host 前缀比对，兼容旧 host 命名的镜像（SN 未知时亦然）。
        var parsed = TryParseEntry(file);
        if (parsed is null) { return false; }
        var expectedSn = string.IsNullOrEmpty(sn) ? null : SnPart(sn);
        return string.Equals(parsed.Host, expectedSn, StringComparison.Ordinal) ||
               string.Equals(parsed.Host, ImageHostPart(host), StringComparison.Ordinal);
    }

    /// <summary>按文件名解析条目；命名不合规或时间戳无法解析 → null。</summary>
    private static BackupEntry? TryParseEntry(string file)
    {
        var name = Path.GetFileName(file);

        var m = FieldFileNameRegex.Match(name);
        if (m.Success) { return BuildEntry(file, name, m, BackupType.Field); }

        m = FruImageFileNameRegex.Match(name);
        if (m.Success) { return BuildEntry(file, name, m, BackupType.Image); }

        m = LegacyImageFileNameRegex.Match(name);
        if (m.Success) { return BuildEntry(file, name, m, BackupType.Image); }

        return null;
    }

    private static BackupEntry? BuildEntry(string file, string name, Match m, BackupType type)
    {
        if (!DateTime.TryParseExact(m.Groups["ts"].Value, "yyyyMMddHHmmss",
                CultureInfo.InvariantCulture, DateTimeStyles.None, out var time))
        {
            return null;
        }
        return new BackupEntry(file, name, m.Groups["host"].Value, time, type);
    }

    /// <summary>标识（SN 或 host）清洗为文件名安全片段：非 <c>[A-Za-z0-9._-]</c> → <c>-</c>，保留大小写（SN 大小写敏感），空/全空白 → <c>unknown</c>。</summary>
    private static string SnPart(string ident)
    {
        if (string.IsNullOrWhiteSpace(ident)) { return "unknown"; }   // 全空白须在清洗前判定（清洗后变成 '-'，不再是空白）
        var s = InvalidHostCharsRegex.Replace(ident, "-");
        return string.IsNullOrEmpty(s) ? "unknown" : s;
    }

    /// <summary>镜像文件名 host 部分清洗，对齐脚本 Get-IpmiHostPart：去协议/尾斜杠、非法字符 → '-'、小写、空 → unknown。</summary>
    private static string ImageHostPart(string host)
    {
        var s = InvalidHostCharsRegex.Replace(FruArgsBuilder.NormalizeHost(host), "-");
        return string.IsNullOrEmpty(s) ? "unknown" : s;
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

    /// <summary>读字段备份内 sn 字段；非对象/缺字段/损坏 JSON → null。</summary>
    private static string? TryReadSnField(string file)
    {
        try
        {
            using var doc = JsonDocument.Parse(ReadAllText(file));
            if (doc.RootElement.ValueKind == JsonValueKind.Object &&
                doc.RootElement.TryGetProperty("sn", out var sn) &&
                sn.ValueKind == JsonValueKind.String)
            {
                return sn.GetString()?.Trim();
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
