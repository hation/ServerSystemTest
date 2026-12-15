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

    [Fact]
    public void Protect_Unprotect_RoundTrips_WithDefaultEntropy()
    {
        if (!OperatingSystem.IsWindows()) { return; }

        const string plain = "p@ssw0rd";
        var cipher = SecretProtector.Protect(plain, SecretProtector.DefaultEntropy);

        Assert.Equal(plain, SecretProtector.Unprotect(cipher, SecretProtector.DefaultEntropy));
    }

    [Fact]
    public void Protect_Unprotect_RoundTrips_WithCustomEntropy()
    {
        if (!OperatingSystem.IsWindows()) { return; }

        const string plain = "p@ssw0rd";
        var cipher = SecretProtector.Protect(plain, FileCredentialStore.CredentialsEntropy);

        Assert.Equal(plain, SecretProtector.Unprotect(cipher, FileCredentialStore.CredentialsEntropy));
    }

    [Fact]
    public void Protect_CustomEntropy_CannotBeUnprotectedWithDefaultEntropy()
    {
        if (!OperatingSystem.IsWindows()) { return; }

        const string plain = "p@ssw0rd";
        var cipher = SecretProtector.Protect(plain, FileCredentialStore.CredentialsEntropy);

        // DPAPI 自带随机 IV，密文不同不能证明熵隔离；必须验证「换熵解不开」才可证伪
        Assert.Equal("", SecretProtector.Unprotect(cipher, SecretProtector.DefaultEntropy));
        Assert.Equal(plain, SecretProtector.Unprotect(cipher, FileCredentialStore.CredentialsEntropy));
    }
}
