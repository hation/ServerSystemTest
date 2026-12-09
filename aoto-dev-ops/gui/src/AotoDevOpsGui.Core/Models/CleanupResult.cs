namespace AotoDevOpsGui.Core.Models;

/// <summary><c>cleanup -Json</c> 的输出。</summary>
public sealed class CleanupResult
{
    public string PlanId { get; init; } = string.Empty;

    public int Cleaned { get; init; }

    public int Failed { get; init; }

    public IReadOnlyList<CleanupHostResult> Results { get; init; } = Array.Empty<CleanupHostResult>();
}

public sealed class CleanupHostResult
{
    public string Ip { get; init; } = string.Empty;

    public bool Ok { get; init; }

    public string State { get; init; } = string.Empty;

    public string Reason { get; init; } = string.Empty;
}
