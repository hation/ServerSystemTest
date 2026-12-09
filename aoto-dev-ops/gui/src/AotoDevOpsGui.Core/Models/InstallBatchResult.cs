namespace AotoDevOpsGui.Core.Models;

/// <summary><c>install/retry -Json</c> 的输出。</summary>
public sealed class InstallBatchResult
{
    public string PlanId { get; init; } = string.Empty;

    public string PlanPath { get; init; } = string.Empty;

    public int Total { get; init; }

    public int Done { get; init; }

    public int Failed { get; init; }

    public int Skipped { get; init; }

    public int Resumed { get; init; }

    public IReadOnlyList<InstallHostResult> Results { get; init; } = Array.Empty<InstallHostResult>();

    public string SummaryCsv { get; init; } = string.Empty;

    public string SummaryMd { get; init; } = string.Empty;
}

public sealed class InstallHostResult
{
    public string Ip { get; init; } = string.Empty;

    public string State { get; init; } = string.Empty;

    public string Reason { get; init; } = string.Empty;

    public bool Ok { get; init; }
}
