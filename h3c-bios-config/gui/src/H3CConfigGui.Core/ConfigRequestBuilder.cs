using System.Text.Json;
using System.Text.Json.Nodes;

namespace H3CConfigGui.Core;

/// <summary>
/// 配置页模型 → <c>H3C-Config.ps1 -ConfigPath</c> 的 JSON（version=1）：
/// <c>bios[field,target,apply]</c> / <c>network[interface,addressOrigin,apply]</c> /
/// <c>protocol[protocol,target(bool),apply]</c> / <c>accounts[username,password,roleId,mode,enabled,apply]</c>。
/// 包含 apply=false 行，便于 Preview 展示「不写入/跳过」判定；账号密码只进入 JSON，绝不写日志。
/// </summary>
public static class ConfigRequestBuilder
{
    private static readonly JsonSerializerOptions WriteOptions = new() { WriteIndented = false };

    /// <summary>生成 UTF-8 JSON 字符串（调用方负责以 UTF-8 写盘）。不修改模型、不接触脚本。</summary>
    public static string Build(ConfigPageModel model)
    {
        var root = new JsonObject
        {
            ["version"] = 1,
            ["reboot"] = model.Reboot,
            ["bios"] = ToArray(model.Bios.Select(BuildBios)),
            ["network"] = ToArray(model.Network.Select(BuildNetwork)),
            ["protocol"] = ToArray(model.Protocol.Select(BuildProtocol)),
            ["accounts"] = ToArray(model.Accounts
                .Where(a => !string.IsNullOrWhiteSpace(a.Username))
                .Select(BuildAccount)),
        };
        return root.ToJsonString(WriteOptions);
    }

    private static JsonObject BuildBios(ConfigPageRow row) => new()
    {
        ["field"] = row.Field ?? "",
        ["target"] = row.Target ?? "",
        ["apply"] = row.Apply,
    };

    /// <summary>网络行：interface 取行的 Field（为空回退 eth1），addressOrigin 取目标值。</summary>
    private static JsonObject BuildNetwork(ConfigPageRow row) => new()
    {
        ["interface"] = NetworkInterface(row),
        ["addressOrigin"] = row.Target ?? "",
        ["apply"] = row.Apply,
    };

    /// <summary>页面网络行的 Field 是脚本字段 AddressOrigin（不是网口名）；仅当它看似网口名时直接使用。</summary>
    private static string NetworkInterface(ConfigPageRow row)
    {
        var field = (row.Field ?? "").Trim();
        if (field.Length == 0 || string.Equals(field, "AddressOrigin", StringComparison.OrdinalIgnoreCase))
        {
            return "eth1";
        }
        return field;
    }

    /// <summary>协议行：target 严格按 Enabled/Disabled/true/false 转布尔；其它值强制 apply=false。</summary>
    private static JsonObject BuildProtocol(ConfigPageRow row)
    {
        var apply = row.Apply;
        var target = false;
        var text = (row.Target ?? "").Trim();
        if (IsTrue(text)) { target = true; }
        else if (!IsFalse(text)) { apply = false; }

        return new JsonObject
        {
            ["protocol"] = ProtocolName(row),
            ["target"] = target,
            ["apply"] = apply,
        };
    }

    /// <summary>协议名优先取 Field 前缀（IPMI.ProtocolEnabled → IPMI），否则回退 Key。</summary>
    private static string ProtocolName(ConfigPageRow row)
    {
        const string suffix = ".ProtocolEnabled";
        var field = (row.Field ?? "").Trim();
        if (field.EndsWith(suffix, StringComparison.OrdinalIgnoreCase))
        {
            return field[..^suffix.Length];
        }
        var key = (row.Key ?? "").Trim();
        return key.Length > 0 ? key : field;
    }

    private static JsonObject BuildAccount(ConfigPageRow row) => new()
    {
        ["username"] = row.Username,
        ["password"] = row.Password,
        ["roleId"] = string.IsNullOrWhiteSpace(row.RoleId) ? "Administrator" : row.RoleId.Trim(),
        ["mode"] = string.IsNullOrWhiteSpace(row.Mode) ? "create-or-reset" : row.Mode.Trim(),
        ["enabled"] = row.Apply,
        ["apply"] = row.Apply,
    };

    private static bool IsTrue(string text)
        => string.Equals(text, "Enabled", StringComparison.OrdinalIgnoreCase)
           || string.Equals(text, "true", StringComparison.OrdinalIgnoreCase);

    private static bool IsFalse(string text)
        => string.Equals(text, "Disabled", StringComparison.OrdinalIgnoreCase)
           || string.Equals(text, "false", StringComparison.OrdinalIgnoreCase);

    private static JsonArray ToArray(IEnumerable<JsonObject> items)
    {
        var array = new JsonArray();
        foreach (var item in items) { array.Add(item); }
        return array;
    }
}
