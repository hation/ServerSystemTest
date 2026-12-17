using System.ComponentModel;
using System.Diagnostics;
using System.Text;

namespace ServerTools.Gui.Core;

/// <summary>一次提权脚本执行的结果。任何异常都不会向外抛出。</summary>
/// <param name="Started">是否成功启动了子进程（UAC 被取消或无法启动时为 <c>false</c>）。</param>
/// <param name="Cancelled">是否因 UAC 取消（错误码 1223）或调用方取消而中止。</param>
/// <param name="TimedOut">是否超 <c>grace</c> 且写 <c>stopFile</c> 后仍未退出（已杀进程）。</param>
/// <param name="ExitCode">子进程退出码；未能取得时为 -1。</param>
/// <param name="ResultJson">结果文件内容（UTF-8 无 BOM）；不存在或读取失败时为 <c>null</c>。</param>
public sealed record ElevatedRunResult(
    bool Started, bool Cancelled, bool TimedOut, int ExitCode, string? ResultJson);

/// <summary>
/// 共享提权脚本执行器（无 UI 依赖）：已是管理员则用 <see cref="ProcessRunner"/> 直跑并读结果；
/// 否则以 <c>runas</c> 启动新进程并等待。UAC 取消（1223）标记 <see cref="ElevatedRunResult.Cancelled"/>；
/// 超 <paramref name="grace"/> 未退出则写 <c>stopFile</c> 再等，仍不退出标记 <see cref="ElevatedRunResult.TimedOut"/> 并杀进程。
/// 约定：<see cref="Run"/> 绝不向调用方抛出，任何异常都转为 <see cref="ElevatedRunResult"/>。
/// </summary>
public static class ElevatedScriptRunner
{
    private const int ErrorCancelled = 1223;
    private const int PollIntervalMs = 100;
    private const int StopKillWaitMs = 5000;

    /// <summary>
    /// 构造提权启动参数：<c>runas</c> + <c>UseShellExecute</c>，脚本路径加引号；
    /// <paramref name="args"/> 各 token 以空格连接，token 含空白时用双引号包裹为单个参数。
    /// </summary>
    public static ProcessStartInfo BuildStartInfo(string scriptPath, IReadOnlyList<string> args)
    {
        var builder = new StringBuilder();
        builder.Append("-NoProfile -ExecutionPolicy Bypass -File \"").Append(scriptPath).Append('"');
        if (args is not null)
        {
            foreach (var arg in args)
            {
                builder.Append(' ').Append(QuoteToken(arg));
            }
        }

        return new ProcessStartInfo
        {
            FileName = "powershell.exe",
            Arguments = builder.ToString(),
            UseShellExecute = true,
            Verb = "runas",
            CreateNoWindow = true,
            WindowStyle = ProcessWindowStyle.Hidden,
        };
    }

    /// <summary>
    /// 执行提权脚本（阻塞）：已管理员 -> <see cref="ProcessRunner"/> 直跑；否则 <c>runas</c> 启动并等待。
    /// 任何异常都不得向外抛出，转为 <see cref="ElevatedRunResult"/>。
    /// </summary>
    public static ElevatedRunResult Run(
        string scriptPath, IReadOnlyList<string> args, string resultPath,
        TimeSpan grace, string? stopFile, CancellationToken ct)
    {
        try
        {
            return LocalIpElevation.IsAdministrator()
                ? RunDirect(scriptPath, args, resultPath, grace, ct)
                : RunElevated(scriptPath, args, resultPath, grace, stopFile, ct);
        }
        catch (OperationCanceledException)
        {
            return new ElevatedRunResult(false, true, false, -1, null);
        }
        catch (Exception)
        {
            return new ElevatedRunResult(false, false, false, -1, TryReadResult(resultPath));
        }
    }

    /// <summary>已是管理员：同参数直接启动 powershell.exe 执行并读结果文件（不做 UAC 提权）。</summary>
    private static ElevatedRunResult RunDirect(
        string scriptPath, IReadOnlyList<string> args, string resultPath, TimeSpan grace, CancellationToken ct)
    {
        var cliArgs = new List<string> { "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", scriptPath };
        if (args is not null) { cliArgs.AddRange(args); }

        var options = new ProcessRunnerOptions { Timeout = grace };
        var result = ProcessRunner.RunAsync("powershell.exe", cliArgs, options, ct).GetAwaiter().GetResult();

        return new ElevatedRunResult(
            Started: !result.Canceled,
            Cancelled: result.Canceled,
            TimedOut: result.TimedOut,
            ExitCode: result.ExitCode,
            ResultJson: TryReadResult(resultPath));
    }

