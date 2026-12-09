using System.Text.Json;

namespace H3CConfigGui.Core;

/// <summary>result.json 的 server 块（SN / 型号 / BIOS 版本）；缺字段默认空串。</summary>
public sealed record ConfigResultServer
{
    public string SerialNumber { get; init; } = "";
    public string Model { get; init; } = "";
    public string BiosVersion { get; init; } = "";
}

/// <summary>result.json 的 rows[] 行：配置项当前值/目标值/判定（verdict）等；缺字段容错。</summary>
public sealed record ConfigResultRow
{
    public string Type { get; init; } = "";
    public string Key { get; init; } = "";
    public string Label { get; init; } = "";
    public string Group { get; init; } = "";
    public string Field { get; init; } = "";
    public string Current { get; init; } = "";
    public string Target { get; init; } = "";
    public bool Apply { get; init; }
    public IReadOnlyList<string> Values { get; init; } = Array.Empty<string>();
    public string Default { get; init; } = "";
    public bool Risky { get; init; }
    public string Verdict { get; init; } = "";
    public string Note { get; init; } = "";
}

/// <summary>result.json 的 accounts[]：账号名与执行动作（created/reset/manual/failed）。</summary>
public sealed record ConfigAccountResult
{
    public string Username { get; init; } = "";
    public string Action { get; init; } = "";
}

/// <summary>DHCP 切换后回连所需的网口信息（interface/mac/serialNumber）。</summary>
public sealed record DhcpSwitchInfo
{
    public string Interface { get; init; } = "";
    public string Mac { get; init; } = "";
    public string SerialNumber { get; init; } = "";
}

/// <summary>H3C-Config.ps1 result.json 解析结果（GUI 结论唯一来源）；缺字段容错，全部字段有默认值。</summary>
public sealed record ConfigResult
{
    public bool Success { get; init; }
    public string Action { get; init; } = "";
    public int Code { get; init; }
    public ConfigResultServer Server { get; init; } = new();
    public IReadOnlyList<ConfigResultRow> Rows { get; init; } = Array.Empty<ConfigResultRow>();
    public string BackupPath { get; init; } = "";
    public string SnapshotPath { get; init; } = "";
    public IReadOnlyList<string> Patched { get; init; } = Array.Empty<string>();
    public IReadOnlyList<ConfigAccountResult> Accounts { get; init; } = Array.Empty<ConfigAccountResult>();
    public bool Reboot { get; init; }
    public DhcpSwitchInfo? DhcpSwitch { get; init; }
    public IReadOnlyList<string> Warnings { get; init; } = Array.Empty<string>();
    public string Error { get; init; } = "";
}

