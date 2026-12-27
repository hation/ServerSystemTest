using System.Globalization;

namespace AotoDevOpsGui.Core.Cli;

/// <summary>
/// 按 CLI 公开契约（Batch-OSDeploy.ps1）组装 7 个子命令的参数列表。
/// 返回值是原始 token（开关名 + 值），由 <see cref="ArgsBuilder"/> 负责 PowerShell 转义；
/// 口令永远不进入这里，统一由 <see cref="PowerShellInvoker"/> 通过环境变量注入。
/// </summary>
public sealed class CliArgBuilder
{
    private const int MinInstallTimeoutSeconds = 60;

    public IReadOnlyList<string> BuildDiscover(
        string user,
        IEnumerable<string>? brands,
        string? subnets = null,
        string? ports = null,
        int? timeoutSec = null)
    {
        if (string.IsNullOrWhiteSpace(user))
        {
            throw new CliValidationException("-User 不能为空。");
        }

        var args = new List<string> { "-User", user };

        if (!string.IsNullOrWhiteSpace(subnets))
        {
            args.Add("-Subnets");
            args.Add(subnets.Trim());
        }

        if (!string.IsNullOrWhiteSpace(ports))
        {
            args.Add("-Ports");
            args.Add(ports.Trim());
        }

        if (timeoutSec.HasValue)
        {
            args.Add("-TimeoutSec");
            args.Add(timeoutSec.Value.ToString(CultureInfo.InvariantCulture));
        }

        var brandValue = string.Join(
            ",",
            (brands ?? Array.Empty<string>())
                .Where(brand => !string.IsNullOrWhiteSpace(brand))
                .Select(brand => brand.Trim()));

        if (brandValue.Length > 0)
        {
            args.Add("-Brands");
            args.Add(brandValue);
        }

        args.Add("-Json");
        return args;
    }

    public IReadOnlyList<string> BuildPrepare(
        string os,
        string iso,
        string hostsCsv,
        string outputDir,
        string? profile,
        string? credentialsFile,
        string? template = null)
    {
        if (string.IsNullOrWhiteSpace(os))
        {
            throw new CliValidationException("-Os 不能为空。");
        }

        var args = new List<string>
        {
            "-Os", os,
            "-Iso", RequireAbsolutePath(iso, "-Iso"),
            "-Hosts", RequireAbsolutePath(hostsCsv, "-Hosts"),
            "-OutputDir", RequireAbsolutePath(outputDir, "-OutputDir"),
        };

        if (!string.IsNullOrWhiteSpace(profile))
        {
            args.Add("-Profile");
            args.Add(Path.GetFullPath(profile));
        }

        if (!string.IsNullOrWhiteSpace(credentialsFile))
        {
            args.Add("-CredentialsFile");
            args.Add(Path.GetFullPath(credentialsFile));
        }

        if (!string.IsNullOrWhiteSpace(template))
        {
            // 模板支持 id 或路径，不强制 GetFullPath（CLI 侧解析）。
            args.Add("-Template");
            args.Add(template.Trim());
        }

        args.Add("-Json");
        return args;
    }

    public IReadOnlyList<string> BuildInstall(
        string plan,
        int concurrency,
        int timeoutSec,
        bool yes,
        bool onlyFailed,
        bool stopOnError,
        string? nfsHostExe = null)
    {
        var args = BuildInstallCore(plan, concurrency, timeoutSec, yes, stopOnError, nfsHostExe);
        if (onlyFailed)
        {
            args.Insert(args.Count - 1, "-OnlyFailed");
        }

        return args;
    }

    public IReadOnlyList<string> BuildStatus(string plan)
        => new List<string> { "-Plan", RequireAbsolutePath(plan, "-Plan"), "-Json" };

    public IReadOnlyList<string> BuildRetry(
        string plan,
        int concurrency,
        int timeoutSec,
        bool yes,
        bool stopOnError,
        string? nfsHostExe = null)
    {
        // retry 永远只处理失败主机：强制携带 -OnlyFailed。
        var args = BuildInstallCore(plan, concurrency, timeoutSec, yes, stopOnError, nfsHostExe);
        args.Insert(args.Count - 1, "-OnlyFailed");
        return args;
    }

    public IReadOnlyList<string> BuildCleanup(string plan, bool yes)
    {
        var args = new List<string> { "-Plan", RequireAbsolutePath(plan, "-Plan") };

        if (yes)
        {
            args.Add("-Yes");
        }

        args.Add("-Json");
        return args;
    }

