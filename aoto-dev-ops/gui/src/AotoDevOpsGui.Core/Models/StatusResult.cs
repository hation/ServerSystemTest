namespace AotoDevOpsGui.Core.Models;

/// <summary><c>status -Json</c> 的输出。</summary>
public sealed class StatusResult
{
    public string PlanId { get; init; } = string.Empty;

    public string PlanPath { get; init; } = string.Empty;

    public int Total { get; init; }

    public int Done { get; init; }

    public int Failed { get; init; }

    public int Skipped { get; init; }

    public int JournalCount { get; init; }

    public IReadOnlyList<StatusHostResult> Hosts { get; init; } = Array.Empty<StatusHostResult>();
}

public sealed class StatusHostResult
{
    public string Ip { get; init; } = string.Empty;

    public string Hostname { get; init; } = string.Empty;

    public string State { get; init; } = string.Empty;

    public string Reason { get; init; } = string.Empty;

    public int Attempts { get; init; }
}
