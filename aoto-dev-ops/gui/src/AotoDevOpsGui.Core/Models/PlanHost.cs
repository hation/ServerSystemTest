namespace AotoDevOpsGui.Core.Models;

/// <summary>计划文件中的单台主机。</summary>
public sealed class PlanHost
{
    public string Ip { get; init; } = string.Empty;

    public string Brand { get; init; } = string.Empty;

    public string Hostname { get; init; } = string.Empty;

    public string BmcCredRef { get; init; } = string.Empty;

    public int DiskIndex { get; init; }

    public bool AllowReinstall { get; init; }

    public bool Allowed { get; init; }

    public string State { get; init; } = string.Empty;

    public int Attempts { get; init; }

    public string Reason { get; init; } = string.Empty;

    public string StartedAt { get; init; } = string.Empty;

    public string FinishedAt { get; init; } = string.Empty;

    public string Evidence { get; init; } = string.Empty;

    public string ImageName { get; init; } = string.Empty;

    public string Note { get; init; } = string.Empty;
}
