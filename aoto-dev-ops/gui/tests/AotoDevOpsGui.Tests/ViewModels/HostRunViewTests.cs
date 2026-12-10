using AotoDevOpsGui.Core.Models;
using AotoDevOpsGui.Core.ViewModels;

namespace AotoDevOpsGui.Tests.ViewModels;

public sealed class HostRunViewTests
{
    [Fact]
    public void MissingTimestampsAndEvidenceFallBackToDash()
    {
        var view = HostRunView.From(
            new PlanHost { Ip = "10.0.0.1", Allowed = true },
            new StatusHostResult { Ip = "10.0.0.1", State = "DONE", Attempts = 1 },
            journal: null);

        Assert.Equal("-", view.StartedAt);
        Assert.Equal("-", view.FinishedAt);
        Assert.Equal("-", view.Evidence);
        Assert.Equal("-", view.Reason);
        Assert.Equal("10.0.0.1", view.Ip);
        Assert.Equal("完成", view.StateText);
        Assert.Equal("1", view.Attempts);
    }

    [Fact]
    public void JournalProvidesTimestampsAndEvidence()
    {
        var journal = new JournalEntry
        {
            Ip = "10.0.0.2",
            State = "INSTALLING",
            StartedAt = "2026-12-10 10:00:00",
            FinishedAt = "2026-12-10 10:05:00",
            Evidence = "smb://evidence/10.0.0.2",
            Attempt = 2,
        };

        var view = HostRunView.From(
            new PlanHost { Ip = "10.0.0.2", Allowed = true },
            status: null,
            journal);

        Assert.Equal("2026-12-10 10:00:00", view.StartedAt);
        Assert.Equal("2026-12-10 10:05:00", view.FinishedAt);
        Assert.Equal("smb://evidence/10.0.0.2", view.Evidence);
        Assert.Equal("安装中", view.StateText);
        Assert.Equal("2", view.Attempts);
    }

    [Fact]
    public void DoneUnverifiedIsDistinctFromDone()
    {
        var unverified = HostRunView.From(
            new PlanHost { Ip = "10.0.0.3", Allowed = true },
            new StatusHostResult { Ip = "10.0.0.3", State = "DONE_UNVERIFIED" },
            journal: null);

        Assert.True(unverified.IsUnverified);
        Assert.False(unverified.IsFailed);
        Assert.Equal("完成（未验证）", unverified.StateText);
    }

    [Fact]
    public void FailedStateSetsFailedFlag()
    {
        var failed = HostRunView.From(
            new PlanHost { Ip = "10.0.0.4", Allowed = true },
            new StatusHostResult { Ip = "10.0.0.4", State = "FAILED", Reason = "install failed" },
            journal: null);

        Assert.True(failed.IsFailed);
        Assert.False(failed.IsUnverified);
        Assert.Equal("失败", failed.StateText);
        Assert.Equal("install failed", failed.Reason);
    }

    [Fact]
    public void ReasonIsRedacted()
    {
        var view = HostRunView.From(
            new PlanHost { Ip = "10.0.0.5", Allowed = true },
            new StatusHostResult { Ip = "10.0.0.5", State = "FAILED", Reason = "cmd -Pass 'SENTINEL-SECRET' failed" },
            journal: null);

        Assert.DoesNotContain("SENTINEL-SECRET", view.Reason, StringComparison.Ordinal);
        Assert.Contains("***", view.Reason, StringComparison.Ordinal);
    }

    [Fact]
    public void EvidenceIsRedacted()
    {
        var view = HostRunView.From(
            new PlanHost { Ip = "10.0.0.10", Allowed = true },
            status: null,
            new JournalEntry
            {
                Ip = "10.0.0.10",
                State = "FAILED",
                Evidence = "setup -Pass 'SENTINEL-SECRET' --evidence out.txt",
            });

        Assert.DoesNotContain("SENTINEL-SECRET", view.Evidence, StringComparison.Ordinal);
        Assert.Contains("***", view.Evidence, StringComparison.Ordinal);
    }

    [Fact]
    public void StatusTakesPrecedenceOverJournalAndPlan()
    {
        var view = HostRunView.From(
            new PlanHost { Ip = "10.0.0.6", Hostname = "plan-host", State = "PENDING", Reason = "plan-reason" },
            new StatusHostResult { Ip = "10.0.0.6", Hostname = "status-host", State = "DONE", Reason = "status-reason", Attempts = 3 },
            new JournalEntry { Ip = "10.0.0.6", State = "INSTALLING", Reason = "journal-reason", Attempt = 1 });

        Assert.Equal("status-host", view.Hostname);
        Assert.Equal("DONE", view.State);
        Assert.Equal("status-reason", view.Reason);
        Assert.Equal("3", view.Attempts);
    }

    [Fact]
    public void FallsBackToJournalThenPlanWhenStatusMissing()
    {
        var fromJournal = HostRunView.From(
            new PlanHost { Ip = "10.0.0.7", Hostname = "plan-host", State = "PENDING" },
            status: null,
            new JournalEntry { Ip = "10.0.0.7", State = "INSTALLING", Reason = "journal-reason", Attempt = 2 });

        Assert.Equal("INSTALLING", fromJournal.State);
        Assert.Equal("plan-host", fromJournal.Hostname);
        Assert.Equal("journal-reason", fromJournal.Reason);

        var fromPlan = HostRunView.From(
            new PlanHost { Ip = "10.0.0.8", State = "SKIPPED", Reason = "not-allowed" },
            status: null,
            journal: null);

        Assert.Equal("SKIPPED", fromPlan.State);
        Assert.Equal("跳过", fromPlan.StateText);
        Assert.Equal("not-allowed", fromPlan.Reason);
    }

    [Fact]
    public void EmptyEverythingFallsBackToDash()
    {
        var view = HostRunView.From(
            new PlanHost { Ip = "10.0.0.9" },
            status: null,
            journal: null);

        Assert.Equal("-", view.StateText);
        Assert.Equal("-", view.Attempts);
        Assert.Equal("-", view.Hostname);
        Assert.Equal("-", view.Reason);
        Assert.False(view.IsFailed);
        Assert.False(view.IsUnverified);
    }
}
