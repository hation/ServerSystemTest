using System.IO;
using System.Text;
using BarcodeScanGui.Core.Server;

namespace BarcodeScanGui.Tests.Server;

public class UploadPageTests
{
    private const string ResourceName = "BarcodeScanGui.Assets.upload.html";

    [Fact]
    public void EmbeddedPage_IsSelfContainedWithoutExternalLinks()
    {
        var page = ReadPage();

        Assert.DoesNotContain("http://", page);
        Assert.DoesNotContain("https://", page);
        Assert.DoesNotContain("@import", page);
        Assert.DoesNotContain("<script src", page);
        Assert.DoesNotContain("<link rel", page);
        Assert.DoesNotContain("import(", page);
    }

    [Fact]
    public void EmbeddedPage_ContainsMobileUploadContract()
    {
        var page = ReadPage();

        Assert.Contains("<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"", page);
        Assert.Contains("accept=\"image/*\"", page);
        Assert.Contains("capture=\"environment\"", page);
        Assert.Contains("multiple", page);
        Assert.Contains("createImageBitmap", page);
        Assert.Contains("toBlob", page);
        Assert.Contains("'image/jpeg'", page);
        Assert.Contains("0.95", page);
        Assert.Contains("/upload?", page);
        Assert.Contains("/ping?", page);
        Assert.Contains("/done?", page);
        Assert.Contains("&seq=", page);
        Assert.Contains("已完成", page);
        Assert.Contains("原图（不缩放）", page);
        Assert.Contains("4000", page);
        Assert.Contains("3000", page);
        Assert.Contains("重试", page);
        Assert.DoesNotContain("iframe", page);
    }

    [Fact]
    public void EmbeddedPage_ExposesTokenAndMaxEdgePlaceholders()
    {
        var page = ReadPage();

        Assert.Contains(UploadPageTemplate.TokenPlaceholder, page);
        Assert.Contains(UploadPageTemplate.MaxEdgePlaceholder, page);
        Assert.Contains("location.search", page);
        Assert.Contains("maxEdge", page);
        Assert.Contains("setInterval", page);
        Assert.Contains("5000", page);
    }

    [Fact]
    public void Render_ReplacesTokenAndMaxEdge()
    {
        const string template = "var token = \"{{token}}\";\nvar edge = \"{{maxEdge}}\";";

        var rendered = UploadPageTemplate.Render(template, "Abc123", "4000");

        Assert.Equal("var token = \"Abc123\";\nvar edge = \"4000\";", rendered);
    }

    [Fact]
    public void Render_WithMissingValues_RemovesPlaceholders()
    {
        const string template = "var token = \"{{token}}\"; var edge = \"{{maxEdge}}\";";

        var rendered = UploadPageTemplate.Render(template, null, null);

        Assert.DoesNotContain("{{", rendered);
        Assert.Contains("var token = \"\";", rendered);
    }

    [Fact]
    public void Render_EscapesJsStringSpecialCharacters()
    {
        const string template = "var token = \"{{token}}\";";

        var rendered = UploadPageTemplate.Render(template, "a\"b\\c\r\nd");

        Assert.Equal("var token = \"a\\\"b\\\\c\\r\\nd\";", rendered);
    }

    [Fact]
    public void Render_KeepsUnknownPlaceholders()
    {
        const string template = "var token = \"{{token}}\"; var edge = \"{{maxEdge}}\"; var other = \"{{other}}\";";

        var rendered = UploadPageTemplate.Render(template, "t1", "3000");

        Assert.Contains("\"t1\"", rendered);
        Assert.Contains("\"3000\"", rendered);
        Assert.Contains("{{other}}", rendered);
    }

    [Fact]
    public void RenderActualPage_EmbedsValuesAndLeavesNoPlaceholder()
    {
        var rendered = UploadPageTemplate.Render(ReadPage(), "Tok9Xy", "3000");

        Assert.DoesNotContain("{{token}}", rendered);
        Assert.DoesNotContain("{{maxEdge}}", rendered);
        Assert.Contains("\"Tok9Xy\"", rendered);
        Assert.Contains("\"3000\"", rendered);
        Assert.DoesNotContain("http://", rendered);
        Assert.DoesNotContain("https://", rendered);
    }

    private static string ReadPage()
    {
        using var stream = typeof(UploadPageTests).Assembly.GetManifestResourceStream(ResourceName)
            ?? throw new InvalidOperationException("缺少嵌入资源: " + ResourceName);
        using var reader = new StreamReader(stream, Encoding.UTF8);
        return reader.ReadToEnd();
    }
}
