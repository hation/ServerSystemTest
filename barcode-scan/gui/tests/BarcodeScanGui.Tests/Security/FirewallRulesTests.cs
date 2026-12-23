using BarcodeScanGui.Core.Security;

namespace BarcodeScanGui.Tests.Security;

/// <summary>
/// 只测纯逻辑：规则名、命令拼装、show 结果解析，以及用假执行器验证幂等/失败不抛。
/// 真实 netsh 调用由手动验收覆盖，xUnit 里绝不执行。
/// </summary>
public class FirewallRulesTests
{
    private sealed class FakeRunner : INetshRunner
    {
        public List<string> Commands { get; } = new();

        public Func<string, NetshResult> Handler { get; set; } = _ => new NetshResult(0, string.Empty);

        public NetshResult Run(string arguments)
        {
            Commands.Add(arguments);
            return Handler(arguments);
        }
    }

    private static NetshResult Present(string output = "Rule Name: BarcodeScan-8765") => new(0, output);

    private static NetshResult Missing() => new(1, "No rules match the specified criteria.");

    [Fact]
    public void RuleName_UsesFixedPrefixAndPort()
    {
        Assert.Equal("BarcodeScan-8765", FirewallRules.RuleName(8765));
        Assert.Equal("BarcodeScan-8765", FirewallRules.RuleName(8765));
    }

    [Fact]
    public void BuildAddArguments_ContainsSilentInboundTcpRule()
    {
        var arguments = FirewallRules.BuildAddArguments(8765);

        Assert.Contains("advfirewall firewall add rule", arguments);
        Assert.Contains("name=\"BarcodeScan-8765\"", arguments);
        Assert.Contains("dir=in", arguments);
        Assert.Contains("action=allow", arguments);
        Assert.Contains("protocol=TCP", arguments);
        Assert.Contains("localport=8765", arguments);
    }

    [Fact]
    public void BuildShowAndDeleteArguments_TargetSameRuleName()
    {
        Assert.Equal(
            "advfirewall firewall show rule name=\"BarcodeScan-8765\"",
            FirewallRules.BuildShowArguments(8765));
        Assert.Equal(
            "advfirewall firewall delete rule name=\"BarcodeScan-8765\"",
            FirewallRules.BuildDeleteArguments(8765));
    }

    [Theory]
    [InlineData(0, "Rule Name: BarcodeScan-8765", true)]
    [InlineData(1, "No rules match the specified criteria.", false)]
    [InlineData(0, "No rules match the specified criteria.", false)]
    [InlineData(1, "没有与指定标准相匹配的规则。", false)]
    [InlineData(0, null, true)]
    public void ParseExists_ReliesOnExitCodeAndMissingMarker(int exitCode, string? output, bool expected)
    {
        Assert.Equal(expected, FirewallRules.ParseExists(exitCode, output));
    }

    [Fact]
    public void EnsureInboundRule_ExistingRule_DoesNotAddAgain()
    {
        var runner = new FakeRunner { Handler = _ => Present() };

        var result = FirewallRules.EnsureInboundRule(8765, runner);

        Assert.True(result.Success);
        Assert.False(result.Changed);
        Assert.Single(runner.Commands);
        Assert.Equal(FirewallRules.BuildShowArguments(8765), runner.Commands[0]);
    }

    [Fact]
    public void EnsureInboundRule_MissingRule_AddsOnceAndIsIdempotentOnSecondCall()
    {
        var present = false;
        var runner = new FakeRunner
        {
            Handler = arguments =>
            {
                if (arguments.Contains("show rule", StringComparison.Ordinal))
                {
                    return present ? Present() : Missing();
                }

                present = true;
                return new NetshResult(0, "Ok.");
            },
        };

        var first = FirewallRules.EnsureInboundRule(8765, runner);
        var second = FirewallRules.EnsureInboundRule(8765, runner);

        Assert.True(first.Success);
        Assert.True(first.Changed);
        Assert.True(second.Success);
        Assert.False(second.Changed);
        Assert.Equal(1, runner.Commands.Count(a => a.Contains("add rule", StringComparison.Ordinal)));
    }

    [Fact]
    public void EnsureInboundRule_AddFails_ReturnsFailureWithoutThrowing()
    {
        var runner = new FakeRunner
        {
            Handler = arguments => arguments.Contains("show rule", StringComparison.Ordinal)
                ? Missing()
                : new NetshResult(1, "The parameter is incorrect.\r\nline2"),
        };

        var result = FirewallRules.EnsureInboundRule(8765, runner);

        Assert.False(result.Success);
        Assert.False(result.Changed);
        Assert.Contains("The parameter is incorrect.", result.Message);
    }

    [Fact]
    public void EnsureInboundRule_InvalidPort_ReturnsFailureAndRunsNoCommands()
    {
        var runner = new FakeRunner();

        Assert.False(FirewallRules.EnsureInboundRule(0, runner).Success);
        Assert.False(FirewallRules.EnsureInboundRule(70000, runner).Success);
        Assert.False(FirewallRules.EnsureInboundRule(-1, runner).Success);
        Assert.Empty(runner.Commands);
    }

    [Fact]
    public void RemoveRule_MissingRule_DoesNotDeleteAnything()
    {
        var runner = new FakeRunner { Handler = _ => Missing() };

        var result = FirewallRules.RemoveRule(8765, runner);

        Assert.True(result.Success);
        Assert.False(result.Changed);
        Assert.Single(runner.Commands);
    }

    [Fact]
    public void RemoveRule_ExistingRule_RunsDelete()
    {
        var deleted = false;
        var runner = new FakeRunner
        {
            Handler = arguments =>
            {
                if (arguments.Contains("show rule", StringComparison.Ordinal))
                {
                    return deleted ? Missing() : Present();
                }

                deleted = true;
                return new NetshResult(0, "Ok.");
            },
        };

        var result = FirewallRules.RemoveRule(8765, runner);

        Assert.True(result.Success);
        Assert.True(result.Changed);
        Assert.Contains(FirewallRules.BuildDeleteArguments(8765), runner.Commands);
    }

    [Fact]
    public void RemoveRule_DeleteFails_ReturnsFailureWithoutThrowing()
    {
        var runner = new FakeRunner
        {
            Handler = arguments => arguments.Contains("show rule", StringComparison.Ordinal)
                ? Present()
                : new NetshResult(1, "Access is denied."),
        };

        var result = FirewallRules.RemoveRule(8765, runner);

        Assert.False(result.Success);
        Assert.Contains("Access is denied.", result.Message);
    }

    [Theory]
    [InlineData(0, false)]
    [InlineData(1, true)]
    [InlineData(65535, true)]
    [InlineData(-1, false)]
    [InlineData(65536, false)]
    public void IsValidPort_AcceptsInclusiveRange(int port, bool expected)
    {
        Assert.Equal(expected, FirewallRules.IsValidPort(port));
    }
}
