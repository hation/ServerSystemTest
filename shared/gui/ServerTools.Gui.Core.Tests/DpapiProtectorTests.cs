using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>DpapiProtector：aoto 语义（<c>dpapi:</c> 前缀、熵为 null），与 SecretProtector 并存。</summary>
public sealed class DpapiProtectorTests
{
    [Fact]
    public void Prefix_IsDpapi()
    {
        Assert.Equal("dpapi:", DpapiProtector.Prefix);
    }

    [Fact]
    public void Unprotect_Empty_ReturnsEmpty()
    {
        if (!OperatingSystem.IsWindows()) { return; }
        Assert.Equal(string.Empty, DpapiProtector.Unprotect(string.Empty));
    }

    [Fact]
    public void Unprotect_NoPrefix_ReturnsInputVerbatim()
    {
        if (!OperatingSystem.IsWindows()) { return; }
        Assert.Equal("plain-text", DpapiProtector.Unprotect("plain-text"));
    }

    [Fact]
    public void Protect_Unprotect_RoundTrips()
    {
        if (!OperatingSystem.IsWindows()) { return; }

        var cipher = DpapiProtector.Protect("secret-pass");

        Assert.StartsWith("dpapi:", cipher);
        Assert.Equal("secret-pass", DpapiProtector.Unprotect(cipher));
    }

    [Fact]
    public void Unprotect_InvalidBase64AfterPrefix_Throws()
    {
        if (!OperatingSystem.IsWindows()) { return; }
        Assert.Throws<InvalidDataException>(() => DpapiProtector.Unprotect("dpapi:not-base64!!"));
    }
}
