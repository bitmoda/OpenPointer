using System.Text.Json;

namespace OpenPointerCompanion;

internal sealed class AppSettings
{
    public string ComputerId { get; set; } = Guid.NewGuid().ToString();
    public string ComputerName { get; set; } = Environment.MachineName;
    public int Port { get; set; } = 48123;
    public string Pin { get; set; } = MakePin();
    public bool LaunchAtLogin { get; set; }

    private static string SettingsPath =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "OpenPointer", "settings.json");

    public static AppSettings Load()
    {
        try
        {
            if (File.Exists(SettingsPath))
            {
                var json = File.ReadAllText(SettingsPath);
                var loaded = JsonSerializer.Deserialize<AppSettings>(json);
                if (loaded != null)
                {
                    if (string.IsNullOrWhiteSpace(loaded.Pin))
                    {
                        loaded.Pin = MakePin();
                    }
                    if (string.IsNullOrWhiteSpace(loaded.ComputerId))
                    {
                        loaded.ComputerId = Guid.NewGuid().ToString();
                    }
                    if (string.IsNullOrWhiteSpace(loaded.ComputerName))
                    {
                        loaded.ComputerName = Environment.MachineName;
                    }
                    if (loaded.Port is < 1 or > 65535)
                    {
                        loaded.Port = 48123;
                    }
                    return loaded;
                }
            }
        }
        catch
        {
            // Fall through to a fresh settings file.
        }

        var created = new AppSettings();
        created.Save();
        return created;
    }

    public void Save()
    {
        var directory = Path.GetDirectoryName(SettingsPath);
        if (!string.IsNullOrEmpty(directory))
        {
            Directory.CreateDirectory(directory);
        }
        File.WriteAllText(SettingsPath, JsonSerializer.Serialize(this, new JsonSerializerOptions { WriteIndented = true }));
    }

    public void RegeneratePin()
    {
        Pin = MakePin();
        Save();
    }

    public static string MakePin() => Random.Shared.Next(0, 1_000_000).ToString("D6");
}
