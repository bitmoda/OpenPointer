namespace OpenPointerCompanion.UI;

internal static class CompanionBrand
{
    private static Icon? _trayIcon;
    private static Image? _mark;

    public static Icon TrayIcon()
    {
        if (_trayIcon != null)
        {
            return _trayIcon;
        }

        var path = AssetPath("OpenPointerCompanion.ico");
        _trayIcon = path != null
            ? new Icon(path)
            : Icon.ExtractAssociatedIcon(Application.ExecutablePath) ?? SystemIcons.Application;
        return _trayIcon;
    }

    public static Image? MarkImage()
    {
        if (_mark != null)
        {
            return _mark;
        }

        var path = AssetPath("mark.png");
        if (path == null)
        {
            return null;
        }

        _mark = Image.FromFile(path);
        return _mark;
    }

    private static string? AssetPath(string name)
    {
        var path = Path.Combine(AppContext.BaseDirectory, "Assets", name);
        return File.Exists(path) ? path : null;
    }
}
