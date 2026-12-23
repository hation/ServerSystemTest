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
    public void EmbeddedPage_DecodesHeicWithChainedFallback()
    {
        var page = ReadPage();

        // createImageBitmap 带 EXIF 方向，失败退 <img> + objectURL，两条成功路径都要过 canvas 转 JPEG。
        Assert.Contains("imageOrientation: 'from-image'", page);
        Assert.Contains("decodeViaBitmap", page);
        Assert.Contains("decodeViaImage", page);
        Assert.Contains("URL.createObjectURL", page);
        Assert.Contains("此格式手机无法转换", page);
    }

    [Fact]
    public void EmbeddedPage_CapsCanvasAreaAndRejectsBlankBlob()
    {
        var page = ReadPage();

        Assert.Contains("MAX_CANVAS_PIXELS = 16000000", page);
        Assert.Contains("Math.sqrt(MAX_CANVAS_PIXELS / pixels)", page);
        Assert.Contains("过高像素已降采样", page);
        Assert.Contains("MIN_BLOB_BYTES = 20480", page);
        Assert.Contains("LARGE_FILE_BYTES = 1048576", page);
        Assert.Contains("转码结果异常", page);
    }

    [Fact]
    public void EmbeddedPage_BlocksDoneWhileImagesPending()
    {
        var page = ReadPage();

        Assert.Contains("还有 ' + pending + ' 张未完成", page);
        Assert.Contains("pendingCount", page);
        Assert.Contains("doneSent", page);
        Assert.Contains("if (doneBtn.disabled) { return; }", page);
        Assert.Contains("updateDoneButton", page);
    }

    [Fact]
    public void EmbeddedPage_AllowsDoneWhenOnlyFailuresRemain()
    {
        var page = ReadPage();

        // 永久失败项属终态：不能把「完成」永久锁死，只剩失败项时应可点。
        Assert.Contains("items[i].status === 'wait' || items[i].status === 'up'", page);
        Assert.Contains("有 ' + failedBeforeDone + ' 张上传失败，已跳过", page);
        Assert.Contains("DONE_LABEL + '（跳过 ' + failed + ' 张失败）'", page);
        Assert.Contains("已跳过", page);
        Assert.Contains("'已跳过 ' : '失败 '", page);
    }

    [Fact]
    public void EmbeddedPage_OffersRemoveFailedItemsButton()
    {
        var page = ReadPage();

        Assert.Contains("移除失败项", page);
        Assert.Contains("items.splice(index, 1)", page);
        Assert.Contains("retryItem", page);
    }

    [Fact]
    public void EmbeddedPage_ClearsNotesOnRetry()
    {
        var page = ReadPage();

        Assert.Contains("原文件直传", page);
        Assert.Contains("item.note = ''", page);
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
    public void Render_EscapesScriptClosingTagAndLineSeparators()
    {
        const string template = "var token = \"{{token}}\";";

        var rendered = UploadPageTemplate.Render(template, "</script>\u2028x\u2029y");

        Assert.DoesNotContain("<", rendered);
        Assert.Contains("\\u003c/script>", rendered);
        Assert.Contains("\\u2028", rendered);
        Assert.Contains("\\u2029", rendered);
        Assert.DoesNotContain("\u2028", rendered);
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
