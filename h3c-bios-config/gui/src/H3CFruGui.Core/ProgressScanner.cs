using System.Text.Json;

namespace H3CFruGui.Core;

/// <summary>
/// 进度扫描：读 <c>-OutDir</c> 下的 progress.jsonl（JSON Lines：<c>{"type":"stage","data":{"stage":"connect"}}</c>）
/// 映射到 0..1 单调进度；result.json 出现即 1.0（脚本全退出路径必写）。
/// 全阶段表 = connect, query, backup, write, verify, restore, done（7 阶段，0 基序号 / 7）：
///   修改 connect→query→backup→write→verify→done；查看 connect→query→done；恢复 connect→restore→done。
/// 约定：只增不减（乱序不倒退）；非 JSON / 未知 stage 行静默跳过；目录缺失/为空 → 0。
/// </summary>
public static class ProgressScanner
{
    /// <summary>全阶段表（顺序即序号；restore 独立于 verify，两场景共用此表算分母）。</summary>
    private static readonly string[] Stages = { "connect", "query", "backup", "write", "verify", "restore", "done" };

    /// <summary>扫描 outDir：返回 0..1 单调进度（result.json 存在 → 1.0；异常输入静默回退，绝不抛）。</summary>
    public static double Scan(string outDir)
    {
        if (string.IsNullOrEmpty(outDir) || !Directory.Exists(outDir)) { return 0.0; }
        if (File.Exists(Path.Combine(outDir, "result.json"))) { return 1.0; }

        var progressPath = Path.Combine(outDir, "progress.jsonl");
        if (!File.Exists(progressPath)) { return 0.0; }

        double result = 0.0;
        try
        {
            // FileShare.ReadWrite：脚本边写 GUI 边读（PowerShell Set-Content 追加）不撞共享锁
            using var fs = new FileStream(progressPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
            using var sr = new StreamReader(fs);
            string? line;
            while ((line = sr.ReadLine()) != null)
            {
                var stage = TryReadStage(line);
                if (stage is null) { continue; }
                var index = Array.IndexOf(Stages, stage);
                if (index < 0) { continue; }
                var value = (double)index / Stages.Length;
                if (value > result) { result = value; }
            }
        }
        catch (IOException)
        {
            // 文件被占用/并发竞态：返回已见进度，不抛
        }
        return result;
    }

    /// <summary>取一行的 data.stage；非 JSON / 缺 data.stage → null（静默跳过）。</summary>
    private static string? TryReadStage(string line)
    {
        if (string.IsNullOrWhiteSpace(line)) { return null; }
        try
        {
            // 去 BOM：PowerShell 5.1 Set-Content -Encoding UTF8 首行带 \uFEFF
            using var doc = JsonDocument.Parse(line.TrimStart('\uFEFF'));
            if (doc.RootElement.TryGetProperty("data", out var data) &&
                data.TryGetProperty("stage", out var stage) &&
                stage.ValueKind == JsonValueKind.String)
            {
                return stage.GetString();
            }
        }
        catch (JsonException) { /* 非 JSON 行静默跳过 */ }
        return null;
    }
}
