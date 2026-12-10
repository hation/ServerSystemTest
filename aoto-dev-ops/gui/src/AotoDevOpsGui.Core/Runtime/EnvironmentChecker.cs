using System.Security;
using System.Text;
using AotoDevOpsGui.Core.Config;

namespace AotoDevOpsGui.Core.Runtime;

public sealed class EnvironmentCheckItem
{
    public EnvironmentCheckItem(string name, bool ok, string detail)
    {
        Name = name;
        Ok = ok;
        Detail = detail;
    }

    public string Name { get; }

    public bool Ok { get; }

    public string Detail { get; }
}

public sealed class EnvironmentReport
{
    public EnvironmentReport(IReadOnlyList<EnvironmentCheckItem> items)
    {
        Items = items;
    }

    public IReadOnlyList<EnvironmentCheckItem> Items { get; }

    public bool AllOk => Items.All(item => item.Ok);
}

/// <summary>
/// 启动前的本地环境检查：CLI 脚本、PowerShell、输出目录可写、DPAPI 运行环境。
/// 不触达 BMC，也不启动子进程。
/// </summary>
public sealed class EnvironmentChecker
{
    public EnvironmentReport Check(AppSettings settings)
    {
        ArgumentNullException.ThrowIfNull(settings);

        var items = new List<EnvironmentCheckItem>
        {
            CheckCliScript(settings.CliPath),
            CheckPowerShell(settings.PowerShellPath),
            CheckOutputDirectory(settings.OutputDirectory),
            CheckWindowsHost(),
        };

        return new EnvironmentReport(items);
    }

    private static EnvironmentCheckItem CheckCliScript(string? cliPath)
    {
        if (string.IsNullOrWhiteSpace(cliPath))
        {
            return new EnvironmentCheckItem(
                "CLI 脚本",
                false,
                "未设置 CLI 脚本路径。请选择 Batch-OSDeploy.ps1，或点击“自动探测”。");
        }

        var fullPath = TryGetFullPath(cliPath);
        if (fullPath is null || !File.Exists(fullPath))
        {
            return new EnvironmentCheckItem(
                "CLI 脚本",
                false,
                $"未找到 Batch-OSDeploy.ps1：{cliPath}。请检查路径或重新自动探测。");
        }

        return new EnvironmentCheckItem("CLI 脚本", true, $"已找到：{fullPath}");
    }

    private static EnvironmentCheckItem CheckPowerShell(string? powershellPath)
    {
        var resolved = ResolveExecutable(powershellPath);
        if (resolved is null)
        {
            return new EnvironmentCheckItem(
                "PowerShell",
                false,
                $"PowerShell 不可用：{powershellPath}。请安装 PowerShell 5.1，或填写 powershell.exe 的完整路径。");
        }

        return new EnvironmentCheckItem("PowerShell", true, $"已找到：{resolved}");
    }

    private static EnvironmentCheckItem CheckOutputDirectory(string? outputDirectory)
    {
        if (string.IsNullOrWhiteSpace(outputDirectory))
        {
            return new EnvironmentCheckItem(
                "输出目录",
                false,
                "未设置输出目录。请选择可写目录，建议 %LOCALAPPDATA%\\AotoDevOpsGui\\outputs。");
        }

        var fullPath = TryGetFullPath(outputDirectory);
        if (fullPath is null)
        {
            return new EnvironmentCheckItem(
                "输出目录",
                false,
                $"输出目录无效：{outputDirectory}。请重新选择可写目录。");
        }

        var probePath = Path.Combine(fullPath, ".write-probe-" + Guid.NewGuid().ToString("N"));
        try
        {
            Directory.CreateDirectory(fullPath);
            File.WriteAllText(probePath, "probe", new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));
            return new EnvironmentCheckItem("输出目录", true, $"可写：{fullPath}");
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or NotSupportedException or SecurityException)
        {
            return new EnvironmentCheckItem(
                "输出目录",
                false,
                $"输出目录不可写：{fullPath}（{ex.Message}）。请更换目录或检查权限。");
        }
        finally
        {
            TryDeleteFile(probePath);
        }
    }

    private static EnvironmentCheckItem CheckWindowsHost()
    {
        if (!OperatingSystem.IsWindows())
        {
            return new EnvironmentCheckItem(
                "运行环境",
                false,
                "当前系统不是 Windows，DPAPI 凭据加密不可用。请使用 Windows 运行本工具。");
        }

        return new EnvironmentCheckItem("运行环境", true, "Windows 环境可正常使用 DPAPI 凭据加密。");
    }

    private static string? ResolveExecutable(string? executable)
    {
        if (string.IsNullOrWhiteSpace(executable))
        {
            return null;
        }

        var trimmed = executable.Trim();
        if (trimmed.Contains(Path.DirectorySeparatorChar) ||
            trimmed.Contains(Path.AltDirectorySeparatorChar) ||
            Path.IsPathRooted(trimmed))
        {
            var fullPath = TryGetFullPath(trimmed);
            return fullPath is not null && File.Exists(fullPath) ? fullPath : null;
        }

        var pathVariable = Environment.GetEnvironmentVariable("PATH") ?? string.Empty;
        foreach (var directory in pathVariable.Split(Path.PathSeparator, StringSplitOptions.RemoveEmptyEntries))
        {
            var candidate = Path.Combine(directory.Trim(), trimmed);
            if (File.Exists(candidate))
            {
                return candidate;
            }

            if (!Path.HasExtension(trimmed))
            {
                candidate += ".exe";
                if (File.Exists(candidate))
                {
                    return candidate;
                }
            }
        }

        var systemRoot = Environment.GetFolderPath(Environment.SpecialFolder.System);
        if (!string.IsNullOrEmpty(systemRoot))
        {
            var fallback = Path.Combine(systemRoot, "WindowsPowerShell", "v1.0", trimmed);
            if (File.Exists(fallback))
            {
                return fallback;
            }
        }

        return null;
    }

    private static string? TryGetFullPath(string path)
    {
        try
        {
            return Path.GetFullPath(path);
        }
        catch (Exception ex) when (ex is ArgumentException or NotSupportedException or PathTooLongException or SecurityException)
        {
            return null;
        }
    }

    private static void TryDeleteFile(string path)
    {
        try
        {
            if (File.Exists(path))
            {
                File.Delete(path);
            }
        }
        catch (IOException)
        {
        }
        catch (UnauthorizedAccessException)
        {
        }
    }
}
