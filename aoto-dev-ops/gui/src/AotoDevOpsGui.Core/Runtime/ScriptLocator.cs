namespace AotoDevOpsGui.Core.Runtime;

/// <summary>
/// 定位 CLI 脚本与品牌清单目录：先查 exe 同目录，再逐级向上查找，兼容开发态
/// <c>bin/&lt;cfg&gt;/net8.0-windows/</c> 多层布局与发布包同目录布局。
/// 向上遍历与目录探测委托共享 <see cref="ServerTools.Gui.Core.ScriptLocator"/>。
/// </summary>
public static class ScriptLocator
{
    public const string CliFileName = "Batch-OSDeploy.ps1";
    public const string BrandsDirectoryName = "brands";

    private static readonly ServerTools.Gui.Core.ScriptLocator Upward = new(searchUpwards: true);

    /// <summary>查找 <c>Batch-OSDeploy.ps1</c>，找不到返回 <c>null</c>。</summary>
    public static string? FindCli(string exeDir)
    {
        return string.IsNullOrWhiteSpace(exeDir) ? null : Upward.Locate(CliFileName, exeDir);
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
        return string.IsNullOrWhiteSpace(exeDir)
            ? null
            : Upward.LocateDirectory(
                new[] { BrandsDirectoryName, Path.Combine("gui", BrandsDirectoryName) },
                exeDir,
                dir => Directory.EnumerateFiles(dir, "*.brand.json").Any());
    }
}
