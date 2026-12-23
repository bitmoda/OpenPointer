using System.Text.Json;

namespace OpenPointerCompanion.Input;

internal sealed record BrowserProfile(string Token, string Detail);

internal static class BrowserIdentity
{
    private static readonly Dictionary<string, (DateTime At, Dictionary<string, string> Names)> Cache = [];

    public static BrowserProfile? Resolve(string processName, string windowTitle)
    {
        if (!TryBrowser(processName, out var userData, out var suffixes))
        {
            return null;
        }

        var names = ProfileNames(userData);
        var fromTitle = NameFromTitle(windowTitle, suffixes, names.Values.ToHashSet(StringComparer.OrdinalIgnoreCase));
        var token = fromTitle ?? "Default";
        var unique = names.Values.Select(name => name.ToLowerInvariant()).Distinct().Count();
        var detail = unique <= 1 && token == "Default"
            ? ""
            : (fromTitle ?? names.GetValueOrDefault("Default") ?? "");
        if (fromTitle != null)
        {
            var directory = names.FirstOrDefault(pair => pair.Value.Equals(fromTitle, StringComparison.OrdinalIgnoreCase)).Key;
            if (!string.IsNullOrEmpty(directory))
            {
                token = directory;
            }
        }
        return new BrowserProfile(token, detail);
    }

    private static bool TryBrowser(string processName, out string userData, out string[] suffixes)
    {
        switch (processName.ToLowerInvariant())
        {
            case "chrome":
                userData = Path.Combine(LocalAppData, "Google", "Chrome", "User Data");
                suffixes = [" - Google Chrome", " \u2013 Google Chrome"];
                return true;
            case "msedge":
                userData = Path.Combine(LocalAppData, "Microsoft", "Edge", "User Data");
                suffixes = [" - Microsoft Edge", " \u2013 Microsoft Edge"];
                return true;
            case "brave":
                userData = Path.Combine(LocalAppData, "BraveSoftware", "Brave-Browser", "User Data");
                suffixes = [" - Brave", " \u2013 Brave"];
                return true;
            default:
                userData = "";
                suffixes = [];
                return false;
        }
    }

    private static string LocalAppData =>
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);

    private static Dictionary<string, string> ProfileNames(string userData)
    {
        if (Cache.TryGetValue(userData, out var cached) && DateTime.UtcNow - cached.At < TimeSpan.FromSeconds(20))
        {
            return cached.Names;
        }

        var names = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        try
        {
            var path = Path.Combine(userData, "Local State");
            using var stream = File.OpenRead(path);
            using var document = JsonDocument.Parse(stream);
            if (document.RootElement.TryGetProperty("profile", out var profile)
                && profile.TryGetProperty("info_cache", out var cache))
            {
                foreach (var entry in cache.EnumerateObject())
                {
                    var name = ReadName(entry.Value) ?? entry.Name;
                    names[entry.Name] = name;
                }
            }
        }
        catch
        {
            // Local State is optional; title matching still collapses tabs.
        }

        Cache[userData] = (DateTime.UtcNow, names);
        return names;
    }

    private static string? ReadName(JsonElement info)
    {
        foreach (var key in new[] { "shortcut_name", "name", "gaia_given_name", "gaia_name" })
        {
            if (info.TryGetProperty(key, out var value) && value.ValueKind == JsonValueKind.String)
            {
                var text = value.GetString()?.Trim();
                if (!string.IsNullOrEmpty(text))
                {
                    return text;
                }
            }
        }
        return null;
    }

    private static string? NameFromTitle(string title, string[] suffixes, HashSet<string> known)
    {
        var trimmed = title;
        foreach (var suffix in suffixes)
        {
            if (trimmed.EndsWith(suffix, StringComparison.OrdinalIgnoreCase))
            {
                trimmed = trimmed[..^suffix.Length].Trim();
                break;
            }
        }

        foreach (var name in known.OrderByDescending(item => item.Length))
        {
            if (trimmed.Equals(name, StringComparison.OrdinalIgnoreCase)
                || trimmed.EndsWith(" - " + name, StringComparison.OrdinalIgnoreCase))
            {
                return name;
            }
        }
        return null;
    }
}
