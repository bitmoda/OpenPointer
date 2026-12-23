using System.Text.Json;

namespace OpenPointerCompanion.Protocol;

internal enum MouseButtonKind
{
    Left,
    Right,
    Middle
}

internal enum ModifierKind
{
    Ctrl,
    Alt,
    Shift,
    Meta
}

internal abstract record Command;

internal sealed record HelloCommand(string ClientId, string Name, string Auth, bool ResetFocus, string ComputerId, bool Pair) : Command;
internal sealed record MouseMoveCommand(double Dx, double Dy) : Command;
internal sealed record MouseDownCommand(MouseButtonKind Button) : Command;
internal sealed record MouseUpCommand(MouseButtonKind Button) : Command;
internal sealed record MouseClickCommand(MouseButtonKind Button, int Count) : Command;
internal sealed record TapAnchorCommand : Command;
internal sealed record TapRestoreCommand : Command;
internal sealed record TapCancelCommand : Command;
internal sealed record ScrollCommand(double Dx, double Dy) : Command;
internal sealed record TextCommand(string Text, string Mode) : Command;
internal sealed record KeyCommand(string Key, ModifierKind[] Modifiers) : Command;
internal sealed record UndoInsertCommand : Command;
internal sealed record ImageCommand(string Mime, byte[] Data) : Command;
internal sealed record FocusTargetCommand(string Id) : Command;
internal sealed record MuteCommand(bool On) : Command;
internal sealed record ZoomCommand(bool On, double Amount) : Command;
internal sealed record SearchCommand : Command;
internal sealed record FocusTargetItem(string Id, string Key, string App, string Detail, bool Field, byte[]? Icon, bool Current);
internal sealed record PingCommand : Command;

internal static class CommandParser
{
    public static Command? Parse(ReadOnlySpan<byte> json)
    {
        try
        {
            using var document = JsonDocument.Parse(json.ToArray());
            var root = document.RootElement;
            if (!root.TryGetProperty("type", out var typeProperty))
            {
                return null;
            }

            return typeProperty.GetString() switch
            {
                "hello" => new HelloCommand(Str(root, "clientId"), Str(root, "name"), Str(root, "auth"), Flag(root, "resetFocus"), Str(root, "computerId"), Flag(root, "pair")),
                "mouse_move" => new MouseMoveCommand(Num(root, "dx"), Num(root, "dy")),
                "mouse_down" => new MouseDownCommand(Button(root)),
                "mouse_up" => new MouseUpCommand(Button(root)),
                "mouse_click" => new MouseClickCommand(Button(root), Math.Max(1, Int(root, "count", 1))),
                "tap_anchor" => new TapAnchorCommand(),
                "tap_restore" => new TapRestoreCommand(),
                "tap_cancel" => new TapCancelCommand(),
                "scroll" => new ScrollCommand(Num(root, "dx"), Num(root, "dy")),
                "text" => new TextCommand(Str(root, "text"), Str(root, "mode")),
                "key" => new KeyCommand(Str(root, "key"), Mods(root)),
                "undo_insert" => new UndoInsertCommand(),
                "image" => new ImageCommand(Str(root, "mime"), B64(root, "data")),
                "focus_target" => new FocusTargetCommand(Str(root, "id")),
                "mute" => new MuteCommand(Flag(root, "on")),
                "zoom" => new ZoomCommand(Flag(root, "on"), ZoomAmount(root)),
                "search" => new SearchCommand(),
                "ping" => new PingCommand(),
                _ => null
            };
        }
        catch (JsonException)
        {
            return null;
        }
    }

    public static string ComputerName(string name) =>
        $"{{\"v\":1,\"type\":\"computer_name\",\"name\":{Json(name)}}}";

    public static string HelloAck(string computerId, string computerName) =>
        $"{{\"v\":1,\"type\":\"hello_ack\",\"ok\":true,\"computerId\":{Json(computerId)},\"computerName\":{Json(computerName)},\"protocol\":1,\"buildStamp\":{Json(CompanionBuildStamp())},\"platform\":\"windows\"}}";

