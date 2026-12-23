using BarcodeScanGui.Core.Http;

namespace BarcodeScanGui.Tests.Http;

public class QueryStringTests
{
    [Fact]
    public void Parse_UploadQuery_ReturnsKnownValues()
    {
        var query = QueryString.Parse("t=abc&name=IMG%200001.JPG&seq=3");

        Assert.Equal(3, query.Count);
        Assert.Equal("abc", query["t"]);
        Assert.Equal("IMG 0001.JPG", query["name"]);
        Assert.Equal("3", query["seq"]);
    }

    [Fact]
    public void Parse_PlusAndPercent20_DecodedAsSpace()
    {
        var query = QueryString.Parse("q=a+b%20c");

        Assert.Equal("a b c", query["q"]);
    }

    [Fact]
    public void Parse_ChineseValue_Decoded()
    {
        var query = QueryString.Parse("name=%E5%9B%BE%E7%89%87.jpg");

        Assert.Equal("图片.jpg", query["name"]);
    }

    [Fact]
    public void Parse_DuplicateKey_FirstWins()
    {
        var query = QueryString.Parse("a=1&a=2");

        Assert.Equal(1, query.Count);
        Assert.Equal("1", query["a"]);
    }

    [Fact]
    public void Parse_KeyWithoutEquals_HasEmptyValue()
    {
        var query = QueryString.Parse("flag&t=abc");

        Assert.Equal(2, query.Count);
        Assert.Equal(string.Empty, query["flag"]);
        Assert.Equal("abc", query["t"]);
    }

    [Fact]
    public void Parse_ValueContainingEquals_KeepsRest()
    {
        var query = QueryString.Parse("a=b=c");

        Assert.Equal("b=c", query["a"]);
    }

    [Fact]
    public void Parse_EmptySegments_Ignored()
    {
        var query = QueryString.Parse("a=1&&b=2&");

        Assert.Equal(2, query.Count);
        Assert.Equal("1", query["a"]);
        Assert.Equal("2", query["b"]);
    }

    [Fact]
    public void Parse_PercentEncodedKey_Decoded()
    {
        var query = QueryString.Parse("na%20me=x");

        Assert.Equal("x", query["na me"]);
    }

    [Fact]
    public void Parse_EmptyString_ReturnsEmpty()
    {
        Assert.Empty(QueryString.Parse(string.Empty));
    }

    [Fact]
    public void Parse_Null_ReturnsEmpty()
    {
        Assert.Empty(QueryString.Parse(null!));
    }
}
