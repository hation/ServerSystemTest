namespace ServerTools.Gui.Core;

/// <summary>弹窗候选行（展示 + 多选）。全部为字符串展示字段。</summary>
public sealed class SelectableCandidateRow
{
    public string Ip { get; set; } = "";
    public string Port { get; set; } = "";
    public string StateText { get; set; } = "";
    public string Brand { get; set; } = "";
    public string Product { get; set; } = "";
    public string Serial { get; set; } = "";
    public string SourceText { get; set; } = "";
    public bool CanSelect { get; set; }
    public bool IsSelected { get; set; }
}

/// <summary>DHCP 发现弹窗的多选逻辑（纯逻辑，无 UI 依赖，便于单测）。</summary>
public static class DhcpSelectionModel
{
    /// <summary>返回「勾选且 CanSelect」的行 Ip，去重且保持首次出现顺序。</summary>
    public static IReadOnlyList<string> SelectedHosts(IEnumerable<SelectableCandidateRow> rows)
    {
        var result = new List<string>();
        var seen = new HashSet<string>(StringComparer.Ordinal);
        if (rows is null) { return result; }

        foreach (var row in rows)
        {
            if (row is null || !row.CanSelect || !row.IsSelected) { continue; }
            if (seen.Add(row.Ip)) { result.Add(row.Ip); }
        }
        return result;
    }
}
