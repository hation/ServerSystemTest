namespace BarcodeScanGui.Core.Network;

public static class NetworkAddresses
{
    private const byte ApipaFirstOctet = 169;
    private const byte ApipaSecondOctet = 254;
    private const byte LoopbackFirstOctet = 127;

    public static IReadOnlyList<NetworkCandidate> Rank(IEnumerable<NetworkSnapshot> snapshots)
    {
        if (snapshots is null)
        {
            return Array.Empty<NetworkCandidate>();
        }

        var drafts = new List<DraftCandidate>();

        foreach (var snapshot in snapshots)
        {
            if (snapshot is null || !IsSelectableKind(snapshot.Kind) || snapshot.Addresses is null)
            {
                continue;
            }

            foreach (var address in snapshot.Addresses)
            {
                var octets = TryParseIpv4(address);
                if (octets is null)
                {
                    continue;
                }

                var value = address.Trim();
                drafts.Add(new DraftCandidate(
                    IsPrivateIpv4(octets) ? 0 : 1,
                    KindRank(snapshot.Kind),
                    drafts.Count,
                    new NetworkCandidate(value, snapshot.Name, snapshot.Description, snapshot.Kind)));
            }
        }

        return drafts
            .OrderBy(d => d.PrivateRank)
            .ThenBy(d => d.KindRank)
            .ThenBy(d => d.Index)
            .Select(d => d.Candidate)
            .ToList();
    }

    private static bool IsSelectableKind(InterfaceKind kind) =>
        kind is InterfaceKind.Wireless or InterfaceKind.Wired or InterfaceKind.Other;

    private static int KindRank(InterfaceKind kind) => kind switch
    {
        InterfaceKind.Wireless => 0,
        InterfaceKind.Wired => 1,
        _ => 2,
    };

    private static bool IsPrivateIpv4(byte[] octets)
    {
        if (octets[0] == 10)
        {
            return true;
        }

        if (octets[0] == 172 && octets[1] >= 16 && octets[1] <= 31)
        {
            return true;
        }

        return octets[0] == 192 && octets[1] == 168;
    }

    private static byte[]? TryParseIpv4(string? address)
    {
        if (string.IsNullOrWhiteSpace(address))
        {
            return null;
        }

        var value = address.Trim();
        if (value.Contains(':'))
        {
            return null;
        }

        var parts = value.Split('.');
        if (parts.Length != 4)
        {
            return null;
        }

        var octets = new byte[4];
        for (var i = 0; i < parts.Length; i++)
        {
            if (!int.TryParse(parts[i], out var octet) || octet < 0 || octet > 255)
            {
                return null;
            }

            octets[i] = (byte)octet;
        }

        if (octets[0] == LoopbackFirstOctet)
        {
            return null;
        }

        if (octets[0] == ApipaFirstOctet && octets[1] == ApipaSecondOctet)
        {
            return null;
        }

        return octets;
    }

    private readonly record struct DraftCandidate(
        int PrivateRank,
        int KindRank,
        int Index,
        NetworkCandidate Candidate);
}
