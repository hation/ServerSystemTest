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

    /// <summary>原始 JSON 节点，保留 CLI 或人工维护的未知键。</summary>
    public JsonObject? Raw { get; init; }
}

/// <summary>单条 <c>{user, pass}</c> 凭据；<see cref="Pass"/> 为空表示“不修改”。</summary>
public sealed class CredentialEntry
{
    public string User { get; set; } = string.Empty;

    public string Pass { get; set; } = string.Empty;

    /// <summary>文件中是否已存在口令（<see cref="Load"/> 填充；不暴露密文）。</summary>
    public bool HasPass { get; set; }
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
}

/// <summary>
/// 读写 <c>credentials.json</c>：<see cref="JsonNode"/> 保留未知键，明文口令经 DPAPI 加密后
/// 以 <c>dpapi:</c> 前缀落盘；写入前备份、写 <c>.tmp</c> 后原子替换。
/// </summary>
public sealed class CredentialsFileService
{
    private const string SystemKey = "system";
    private const string ShareKey = "share";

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
        var document = new CredentialsDocument { Raw = root };

        foreach (var property in root)
        {
            if (string.Equals(property.Key, SystemKey, StringComparison.OrdinalIgnoreCase))
            {
                document.System = ParseSystem(property.Value as JsonObject);
                continue;
            }

            var entry = ParseEntry(property.Value as JsonObject);
            if (string.Equals(property.Key, ShareKey, StringComparison.OrdinalIgnoreCase))
            {
                document.Share = entry;
            }
            else
            {
                document.Hosts[property.Key] = entry;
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
        if (string.IsNullOrWhiteSpace(plan.CredentialsFile) || !File.Exists(plan.CredentialsFile))
        {
            errors.Add("计划引用的凭据文件不存在。");
            return errors;
        }

        CredentialsDocument document;
        try
        {
            document = Load(plan.CredentialsFile);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or InvalidDataException or JsonException)
        {
            errors.Add($"凭据文件无法读取：{ex.Message}");
            return errors;
        }

        errors.AddRange(ValidateForPrepare(document, plan.Os));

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

        if (missing.Count > 0)
        {
            errors.Add($"以下主机缺少凭据：{string.Join(", ", missing)}");
        }

        return errors;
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
        return new CredentialEntry
        {
            User = GetString(obj, "user"),
            Pass = string.Empty,
            HasPass = !string.IsNullOrEmpty(GetString(obj, "pass")),
        };
    }

    private static SystemCredential ParseSystem(JsonObject? obj)
    {
        return new SystemCredential
        {
            SysUser = GetString(obj, "sysUser"),
            SysPassword = string.Empty,
            RootPassword = string.Empty,
            SshPublicKey = GetString(obj, "sshPublicKey"),
            HasSysPassword = !string.IsNullOrEmpty(GetString(obj, "sysPassword")),
            HasRootPassword = !string.IsNullOrEmpty(GetString(obj, "rootPassword")),
        };
    }

    [SupportedOSPlatform("windows")]
    private static void ApplyEntry(JsonObject root, string key, CredentialEntry entry)
    {
        var target = root[key] as JsonObject ?? new JsonObject();
        target["user"] = entry.User ?? string.Empty;

        var storedPass = GetString(target, "pass");
        if (!string.IsNullOrEmpty(entry.Pass))
        {
            target["pass"] = DpapiProtector.Protect(entry.Pass);
        }
        else if (string.IsNullOrEmpty(storedPass))
        {
            target["pass"] = string.Empty;
        }

        root[key] = target;
    }

    [SupportedOSPlatform("windows")]
    private static void ApplySystem(JsonObject root, SystemCredential system)
    {
        var target = root[SystemKey] as JsonObject ?? new JsonObject();
        target["sysUser"] = system.SysUser ?? string.Empty;
        ApplySecret(target, "sysPassword", system.SysPassword);
        ApplySecret(target, "rootPassword", system.RootPassword);

        if (!string.IsNullOrEmpty(system.SshPublicKey) || target["sshPublicKey"] is null)
        {
            target["sshPublicKey"] = system.SshPublicKey ?? string.Empty;
        }

        root[SystemKey] = target;
    }

    [SupportedOSPlatform("windows")]
    private static void ApplySecret(JsonObject target, string name, string plain)
    {
        if (!string.IsNullOrEmpty(plain))
        {
            target[name] = DpapiProtector.Protect(plain);
        }
        else if (string.IsNullOrEmpty(GetString(target, name)))
        {
            target[name] = string.Empty;
        }
    }

    private static string CreateBackupPath(string fullPath)
    {
        var backup = fullPath + ".bak-" + DateTime.Now.ToString("yyyyMMdd-HHmmss");
        return File.Exists(backup)
            ? fullPath + ".bak-" + DateTime.Now.ToString("yyyyMMdd-HHmmss-fff")
            : backup;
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

    private static string GetString(JsonObject? obj, string name)
    {
        if (obj?[name] is not JsonValue value)
        {
            return string.Empty;
        }

        return value.TryGetValue<string>(out var text) ? text : string.Empty;
    }
}
