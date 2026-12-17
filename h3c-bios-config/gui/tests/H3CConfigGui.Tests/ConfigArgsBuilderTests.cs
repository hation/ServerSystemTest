using H3CConfigGui.Core;

namespace H3CConfigGui.Tests;

/// <summary>ConfigArgsBuilder：ps1 参数装配（-Base/-User/-Pass/-Action/.../-Json/-Yes/-OutDir）+ -Pass 打码。</summary>
public class ConfigArgsBuilderTests
{
    [Fact]
    public void Preview_AssemblesFixedOrderAndQuotesValues()
    {
        var s = ConfigArgsBuilder.Preview("https://10.0.0.10", "admin", "pwd 123",
            @"C:\data\cfg file.json", @"C:\out dir").ToCommandLine();

        Assert.Equal(
            @"-Base https://10.0.0.10 -User admin -Pass 'pwd 123' -Action Preview -ConfigPath 'C:\data\cfg file.json' -Json -Yes -OutDir 'C:\out dir'",
            s);
    }

    [Fact]
    public void Preview_EmptyBaseUserPassAndConfigPath_Omitted()
    {
        var s = ConfigArgsBuilder.Preview("", "", "", null, @"C:\out").ToCommandLine();

        Assert.Equal(@"-Action Preview -Json -Yes -OutDir C:\out", s);
    }

    [Fact]
    public void Preview_ValueWithSingleQuote_DoublesQuote()
    {
        var s = ConfigArgsBuilder.Preview("https://10.0.0.10", "admin", "p'wd x", null, @"C:\out").ToCommandLine();

        Assert.Equal(@"-Base https://10.0.0.10 -User admin -Pass 'p''wd x' -Action Preview -Json -Yes -OutDir C:\out", s);
    }

    [Fact]
    public void Apply_WithReboot_IncludesBackupAndTimeout()
    {
        var s = ConfigArgsBuilder.Apply("https://10.0.0.10", "admin", "pwd 123",
            @"C:\data\cfg file.json", @"C:\bak\b file.json", @"C:\out", reboot: true, rebootTimeoutSec: 120).ToCommandLine();

        Assert.Equal(
            @"-Base https://10.0.0.10 -User admin -Pass 'pwd 123' -Action Apply -ConfigPath 'C:\data\cfg file.json' -BackupPath 'C:\bak\b file.json' -Reboot -RebootTimeoutSec 120 -Json -Yes -OutDir C:\out",
            s);
    }

    [Fact]
    public void Apply_WithoutReboot_OmitsRebootAndTimeout()
    {
        var s = ConfigArgsBuilder.Apply("https://10.0.0.10", "admin", "pwd", @"C:\cfg.json", @"C:\b.json", @"C:\out", reboot: false).ToCommandLine();

        Assert.Equal(
            @"-Base https://10.0.0.10 -User admin -Pass pwd -Action Apply -ConfigPath C:\cfg.json -BackupPath C:\b.json -Json -Yes -OutDir C:\out",
            s);
    }

    [Fact]
    public void Snapshot_AssemblesJsonYes()
    {
        var s = ConfigArgsBuilder.Snapshot("https://10.0.0.10", "admin", "", @"C:\out").ToCommandLine();

        Assert.Equal(@"-Base https://10.0.0.10 -User admin -Action Snapshot -Json -Yes -OutDir C:\out", s);
    }

    [Fact]
    public void Restore_DefaultFlags_OmitSwitches()
    {
        var s = ConfigArgsBuilder.Restore("https://10.0.0.10", "admin", "pwd",
            @"C:\snap\snap file.json", @"C:\out").ToCommandLine();

        Assert.Equal(
            @"-Base https://10.0.0.10 -User admin -Pass pwd -Action Restore -SnapshotPath 'C:\snap\snap file.json' -Json -Yes -OutDir C:\out",
            s);
        Assert.DoesNotContain("-IncludeAccounts", s);
        Assert.DoesNotContain("-AllowIrreversible", s);
    }

