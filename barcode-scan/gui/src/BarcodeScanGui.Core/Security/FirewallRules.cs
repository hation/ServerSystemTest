using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text;

namespace BarcodeScanGui.Core.Security;

/// <summary>netsh 单次执行结果（退出码非 0 视为失败，输出用于界面提示）。</summary>
public sealed record NetshResult(int ExitCode, string Output)
{
    public bool Success => ExitCode == 0;
}

/// <summary>netsh 执行器（可注入：单元测试只用假实现，绝不真的改防火墙）。</summary>
public interface INetshRunner
{
    NetshResult Run(string arguments);
}

/// <summary>防火墙规则操作结果；失败时程序照常运行，只把信息交给界面提示。</summary>
public sealed record FirewallRuleResult(bool Success, bool Changed, string Message);

/// <summary>
/// Windows 防火墙放行规则（<c>netsh advfirewall</c>）：规则名固定 <c>BarcodeScan-&lt;端口&gt;</c>，可幂等重复执行；
/// 全静默执行（不弹窗、不阻塞界面线程之外的等待）。
/// <para>命令拼装与结果解析都是纯函数，xUnit 只测这部分。</para>
/// </summary>
public static class FirewallRules
{
    public const string RuleNamePrefix = "BarcodeScan-";
    public const int MinimumPort = 1;
    public const int MaximumPort = 65535;
    public const int ProcessTimeoutMilliseconds = 5000;

    private const string MissingRuleMarker = "No rules match the specified criteria";

    public static string RuleName(int port) =>
        string.Format(CultureInfo.InvariantCulture, "{0}{1}", RuleNamePrefix, port);

    public static string BuildShowArguments(int port) => string.Format(
        CultureInfo.InvariantCulture,
        "advfirewall firewall show rule name=\"{0}\"",
        RuleName(port));

    public static string BuildAddArguments(int port) => string.Format(
        CultureInfo.InvariantCulture,
        "advfirewall firewall add rule name=\"{0}\" dir=in action=allow protocol=TCP localport={1} profile=any enable=yes",
        RuleName(port),
        port);

    public static string BuildDeleteArguments(int port) => string.Format(
        CultureInfo.InvariantCulture,
        "advfirewall firewall delete rule name=\"{0}\"",
        RuleName(port));

    /// <summary>解析 <c>show rule</c> 的结果：退出码 0 且输出不是“无匹配规则”即视为存在。</summary>
    public static bool ParseExists(int exitCode, string? output)
    {
        if (exitCode != 0)
        {
            return false;
        }

        return output is null || !output.Contains(MissingRuleMarker, StringComparison.OrdinalIgnoreCase);
    }

    public static bool IsValidPort(int port) => port is >= MinimumPort and <= MaximumPort;

    /// <summary>幂等添加本端口入站放行规则；已存在则直接返回成功（不改动规则）。</summary>
    public static FirewallRuleResult EnsureInboundRule(int port) => EnsureInboundRule(port, ProcessNetshRunner.Instance);

    /// <inheritdoc cref="EnsureInboundRule(int)"/>
    public static FirewallRuleResult EnsureInboundRule(int port, INetshRunner runner)
    {
        ArgumentNullException.ThrowIfNull(runner);

        if (!IsValidPort(port))
        {
            return new FirewallRuleResult(false, false, "端口无效，未处理防火墙规则：" + port.ToString(CultureInfo.InvariantCulture));
        }

        if (Exists(port, runner))
        {
            return new FirewallRuleResult(true, false, "防火墙已放行端口 " + port.ToString(CultureInfo.InvariantCulture) + "。");
        }

        var result = runner.Run(BuildAddArguments(port));
        return result.Success
            ? new FirewallRuleResult(
                true,
                true,
                string.Format(CultureInfo.InvariantCulture, "已放行端口 {0}（规则 {1}）。", port, RuleName(port)))
            : new FirewallRuleResult(
                false,
                false,
                string.Format(
                    CultureInfo.InvariantCulture,
                    "添加防火墙规则失败（退出码 {0}）：{1}",
                    result.ExitCode,
                    FirstLine(result.Output)));
    }

