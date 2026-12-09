using AotoDevOpsGui.Core.Brands;
using AotoDevOpsGui.Core.Models;

namespace AotoDevOpsGui.Tests.Brands;

public sealed class BrandRegistryTests
{
    [Fact]
    public void FallsBackToBuiltinH3CWhenDirectoryMissing()
    {
        using var temp = new TempDirectory();
        var missing = Path.Combine(temp.Path, "not-found");

        var registry = new BrandRegistry(missing);

        var h3c = Assert.Single(registry.All);
        Assert.Equal("H3C", h3c.Id);
        Assert.Contains("HDM", h3c.DisplayName, StringComparison.Ordinal);
        Assert.Contains("HDM", h3c.Aliases);
        Assert.True(h3c.SupportsDiscover);
        Assert.Equal("3.31", h3c.DefaultFirmwareMin);
        Assert.Equal("hostIp", h3c.CredentialRefMode);
        Assert.Equal("vendor/H3C-Redfish-Lib.ps1", h3c.VendorLibRelativePath);
        Assert.Same(h3c, registry.Find("HDM"));
        Assert.Same(h3c, registry.Find("h3c"));
    }

    [Fact]
    public void LoadsH3CBrandFileInsteadOfDuplicateBuiltin()
    {
        using var temp = new TempDirectory();
        temp.WriteText(
            "h3c.brand.json",
            """
            {
              "id": "H3C",
              "displayName": "H3C（HDM）- 清单",
              "aliases": ["H3C", "HDM"],
              "discover": false,
              "defaultFirmwareMin": "3.40",
              "credentialRefMode": "hostIp",
              "vendorLib": "vendor/H3C-Redfish-Lib.ps1",
              "notes": "来自文件"
            }
            """);

        var registry = new BrandRegistry(temp.Path);

        var h3c = Assert.Single(registry.All);
        Assert.Equal("H3C（HDM）- 清单", h3c.DisplayName);
        Assert.False(h3c.SupportsDiscover);
        Assert.Equal("3.40", h3c.DefaultFirmwareMin);
        Assert.Equal("hostIp", h3c.CredentialRefMode);
        Assert.Empty(registry.Diagnostics);
        Assert.NotNull(registry.Find("HDM"));
    }

    [Fact]
    public void SkipsDuplicateIdAndRecordsDiagnostic()
    {
        using var temp = new TempDirectory();
        temp.WriteText(
            "a.brand.json",
            """
            { "id": "Acme", "displayName": "Acme 第一", "aliases": ["Acme"] }
            """);
        temp.WriteText(
            "b.brand.json",
            """
            { "id": "Acme", "displayName": "Acme 第二", "aliases": ["Acme2"] }
            """);

        var registry = new BrandRegistry(temp.Path);

        Assert.Equal(2, registry.All.Count);
        Assert.Equal("Acme 第一", registry.Find("Acme")!.DisplayName);
        Assert.Null(registry.Find("Acme2"));
        Assert.Contains(registry.Diagnostics, d => d.Contains("重复", StringComparison.Ordinal));
    }

    [Fact]
    public void SkipsInvalidJsonAndIncompleteEntriesWithDiagnostics()
    {
        using var temp = new TempDirectory();
        temp.WriteText("broken.brand.json", "{ not json");
        temp.WriteText("noid.brand.json", """{ "displayName": "缺少 id" }""");
        temp.WriteText(
            "sugon.brand.json",
            """
            { "id": "Sugon", "displayName": "中科可控", "aliases": ["Sugon", "XG"] }
            """);

        var registry = new BrandRegistry(temp.Path);

        Assert.Equal(2, registry.All.Count);
        Assert.NotNull(registry.Find("sugon"));
        Assert.NotNull(registry.Find("XG"));
        Assert.True(registry.Diagnostics.Count >= 2);
    }

    [Fact]
    public void FindMatchesAliasCaseInsensitively()
    {
        using var temp = new TempDirectory();
        temp.WriteText(
            "vendor.brand.json",
            """
            { "id": "Vendor", "displayName": "Vendor", "aliases": ["Vendor", "VD"] }
            """);

        var registry = new BrandRegistry(temp.Path);

        Assert.Same(registry.Find("vendor"), registry.Find("vd"));
        Assert.Null(registry.Find("unknown-brand"));
    }

    [Fact]
    public void ValidateHostAcceptsAliasAndRejectsUnknownBrand()
    {
        using var temp = new TempDirectory();
        var registry = new BrandRegistry(temp.Path);

        var known = registry.ValidateHost(new HostEntry { Ip = "10.0.0.1", Brand = "HDM" });
        var unknown = registry.ValidateHost(new HostEntry { Ip = "10.0.0.2", Brand = "NoSuchBrand" });

        Assert.True(known.IsValid);
        Assert.False(unknown.IsValid);
        Assert.Contains(unknown.Messages, m => m.Contains("未知品牌", StringComparison.Ordinal));
    }

    private sealed class TempDirectory : IDisposable
    {
        public TempDirectory()
        {
            Path = System.IO.Path.Combine(
                System.IO.Path.GetTempPath(),
                "AotoDevOpsGuiTests",
                Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(Path);
        }

        public string Path { get; }

        public string WriteText(string name, string content)
        {
            var full = System.IO.Path.Combine(Path, name);
            File.WriteAllText(full, content);
            return full;
        }

        public void Dispose()
        {
            try
            {
                if (Directory.Exists(Path))
                {
                    Directory.Delete(Path, recursive: true);
                }
            }
            catch (IOException)
            {
                // 测试清理失败不掩盖断言结果
            }
        }
    }
}
