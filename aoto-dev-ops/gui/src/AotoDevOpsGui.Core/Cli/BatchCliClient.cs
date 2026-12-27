using ServerTools.Gui.Core;

namespace AotoDevOpsGui.Core.Cli;

/// <summary>
/// Batch-OSDeploy CLI 的强类型客户端：负责拼参数、调用 <see cref="PowerShellInvoker"/>，
/// 并把退出码 2（参数/计划/环境等可修正错误）转成 <see cref="CliCommandException"/>；
/// 其他退出码原样返回，由上层按结果文件判断成败。
/// </summary>
public sealed class BatchCliClient
{
    private const int CliUsageErrorExitCode = 2;

    private readonly PowerShellInvoker _invoker;
    private readonly CliArgBuilder _argBuilder;

    /// <param name="cliPath">Batch-OSDeploy.ps1 路径。</param>
    /// <param name="invoker">执行器；为空时使用默认实例（cmdlog 写入 <c>%AppData%\AotoDevOpsGui</c>）。</param>
    /// <param name="argBuilder">参数组装器；为空时使用默认实例。</param>
    public BatchCliClient(string cliPath, PowerShellInvoker? invoker = null, CliArgBuilder? argBuilder = null)
    {
        if (string.IsNullOrWhiteSpace(cliPath))
        {
            throw new CliValidationException("CLI 路径不能为空。");
        }

        CliPath = Path.GetFullPath(cliPath);
        _invoker = invoker ?? new PowerShellInvoker();
        _argBuilder = argBuilder ?? new CliArgBuilder();
    }

    /// <summary>Batch-OSDeploy.ps1 绝对路径。</summary>
    public string CliPath { get; }

    public Task<ProcessResult> DiscoverAsync(
        string user,
        IEnumerable<string>? brands,
        string? secret,
        ProcessRunnerOptions? options = null,
        CancellationToken ct = default,
        string? subnets = null,
        string? ports = null,
        int? timeoutSec = null)
        => ExecuteAsync(
            "discover",
            _argBuilder.BuildDiscover(user, brands, subnets, ports, timeoutSec),
            secret,
            newSecret: null,
            options,
            ct);

    public Task<ProcessResult> PrepareAsync(
        string os,
        string iso,
        string hostsCsv,
        string outputDir,
        string? profile,
        string? credentialsFile,
        ProcessRunnerOptions? options = null,
        CancellationToken ct = default,
        string? template = null)
        => ExecuteAsync(
            "prepare",
            _argBuilder.BuildPrepare(os, iso, hostsCsv, outputDir, profile, credentialsFile, template),
            secret: null,
            newSecret: null,
            options,
            ct);

    public Task<ProcessResult> InstallAsync(
        string plan,
        int concurrency,
        int timeoutSec,
        bool yes,
        bool onlyFailed,
        bool stopOnError,
        ProcessRunnerOptions? options = null,
        CancellationToken ct = default,
        string? nfsHostExe = null)
        => ExecuteAsync(
            "install",
            _argBuilder.BuildInstall(plan, concurrency, timeoutSec, yes, onlyFailed, stopOnError, nfsHostExe),
            secret: null,
            newSecret: null,
            options,
            ct);

    public Task<ProcessResult> StatusAsync(
        string plan,
        ProcessRunnerOptions? options = null,
        CancellationToken ct = default)
        => ExecuteAsync(
            "status",
            _argBuilder.BuildStatus(plan),
            secret: null,
            newSecret: null,
            options,
            ct);

    public Task<ProcessResult> RetryAsync(
        string plan,
        int concurrency,
        int timeoutSec,
        bool yes,
        bool stopOnError,
        ProcessRunnerOptions? options = null,
        CancellationToken ct = default,
        string? nfsHostExe = null)
        => ExecuteAsync(
            "retry",
            _argBuilder.BuildRetry(plan, concurrency, timeoutSec, yes, stopOnError, nfsHostExe),
            secret: null,
            newSecret: null,
            options,
            ct);

    public Task<ProcessResult> CleanupAsync(
        string plan,
        bool yes,
        ProcessRunnerOptions? options = null,
        CancellationToken ct = default)
        => ExecuteAsync(
            "cleanup",
            _argBuilder.BuildCleanup(plan, yes),
            secret: null,
            newSecret: null,
            options,
            ct);

    public Task<ProcessResult> BmcAccountAsync(
        string plan,
        string action,
        string user,
        string? newSecret,
        string role,
        bool yes,
        ProcessRunnerOptions? options = null,
        CancellationToken ct = default)
        => ExecuteAsync(
            "bmc-account",
            _argBuilder.BuildBmcAccount(plan, action, user, role, yes),
            secret: null,
            newSecret,
            options,
            ct);

    public Task<ProcessResult> BiosApplyAsync(
        string plan,
        string configPath,
        string? secret,
        ProcessRunnerOptions? options = null,
        CancellationToken ct = default,
        string? user = null,
        string? outputDir = null)
        => ExecuteAsync(
            "bios-apply",
            _argBuilder.BuildBiosApply(user ?? string.Empty, plan, configPath, outputDir),
            secret,
            newSecret: null,
            options,
            ct);

    public Task<ProcessResult> FruSetAsync(
        string plan,
        string fruSet,
        string? secret,
        ProcessRunnerOptions? options = null,
        CancellationToken ct = default,
        string? user = null,
        string? outputDir = null)
        => ExecuteAsync(
            "fru-set",
            _argBuilder.BuildFruSet(user ?? string.Empty, plan, fruSet, outputDir),
            secret,
            newSecret: null,
            options,
            ct);

    private async Task<ProcessResult> ExecuteAsync(
        string command,
        IReadOnlyList<string> args,
        string? secret,
        string? newSecret,
        ProcessRunnerOptions? options,
        CancellationToken ct)
    {
        var result = await _invoker
            .InvokeAsync(CliPath, command, args, secret, newSecret, options, ct)
            .ConfigureAwait(false);

        if (result.ExitCode == CliUsageErrorExitCode)
        {
            throw new CliCommandException(command, result.ExitCode, result.StdErr);
        }

        return result;
    }
}
