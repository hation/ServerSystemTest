using System.Text.Json;
using System.Text.RegularExpressions;

namespace H3CFruGui.Core;

/// <summary>未被任何在线身份认领的旧备份分组（对应脚本 <c>Get-FruUnclaimedBackups</c> 的 serial/count/lastTime）。</summary>
public sealed record UnclaimedSerial(string Serial, int Count, DateTime LastTime);

/// <summary>备份元数据（sidecar 或注册表 <c>backups[]</c> 条目），字段对齐脚本 <c>Get-FruBackupMeta</c>；缺值用空串 / -1。</summary>
public sealed record FruBackupMeta(string IdentityId, string SerialAtBackup, int DeviceId, string DeviceName, string Host);

/// <summary>
/// 身份注册表（<c>&lt;backupRoot&gt;\fru-identity.json</c>）与备份 sidecar 的**只读**解析，语义对齐
/// <c>scripts/H3C-Fru-Identity.ps1</c>：<c>Get-FruBackupMeta</c>（sidecar 取值优先级）、
/// <c>Get-FruIdentityForDevice</c>（当前身份：SN 优先、槽位兜底且主机兼容）、
/// <c>Get-FruUnclaimedBackups</c>（未认领旧备份分组）。
/// 构造时读一次注册表并缓存；文件缺失/损坏 → 空注册表（不抛）。本类绝不写注册表或任何备份文件。
/// </summary>
public sealed class FruIdentityStore
{
    /// <summary>身份注册表文件名（脚本 <c>Get-FruIdentityFilePath</c> 同款）。</summary>
    public const string RegistryFileName = "fru-identity.json";

    /// <summary>IPv4 地址（脚本 <c>Test-FruPlaceholderSerial</c>：IP 不是 SN，不能当身份键）。</summary>
    private static readonly Regex Ipv4Regex = new(@"^\d{1,3}(\.\d{1,3}){3}$", RegexOptions.Compiled);

    private readonly string _backupRoot;
    private readonly List<DeviceEntry> _devices;
    private readonly Dictionary<string, FruBackupMeta> _backups;   // key = 文件名（Ordinal）

    public FruIdentityStore(string backupRoot)
    {
        _backupRoot = backupRoot ?? "";
        (_devices, _backups) = LoadRegistry(_backupRoot);
    }

    /// <summary>
    /// 备份文件所属身份：sidecar（<c>&lt;file&gt;.meta.json</c> → <c>&lt;file&gt;.json</c> → 换扩展名 .json → <c>*-backup.json</c> 自身）
    /// 的 <c>identityId</c> 优先，其次注册表 <c>backups[].file</c> 命中项；都没有 → null。
    /// </summary>
    public string? ResolveIdentityId(string file) => ResolveIdentityId(file, TryReadMeta(file));

    /// <summary>
    /// 备份是否属于当前设备：双方都有身份 → 身份相等；备份有身份而当前无 → false（无法确认）；
    /// 备份无身份 → 仅在真实 SN 相同时为 true（**不比对 host**：IP/主机名会变，正是身份链要解决的问题）。
    /// </summary>
    public bool IsSameDevice(string file, string? currentIdentityId, string? sn)
    {
        if (string.IsNullOrWhiteSpace(file)) { return false; }

        var meta = TryReadMeta(file);
        var backupId = ResolveIdentityId(file, meta);
        if (!string.IsNullOrWhiteSpace(backupId))
        {
            return !string.IsNullOrWhiteSpace(currentIdentityId) &&
                   string.Equals(backupId, currentIdentityId, StringComparison.Ordinal);
        }

        var current = (sn ?? "").Trim();
        if (IsPlaceholderSerial(current)) { return false; }

        var backupSn = meta?.SerialAtBackup;
        if (string.IsNullOrWhiteSpace(backupSn)) { backupSn = BackupManager.TryParseEntry(file)?.Host; }
        // SN 有意从严：大小写不同即视为不同设备（脚本 register 侧同样按原值写 serials[]）
        return !string.IsNullOrWhiteSpace(backupSn) &&
               string.Equals(backupSn.Trim(), current, StringComparison.Ordinal);
    }

