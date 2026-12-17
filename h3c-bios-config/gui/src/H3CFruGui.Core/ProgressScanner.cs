using System.Text.Json;

namespace H3CFruGui.Core;

/// <summary>progress.jsonl 里的一条 timer 行（进程分步耗时）：
/// <c>{"type":"timer","data":{"step":"http:GET /redfish/v1/","ms":117,"status":200,"exit":0}}</c>。</summary>
/// <param name="Step">步骤标识（如 <c>login:redfish</c> / <c>http:GET /redfish/v1/</c> / <c>reboot:poll#1</c>）。</param>
/// <param name="Ms">该步骤耗时（毫秒）。</param>
public sealed record TimingEntry(string Step, long Ms);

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

    /// <summary>
    /// 读 outDir 下 progress.jsonl 的 timer 行（进程分步耗时），按文件出现顺序返回。
    /// 与 <see cref="Scan"/> 同为「每次读全文件」的无状态实现（不做增量游标，避免并发/重入问题）；
    /// timer 行绝不参与进度计算；非 JSON / 非 timer 行 / 字段缺失静默跳过。
    /// </summary>
    public static IReadOnlyList<TimingEntry> ReadTimings(string outDir)
    {
        var result = new List<TimingEntry>();
        if (string.IsNullOrEmpty(outDir) || !Directory.Exists(outDir)) { return result; }

        var progressPath = Path.Combine(outDir, "progress.jsonl");
        if (!File.Exists(progressPath)) { return result; }

        try
        {
            // FileShare.ReadWrite：脚本边写 GUI 边读（与 Scan 同一打开约定）
            using var fs = new FileStream(progressPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
            using var sr = new StreamReader(fs);
            string? line;
            while ((line = sr.ReadLine()) != null)
            {
                var entry = TryReadTiming(line);
                if (entry is null) { continue; }
                result.Add(entry);
            }
        }
        catch (IOException)
        {
            // 文件被占用/并发竞态：返回已读到的行，不抛
        }
        return result;
    }

    /// <summary>取一行的 timer 数据；非 JSON / type≠timer / 缺 step 或 ms → null（静默跳过）。</summary>
    private static TimingEntry? TryReadTiming(string line)
    {
        if (string.IsNullOrWhiteSpace(line)) { return null; }
        try
        {
            using var doc = JsonDocument.Parse(line.TrimStart('\uFEFF'));
            var root = doc.RootElement;
            if (!root.TryGetProperty("type", out var type) ||
                type.ValueKind != JsonValueKind.String ||
                type.GetString() != "timer")
            {
                return null;
            }
            if (!root.TryGetProperty("data", out var data) ||
                data.ValueKind != JsonValueKind.Object ||
                !data.TryGetProperty("step", out var step) ||
                step.ValueKind != JsonValueKind.String ||
                !data.TryGetProperty("ms", out var ms) ||
                ms.ValueKind != JsonValueKind.Number ||
                !ms.TryGetInt64(out var durationMs))
            {
                return null;
            }
            var stepName = step.GetString();
            if (string.IsNullOrWhiteSpace(stepName)) { return null; }
            return new TimingEntry(stepName!, durationMs);
        }
        catch (JsonException) { /* 非 JSON 行静默跳过 */ }
        return null;
    }
}
