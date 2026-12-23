using BarcodeScanGui.Core.Http;

namespace BarcodeScanGui.Tests.Http;

public class UploadTokenTests
{
    private const string Alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789";

    [Fact]
    public void Create_DefaultLength_IsTwelve()
    {
        Assert.Equal(12, UploadToken.Create().Length);
    }

    [Fact]
    public void Create_OnlyLettersAndDigits()
    {
        for (var i = 0; i < 20; i++)
        {
            var token = UploadToken.Create();
            Assert.All(token, ch => Assert.Contains(ch, Alphabet));
        }
    }

    [Fact]
    public void Create_CustomLength_Respected()
    {
        Assert.Equal(1, UploadToken.Create(1).Length);
        Assert.Equal(24, UploadToken.Create(24).Length);
        Assert.All(UploadToken.Create(24), ch => Assert.Contains(ch, Alphabet));
    }

    [Fact]
    public void Create_NonPositiveLength_Throws()
    {
        Assert.Throws<ArgumentOutOfRangeException>(() => UploadToken.Create(0));
        Assert.Throws<ArgumentOutOfRangeException>(() => UploadToken.Create(-1));
    }

    [Fact]
    public void Create_SuccessiveTokens_Differ()
    {
        var first = UploadToken.Create();
        var second = UploadToken.Create();

        Assert.NotEqual(first, second);
    }

    [Fact]
    public void FixedTimeEquals_SameToken_True()
    {
        var token = UploadToken.Create();

        Assert.True(UploadToken.FixedTimeEquals(token, token));
    }

    [Fact]
    public void FixedTimeEquals_DifferentSameLength_False()
    {
        Assert.False(UploadToken.FixedTimeEquals("abcdefghijkl", "abcdefghijkm"));
    }

    [Fact]
    public void FixedTimeEquals_CaseSensitive_False()
    {
        Assert.False(UploadToken.FixedTimeEquals("abcdefghijkl", "ABCDEFGHIJKL"));
    }

    [Fact]
    public void FixedTimeEquals_DifferentLength_False()
    {
        Assert.False(UploadToken.FixedTimeEquals("abcdefghijkl", "abcdefghijk"));
    }

    [Fact]
    public void FixedTimeEquals_NullActual_False()
    {
        Assert.False(UploadToken.FixedTimeEquals("abcdefghijkl", null));
    }

    [Fact]
    public void FixedTimeEquals_NullExpected_False()
    {
        Assert.False(UploadToken.FixedTimeEquals(null!, "abcdefghijkl"));
        Assert.False(UploadToken.FixedTimeEquals(null!, null));
    }

    [Fact]
    public void FixedTimeEquals_EmptyExpected_False()
    {
        Assert.False(UploadToken.FixedTimeEquals(string.Empty, string.Empty));
        Assert.False(UploadToken.FixedTimeEquals(string.Empty, "abcdefghijkl"));
    }

    [Fact]
    public void FixedTimeEquals_EmptyActual_False()
    {
        Assert.False(UploadToken.FixedTimeEquals("abcdefghijkl", string.Empty));
    }
}
