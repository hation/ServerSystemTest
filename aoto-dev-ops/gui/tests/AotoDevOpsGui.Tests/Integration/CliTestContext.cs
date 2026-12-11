using System.Text;
using System.Text.Json;
using AotoDevOpsGui.Core.Cli;
using AotoDevOpsGui.Core.Models;
using AotoDevOpsGui.Tests.Security;
using ServerTools.Gui.Core;
using JsonResultParser = AotoDevOpsGui.Core.Parsing.JsonResultParser;

namespace AotoDevOpsGui.Tests.Integration;

/// <summary>
/// 一次集成测试的独立工作区：定位真实 CLI 与 PowerShell，并在 <c>%TEMP%</c> 下生成
/// <c>hosts.csv</c> / <c>credentials.json</c> / <c>deploy.json</c>。所有 CLI 调用都经
/// <see cref="PowerShellInvoker"/> 走真实 PowerShell 进程，Mock 只由 CLI 自身的
/// <c>-Mock</c> / <c>-MockRuntime</c> 开关提供，避免测试替身绕过契约。
/// </summary>
internal sealed class CliTestContext : IDisposable
{
    private const string LeftoverQueryScript = """
        $ErrorActionPreference = 'Stop'
        $marker = $env:AOTO_GUI_LEFTOVER_MARKER
        $ids = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
            Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -and $_.CommandLine.Contains($marker) } |
            ForEach-Object { [int]$_.ProcessId })
        if ($ids.Count -eq 0) { Write-Output 'NONE' } else { $ids | ForEach-Object { Write-Output $_ } }
        """;

    private readonly string _leftoverQueryScriptPath;

    private CliTestContext(string repoRoot)
    {
        RepoRoot = repoRoot;
        CliPath = Path.Combine(repoRoot, "aoto-dev-ops", "Batch-OSDeploy.ps1");

        TempRoot = Path.Combine(Path.GetTempPath(), "AotoDevOpsGuiCliIntegration", Guid.NewGuid().ToString("N"));
        Workspace = Path.Combine(TempRoot, "workspace");
        ShareDir = Path.Combine(Workspace, "share");
        OutputDir = Path.Combine(Workspace, "out");
        RunnerRoot = Path.Combine(TempRoot, "runner");
        CmdLogPath = Path.Combine(TempRoot, "cmdlog.txt");
        HostsCsvPath = Path.Combine(Workspace, "hosts.csv");
        CredentialsPath = Path.Combine(Workspace, "credentials.json");
        ProfilePath = Path.Combine(Workspace, "deploy.json");
        IsoPath = Path.Combine(ShareDir, "kylin.iso");

        Directory.CreateDirectory(ShareDir);
        Directory.CreateDirectory(OutputDir);
        Directory.CreateDirectory(RunnerRoot);
        File.WriteAllBytes(IsoPath, new byte[] { 0x00 });

        WriteHostsCsv();
        WriteCredentials();
        WriteProfile();

        _leftoverQueryScriptPath = Path.Combine(TempRoot, "find-leftover.ps1");
        File.WriteAllText(_leftoverQueryScriptPath, LeftoverQueryScript, new UTF8Encoding(true));

        Invoker = new PowerShellInvoker(CmdLogPath, RunnerRoot, CliTestEnvironment.PowerShellPath);
        Client = new BatchCliClient(CliPath, Invoker);
    }

    public string RepoRoot { get; }

    public string CliPath { get; }

    public string TempRoot { get; }

    public string Workspace { get; }

    public string ShareDir { get; }

    public string OutputDir { get; }

    /// <summary>PowerShellInvoker 的临时脚本根；取消测试用它识别本测试启动的 powershell 进程。</summary>
    public string RunnerRoot { get; }

    public string CmdLogPath { get; }

    public string HostsCsvPath { get; }

    public string CredentialsPath { get; }

    public string ProfilePath { get; }

    public string IsoPath { get; }

    public PowerShellInvoker Invoker { get; }

    public BatchCliClient Client { get; }