    public static string Error(string code, string message) =>
        $"{{\"v\":1,\"type\":\"error\",\"code\":{Json(code)},\"message\":{Json(message)}}}";

    public static string Pong() => "{\"v\":1,\"type\":\"pong\"}";

    public static string Disconnect() => "{\"v\":1,\"type\":\"disconnect\"}";

    public static string FocusTargets(IReadOnlyList<FocusTargetItem> items)
    {
        var parts = items.Select(item =>
        {
            var icon = item.Icon is { Length: > 0 }
                ? $",\"icon\":{Json(Convert.ToBase64String(item.Icon))}"
                : "";
            return $"{{\"id\":{Json(item.Id)},\"key\":{Json(item.Key)},\"app\":{Json(item.App)},\"detail\":{Json(item.Detail)},\"field\":{(item.Field ? "true" : "false")},\"current\":{(item.Current ? "true" : "false")}{icon}}}";
        });
        return $"{{\"v\":1,\"type\":\"focus_targets\",\"items\":[{string.Join(",", parts)}]}}";
    }

    private static byte[] B64(JsonElement root, string name)
    {
        var text = Str(root, name);
        if (string.IsNullOrEmpty(text))
        {
            return [];
        }

        try
        {
            return Convert.FromBase64String(text);
        }
        catch (FormatException)
        {
            return [];
        }
    }

    private static bool Flag(JsonElement root, string name) =>
        root.TryGetProperty(name, out var value) && value.ValueKind switch
        {
            JsonValueKind.True => true,
            JsonValueKind.Number => value.GetInt32() != 0,
            JsonValueKind.String => value.GetString() is "true" or "1",
            _ => false
        };

    private static string CompanionBuildStamp()
    {
        try
        {
            var path = Environment.ProcessPath;
            return string.IsNullOrEmpty(path) ? "" : File.GetLastWriteTimeUtc(path).Ticks.ToString();
        }
        catch
        {
            return "";
        }
    }

    private static string Str(JsonElement root, string name) =>
        root.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.String
            ? value.GetString() ?? ""
            : "";

    private static double ZoomAmount(JsonElement root)
    {
        if (!root.TryGetProperty("amount", out _))
        {
            return 0;
        }

        return Math.Clamp(Num(root, "amount"), 0, 1);
    }

    private static double Num(JsonElement root, string name)
    {
        if (!root.TryGetProperty(name, out var value))
        {
            return 0;
        }

        return value.ValueKind switch
        {
            JsonValueKind.Number => value.GetDouble(),
            JsonValueKind.String => double.TryParse(value.GetString(), out var parsed) ? parsed : 0,
            _ => 0
        };
    }

    private static int Int(JsonElement root, string name, int fallback)
    {
        if (!root.TryGetProperty(name, out var value))
        {
            return fallback;
        }

        return value.ValueKind == JsonValueKind.Number ? value.GetInt32() : fallback;
    }

    private static MouseButtonKind Button(JsonElement root) =>
        Str(root, "button") switch
        {
            "right" => MouseButtonKind.Right,
            "middle" => MouseButtonKind.Middle,
            _ => MouseButtonKind.Left
        };

    private static ModifierKind[] Mods(JsonElement root)
    {
        if (!root.TryGetProperty("modifiers", out var value) || value.ValueKind != JsonValueKind.Array)
        {
            return [];
        }

        return value.EnumerateArray()
            .Select(item => item.GetString())
            .OfType<string>()
            .Select(item => item.ToUpperInvariant())
            .Select(item => item switch
            {
                "CTRL" => (ModifierKind?)ModifierKind.Ctrl,
                "ALT" => ModifierKind.Alt,
                "SHIFT" => ModifierKind.Shift,
                "META" => ModifierKind.Meta,
                _ => null
            })
            .Where(item => item.HasValue)
            .Select(item => item!.Value)
            .ToArray();
    }

    private static string Json(string value) => JsonSerializer.Serialize(value);
}
