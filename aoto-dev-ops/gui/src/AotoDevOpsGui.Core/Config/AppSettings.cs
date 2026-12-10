namespace AotoDevOpsGui.Core.Config;

/// <summary>
/// GUI 持久化设置。注意：这里不允许出现任何口令字段，BMC 口令只存在于内存与 PasswordBox。
/// </summary>
public sealed class AppSettings
{
    public const string DefaultPowerShellPath = "powershell.exe";

    public string CliPath { get; set; } = string.Empty;

    public string PowerShellPath { get; set; } = DefaultPowerShellPath;

    public string OutputDirectory { get; set; } = string.Empty;

    public string HostsCsvPath { get; set; } = string.Empty;

    public string CredentialsFile { get; set; } = string.Empty;

    /// <summary>允许记住的 BMC 用户名（口令不落盘）。</summary>
    public string BmcUserName { get; set; } = string.Empty;

    public string LastSelectedBrand { get; set; } = string.Empty;

    public string BrandsDirectory { get; set; } = string.Empty;

    /// <summary>最近一次成功生成的计划路径（只记录路径，不含口令）。</summary>
    public string LastPlanPath { get; set; } = string.Empty;

    /// <summary>最近一次生成计划使用的输出目录。</summary>
    public string LastOutputDir { get; set; } = string.Empty;

    /// <summary>与规格一致的默认输出目录：%LOCALAPPDATA%\AotoDevOpsGui\outputs\run-&lt;时间戳&gt;。</summary>
    public static string CreateDefaultOutputDirectory()
    {
        var timestamp = DateTime.Now.ToString("yyyyMMdd-HHmmss-fff");
        return Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "AotoDevOpsGui",
            "outputs",
            "run-" + timestamp);
    }
}
