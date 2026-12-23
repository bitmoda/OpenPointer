using System.Runtime.InteropServices;
using OpenPointerCompanion.Protocol;

namespace OpenPointerCompanion.Input;

internal sealed class WinMouseController
{
    private const int InputMouse = 0;
    private const uint MouseeventfLeftdown = 0x0002;
    private const uint MouseeventfLeftup = 0x0004;
    private const uint MouseeventfRightdown = 0x0008;
    private const uint MouseeventfRightup = 0x0010;
    private const uint MouseeventfMiddledown = 0x0020;
    private const uint MouseeventfMiddleup = 0x0040;
    private const uint MouseeventfWheel = 0x0800;
    private const uint MouseeventfHwheel = 0x1000;
    private const int WheelDelta = 120;

    private double _remainderX;
    private double _remainderY;
    private double _scrollRemainX;
    private double _scrollRemainY;
    private Point? _tapOrigin;
    private readonly HashSet<MouseButtonKind> _pressed = [];

    public void Move(double dx, double dy)
    {
        _remainderX += dx;
        _remainderY += dy;
        var ix = (int)Math.Truncate(_remainderX);
        var iy = (int)Math.Truncate(_remainderY);
        _remainderX -= ix;
        _remainderY -= iy;
        if (ix == 0 && iy == 0)
        {
            return;
        }

        if (!GetCursorPos(out var point))
        {
            return;
        }

        var placed = PlaceOnScreens(point, ix, iy);
        if (placed.X == point.X && placed.Y == point.Y)
        {
            return;
        }

        SetCursorPos(placed.X, placed.Y);
    }

    /// Keeps the cursor on a monitor. A step that lands on another monitor is kept,
    /// so the pointer can cross between screens and cannot sit in a gap outside them.
    private static Point PlaceOnScreens(Point origin, int dx, int dy)
    {
        var screens = ScreenRects();
        if (screens.Count == 0)
        {
            return new Point { X = origin.X + dx, Y = origin.Y + dy };
        }

        var start = OnScreen(origin, screens) ?? NearestOnScreen(origin, screens) ?? origin;
        var target = new Point { X = start.X + dx, Y = start.Y + dy };
        if (OnScreen(target, screens) is Point landed)
        {
            return landed;
        }

        var last = start;
        var distance = Math.Max(Math.Abs(dx), Math.Abs(dy));
        var steps = Math.Min(Math.Max(distance, 1), 4000);
        for (var step = 1; step <= steps; step++)
        {
            var point = new Point
            {
                X = start.X + (int)Math.Round(dx * (step / (double)steps)),
                Y = start.Y + (int)Math.Round(dy * (step / (double)steps))
            };
            if (OnScreen(point, screens) is Point onScreen)
            {
                last = onScreen;
            }
            else
            {
                break;
            }
        }

        return last;
    }

    private static Point? OnScreen(Point point, List<Rect> screens)
    {
        foreach (var screen in screens)
        {
            if (point.X >= screen.Left && point.X < screen.Right && point.Y >= screen.Top && point.Y < screen.Bottom)
            {
                return Clamp(point, screen);
            }
        }

        foreach (var screen in screens)
        {
            if (point.X >= screen.Left - 2 && point.X < screen.Right + 2 && point.Y >= screen.Top - 2 && point.Y < screen.Bottom + 2)
            {
                return Clamp(point, screen);
            }
        }

        return null;
    }

    private static Point? NearestOnScreen(Point point, List<Rect> screens)
    {
        Point? best = null;
        var bestDistance = double.MaxValue;
        foreach (var screen in screens)
        {
            var near = Clamp(point, screen);
            var distance = Math.Sqrt(Math.Pow(point.X - near.X, 2) + Math.Pow(point.Y - near.Y, 2));
            if (distance < bestDistance)
            {
                bestDistance = distance;
                best = near;
            }
        }

        return best;
    }

    private static Point Clamp(Point point, Rect screen)
    {
        return new Point
        {
            X = Math.Min(Math.Max(point.X, screen.Left), Math.Max(screen.Left, screen.Right - 1)),
            Y = Math.Min(Math.Max(point.Y, screen.Top), Math.Max(screen.Top, screen.Bottom - 1))
        };
    }