    /// <summary>非管理员：以 <c>runas</c> 启动并等待，处理 UAC 取消与超时（写 stopFile 再等、仍不退出则杀）。</summary>
    private static ElevatedRunResult RunElevated(
        string scriptPath, IReadOnlyList<string> args, string resultPath,
        TimeSpan grace, string? stopFile, CancellationToken ct)
    {
        Process? process;
        try
        {
            process = Process.Start(BuildStartInfo(scriptPath, args));
        }
        catch (Win32Exception ex) when (ex.NativeErrorCode == ErrorCancelled)
        {
            return new ElevatedRunResult(false, true, false, 0, null);
        }

        if (process is null)
        {
            return new ElevatedRunResult(false, false, false, -1, TryReadResult(resultPath));
        }

        using (process)
        {
            // 第一阶段：grace 内等待退出
            if (!WaitForExit(process, grace, ct, out var cancelled))
            {
                if (cancelled)
                {
                    KillIfRunning(process);
                    return new ElevatedRunResult(true, true, false, SafeExitCode(process), TryReadResult(resultPath));
                }

                // 第二阶段：写 stopFile 触发脚本自行收尾，再给一段宽限
                TryWriteStopFile(stopFile);
                if (!WaitForExit(process, grace, ct, out cancelled))
                {
                    KillIfRunning(process);
                    return new ElevatedRunResult(
                        true, cancelled, !cancelled, SafeExitCode(process), TryReadResult(resultPath));
                }
            }

            return new ElevatedRunResult(true, false, false, SafeExitCode(process), TryReadResult(resultPath));
        }
    }

    /// <summary>轮询等待进程退出：返回是否已退出；<paramref name="cancelled"/> 标记是否因 token 取消。</summary>
    private static bool WaitForExit(Process process, TimeSpan timeout, CancellationToken ct, out bool cancelled)
    {
        cancelled = false;
        var deadline = DateTime.UtcNow + timeout;
        while (true)
        {
            try
            {
                if (process.HasExited) { return true; }
            }
            catch (InvalidOperationException)
            {
                return true;   // 进程未成功启动或已消失
            }

            if (ct.IsCancellationRequested)
            {
                cancelled = true;
                return false;
            }

            var remaining = deadline - DateTime.UtcNow;
            if (remaining <= TimeSpan.Zero) { return false; }

            var sliceMs = remaining.TotalMilliseconds < PollIntervalMs ? (int)remaining.TotalMilliseconds : PollIntervalMs;
            try
            {
                if (process.WaitForExit(sliceMs)) { return true; }
            }
            catch (InvalidOperationException)
            {
                return true;
            }
        }
    }

    private static void KillIfRunning(Process process)
    {
        try
        {
            if (!process.HasExited)
            {
                process.Kill(entireProcessTree: true);
                process.WaitForExit(StopKillWaitMs);
            }
        }
        catch
        {
            // 进程已退出或无权限：忽略
        }
    }

    private static int SafeExitCode(Process process)
    {
        try
        {
            return process.HasExited ? process.ExitCode : -1;
        }
        catch
        {
            return -1;
        }
    }

    private static void TryWriteStopFile(string? stopFile)
    {
        if (string.IsNullOrWhiteSpace(stopFile)) { return; }
        try { File.WriteAllText(stopFile, "stop"); }
        catch { /* 写停止文件失败不阻断超时处理 */ }
    }

    private static string? TryReadResult(string resultPath)
    {
        try
        {
            if (string.IsNullOrWhiteSpace(resultPath) || !File.Exists(resultPath)) { return null; }
            return File.ReadAllText(resultPath, Encoding.UTF8);
        }
        catch
        {
            return null;
        }
    }

    private static string QuoteToken(string? token)
    {
        if (string.IsNullOrEmpty(token)) { return "\"\""; }
        return token.Any(char.IsWhiteSpace) ? "\"" + token + "\"" : token;
    }
}
