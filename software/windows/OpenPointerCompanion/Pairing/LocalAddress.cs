using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;

namespace OpenPointerCompanion.Pairing;

internal static class LocalAddress
{
    public static List<string> AllIPv4()
    {
        var found = new List<(int Rank, string Ip)>();
        foreach (var adapter in NetworkInterface.GetAllNetworkInterfaces())
        {
            if (adapter.OperationalStatus != OperationalStatus.Up || adapter.NetworkInterfaceType == NetworkInterfaceType.Loopback)
            {
                continue;
            }

            foreach (var address in adapter.GetIPProperties().UnicastAddresses)
            {
                if (address.Address.AddressFamily != AddressFamily.InterNetwork)
                {
                    continue;
                }

                var ip = address.Address.ToString();
                if (ip == "127.0.0.1" || ip.StartsWith("169.254.", StringComparison.Ordinal) || found.Any(item => item.Ip == ip))
                {
                    continue;
                }

                found.Add((Rank(ip), ip));
            }
        }

        return found.OrderBy(item => item.Rank).ThenBy(item => item.Ip, StringComparer.Ordinal).Select(item => item.Ip).ToList();
    }

    private static int Rank(string ip)
    {
        if (ip.StartsWith("192.168.", StringComparison.Ordinal))
        {
            return 0;
        }

        if (ip.StartsWith("10.", StringComparison.Ordinal))
        {
            return 1;
        }

        return IPAddress.TryParse(ip, out _) ? 2 : 3;
    }
}
