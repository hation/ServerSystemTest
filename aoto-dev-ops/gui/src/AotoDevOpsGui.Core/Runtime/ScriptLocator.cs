namespace AotoDevOpsGui.Core.Runtime;

/// <summary>
/// 定位 CLI 脚本与品牌清单目录：先查 exe 同目录，再逐级向上查找，兼容开发态
/// <c>bin/&lt;cfg&gt;/net8.0-windows/</c> 多层布局与发布包同目录布局。
/// </summary>
public static class ScriptLocator
{
    public const string CliFileName = "Batch-OSDeploy.ps1";
    public const string BrandsDirectoryName = "brands";

    /// <summary>查找 <c>Batch-OSDeploy.ps1</c>，找不到返回 <c>null</c>。</summary>
    public static string? FindCli(string exeDir)
    {
        var scriptPath = FindFileUpwards(exeDir, CliFileName);
        return scriptPath is null ? null : Path.GetFullPath(scriptPath);
    }

    /// <summary>返回 CLI 脚本所在目录（CLI 根目录），找不到返回 <c>null</c>。</summary>
    public static string? FindCliRoot(string exeDir)
    {
        var scriptPath = FindCli(exeDir);
        return scriptPath is null ? null : Path.GetDirectoryName(scriptPath);
    }

    /// <summary>查找品牌清单目录（含 <c>*.brand.json</c>），找不到返回 <c>null</c>。</summary>
    public static string? FindBrandsDir(string exeDir)
    {
        if (string.IsNullOrWhiteSpace(exeDir))
        {
            return null;
        }

        var current = TryCreateDirectoryInfo(exeDir);
        while (current is not null)
        {
            foreach (var candidate in EnumerateBrandsCandidates(current.FullName))
            {
                if (Directory.Exists(candidate) &&
                    Directory.EnumerateFiles(candidate, "*.brand.json").Any())
                {
                    return candidate;
                }
            }

            current = current.Parent;
        }

        return null;
    }

    private static IEnumerable<string> EnumerateBrandsCandidates(string directory)
    {
        yield return Path.Combine(directory, BrandsDirectoryName);
        yield return Path.Combine(directory, "gui", BrandsDirectoryName);
    }

    private static string? FindFileUpwards(string startDir, string fileName)
    {
        var current = TryCreateDirectoryInfo(startDir);
        while (current is not null)
        {
            var candidate = Path.Combine(current.FullName, fileName);
            if (File.Exists(candidate))
            {
                return candidate;
            }

            current = current.Parent;
        }

        return null;
    }

    private static DirectoryInfo? TryCreateDirectoryInfo(string path)
    {
        if (string.IsNullOrWhiteSpace(path))
        {
            return null;
        }

        try
        {
            return new DirectoryInfo(Path.GetFullPath(path));
        }
        catch (Exception ex) when (ex is ArgumentException or NotSupportedException or PathTooLongException or System.Security.SecurityException)
        {
            return null;
        }
    }
}
