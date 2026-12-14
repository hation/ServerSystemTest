using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>HostNormalizer：地址栏/地址记忆只保留裸 <c>host[:port]</c>（去 http(s):// 前缀、尾斜杠、小写）。</summary>
public sealed class HostNormalizerTests
{
    [Theory]
    [InlineData("https://10.0.0.10/", "10.0.0.10")]
    [InlineData("HTTP://BMC.Local/", "bmc.local")]
    [InlineData(" 10.0.0.10 ", "10.0.0.10")]
    [InlineData("10.0.0.12:8443", "10.0.0.12:8443")]
    [InlineData("https://10.0.0.10:8443/", "10.0.0.10:8443")]
    [InlineData("http://10.0.0.10", "10.0.0.10")]
    [InlineData("HTTPS://10.0.0.10///", "10.0.0.10")]
    [InlineData("https://BMC-01.example.com", "bmc-01.example.com")]
    public void Normalize_StripsSchemeSlashesAndWhitespace(string address, string expected)
        => Assert.Equal(expected, HostNormalizer.Normalize(address));

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("   ")]
    public void Normalize_NullOrBlank_IsEmpty(string? address)
        => Assert.Equal(string.Empty, HostNormalizer.Normalize(address));

    [Fact]
    public void NormalizeAll_TrimsStripsSchemeAndDropsEmpty()
    {
        var r = HostNormalizer.NormalizeAll(new[] { " https://10.0.0.10/ ", "HTTP://Server2/", "   ", "" });
        Assert.Equal(new[] { "10.0.0.10", "server2" }, r);
    }

    [Fact]
    public void NormalizeAll_DedupesCaseInsensitivePreservingOrder()
    {
        var r = HostNormalizer.NormalizeAll(new[] { "10.0.0.10", "https://SERVER2", "10.0.0.10", "server2/" });
        Assert.Equal(new[] { "10.0.0.10", "server2" }, r);
    }

    [Fact]
    public void NormalizeAll_NullInput_IsEmpty()
        => Assert.Empty(HostNormalizer.NormalizeAll(null));

    [Fact]
    public void NormalizeAll_NullElements_Dropped()
        => Assert.Equal(new[] { "server3" },
            HostNormalizer.NormalizeAll(new string[] { null!, " HTTPS://Server3/ ", "   " }));
}
