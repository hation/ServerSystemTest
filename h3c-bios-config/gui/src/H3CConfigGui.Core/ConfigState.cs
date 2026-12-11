using ServerTools.Gui.Core;

namespace H3CConfigGui.Core;

/// <summary>
/// 配置项描述（Excel 模板 / 页面渲染的静态定义）：类型、键、标签、分组、字段、可选值、默认值、是否风险项。
/// 风险项（如 DHCP / 网络相关）默认不启用，避免误改导致失联。
/// </summary>
public class ConfigItemDescriptor
{
    /// <summary>配置类型（如 bios / network）。</summary>
    public string Type { get; init; } = "";

    /// <summary>配置键（唯一标识）。</summary>
    public string Key { get; init; } = "";

    /// <summary>展示标签。</summary>
    public string Label { get; init; } = "";

    /// <summary>分组（页面分组展示）。</summary>
    public string Group { get; init; } = "";

    /// <summary>字段名（用于脚本参数装配）。</summary>
    public string Field { get; init; } = "";

    /// <summary>可选值列表。</summary>
    public IReadOnlyList<string> Values { get; init; } = Array.Empty<string>();

    /// <summary>默认值。</summary>
    public string Default { get; init; } = "";

    /// <summary>是否风险项（风险项默认不启用）。</summary>
    public bool Risky { get; init; }
}

/// <summary>
/// 配置状态中的单个配置项（用户选择的目标值与启用状态）。
/// </summary>
public class ConfigStateItem
{
    /// <summary>配置类型。</summary>
    public string Type { get; set; } = "";

    /// <summary>配置键。</summary>
    public string Key { get; set; } = "";

    /// <summary>展示标签。</summary>
    public string Label { get; set; } = "";

    /// <summary>字段名。</summary>
    public string Field { get; set; } = "";

    /// <summary>目标值。</summary>
    public string Target { get; set; } = "";

    /// <summary>是否启用（风险项默认 false，其余默认 true）。</summary>
    public bool Apply { get; set; }

    /// <summary>角色标识。</summary>
    public string RoleId { get; set; } = "";

    /// <summary>模式。</summary>
    public string Mode { get; set; } = "";

    /// <summary>账号名。</summary>
    public string Username { get; set; } = "";

    /// <summary>按描述创建配置项；风险项 <paramref name="Apply"/> 默认 false，其余 true。</summary>
    public static ConfigStateItem Create(string type, string key, string label, string field, bool risky)
        => new()
        {
            Type = type,
            Key = key,
            Label = label,
            Field = field,
            Apply = !risky
        };
}

/// <summary>
/// 配置状态（页面持久化）：已记忆主机、上次选择、扫描范围、Excel 路径、重启开关、配置项与账号密码。
/// 账号密码仅内存明文，落盘时由 <see cref="ConfigStateStore"/> 经 <see cref="SecretProtector"/> 加密。
/// </summary>
public class ConfigState
{
    /// <summary>已记忆主机列表。</summary>
    public List<string> Hosts { get; set; } = new();

    /// <summary>上次选择的主机。</summary>
    public string LastHost { get; set; } = "";

    /// <summary>上次使用的账号。</summary>
    public string LastUser { get; set; } = "";

    /// <summary>上次扫描范围。</summary>
    public List<string> LastScanRanges { get; set; } = new();

    /// <summary>上次 Excel 模板路径。</summary>
    public string LastExcelPath { get; set; } = "";

    /// <summary>是否重启（默认 false）。</summary>
    public bool Reboot { get; set; }

    /// <summary>配置项列表。</summary>
    public List<ConfigStateItem> Items { get; set; } = new();

    /// <summary>账号密码（内存明文，落盘加密）。</summary>
    public Dictionary<string, string> AccountPasswords { get; set; } = new();
}
