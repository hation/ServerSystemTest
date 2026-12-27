using System.ComponentModel;
using AotoDevOpsGui.Core.Config;

namespace AotoDevOpsGui.Core.Models;

/// <summary>hosts.csv 中的单台主机；未知列保存在 <see cref="Extra"/>，保存时原样写回。</summary>
public sealed class HostEntry : IDataErrorInfo
{
    private string _diskIndexRaw = string.Empty;

    public string Ip { get; set; } = string.Empty;

    public string Brand { get; set; } = string.Empty;

    public string Hostname { get; set; } = string.Empty;

    /// <summary>
    /// 磁盘序号；合法性以 <see cref="DiskIndexRaw"/> 为准。原始值非法时读取为 0，
    /// 但不会写回（保存保留原始文本）。
    /// </summary>
    public int DiskIndex
    {
        get => int.TryParse(_diskIndexRaw.Trim(), out var value) ? value : 0;
        set => _diskIndexRaw = value.ToString();
    }

    /// <summary>
    /// diskIndex 原始文本。加载时非法值（如 <c>1O</c>、<c>-1</c>）原样保留，避免静默改写磁盘选择。
    /// </summary>
    public string DiskIndexRaw
    {
        get => _diskIndexRaw;
        set => _diskIndexRaw = value ?? string.Empty;
    }

    public bool AllowReinstall { get; set; }

    public string Note { get; set; } = string.Empty;

    /// <summary>该主机覆盖的模板 id 或路径；留空跟随计划级模板。</summary>
    public string Template { get; set; } = string.Empty;

    /// <summary>未知列的原始列名 → 原始值（保持加载顺序）。</summary>
    public IDictionary<string, string> Extra { get; } =
        new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);

    /// <summary>DataGrid 单元格校验；保存前仍会用 <c>HostsCsvService.Validate</c> 全表复核。</summary>
    public string Error => string.Empty;

    public string this[string columnName]
    {
        get
        {
            switch (columnName)
            {
                case nameof(Ip):
                    var ip = Ip?.Trim() ?? string.Empty;
                    if (ip.Length == 0)
                    {
                        return "IP 不能为空。";
                    }

                    return HostsCsvService.IsValidIpv4(ip) ? string.Empty : "IP 格式非法。";
                case nameof(DiskIndexRaw):
                    var raw = DiskIndexRaw?.Trim() ?? string.Empty;
                    if (raw.Length == 0)
                    {
                        return string.Empty;
                    }

                    return int.TryParse(raw, out var index) && index >= 0
                        ? string.Empty
                        : "磁盘序号必须为 ≥0 的整数。";
                default:
                    return string.Empty;
            }
        }
    }
}
