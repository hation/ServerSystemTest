using System.Diagnostics;
using System.Runtime.Versioning;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Text;
using AotoDevOpsGui.Core.Logging;
using ServerTools.Gui.Core;

namespace AotoDevOpsGui.Core.Cli;

/// <summary>
/// 通过临时 <c>run.ps1</c> 调用 Batch-OSDeploy CLI：口令只经环境变量
/// <c>AOTO_GUI_SECRET</c> / <c>AOTO_GUI_NEW_SECRET</c> 注入，脚本正文与 cmdlog 均不含明文。
/// </summary>
public sealed class PowerShellInvoker
{
    private const string SecretVariable = "AOTO_GUI_SECRET";
    private const string NewSecretVariable = "AOTO_GUI_NEW_SECRET";

    private readonly string _cmdLogPath;
    private readonly string _tempRoot;
    private readonly string _powershellPath;

    /// <param name="cmdLogPath">命令日志路径；为空时写入 <c>%AppData%\AotoDevOpsGui\cmdlog.txt</c>（测试可注入）。</param>
    /// <param name="tempRoot">临时脚本根目录；为空时使用 <c>%TEMP%\AotoDevOpsGui</c>（测试可注入）。</param>
    /// <param name="powershellPath">PowerShell 可执行文件；为空时使用 <c>powershell.exe</c>。</param>
    public PowerShellInvoker(string? cmdLogPath = null, string? tempRoot = null, string? powershellPath = null)
    {
        _cmdLogPath = string.IsNullOrWhiteSpace(cmdLogPath)
            ? DefaultCmdLogPath
            : Path.GetFullPath(cmdLogPath);

        _tempRoot = string.IsNullOrWhiteSpace(tempRoot)
            ? Path.Combine(Path.GetTempPath(), "AotoDevOpsGui")
            : Path.GetFullPath(tempRoot);

        _powershellPath = string.IsNullOrWhiteSpace(powershellPath) ? "powershell.exe" : powershellPath;
    }

    /// <summary>默认命令日志：<c>%AppData%\AotoDevOpsGui\cmdlog.txt</c>。</summary>
    public static string DefaultCmdLogPath => Path.Combine(AppLogger.DirectoryPath, "cmdlog.txt");

    /// <summary>
    /// 执行一个 CLI 子命令。<paramref name="args"/> 是原始 token（尚未转义）。
    /// 退出码原样返回；仅当 <c>secret</c>/<c>newSecret</c> 非空时才注入对应口令参数。
    /// </summary>
    public async Task<ProcessResult> InvokeAsync(
        string cliPath,
        string command,
        IReadOnlyList<string> args,
        string? secret,
        string? newSecret,
        ProcessRunnerOptions? options,
        CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(cliPath))
        {
            throw new CliValidationException("CLI 路径不能为空。");
        }

        if (string.IsNullOrWhiteSpace(command))
        {
            throw new CliValidationException("CLI 子命令不能为空。");
        }

        ArgumentNullException.ThrowIfNull(args);

        var cliFullPath = Path.GetFullPath(cliPath);
        var cliDirectory = Path.GetDirectoryName(cliFullPath) ?? Environment.CurrentDirectory;

        var runDirectory = Path.Combine(_tempRoot, Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(runDirectory);
        var runnerPath = Path.Combine(runDirectory, "run.ps1");

        var callerOptions = options ?? new ProcessRunnerOptions();
        var mergedOptions = MergeOptions(callerOptions, cliDirectory, secret, newSecret);

        try
        {
            var script = BuildRunnerScript(cliFullPath, command, args, secret, newSecret);
            File.WriteAllText(runnerPath, script, new UTF8Encoding(encoderShouldEmitUTF8Identifier: true));
            if (OperatingSystem.IsWindows())
            {
                RestrictFileToCurrentUser(runnerPath);
            }

            WriteCommandLog(cliFullPath, command, args, secret, newSecret);

            var arguments = new[]
            {
                "-NoProfile",
                "-ExecutionPolicy",
                "Bypass",
                "-File",
                runnerPath,
            };

            var result = await ProcessRunner.RunAsync(_powershellPath, arguments, mergedOptions, ct).ConfigureAwait(false);

            // 命令日志补一行总耗时（仅展示：退出码/结果不受影响），文案与 ProcessRunner 一致
            WriteCommandLogLine(ProcessRunner.FormatDurationLine(
                result.Duration, result.ExitCode, result.TimedOut, result.Canceled));

            return result;
        }
        finally
        {
            TryDeleteDirectory(runDirectory);
        }
    }

