using System.Text.RegularExpressions;

namespace AotoDevOpsGui.Core.Config;

/// <summary>
/// 模板目录自动发现与各 OS 默认模板；规则与脚本层 <c>Get-BatTemplates</c>/<c>BatTemplateDefaults</c> 保持一致。
/// </summary>
public static class TemplateCatalog
{
    public const string DefaultKylinTemplate = "kylin-v10sp3-desktop";

    public const string DefaultWindowsTemplate = "windows-server2022";

    private static readonly Regex TemplateFilePattern = new(
        @"^(kylin|windows)-(.+)\.template$",
        RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);

    private static readonly HashSet<string> LegacyFileNames = new(StringComparer.OrdinalIgnoreCase)
    {
        "kylin-ks.template",
        "windows-autounattend.template",
    };

    /// <summary>返回指定 OS 的默认模板 id；未知/空白 OS 返回空串。</summary>
    public static string DefaultFor(string os)
    {
        var trimmed = os?.Trim();
        if (string.Equals(trimmed, "kylin", StringComparison.OrdinalIgnoreCase))
        {
            return DefaultKylinTemplate;
        }

        if (string.Equals(trimmed, "windows", StringComparison.OrdinalIgnoreCase))
        {
            return DefaultWindowsTemplate;
        }

        return string.Empty;
    }

    /// <summary>
    /// 枚举 <paramref name="templatesDir"/> 顶层 <c>*.template</c>，按
    /// <c>^(kylin|windows)-(.+)\.template$</c> 过滤并排除历史文件名，返回去 <c>.template</c> 的 id。
    /// 目录缺失/空白返回空集合；<paramref name="os"/> 为空时返回全部 OS。
    /// </summary>
    public static IReadOnlyList<string> List(string? templatesDir, string os)
    {
        if (string.IsNullOrWhiteSpace(templatesDir) || !Directory.Exists(templatesDir))
        {
            return Array.Empty<string>();
        }

        var osFilter = os?.Trim() ?? string.Empty;
        var ids = new List<string>();
        foreach (var file in Directory.EnumerateFiles(templatesDir, "*.template", SearchOption.TopDirectoryOnly))
        {
            var fileName = Path.GetFileName(file);
            if (LegacyFileNames.Contains(fileName))
            {
                continue;
            }

            var match = TemplateFilePattern.Match(fileName);
            if (!match.Success)
            {
                continue;
            }

            if (osFilter.Length > 0 && !string.Equals(match.Groups[1].Value, osFilter, StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }

            ids.Add(fileName[..^".template".Length]);
        }

        ids.Sort(StringComparer.OrdinalIgnoreCase);
        return ids;
    }
}