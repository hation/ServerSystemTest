using AotoDevOpsGui.Core.Runtime;

namespace AotoDevOpsGui.Tests.Runtime;

public sealed class BusyCoordinatorTests
{
    [Fact]
    public void StartsNotBusy()
    {
        var coordinator = new BusyCoordinator();

        Assert.False(coordinator.IsBusy);
    }

    [Fact]
    public void TryBeginTakesExclusiveOwnership()
    {
        var coordinator = new BusyCoordinator();

        Assert.True(coordinator.TryBegin());
        Assert.True(coordinator.IsBusy);
        Assert.False(coordinator.TryBegin());
        Assert.True(coordinator.IsBusy);
    }

    [Fact]
    public void EndReleasesAndAllowsNextOwner()
    {
        var coordinator = new BusyCoordinator();
        Assert.True(coordinator.TryBegin());

        coordinator.End();

        Assert.False(coordinator.IsBusy);
        Assert.True(coordinator.TryBegin());
    }

    [Fact]
    public void EndWithoutOwnerIsNoOp()
    {
        var coordinator = new BusyCoordinator();
        var changes = 0;
        coordinator.BusyChanged += (_, _) => changes++;

        coordinator.End();
        coordinator.End();

        Assert.False(coordinator.IsBusy);
        Assert.Equal(0, changes);
    }

    [Fact]
    public void RaisesBusyChangedOnlyOnRealTransitions()
    {
        var coordinator = new BusyCoordinator();
        var changes = 0;
        coordinator.BusyChanged += (_, _) => changes++;

        coordinator.TryBegin();
        coordinator.TryBegin();
        coordinator.End();
        coordinator.End();

        Assert.Equal(2, changes);
    }
}
