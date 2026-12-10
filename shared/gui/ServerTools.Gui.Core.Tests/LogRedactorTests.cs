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

    // 并入的 aoto 模式（超集）：-NewPass 引号/无引号、-Pass/-IpmiPass 双引号、
    // pass(?:word)?=、cifs://、JSON 口令字段。
    [Theory]
    [InlineData("-NewPass 'a b'", "-NewPass ***")]
    [InlineData("-NewPass \"a b\"", "-NewPass ***")]
    [InlineData("-NewPass raw", "-NewPass ***")]
    [InlineData("-Pass \"quoted\"", "-Pass ***")]
    [InlineData("-IpmiPass \"quoted\"", "-IpmiPass ***")]
    [InlineData("password=secret123", "***")]
    [InlineData("Password=secret123", "***")]
    [InlineData("pass=p@ss!", "***")]
    [InlineData("cifs://user:pw@10.0.0.5/share", "***10.0.0.5/share")]
    [InlineData("{\"password\":\"p@ss!\"}", "{***}")]
    [InlineData("{\"newPassword\":\"p@ss!\"}", "{***}")]
    public void RedactLine_MasksMergedAotoPatterns(string line, string expected)
        => Assert.Equal(expected, LogRedactor.RedactLine(line));

    [Fact]
    public void RedactLine_MergedPatterns_NoPlaintextResidue()
    {
        var result = LogRedactor.RedactLine(
            "-NewPass 'OldPass1' password=NewPass2 cifs://u:s3cret@host {\"password\":\"JsonPw\"}");

        Assert.DoesNotContain("OldPass1", result);
        Assert.DoesNotContain("NewPass2", result);
        Assert.DoesNotContain("s3cret", result);
        Assert.DoesNotContain("JsonPw", result);
    }

    // aoto 契约：无引号 PowerShell 变量引用（$env:）原样保留，供日志保留"用了哪个变量"的可见性。
    [Theory]
    [InlineData("-Pass $env:VAR")]
    [InlineData("-NewPass $env:VAR")]
    [InlineData("-IpmiPass $env:VAR")]
    public void RedactLine_KeepsPowerShellEnvReferenceUntouched(string line)
        => Assert.Equal(line, LogRedactor.RedactLine(line));

    // 含 $ 的真实口令仍须完整打码、不留明文残片（不得在 $ 处截断留尾巴）。
    [Theory]
    [InlineData("-Pass a$b", "-Pass ***")]
    [InlineData("-NewPass a$b", "-NewPass ***")]
    [InlineData("-Pass p@ss$word", "-Pass ***")]
    public void RedactLine_DollarEmbeddedSecretFullyMasked(string line, string expected)
        => Assert.Equal(expected, LogRedactor.RedactLine(line));

    // 抄录 aoto 的 KeepsPowerShellEnvReferenceUntouched 以固化跨实现契约。
    [Fact]
    public void KeepsPowerShellEnvReferenceUntouched()
    {
        const string text = "-Pass $env:AOTO_GUI_SECRET";
        Assert.Equal(text, LogRedactor.Redact(text));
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
