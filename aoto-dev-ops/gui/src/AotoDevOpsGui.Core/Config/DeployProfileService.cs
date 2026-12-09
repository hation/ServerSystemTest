using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using AotoDevOpsGui.Core.Models;

namespace AotoDevOpsGui.Core.Config;

/// <summary>deploy.json 读写与校验；用 <see cref="JsonNode"/> 读改写，保留未知字段。</summary>
public sealed class DeployProfileService
{
    private static readonly JsonSerializerOptions WriteOptions = new()
    {
        WriteIndented = true,
    };

    public DeployProfile Load(string path)
    {
        if (string.IsNullOrWhiteSpace(path))
        {
            throw new ArgumentException("deploy.json 路径不能为空。", nameof(path));
        }

        return Parse(File.ReadAllText(path, Encoding.UTF8));
    }

    public void Save(string path, DeployProfile profile)
    {
        if (string.IsNullOrWhiteSpace(path))
        {
            throw new ArgumentException("deploy.json 路径不能为空。", nameof(path));
        }

        ArgumentNullException.ThrowIfNull(profile);

        var root = profile.Raw?.DeepClone() as JsonObject ?? new JsonObject();
        var share = EnsureObject(root, "share");
        share["path"] = profile.SharePath;
        share["unc"] = profile.ShareUnc;
        share["credentialRef"] = profile.ShareCredentialRef;

        var raid = EnsureObject(root, "raid");
        raid["mode"] = profile.RaidMode;
        raid["level"] = profile.RaidLevel;
        raid["createIfAbsent"] = profile.RaidCreateIfAbsent;

        var firmware = EnsureObject(root, "firmware");
        firmware["minHdm"] = profile.FirmwareMinHdm;
        firmware["onUnsupported"] = profile.FirmwareOnUnsupported;

        var windows = EnsureObject(root, "windows");
        windows["imageName"] = profile.WindowsImageName;

        var directory = Path.GetDirectoryName(Path.GetFullPath(path));
        if (!string.IsNullOrEmpty(directory))
        {
            Directory.CreateDirectory(directory);
        }

        File.WriteAllText(path, root.ToJsonString(WriteOptions), new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));
    }

    public IReadOnlyList<string> Validate(DeployProfile profile, string os, string iso)
    {
        ArgumentNullException.ThrowIfNull(profile);

        var errors = new List<string>();
        var sharePath = profile.SharePath?.Trim() ?? string.Empty;
        if (sharePath.Length == 0)
        {
            errors.Add("share.path 不能为空。");
        }
        else if (!Path.IsPathFullyQualified(sharePath))
        {
            errors.Add("share.path 必须是绝对路径。");
        }

        if (!string.IsNullOrWhiteSpace(iso) && sharePath.Length > 0)
        {
            try
            {
                var isoFull = Path.GetFullPath(iso);
                var isoDirectory = (Path.GetDirectoryName(isoFull) ?? string.Empty).TrimEnd('\\', '/');
                var shareFull = Path.GetFullPath(sharePath).TrimEnd('\\', '/');
                if (!string.Equals(isoDirectory, shareFull, StringComparison.OrdinalIgnoreCase))
                {
                    errors.Add($"ISO 的父目录必须与 share.path 完全一致（ISO 父目录：{isoDirectory}；share.path：{shareFull}）。");
                }
            }
            catch (Exception ex) when (ex is ArgumentException or NotSupportedException or PathTooLongException)
            {
                errors.Add("ISO 路径非法。");
            }
        }

        if (string.Equals(os?.Trim(), "windows", StringComparison.OrdinalIgnoreCase)
            && string.IsNullOrWhiteSpace(profile.WindowsImageName))
        {
            errors.Add("Windows 安装时 windows.imageName 不能为空。");
        }

        return errors;
    }

    internal static DeployProfile Parse(string json)
    {
        var root = JsonNode.Parse(
            json,
            documentOptions: new JsonDocumentOptions
            {
                AllowTrailingCommas = true,
                CommentHandling = JsonCommentHandling.Skip,
            }) as JsonObject
            ?? throw new InvalidDataException("deploy.json 根节点不是 JSON 对象。");

        var share = root["share"] as JsonObject;
        var raid = root["raid"] as JsonObject;
        var firmware = root["firmware"] as JsonObject;
        var windows = root["windows"] as JsonObject;

        return new DeployProfile
        {
            SharePath = GetString(share, "path", string.Empty),
            ShareUnc = GetString(share, "unc", string.Empty),
            ShareCredentialRef = GetString(share, "credentialRef", "share"),
            RaidMode = GetString(raid, "mode", "auto"),
            RaidLevel = GetString(raid, "level", "RAID1"),
            RaidCreateIfAbsent = GetBool(raid, "createIfAbsent", true),
            FirmwareMinHdm = GetString(firmware, "minHdm", "3.31"),
            FirmwareOnUnsupported = GetString(firmware, "onUnsupported", "gate"),
            WindowsImageName = GetString(windows, "imageName", "Windows Server 2022 SERVERSTANDARD"),
            Raw = root,
        };
    }

    private static JsonObject EnsureObject(JsonObject root, string name)
    {
        if (root[name] is JsonObject existing)
        {
            return existing;
        }

        var created = new JsonObject();
        root[name] = created;
        return created;
    }

    private static string GetString(JsonObject? obj, string name, string fallback)
    {
        if (obj?[name] is not JsonValue value)
        {
            return fallback;
        }

        if (value.TryGetValue<string>(out var text) && !string.IsNullOrWhiteSpace(text))
        {
            return text;
        }

        return fallback;
    }

    private static bool GetBool(JsonObject? obj, string name, bool fallback)
    {
        if (obj?[name] is not JsonValue value)
        {
            return fallback;
        }

        return value.TryGetValue<bool>(out var flag) ? flag : fallback;
    }
}
