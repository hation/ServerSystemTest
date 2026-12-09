namespace AotoDevOpsGui.Core.Models;

/// <summary>journal.jsonl 中的一行。</summary>
public sealed class JournalEntry
{
    public string Ts { get; init; } = string.Empty;

    public string Ip { get; init; } = string.Empty;

    public string State { get; init; } = string.Empty;

    public string Reason { get; init; } = string.Empty;

    public int Attempt { get; init; }

    public string StartedAt { get; init; } = string.Empty;

    public string FinishedAt { get; init; } = string.Empty;

    public string Evidence { get; init; } = string.Empty;
}
