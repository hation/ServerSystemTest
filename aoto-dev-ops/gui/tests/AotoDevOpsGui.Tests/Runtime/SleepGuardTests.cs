using AotoDevOpsGui.Core.Runtime;

namespace AotoDevOpsGui.Tests.Runtime;

public sealed class SleepGuardTests
{
    [Fact]
    public void NonWindowsIsNoOpAndDoesNotThrow()
    {
        using var guard = new SleepGuard(isWindows: false);

        Assert.False(guard.IsActive);
    }

    [Fact]
    public void DisposeIsIdempotent()
    {
        var guard = new SleepGuard(isWindows: false);

        guard.Dispose();
        guard.Dispose();

        Assert.False(guard.IsActive);
    }
}
