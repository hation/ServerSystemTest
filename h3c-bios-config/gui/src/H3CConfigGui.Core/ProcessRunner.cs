using System.Diagnostics;
using System.Text;

namespace H3CConfigGui.Core;

/// <summary>
/// PowerShell 子进程执行器：GUI 壳与 ps1 脚本之间的统一接口。
/// 约定：
///   1. ps1 侧自行设置 <c>[Console]::OutputEncoding=UTF8</c>（见 <see cref="BuildStartInfo"/> 内联命令）；
///   2. 输出逐行回调（在后台线程触发，UI 侧必须 Dispatcher 调度）；
///   3. 退出回调携带退出码——<b>0 = 正常走完 ≠ 全部通过</b>，结论以结果文件为准。
/// 编码：<see cref="System.Diagnostics.ProcessStartInfo.StandardOutputEncoding"/> 与
/// <see cref="System.Diagnostics.ProcessStartInfo.StandardErrorEncoding"/> 双侧 UTF-8，中文日志不乱码。
/// </summary>
public static class ProcessRunner
{
    /// <summary>启动 powershell.exe 执行指定 ps1 脚本。
    /// <paramref name="arguments"/> 应已由 <see cref="ArgsBuilder.JoinArgs"/> 装配（ps1 安全转义）。</summary>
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
}
