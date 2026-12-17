using System.IO;
using System.Text.Json;
using ServerTools.Gui.Core;

namespace H3CConfigGui.Core;

/// <summary>
/// BIOS 配置批量下发服务（实现共享 <see cref="IBatchMutationService"/>）：逐台「先快照、后应用」——
/// ①<see cref="ConfigArgsBuilder.Snapshot"/> 生成快照并追加 <c>-SnapshotPath</c> 落到 <c>&lt;outRoot&gt;\&lt;host&gt;\backup.json</c>；
/// ②<see cref="ConfigArgsBuilder.Apply"/> 以 <c>-ConfigPath &lt;选中配置&gt; -BackupPath &lt;backup.json&gt;</c> 应用。
/// 两阶段均以子进程退出码为准（<c>0</c> → 通过，非 <c>0</c> → 失败）；快照失败即短路，不再调用应用脚本。
/// 应用前对 <see cref="BatchMutationRequest.ConfigPath"/> 做 BIOS 专用字段守卫（拒绝非空 network/protocol/accounts，见 spec §12#17）。
/// 口令仅经 <see cref="BatchMutationRequest.Password"/> 内存传递，绝不落盘/写日志。
/// </summary>
public sealed class ConfigBatchMutationService : IBatchMutationService
{
    private readonly string _outRoot;
    private readonly Func<string, string, string, CancellationToken, Task<int>> _runAsync;

    /// <param name="configScriptPath">H3C-Config.ps1 路径（生产由 <c>ScriptPaths.ConfigScript</c> 提供）。</param>
    /// <param name="snapshotScriptPath">H3C-Bios-Snapshot.ps1 路径（生产由 <c>ScriptPaths.SnapshotScript</c> 提供）。</param>
    /// <param name="outRoot">每台输出根目录（快照写到 <c>&lt;outRoot&gt;\&lt;host&gt;\backup.json</c>）。</param>
    /// <param name="runAsync">子进程执行器（<c>(scriptPath, args, outDir, ct) -&gt; 退出码</c>）；为空用默认实现。</param>
    public ConfigBatchMutationService(string configScriptPath, string snapshotScriptPath, string outRoot,
        Func<string, string, string, CancellationToken, Task<int>>? runAsync = null)
    {
        ConfigScriptPath = configScriptPath;
        SnapshotScriptPath = snapshotScriptPath;
        _outRoot = outRoot;
        _runAsync = runAsync ?? DefaultRunAsync;
    }

    /// <summary>用于应用配置的 H3C-Config.ps1 路径。</summary>
    public string ConfigScriptPath { get; }

    /// <summary>用于生成快照的 H3C-Bios-Snapshot.ps1 路径。</summary>
    public string SnapshotScriptPath { get; }

    /// <summary>串行逐台下发；单台异常由 <see cref="BatchMutationRunner"/> 归一为失败并继续。</summary>
    public Task<BatchOutcome> ApplyAsync(BatchMutationRequest request, IProgress<BatchHostProgress>? progress,
        CancellationToken ct)
    {
        // 守卫只算一次（避免逐台重复读文件）；不通过时每台直接失败，不建目录、不调快照/应用（fail fast）。
        var guard = BiosConfigRejectReason(request.ConfigPath);
        return new BatchMutationRunner().RunAsync(
            request.Hosts,
            (host, token) => guard is null
                ? PerHost(request, host, token)
                : Task.FromResult(new BatchHostResult(host, false, guard)),
            progress, ct);
    }

