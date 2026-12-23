using BarcodeScanGui.Core.Http;

namespace BarcodeScanGui.Tests.Http;

public class HttpRequestLineTests
{
    [Fact]
    public void Parse_GetRoot_ReturnsMethodAndPath()
    {
        var line = HttpRequestLine.Parse("GET / HTTP/1.1");

        Assert.Equal("GET", line.Method);
        Assert.Equal("/", line.Path);
        Assert.Equal(string.Empty, line.RawQuery);
        Assert.False(line.IsMalformed);
    }

    [Fact]
    public void Parse_PostUpload_SplitsPathAndRawQuery()
    {
        var line = HttpRequestLine.Parse("POST /upload?t=abc&name=IMG%200001.JPG&seq=3 HTTP/1.1");

        Assert.Equal("POST", line.Method);
        Assert.Equal("/upload", line.Path);
        Assert.Equal("t=abc&name=IMG%200001.JPG&seq=3", line.RawQuery);
        Assert.False(line.IsMalformed);
    }

    [Fact]
    public void Parse_PingWithToken_KeepsRawQueryVerbatim()
    {
        var line = HttpRequestLine.Parse("GET /ping?t=abc HTTP/1.1");

        Assert.Equal("/ping", line.Path);
        Assert.Equal("t=abc", line.RawQuery);
        Assert.False(line.IsMalformed);
    }

    [Fact]
    public void Parse_LineWithoutSpaces_IsMalformed()
    {
        var line = HttpRequestLine.Parse("GET/upload");

        Assert.True(line.IsMalformed);
        Assert.Equal(string.Empty, line.Method);
        Assert.Equal(string.Empty, line.Path);
        Assert.Equal(string.Empty, line.RawQuery);
    }

    [Fact]
    public void Parse_UnknownMethod_IsMalformed()
    {
        var line = HttpRequestLine.Parse("BREW /upload HTTP/1.1");

        Assert.True(line.IsMalformed);
        Assert.Equal("BREW", line.Method);
        Assert.Equal(string.Empty, line.Path);
    }

    [Fact]
    public void Parse_LowercaseMethod_UpperedAndAccepted()
    {
        var line = HttpRequestLine.Parse("get /ping?t=abc http/1.1");

        Assert.Equal("GET", line.Method);
        Assert.Equal("/ping", line.Path);
        Assert.Equal("t=abc", line.RawQuery);
        Assert.False(line.IsMalformed);
    }

    [Fact]
    public void Parse_TrailingCrLf_Trimmed()
    {
        var line = HttpRequestLine.Parse("GET /?t=abc HTTP/1.1\r\n");

        Assert.Equal("/", line.Path);
        Assert.Equal("t=abc", line.RawQuery);
        Assert.False(line.IsMalformed);
    }

    [Fact]
    public void Parse_MissingVersion_IsMalformed()
    {
        var line = HttpRequestLine.Parse("GET /ping");

        Assert.True(line.IsMalformed);
        Assert.Equal("GET", line.Method);
        Assert.Equal("/ping", line.Path);
    }

    [Fact]
    public void Parse_ExtraTokens_IsMalformed()
    {
        var line = HttpRequestLine.Parse("GET / HTTP/1.1 extra");

        Assert.True(line.IsMalformed);
    }

    [Fact]
    public void Parse_EmptyLine_IsMalformed()
    {
        var line = HttpRequestLine.Parse(string.Empty);

        Assert.True(line.IsMalformed);
        Assert.Equal(string.Empty, line.Method);
    }

    [Fact]
    public void Parse_Null_Throws()
    {
        Assert.Throws<ArgumentNullException>(() => HttpRequestLine.Parse(null!));
    }
}
