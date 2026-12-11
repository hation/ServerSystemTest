using System.Text;
using System.Text.Json;

namespace H3CFruGui.Core;

/// <summary>上次扫描范围持久化：JSON 字符串数组；缺文件/损坏/非数组 → 空列表，绝不抛。</summary>
public static class ScanRangesStore
{
    /// <summary>读取扫描范围列表：文件不存在、读写异常、非法 JSON、根不是字符串数组 → 空列表；过滤空项并 Trim。</summary>
    public static IReadOnlyList<string> Load(string path)
    {
        try
        {
            if (string.IsNullOrEmpty(path) || !File.Exists(path)) { return Array.Empty<string>(); }
            var text = File.ReadAllText(path).TrimStart('\uFEFF');
            var values = JsonSerializer.Deserialize<string[]>(text);
            if (values is null) { return Array.Empty<string>(); }
            var list = new List<string>();
            foreach (var value in values)
            {
                if (string.IsNullOrWhiteSpace(value)) { continue; }
                list.Add(value.Trim());
            }
            return list;
        }
        catch
        {
            return Array.Empty<string>();
        }
    }

    /// <summary>保存扫描范围列表：自动建父目录，UTF-8 无 BOM 写 JSON 数组；任何异常静默忽略。</summary>
    public static void Save(string path, IEnumerable<string> ranges)
    {
        try
        {
            var dir = Path.GetDirectoryName(path);
            if (!string.IsNullOrEmpty(dir)) { Directory.CreateDirectory(dir); }
            var json = JsonSerializer.Serialize(ranges.ToArray());
            File.WriteAllText(path, json, new UTF8Encoding(false));
        }
        catch
        {
            // 持久化失败不影响扫描主流程
        }
    }
}
