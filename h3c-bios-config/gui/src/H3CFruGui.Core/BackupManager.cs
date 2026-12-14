using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace H3CFruGui.Core;

/// <summary>备份类型：Field = .json 字段备份；Image = .bin EEPROM 镜像。</summary>
public enum BackupType
{
    Field,
    Image,
}

/// <summary>
/// 备份条目：Host/Time/Type 从文件名解析（字段 <c>&lt;ident&gt;-&lt;yyyyMMddHHmmss&gt;-backup.json</c>，镜像
/// <c>FRU-&lt;ident&gt;-&lt;yyyyMMddHHmmss&gt;.bin</c> 或 <c>FRU-&lt;SN|NOSN&gt;-dev&lt;id&gt;[-&lt;name&gt;]-&lt;ts&gt;.bin</c>；ident 为 SN 或规范化 host）。
/// <see cref="IdentityId"/> / <see cref="DeviceLabel"/> 由 <see cref="BackupManager.List(string?)"/> 按 sidecar → 注册表 → 文件名填充。
/// </summary>
public record BackupEntry(string Path, string FileName, string Host, DateTime Time, BackupType Type)
{
    /// <summary>所属身份（<c>fru-identity.json</c> 的 identityId）；无 sidecar/注册表记录时 null。</summary>
    public string? IdentityId { get; init; }

