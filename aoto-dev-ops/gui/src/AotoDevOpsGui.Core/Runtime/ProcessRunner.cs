using System.Diagnostics;
using System.Text;

namespace AotoDevOpsGui.Core.Runtime;

/// <summary>
/// 以子进程方式执行命令：无窗口启动、重定向 stdout/stderr 并按 UTF-8 解码，
/// 逐行回调并累积完整输出；取消或超时通过 <c>Kill(entireProcessTree: true)</c> 终止。
/// </summary>
public static class ProcessRunner
{
    /// <summary>执行命令并等待退出；不因 stderr 有内容而判失败，退出码才是契约。</summary>
    public static async Task<ProcessResult> RunAsync(
        string fileName,
        IReadOnlyList<string> arguments,
        ProcessRunnerOptions? options,
        CancellationToken ct)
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
