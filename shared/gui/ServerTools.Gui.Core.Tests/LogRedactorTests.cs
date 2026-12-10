using ServerTools.Gui.Core;

namespace ServerTools.Gui.Core.Tests;

/// <summary>LogRedactor：日志流打码（-Pass / -IpmiPass → ***，与参数装配同一正则族）。</summary>
public class LogRedactorTests
{
    [Theory]
    [InlineData("-Pass 'a b c'", "-Pass ***")]
    [InlineData("-Pass x", "-Pass ***")]
    [InlineData("-Pass ''", "-Pass ***")]
    [InlineData("-IpmiPass 'x y'", "-IpmiPass ***")]
    [InlineData("-IpmiPass zz", "-IpmiPass ***")]
    [InlineData("> script.ps1 -Base https://10.0.0.10 -User admin -Pass 'pwd 123' -Yes -OutDir C:\\out",
                "> script.ps1 -Base https://10.0.0.10 -User admin -Pass *** -Yes -OutDir C:\\out")]
    public void RedactLine_MasksPassAndIpmiPass(string line, string expected)
        => Assert.Equal(expected, LogRedactor.RedactLine(line));

    [Fact]
    public void RedactLine_NoPlaintextResidue()
    {
        var result = LogRedactor.RedactLine("-Pass 'Secret123' -IpmiPass topsecret");
        Assert.DoesNotContain("Secret123", result);
        Assert.DoesNotContain("topsecret", result);
    }

    [Fact]
    public void RedactLine_LeavesPasswordFreeLineUnchanged()
    {
        Assert.Equal("connect ok, query ok", LogRedactor.RedactLine("connect ok, query ok"));
        Assert.Equal("步骤 1/3 完成", LogRedactor.RedactLine("步骤 1/3 完成"));
    }

    [Fact]
    public void Redact_AppliesRedactLinePerLine()
    {
        var text = "line1 -Pass 'p1'\r\nline2 ok\nline3 -IpmiPass p3";
        var result = LogRedactor.Redact(text);

        Assert.Equal("line1 -Pass ***\r\nline2 ok\nline3 -IpmiPass ***", result);
        Assert.DoesNotContain("p1", result);
        Assert.DoesNotContain("p3", result);
    }

    [Fact]
    public void Redact_NullOrEmptyReturnsUnchanged()
    {
        Assert.Equal("", LogRedactor.Redact(string.Empty));
        Assert.Null(LogRedactor.Redact(null!));
    }
}
