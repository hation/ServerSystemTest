using System.Text.Json;

namespace ServerTools.Gui.Core;

/// <summary>
/// 已记忆 HDM 地址存储：JSON 字符串数组（<c>["10.1.1.1","server2"]</c>）。
/// 约定：Add/Remove 去重保序（主机名概念上不区分大小写，比较大小写不敏感）；
/// 文件缺失/空/非法 JSON → 空列表。
/// </summary>
public class HostsStore
{
    private readonly string _filePath;
    private List<string>? _hosts;

    public HostsStore(string filePath)
    {
        _filePath = filePath;
    }

    /// <summary>读取已记忆主机列表；文件缺失/空/非法 JSON → 空列表。</summary>
    public IReadOnlyList<string> Load() => Hosts;

    /// <summary>追加主机（已存在则不重复添加），落盘并返回当前列表。</summary>
    public IReadOnlyList<string> Add(string host)
    {
        var list = Hosts;
        if (!list.Any(h => string.Equals(h, host, StringComparison.OrdinalIgnoreCase)))
        {
            list.Add(host);
        }
        Save(list);
        return list;
    }

    /// <summary>移除主机（不存在则无操作），落盘并返回当前列表。</summary>
    public IReadOnlyList<string> Remove(string host)
    {
        var list = Hosts;
        list.RemoveAll(h => string.Equals(h, host, StringComparison.OrdinalIgnoreCase));
        Save(list);
        return list;
    }

    /// <summary>内存中的主机列表（惰性加载一次），返回的引用随后续 Add/Remove 同步更新。</summary>
    private List<string> Hosts => _hosts ??= ReadFromFile();

    private List<string> ReadFromFile()
    {
        if (!File.Exists(_filePath)) { return new List<string>(); }
        try
        {
            var text = File.ReadAllText(_filePath).TrimStart('\uFEFF');
            if (string.IsNullOrWhiteSpace(text)) { return new List<string>(); }
            var list = JsonSerializer.Deserialize<List<string>>(text) ?? new List<string>();
            return new List<string>(Dedupe(list));
        }
        catch (JsonException) { return new List<string>(); }
    }

    private static IReadOnlyList<string> Dedupe(List<string> list)
    {
        var result = new List<string>();
        foreach (var h in list)
        {
            if (!result.Any(x => string.Equals(x, h, StringComparison.OrdinalIgnoreCase)))
            {
                result.Add(h);
            }
        }
        return result;
    }

    private void Save(IReadOnlyList<string> list)
    {
        var dir = Path.GetDirectoryName(_filePath);
        if (!string.IsNullOrEmpty(dir)) { Directory.CreateDirectory(dir); }
        File.WriteAllText(_filePath, JsonSerializer.Serialize(list));
    }
}
