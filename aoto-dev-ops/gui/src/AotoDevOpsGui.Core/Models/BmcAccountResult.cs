namespace AotoDevOpsGui.Core.Models;

/// <summary><c>bmc-account -Json</c> 的输出。</summary>
public sealed class BmcAccountResult
{
    public string PlanId { get; init; } = string.Empty;

    public string Action { get; init; } = string.Empty;

    public string Role { get; init; } = string.Empty;

    public int Total { get; init; }

    public int Ok { get; init; }

    public int Failed { get; init; }

    public IReadOnlyList<BmcAccountHostResult> Results { get; init; } = Array.Empty<BmcAccountHostResult>();
}

public sealed class BmcAccountHostResult
{
    public string Ip { get; init; } = string.Empty;

    public bool Ok { get; init; }

    public string Action { get; init; } = string.Empty;

    public string Reason { get; init; } = string.Empty;
}