    public static CliTestContext Create()
    {
        var root = FindRepoRoot()
            ?? throw new InvalidOperationException("未找到 aoto-dev-ops/Batch-OSDeploy.ps1，无法创建集成测试工作区。");
        return new CliTestContext(root);
    }

    /// <summary>从测试输出目录与当前目录向上查找含 <c>aoto-dev-ops/Batch-OSDeploy.ps1</c> 的仓库根。</summary>
    public static string? FindRepoRoot()
    {
        foreach (var start in new[] { AppContext.BaseDirectory, Directory.GetCurrentDirectory() })
        {
            var directory = new DirectoryInfo(start);
            while (directory is not null)
            {
                if (File.Exists(Path.Combine(directory.FullName, "aoto-dev-ops", "Batch-OSDeploy.ps1")))
                {
                    return directory.FullName;
                }

                directory = directory.Parent;
            }
        }

        return null;
    }

    /// <summary>返回跳过原因；为空表示真实 CLI 与 PowerShell 都可用。</summary>
    public static string? ProbeSkipReason()
    {
        if (!OperatingSystem.IsWindows())
        {
            return "集成测试依赖 Windows PowerShell 5.1 版 CLI，仅支持 Windows。";
        }

        if (FindRepoRoot() is null)
        {
            return "未找到 aoto-dev-ops/Batch-OSDeploy.ps1，跳过真实 CLI 集成测试。";
        }

        if (!IsPowerShellAvailable())
        {
            return "未找到 powershell.exe，跳过真实 CLI 集成测试。";
        }

        return null;
    }

    public ProcessRunnerOptions CreateOptions()
        => new()
        {
            Timeout = TimeSpan.FromSeconds(120),
            Environment = new Dictionary<string, string?>(),
        };

    public Task<ProcessResult> RunAsync(
        string command,
        IReadOnlyList<string> args,
        string? secret = null,
        string? newSecret = null,
        Action<string>? onStdOut = null,
        CancellationToken ct = default)
    {
        var options = CreateOptions();
        options.OnStdOut = onStdOut;
        return Invoker.InvokeAsync(CliPath, command, args, secret, newSecret, options, ct);
    }

    /// <summary>prepare -Mock 生成计划；ISO 的落盘与共享目录校验在 Mock 下按 CLI 契约跳过。</summary>
    public async Task<PrepareResult> PrepareMockAsync()
    {
        var result = await RunAsync(
            "prepare",
            new[]
            {
                "-Os", "kylin",
                "-Iso", IsoPath,
                "-Hosts", HostsCsvPath,
                "-OutputDir", OutputDir,
                "-Profile", ProfilePath,
                "-CredentialsFile", CredentialsPath,
                "-Mock", "-Json",
            });

        Assert.Equal(0, result.ExitCode);
        var prepare = JsonResultParser.Parse<PrepareResult>(result.StdOut);
        Assert.True(File.Exists(prepare.PlanPath), $"prepare 应生成计划文件：{prepare.PlanPath}");
        return prepare;
    }

    public Task<ProcessResult> InstallMockRuntimeAsync(string planPath, CancellationToken ct = default)
        => RunAsync(
            "install",
            new[] { "-Plan", planPath, "-Concurrency", "2", "-InstallTimeoutSec", "60", "-Yes", "-MockRuntime", "-Json" },
            ct: ct);

    public Task<ProcessResult> RetryMockRuntimeAsync(string planPath, CancellationToken ct = default)
        => RunAsync(
            "retry",
            new[] { "-Plan", planPath, "-Concurrency", "1", "-InstallTimeoutSec", "60", "-Yes", "-MockRuntime", "-Json" },
            ct: ct);

    public static string JournalPath(string planPath)
        => Path.Combine(Path.GetDirectoryName(planPath)!, "journal.jsonl");

