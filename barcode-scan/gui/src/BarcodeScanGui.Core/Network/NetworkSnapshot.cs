namespace BarcodeScanGui.Core.Network;

public enum InterfaceKind
{
    Wireless,
    Wired,
    Virtual,
    Loopback,
    Other
}

public record NetworkSnapshot(
    string Name,
    string Description,
    InterfaceKind Kind,
    IReadOnlyList<string> Addresses);

public record NetworkCandidate(
    string Address,
    string InterfaceName,
    string Description,
    InterfaceKind Kind);
