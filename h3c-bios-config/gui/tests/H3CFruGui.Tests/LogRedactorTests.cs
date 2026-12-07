using H3CFruGui.Core;

namespace H3CFruGui.Tests;

/// <summary>LogRedactor：日志流打码（-Pass / -IpmiPass → ***，与 FruArgsBuilder.Redact 同一正则族）。</summary>
public class LogRedactorTests
{
    [Theory]
    [InlineData("-Pass 'a b c'", "-Pass ***")]
    [InlineData("-Pass x", "-Pass ***")]
    [InlineData("-Pass ''", "-Pass ***")]
    [InlineData("-IpmiPass 'x y'", "-IpmiPass ***")]
    [InlineData("-IpmiPass zz", "-IpmiPass ***")]
    [InlineData("> C:\\app\\H3C-FRU.ps1 -Base https://10.0.0.10 -User admin -Pass 'pwd 123' -Yes -OutDir C:\\out",
                "> C:\\app\\H3C-FRU.ps1 -Base https://10.0.0.10 -User admin -Pass *** -Yes -OutDir C:\\out")]
    public void RedactLine_MasksPassAndIpmiPass(string line, string expected)
        => Assert.Equal(expected, LogRedactor.RedactLine(line));

    [Fact]
    public void RedactLine_LeavesPasswordFreeLineUnchanged()
    {
        Assert.Equal("步骤 1/3 完成", LogRedactor.RedactLine("步骤 1/3 完成"));
        Assert.Equal("connect ok, query ok", LogRedactor.RedactLine("connect ok, query ok"));
    }
}
