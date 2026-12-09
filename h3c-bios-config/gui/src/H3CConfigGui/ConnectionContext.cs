using H3CConfigGui.Core;

namespace H3CConfigGui;

/// <summary>
/// 登录成功后的连接上下文：配置页（Task 9）据此读取连接参数与本次 Preview 结果。
/// <see cref="Pass"/> 仅驻留内存用于后续脚本调用，绝不写盘（密码由脚本会话缓存管理）。
/// </summary>
public sealed class ConnectionContext
{
    /// <summary>HDM 地址（用户输入或扫描选中的 Base）；扫描找回命中后允许更新。</summary>
    public string BaseUrl { get; set; } = "";

    /// <summary>用户名。</summary>
    public string User { get; init; } = "";

    /// <summary>密码（仅内存）。</summary>
    public string Pass { get; init; } = "";

    /// <summary>连接时 <c>H3C-Config.ps1 -Action Preview</c> 的解析结果（server + rows）。</summary>
    public ConfigResult Preview { get; init; } = new();
}
