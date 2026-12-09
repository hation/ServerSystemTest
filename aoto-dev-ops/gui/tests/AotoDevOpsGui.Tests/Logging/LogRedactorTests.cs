using AotoDevOpsGui.Core.Logging;

namespace AotoDevOpsGui.Tests.Logging;

public class LogRedactorTests
{
    [Theory]
    [InlineData("-Pass 'secret'", "secret")]
    [InlineData("-NewPass 'n3w'", "n3w")]
    [InlineData("cifs://user:p%40ss@10.0.0.1/share/a.iso", "p%40ss")]
    [InlineData("https://bmc/redfish?user=admin&pass=v3ry&type=login", "v3ry")]
    public void RedactsSecrets(string input, string secret)
    {
        var output = LogRedactor.Redact(input);

        Assert.DoesNotContain(secret, output);
        Assert.Contains("***", output);
    }

    [Fact]
    public void KeepsTextWithoutSecretsUnchanged()
    {
        const string text = "install -Plan C:\\plan\\plan-1.json -Concurrency 8 -InstallTimeoutSec 3600";

        Assert.Equal(text, LogRedactor.Redact(text));
    }

    [Fact]
    public void HandlesNullAndEmpty()
    {
        Assert.Equal(string.Empty, LogRedactor.Redact(string.Empty));
        Assert.Null(LogRedactor.Redact(null!));
    }
}
