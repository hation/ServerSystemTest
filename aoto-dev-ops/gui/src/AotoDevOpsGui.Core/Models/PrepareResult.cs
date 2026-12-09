namespace AotoDevOpsGui.Core.Models;

/// <summary><c>prepare -Json</c> 的输出。</summary>
public sealed class PrepareResult
{
    public string PlanId { get; init; } = string.Empty;

    public string PlanPath { get; init; } = string.Empty;

    public int Hosts { get; init; }

    public int Allowed { get; init; }
}