    /// <summary>移除本端口规则（界面关闭开关时调用）；规则不存在视为成功。</summary>
    public static FirewallRuleResult RemoveRule(int port) => RemoveRule(port, ProcessNetshRunner.Instance);

    /// <inheritdoc cref="RemoveRule(int)"/>
    public static FirewallRuleResult RemoveRule(int port, INetshRunner runner)
    {
        ArgumentNullException.ThrowIfNull(runner);

        if (!IsValidPort(port))
        {
            return new FirewallRuleResult(false, false, "端口无效，未处理防火墙规则：" + port.ToString(CultureInfo.InvariantCulture));
        }

        if (!Exists(port, runner))
        {
            return new FirewallRuleResult(true, false, "防火墙规则不存在，无需移除。");
        }

        var result = runner.Run(BuildDeleteArguments(port));
        return result.Success
            ? new FirewallRuleResult(true, true, "已移除防火墙规则 " + RuleName(port) + "。")
            : new FirewallRuleResult(
                false,
                false,
                string.Format(
                    CultureInfo.InvariantCulture,
                    "移除防火墙规则失败（退出码 {0}）：{1}",
                    result.ExitCode,
                    FirstLine(result.Output)));
    }

    public static bool Exists(int port) => Exists(port, ProcessNetshRunner.Instance);

    /// <inheritdoc cref="Exists(int)"/>
    public static bool Exists(int port, INetshRunner runner)
    {
        ArgumentNullException.ThrowIfNull(runner);

        if (!IsValidPort(port))
        {
            return false;
        }

        var result = runner.Run(BuildShowArguments(port));
        return ParseExists(result.ExitCode, result.Output);
    }

    private static string FirstLine(string? output)
    {
        if (string.IsNullOrWhiteSpace(output))
        {
            return "没有输出";
        }

        var trimmed = output.Trim();
        var newline = trimmed.IndexOfAny(new[] { '\r', '\n' });
        return newline < 0 ? trimmed : trimmed[..newline];
    }
}

/// <summary>
/// 真实 netsh 执行器：<c>%SystemRoot%\System32\netsh.exe</c>，隐藏窗口、重定向输出、5 秒超时；
/// 任何异常都转成失败结果，不向外抛。管理员权限由应用 manifest 保证。
/// </summary>
public sealed class ProcessNetshRunner : INetshRunner
{
    public static ProcessNetshRunner Instance { get; } = new();

    public NetshResult Run(string arguments)
    {
        try
        {
            var netshPath = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.System),
                "netsh.exe");

            var startInfo = new ProcessStartInfo(netshPath, arguments)
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                WindowStyle = ProcessWindowStyle.Hidden,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                StandardOutputEncoding = Encoding.UTF8,
                StandardErrorEncoding = Encoding.UTF8,
            };

            using var process = Process.Start(startInfo);
            if (process is null)
            {
                return new NetshResult(-1, "netsh 启动失败");
            }

            var standardOutput = process.StandardOutput.ReadToEndAsync();
            var standardError = process.StandardError.ReadToEndAsync();

            if (!process.WaitForExit(FirewallRules.ProcessTimeoutMilliseconds))
            {
                try
                {
                    process.Kill(entireProcessTree: true);
                }
                catch (Exception)
                {
                    // 杀进程失败不影响返回超时结果。
                }

                return new NetshResult(-1, "netsh 执行超时");
            }

            var output = standardOutput.GetAwaiter().GetResult() + standardError.GetAwaiter().GetResult();
            return new NetshResult(process.ExitCode, output.Trim());
        }
        catch (Exception ex)
        {
            return new NetshResult(-1, ex.Message);
        }
    }
}