    /// <summary>
    /// BIOS 专用字段守卫（严格对齐 canonical 编排脚本 <c>Invoke-HdmBatchApply.ps1</c> 的 <c>Test-BiosConfigSafe</c>）：
    /// 读取 <paramref name="configPath"/> 指向的 JSON，若含非空 <c>network</c>/<c>protocol</c>/<c>accounts</c> 行则返回拒绝文案；
    /// 安全（无越权字段）返回 <c>null</c>。路径为 null/空白或文件不存在时跳过（不拦截）；文件存在但读取失败/非法 JSON 时拦截。
    /// </summary>
    private static string? BiosConfigRejectReason(string? configPath)
    {
        if (string.IsNullOrWhiteSpace(configPath) || !File.Exists(configPath))
        {
            return null;
        }

        string text;
        try
        {
            text = File.ReadAllText(configPath);
        }
        catch (Exception ex)
        {
            return $"BIOS 配置无法读取：{ex.Message}";
        }

        JsonDocument doc;
        try
        {
            doc = JsonDocument.Parse(text);
        }
        catch (JsonException ex)
        {
            return $"BIOS 配置不是合法 JSON：{ex.Message}";
        }

        using (doc)
        {
            if (doc.RootElement.ValueKind != JsonValueKind.Object)
            {
                return null;
            }

            foreach (var field in new[] { "network", "protocol", "accounts" })
            {
                var blocked = false;
                foreach (var prop in doc.RootElement.EnumerateObject())
                {
                    if (!string.Equals(prop.Name, field, StringComparison.OrdinalIgnoreCase))
                    {
                        continue;
                    }

                    switch (prop.Value.ValueKind)
                    {
                        case JsonValueKind.Null:
                            break; // 跳过
                        case JsonValueKind.Array:
                            foreach (var item in prop.Value.EnumerateArray())
                            {
                                if (item.ValueKind != JsonValueKind.Null) { blocked = true; break; }
                            }
                            break;
                        default:
                            blocked = true; // 对象/字符串/数字/布尔等非 null → 拦截
                            break;
                    }

                    if (blocked)
                    {
                        break;
                    }
                }

                if (blocked)
                {
                    return $"BIOS 配置含非空 '{field}' 数组（批量 bios 仅接受 BIOS 专用字段，拒绝网络/协议/账号写入）";
                }
            }
        }

        return null;
    }

    /// <summary>单台：非 BIOS 类型直接失败；否则先快照（失败即短路），再以退出码判定应用成败。</summary>
    private async Task<BatchHostResult> PerHost(BatchMutationRequest request, string host, CancellationToken ct)
    {
        if (!string.Equals(request.Kind, BatchRequestFactory.Bios, StringComparison.OrdinalIgnoreCase))
        {
            return new BatchHostResult(host, false, "非 BIOS 类型");
        }

        var dir = Path.Combine(_outRoot, host);
        Directory.CreateDirectory(dir);
        var backupPath = Path.Combine(dir, "backup.json");

        // ① 快照：outDir = <outRoot>\<host>（Snapshot 的第 4 参就是 outDir）；
        //    追加 -SnapshotPath 使快照确定落到 backup.json，供②Apply 的 -BackupPath 使用（与 UI BuildSnapshotArgs 同款做法）。
        var snapArgs = ConfigArgsBuilder.Snapshot($"https://{host}", request.User, request.Password ?? "", dir).ToCommandLine()
                       + " -SnapshotPath " + ArgsBuilder.JoinArgs(new[] { backupPath });
        var s = await _runAsync(SnapshotScriptPath, snapArgs, dir, ct);
        if (s != 0)
        {
            return new BatchHostResult(host, false, $"快照失败，退出码 {s}");
        }

        // ② 应用：以选中配置写入，-BackupPath 指向①生成的快照。
        var cfgPath = request.ConfigPath ?? "";
        var applyArgs = ConfigArgsBuilder.Apply($"https://{host}", request.User, request.Password ?? "", cfgPath, backupPath,
            dir, reboot: false).ToCommandLine();
        var c = await _runAsync(ConfigScriptPath, applyArgs, dir, ct);
        return new BatchHostResult(host, c == 0, c == 0 ? "" : $"退出码 {c}");
    }

    /// <summary>
    /// 默认子进程执行器：与单机运行同款形态（<c>&amp; '&lt;script&gt;' args</c>），经共享
    /// <see cref="ProcessRunner"/> 跑 <c>powershell.exe</c>，固定工作目录 <see cref="AppContext.BaseDirectory"/>，
    /// 以退出码为准。<paramref name="outDir"/> 仅签名对齐（<c>-OutDir</c> 已由 args 携带），本实现不消费。
    /// </summary>
    private static async Task<int> DefaultRunAsync(string scriptPath, string args, string outDir, CancellationToken ct)
    {
        var cmd = $"[Console]::OutputEncoding=[Text.Encoding]::UTF8; & '{scriptPath.Replace("'", "''")}' {args}";
        var r = await ProcessRunner.RunAsync(
            "powershell.exe",
            new[] { "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", cmd },
            new ProcessRunnerOptions { WorkingDirectory = AppContext.BaseDirectory }, ct);
        return r.ExitCode;
    }
}
