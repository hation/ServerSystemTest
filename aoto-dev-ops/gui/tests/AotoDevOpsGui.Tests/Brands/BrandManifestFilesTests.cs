using System.Text.Json.Nodes;
using AotoDevOpsGui.Core.Brands;

namespace AotoDevOpsGui.Tests.Brands;

/// <summary>
/// 校验 GUI 自有品牌清单（仓库内 aoto-dev-ops/gui/brands/*.brand.json）：
/// 能被 BrandRegistry 无诊断加载，且 id/别名可解析。
/// </summary>
public sealed class BrandManifestFilesTests
{
    [Fact]
    public void GuiBrandManifests_LoadWithoutDiagnosticsAndResolveAliases()
    {
        var brandsDir = FindGuiBrandsDir();

        var registry = new BrandRegistry(brandsDir);

        Assert.Empty(registry.Diagnostics);

        var xorcore = registry.Find("XorcoreBMC");
        Assert.NotNull(xorcore);
        Assert.Contains("中科可控", xorcore!.DisplayName, StringComparison.Ordinal);
        Assert.NotNull(registry.Find("中科可控"));

        var h3c = registry.Find("HDM");
        Assert.NotNull(h3c);
        Assert.Equal("H3C", h3c!.Id, StringComparer.OrdinalIgnoreCase);
    }

    [Fact]
    public void GuiBrandManifests_HaveDistinctIds()
    {
        var brandsDir = FindGuiBrandsDir();
        var files = Directory.GetFiles(brandsDir, "*.brand.json");

        Assert.NotEmpty(files);
        var ids = files.Select(ReadId).ToList();

        Assert.All(ids, id => Assert.False(string.IsNullOrWhiteSpace(id)));
        Assert.Equal(ids.Count, ids.Distinct(StringComparer.OrdinalIgnoreCase).Count());
    }

    private static string ReadId(string file)
    {
        var root = JsonNode.Parse(File.ReadAllText(file)) as JsonObject;
        return root?["id"]?.GetValue<string>()?.Trim() ?? string.Empty;
    }

    /// <summary>从测试输出目录逐级向上找含 aoto-dev-ops/gui/brands 的仓库根。</summary>
    private static string FindGuiBrandsDir()
    {
        var dir = new DirectoryInfo(AppContext.BaseDirectory);
        while (dir is not null)
        {
            var candidate = Path.Combine(dir.FullName, "aoto-dev-ops", "gui", "brands");
            if (Directory.Exists(candidate))
            {
                return candidate;
            }

            dir = dir.Parent;
        }

        Assert.Fail($"未从 {AppContext.BaseDirectory} 向上找到 aoto-dev-ops/gui/brands 目录");
        return string.Empty;
    }
}
