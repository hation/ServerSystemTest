using System.Text;
using ServerRestore.Core.Brands;

namespace ServerRestore.Tests;

public class BrandCatalogTests
{
    [Fact]
    public void Loads_h3c_and_dell()
    {
        var all = BrandCatalog.LoadFrom(TestPaths.BrandsDir);

        Assert.Contains(all, b => b.Brand == "H3C");
        // brand json 的 brand 字段是品牌真值（Dell 写作 "Dell"），这里不归一化大小写，故按忽略大小写断言
        Assert.Contains(all, b => string.Equals(b.Brand, "DELL", StringComparison.OrdinalIgnoreCase));
    }

    [Fact]
    public void H3c_storage_links_put_plural_first()
    {
        var h3c = BrandCatalog.LoadFrom(TestPaths.BrandsDir).Single(b => b.Brand == "H3C");

        Assert.Equal(new[] { "Storages", "Storage" }, h3c.StorageLinks);
    }

    [Fact]
    public void Match_by_manufacturer_pattern_ignores_case()
    {
        var all = BrandCatalog.LoadFrom(TestPaths.BrandsDir);

        var hit = BrandCatalog.Match("New H3C Technologies", "UniServer R4970 G7", all);

        Assert.Equal("H3C", hit!.Brand);
    }

    [Fact]
    public void Match_by_model_pattern_when_manufacturer_is_empty()
    {
        var all = BrandCatalog.LoadFrom(TestPaths.BrandsDir);

        var hit = BrandCatalog.Match("", "PowerEdge R750", all);

        Assert.Equal("Dell", hit!.Brand);
    }

    [Fact]
    public void Match_returns_null_for_unknown_brand()
    {
        var all = BrandCatalog.LoadFrom(TestPaths.BrandsDir);

        Assert.Null(BrandCatalog.Match("Acme", "X1", all));
    }

    [Fact]
    public void LoadFrom_skips_default_and_template_profiles()
    {
        var all = BrandCatalog.LoadFrom(TestPaths.BrandsDir);

        // 两个模板文件的 brand 分别是 "_default" 与 "Template"，都必须被排除，否则会变成伪品牌
        Assert.DoesNotContain(all, b => b.Brand is "_default" or "Template");
        Assert.Equal(7, all.Count);
    }

    [Fact]
    public void Missing_storage_links_default_to_single_storage_and_bom_is_accepted()
    {
        var dir = TestPaths.TempDir();
        const string json = """
            {
              "brand": "Acme",
              "displayName": "Acme BMC",
              "identity": {
                "manufacturerPatterns": ["(?i)Acme"],
                "modelPatterns": []
              },
              "resources": {
                "system": { "collection": "/redfish/v1/Systems", "idPattern": "1" }
              }
            }
            """;
        File.WriteAllText(Path.Combine(dir, "acme.brand.json"), json, new UTF8Encoding(encoderShouldEmitUTF8Identifier: true));

        var acme = Assert.Single(BrandCatalog.LoadFrom(dir));

        Assert.Equal("Acme", acme.Brand);
        Assert.Equal(new[] { "Storage" }, acme.StorageLinks);
        Assert.Empty(acme.CheckItems);
        Assert.Empty(acme.DefaultBmcIps);
        Assert.Equal("Acme", BrandCatalog.Match("ACME Corp", "X1", BrandCatalog.LoadFrom(dir))!.Brand);
    }

    [Fact]
    public void Brands_are_copied_next_to_the_binary()
    {
        // csproj 把 shared/powershell/brands/*.brand.json 链接复制到输出 brands\，
        // 本断言保证 Core 的 Content 复制在测试工程输出里同样生效（AppContext.BaseDirectory）。
        var all = BrandCatalog.LoadFrom(BrandCatalog.DefaultBrandsDirectory);

        Assert.Contains(all, b => b.Brand == "H3C");
    }
}
