using System.ComponentModel;
using System.Diagnostics;
using System.Security.Principal;
using System.Text;

namespace ServerTools.Gui.Core;

/// <summary>
/// 本机 IP 配置的执行层（无 UI 依赖）：
/// <list type="bullet">
/// <item>判断当前进程是否管理员（<see cref="WindowsPrincipal"/>，绝不抛）；</item>
/// <item>已是管理员则直接运行提权 ps1；否则用 <c>runas</c> 启动新进程，UAC 取消单独提示；</item>
/// <item>读取脚本写出的结果 JSON 并解析；</item>
/// <item>成功后轮询回读网卡，确认目标 IP/前缀或 DHCP 状态真正生效；</item>
/// <item>所有异常均转为 <see cref="LocalIpApplyResult"/>，绝不向调用方抛出。</item>
/// </list>
/// </summary>
public static class LocalIpElevation
{
    private const int ErrorCancelled = 1223;
    private const int VerifyAttempts = 5;
    private const int VerifyIntervalMs = 300;
    private const int DiagnosticsTailLength = 2000;

    /// <summary>
    /// 提权脚本编码：UTF-8 带 BOM。Windows PowerShell 5.1 用 <c>-File</c> 执行无 BOM 脚本时
    /// 按系统 ANSI 代码页解析，中文网卡名会变乱码，导致 netsh 找不到接口。
    /// </summary>
    internal static readonly Encoding ScriptEncoding =
        new UTF8Encoding(encoderShouldEmitUTF8Identifier: true);

    /// <summary>以 UTF-8 BOM 写入提权脚本。</summary>
    internal static void WriteScript(string path, string script)
        => File.WriteAllText(path, script, ScriptEncoding);

    /// <summary>当前进程是否以管理员身份运行；任何异常（如受限环境取不到身份）都返回 false。</summary>
    public static bool IsAdministrator()
    {
        if (!OperatingSystem.IsWindows()) { return false; }

        try
        {
            using var identity = WindowsIdentity.GetCurrent();
            var principal = new WindowsPrincipal(identity);
            return principal.IsInRole(WindowsBuiltInRole.Administrator);
        }
        catch
        {
            return false;
        }
    }

    /// <summary>构造提权启动参数：<c>runas</c> + <c>UseShellExecute</c>，脚本路径加引号以支持空格。</summary>
    internal static ProcessStartInfo BuildElevatedStartInfo(string scriptPath)
        => new()
        {
            FileName = "powershell.exe",
            Arguments = "-NoProfile -ExecutionPolicy Bypass -File \"" + scriptPath + "\"",
            UseShellExecute = true,
            Verb = "runas",
            CreateNoWindow = true,
            WindowStyle = ProcessWindowStyle.Hidden,
        };

