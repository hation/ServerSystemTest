namespace AotoDevOpsGui.Core.Models;

/// <summary><c>discover -Json</c> 的输出。</summary>
public sealed class DiscoverResult
{
    public IReadOnlyList<DiscoverCandidate> Candidates { get; init; } = Array.Empty<DiscoverCandidate>();
}

public sealed class DiscoverCandidate
{
    public string Ip { get; init; } = string.Empty;

    public int Port { get; init; }

    public string Brand { get; init; } = string.Empty;

    public string Base { get; init; } = string.Empty;

    public string Source { get; init; } = string.Empty;
}