/// <summary>
/// result.json 解析：<c>success/action/code/backupPath/snapshotPath/server/rows/patched/accounts/reboot/dhcpSwitch/warnings/error</c>。
/// 容错：缺字段给默认（空串 / 空数组 / false / dhcpSwitch=null）；
/// 文件缺失、非法 JSON、非对象根 → 不抛，Success=false。
/// </summary>
public static class ConfigResultParser
{
    /// <summary>解析 resultPath；任何异常输入都返回默认 ConfigResult（Success=false），绝不抛。</summary>
    public static ConfigResult Parse(string path)
    {
        if (string.IsNullOrEmpty(path) || !File.Exists(path)) { return new ConfigResult(); }

        string text;
        try { text = File.ReadAllText(path); }
        catch (IOException) { return new ConfigResult(); }
        catch (UnauthorizedAccessException) { return new ConfigResult(); }
        if (string.IsNullOrWhiteSpace(text)) { return new ConfigResult(); }

        try
        {
            // 去 BOM：PowerShell 5.1 Set-Content -Encoding UTF8 文件带 \uFEFF
            using var doc = JsonDocument.Parse(text.TrimStart('\uFEFF'));
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object) { return new ConfigResult(); }

            return new ConfigResult
            {
                Success = Bool(root, "success"),
                Action = Str(root, "action"),
                Code = Int(root, "code"),
                Server = Server(root),
                Rows = Rows(root),
                BackupPath = Str(root, "backupPath"),
                SnapshotPath = Str(root, "snapshotPath"),
                Patched = StrItems(root, "patched"),
                Accounts = Accounts(root),
                Reboot = Bool(root, "reboot"),
                DhcpSwitch = DhcpSwitch(root),
                Warnings = StrItems(root, "warnings"),
                Error = Str(root, "error"),
            };
        }
        catch (JsonException) { return new ConfigResult(); }
    }

    private static string Str(JsonElement root, string name)
        => root.TryGetProperty(name, out var el) && el.ValueKind == JsonValueKind.String ? el.GetString() ?? "" : "";

    private static bool Bool(JsonElement root, string name)
        => root.TryGetProperty(name, out var el) && el.ValueKind == JsonValueKind.True;

    private static int Int(JsonElement root, string name)
    {
        if (root.TryGetProperty(name, out var el) && el.ValueKind == JsonValueKind.Number)
        {
            try { return el.GetInt32(); }
            catch (FormatException) { return 0; }
            catch (OverflowException) { return 0; }
        }
        return 0;
    }

    private static ConfigResultServer Server(JsonElement root)
    {
        if (!root.TryGetProperty("server", out var el) || el.ValueKind != JsonValueKind.Object) { return new ConfigResultServer(); }
        return new ConfigResultServer
        {
            SerialNumber = Str(el, "serialNumber"),
            Model = Str(el, "model"),
            BiosVersion = Str(el, "biosVersion"),
        };
    }

    private static DhcpSwitchInfo? DhcpSwitch(JsonElement root)
    {
        if (!root.TryGetProperty("dhcpSwitch", out var el) || el.ValueKind != JsonValueKind.Object) { return null; }
        return new DhcpSwitchInfo
        {
            Interface = Str(el, "interface"),
            Mac = Str(el, "mac"),
            SerialNumber = Str(el, "serialNumber"),
        };
    }

    /// <summary>rows[]：非对象项跳过；values 非字符串项跳过；缺键默认空串/false/空数组。</summary>
    private static IReadOnlyList<ConfigResultRow> Rows(JsonElement root)
    {
        var list = new List<ConfigResultRow>();
        if (root.TryGetProperty("rows", out var el) && el.ValueKind == JsonValueKind.Array)
        {
            foreach (var item in el.EnumerateArray())
            {
                if (item.ValueKind != JsonValueKind.Object) { continue; }
                list.Add(new ConfigResultRow
                {
                    Type = Str(item, "type"),
                    Key = Str(item, "key"),
                    Label = Str(item, "label"),
                    Group = Str(item, "group"),
                    Field = Str(item, "field"),
                    Current = Str(item, "current"),
                    Target = Str(item, "target"),
                    Apply = Bool(item, "apply"),
                    Values = StrItems(item, "values"),
                    Default = Str(item, "default"),
                    Risky = Bool(item, "risky"),
                    Verdict = Str(item, "verdict"),
                    Note = Str(item, "note"),
                });
            }
        }
        return list;
    }

    /// <summary>accounts[]：{username,action}；非对象项跳过。</summary>
    private static IReadOnlyList<ConfigAccountResult> Accounts(JsonElement root)
    {
        var list = new List<ConfigAccountResult>();
        if (root.TryGetProperty("accounts", out var el) && el.ValueKind == JsonValueKind.Array)
        {
            foreach (var item in el.EnumerateArray())
            {
                if (item.ValueKind != JsonValueKind.Object) { continue; }
                list.Add(new ConfigAccountResult
                {
                    Username = Str(item, "username"),
                    Action = Str(item, "action"),
                });
            }
        }
        return list;
    }

    /// <summary>字符串数组（如 patched/warnings/values）；非数组/非字符串项跳过。</summary>
    private static IReadOnlyList<string> StrItems(JsonElement root, string name)
    {
        var list = new List<string>();
        if (root.TryGetProperty(name, out var el) && el.ValueKind == JsonValueKind.Array)
        {
            foreach (var item in el.EnumerateArray())
            {
                if (item.ValueKind == JsonValueKind.String) { list.Add(item.GetString() ?? ""); }
            }
        }
        return list;
    }
}
