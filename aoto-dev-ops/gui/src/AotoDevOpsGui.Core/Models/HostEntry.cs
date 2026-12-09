namespace AotoDevOpsGui.Core.Models;

/// <summary>hosts.csv 中的单台主机；未知列保存在 <see cref="Extra"/>，保存时原样写回。</summary>
public sealed class HostEntry
{
    public string Ip { get; set; } = string.Empty;

    public string Brand { get; set; } = string.Empty;

    public string Hostname { get; set; } = string.Empty;

    public int DiskIndex { get; set; }

    public bool AllowReinstall { get; set; }

    public string Note { get; set; } = string.Empty;

    /// <summary>未知列的原始列名 → 原始值（保持加载顺序）。</summary>
    public IDictionary<string, string> Extra { get; } =
        new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
}
