using AotoDevOpsGui.Core.Cli;

namespace AotoDevOpsGui.Tests.Cli;

public sealed class CliArgBuilderTests
{
    private readonly CliArgBuilder _builder = new();

    [Fact]
    public void BrandsJoinedAsSingleValue()
    {
        var args = _builder.BuildDiscover("admin", new[] { "H3C", "XorcoreBMC" });

        Assert.Contains("-Brands", args);
        Assert.Contains("H3C,XorcoreBMC", args);
        Assert.Single(args, a => a == "-Brands");
        Assert.Contains("-Json", args);
    }

    [Fact]
    public void DiscoverOmitsBrandsWhenListIsEmpty()
    {
        var args = _builder.BuildDiscover("admin", Array.Empty<string>());

        Assert.DoesNotContain("-Brands", args);
        Assert.Contains("-User", args);
        Assert.Contains("admin", args);
    }

    [Fact]
    public void BuildDiscover_IncludesRangesPortsTimeoutAndOmitsBrands()
    {
        var args = _builder.BuildDiscover("admin", brands: null, subnets: "10.9.9.0/24", ports: "443,80", timeoutSec: 90);

        Assert.Contains("-Subnets", args);
        Assert.Contains("10.9.9.0/24", args);
        Assert.Contains("-Ports", args);
        Assert.Contains("443,80", args);
        Assert.Contains("-TimeoutSec", args);
        Assert.Contains("90", args);
        Assert.DoesNotContain("-Brands", args);
        Assert.Equal("-Json", args[^1]);
    }

    [Fact]
    public void BuildDiscover_OmitsOptionalArgsWhenNull()
    {
        var args = _builder.BuildDiscover("admin", brands: null);

        Assert.Contains("-User", args);
        Assert.Contains("admin", args);
        Assert.DoesNotContain("-Subnets", args);
        Assert.DoesNotContain("-Ports", args);
        Assert.DoesNotContain("-TimeoutSec", args);
        Assert.DoesNotContain("-Brands", args);
        Assert.Equal("-Json", args[^1]);
    }

    [Fact]
    public void DiscoverRequiresUser()
    {
        Assert.Throws<CliValidationException>(() => _builder.BuildDiscover("  ", Array.Empty<string>()));
    }

    [Fact]
    public void RetryForcesOnlyFailedAndTimeout()
    {
        var args = _builder.BuildRetry(@"C:\p\plan.json", 4, 1800, yes: true, stopOnError: false);

        Assert.Contains("-OnlyFailed", args);
        Assert.Contains("-InstallTimeoutSec", args);
        Assert.Contains("1800", args);
        Assert.Contains("-Yes", args);
        Assert.DoesNotContain("-StopOnError", args);
        Assert.Contains("-Json", args);
    }

    [Fact]
    public void InstallAddsOptionalSwitches()
    {
        var args = _builder.BuildInstall("plan.json", 8, 3600, yes: true, onlyFailed: true, stopOnError: true);

        Assert.Contains("-Yes", args);
        Assert.Contains("-OnlyFailed", args);
        Assert.Contains("-StopOnError", args);
        Assert.Contains("8", args);
        Assert.Contains("3600", args);
        Assert.Contains("-Json", args);
    }

    [Fact]
    public void InstallWithoutSwitchesOmitsThem()
    {
        var args = _builder.BuildInstall("plan.json", 1, 60, yes: false, onlyFailed: false, stopOnError: false);

        Assert.DoesNotContain("-Yes", args);
        Assert.DoesNotContain("-OnlyFailed", args);
        Assert.DoesNotContain("-StopOnError", args);
    }

    [Fact]
    public void PathsAreAbsolute()
    {
        var args = _builder.BuildStatus("relative/plan.json");

        Assert.Contains(Path.GetFullPath("relative/plan.json"), args);
    }

    [Fact]
    public void PrepareOmitsOptionalFilesWhenBlank()
    {
        var args = _builder.BuildPrepare("windows", "iso/a.iso", "hosts.csv", "out", null, "  ");

        Assert.Contains(Path.GetFullPath("iso/a.iso"), args);
        Assert.Contains(Path.GetFullPath("hosts.csv"), args);
        Assert.Contains(Path.GetFullPath("out"), args);
        Assert.DoesNotContain("-Profile", args);
        Assert.DoesNotContain("-CredentialsFile", args);
        Assert.Contains("-Json", args);
    }

    [Fact]
    public void PrepareAddsOptionalPathsWhenProvided()
    {
        var args = _builder.BuildPrepare("Kylin", "iso/a.iso", "hosts.csv", "out", "profile.json", "creds.json");

        Assert.Contains(Path.GetFullPath("profile.json"), args);
        Assert.Contains(Path.GetFullPath("creds.json"), args);
    }

    [Fact]
    public void CleanupUsesAbsolutePlanAndYes()
    {
        var args = _builder.BuildCleanup("plan.json", yes: true);

        Assert.Contains(Path.GetFullPath("plan.json"), args);
        Assert.Contains("-Yes", args);
        Assert.Contains("-Json", args);
    }

