using System.Diagnostics;
using System.Text;

namespace ServerTools.Gui.Core;

/// <summary>一次外部进程执行的结果。</summary>
public sealed class ProcessResult
{
    /// <summary>进程退出码；进程被取消/超时终止时可能为 -1 或非 0。</summary>
    public int ExitCode { get; init; }

    /// <summary>完整标准输出（UTF-8 解码，逐行累积）。</summary>
    public string StdOut { get; init; } = string.Empty;

    /// <summary>完整标准错误（UTF-8 解码，逐行累积）。</summary>
    public string StdErr { get; init; } = string.Empty;

    /// <summary>是否因超时被终止。</summary>
    public bool TimedOut { get; init; }

    /// <summary>是否因 <see cref="CancellationToken"/> 被取消。</summary>
    public bool Canceled { get; init; }

    /// <summary>从启动到结束（含被杀进程树）的耗时。</summary>
    public TimeSpan Duration { get; init; }
}

/// <summary><see cref="ProcessRunner"/> 的可选执行参数。</summary>
public sealed class ProcessRunnerOptions
{
    /// <summary>工作目录；为空时继承当前进程目录。</summary>
    public string? WorkingDirectory { get; set; }

    /// <summary>追加到子进程环境变量（覆盖同名变量）。</summary>
    public IDictionary<string, string?>? Environment { get; set; }

    /// <summary>超时时间；为 <c>null</c> 表示不设超时。</summary>
    public TimeSpan? Timeout { get; set; }

    /// <summary>标准输出逐行回调。</summary>
    public Action<string>? OnStdOut { get; set; }

    /// <summary>标准错误逐行回调。</summary>
    public Action<string>? OnStdErr { get; set; }
}

/// <summary>
/// 子进程执行器：融合 h3c（回调式 <see cref="StartPs1"/>，ps1 专用）与 aoto（异步
/// <see cref="RunAsync"/>，通用命令）两种用法。
/// 约定：无窗口启动、重定向 stdout/stderr 并按 UTF-8 解码；退出码才是契约（不因 stderr 有内容判失败）。
/// </summary>
public static class ProcessRunner
{
    /// <summary>执行命令并等待退出；取消或超时通过 <c>Kill(entireProcessTree: true)</c> 终止。</summary>
    public static async Task<ProcessResult> RunAsync(
        string fileName,
        IReadOnlyList<string> arguments,
        ProcessRunnerOptions? options = null,
        CancellationToken ct = default)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(fileName);
        options ??= new ProcessRunnerOptions();
        arguments ??= Array.Empty<string>();

        if (ct.IsCancellationRequested)
        {
            return new ProcessResult { ExitCode = -1, Canceled = true };
        }

        var psi = new ProcessStartInfo(fileName)
        {
            CreateNoWindow = true,
            UseShellExecute = false,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            StandardOutputEncoding = Encoding.UTF8,
            StandardErrorEncoding = Encoding.UTF8,
        };

        if (!string.IsNullOrEmpty(options.WorkingDirectory))
        {
            psi.WorkingDirectory = options.WorkingDirectory!;
        }

        if (options.Environment is not null)
        {
            foreach (var pair in options.Environment)
            {
                psi.Environment[pair.Key] = pair.Value;
            }
        }

        foreach (var argument in arguments)
        {
            psi.ArgumentList.Add(argument);
        }

        var stdout = new StringBuilder();
        var stderr = new StringBuilder();
        var stopwatch = Stopwatch.StartNew();

        using var process = new Process { StartInfo = psi };
        process.OutputDataReceived += (_, e) =>
        {
            if (e.Data is null) return;
            stdout.AppendLine(e.Data);
            options.OnStdOut?.Invoke(e.Data);
        };
        process.ErrorDataReceived += (_, e) =>
        {
            if (e.Data is null) return;
            stderr.AppendLine(e.Data);
            options.OnStdErr?.Invoke(e.Data);
        };

        using var timeoutCts = options.Timeout is { } timeout ? new CancellationTokenSource(timeout) : null;
        using var linkedCts = timeoutCts is null
            ? CancellationTokenSource.CreateLinkedTokenSource(ct)
            : CancellationTokenSource.CreateLinkedTokenSource(ct, timeoutCts.Token);

