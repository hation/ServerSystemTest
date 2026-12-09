using H3CConfigGui.Core;

namespace H3CConfigGui.Tests;

public class SecretProtectorTests
{
    [Fact]
    public void Protect_ReturnsDifferentValue()
    {
        Assert.NotEqual("p", SecretProtector.Protect("p"));
    }

    [Fact]
    public void ProtectThenUnprotect_RoundTrips()
    {
        Assert.Equal("p", SecretProtector.Unprotect(SecretProtector.Protect("p")));
    }

    [Fact]
    public void EmptyInput_ReturnsEmpty()
    {
        Assert.Equal("", SecretProtector.Protect(""));
        Assert.Equal("", SecretProtector.Unprotect(""));
    }

    [Fact]
    public void Unprotect_InvalidCiphertext_ReturnsEmpty()
    {
        Assert.Equal("", SecretProtector.Unprotect("not-a-valid-base64-or-cipher"));
    }
}