    /// <summary>
    /// 应用本机 IP 配置（阻塞）：校验 → 写临时 ps1 → 提权/直接执行 → 解析结果 → 回读校验 → 清理临时目录。
    /// 校验不通过时不启动任何进程。
    /// </summary>
    public static LocalIpApplyResult Apply(LocalIpRequest request)
    {
        var error = LocalIpConfig.Validate(request);
        if (error != null) { return new LocalIpApplyResult(false, error, Array.Empty<string>()); }

        string? tempDir = null;
        try
        {
            tempDir = Path.Combine(Path.GetTempPath(), "H3CConfigGui", "local-ip-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(tempDir);
            var scriptPath = Path.Combine(tempDir, "apply.ps1");
            var resultPath = Path.Combine(tempDir, "result.json");

            WriteScript(scriptPath, LocalIpConfig.BuildElevationScript(request, resultPath));

            var stdOut = "";
            var stdErr = "";
            int exitCode;
            if (IsAdministrator())
            {
                exitCode = RunDirect(scriptPath, out stdOut, out stdErr);
            }
            else
            {
                try
                {
                    var info = BuildElevatedStartInfo(scriptPath);
                    var process = Process.Start(info);
                    process?.WaitForExit();
                    exitCode = process?.ExitCode ?? 0;
                }
                catch (Win32Exception ex) when (ex.NativeErrorCode == ErrorCancelled)
                {
                    return new LocalIpApplyResult(false, "已取消管理员授权，未做任何修改", Array.Empty<string>());
                }
                catch (Win32Exception ex)
                {
                    return new LocalIpApplyResult(
                        false, $"启动管理员进程失败（错误码 {ex.NativeErrorCode}）：{ex.Message}", Array.Empty<string>());
                }
            }

            var json = File.Exists(resultPath) ? File.ReadAllText(resultPath, Encoding.UTF8) : null;
            var result = LocalIpConfig.ParseElevationResult(json, exitCode);
            if (!result.Success)
            {
                return new LocalIpApplyResult(false, result.Message, WithDiagnostics(result.Outputs, stdOut, stdErr));
            }

            if (!VerifyApplied(request))
            {
                return new LocalIpApplyResult(
                    false, "命令已执行但回读校验未通过", WithDiagnostics(result.Outputs, stdOut, stdErr));
            }

            return new LocalIpApplyResult(true, "已应用并校验通过", result.Outputs);
        }
        catch (Exception ex)
        {
            return new LocalIpApplyResult(false, "应用本机 IP 配置时发生异常：" + ex.Message, Array.Empty<string>());
        }
        finally
        {
            if (tempDir != null)
            {
                try { Directory.Delete(tempDir, true); }
                catch { /* 清理失败不阻断结果返回 */ }
            }
        }
    }

    /// <summary>已是管理员：同参数直接启动 powershell.exe 并重定向输出（便于诊断）。</summary>
    private static int RunDirect(string scriptPath, out string stdOut, out string stdErr)
    {
        var info = new ProcessStartInfo
        {
            FileName = "powershell.exe",
            Arguments = "-NoProfile -ExecutionPolicy Bypass -File \"" + scriptPath + "\"",
            UseShellExecute = false,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            CreateNoWindow = true,
        };

        using var process = Process.Start(info)
            ?? throw new InvalidOperationException("无法启动 PowerShell 进程");
        var outTask = process.StandardOutput.ReadToEndAsync();
        var errTask = process.StandardError.ReadToEndAsync();
        process.WaitForExit();
        stdOut = outTask.GetAwaiter().GetResult();
        stdErr = errTask.GetAwaiter().GetResult();
        return process.ExitCode;
    }

    /// <summary>执行后回读网卡：最多 5 次、间隔 300ms，匹配请求即视为生效。</summary>
    private static bool VerifyApplied(LocalIpRequest request)
    {
        for (var attempt = 0; attempt < VerifyAttempts; attempt++)
        {
            var adapter = LocalIpConfig.FindAdapter(LocalIpConfig.ReadAdapters(), request.AdapterId);
            if (adapter != null && LocalIpConfig.MatchesRequest(adapter, request)) { return true; }
            if (attempt < VerifyAttempts - 1) { Thread.Sleep(VerifyIntervalMs); }
        }
        return false;
    }

    /// <summary>失败时把 stdout/stderr 尾部附加到输出，便于定位；每段限长避免结果过大。</summary>
    private static IReadOnlyList<string> WithDiagnostics(
        IReadOnlyList<string> outputs, string stdOut, string stdErr)
    {
        var list = outputs.ToList();
        AddTail(list, "[stdout] ", stdOut);
        AddTail(list, "[stderr] ", stdErr);
        return list;
    }

    private static void AddTail(List<string> list, string prefix, string text)
    {
        if (string.IsNullOrWhiteSpace(text)) { return; }
        var trimmed = text.Trim();
        if (trimmed.Length > DiagnosticsTailLength) { trimmed = trimmed[^DiagnosticsTailLength..]; }
        list.Add(prefix + trimmed);
    }
}
