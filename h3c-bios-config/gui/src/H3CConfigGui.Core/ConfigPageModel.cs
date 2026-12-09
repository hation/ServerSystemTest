using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Runtime.CompilerServices;

namespace H3CConfigGui.Core;

/// <summary>
/// 配置页的一行（UI 绑定模型）：身份字段只读，用户可改的字段（目标值/勾选/备注/账号信息）通知变更。
/// 纯 Core 类型，不依赖 WPF，便于单测覆盖回填/保存映射。
/// </summary>
public sealed class ConfigPageRow : INotifyPropertyChanged
{
    private string _current = "";
    private string _target = "";
    private bool _apply;
    private string _note = "";
    private string _verdict = "";
    private string _username = "";
    private string _roleId = "";
    private string _mode = "";
    private string _password = "";

    public ConfigPageRow(string type, string key, string label, string group, string field,
        IReadOnlyList<string>? values = null, bool risky = false)
    {
        Type = type ?? "";
        Key = key ?? "";
        Label = label ?? "";
        Group = group ?? "";
        Field = field ?? "";
        Values = values ?? Array.Empty<string>();
        Risky = risky;
    }

    /// <summary>配置类型（bios / network / protocol / account）。</summary>
    public string Type { get; }

    /// <summary>配置键（账号行为用户名）。</summary>
    public string Key { get; }

    /// <summary>展示标签。</summary>
    public string Label { get; }

    /// <summary>分组（BIOS / 网络 / 协议 / 账号）。</summary>
    public string Group { get; }

    /// <summary>脚本字段名。</summary>
    public string Field { get; }

    /// <summary>可选值列表（空表示自由输入）。</summary>
    public IReadOnlyList<string> Values { get; }

    /// <summary>是否风险项（网络/DHCP 等，默认不勾选）。</summary>
    public bool Risky { get; }

    /// <summary>是否账号行。</summary>
    public bool IsAccount => string.Equals(Type, "account", StringComparison.OrdinalIgnoreCase);

    /// <summary>是否有可选值（目标值用下拉还是文本框）。</summary>
    public bool HasValues => Values.Count > 0;

    /// <summary>当前值（只读展示）。</summary>
    public string Current { get => _current; set => Set(ref _current, value); }

    /// <summary>目标值。</summary>
    public string Target { get => _target; set => Set(ref _target, value); }

    /// <summary>是否启用（勾选才写入）。</summary>
    public bool Apply { get => _apply; set => Set(ref _apply, value); }

    /// <summary>备注（来自 Preview 的判定说明）。</summary>
    public string Note { get => _note; set => Set(ref _note, value); }

    /// <summary>Preview 判定（将修改/已满足/不写入/跳过-*）。</summary>
    public string Verdict { get => _verdict; set => Set(ref _verdict, value); }

    /// <summary>账号名（仅账号行使用）。</summary>
    public string Username { get => _username; set => Set(ref _username, value); }

    /// <summary>角色（仅账号行使用，默认 Administrator）。</summary>
    public string RoleId { get => _roleId; set => Set(ref _roleId, value); }

    /// <summary>账号模式（仅账号行使用，默认 create-or-reset）。</summary>
    public string Mode { get => _mode; set => Set(ref _mode, value); }

    /// <summary>账号密码（仅账号行使用；仅驻留内存，落盘由 ConfigStateStore 加密）。</summary>
    public string Password { get => _password; set => Set(ref _password, value); }

    public event PropertyChangedEventHandler? PropertyChanged;

    private void Set<T>(ref T field, T value, [CallerMemberName] string? propertyName = null)
    {
        if (EqualityComparer<T>.Default.Equals(field, value)) { return; }
        field = value;
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(propertyName));
    }
}

/// <summary>
/// 配置页模型：四类行集合 + 全局是否重启。提供 Preview/上次状态 → 页面行、页面行 → 状态 的双向映射。
/// 账号密码只进入 <see cref="ConfigState.AccountPasswords"/>，绝不写进 <see cref="ConfigStateItem.Target"/>。
/// </summary>
public sealed class ConfigPageModel : INotifyPropertyChanged
{
    private bool _reboot;

    public ObservableCollection<ConfigPageRow> Bios { get; } = new();

    public ObservableCollection<ConfigPageRow> Network { get; } = new();

    public ObservableCollection<ConfigPageRow> Protocol { get; } = new();

    public ObservableCollection<ConfigPageRow> Accounts { get; } = new();

