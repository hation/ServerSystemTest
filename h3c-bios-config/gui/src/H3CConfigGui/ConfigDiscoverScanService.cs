using System;
using System.IO;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using H3CConfigGui.Core;
using ServerTools.Gui.Core;
using ServerTools.Gui.Wpf;

namespace H3CConfigGui;

/// <summary>
/// Config 壳的发现扫描执行器：把原壳内 ScanRangeDialog 的扫描执行逻辑（壳专属）迁出共享 UI。
/// 组装 <see cref="ConfigArgsBuilder.Discover"/>（用户/口令/范围）→ <see cref="ProcessRunner"/> 跑
/// <c>H3C-Discover.ps1</c> → 命令日志打码落盘 → <c>result.json</c> 经共享 <see cref="DiscoverParser"/> 解析为
/// <see cref="DiscoverResult"/>；取消经进程树终止（KillTree）。
/// </summary>
public sealed class ConfigDiscoverScanService : IDiscoverScanService
{
    /// <summary>发现脚本绝对路径（exe 同级 scripts\H3C-Discover.ps1）。</summary>
    public string DiscoverScriptPath => ScriptPaths.DiscoverScript;

    /// <inheritdoc/>
    public async Task<DiscoverResult?> ScanAsync(DiscoverScanRequest request, CancellationToken ct)
    {
        var outDir = NewTempDir("discover");
        var args = ConfigArgsBuilder.Discover(request.User, request.Password, request.Ranges, outDir).ToCommandLine();
        WriteCmdLog(args);

        await RunScriptAsync(ScriptPaths.DiscoverScript, args, ct);
        if (ct.IsCancellationRequested) { return null; }

        return DiscoverParser.Parse(Path.Combine(outDir, "result.json"), fromFile: true);
    }

    /// <summary>启动 ps1 并等待退出；取消时经 KillTree 终止进程树（结论以 result.json 为准，不看退出码）。</summary>
    private static Task<int> RunScriptAsync(string scriptPath, string args, CancellationToken ct)
    {
        var tcs = new TaskCompletionSource<int>(TaskCreationOptions.RunContinuationsAsynchronously);
        try
        {
            var proc = ProcessRunner.StartPs1(scriptPath, args, onExit: code => tcs.TrySetResult(code));
            if (ct.CanBeCanceled)
            {
                ct.Register(() =>
                {
                    try { if (!proc.HasExited) { proc.Kill(entireProcessTree: true); } }
                    catch { /* 已退出/无法终止则忽略 */ }
                    tcs.TrySetResult(-1);
                });
            }
        }
        catch (Exception ex)
        {
            tcs.TrySetException(ex);
        }
        return tcs.Task;
    }

    /// <summary>命令日志落盘（打码后写 AppData\cmdlog.txt，绝不落明文密码）。</summary>
    private static void WriteCmdLog(string args)
    {
        try
        {
            Directory.CreateDirectory(ScriptPaths.AppDataDir);
            var line = LogRedactor.RedactLine(ScriptPaths.DiscoverScript + " " + args);
            File.AppendAllText(ScriptPaths.CmdLogPath,
                $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss}] {line}{Environment.NewLine}", Encoding.UTF8);
        }
        catch { /* cmdlog 写失败不影响扫描 */ }
    }

    /// <summary>临时结果目录：%TEMP%\H3CConfigGui\discover&lt;时间戳&gt;。</summary>
    private static string NewTempDir(string prefix)
    {
        var dir = Path.Combine(Path.GetTempPath(), "H3CConfigGui", prefix + DateTime.Now.ToString("yyyyMMdd_HHmmss_fff"));
        Directory.CreateDirectory(dir);
        return dir;
    }
}
