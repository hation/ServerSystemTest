using System.Text.Json;
using System.Text.RegularExpressions;

namespace ServerRestore.Core.Brands;

/// <summary>
/// 品牌目录：读 `shared/powershell/brands/*.brand.json`。只读本地文件，不联网。
/// 与 PowerShell 侧 `H3C-Brand-Lib.ps1` 保持同样的取舍：`_default` / `_template` 是模板，不参与品牌识别。
/// </summary>
public static class BrandCatalog
{
    private const string FileSuffix = ".brand.json";

    /// <summary>随程序发布的品牌目录（csproj 把 shared 的 brand json 链接复制到输出 `brands\`）。</summary>
    public static string DefaultBrandsDirectory => Path.Combine(AppContext.BaseDirectory, "brands");

    /// <summary>读取目录下全部品牌描述（按文件名排序，结果稳定）；目录不存在时返回空列表。</summary>
    public static IReadOnlyList<BrandProfile> LoadFrom(string dir)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(dir);
        if (!Directory.Exists(dir))
        {
            return Array.Empty<BrandProfile>();
        }

        var profiles = new List<BrandProfile>();
        var files = Directory.EnumerateFiles(dir, "*" + FileSuffix)
            .OrderBy(f => Path.GetFileName(f), StringComparer.OrdinalIgnoreCase);
        foreach (var file in files)
        {
            var baseName = Path.GetFileName(file)[..^FileSuffix.Length];
            if (string.Equals(baseName, "_default", StringComparison.OrdinalIgnoreCase) ||
                string.Equals(baseName, "_template", StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }

            var profile = Read(file);
            if (profile is not null)
            {
                profiles.Add(profile);
            }
        }

        return profiles;
    }

    /// <summary>
    /// 品牌识别：先全表比 manufacturer 正则，再全表比 model 正则，命中第一个即返回；都不命中返回 null。
    /// 匹配忽略大小写（json 里的 pattern 自带 `(?i)`，这里再兜一层，避免新增品牌漏写）。
    /// </summary>
    public static BrandProfile? Match(string manufacturer, string model, IReadOnlyList<BrandProfile> profiles)
    {
        ArgumentNullException.ThrowIfNull(profiles);
        var manufacturerText = manufacturer ?? string.Empty;
        var modelText = model ?? string.Empty;

        foreach (var profile in profiles)
        {
            if (AnyMatch(profile.ManufacturerPatterns, manufacturerText))
            {
                return profile;
            }
        }

        foreach (var profile in profiles)
        {
            if (AnyMatch(profile.ModelPatterns, modelText))
            {
                return profile;
            }
        }

        return null;
    }

    private static BrandProfile? Read(string path)
    {
        // File.ReadAllText 默认 UTF-8 并自动去 BOM；brand json 可能是 PowerShell 写出的带 BOM 文件。
        using var doc = JsonDocument.Parse(File.ReadAllText(path));
        var root = doc.RootElement;

        var brand = GetString(root, "brand");
        if (string.IsNullOrWhiteSpace(brand))
        {
            return null;
        }

        brand = brand.Trim();
        var identity = GetObject(root, "identity");
        var storage = GetObject(GetObject(root, "resources"), "storage");
        var storageLinks = GetStrings(storage, "links");

        return new BrandProfile(
            brand,
            GetString(root, "displayName") ?? brand,
            GetStrings(root, "defaultBmcIps"),
            GetStrings(identity, "manufacturerPatterns"),
            GetStrings(identity, "modelPatterns"),
            // 老 profile 可能不写 storage.links，按单数形态兜底
            storageLinks.Count > 0 ? storageLinks : new[] { "Storage" },
            GetStrings(root, "checkItems"));
    }

    private static bool AnyMatch(IReadOnlyList<string> patterns, string text)
    {
        if (string.IsNullOrWhiteSpace(text))
        {
            return false;
        }

        foreach (var pattern in patterns)
        {
            if (string.IsNullOrWhiteSpace(pattern))
            {
                continue;
            }

            if (Regex.IsMatch(text, pattern, RegexOptions.IgnoreCase | RegexOptions.CultureInvariant))
            {
                return true;
            }
        }

        return false;
    }

    private static string? GetString(JsonElement? obj, string name) =>
        obj is { ValueKind: JsonValueKind.Object } element &&
        element.TryGetProperty(name, out var value) &&
        value.ValueKind == JsonValueKind.String
            ? value.GetString()
            : null;

    private static JsonElement? GetObject(JsonElement? obj, string name) =>
        obj is { ValueKind: JsonValueKind.Object } element &&
        element.TryGetProperty(name, out var value) &&
        value.ValueKind == JsonValueKind.Object
            ? value
            : null;

    private static IReadOnlyList<string> GetStrings(JsonElement? obj, string name)
    {
        if (obj is not { ValueKind: JsonValueKind.Object } element ||
            !element.TryGetProperty(name, out var value) ||
            value.ValueKind != JsonValueKind.Array)
        {
            return Array.Empty<string>();
        }

        var items = new List<string>();
        foreach (var item in value.EnumerateArray())
        {
            if (item.ValueKind == JsonValueKind.String)
            {
                var text = item.GetString();
                if (!string.IsNullOrWhiteSpace(text))
                {
                    items.Add(text);
                }
            }
        }

        return items;
    }
}