    /// <summary>
    /// 扫描 <c>&lt;backupRoot&gt;\*.bin</c>，按 SN 分组返回未被任何身份认领的旧备份（按最近备份时间倒序）。
    /// 命名兼容新 <c>FRU-&lt;SN|NOSN&gt;-dev&lt;id&gt;[-&lt;name&gt;]-&lt;ts&gt;.bin</c> 与旧 <c>FRU-&lt;ident&gt;-&lt;ts&gt;.bin</c>；
    /// ident 为空 / <c>NOSN</c> / IPv4 / 已登记在 <c>devices[].serials[]</c> → 跳过。
    /// </summary>
    public IReadOnlyList<UnclaimedSerial> Unclaimed()
    {
        if (string.IsNullOrEmpty(_backupRoot) || !Directory.Exists(_backupRoot))
        {
            return Array.Empty<UnclaimedSerial>();
        }

        var claimed = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var device in _devices)
        {
            foreach (var serial in device.Serials) { claimed.Add(serial); }
        }

        string[] files;
        try { files = Directory.GetFiles(_backupRoot, "*.bin"); }
        catch { return Array.Empty<UnclaimedSerial>(); }

        var groups = new Dictionary<string, (string Serial, int Count, DateTime Last)>(StringComparer.OrdinalIgnoreCase);
        foreach (var file in files)
        {
            if (!Path.GetFileName(file).StartsWith("FRU-", StringComparison.OrdinalIgnoreCase)) { continue; }

            var parsed = BackupManager.TryParseEntry(file);
            if (parsed is null) { continue; }

            var ident = parsed.Host.Trim();
            if (IsPlaceholderSerial(ident) || Ipv4Regex.IsMatch(ident) || claimed.Contains(ident)) { continue; }

            DateTime last;
            try { last = File.GetLastWriteTime(file); }
            catch { last = parsed.Time; }

            if (groups.TryGetValue(ident, out var group))
            {
                groups[ident] = (group.Serial, group.Count + 1, last > group.Last ? last : group.Last);
            }
            else
            {
                groups[ident] = (ident, 1, last);
            }
        }