    [Fact]
    public void BmcAccountRequiresYesAndKeepsSecretsOutOfArguments()
    {
        var args = _builder.BuildBmcAccount("plan.json", "EnsureOps", "ops", "Administrator", yes: true);

        Assert.Contains("-Yes", args);
        Assert.Contains("-Action", args);
        Assert.Contains("EnsureOps", args);
        Assert.Contains("-User", args);
        Assert.Contains("ops", args);
        Assert.DoesNotContain("-Pass", args);
        Assert.DoesNotContain("-NewPass", args);
        Assert.Contains("-Json", args);

        Assert.Throws<CliValidationException>(
            () => _builder.BuildBmcAccount("plan.json", "EnsureOps", "ops", "Administrator", yes: false));
    }

    [Fact]
    public void ConcurrencyMustBePositive()
    {
        Assert.Throws<CliValidationException>(
            () => _builder.BuildInstall("p.json", 0, 3600, false, false, false));
        Assert.Throws<CliValidationException>(
            () => _builder.BuildRetry("p.json", -1, 3600, false, false));
    }

    [Fact]
    public void TimeoutBelowSixtyThrows()
    {
        Assert.Throws<CliValidationException>(
            () => _builder.BuildInstall("p.json", 1, 59, false, false, false));
    }

    [Fact]
    public void BuildInstall_WithNfsHostExe_AddsAbsolutePathBeforeJson()
    {
        var args = _builder.BuildInstall(
            "plan.json", 2, 3600, yes: true, onlyFailed: true, stopOnError: true, nfsHostExe: "bin/Aoto-DevOps-Gui.exe");

        var flagIndex = args.ToList().IndexOf("-NfsHostExe");
        Assert.True(flagIndex >= 0, "应包含 -NfsHostExe");
        Assert.Equal(Path.GetFullPath("bin/Aoto-DevOps-Gui.exe"), args[flagIndex + 1]);
        Assert.Equal("-Json", args[^1]);
        Assert.True(flagIndex + 1 < args.Count - 1, "-NfsHostExe 及其值必须位于 -Json 之前");
    }

    [Fact]
    public void BuildInstall_WithoutNfsHostExe_KeepsExistingArgumentSequence()
    {
        var args = _builder.BuildInstall(@"C:\p\plan.json", 4, 1800, yes: true, onlyFailed: true, stopOnError: true);

        Assert.Equal(
            new[]
            {
                "-Plan", @"C:\p\plan.json", "-Concurrency", "4", "-InstallTimeoutSec", "1800",
                "-Yes", "-StopOnError", "-OnlyFailed", "-Json",
            },
            args);
        Assert.DoesNotContain("-NfsHostExe", args);
    }

    [Fact]
    public void BuildInstall_BlankNfsHostExe_OmitsArg()
    {
        var args = _builder.BuildInstall("plan.json", 1, 60, yes: false, onlyFailed: false, stopOnError: false, nfsHostExe: "  ");

        Assert.DoesNotContain("-NfsHostExe", args);
    }

    [Fact]
    public void BuildRetry_WithNfsHostExe_AddsAbsolutePathBeforeJson()
    {
        var args = _builder.BuildRetry(
            @"C:\p\plan.json", 4, 1800, yes: true, stopOnError: true, nfsHostExe: @"C:\aoto-dev-ops-gui\Aoto-DevOps-Gui.exe");

        var flagIndex = args.ToList().IndexOf("-NfsHostExe");
        Assert.True(flagIndex >= 0, "应包含 -NfsHostExe");
        Assert.Equal(@"C:\aoto-dev-ops-gui\Aoto-DevOps-Gui.exe", args[flagIndex + 1]);
        Assert.Equal("-Json", args[^1]);
        Assert.True(flagIndex + 1 < args.Count - 1, "-NfsHostExe 及其值必须位于 -Json 之前");
        Assert.Contains("-OnlyFailed", args);
        Assert.True(args.ToList().IndexOf("-OnlyFailed") < args.Count - 1);
    }

    [Fact]
    public void BuildRetry_WithoutNfsHostExe_KeepsExistingArgumentSequence()
    {
        var args = _builder.BuildRetry(@"C:\p\plan.json", 4, 1800, yes: true, stopOnError: false);

        Assert.Equal(
            new[]
            {
                "-Plan", @"C:\p\plan.json", "-Concurrency", "4", "-InstallTimeoutSec", "1800",
                "-Yes", "-OnlyFailed", "-Json",
            },
            args);
        Assert.DoesNotContain("-NfsHostExe", args);
    }

    [Fact]
    public void PrepareWithTemplateAddsFlag()
    {
        var args = _builder.BuildPrepare(
            "kylin", "iso/a.iso", "hosts.csv", "out", null, null, "kylin-v10sp3-minimal");

        var flagIndex = args.ToList().IndexOf("-Template");
        Assert.True(flagIndex >= 0, "应包含 -Template");
        Assert.Equal("kylin-v10sp3-minimal", args[flagIndex + 1]);
        Assert.Equal("-Json", args[^1]);
        Assert.True(flagIndex + 1 < args.Count - 1, "-Template 及其值必须位于 -Json 之前");
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("   ")]
    public void PrepareOmitsTemplateWhenBlank(string? template)
    {
        var args = _builder.BuildPrepare("kylin", "iso/a.iso", "hosts.csv", "out", null, null, template);

        Assert.DoesNotContain("-Template", args);
        Assert.Equal("-Json", args[^1]);
    }
}
