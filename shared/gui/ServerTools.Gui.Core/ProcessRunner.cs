using System.Diagnostics;
using System.Security.AccessControl;
using System.Security.Principal;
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

        var result = new ProcessResult
        {
            ExitCode = exitCode,
            StdOut = stdout.ToString(),
            StdErr = stderr.ToString(),
            TimedOut = timedOut,
            Canceled = canceled,
            Duration = stopwatch.Elapsed,
        };

        // 结束时经既有输出回调补一行人类可读耗时（仅展示：不进 StdOut、不参与退出码/超时判定）
        EmitDurationLine(options.OnStdOut, result.Duration, result.ExitCode, result.TimedOut, result.Canceled);
        return result;
    }

    /// <summary>耗时行文案（日志面板展示用）：正常结束 <c>耗时 1234ms（exit=0）</c>；
    /// 超时 <c>耗时 30500ms（已超时终止）</c>；取消 <c>耗时 800ms（已取消）</c>。</summary>
    public static string FormatDurationLine(TimeSpan duration, int exitCode, bool timedOut, bool canceled)
    {
        var suffix = timedOut ? "已超时终止" : canceled ? "已取消" : "exit=" + exitCode;
        return $"耗时 {(long)duration.TotalMilliseconds}ms（{suffix}）";
    }

    /// <summary>把耗时行投给输出回调；回调自身异常不得改变执行结果（调用方回调可能就是 UI 线程入口）。</summary>
    private static void EmitDurationLine(
        Action<string>? onOutput, TimeSpan duration, int exitCode, bool timedOut, bool canceled)
    {
        if (onOutput is null) { return; }
        try
        {
            onOutput(FormatDurationLine(duration, exitCode, timedOut, canceled));
        }
        catch
        {
            // 展示回调异常忽略：耗时行属于附加信息，不能影响进程执行结果返回
        }
    }

    /// <summary>启动 powershell.exe 执行指定 ps1 脚本（回调式，不等待退出）。
    /// <paramref name="arguments"/> 应已由各工具 ArgsBuilder.JoinArgs 装配（ps1 安全转义）。
    /// 默认写临时 run.ps1 后以 <c>-File</c> 启动（参数经子进程环境变量 <c>H3C_PS_ARGS</c> 传入，不落盘），
    /// 进程退出时先删临时目录、再经 <paramref name="onOutput"/> 补一行总耗时，最后回调 <paramref name="onExit"/>
    /// （保证日志面板里耗时行在退出码之前）。</summary>
    public static Process StartPs1(string scriptPath, string arguments,
        Action<string>? onOutput = null, Action<int>? onExit = null)
    {
        var stopwatch = Stopwatch.StartNew();
        var psi = BuildStartInfo(scriptPath, arguments, out var tempDirectory);

        Process proc;
        try
        {
            proc = Process.Start(psi) ?? throw new InvalidOperationException("无法启动 powershell.exe");
        }
        catch
        {
            // 启动失败时没有进程退出事件可用，临时 run.ps1 必须在这里清掉
            TryDeleteTempDirectory(tempDirectory);
            throw;
        }

        proc.OutputDataReceived += (_, e) => { if (e.Data != null) onOutput?.Invoke(e.Data); };
        proc.ErrorDataReceived += (_, e) => { if (e.Data != null) onOutput?.Invoke("[ERR] " + e.Data); };
        proc.BeginOutputReadLine();
        proc.BeginErrorReadLine();

        // 无条件订阅退出事件：临时 run.ps1 目录必须跟进程同生命周期结束，
        // 不能只在调用方带了回调时才订阅（否则 -File 模式下临时目录会一直残留）。
        // 顺序也不能颠倒：必须「先挂 Exited、再 EnableRaisingEvents」。若先开事件再订阅，
        // 进程恰好在这两句之间退出时事件已经触发、新订阅者收不到，onExit 永不回调且临时目录不清理。
        proc.Exited += (_, _) =>
        {
            // 顺序固定：先清临时脚本 → 再打耗时行 → 最后回调退出码（耗时行仍在退出码之前）
            TryDeleteTempDirectory(tempDirectory);
            var exitCode = SafeExitCode(proc);
            // 正常结束 / 被 Stop（Kill 进程树）都走这条路径：耗时照打，退出码原样展示
            EmitDurationLine(onOutput, stopwatch.Elapsed, exitCode, timedOut: false, canceled: false);
            onExit?.Invoke(exitCode);
        };
        proc.EnableRaisingEvents = true;
        return proc;
    }

    /// <summary>取退出码；进程尚未退出或句柄已释放时回退 -1（与 <see cref="RunAsync"/> 一致）。</summary>
    private static int SafeExitCode(Process process)
    {
        try
        {
            return process.ExitCode;
        }
        catch (InvalidOperationException)
        {
            return -1;
        }
    }

    /// <summary>powershell.exe 启动开关（顺序固定）：去启动横幅、跳过用户 profile、禁止交互提示，再放行脚本执行。
    /// <c>-NonInteractive</c> 只保证<b>不阻塞等待 stdin</b>：脚本内 Read-Host/Get-Credential/ShouldContinue 会立即报错返回，
    /// 但 PS 5.1 里这是<b>非终止性错误</b>，脚本仍会继续往下执行（不会中止），
    /// 所以「不进交互分支」仍要靠各工具恒传的 <c>-Yes</c> 门控；本开关只负责「不挂死」。
    /// （实测：<c>Read-Host</c> 报错后脚本继续，宿主按 0 退出。）
    /// <para>这是 <c>-Command</c>（内联，回退路径）版本；默认路径见 <see cref="Ps1FileSwitches"/>。</para></summary>
    internal const string Ps1Switches = "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command";

    /// <summary>默认路径的启动开关：与 <see cref="Ps1Switches"/> 相同，仅末位换成 <c>-File</c>（执行临时 run.ps1）。</summary>
    internal const string Ps1FileSwitches = "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File";

    /// <summary>启动方式开关：值为 <c>command</c>（忽略大小写与首尾空白）时回退内联 <c>-Command</c>，保留一个发布周期。</summary>
    internal const string StartModeVariable = "H3C_PS_START";

    /// <summary>参数传递变量：run.ps1 正文不含参数串（参数串可能含 <c>-Pass</c>），改由子进程环境变量夹带。</summary>
    internal const string ArgsVariable = "H3C_PS_ARGS";

    /// <summary>临时 run.ps1 的根目录名（位于 <see cref="Path.GetTempPath"/> 下）。</summary>
    internal const string TempDirectoryName = "ServerToolsGuiPs1";

    /// <summary>陈旧残留清扫的年龄阈值：早于该时长的兄弟目录才删（避免误删并发实例正在用的目录）。</summary>
    private static readonly TimeSpan StaleDirectoryAge = TimeSpan.FromHours(24);

    /// <summary>进程内一次性标志：陈旧残留清扫只在首次构造临时脚本时做一遍。</summary>
    private static int _staleSweepDone;

    /// <summary>是否回退到内联 <c>-Command</c>：<c>H3C_PS_START=command</c>（忽略大小写与首尾空白）。</summary>
    internal static bool UseCommandFallback()
        => string.Equals(
            Environment.GetEnvironmentVariable(StartModeVariable)?.Trim(),
            "command",
            StringComparison.OrdinalIgnoreCase);

    /// <summary>
    /// 构造 <see cref="ProcessStartInfo"/>（独立出来供单测断言编码/重定向，StartPs1 与测试共用同一构造逻辑）。
    /// 默认写临时 run.ps1 后走 <c>-File</c>；<c>H3C_PS_START=command</c> 时回退到内联 <c>-Command</c>。
    /// <para><paramref name="tempDirectory"/>：默认路径回传临时目录（由调用方在进程结束后
    /// <see cref="TryDeleteTempDirectory"/>）；回退路径为 <c>null</c>。</para>
    /// </summary>
    internal static ProcessStartInfo BuildStartInfo(string scriptPath, string arguments, out string? tempDirectory)
    {
        if (UseCommandFallback())
        {
            // 回退路径：与改造前的内联 -Command 完全一致（Ps1Switches 未随 T4.5 改动，
            // 其中 -NoLogo/-NonInteractive 是防启动横幅/防挂死的既有修复，见 Ps1Switches 上方注释）；
            // 脚本路径单引号包裹并翻倍转义，参数串内联。
            tempDirectory = null;
            var cmd = $"[Console]::OutputEncoding=[Text.Encoding]::UTF8; & '{scriptPath.Replace("'", "''")}' {arguments}";
            return CreateStartInfo($"{Ps1Switches} \"{cmd}\"");
        }

        var root = Path.Combine(Path.GetTempPath(), TempDirectoryName);
        // 首次调用先清扫陈旧残留：GUI 崩溃/被强杀时进程内的 Exited 清理跑不到，目录会永久留在 %TEMP%。
        // 只删最后写入时间早于 24 小时的兄弟目录——年龄阈值避免误删并发实例正在使用的目录。
        TrySweepStaleDirectories(root);

        var directory = Path.Combine(root, Guid.NewGuid().ToString("N"));
        try
        {
            Directory.CreateDirectory(directory);
            var runnerPath = Path.Combine(directory, "run.ps1");

            // UTF-8 with BOM：PowerShell 5.1 对无 BOM 脚本按 ANSI 解析，正文里的中文会乱码
            File.WriteAllText(runnerPath, BuildRunnerScript(scriptPath), new UTF8Encoding(encoderShouldEmitUTF8Identifier: true));
            RestrictFileToCurrentUser(runnerPath);

            var psi = BuildFileStartInfo(runnerPath);
            // 参数只经环境变量传给子进程：run.ps1 正文因此不含参数串，-Pass 不会明文落盘。
            // 注意环境块与命令行同受 CreateProcess 的 32767 字符上限约束，这里解决的是
            // 「引号转义 + 明文上命令行」的问题，不是「无限长度」。
            // 空参数串照常写入（run.ps1 侧另有 null → '' 兜底，两条路径等价）。
            psi.Environment[ArgsVariable] = arguments;
            tempDirectory = directory;
            return psi;
        }
        catch
        {
            // 建目录 / 写脚本 / 收紧 ACL 任一步失败（磁盘满、杀软锁文件等）：目录已建但不可用，
            // 先清掉再原样抛，避免 %TEMP% 静默堆积空目录。
            TryDeleteTempDirectory(directory);
            throw;
        }
    }

    /// <summary>构造 <c>-File run.ps1</c> 的启动信息；除 <c>Arguments</c> 外各字段与回退路径一致。</summary>
    internal static ProcessStartInfo BuildFileStartInfo(string runnerPath)
        => CreateStartInfo($"{Ps1FileSwitches} \"{runnerPath}\"");

    /// <summary>
    /// 生成临时 run.ps1 正文：<b>只含脚本路径、不含参数串</b>。
    /// 参数在运行时从 <c>$env:H3C_PS_ARGS</c> 取出并回放——所有 StartPs1 调用点的参数串都可能带 <c>-Pass</c>，
    /// 写进临时脚本等于口令明文落盘。参数串由各工具 ArgsBuilder 单引号转义后生成，这里用
    /// <c>Invoke-Expression</c> 回放，与原先 <c>-Command</c> 内联走同一条 PowerShell 解析路径。
    /// </summary>
    internal static string BuildRunnerScript(string scriptPath)
    {
        var builder = new StringBuilder();
        builder.AppendLine("[Console]::OutputEncoding=[Text.Encoding]::UTF8;");
        // 参数走环境变量；未设置时按空串处理
        builder.AppendLine("$psArgs = $env:" + ArgsVariable);
        builder.AppendLine("if ($null -eq $psArgs) { $psArgs = '' }");
        // 用后即清（在 Invoke-Expression 之前）：参数串可能含 -Pass，不能让子进程环境继续继承给脚本派生的进程
        builder.AppendLine("Remove-Item Env:" + ArgsVariable + " -ErrorAction SilentlyContinue");
        // 路径放在单引号字面量里（内部单引号翻倍），避免路径中的 $ 被插值；回放前再翻倍一次保证 Invoke-Expression 解析正确
        builder.AppendLine("$target = '" + scriptPath.Replace("'", "''") + "'");
        builder.AppendLine("$quotedTarget = \"'\" + $target.Replace(\"'\", \"''\") + \"'\"");
        builder.AppendLine("Invoke-Expression ('& ' + $quotedTarget + ' ' + $psArgs)");
        // 与被调脚本的退出码保持一致；脚本未设置时按 0
        builder.AppendLine("$code = $LASTEXITCODE");
        builder.AppendLine("if ($null -eq $code) { $code = 0 }");
        builder.AppendLine("exit $code");
        return builder.ToString();
    }

    /// <summary>递归删除临时 run.ps1 目录：幂等，异常全部吞掉（清理失败绝不影响动作结果）。</summary>
    internal static void TryDeleteTempDirectory(string? directory)
    {
        if (string.IsNullOrWhiteSpace(directory))
        {
            return;
        }

        try
        {
            if (Directory.Exists(directory))
            {
                Directory.Delete(directory, recursive: true);
            }
        }
        catch (Exception ex)
        {
            Debug.WriteLine($"ProcessRunner 删除临时脚本目录失败: {ex.Message}");
        }
    }

    /// <summary>
    /// 首次调用时 best-effort 清扫 <paramref name="root"/> 下的陈旧残留目录（GUI 崩溃/被强杀时的兜底）。
    /// 只删最后写入时间早于 24 小时的兄弟目录，异常全吞、只写调试输出——清扫失败绝不影响本次执行。
    /// </summary>
    private static void TrySweepStaleDirectories(string root)
    {
        // 每个进程只扫一次；并发进来的一方拿到旧值 1 就直接返回
        if (Interlocked.Exchange(ref _staleSweepDone, 1) == 1)
        {
            return;
        }

        try
        {
            if (!Directory.Exists(root))
            {
                return;
            }

            var threshold = DateTime.UtcNow - StaleDirectoryAge;
            foreach (var directory in Directory.GetDirectories(root))
            {
                try
                {
                    if (new DirectoryInfo(directory).LastWriteTimeUtc < threshold)
                    {
                        Directory.Delete(directory, recursive: true);
                    }
                }
                catch (Exception ex)
                {
                    Debug.WriteLine($"ProcessRunner 清扫陈旧临时脚本目录失败: {ex.Message}");
                }
            }
        }
        catch (Exception ex)
        {
            Debug.WriteLine($"ProcessRunner 枚举临时脚本根目录失败: {ex.Message}");
        }
    }

    /// <summary>临时脚本 ACL 收紧到当前用户（best-effort：失败只写调试输出，不阻断执行）。</summary>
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
                // Modify 含 Delete：退出后的递归删除需要它，否则脚本文件会先留下无法清理
                FileSystemRights.Modify,
                AccessControlType.Allow));
            file.SetAccessControl(security);
        }
        catch (Exception ex)
        {
            // 目录本身位于当前用户 %TEMP% 下，且脚本正文不含任何口令，加固失败不影响执行
            Debug.WriteLine($"ProcessRunner 设置临时脚本 ACL 失败: {ex.Message}");
        }
    }

    /// <summary>两种启动方式共用的字段构造（工作目录 / 重定向 / 无窗口 / 双侧 UTF-8）。</summary>
    private static ProcessStartInfo CreateStartInfo(string arguments)
    {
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
            Arguments = arguments,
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