        return groups.Values
            .OrderByDescending(g => g.Last)
            .ThenBy(g => g.Serial, StringComparer.Ordinal)
            .Select(g => new UnclaimedSerial(g.Serial, g.Count, g.Last))
            .ToArray();
    }

    /// <summary>
    /// 当前设备所属身份（只读，镜像脚本 <c>Get-FruIdentityForDevice</c>）：真实 SN 命中 <c>serials[].value</c> 优先；
    /// 否则按 <c>deviceId + deviceName</c> 且主机兼容（<c>lastHost</c> 为空或与本次 host 归一化后相等）兜底，
    /// 多个兼容候选优先 <c>lastHost</c> 完全相同的那条。都不命中 → null。
    /// </summary>
    public string? ResolveCurrentIdentityId(string? sn, int deviceId, string deviceName, string host)
    {
        var serial = (sn ?? "").Trim();
        if (!IsPlaceholderSerial(serial))
        {
            foreach (var device in _devices)
            {
                if (string.IsNullOrWhiteSpace(device.IdentityId)) { continue; }
                // SN 有意从严：精确匹配（Ordinal），与脚本 serials[] 原值一致
                if (device.Serials.Any(s => string.Equals(s, serial, StringComparison.Ordinal)))
                {
                    return device.IdentityId;
                }
            }
        }

        var name = (deviceName ?? "").Trim();
        if (deviceId < 0 || name.Length == 0) { return null; }

        var hostKey = FruArgsBuilder.NormalizeHost(host);
        string? selected = null;
        foreach (var device in _devices)
        {
            if (string.IsNullOrWhiteSpace(device.IdentityId) || device.DeviceId != deviceId) { continue; }
            // 设备名/host 用大小写不敏感，对齐脚本 Select-FruIdentityByDeviceAndHost 的 -eq/-ieq
            if (!string.Equals(device.DeviceName, name, StringComparison.OrdinalIgnoreCase)) { continue; }

            var lastHost = (device.LastHost ?? "").Trim();
            if (lastHost.Length == 0)
            {
                selected ??= device.IdentityId;   // lastHost 空（来源不明）→ 兼容任意本次 host
                continue;
            }
            if (hostKey.Length == 0) { continue; }
            if (!string.Equals(FruArgsBuilder.NormalizeHost(lastHost), hostKey, StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }

            return device.IdentityId;   // lastHost 与本次完全相同，优先选它
        }
        return selected;
    }

    /// <summary>
    /// 读备份元数据（sidecar 或 <c>*-backup.json</c> 内嵌）：按脚本 <c>Get-FruBackupMeta</c> 的优先级逐个来源尝试，
    /// 某来源缺失/损坏则跳过看下一个；全部不可用 → null。
    /// </summary>
    public FruBackupMeta? TryReadMeta(string file)
    {
        if (string.IsNullOrWhiteSpace(file)) { return null; }
        foreach (var candidate in MetaCandidates(file))
        {
            var meta = ReadMetaFile(candidate);
            if (meta is not null) { return meta; }
        }
        return null;
    }

    /// <summary>注册表 <c>backups[]</c> 里与该文件名（<see cref="Path.GetFileName(string)"/>，Ordinal）对应的条目；无 → null。</summary>
    public FruBackupMeta? TryReadRegisteredBackup(string file)
    {
        if (string.IsNullOrEmpty(file)) { return null; }
        return _backups.TryGetValue(Path.GetFileName(file), out var meta) ? meta : null;
    }

    private string? ResolveIdentityId(string file, FruBackupMeta? meta)
    {
        if (!string.IsNullOrWhiteSpace(meta?.IdentityId)) { return meta!.IdentityId; }

        var registered = TryReadRegisteredBackup(file);
        return string.IsNullOrWhiteSpace(registered?.IdentityId) ? null : registered!.IdentityId;
    }

    /// <summary>sidecar 候选路径（顺序即优先级）：<c>*-backup.json</c> 只看自身，其余 .meta.json → .json → 换扩展名 .json。</summary>
    private static IEnumerable<string> MetaCandidates(string file)
    {
        var full = Path.GetFullPath(file);
        if (full.EndsWith("-backup.json", StringComparison.OrdinalIgnoreCase))
        {
            yield return full;
            yield break;
        }

        yield return full + ".meta.json";
        yield return full + ".json";

        var variant = Path.ChangeExtension(full, ".json");
        if (!string.Equals(variant, full, StringComparison.OrdinalIgnoreCase) &&
            !string.Equals(variant, full + ".json", StringComparison.OrdinalIgnoreCase))
        {
            yield return variant;
        }
    }

    private static FruBackupMeta? ReadMetaFile(string path)
    {
        string text;
        try
        {
            if (!File.Exists(path)) { return null; }
            text = File.ReadAllText(path).TrimStart('\uFEFF');   // 脚本写盘带 UTF-8 BOM
        }
        catch { return null; }
        if (string.IsNullOrWhiteSpace(text)) { return null; }

        try
        {
            using var doc = JsonDocument.Parse(text);
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object) { return null; }

            var serial = Str(root, "serialAtBackup");
            if (string.IsNullOrWhiteSpace(serial)) { serial = Str(root, "sn"); }   // 旧字段降级
            return new FruBackupMeta(Str(root, "identityId"), serial, Int(root, "deviceId", -1),
                Str(root, "deviceName"), Str(root, "host"));
        }
        catch (JsonException) { return null; }
    }

    /// <summary>读注册表：缺失/损坏/根非对象 → 空结构（不抛）。</summary>
    private static (List<DeviceEntry>, Dictionary<string, FruBackupMeta>) LoadRegistry(string backupRoot)
    {
        var devices = new List<DeviceEntry>();
        var backups = new Dictionary<string, FruBackupMeta>(StringComparer.Ordinal);
        if (string.IsNullOrEmpty(backupRoot)) { return (devices, backups); }

        var path = Path.Combine(backupRoot, RegistryFileName);
        string text;
        try
        {
            if (!File.Exists(path)) { return (devices, backups); }
            text = File.ReadAllText(path).TrimStart('\uFEFF');
        }
        catch { return (devices, backups); }
        if (string.IsNullOrWhiteSpace(text)) { return (devices, backups); }

        try
        {
            using var doc = JsonDocument.Parse(text);
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object) { return (devices, backups); }

            if (root.TryGetProperty("devices", out var deviceArray) && deviceArray.ValueKind == JsonValueKind.Array)
            {
                foreach (var device in deviceArray.EnumerateArray())
                {
                    if (device.ValueKind != JsonValueKind.Object) { continue; }

                    var serials = new List<string>();
                    if (device.TryGetProperty("serials", out var serialArray) && serialArray.ValueKind == JsonValueKind.Array)
                    {
                        foreach (var serial in serialArray.EnumerateArray())
                        {
                            if (serial.ValueKind != JsonValueKind.Object) { continue; }
                            var value = Str(serial, "value").Trim();
                            if (value.Length > 0) { serials.Add(value); }
                        }
                    }
                    devices.Add(new DeviceEntry(Str(device, "identityId"), serials,
                        Int(device, "deviceId", -1), Str(device, "deviceName"), Str(device, "lastHost")));
                }
            }

            if (root.TryGetProperty("backups", out var backupArray) && backupArray.ValueKind == JsonValueKind.Array)
            {
                foreach (var backup in backupArray.EnumerateArray())
                {
                    if (backup.ValueKind != JsonValueKind.Object) { continue; }
                    var file = Str(backup, "file");
                    if (file.Length == 0) { continue; }

                    var serial = Str(backup, "serialAtBackup");
                    if (string.IsNullOrWhiteSpace(serial)) { serial = Str(backup, "sn"); }
                    backups[file] = new FruBackupMeta(Str(backup, "identityId"), serial,
                        Int(backup, "deviceId", -1), Str(backup, "deviceName"), Str(backup, "host"));
                }
            }
        }
        catch (JsonException) { /* 损坏注册表 → 空结构（脚本同样按空注册表处理） */ }

        return (devices, backups);
    }

    /// <summary>真实 SN 判定：空白 / <c>N/A</c> / <c>NOSN</c> / IPv4 都是占位值，不能当身份键（GUI 复用同一口径）。</summary>
    public static bool IsPlaceholderSerial(string serial)
    {
        var s = (serial ?? "").Trim();
        return s.Length == 0
               || s.Equals("N/A", StringComparison.OrdinalIgnoreCase)
               || s.Equals("NOSN", StringComparison.OrdinalIgnoreCase)
               || Ipv4Regex.IsMatch(s);
    }

    private static string Str(JsonElement root, string name)
        => root.TryGetProperty(name, out var el) && el.ValueKind == JsonValueKind.String ? el.GetString() ?? "" : "";

    /// <summary>取整数属性：JSON 数字或数字字符串（脚本 <c>[int]$x</c> 两种都接受）；缺键/非法 → <paramref name="fallback"/>。</summary>
    private static int Int(JsonElement root, string name, int fallback)
    {
        if (!root.TryGetProperty(name, out var el)) { return fallback; }
        if (el.ValueKind == JsonValueKind.Number && el.TryGetInt32(out var number)) { return number; }
        if (el.ValueKind == JsonValueKind.String &&
            int.TryParse(el.GetString(), System.Globalization.NumberStyles.Integer,
                System.Globalization.CultureInfo.InvariantCulture, out number))
        {
            return number;
        }
        return fallback;
    }

    /// <summary>注册表 devices[] 条目（只读投影，serials 已 Trim 且剔除空值）。</summary>
    private sealed record DeviceEntry(string IdentityId, IReadOnlyList<string> Serials, int DeviceId,
        string DeviceName, string LastHost);
}
