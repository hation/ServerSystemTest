using System.IO;
using System.Text;
using BarcodeScanGui.Core.Server;

namespace BarcodeScanGui.Assets;

/// <summary>
/// 手机上传页：首次读取嵌入资源（见 csproj 的 <c>EmbeddedResource</c> LogicalName），处理占位符后缓存。
/// </summary>
public static class UploadPage
{
    private const string ResourceName = "BarcodeScanGui.Assets.upload.html";

    private static readonly Lazy<string> Template = new(ReadTemplate, LazyThreadSafetyMode.ExecutionAndPublication);
    private static readonly Lazy<string> DefaultHtml = new(() => Create(null, null), LazyThreadSafetyMode.ExecutionAndPublication);

    /// <summary>
    /// 上传页 HTML。token / maxEdge 占位符清空，页面运行时从 URL query（<c>?t=</c>、<c>?maxEdge=</c>）读取，
    /// 因此同一份静态页面可复用给任意访问链接。
    /// </summary>
    public static string Html => DefaultHtml.Value;

    /// <summary>按指定 token / 最长边上限渲染页面（留空则交给页面读 query）。</summary>
    public static string Create(string? token, string? maxEdge) =>
        UploadPageTemplate.Render(Template.Value, token, maxEdge);

    private static string ReadTemplate()
    {
        using var stream = typeof(UploadPage).Assembly.GetManifestResourceStream(ResourceName)
            ?? throw new InvalidOperationException("缺少嵌入资源: " + ResourceName);
        using var reader = new StreamReader(stream, Encoding.UTF8);
        return reader.ReadToEnd();
    }
}
