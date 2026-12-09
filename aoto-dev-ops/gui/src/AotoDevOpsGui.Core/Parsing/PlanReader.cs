using System.Text.Json;
using System.Text.Json.Nodes;
using AotoDevOpsGui.Core.Models;

namespace AotoDevOpsGui.Core.Parsing;

/// <summary>读取 <c>plan-*.json</c>，容忍未知字段，缺失字段取默认值。</summary>
public sealed class PlanReader
{
    public PlanFile Read(string path)
    {
        if (string.IsNullOrWhiteSpace(path))
        {
            throw new ArgumentException("计划文件路径不能为空。", nameof(path));
        }

        return Parse(File.ReadAllText(path));
    }

    public static PlanFile Parse(string json)
    {
        var root = JsonNode.Parse(
            json,
            documentOptions: new JsonDocumentOptions
            {
                AllowTrailingCommas = true,
                CommentHandling = JsonCommentHandling.Skip,
            }) as JsonObject
            ?? throw new InvalidDataException("计划文件根节点不是 JSON 对象。");

        var share = root["share"] as JsonObject;
        var raid = root["raid"] as JsonObject;
        var firmware = root["firmware"] as JsonObject;
        var windows = root["windows"] as JsonObject;

        return new PlanFile
        {
            PlanId = GetString(root, "planId"),
            Os = GetString(root, "os"),
            Iso = GetString(root, "iso"),
            Share = share is null
                ? null
                : new PlanShare
                {
                    Path = GetString(share, "path"),
                    Unc = GetString(share, "unc"),
                    CredentialRef = GetString(share, "credentialRef"),
                },
            CredentialsFile = GetString(root, "credentialsFile"),
            Raid = raid is null
                ? null
                : new PlanRaid
                {
                    Mode = GetString(raid, "mode"),
                    Level = GetString(raid, "level"),
                    CreateIfAbsent = GetBool(raid, "createIfAbsent"),
                },
            Firmware = firmware is null
                ? null
                : new PlanFirmware
                {
                    MinHdm = GetString(firmware, "minHdm"),
                    OnUnsupported = GetString(firmware, "onUnsupported"),
                },
            Windows = windows is null
                ? null
                : new PlanWindows
                {
                    ImageName = GetString(windows, "imageName"),
                },
            Hosts = ReadHosts(root["hosts"] as JsonArray),
            Raw = root,
        };
    }

    private static IReadOnlyList<PlanHost> ReadHosts(JsonArray? hosts)
    {
        if (hosts is null || hosts.Count == 0)
        {
            return Array.Empty<PlanHost>();
        }

        var result = new List<PlanHost>(hosts.Count);
        foreach (var item in hosts)
        {
            if (item is not JsonObject host)
            {
                continue;
            }

            result.Add(new PlanHost
            {
                Ip = GetString(host, "ip"),
                Brand = GetString(host, "brand"),
                Hostname = GetString(host, "hostname"),
                BmcCredRef = GetString(host, "bmcCredRef"),
                DiskIndex = GetInt(host, "diskIndex"),
                AllowReinstall = GetBool(host, "allowReinstall"),
                Allowed = GetBool(host, "allowed"),
                State = GetString(host, "state"),
                Attempts = GetInt(host, "attempts"),
                Reason = GetString(host, "reason"),
                StartedAt = GetString(host, "startedAt"),
                FinishedAt = GetString(host, "finishedAt"),
                Evidence = GetString(host, "evidence"),
                ImageName = GetString(host, "imageName"),
                Note = GetString(host, "note"),
            });
        }

        return result;
    }

    private static string GetString(JsonObject obj, string name)
    {
        if (obj[name] is not JsonValue value)
        {
            return string.Empty;
        }

        if (value.TryGetValue<string>(out var text))
        {
            return text;
        }

        return value.ToJsonString().Trim('"');
    }

    private static int GetInt(JsonObject obj, string name)
    {
        if (obj[name] is not JsonValue value)
        {
            return 0;
        }

        if (value.TryGetValue<int>(out var number))
        {
            return number;
        }

        return value.TryGetValue<string>(out var text) && int.TryParse(text, out var parsed) ? parsed : 0;
    }

    private static bool GetBool(JsonObject obj, string name)
    {
        if (obj[name] is not JsonValue value)
        {
            return false;
        }

        if (value.TryGetValue<bool>(out var flag))
        {
            return flag;
        }

        return value.TryGetValue<string>(out var text) && bool.TryParse(text, out var parsed) && parsed;
    }
}
