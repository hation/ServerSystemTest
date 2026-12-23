namespace BarcodeScanGui.Core.Network;

public static class PortSelector
{
    private const int MaxPort = 65535;

    public static int Pick(int start, int attempts, Func<int, bool> isFree)
    {
        ArgumentNullException.ThrowIfNull(isFree);

        if (attempts <= 0 || start < 0)
        {
            return 0;
        }

        var limit = (long)start + attempts;
        for (var port = start; port < limit && port <= MaxPort; port++)
        {
            if (isFree(port))
            {
                return port;
            }
        }

        return 0;
    }
}