    /// <summary>是否重启（默认 false）。</summary>
    public bool Reboot
    {
        get => _reboot;
        set
        {
            if (_reboot == value) { return; }
            _reboot = value;
            PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(Reboot)));
        }
    }

    public event PropertyChangedEventHandler? PropertyChanged;

    /// <summary>新增账号行的安全默认：空用户名、Administrator、create-or-reset、启用。</summary>
    public static ConfigPageRow NewAccount() => new("account", "", "", "账号", "accounts")
    {
        Apply = true,
        RoleId = "Administrator",
        Mode = "create-or-reset",
    };

    /// <summary>
    /// 用本次 Preview 的 rows 建行，再按 Type+Key（账号按 Username）覆盖上次保存的目标值/勾选/角色/模式/密码。
    /// 网络等风险行无保存记录时保持未勾选；上次保存的账号即使本次 Preview 未返回也会补回（否则重开即丢失）。
    /// </summary>
    public static ConfigPageModel Build(ConfigResult preview, ConfigState saved)
    {
        var model = new ConfigPageModel { Reboot = saved.Reboot };
        var savedItems = saved.Items ?? new List<ConfigStateItem>();

        foreach (var row in preview.Rows ?? Array.Empty<ConfigResultRow>())
        {
            var type = NormalizeType(row.Type);
            if (type == "account")
            {
                var username = FirstNonEmpty(row.Key, row.Label).Trim();
                var pageRow = new ConfigPageRow("account", username,
                    FirstNonEmpty(row.Label, username), "账号", "accounts")
                {
                    Current = row.Current,
                    Target = row.Target,
                    Apply = row.Apply,
                    Note = row.Note,
                    Verdict = row.Verdict,
                    Username = username,
                    RoleId = "Administrator",
                    Mode = "create-or-reset",
                    Password = LookupPassword(saved, username),
                };
                var savedItem = FindSavedAccount(savedItems, username);
                if (savedItem != null) { OverlayAccount(pageRow, savedItem, saved); }
                model.Accounts.Add(pageRow);
                continue;
            }

            if (type is not ("bios" or "network" or "protocol")) { continue; }

            var item = new ConfigPageRow(type, row.Key, row.Label, DefaultGroup(type, row.Group), row.Field,
                row.Values, row.Risky)
            {
                Current = row.Current,
                Target = DefaultTarget(type, row),
                Apply = !row.Risky && !IsSkippedVerdict(row.Verdict),
                Note = row.Note,
                Verdict = row.Verdict,
            };
            var savedRow = FindSavedItem(savedItems, type, row.Key);
            if (savedRow != null)
            {
                item.Target = savedRow.Target ?? "";
                item.Apply = savedRow.Apply;
            }
            ListFor(model, type).Add(item);
        }

        foreach (var savedItem in savedItems)
        {
            if (!IsAccountType(savedItem.Type)) { continue; }
            var username = FirstNonEmpty(savedItem.Username, savedItem.Key).Trim();
            if (username.Length == 0) { continue; }
            if (model.Accounts.Any(a => string.Equals(a.Username, username, StringComparison.OrdinalIgnoreCase)))
            {
                continue;
            }

            var pageRow = new ConfigPageRow("account", username,
                FirstNonEmpty(savedItem.Label, username), "账号", "accounts")
            {
                Apply = savedItem.Apply,
                Username = username,
                RoleId = DefaultRole(savedItem.RoleId),
                Mode = DefaultMode(savedItem.Mode),
                Password = LookupPassword(saved, username),
            };
            if (string.IsNullOrEmpty(pageRow.Password) && !string.IsNullOrEmpty(savedItem.Target))
            {
                pageRow.Password = savedItem.Target;
            }
            model.Accounts.Add(pageRow);
        }

        return model;
    }

    /// <summary>
    /// 把 Excel 导入行合并到当前页面：
    /// bios 按 Field（兼容 Key）、network/protocol 按有效 Key（协议名为 Field 前缀）匹配，
    /// 覆盖 Target/Apply；account 按 Username（忽略大小写）覆盖密码/角色/模式/勾选，找不到则新增账号行；
    /// 未匹配项与未知类型忽略。导入行角色/模式为空时保留页面默认值。
    /// </summary>
    public void ApplyImported(IEnumerable<ConfigStateItem> imported)
    {
        if (imported == null) { return; }

        foreach (var item in imported)
        {
            if (item == null) { continue; }

            var type = NormalizeType(item.Type);
            if (type == "account")
            {
                ApplyImportedAccount(item);
                continue;
            }
            if (type is not ("bios" or "network" or "protocol")) { continue; }

            var row = FindImportedRow(type, item);
            if (row == null) { continue; }

            row.Target = item.Target ?? "";
            row.Apply = item.Apply;
        }
    }

    /// <summary>
    /// BIOS 的 Excel 标识是字段名（同一 key 下可有多个 Field，如 usb_3_0 三个 XHCI 口）；
    /// 网络为 bmc_ip_source；协议取 Field 前缀（IPMI.ProtocolEnabled → IPMI）。
    /// </summary>
    private ConfigPageRow? FindImportedRow(string type, ConfigStateItem item)
    {
        var key = (item.Key ?? "").Trim();
        var field = (item.Field ?? "").Trim();

        switch (type)
        {
            case "bios":
                return Bios.FirstOrDefault(r =>
                    Matches(r.Field, field) || Matches(r.Field, key) || Matches(r.Key, key));
            case "network":
                return Network.FirstOrDefault(r =>
                    Matches(r.Key, key) || Matches(r.Key, field));
            default:
                return Protocol.FirstOrDefault(r =>
                    Matches(ProtocolKey(r), key) || Matches(ProtocolKey(r), field)
                    || Matches(r.Key, key) || Matches(r.Field, field));
        }
    }

    private static bool Matches(string? left, string? right)
        => !string.IsNullOrEmpty(left) && !string.IsNullOrEmpty(right)
           && string.Equals(left, right, StringComparison.OrdinalIgnoreCase);

    /// <summary>
    /// Preview 行 → Excel 导入/模板用 catalog（账号行不参与配置项校验）。
    /// 标识：BIOS 用字段名（同 key 的多个 Field 可分别导入，如 usb_3_0 三个 XHCI 口）；
    /// 网络固定 bmc_ip_source；协议用协议名（Field 前缀 IPMI.ProtocolEnabled → IPMI）。
    /// </summary>
    public static IReadOnlyList<ConfigItemDescriptor> BuildCatalog(ConfigResult preview)
    {
        var list = new List<ConfigItemDescriptor>();
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

        foreach (var row in preview.Rows ?? Array.Empty<ConfigResultRow>())
        {
            var type = NormalizeType(row.Type);
            if (type == "account") { continue; }

            var key = type switch
            {
                "bios" => (row.Field ?? "").Trim(),
                "network" => "bmc_ip_source",
                "protocol" => ProtocolKey(row.Field, row.Key),
                _ => (row.Key ?? "").Trim(),
            };
            if (key.Length == 0 || !seen.Add(type + "|" + key)) { continue; }

            list.Add(new ConfigItemDescriptor
            {
                Type = type,
                Key = key,
                Label = row.Label,
                Group = row.Group,
                Field = row.Field ?? "",
                Values = row.Values,
                Default = row.Default,
                Risky = row.Risky,
            });
        }
        return list;
    }

    private static string ProtocolKey(string? field, string? fallback = null)
    {
        const string suffix = ".ProtocolEnabled";
        var text = (field ?? "").Trim();
        if (text.EndsWith(suffix, StringComparison.OrdinalIgnoreCase))
        {
            return text[..^suffix.Length];
        }
        return text.Length > 0 ? text : (fallback ?? "").Trim();
    }

    private static string ProtocolKey(ConfigPageRow row)
    {
        const string suffix = ".ProtocolEnabled";
        var field = (row.Field ?? "").Trim();
        return field.EndsWith(suffix, StringComparison.OrdinalIgnoreCase)
            ? field[..^suffix.Length]
            : field;
    }

    private void ApplyImportedAccount(ConfigStateItem item)
    {
        var username = FirstNonEmpty(item.Username, item.Key).Trim();
        if (username.Length == 0) { return; }

        var row = Accounts.FirstOrDefault(a =>
            string.Equals(a.Username, username, StringComparison.OrdinalIgnoreCase));
        if (row == null)
        {
            Accounts.Add(new ConfigPageRow("account", username,
                FirstNonEmpty(item.Label, username), "账号", "accounts")
            {
                Username = username,
                Password = item.Target ?? "",
                RoleId = DefaultRole(item.RoleId),
                Mode = DefaultMode(item.Mode),
                Apply = item.Apply,
            });
            return;
        }

        row.Password = item.Target ?? "";
        if (!string.IsNullOrWhiteSpace(item.RoleId)) { row.RoleId = item.RoleId.Trim(); }
        if (!string.IsNullOrWhiteSpace(item.Mode)) { row.Mode = item.Mode.Trim(); }
        row.Apply = item.Apply;
    }

    /// <summary>把页面当前值写成 <see cref="ConfigState"/>，保留 baseline 的主机/用户名/扫描网段/Excel 路径。</summary>
    public static ConfigState ToState(ConfigPageModel model, ConfigState baseline)
    {
        var state = new ConfigState
        {
            Hosts = new List<string>(baseline.Hosts ?? new List<string>()),
            LastHost = baseline.LastHost ?? "",
            LastUser = baseline.LastUser ?? "",
            LastScanRanges = new List<string>(baseline.LastScanRanges ?? new List<string>()),
            LastExcelPath = baseline.LastExcelPath ?? "",
            Reboot = model.Reboot,
            Items = new List<ConfigStateItem>(),
            AccountPasswords = new Dictionary<string, string>(),
        };

        foreach (var row in model.Bios.Concat(model.Network).Concat(model.Protocol))
        {
            state.Items.Add(new ConfigStateItem
            {
                Type = row.Type,
                Key = row.Key ?? "",
                Label = row.Label ?? "",
                Field = row.Field ?? "",
                Target = row.Target ?? "",
                Apply = row.Apply,
            });
        }

        foreach (var row in model.Accounts)
        {
            var username = (row.Username ?? "").Trim();
            if (username.Length == 0) { continue; }

            state.Items.Add(new ConfigStateItem
            {
                Type = "account",
                Key = username,
                Label = username,
                Field = "accounts",
                Target = "",
                Apply = row.Apply,
                RoleId = row.RoleId ?? "",
                Mode = row.Mode ?? "",
                Username = username,
            });
            if (!string.IsNullOrEmpty(row.Password)) { state.AccountPasswords[username] = row.Password; }
        }

        return state;
    }

    private static void OverlayAccount(ConfigPageRow row, ConfigStateItem savedItem, ConfigState saved)
    {
        row.Apply = savedItem.Apply;
        row.RoleId = DefaultRole(savedItem.RoleId);
        row.Mode = DefaultMode(savedItem.Mode);
        var password = LookupPassword(saved, row.Username);
        if (string.IsNullOrEmpty(password) && !string.IsNullOrEmpty(savedItem.Target)) { password = savedItem.Target; }
        row.Password = password;
    }

    private static ObservableCollection<ConfigPageRow> ListFor(ConfigPageModel model, string type) => type switch
    {
        "network" => model.Network,
        "protocol" => model.Protocol,
        _ => model.Bios,
    };

    private static string DefaultTarget(string type, ConfigResultRow row)
    {
        if (!string.IsNullOrEmpty(row.Target)) { return row.Target; }
        if (type == "protocol")
        {
            return string.Equals(row.Current, "Disabled", StringComparison.OrdinalIgnoreCase) ? "Disabled" : "Enabled";
        }
        return "";
    }

    /// <summary>Preview 判定为只读/跳过/错误时默认不勾选，避免用户未注意即写入无效行。</summary>
    private static bool IsSkippedVerdict(string? verdict)
        => (verdict ?? "").Trim() switch
        {
            "不写入" or "跳过-不允许值" or "跳过-待确认" or "跳过-不支持" or "错误" => true,
            _ => false,
        };

    private static string DefaultGroup(string type, string group)
    {
        if (!string.IsNullOrEmpty(group)) { return group; }
        return type switch
        {
            "network" => "网络",
            "protocol" => "协议",
            _ => "BIOS",
        };
    }

    private static string DefaultRole(string? roleId)
        => string.IsNullOrWhiteSpace(roleId) ? "Administrator" : roleId.Trim();

    private static string DefaultMode(string? mode)
        => string.IsNullOrWhiteSpace(mode) ? "create-or-reset" : mode.Trim();

    private static ConfigStateItem? FindSavedItem(IEnumerable<ConfigStateItem> items, string type, string key)
        => items.FirstOrDefault(i => NormalizeType(i.Type) == type
            && string.Equals(i.Key, key, StringComparison.OrdinalIgnoreCase));

    private static ConfigStateItem? FindSavedAccount(IEnumerable<ConfigStateItem> items, string username)
        => items.FirstOrDefault(i => IsAccountType(i.Type)
            && string.Equals(FirstNonEmpty(i.Username, i.Key), username, StringComparison.OrdinalIgnoreCase));

    private static string LookupPassword(ConfigState saved, string username)
    {
        if (string.IsNullOrEmpty(username) || saved.AccountPasswords == null) { return ""; }
        if (saved.AccountPasswords.TryGetValue(username, out var password)) { return password ?? ""; }
        foreach (var kv in saved.AccountPasswords)
        {
            if (string.Equals(kv.Key, username, StringComparison.OrdinalIgnoreCase)) { return kv.Value ?? ""; }
        }
        return "";
    }

    private static bool IsAccountType(string? type) => NormalizeType(type) == "account";

    private static string NormalizeType(string? type)
    {
        var raw = (type ?? "").Trim().ToLowerInvariant();
        return raw switch
        {
            "账号" => "account",
            "网络" => "network",
            "协议" => "protocol",
            _ => raw,
        };
    }

    private static string FirstNonEmpty(params string?[] values)
    {
        foreach (var value in values)
        {
            if (!string.IsNullOrWhiteSpace(value)) { return value!; }
        }
        return "";
    }
}
