using System.Runtime.Versioning;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using AotoDevOpsGui.Core.Models;

namespace AotoDevOpsGui.Core.Security;

/// <summary>凭据文件内容（明文口令只存在于内存，落盘前统一加密）。</summary>
public sealed class CredentialsDocument
{
    /// <summary>主机条目，键为 <c>bmcCredRef</c>（默认等于主机 IP）。</summary>
    public Dictionary<string, CredentialEntry> Hosts { get; } = new(StringComparer.OrdinalIgnoreCase);

    /// <summary>保留键 <c>share</c>（SMB）。</summary>
    public CredentialEntry? Share { get; set; }

    /// <summary>保留键 <c>system</c>。</summary>
    public SystemCredential? System { get; set; }
}

/// <summary>单条 <c>{user, pass}</c> 凭据；<see cref="Pass"/> 为空表示“不修改”。</summary>
public sealed class CredentialEntry
{
    public string User { get; set; } = string.Empty;

    public string Pass { get; set; } = string.Empty;

    /// <summary>文件中是否已存在口令（<see cref="CredentialsFileService.Load"/> 填充；不暴露密文）。</summary>
    public bool HasPass { get; set; }

    /// <summary>已存口令是否已加密（<c>dpapi:</c>），供 UI 提示明文并一键加密。</summary>
    public bool PassIsEncrypted { get; set; }
}

/// <summary><c>system</c> 段凭据；口令为空表示“不修改”。</summary>
public sealed class SystemCredential
{
    public string SysUser { get; set; } = string.Empty;

    public string SysPassword { get; set; } = string.Empty;

    public string RootPassword { get; set; } = string.Empty;

    public string SshPublicKey { get; set; } = string.Empty;

    /// <summary>文件中是否已存在 <c>sysPassword</c>（不暴露密文）。</summary>
    public bool HasSysPassword { get; set; }

    /// <summary>文件中是否已存在 <c>rootPassword</c>（不暴露密文）。</summary>
    public bool HasRootPassword { get; set; }

    /// <summary>已存 <c>sysPassword</c> 是否已加密，供 UI 提示明文并一键加密。</summary>
    public bool SysPasswordIsEncrypted { get; set; }

    /// <summary>已存 <c>rootPassword</c> 是否已加密，供 UI 提示明文并一键加密。</summary>
    public bool RootPasswordIsEncrypted { get; set; }
}

/// <summary>
/// 读写 <c>credentials.json</c>：只识别凭据形状的根键，其余根键与条目内未知键原样保留；
/// 明文口令经 DPAPI 加密后以 <c>dpapi:</c> 前缀落盘；写入前备份、写 <c>.tmp</c> 后原子替换。
/// </summary>
public sealed class CredentialsFileService
{
    private const string SystemKey = "system";
    private const string ShareKey = "share";
    private const string UserKey = "user";
    private const string PassKey = "pass";

    private static readonly JsonSerializerOptions WriteOptions = new()
    {
        WriteIndented = true,
    };

    public CredentialsDocument Load(string path)
    {
        if (string.IsNullOrWhiteSpace(path))
        {
            throw new ArgumentException("凭据文件路径不能为空。", nameof(path));
        }

        if (!File.Exists(path))
        {
            throw new FileNotFoundException("凭据文件不存在。", path);
        }

        var root = ParseRoot(File.ReadAllText(path, Encoding.UTF8));
        var document = new CredentialsDocument();

        foreach (var property in root)
        {
            if (string.Equals(property.Key, SystemKey, StringComparison.OrdinalIgnoreCase))
            {
                document.System = ParseSystem(property.Value as JsonObject);
            }
            else if (string.Equals(property.Key, ShareKey, StringComparison.OrdinalIgnoreCase))
            {
                document.Share = ParseEntry(property.Value as JsonObject);
            }
            else if (property.Value is JsonObject entry && HasCredentialShape(entry))
            {
                // 只把凭据形状的对象识别为主机；note/metadata 等未知根键不参与 Load/Save 往返。
                document.Hosts[property.Key] = ParseEntry(entry);
            }
        }

        return document;
    }