        var canceled = false;
        var timedOut = false;

        try
        {
            process.Start();
            process.BeginOutputReadLine();
            process.BeginErrorReadLine();

            await process.WaitForExitAsync(linkedCts.Token).ConfigureAwait(false);
            process.WaitForExit();   // 等待异步输出事件收尾
        }
        catch (OperationCanceledException)
        {
            canceled = ct.IsCancellationRequested;
            timedOut = !canceled && timeoutCts?.IsCancellationRequested == true;

            KillTree(process);
            try
            {
                await process.WaitForExitAsync(CancellationToken.None).ConfigureAwait(false);
            }
            catch
            {
                // 进程已退出时忽略
            }
            process.WaitForExit();
        }
        finally
        {
            stopwatch.Stop();
        }

        int exitCode;
        try
        {
            exitCode = process.ExitCode;
        }
        catch (InvalidOperationException)
        {
            exitCode = -1;
        }

        return new ProcessResult
        {
            ExitCode = exitCode,
            StdOut = stdout.ToString(),
            StdErr = stderr.ToString(),
            TimedOut = timedOut,
            Canceled = canceled,
            Duration = stopwatch.Elapsed,
        };
    }

    /// <summary>启动 powershell.exe 执行指定 ps1 脚本（回调式，不等待退出）。
    /// <paramref name="arguments"/> 应已由各工具 ArgsBuilder.JoinArgs 装配（ps1 安全转义）。</summary>
    public static Process StartPs1(string scriptPath, string arguments,
        Action<string>? onOutput = null, Action<int>? onExit = null)
    {
        var proc = Process.Start(BuildStartInfo(scriptPath, arguments))
                   ?? throw new InvalidOperationException("无法启动 powershell.exe");

        proc.OutputDataReceived += (_, e) => { if (e.Data != null) onOutput?.Invoke(e.Data); };
        proc.ErrorDataReceived += (_, e) => { if (e.Data != null) onOutput?.Invoke("[ERR] " + e.Data); };
        proc.BeginOutputReadLine();
        proc.BeginErrorReadLine();

        if (onExit != null)
        {
            proc.EnableRaisingEvents = true;
            proc.Exited += (_, _) => onExit(proc.ExitCode);
        }
        return proc;
    }

    /// <summary>构造 <see cref="ProcessStartInfo"/>（独立出来供单测断言编码/重定向，StartPs1 与测试共用同一构造逻辑）。
    /// 脚本路径单引号包裹并翻倍转义；命令前缀设 UTF8 输出编码；stdout/stderr 双侧 UTF-8。</summary>
    internal static ProcessStartInfo BuildStartInfo(string scriptPath, string arguments)
    {
        // 脚本路径单引号包裹并翻倍转义；命令前缀设 UTF8 输出编码
        var cmd = $"[Console]::OutputEncoding=[Text.Encoding]::UTF8; & '{scriptPath.Replace("'", "''")}' {arguments}";
        return new ProcessStartInfo("powershell.exe")
        {
            // 固定工作目录为 exe 所在目录：ps1 内以相对路径读取 scripts\... 时，
            // 无论 GUI 从哪个 cwd 启动（快捷方式/资源管理器/命令行）都能解析到 exe 旁目录。
            WorkingDirectory = AppContext.BaseDirectory,
            UseShellExecute = false,          // 必须：才能重定向输出
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            CreateNoWindow = true,            // 不弹黑色控制台
            StandardOutputEncoding = Encoding.UTF8,   // 双侧 UTF-8：中文日志不乱码
            StandardErrorEncoding = Encoding.UTF8,
            Arguments = $"-NoProfile -ExecutionPolicy Bypass -Command \"{cmd}\"",
        };
    }

    private static void KillTree(Process process)
    {
        try
        {
            if (!process.HasExited)
            {
                process.Kill(entireProcessTree: true);
            }
        }
        catch (InvalidOperationException)
        {
            // 进程已退出
        }
        catch (System.ComponentModel.Win32Exception)
        {
            // 已无权限或进程已消失
        }
    }
}