    private static List<Rect> ScreenRects()
    {
        var screens = new List<Rect>();
        EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, (IntPtr monitor, IntPtr hdc, ref Rect rect, IntPtr data) =>
        {
            screens.Add(rect);
            return true;
        }, IntPtr.Zero);
        return screens;
    }

    public void NoteTapAnchor()
    {
        if (_tapOrigin != null)
        {
            return;
        }

        if (GetCursorPos(out var point))
        {
            _tapOrigin = point;
        }
    }

    public void RestoreTapAnchor()
    {
        var origin = _tapOrigin;
        _remainderX = 0;
        _remainderY = 0;
        if (origin is Point point && GetCursorPos(out var current) && (current.X != point.X || current.Y != point.Y))
        {
            SetCursorPos(point.X, point.Y);
        }
    }

    public void CancelTapAnchor() => _tapOrigin = null;

    public void Click(MouseButtonKind button, int count)
    {
        _tapOrigin = null;
        for (var i = 0; i < Math.Max(1, count); i++)
        {
            Down(button);
            Up(button);
        }
    }

    public void Down(MouseButtonKind button)
    {
        _tapOrigin = null;
        SendMouse(FlagDown(button));
        _pressed.Add(button);
    }

    public void Up(MouseButtonKind button)
    {
        SendMouse(FlagUp(button));
        _pressed.Remove(button);
    }

    public void ReleaseButtons()
    {
        foreach (var button in _pressed.ToArray())
        {
            Up(button);
        }
    }

    public void Scroll(double dx, double dy)
    {
        // Phone deltas are pixels. Windows wheel units are notches of 120.
        const double pixelsPerNotch = 8;
        _scrollRemainY += dy;
        _scrollRemainX += dx;
        var vertical = (int)Math.Truncate(_scrollRemainY / pixelsPerNotch);
        var horizontal = (int)Math.Truncate(_scrollRemainX / pixelsPerNotch);
        _scrollRemainY -= vertical * pixelsPerNotch;
        _scrollRemainX -= horizontal * pixelsPerNotch;
        if (vertical != 0)
        {
            SendMouse(MouseeventfWheel, unchecked((uint)(vertical * WheelDelta)));
        }

        if (horizontal != 0)
        {
            SendMouse(MouseeventfHwheel, unchecked((uint)(horizontal * WheelDelta)));
        }
    }

    private static void SendMouse(uint flags, uint data = 0)
    {
        var input = new Input
        {
            type = InputMouse,
            U = new InputUnion
            {
                mi = new MouseInput
                {
                    dx = 0,
                    dy = 0,
                    mouseData = data,
                    dwFlags = flags,
                    time = 0,
                    dwExtraInfo = NativeMethods.GetMessageExtraInfo()
                }
            }
        };
        NativeMethods.SendInput(1, [input], Marshal.SizeOf<Input>());
    }

    private static uint FlagDown(MouseButtonKind button) => button switch
    {
        MouseButtonKind.Right => MouseeventfRightdown,
        MouseButtonKind.Middle => MouseeventfMiddledown,
        _ => MouseeventfLeftdown
    };

    private static uint FlagUp(MouseButtonKind button) => button switch
    {
        MouseButtonKind.Right => MouseeventfRightup,
        MouseButtonKind.Middle => MouseeventfMiddleup,
        _ => MouseeventfLeftup
    };

    [DllImport("user32.dll")]
    private static extern bool GetCursorPos(out Point point);

    [DllImport("user32.dll")]
    private static extern bool SetCursorPos(int x, int y);

    private delegate bool MonitorEnumProc(IntPtr monitor, IntPtr hdc, ref Rect rect, IntPtr data);

    [DllImport("user32.dll")]
    private static extern bool EnumDisplayMonitors(IntPtr hdc, IntPtr clip, MonitorEnumProc callback, IntPtr data);

    [StructLayout(LayoutKind.Sequential)]
    private struct Point
    {
        public int X;
        public int Y;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct Rect
    {
        public int Left;
        public int Top;
        public int Right;
        public int Bottom;
    }
}

internal static class NativeMethods
{
    [DllImport("user32.dll", SetLastError = true)]
    public static extern uint SendInput(uint nInputs, Input[] pInputs, int cbSize);

    [DllImport("user32.dll")]
    public static extern IntPtr GetMessageExtraInfo();

    [DllImport("user32.dll")]
    public static extern IntPtr GetForegroundWindow();
}

[StructLayout(LayoutKind.Sequential)]
internal struct Input
{
    public int type;
    public InputUnion U;
}

[StructLayout(LayoutKind.Explicit)]
internal struct InputUnion
{
    [FieldOffset(0)] public MouseInput mi;
    [FieldOffset(0)] public KeyboardInput ki;
}

[StructLayout(LayoutKind.Sequential)]
internal struct MouseInput
{
    public int dx;
    public int dy;
    public uint mouseData;
    public uint dwFlags;
    public uint time;
    public IntPtr dwExtraInfo;
}

[StructLayout(LayoutKind.Sequential)]
internal struct KeyboardInput
{
    public ushort wVk;
    public ushort wScan;
    public uint dwFlags;
    public uint time;
    public IntPtr dwExtraInfo;
}