    /// <summary>设备标签：<c>设备名(ID)</c>，缺设备名用 <c>设备 n</c>，都缺为空串。</summary>
    public string DeviceLabel { get; init; } = "";
}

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

    /// <summary>IPMI 镜像：<c>FRU-&lt;ident&gt;-&lt;ts&gt;.bin</c>（脚本 Backup-IpmiFruImage 旧命名）。</summary>
    private static readonly Regex FruImageFileNameRegex = new(
        @"^FRU-(?<host>.+)-(?<ts>\d{14})\.bin$", RegexOptions.Compiled);

    /// <summary>
    /// 设备号感知的新镜像命名：<c>FRU-&lt;SN|NOSN&gt;-dev&lt;id&gt;[-&lt;name&gt;]-&lt;ts&gt;.bin</c>
    /// （脚本 H3C-IpmiFru.ps1 <c>Backup-IpmiFruImage</c> 产出；名称段为空或占位名 System 时整段省略）。
    /// 必须先于 <see cref="FruImageFileNameRegex"/> 匹配，否则贪婪的旧正则会把 <c>SN-dev9-RISERA</c> 整体当 host。
    /// </summary>
    private static readonly Regex DeviceImageFileNameRegex = new(
        @"^FRU-(?<host>.+?)-dev(?<id>\d+)(?:-(?<name>.+?))?-?(?<ts>\d{14})\.bin$", RegexOptions.Compiled);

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

    /// <summary>
    /// 列出全部备份（按时间倒序）；目录缺失/为空 → 空列表；损坏字段备份 JSON 与命名不合规文件跳过。
    /// 每条填 <see cref="BackupEntry.IdentityId"/> 与 <see cref="BackupEntry.DeviceLabel"/>（sidecar 优先、注册表次之、
    /// 新命名镜像再用文件名里的设备段兜底）。<paramref name="currentIdentityId"/> 非空时，属于该身份的条目排最前
    /// （各自内部仍按时间倒序）；null 等价旧行为。
    /// </summary>
    public IReadOnlyList<BackupEntry> List(string? currentIdentityId = null)
    {
        if (string.IsNullOrEmpty(_backupRoot) || !Directory.Exists(_backupRoot))
        {
            return Array.Empty<BackupEntry>();
        }

        var store = new FruIdentityStore(_backupRoot);
        var entries = new List<BackupEntry>();
        foreach (var file in Directory.EnumerateFiles(_backupRoot)
                     .Where(f => f.EndsWith(".json", StringComparison.OrdinalIgnoreCase) ||
                                 f.EndsWith(".bin", StringComparison.OrdinalIgnoreCase)))
        {
            var entry = TryParseEntry(file);
            if (entry is null) { continue; }
            if (entry.Type == BackupType.Field && !IsValidJson(file)) { continue; }
            entries.Add(WithIdentity(entry, store));
        }

        return entries
            .OrderByDescending(e => !string.IsNullOrEmpty(currentIdentityId) &&
                                    string.Equals(e.IdentityId, currentIdentityId, StringComparison.Ordinal))
            .ThenByDescending(e => e.Time)
            .ThenBy(e => e.FileName, StringComparer.Ordinal)
            .ToArray();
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

    /// <summary>
    /// 登录/查看成功后的快照备份：内容与最近一次字段备份相同则复用（Created = false），否则按 <c>&lt;ident&gt;-&lt;ts&gt;-backup.json</c> 写单行 JSON。
    /// ident 为 SN（Trim）或规范化 host；JSON 附 <c>sn</c> 与规范化 <c>host</c>，可被脚本 <c>-Action Set -JsonFile</c> 直接恢复。
    /// 同秒重复文件名已存在 → 不覆盖，返回 <c>(path, false)</c>；任何异常 → <c>(null, false)</c>。
    /// </summary>
    public (string? Path, bool Created) EnsureSnapshot(string host, string sn, FruResult result, DateTime? now = null)
    {
        try
        {
            var ident = string.IsNullOrWhiteSpace(sn) ? FruArgsBuilder.NormalizeHost(host) : sn.Trim();
            var fields = SnapshotFields(result);

            var latest = Latest(ident);
            if (latest != null && AreSameFields(latest.Path, fields)) { return (latest.Path, false); }

            var path = Path.Combine(_backupRoot,
                FileName(ident, (now ?? DateTime.Now).ToString("yyyyMMddHHmmss"), BackupType.Field));
            if (File.Exists(path)) { return (path, false); }

            Directory.CreateDirectory(_backupRoot);
            File.WriteAllText(path, BuildSnapshotJson(fields, sn?.Trim() ?? "", FruArgsBuilder.NormalizeHost(host)),
                new UTF8Encoding(true));
            return (path, true);
        }
        catch
        {
            return (null, false);
        }
    }

    /// <summary>该设备最近一次字段备份（List 已按时间倒序）：按清洗后 ident 比对文件名 Host（Ordinal），忽略镜像。</summary>
    public BackupEntry? Latest(string ident)
    {
        var key = SnPart(ident);
        return List().FirstOrDefault(e => e.Type == BackupType.Field &&
                                          string.Equals(e.Host, key, StringComparison.Ordinal));
    }

    /// <summary>读字段备份 JSON 为键值字典（去 BOM、仅收字符串值、排除 sn/host/product_serial_number、空值与 N/A，键 Ordinal 敏感）；缺失/损坏/根非对象 → null。</summary>
    public IReadOnlyDictionary<string, string>? TryReadFieldValues(string path)
    {
        try
        {
            using var doc = JsonDocument.Parse(ReadAllText(path));
            if (doc.RootElement.ValueKind != JsonValueKind.Object) { return null; }

            var values = new Dictionary<string, string>(StringComparer.Ordinal);
            foreach (var prop in doc.RootElement.EnumerateObject())
            {
                if (IsSnKey(prop.Name)) { continue; }
                if (prop.Value.ValueKind != JsonValueKind.String) { continue; }

                var value = (prop.Value.GetString() ?? "").Trim();
                if (value.Length == 0 || value.Equals("N/A", StringComparison.OrdinalIgnoreCase)) { continue; }
                values[prop.Name] = value;
            }
            return values;
        }
        catch
        {
            return null;   // 文件缺失/损坏 JSON → null
        }
    }

    /// <summary>字段内容是否与备份文件一致（比较前按快照同款规则过滤 sn/host/product_serial_number、空值与 N/A；键集合相同且逐键 Ordinal 相等）。</summary>
    public bool AreSameFields(string path, IEnumerable<FruResultField> fields)
    {
        var expected = ToFieldDictionary(fields);
        var actual = TryReadFieldValues(path);
        if (actual is null || actual.Count != expected.Count) { return false; }

        foreach (var pair in expected)
        {
            if (!actual.TryGetValue(pair.Key, out var value) ||
                !string.Equals(value, pair.Value, StringComparison.Ordinal))
            {
                return false;
            }
        }
        return true;
    }

    /// <summary>是否为 SN/归属键：<c>sn</c>、<c>host</c>、<c>product_serial_number</c>（SN 统一以 <c>sn</c> 写入）。</summary>
    private static bool IsSnKey(string key) =>
        string.Equals(key, "sn", StringComparison.Ordinal) ||
        string.Equals(key, "host", StringComparison.Ordinal) ||
        string.Equals(key, "product_serial_number", StringComparison.Ordinal);

    /// <summary>按 <see cref="FruResult.Writable"/> 顺序取可写字段快照：跳过 SN 键、值 Trim 后为空或 <c>N/A</c>（忽略大小写）。</summary>
    private static List<FruResultField> SnapshotFields(FruResult result)
    {
        var fields = new List<FruResultField>();
        foreach (var key in result.Writable)
        {
            var field = result.Fields.FirstOrDefault(f => string.Equals(f.Key, key, StringComparison.Ordinal));
            if (field is null || IsSnKey(field.Key)) { continue; }

            var value = (field.Value ?? "").Trim();
            if (value.Length == 0 || value.Equals("N/A", StringComparison.OrdinalIgnoreCase)) { continue; }
            fields.Add(field with { Value = value });
        }
        return fields;
    }

    /// <summary>字段集合 → 字典（过滤规则同 <see cref="SnapshotFields"/>），供内容比对用。</summary>
    private static Dictionary<string, string> ToFieldDictionary(IEnumerable<FruResultField> fields)
    {
        var values = new Dictionary<string, string>(StringComparer.Ordinal);
        foreach (var field in fields)
        {
            if (field is null || IsSnKey(field.Key)) { continue; }

            var value = (field.Value ?? "").Trim();
            if (value.Length == 0 || value.Equals("N/A", StringComparison.OrdinalIgnoreCase)) { continue; }
            values[field.Key] = value;
        }
        return values;
    }

    /// <summary>生成单行 JSON（无缩进）：可写字段顺序 + <c>sn</c> + <c>host</c>。</summary>
    private static string BuildSnapshotJson(IReadOnlyList<FruResultField> fields, string sn, string host)
    {
        using var stream = new MemoryStream();
        using (var writer = new Utf8JsonWriter(stream))
        {
            writer.WriteStartObject();
            foreach (var field in fields) { writer.WriteString(field.Key, field.Value); }
            writer.WriteString("sn", sn);
            writer.WriteString("host", host);
            writer.WriteEndObject();
        }
        return Encoding.UTF8.GetString(stream.ToArray());
    }

    /// <summary>按文件名解析条目；空入参/命名不合规/时间戳无法解析 → null（身份判定复用同一套命名，保证列表与归属口径一致）。</summary>
    internal static BackupEntry? TryParseEntry(string file)
    {
        if (string.IsNullOrWhiteSpace(file)) { return null; }
        var name = Path.GetFileName(file);

        var m = FieldFileNameRegex.Match(name);
        if (m.Success) { return BuildEntry(file, name, m, BackupType.Field); }

        m = DeviceImageFileNameRegex.Match(name);
        if (m.Success)
        {
            var entry = BuildEntry(file, name, m, BackupType.Image);
            if (entry is null) { return null; }
            var deviceId = int.TryParse(m.Groups["id"].Value, NumberStyles.None, CultureInfo.InvariantCulture, out var id)
                ? id
                : -1;
            return entry with { DeviceLabel = DeviceLabelOf(deviceId, m.Groups["name"].Value) };
        }

        m = FruImageFileNameRegex.Match(name);
        if (m.Success) { return BuildEntry(file, name, m, BackupType.Image); }

        m = LegacyImageFileNameRegex.Match(name);
        if (m.Success) { return BuildEntry(file, name, m, BackupType.Image); }

        return null;
    }

    /// <summary>按 sidecar（<c>.meta.json</c> → <c>.json</c> → 换扩展名）→ 注册表 <c>backups[]</c> 填身份与设备标签。</summary>
    private static BackupEntry WithIdentity(BackupEntry entry, FruIdentityStore store)
    {
        var meta = store.TryReadMeta(entry.Path);
        var registered = store.TryReadRegisteredBackup(entry.Path);

        var identityId = !string.IsNullOrWhiteSpace(meta?.IdentityId) ? meta!.IdentityId
            : !string.IsNullOrWhiteSpace(registered?.IdentityId) ? registered!.IdentityId
            : null;

        var deviceId = meta is { DeviceId: >= 0 } ? meta.DeviceId : registered?.DeviceId ?? -1;
        var deviceName = !string.IsNullOrWhiteSpace(meta?.DeviceName) ? meta!.DeviceName
            : !string.IsNullOrWhiteSpace(registered?.DeviceName) ? registered!.DeviceName
            : "";

        var label = DeviceLabelOf(deviceId, deviceName);
        return entry with { IdentityId = identityId, DeviceLabel = label.Length > 0 ? label : entry.DeviceLabel };
    }

    /// <summary>
    /// 设备标签：<c>设备名(ID)</c>；缺设备名用 <c>设备 n</c>（占位名 <c>System</c> 与文件名同款视作无名）；
    /// 设备名和设备号都缺 → 空串。
    /// </summary>
    internal static string DeviceLabelOf(int deviceId, string? deviceName)
    {
        var name = (deviceName ?? "").Trim();
        if (name.Equals("System", StringComparison.OrdinalIgnoreCase)) { name = ""; }
        if (name.Length > 0) { return deviceId >= 0 ? $"{name}({deviceId})" : name; }
        return deviceId >= 0 ? $"设备 {deviceId}" : "";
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
