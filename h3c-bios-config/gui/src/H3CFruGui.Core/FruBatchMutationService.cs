using System.IO;
using System.Text;
using System.Text.Json.Nodes;
using ServerTools.Gui.Core;

namespace H3CFruGui.Core;

/// <summary>
/// FRU 批量下发服务（实现共享 <see cref="IBatchMutationService"/>）：逐台以
/// <c>H3C-FRU.ps1 -Action Set -JsonFile &lt;fields.json&gt;</c> 写入字段（复用 <see cref="FruArgsBuilder.Set"/>）。
/// 成败以子进程退出码为准（<c>0</c> → 通过，非 <c>0</c> → 失败），**不依赖结果 JSON 的 <c>action</c>**。
/// 每台把 <see cref="BatchMutationRequest.FruSet"/>（<c>k=v,...</c>）写成
/// <c>&lt;outRoot&gt;\&lt;host&gt;\fields.json</c>（UTF-8 无 BOM，对象 <c>{key:value}</c>），
/// 格式与 <c>shared\powershell\batch\Invoke-HdmBatchApply.ps1</c> 的 fields.json 一致。
/// 口令仅经 <see cref="BatchMutationRequest.Password"/> 内存传递，绝不落盘/写日志。
/// </summary>
public sealed class FruBatchMutationService : IBatchMutationService
{
    private readonly string _outRoot;
    private readonly Func<string, string, string, CancellationToken, Task<int>> _runAsync;

    /// <param name="fruScriptPath">H3C-FRU.ps1 路径（生产由 <c>ScriptPaths.FruScript</c> 提供）。</param>
    /// <param name="outRoot">每台输出根目录（写入 <c>&lt;outRoot&gt;\&lt;host&gt;\fields.json</c>）。</param>
    /// <param name="runAsync">子进程执行器（<c>(scriptPath, args, outDir, ct) -&gt; 退出码</c>）；为空用默认实现。</param>
    public FruBatchMutationService(string fruScriptPath, string outRoot,
        Func<string, string, string, CancellationToken, Task<int>>? runAsync = null)
    {
        FruScriptPath = fruScriptPath;
        _outRoot = outRoot;
        _runAsync = runAsync ?? DefaultRunAsync;
    }

    /// <summary>用于下发字段的 H3C-FRU.ps1 路径。</summary>
    public string FruScriptPath { get; }

    /// <summary>串行逐台下发；单台异常由 <see cref="BatchMutationRunner"/> 归一为失败并继续。</summary>
    public Task<BatchOutcome> ApplyAsync(BatchMutationRequest request, IProgress<BatchHostProgress>? progress,
        CancellationToken ct)
        => new BatchMutationRunner().RunAsync(request.Hosts, (host, token) => PerHost(request, host, token), progress, ct);

    /// <summary>单台：非 FRU 类型直接失败；否则写 <c>fields.json</c> 并以退出码判定成败。</summary>
    private async Task<BatchHostResult> PerHost(BatchMutationRequest request, string host, CancellationToken ct)
    {
        if (!string.Equals(request.Kind, BatchRequestFactory.Fru, StringComparison.OrdinalIgnoreCase))
        {
            return new BatchHostResult(host, false, "非 FRU 类型");
        }

        var dir = Path.Combine(_outRoot, host);
        Directory.CreateDirectory(dir);
        var fieldsPath = Path.Combine(dir, "fields.json");
        WriteFieldsJson(fieldsPath, request.FruSet);

        var args = FruArgsBuilder.Set($"https://{host}", request.User, request.Password ?? "",
            request.DeviceId ?? 1, setItems: null, jsonFile: fieldsPath, force: true, yes: true, outDir: dir,
            backupFile: null).ToCommandLine();
        var code = await _runAsync(FruScriptPath, args, dir, ct);
        return new BatchHostResult(host, code == 0, code == 0 ? "" : $"退出码 {code}");
    }

    /// <summary>把 <c>k=v,...</c> 解析为有序 JSON 对象并写为 UTF-8 无 BOM（与批量脚本 fields.json 同格式）。</summary>
    private static void WriteFieldsJson(string path, string? fruSet)
    {
        var map = new JsonObject();
        if (!string.IsNullOrEmpty(fruSet))
        {
            foreach (var token in fruSet.Split(','))
            {
                var t = token.Trim();
                if (t.Length == 0) { continue; }
                var eq = t.IndexOf('=');
                if (eq <= 0) { continue; } // 与脚本一致：键须非空（'=' 位于行首或缺失时跳过）
                map[t.Substring(0, eq).Trim()] = t.Substring(eq + 1).Trim();
            }
        }
        File.WriteAllText(path, map.ToJsonString(), new UTF8Encoding(false));
    }

    /// <summary>
    /// 默认子进程执行器：与单机运行同款形态（<c>&amp; '&lt;script&gt;' args</c>），经共享
    /// <see cref="ProcessRunner"/> 跑 <c>powershell.exe</c>，固定工作目录 <see cref="AppContext.BaseDirectory"/>，
    /// 以退出码为准。
    /// </summary>
    private static async Task<int> DefaultRunAsync(string scriptPath, string args, string outDir, CancellationToken ct)
    {
        var cmd = $"[Console]::OutputEncoding=[Text.Encoding]::UTF8; & '{scriptPath.Replace("'", "''")}' {args}";
        var r = await ProcessRunner.RunAsync(
            "powershell.exe",
            new[] { "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", cmd },
            new ProcessRunnerOptions { WorkingDirectory = AppContext.BaseDirectory },
            ct);
        return r.ExitCode;
    }
}