    [Fact]
    public void Restore_ExplicitTrue_EmitsBothSwitches()
    {
        var s = ConfigArgsBuilder.Restore("https://10.0.0.10", "admin", "pwd", @"C:\snap.json", @"C:\out",
            includeAccounts: true, allowIrreversible: true).ToCommandLine();

        Assert.Equal(
            @"-Base https://10.0.0.10 -User admin -Pass pwd -Action Restore -SnapshotPath C:\snap.json -IncludeAccounts -AllowIrreversible -Json -Yes -OutDir C:\out",
            s);
    }

    [Fact]
    public void Discover_MultipleRanges_CommaJoinedInOneQuotedArg()
    {
        var s = ConfigArgsBuilder.Discover("admin", "pwd 123",
            new[] { "192.168.1.0/24", "10.0.0.0/24" }, @"C:\out").ToCommandLine();

        Assert.Equal(
            @"-User admin -Pass 'pwd 123' -ScanRanges '192.168.1.0/24,10.0.0.0/24' -Json -Yes -OutDir C:\out",
            s);
    }

    [Fact]
    public void Discover_EmptyPassAndNoRanges_Omitted()
    {
        var s = ConfigArgsBuilder.Discover("admin", null, Array.Empty<string>(), @"C:\out").ToCommandLine();

        Assert.Equal(@"-User admin -Json -Yes -OutDir C:\out", s);
    }

    [Fact]
    public void Discover_ThreeArgOverload_EquivalentToFourArgWithoutPass()
    {
        var s = ConfigArgsBuilder.Discover("admin", new[] { "192.168.1.0/24", "10.0.0.0/24" }, @"C:\out").ToCommandLine();

        Assert.Equal(
            @"-User admin -ScanRanges '192.168.1.0/24,10.0.0.0/24' -Json -Yes -OutDir C:\out",
            s);
        Assert.DoesNotContain("-Pass", s);
    }

    [Fact]
    public void SessionCacheClear_AssemblesActionClear()
    {
        var s = ConfigArgsBuilder.SessionCacheClear(@"C:\out").ToCommandLine();

        Assert.Equal(@"-Action Clear -Json -OutDir C:\out", s);
    }

    [Fact]
    public void SessionCacheRemove_AssemblesHostAndUser()
    {
        var s = ConfigArgsBuilder.SessionCacheRemove("https://10.0.0.10", "admin", @"C:\out").ToCommandLine();

        Assert.Equal(@"-Action Remove -Base https://10.0.0.10 -User admin -Json -OutDir C:\out", s);
    }

    [Fact]
    public void Redact_MasksPassValue()
    {
        var line = @"> C:\app\H3C-Config.ps1 -Base https://10.0.0.10 -User admin -Pass 'pwd 123' -Yes -OutDir C:\out";

        Assert.Equal(
            @"> C:\app\H3C-Config.ps1 -Base https://10.0.0.10 -User admin -Pass *** -Yes -OutDir C:\out",
            ConfigArgsBuilder.Redact(line));
    }

    /// <summary>设置/还原两个等待环境变量（用例结束必定还原，避免污染同集合其它用例）。</summary>
    private static void WithWaitEnv(string? writeRetry, string? poll, Action action)
    {
        var oldWrite = Environment.GetEnvironmentVariable("H3C_BIOS_WRITE_RETRY_SLEEP");
        var oldPoll = Environment.GetEnvironmentVariable("H3C_REBOOT_POLL_INTERVAL_S");
        try
        {
            Environment.SetEnvironmentVariable("H3C_BIOS_WRITE_RETRY_SLEEP", writeRetry);
            Environment.SetEnvironmentVariable("H3C_REBOOT_POLL_INTERVAL_S", poll);
            action();
        }
        finally
        {
            Environment.SetEnvironmentVariable("H3C_BIOS_WRITE_RETRY_SLEEP", oldWrite);
            Environment.SetEnvironmentVariable("H3C_REBOOT_POLL_INTERVAL_S", oldPoll);
        }
    }

