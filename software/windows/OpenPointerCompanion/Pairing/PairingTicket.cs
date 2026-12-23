namespace OpenPointerCompanion.Pairing;

internal static class PairingTicket
{
    public static string? Url(string name, int port, string code, IReadOnlyList<string> hosts, string computerId)
    {
        var cleanHosts = hosts.Select(host => host.Trim()).Where(host => host.Length > 0).Distinct().ToList();
        computerId = computerId.Trim();
        if (port is < 1 or > 65535 || string.IsNullOrEmpty(code) || (cleanHosts.Count == 0 && computerId.Length == 0))
        {
            return null;
        }

        var items = new List<string>
        {
            "v=1",
            "port=" + port,
            "code=" + Uri.EscapeDataString(code),
        };
        if (!string.IsNullOrWhiteSpace(name))
        {
            items.Add("name=" + Uri.EscapeDataString(name));
        }

        if (computerId.Length > 0)
        {
            items.Add("id=" + Uri.EscapeDataString(computerId));
        }

        items.Add("platform=windows");
        items.AddRange(cleanHosts.Select(host => "host=" + Uri.EscapeDataString(host)));
        return "openpointer://pair?" + string.Join("&", items);
    }
}
