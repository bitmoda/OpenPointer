using System.Runtime.InteropServices;
using OpenPointerCompanion.Protocol;

namespace OpenPointerCompanion.Input;

internal sealed class WinKeyboardController
{
    private const int InputKeyboard = 1;
    private const uint KeyeventfExtendedkey = 0x0001;
    private const uint KeyeventfKeyup = 0x0002;
    private const uint KeyeventfUnicode = 0x0004;

    internal static SynchronizationContext? UiContext { get; set; }

    private string? _lastInsert;
    private nint _lastInsertWindow;
    private bool _lastReplace;

    public void Type(string text, bool replace = false)
    {
        if (replace)
        {
            Press("A", [ModifierKind.Ctrl]);
            Thread.Sleep(30);
        }

        var window = NativeMethods.GetForegroundWindow();
        if (!replace && !_lastReplace && _lastInsertWindow == window && !string.IsNullOrEmpty(_lastInsert))
        {
            _lastInsert += text;
        }
        else
        {
            _lastInsert = text;
        }
        _lastInsertWindow = window;
        _lastReplace = replace;
        foreach (var rune in text.EnumerateRunes())
        {
            if (rune.Value == '\n')
            {
                Press("ENTER");
                continue;
            }

            foreach (var unit in rune.ToString())
            {
                SendUnicode(unit, down: true);
                SendUnicode(unit, down: false);
            }
        }
    }

    /// The Windows key opens Windows Search.
    public void OpenSearch()
    {
        Press("META");
    }

    public void Press(string key, IReadOnlyList<ModifierKind>? modifiers = null)
    {
        var mods = modifiers ?? [];
        var isWordDelete = key.Equals("DELETE_WORD", StringComparison.OrdinalIgnoreCase)
            || (key.Equals("BACKSPACE", StringComparison.OrdinalIgnoreCase)
                && mods.Count == 1
                && mods[0] == ModifierKind.Alt);
        if (isWordDelete)
        {
            Press("BACKSPACE", [ModifierKind.Ctrl]);
            _lastInsert = null;
            _lastInsertWindow = 0;
            _lastReplace = false;
            return;
        }
        foreach (var modifier in mods)
        {
            SendVirtualKey(ModifierVk(modifier), down: true);
        }

        if (key.Equals("BACKSPACE", StringComparison.OrdinalIgnoreCase) && mods.Count == 0)
        {
            ShrinkLastInsert();
        }

        if (TryVirtualKey(key, out var vk, out var extended))
        {
            SendVirtualKey(vk, down: true, extended: extended);
            SendVirtualKey(vk, down: false, extended: extended);
        }
        else if (key.Length == 1)
        {
            Type(key);
        }

        foreach (var modifier in mods.Reverse())
        {
            SendVirtualKey(ModifierVk(modifier), down: false);
        }
    }

    public void PasteImage(byte[] bytes)
    {
        if (bytes.Length == 0)
        {
            return;
        }

        void run() => PasteImageOnUi(bytes);
        if (UiContext is { } context)
        {
            context.Post(_ => run(), null);
            return;
        }

        run();
    }

    public void UndoInsert()
    {
        var text = _lastInsert;
        if (string.IsNullOrEmpty(text) || NativeMethods.GetForegroundWindow() != _lastInsertWindow)
        {
            return;
        }

        if (_lastReplace)
        {
            Press("Z", [ModifierKind.Ctrl]);
        }
        else
        {
            foreach (var _ in text.EnumerateRunes())
            {
                Press("BACKSPACE");
            }
        }
        _lastInsert = null;
        _lastInsertWindow = 0;
        _lastReplace = false;
    }

    private void PasteImageOnUi(byte[] bytes)
    {
        try
        {
            using var stream = new MemoryStream(bytes);
            using var decoded = Image.FromStream(stream);
            using var bitmap = new Bitmap(decoded);
            Clipboard.SetImage(bitmap);
        }
        catch
        {
            return;
        }

        Thread.Sleep(80);
        Press("V", [ModifierKind.Ctrl]);
    }

    private void ShrinkLastInsert()
    {
        if (string.IsNullOrEmpty(_lastInsert) || NativeMethods.GetForegroundWindow() != _lastInsertWindow)
        {
            return;
        }

        var runes = _lastInsert.EnumerateRunes().ToArray();
        if (runes.Length <= 1)
        {
            _lastInsert = null;
            _lastInsertWindow = 0;
            return;
        }

        _lastInsert = string.Concat(runes.Take(runes.Length - 1));
    }

    private static void SendUnicode(char character, bool down)
    {
        var input = new Input
        {
            type = InputKeyboard,
            U = new InputUnion
            {
                ki = new KeyboardInput
                {
                    wVk = 0,
                    wScan = character,
                    dwFlags = KeyeventfUnicode | (down ? 0 : KeyeventfKeyup),
                    time = 0,
                    dwExtraInfo = NativeMethods.GetMessageExtraInfo()
                }
            }
        };
        NativeMethods.SendInput(1, [input], Marshal.SizeOf<Input>());
    }

    private static void SendVirtualKey(ushort vk, bool down, bool extended = false)
    {
        uint flags = down ? 0 : KeyeventfKeyup;
        if (extended)
        {
            flags |= KeyeventfExtendedkey;
        }

        var input = new Input
        {
            type = InputKeyboard,
            U = new InputUnion
            {
                ki = new KeyboardInput
                {
                    wVk = vk,
                    wScan = 0,
                    dwFlags = flags,
                    time = 0,
                    dwExtraInfo = NativeMethods.GetMessageExtraInfo()
                }
            }
        };
        NativeMethods.SendInput(1, [input], Marshal.SizeOf<Input>());
    }

    private static ushort ModifierVk(ModifierKind modifier) => modifier switch
    {
        ModifierKind.Ctrl => 0x11,
        ModifierKind.Alt => 0x12,
        ModifierKind.Shift => 0x10,
        ModifierKind.Meta => 0x5B,
        _ => 0x11
    };

    private static bool TryVirtualKey(string key, out ushort vk, out bool extended)
    {
        extended = false;
        vk = key.ToUpperInvariant() switch
        {
            "ENTER" => 0x0D,
            "ESCAPE" => 0x1B,
            "TAB" => 0x09,
            "BACKSPACE" => 0x08,
            "SPACE" => 0x20,
            "META" => 0x5B,
            "ARROW_LEFT" => 0x25,
            "ARROW_UP" => 0x26,
            "ARROW_RIGHT" => 0x27,
            "ARROW_DOWN" => 0x28,
            "HOME" => 0x24,
            "END" => 0x23,
            "PAGE_UP" => 0x21,
            "PAGE_DOWN" => 0x22,
            "DELETE" => 0x2E,
            "F1" => 0x70,
            "F2" => 0x71,
            "F3" => 0x72,
            "F4" => 0x73,
            "F5" => 0x74,
            "F6" => 0x75,
            "F7" => 0x76,
            "F8" => 0x77,
            "F9" => 0x78,
            "F10" => 0x79,
            "F11" => 0x7A,
            "F12" => 0x7B,
            var letter when letter.Length == 1 && letter[0] is >= 'A' and <= 'Z' => letter[0],
            var digit when digit.Length == 1 && digit[0] is >= '0' and <= '9' => digit[0],
            _ => (ushort)0
        };

        extended = key.ToUpperInvariant() is "ARROW_LEFT" or "ARROW_UP" or "ARROW_RIGHT" or "ARROW_DOWN"
            or "HOME" or "END" or "PAGE_UP" or "PAGE_DOWN" or "DELETE" or "META";
        return vk != 0;
    }
}