    [SupportedOSPlatform("windows")]
    public void Save(string path, CredentialsDocument document)
    {
        if (string.IsNullOrWhiteSpace(path))
        {
            throw new ArgumentException("凭据文件路径不能为空。", nameof(path));
        }

        ArgumentNullException.ThrowIfNull(document);

        var fullPath = Path.GetFullPath(path);
        var directory = Path.GetDirectoryName(fullPath);
        if (!string.IsNullOrEmpty(directory))
        {
            Directory.CreateDirectory(directory);
        }

        var root = File.Exists(fullPath)
            ? ParseRoot(File.ReadAllText(fullPath, Encoding.UTF8))
            : new JsonObject();

        if (File.Exists(fullPath))
        {
            File.Copy(fullPath, CreateBackupPath(fullPath), overwrite: false);
        }

        foreach (var pair in document.Hosts)
        {
            ApplyEntry(root, pair.Key, pair.Value);
        }

        if (document.Share is not null)
        {
            ApplyEntry(root, ShareKey, document.Share);
        }

        if (document.System is not null)
        {
            ApplySystem(root, document.System);
        }

        var tempPath = fullPath + ".tmp-" + Guid.NewGuid().ToString("N");
        try
        {
            File.WriteAllText(
                tempPath,
                root.ToJsonString(WriteOptions),
                new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));

            if (File.Exists(fullPath))
            {
                File.Replace(tempPath, fullPath, destinationBackupFileName: null);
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

    /// <summary>prepare 预校验：<c>share</c> 与 <c>system</c> 必填；Kylin 额外要求 <c>rootPassword</c>。</summary>
    public IReadOnlyList<string> ValidateForPrepare(CredentialsDocument document, string os)
    {
        ArgumentNullException.ThrowIfNull(document);

        var errors = new List<string>();
        if (document.Share is null
            || string.IsNullOrWhiteSpace(document.Share.User)
            || !IsPassSet(document.Share))
        {
            errors.Add("share 凭据缺少 user 或 pass。");
        }

        ValidateSystem(document.System, os, errors);
        return errors;
    }

    /// <summary>
    /// install 预校验：读取 <see cref="PlanFile.CredentialsFile"/>，要求 share/system 完整，
    /// 且每个 allowed 主机的 <c>bmcCredRef</c> 条目都有口令；缺失时返回对应 IP 列表。
    /// </summary>
    public IReadOnlyList<string> ValidateForInstall(PlanFile plan)
    {
        ArgumentNullException.ThrowIfNull(plan);

        var errors = new List<string>();
        if (!TryLoadPlanCredentials(plan, errors, out var document))
        {
            return errors;
        }

        errors.AddRange(ValidateForPrepare(document, plan.Os));
        errors.AddRange(CollectMissingHostCredentials(plan, document));
        return errors;
    }

    /// <summary>
    /// bmc-account 模式的预校验：只要求计划与各 allowed 主机凭据齐全，不要求 <c>share</c>/<c>system</c>。
    /// </summary>
    public IReadOnlyList<string> ValidateForBmcAccount(PlanFile plan)
    {
        ArgumentNullException.ThrowIfNull(plan);

        var errors = new List<string>();
        if (!TryLoadPlanCredentials(plan, errors, out var document))
        {
            return errors;
        }

        errors.AddRange(CollectMissingHostCredentials(plan, document));
        return errors;
    }

    private bool TryLoadPlanCredentials(PlanFile plan, List<string> errors, out CredentialsDocument document)
    {
        document = null!;
        if (string.IsNullOrWhiteSpace(plan.CredentialsFile) || !File.Exists(plan.CredentialsFile))
        {
            errors.Add("计划引用的凭据文件不存在。");
            return false;
        }

        try
        {
            document = Load(plan.CredentialsFile);
            return true;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or InvalidDataException or JsonException)
        {
            errors.Add($"凭据文件无法读取：{ex.Message}");
            return false;
        }
    }

    private static IReadOnlyList<string> CollectMissingHostCredentials(PlanFile plan, CredentialsDocument document)
    {
        var missing = new List<string>();
        foreach (var host in plan.Hosts)
        {
            if (!host.Allowed)
            {
                continue;
            }

            var reference = string.IsNullOrWhiteSpace(host.BmcCredRef) ? host.Ip : host.BmcCredRef;
            if (string.IsNullOrWhiteSpace(reference)
                || !document.Hosts.TryGetValue(reference, out var entry)
                || !IsPassSet(entry))
            {
                missing.Add(host.Ip);
            }
        }

        return missing.Count == 0
            ? Array.Empty<string>()
            : new[] { $"以下主机缺少凭据：{string.Join(", ", missing)}" };
    }

    private static JsonObject ParseRoot(string text)
    {
        if (string.IsNullOrWhiteSpace(text))
        {
            throw new InvalidDataException("凭据文件内容为空。");
        }

        try
        {
            return JsonNode.Parse(
                text,
                documentOptions: new JsonDocumentOptions
                {
                    AllowTrailingCommas = true,
                    CommentHandling = JsonCommentHandling.Skip,
                }) as JsonObject
                ?? throw new InvalidDataException("凭据文件根节点不是 JSON 对象。");
        }
        catch (JsonException ex)
        {
            throw new InvalidDataException("凭据文件不是合法 JSON。", ex);
        }
    }

    private static CredentialEntry ParseEntry(JsonObject? obj)
    {
        var storedPass = GetString(obj, PassKey);
        return new CredentialEntry
        {
            User = GetString(obj, UserKey),
            Pass = string.Empty,
            HasPass = !string.IsNullOrEmpty(storedPass),
            PassIsEncrypted = IsEncrypted(storedPass),
        };
    }

    private static SystemCredential ParseSystem(JsonObject? obj)
    {
        var sysPassword = GetString(obj, "sysPassword");
        var rootPassword = GetString(obj, "rootPassword");
        return new SystemCredential
        {
            SysUser = GetString(obj, "sysUser"),
            SysPassword = string.Empty,
            RootPassword = string.Empty,
            SshPublicKey = GetString(obj, "sshPublicKey"),
            HasSysPassword = !string.IsNullOrEmpty(sysPassword),
            HasRootPassword = !string.IsNullOrEmpty(rootPassword),
            SysPasswordIsEncrypted = IsEncrypted(sysPassword),
            RootPasswordIsEncrypted = IsEncrypted(rootPassword),
        };
    }

    [SupportedOSPlatform("windows")]
    private static void ApplyEntry(JsonObject root, string key, CredentialEntry entry)
    {
        var target = GetOrCreateObject(root, key, out var actualKey);
        SetString(target, UserKey, entry.User ?? string.Empty);

        var storedPass = GetString(target, PassKey);
        if (!string.IsNullOrEmpty(entry.Pass))
        {
            SetString(target, PassKey, DpapiProtector.Protect(entry.Pass));
            entry.PassIsEncrypted = true;
        }
        else
        {
            EnsureEncrypted(target, PassKey, storedPass);
            entry.PassIsEncrypted = IsEncrypted(GetString(target, PassKey));
        }

        root[actualKey] = target;
    }

    [SupportedOSPlatform("windows")]
    private static void ApplySystem(JsonObject root, SystemCredential system)
    {
        var target = GetOrCreateObject(root, SystemKey, out var actualKey);
        SetString(target, "sysUser", system.SysUser ?? string.Empty);
        ApplySecret(target, "sysPassword", system.SysPassword);
        ApplySecret(target, "rootPassword", system.RootPassword);

        if (!string.IsNullOrEmpty(system.SshPublicKey) || FindKey(target, "sshPublicKey") is null)
        {
            SetString(target, "sshPublicKey", system.SshPublicKey ?? string.Empty);
        }

        system.SysPasswordIsEncrypted = IsEncrypted(GetString(target, "sysPassword"));
        system.RootPasswordIsEncrypted = IsEncrypted(GetString(target, "rootPassword"));
        root[actualKey] = target;
    }

    [SupportedOSPlatform("windows")]
    private static void ApplySecret(JsonObject target, string name, string plain)
    {
        if (!string.IsNullOrEmpty(plain))
        {
            SetString(target, name, DpapiProtector.Protect(plain));
            return;
        }

        EnsureEncrypted(target, name, GetString(target, name));
    }

    /// <summary>保留既有口令；若它仍是明文（CLI 或人工写入），保存时顺带改为 <c>dpapi:</c> 密文。</summary>
    [SupportedOSPlatform("windows")]
    private static void EnsureEncrypted(JsonObject target, string name, string stored)
    {
        if (string.IsNullOrEmpty(stored))
        {
            SetString(target, name, string.Empty);
        }
        else if (!IsEncrypted(stored))
        {
            SetString(target, name, DpapiProtector.Protect(stored));
        }
    }

    private static JsonObject GetOrCreateObject(JsonObject root, string key, out string actualKey)
    {
        actualKey = FindKey(root, key) ?? key;
        if (root[actualKey] is JsonObject existing)
        {
            return existing;
        }

        var created = new JsonObject();
        root[actualKey] = created;
        return created;
    }

    private static string CreateBackupPath(string fullPath)
    {
        var stamp = DateTime.Now.ToString("yyyyMMdd-HHmmss");
        var backup = $"{fullPath}.bak-{stamp}";
        var index = 1;
        while (File.Exists(backup))
        {
            // 同一秒内多次保存时追加递增后缀，避免备份冲突导致覆盖失败。
            backup = $"{fullPath}.bak-{stamp}-{index++}";
        }

        return backup;
    }

    private static void ValidateSystem(SystemCredential? system, string os, List<string> errors)
    {
        if (system is null)
        {
            errors.Add("缺少 system 凭据段。");
            return;
        }

        if (string.IsNullOrWhiteSpace(system.SysUser))
        {
            errors.Add("system.sysUser 不能为空。");
        }

        if (!system.HasSysPassword && string.IsNullOrEmpty(system.SysPassword))
        {
            errors.Add("system.sysPassword 不能为空。");
        }

        if (string.Equals(os?.Trim(), "kylin", StringComparison.OrdinalIgnoreCase)
            && !system.HasRootPassword
            && string.IsNullOrEmpty(system.RootPassword))
        {
            errors.Add("Kylin 系统要求 system.rootPassword 不能为空。");
        }
    }

    private static bool IsPassSet(CredentialEntry entry)
        => entry.HasPass || !string.IsNullOrEmpty(entry.Pass);

    private static bool HasCredentialShape(JsonObject obj)
        => FindKey(obj, UserKey) is not null || FindKey(obj, PassKey) is not null;

    private static bool IsEncrypted(string value)
        => value.StartsWith(DpapiProtector.Prefix, StringComparison.OrdinalIgnoreCase);

    private static string? FindKey(JsonObject obj, string name)
    {
        foreach (var property in obj)
        {
            if (string.Equals(property.Key, name, StringComparison.OrdinalIgnoreCase))
            {
                return property.Key;
            }
        }

        return null;
    }

    private static string GetString(JsonObject? obj, string name)
    {
        if (obj is null)
        {
            return string.Empty;
        }

        var key = FindKey(obj, name);
        if (key is null || obj[key] is not JsonValue value)
        {
            return string.Empty;
        }

        return value.TryGetValue<string>(out var text) ? text : string.Empty;
    }

    private static void SetString(JsonObject obj, string name, string value)
    {
        obj[FindKey(obj, name) ?? name] = value;
    }
}