    [Fact]
    public void Snapshot_NoWaitEnvVars_OmitsWaitArgs()
    {
        WithWaitEnv(null, null, () =>
        {
            var s = ConfigArgsBuilder.Snapshot("https://10.0.0.10", "admin", "pwd", @"C:\out").ToCommandLine();

            Assert.Equal(@"-Base https://10.0.0.10 -User admin -Pass pwd -Action Snapshot -Json -Yes -OutDir C:\out", s);
            Assert.DoesNotContain("-WriteRetrySleepSec", s);
            Assert.DoesNotContain("-RebootPollIntervalSec", s);
        });
    }

    [Fact]
    public void Restore_NoWaitEnvVars_OmitsWaitArgs()
    {
        WithWaitEnv(null, null, () =>
        {
            var s = ConfigArgsBuilder.Restore("https://10.0.0.10", "admin", "pwd", @"C:\snap.json", @"C:\out").ToCommandLine();

            Assert.DoesNotContain("-WriteRetrySleepSec", s);
            Assert.DoesNotContain("-RebootPollIntervalSec", s);
        });
    }

    [Fact]
    public void Snapshot_ValidWaitEnvVars_PassedThrough()
    {
        WithWaitEnv("5", "3", () =>
        {
            var s = ConfigArgsBuilder.Snapshot("https://10.0.0.10", "admin", "pwd", @"C:\out").ToCommandLine();

            Assert.Equal(
                @"-Base https://10.0.0.10 -User admin -Pass pwd -Action Snapshot -WriteRetrySleepSec 5 -RebootPollIntervalSec 3 -Json -Yes -OutDir C:\out",
                s);
        });
    }

    [Fact]
    public void Restore_ValidWaitEnvVars_PassedThrough()
    {
        WithWaitEnv("5", "3", () =>
        {
            var s = ConfigArgsBuilder.Restore("https://10.0.0.10", "admin", "pwd", @"C:\snap.json", @"C:\out").ToCommandLine();

            Assert.Equal(
                @"-Base https://10.0.0.10 -User admin -Pass pwd -Action Restore -SnapshotPath C:\snap.json -WriteRetrySleepSec 5 -RebootPollIntervalSec 3 -Json -Yes -OutDir C:\out",
                s);
        });
    }

    [Fact]
    public void Snapshot_InvalidWaitEnvVars_Omitted()
    {
        WithWaitEnv("abc", "0", () =>
        {
            var s = ConfigArgsBuilder.Snapshot("https://10.0.0.10", "admin", "pwd", @"C:\out").ToCommandLine();

            Assert.DoesNotContain("-WriteRetrySleepSec", s);
            Assert.DoesNotContain("-RebootPollIntervalSec", s);
        });
    }

    // ---- PsArgs 双形态：常驻会话协议用的 JSON 参数对象（键 = 不含 '-' 的 ps1 参数名） ----
    [Fact]
    public void Apply_ToJsonArgs_SwitchesAreBoolAndNamesHaveNoDash()
    {
        var args = ConfigArgsBuilder.Apply("https://10.0.0.10", "admin", "pwd", @"C:\cfg.json", @"C:\b.json",
            @"C:\out", reboot: true, rebootTimeoutSec: 120).ToJsonArgs();

        Assert.Equal(true, args["Reboot"]);
        Assert.Equal("120", args["RebootTimeoutSec"]);
        Assert.Equal(true, args["Yes"]);
        Assert.Equal(@"C:\b.json", args["BackupPath"]);
        foreach (var key in args.Keys) { Assert.DoesNotContain("-", key); }
    }

    [Fact]
    public void Discover_ToJsonArgs_ScanRangesStaysSingleCommaJoinedString()
    {
        var args = ConfigArgsBuilder.Discover("admin", "pwd", new[] { "192.168.1.0/24", "10.0.0.0/24" }, @"C:\out")
            .ToJsonArgs();

        // 脚本按逗号拆分单参数，协议侧保持同样的单字符串形态（不能改成数组）
        Assert.Equal("192.168.1.0/24,10.0.0.0/24", args["ScanRanges"]);
    }
}
