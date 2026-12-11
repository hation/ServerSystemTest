using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>SecretProtector：h3c DPAPI（熵 <c>H3CConfigGui.v1</c>），空/异机密文防御式返回空串。</summary>
public sealed class SecretProtectorTests
{
    [Fact]
    public void Protect_Empty_ReturnsEmpty()
    {
        Assert.Equal(string.Empty, SecretProtector.Protect(string.Empty));
    }

    [Fact]
    public void Unprotect_Empty_ReturnsEmpty()
    {
        Assert.Equal(string.Empty, SecretProtector.Unprotect(string.Empty));
    }

    [Fact]
    public void Unprotect_Invalid_ReturnsEmpty()
    {
        Assert.Equal(string.Empty, SecretProtector.Unprotect("not-a-valid-cipher"));
    }

    [Fact]
    public void Protect_Unprotect_RoundTrips()
    {
        if (!OperatingSystem.IsWindows()) { return; }

        var cipher = SecretProtector.Protect("p@ssw0rd");

        Assert.NotEqual("p@ssw0rd", cipher);
        Assert.Equal("p@ssw0rd", SecretProtector.Unprotect(cipher));
    }
}
