using System.IO;
using AotoDevOpsGui.Core.Brands;
using AotoDevOpsGui.Core.Cli;
using AotoDevOpsGui.Core.Config;
using AotoDevOpsGui.Core.Logging;
using AotoDevOpsGui.Core.Runtime;

namespace AotoDevOpsGui;

/// <summary>
/// 6 个 Tab 共享的运行时状态：设置、品牌、CLI 客户端与内存中的 BMC 口令。
/// 口令只保存在内存，绝不写入设置、日志或界面文本。
/// </summary>
internal sealed class AppState
{
    private readonly AppSettingsStore _settingsStore;
    private readonly HostsCsvService _hostsCsv = new();

    public AppState(AppSettingsStore settingsStore, AppSettings settings, BrandRegistry brands)
    {
        _settingsStore = settingsStore;
        Settings = settings;
        Brands = brands;
        PlanPath = settings.LastPlanPath;

        foreach (var diagnostic in brands.Diagnostics)
        {
            AppLogger.Warn($"品牌清单：{diagnostic}");
        }
    }

    public AppSettings Settings { get; }

    public BrandRegistry Brands { get; }

    public HostsCsvService HostsCsv => _hostsCsv;

    /// <summary>全局忙碌标记：计划生成、执行与 BMC 账号操作跨页互斥。</summary>
    public BusyCoordinator Busy { get; } = new();

    /// <summary>当前是否有破坏性任务在运行（status 与日志页不受限）。</summary>
    public bool IsBusy => Busy.IsBusy;

    /// <summary>忙碌状态变化通知，便于各页禁用互斥按钮。</summary>
    public event EventHandler? BusyChanged
    {
        add => Busy.BusyChanged += value;
        remove => Busy.BusyChanged -= value;
    }

    /// <summary>BMC 口令；仅内存，来自连接页 PasswordBox。</summary>
    public string Secret { get; set; } = string.Empty;

    /// <summary>最近一次成功生成的计划路径；空表示尚未生成。</summary>
    public string PlanPath { get; set; } = string.Empty;

    /// <summary>主机或安装配置在计划生成后被修改。</summary>
    public bool IsPlanStale { get; private set; }

    public void MarkPlanStale()
    {
        if (!string.IsNullOrWhiteSpace(PlanPath))
        {
            IsPlanStale = true;
        }
    }

    public void MarkPlanFresh(string planPath)
    {
        PlanPath = planPath ?? string.Empty;
        IsPlanStale = false;
    }

    public void SaveSettings() => _settingsStore.Save(Settings);

    /// <summary>按当前设置创建 CLI 客户端；未配置 CLI 或 PowerShell 路径返回 <c>null</c>。</summary>
    public BatchCliClient? CreateCliClient()
    {
        if (string.IsNullOrWhiteSpace(Settings.CliPath) || !File.Exists(Settings.CliPath))
        {
            return null;
        }

        var invoker = new PowerShellInvoker(powershellPath: Settings.PowerShellPath);
        return new BatchCliClient(Settings.CliPath, invoker);
    }

    /// <summary>hosts.csv 路径：用户显式设置优先，否则取 CLI 根目录下 config/hosts.csv。</summary>
    public string ResolveHostsCsvPath()
    {
        if (!string.IsNullOrWhiteSpace(Settings.HostsCsvPath))
        {
            return Settings.HostsCsvPath;
        }

        var cliRoot = string.IsNullOrWhiteSpace(Settings.CliPath)
            ? null
            : Path.GetDirectoryName(Settings.CliPath);

        return string.IsNullOrWhiteSpace(cliRoot)
            ? Path.Combine(AppLogger.DirectoryPath, "hosts.csv")
            : Path.Combine(cliRoot, "config", "hosts.csv");
    }

    /// <summary>deploy.json 路径：与 hosts.csv 同目录。</summary>
    public string ResolveDeployProfilePath() =>
        Path.Combine(ResolveConfigDirectory(), "deploy.json");

    /// <summary>凭据文件路径：用户显式设置优先，否则与 hosts.csv 同目录的 credentials.json。</summary>
    public string ResolveCredentialsPath()
    {
        if (!string.IsNullOrWhiteSpace(Settings.CredentialsFile))
        {
            return Settings.CredentialsFile;
        }

        return Path.Combine(ResolveConfigDirectory(), "credentials.json");
    }

    private string ResolveConfigDirectory()
    {
        var directory = Path.GetDirectoryName(ResolveHostsCsvPath());
        return string.IsNullOrWhiteSpace(directory) ? AppLogger.DirectoryPath : directory;
    }
}
