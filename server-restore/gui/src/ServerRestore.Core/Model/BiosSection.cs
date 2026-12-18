namespace ServerRestore.Core.Model;

/// <summary>BIOS 域：启动模式、安全启动，以及可回放的属性字典（键即 BIOS 属性名）。</summary>
public sealed record BiosSection(
    string? BootMode,
    string? SecureBoot,
    IReadOnlyDictionary<string, string> Attributes);