    /// <summary>
    /// 查询仍存活、且命令行引用本测试 <see cref="RunnerRoot"/> 的 powershell 进程。
    /// 只匹配本测试唯一临时目录，避免与并行测试的 PowerShell 进程互相干扰。
    /// </summary>
    public async Task<IReadOnlyList<int>> FindLeftoverPowerShellAsync()
    {
        var options = new ProcessRunnerOptions
        {
            Timeout = TimeSpan.FromSeconds(30),
            Environment = new Dictionary<string, string?> { ["AOTO_GUI_LEFTOVER_MARKER"] = RunnerRoot },
        };

        var result = await ProcessRunner.RunAsync(
            CliTestEnvironment.PowerShellPath,
            new[] { "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", _leftoverQueryScriptPath },
            options,
            CancellationToken.None);

        Assert.Equal(0, result.ExitCode);

        var ids = new List<int>();
        foreach (var raw in result.StdOut.Split('\n'))
        {
            var line = raw.Trim();
            if (line.Length == 0 || line.Equals("NONE", StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }

            if (int.TryParse(line, out var id))
            {
                ids.Add(id);
            }
        }

        return ids;
    }

    public void Dispose()
    {
        try
        {
            Directory.Delete(TempRoot, recursive: true);
        }
        catch
        {
            // 测试清理失败不掩盖断言结果。
        }
    }

    private static bool IsPowerShellAvailable()
    {
        var candidate = CliTestEnvironment.PowerShellPath;
        if (Path.IsPathRooted(candidate))
        {
            return File.Exists(candidate);
        }

        foreach (var directory in (Environment.GetEnvironmentVariable("PATH") ?? string.Empty).Split(';'))
        {
            if (directory.Length == 0)
            {
                continue;
            }

            try
            {
                if (File.Exists(Path.Combine(directory.Trim(), candidate)))
                {
                    return true;
                }
            }
            catch (ArgumentException)
            {
            }
        }

        return false;
    }

    private void WriteHostsCsv()
    {
        var builder = new StringBuilder();
        builder.AppendLine("ip,brand,hostname,diskIndex,allowReinstall,note");
        builder.AppendLine("192.0.2.11,H3C,node-11,0,true,integration");
        builder.AppendLine("192.0.2.12,H3C,node-12,0,true,integration");
        File.WriteAllText(HostsCsvPath, builder.ToString(), new UTF8Encoding(false));
    }

    private void WriteCredentials()
    {
        // 全部为明文测试口令；CLI 的 Mock 路径不会触达凭据，但 prepare 需要真实可读的文件。
        var document = new Dictionary<string, object>
        {
            ["share"] = new { user = "smb-user", pass = "share-pass" },
            ["system"] = new
            {
                sysUser = "Administrator",
                sysPassword = "sys-pass",
                rootPassword = "root-pass",
                sshPublicKey = string.Empty,
            },
            ["192.0.2.11"] = new { user = "admin", pass = "host-pass" },
            ["192.0.2.12"] = new { user = "admin", pass = "host-pass" },
        };

        File.WriteAllText(
            CredentialsPath,
            JsonSerializer.Serialize(document, new JsonSerializerOptions { WriteIndented = true }),
            new UTF8Encoding(false));
    }

    private void WriteProfile()
    {
        // share.path 指向临时共享目录，cleanup -Mock 会按 planId + IP 删除其中的应答盘镜像。
        var profile = new
        {
            share = new { path = ShareDir, unc = string.Empty, credentialRef = "share" },
            raid = new { mode = "auto", level = "RAID1", createIfAbsent = true },
            firmware = new { minHdm = "3.31", onUnsupported = "gate" },
            windows = new { imageName = "Kylin V10" },
        };

        File.WriteAllText(
            ProfilePath,
            JsonSerializer.Serialize(profile, new JsonSerializerOptions { WriteIndented = true }),
            new UTF8Encoding(false));
    }
}

/// <summary>
/// 集成测试开关：非 Windows、CLI 缺失或 PowerShell 不可用时显式 Skip 并写明原因，
/// 绝不静默通过。所有集成用例都带 <c>Category=Integration</c>，由 run-gui-tests.ps1 分流。
/// </summary>
internal sealed class IntegrationFactAttribute : FactAttribute
{
    public IntegrationFactAttribute()
    {
        Skip = CliTestContext.ProbeSkipReason();
    }
}
