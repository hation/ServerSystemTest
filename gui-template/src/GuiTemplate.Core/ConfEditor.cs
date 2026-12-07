using System.Text.RegularExpressions;

namespace GuiTemplate.Core;

/// <summary>
/// conf 配置文件按行读写：LoadAll 解析键值（跳过注释/空行/节），
/// Save 只替换编辑值、保留注释与行顺序（回写整文件）。
/// </summary>
public static class ConfEditor
{
    /// <summary>配置页可编辑的键清单（按项目 conf 文件调整）。</summary>
    public static IReadOnlyList<string> EditableKeys() => new[]
    {
        "SAMPLE_MIB", "VERIFY_FULL_DISK", "TEST_LEVEL", "DEEP_SAMPLE_RATIO",
        "VERIFY_PARALLEL", "STRESS_READ_PARALLEL", "MAX_WRITE_PARALLEL",
        "HDD_IO_DEPTH", "SSD_IO_DEPTH", "RAND4K_RUNTIME",
    };

    public static Dictionary<string, string> LoadAll(string path)
    {
        var map = new Dictionary<string, string>();
        if (!File.Exists(path)) return map;
        foreach (var line in File.ReadAllLines(path))
        {
            var t = line.Trim();
            if (t.Length == 0 || t.StartsWith("#") || t.StartsWith("[")) continue;
            var m = Regex.Match(t, @"^([A-Za-z0-9_]+)=(.*)$");
            if (m.Success) map[m.Groups[1].Value] = m.Groups[2].Value.Trim().Split('#')[0].Trim();
        }
        return map;
    }

    /// <summary>按行回写：仅替换编辑过的键值，注释与顺序原样保留。文件不存在返回 false。</summary>
    public static bool Save(string path, IReadOnlyDictionary<string, string> edits)
    {
        if (!File.Exists(path)) return false;
        var lines = File.ReadAllLines(path);
        for (var i = 0; i < lines.Length; i++)
        {
            var m = Regex.Match(lines[i].Trim(), @"^([A-Za-z0-9_]+)=(.*)$");
            if (m.Success && edits.TryGetValue(m.Groups[1].Value, out var v))
                lines[i] = m.Groups[1].Value + "=" + v;
        }
        File.WriteAllLines(path, lines);
        return true;
    }
}
