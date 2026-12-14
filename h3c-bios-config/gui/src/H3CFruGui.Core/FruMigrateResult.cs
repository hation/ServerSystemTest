using System.Text.Json;

namespace H3CFruGui.Core;

/// <summary>
/// H3C-Fru-Identity.ps1 <c>-Action Migrate</c> 的 result.json 解析结果（GUI 迁移入口结论唯一来源）。
/// 计数字段缺省 0；<see cref="ConflictSerials"/> / <see cref="UnassignedFiles"/> 只保留非空串，
/// 而 <see cref="ConflictCount"/> / <see cref="UnassignedCount"/> 按数组里的对象项计数（与脚本摘要口径一致）。
/// </summary>
public sealed record FruMigrateResult
{
    public bool Success { get; init; }
    public bool Apply { get; init; }
    public int Scanned { get; init; }
    public int Registered { get; init; }
    public int Skipped { get; init; }
    public int ConflictCount { get; init; }
    public int UnassignedCount { get; init; }
    public string ReportPath { get; init; } = "";
    public string Reason { get; init; } = "";
    public IReadOnlyList<string> ConflictSerials { get; init; } = Array.Empty<string>();
    public IReadOnlyList<string> UnassignedFiles { get; init; } = Array.Empty<string>();

    /// <summary>解析 resultPath；文件缺失 / 空白 / 非法 JSON / 非对象根 → 默认值（Success=false），绝不抛。</summary>
    public static FruMigrateResult Parse(string resultPath)
    {
        if (string.IsNullOrEmpty(resultPath) || !File.Exists(resultPath)) { return new FruMigrateResult(); }

        string text;
        try { text = File.ReadAllText(resultPath); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return new FruMigrateResult(); }
        if (string.IsNullOrWhiteSpace(text)) { return new FruMigrateResult(); }

        try
        {
            // 去 BOM：PowerShell 5.1 Set-Content -Encoding UTF8 文件带 \uFEFF
            using var doc = JsonDocument.Parse(text.TrimStart('\uFEFF'));
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object) { return new FruMigrateResult(); }

            var conflicts = Items(root, "conflicts", "serial");
            var unassigned = Items(root, "unassigned", "file");
            return new FruMigrateResult
            {
                Success = root.TryGetProperty("success", out var s) && s.ValueKind == JsonValueKind.True,
                Apply = root.TryGetProperty("apply", out var a) && a.ValueKind == JsonValueKind.True,
                Scanned = ResultParser.Int(root, "scanned"),
                Registered = ResultParser.Int(root, "registered"),
                Skipped = ResultParser.Int(root, "skipped"),
                ConflictCount = conflicts.Count,
                UnassignedCount = unassigned.Count,
                ReportPath = ResultParser.Str(root, "reportPath"),
                Reason = ResultParser.Str(root, "reason"),
                ConflictSerials = conflicts.Values,
                UnassignedFiles = unassigned.Values,
            };
        }
        catch (JsonException) { return new FruMigrateResult(); }
    }

    /// <summary>数组字段逐项容错：非对象项跳过但仍计数；取 <paramref name="prop"/> 非空串进列表。</summary>
    private static (int Count, IReadOnlyList<string> Values) Items(JsonElement root, string name, string prop)
    {
        var values = new List<string>();
        var count = 0;
        if (root.TryGetProperty(name, out var el) && el.ValueKind == JsonValueKind.Array)
        {
            foreach (var item in el.EnumerateArray())
            {
                if (item.ValueKind != JsonValueKind.Object) { continue; }
                count++;
                var value = ResultParser.Str(item, prop);
                if (value.Length > 0) { values.Add(value); }
            }
        }
        return (count, values);
    }
}
