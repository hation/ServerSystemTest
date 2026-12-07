using System.Diagnostics;

namespace GuiTemplate.Core;

/// <summary>
/// PowerShell 子进程执行器：GUI 壳与 ps1 脚本之间的统一接口。
/// 约定：
///   1. ps1 侧自行设置 <c>[Console]::OutputEncoding=UTF8</c>（见 ProcessRunner 内联命令），GUI 中文不乱码；
///   2. 输出逐行回调（在后台线程触发，UI 侧必须 Dispatcher 调度）；
///   3. 退出回调携带退出码——<b>0 = 正常走完 ≠ 全部通过</b>，结论以结果文件为准。
/// </summary>
public static class ProcessRunner
{
    /// <summary>启动 powershell.exe 执行指定 ps1 脚本。
    /// <paramref name="arguments"/> 应已由 <see cref="ArgsBuilder.JoinArgs"/> 装配（ps1 安全转义）。</summary>
    public static Process StartPs1(string scriptPath, string arguments,
        Action<string>? onOutput = null, Action<int>? onExit = null)
    {
        // 脚本路径单引号包裹并翻倍转义；命令前缀设 UTF8 输出编码
        var cmd = $"[Console]::OutputEncoding=[Text.Encoding]::UTF8; & '{scriptPath.Replace("'", "''")}' {arguments}";
        var psi = new ProcessStartInfo("powershell.exe")
        {
            UseShellExecute = false,          // 必须：才能重定向输出
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            CreateNoWindow = true,            // 不弹黑色控制台
            Arguments = $"-NoProfile -ExecutionPolicy Bypass -Command \"{cmd}\"",
        };
        var proc = Process.Start(psi) ?? throw new InvalidOperationException("无法启动 powershell.exe");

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
}
