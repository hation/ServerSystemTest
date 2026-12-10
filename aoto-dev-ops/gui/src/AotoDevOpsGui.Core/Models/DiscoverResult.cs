namespace AotoDevOpsGui.Core.Models;

/// <summary><c>discover -Json</c> 的输出。</summary>
public sealed class DiscoverResult
{
    public IReadOnlyList<DiscoverCandidate> Candidates { get; init; } = Array.Empty<DiscoverCandidate>();

    public IReadOnlyList<DiscoverScan> Scanned { get; init; } = Array.Empty<DiscoverScan>();

    public IReadOnlyList<string> Ranges { get; init; } = Array.Empty<string>();

    public DiscoverSummary? Summary { get; init; }
}

public sealed class DiscoverCandidate
{
    public string Ip { get; init; } = string.Empty;

    public int Port { get; init; }

    public string Brand { get; init; } = string.Empty;

    public string Base { get; init; } = string.Empty;

    public string Source { get; init; } = string.Empty;

    public bool AuthRequired { get; init; }
}

/// <summary>单个 <c>ip:port</c> 目标的探测结果。</summary>
public sealed class DiscoverScan
{
    public string Target { get; init; } = string.Empty;

    public string Ip { get; init; } = string.Empty;

    public int Port { get; init; }

    public string State { get; init; } = string.Empty;

    public string Brand { get; init; } = string.Empty;

    public string Reason { get; init; } = string.Empty;
}

public sealed class DiscoverSummary
{
    public int Hosts { get; init; }

    public int Targets { get; init; }

    public int Open { get; init; }

    public int Candidates { get; init; }

    public double ElapsedSec { get; init; }
}