    /// <summary>
    /// 生成临时 run.ps1 正文：口令只以 <c>$env:</c> 引用出现，绝不内联明文。
    /// </summary>
    internal static string BuildRunnerScript(
        string cliPath,
        string command,
        IReadOnlyList<string> args,
        string? secret,
        string? newSecret)
    {
        var invocation = new StringBuilder();
        invocation.Append(ArgsBuilder.Quote(cliPath));
        invocation.Append(" -Command ").Append(ArgsBuilder.Quote(command));

        var joinedArgs = ArgsBuilder.Join(args);
        if (joinedArgs.Length > 0)
        {
            invocation.Append(' ').Append(joinedArgs);
        }

        if (!string.IsNullOrEmpty(secret))
        {
            invocation.Append(" -Pass $env:").Append(SecretVariable);
        }

        if (!string.IsNullOrEmpty(newSecret))
        {
            invocation.Append(" -NewPass $env:").Append(NewSecretVariable);
        }

        var builder = new StringBuilder();
        builder.AppendLine("[Console]::OutputEncoding=[Text.Encoding]::UTF8;");
        builder.Append("& ").Append(invocation).AppendLine();
        builder.AppendLine("$code = $LASTEXITCODE");
        builder.AppendLine("if ($null -eq $code) { $code = 1 }");
        builder.AppendLine("exit $code");
        return builder.ToString();
    }

    private static ProcessRunnerOptions MergeOptions(
        ProcessRunnerOptions callerOptions,
        string cliDirectory,
        string? secret,
        string? newSecret)
    {
        var environment = new Dictionary<string, string?>();
        if (callerOptions.Environment is not null)
        {
            foreach (var pair in callerOptions.Environment)
            {
                environment[pair.Key] = pair.Value;
            }
        }

        if (string.IsNullOrEmpty(secret))
        {
            environment.Remove(SecretVariable);
        }
        else
        {
            environment[SecretVariable] = secret;
        }

        if (string.IsNullOrEmpty(newSecret))
        {
            environment.Remove(NewSecretVariable);
        }
        else
        {
            environment[NewSecretVariable] = newSecret;
        }

        return new ProcessRunnerOptions
        {
            WorkingDirectory = string.IsNullOrWhiteSpace(callerOptions.WorkingDirectory)
                ? cliDirectory
                : callerOptions.WorkingDirectory,
            Environment = environment,
            Timeout = callerOptions.Timeout,
            OnStdOut = line => SafeInvoke(callerOptions.OnStdOut, line),
            OnStdErr = line => SafeInvoke(callerOptions.OnStdErr, line),
        };
    }

    private static void SafeInvoke(Action<string>? callback, string line)
    {
        if (callback is null)
        {
            return;
        }

        // ProcessRunner 在线程池事件里直接调用回调；UI/测试回调异常不能终止读取循环。
        try
        {
            callback(line);
        }
        catch (Exception ex)
        {
            Debug.WriteLine($"PowerShellInvoker 输出回调异常已忽略: {ex.Message}");
        }
    }

    private void WriteCommandLog(
        string cliFullPath,
        string command,
        IReadOnlyList<string> args,
        string? secret,
        string? newSecret)
    {
        var builder = new StringBuilder();
        builder.Append(DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss"));
        builder.Append(" | ").Append(cliFullPath).Append(" -Command ").Append(command);

        foreach (var arg in args)
        {
            builder.Append(' ').Append(arg);
        }

        if (!string.IsNullOrEmpty(secret))
        {
            // 保留环境变量名，值只显示掩码。
            builder.Append(" -Pass $env:").Append(SecretVariable).Append("=***");
        }

        if (!string.IsNullOrEmpty(newSecret))
        {
            builder.Append(" -NewPass $env:").Append(NewSecretVariable).Append("=***");
        }

        var line = LogRedactor.Redact(builder.ToString());
        WriteCommandLogLine(line);
    }

    /// <summary>命令日志追加一行（写入前统一打码）；写失败不影响 CLI 执行，仅调试输出。</summary>
    private void WriteCommandLogLine(string line)
    {
        try
        {
            var directory = Path.GetDirectoryName(_cmdLogPath);
            if (!string.IsNullOrEmpty(directory))
            {
                Directory.CreateDirectory(directory);
            }

            File.AppendAllText(
                _cmdLogPath,
                LogRedactor.Redact(line) + Environment.NewLine,
                new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));
        }
        catch (Exception ex)
        {
            // 命令日志失败不能影响 CLI 执行，仅写调试输出。
            Debug.WriteLine($"PowerShellInvoker cmdlog 写入失败: {ex.Message}");
        }
    }

    [SupportedOSPlatform("windows")]
    private static void RestrictFileToCurrentUser(string path)
    {
        if (!OperatingSystem.IsWindows())
        {
            return;
        }

        try
        {
            var user = WindowsIdentity.GetCurrent().User;
            if (user is null)
            {
                return;
            }

            var file = new FileInfo(path);
            var security = file.GetAccessControl();
            security.SetAccessRuleProtection(isProtected: true, preserveInheritance: false);
            security.AddAccessRule(new FileSystemAccessRule(
                user,
                FileSystemRights.Read | FileSystemRights.Write,
                AccessControlType.Allow));
            file.SetAccessControl(security);
        }
        catch (Exception ex)
        {
            // ACL 加固失败不阻断执行：目录位于当前用户 %TEMP% 下，且脚本不含口令。
            Debug.WriteLine($"PowerShellInvoker 设置临时脚本 ACL 失败: {ex.Message}");
        }
    }

    private static void TryDeleteDirectory(string path)
    {
        try
        {
            if (Directory.Exists(path))
            {
                Directory.Delete(path, recursive: true);
            }
        }
        catch (Exception ex)
        {
            Debug.WriteLine($"PowerShellInvoker 删除临时目录失败: {ex.Message}");
        }
    }
}
