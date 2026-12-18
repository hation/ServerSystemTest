namespace ServerRestore.Core.Model;

/// <summary>启动域：启动模式、启动顺序与启动项。</summary>
public sealed record BootSection(
    string? Mode,
    IReadOnlyList<string> Order,
    IReadOnlyList<BootEntry> Entries);

public sealed record BootEntry(string Name, bool Active);