    public IReadOnlyList<string> BuildBmcAccount(string plan, string action, string user, string role, bool yes)
    {
        if (!yes)
        {
            throw new CliValidationException("bmc-account 属于破坏性动作，必须显式确认（yes: true）。");
        }

        if (string.IsNullOrWhiteSpace(action))
        {
            throw new CliValidationException("-Action 不能为空。");
        }

        if (string.IsNullOrWhiteSpace(user))
        {
            throw new CliValidationException("-User 不能为空。");
        }

        var args = new List<string>
        {
            "-Plan", RequireAbsolutePath(plan, "-Plan"),
            "-Action", action,
            "-User", user,
            "-Role", string.IsNullOrWhiteSpace(role) ? "Administrator" : role,
            "-Yes",
            "-Json",
        };

        return args;
    }

    public IReadOnlyList<string> BuildBiosApply(string user, string plan, string configPath, string? outputDir = null)
    {
        var args = new List<string> { "-Plan", RequireRootedPath(plan, "-Plan") };

        if (string.IsNullOrWhiteSpace(user))
        {
            throw new CliValidationException("-User 不能为空。");
        }

        args.Add("-User");
        args.Add(user);
        args.Add("-ConfigPath");
        args.Add(RequireRootedPath(configPath, "-ConfigPath"));

        AddOptionalOutputDir(args, outputDir);
        args.Add("-Json");
        return args;
    }

    public IReadOnlyList<string> BuildFruSet(string user, string plan, string fruSet, string? outputDir = null)
    {
        var args = new List<string> { "-Plan", RequireRootedPath(plan, "-Plan") };

        if (string.IsNullOrWhiteSpace(user))
        {
            throw new CliValidationException("-User 不能为空。");
        }

        if (string.IsNullOrWhiteSpace(fruSet))
        {
            throw new CliValidationException("-FruSet 不能为空。");
        }

        args.Add("-User");
        args.Add(user);
        args.Add("-FruSet");
        args.Add(fruSet);

        AddOptionalOutputDir(args, outputDir);
        args.Add("-Json");
        return args;
    }

    private static void AddOptionalOutputDir(List<string> args, string? outputDir)
    {
        if (string.IsNullOrWhiteSpace(outputDir))
        {
            return;
        }

        args.Add("-OutputDir");
        args.Add(RequireRootedPath(outputDir, "-OutputDir"));
    }

    private static List<string> BuildInstallCore(
        string plan,
        int concurrency,
        int timeoutSec,
        bool yes,
        bool stopOnError,
        string? nfsHostExe)
    {
        if (concurrency <= 0)
        {
            throw new CliValidationException("并发数必须大于 0。");
        }

        if (timeoutSec < MinInstallTimeoutSeconds)
        {
            throw new CliValidationException($"安装超时必须不小于 {MinInstallTimeoutSeconds} 秒。");
        }

        var args = new List<string>
        {
            "-Plan", RequireAbsolutePath(plan, "-Plan"),
            "-Concurrency", concurrency.ToString(CultureInfo.InvariantCulture),
            "-InstallTimeoutSec", timeoutSec.ToString(CultureInfo.InvariantCulture),
        };

        if (yes)
        {
            args.Add("-Yes");
        }

        if (stopOnError)
        {
            args.Add("-StopOnError");
        }

        if (!string.IsNullOrWhiteSpace(nfsHostExe))
        {
            args.Add("-NfsHostExe");
            args.Add(Path.GetFullPath(nfsHostExe));
        }

        args.Add("-Json");
        return args;
    }

    private static string RequireAbsolutePath(string value, string paramName)
    {
        if (string.IsNullOrWhiteSpace(value))
        {
            throw new CliValidationException($"参数 {paramName} 不能为空。");
        }

        return Path.GetFullPath(value);
    }

    /// <summary>批量变更命令要求路径已是绝对的（相对路径一律拒绝），避免工作目录歧义。</summary>
    private static string RequireRootedPath(string value, string paramName)
    {
        if (string.IsNullOrWhiteSpace(value))
        {
            throw new CliValidationException($"参数 {paramName} 不能为空。");
        }

        if (!Path.IsPathRooted(value))
        {
            throw new CliValidationException($"参数 {paramName} 必须是绝对路径。");
        }

        return Path.GetFullPath(value);
    }
}
