using System.Diagnostics;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Text;
using OpenPointerCompanion.Protocol;

namespace OpenPointerCompanion.Input;

internal sealed class WinFocusTracker : IDisposable
{
    private const uint EventSystemForeground = 0x0003;
    private const uint EventObjectFocus = 0x8005;
    private const uint WinEventOutOfContext = 0x0000;
    private const int MaxCount = 32;

    public event Action<IReadOnlyList<FocusTargetItem>>? Changed;

    private readonly List<Entry> _entries = [];
    private readonly Dictionary<string, byte[]> _icons = [];
    private readonly WinEventDelegate _hook;
    private readonly int _selfPid = Environment.ProcessId;
    private IntPtr _foregroundHook;
    private IntPtr _focusHook;
    private string _lastKey = "";

    public WinFocusTracker()
    {
        _hook = OnWinEvent;
    }

    public IReadOnlyList<FocusTargetItem> Snapshots()
    {
        lock (_entries)
        {
            return _entries.Select(item => item.Snapshot(item.Key == _lastKey)).ToArray();
        }
    }

    public void Start()
    {
        Stop();
        _foregroundHook = Native.SetWinEventHook(EventSystemForeground, EventSystemForeground, IntPtr.Zero, _hook, 0, 0, WinEventOutOfContext);
        _focusHook = Native.SetWinEventHook(EventObjectFocus, EventObjectFocus, IntPtr.Zero, _hook, 0, 0, WinEventOutOfContext);
        SeedOpenWindows();
        Record(Native.GetForegroundWindow());
    }

    public void Stop()
    {
        if (_foregroundHook != IntPtr.Zero)
        {
            Native.UnhookWinEvent(_foregroundHook);
            _foregroundHook = IntPtr.Zero;
        }
        if (_focusHook != IntPtr.Zero)
        {
            Native.UnhookWinEvent(_focusHook);
            _focusHook = IntPtr.Zero;
        }
    }

    public void Reset()
    {
        lock (_entries)
        {
            _entries.Clear();
            _lastKey = "";
        }
        SeedOpenWindows();
        Record(Native.GetForegroundWindow());
    }

    public void Activate(string id)
    {
        Entry? entry;
        lock (_entries)
        {
            entry = _entries.FirstOrDefault(item => item.Id == id || item.Key == id);
        }
        if (entry is null)
        {
            return;
        }

        var window = Native.IsWindow(entry.Window) ? entry.Window : FindProcessWindow(entry.Pid);
        if (window == IntPtr.Zero)
        {
            return;
        }

        Native.ShowWindow(window, Native.IsIconic(window) ? Native.SwRestore : Native.SwShow);
        ForceForeground(window);
        if (entry.Field && entry.Focus != IntPtr.Zero && Native.IsWindow(entry.Focus))
        {
            FocusControl(entry.Focus);
        }

        IReadOnlyList<FocusTargetItem> snapshot;
        lock (_entries)
        {
            var index = _entries.FindIndex(item => item.Id == entry.Id);
            if (index > 0)
            {
                var chosen = _entries[index];
                _entries.RemoveAt(index);
                _entries.Insert(0, chosen);
            }
            _lastKey = entry.Key;
            snapshot = _entries.Select(item => item.Snapshot(item.Key == _lastKey)).ToArray();
        }
        Changed?.Invoke(snapshot);
    }

    public void Dispose() => Stop();

    private void OnWinEvent(IntPtr hWinEventHook, uint eventType, IntPtr hwnd, int idObject, int idChild, uint dwEventThread, uint dwmsEventTime)
    {
        if (hwnd == IntPtr.Zero)
        {
            return;
        }
        Record(eventType == EventObjectFocus ? hwnd : Native.GetForegroundWindow());
    }

    private void Record(IntPtr hwnd)
    {
        if (hwnd == IntPtr.Zero)
        {
            return;
        }

        var root = Native.GetAncestor(hwnd, Native.GaRoot);
        if (root == IntPtr.Zero)
        {
            root = Native.GetForegroundWindow();
        }
        if (root == IntPtr.Zero)
        {
            return;
        }

        Native.GetWindowThreadProcessId(root, out var pid);
        PruneClosed();
        if (pid == 0 || pid == _selfPid)
        {
            return;
        }

        var focus = FocusedControl(root);
        var className = ClassName(focus == IntPtr.Zero ? root : focus);
        var isField = IsFieldClass(className);
        var appName = ProcessName((int)pid);
        if (string.IsNullOrWhiteSpace(appName))
        {
            return;
        }

        var windowTitle = WindowText(root);
        var processName = ExecutableName((int)pid);
        var browser = BrowserIdentity.Resolve(processName, windowTitle);
        var detail = browser != null
            ? Truncate(browser.Detail)
            : isField
                ? (string.IsNullOrWhiteSpace(windowTitle) || windowTitle.Equals(appName, StringComparison.OrdinalIgnoreCase)
                    ? "Text field"
                    : Truncate(windowTitle))
                : (string.IsNullOrWhiteSpace(windowTitle) || windowTitle.Equals(appName, StringComparison.OrdinalIgnoreCase)
                    ? ""
                    : Truncate(windowTitle));

        var key = browser != null
            ? $"browser|{processName}|{browser.Token}"
            : $"{pid}|{root.ToInt64()}";
        if (key == _lastKey)
        {
            return;
        }
        _lastKey = key;

        IReadOnlyList<FocusTargetItem> snapshot;
        lock (_entries)
        {
            var existing = _entries.FindIndex(item => item.Key == key);
            if (existing >= 0)
            {
                var entry = _entries[existing];
                entry.Window = root;
                entry.Focus = focus;
                entry.Detail = detail;
                entry.Field = isField;
                entry.App = appName;
                _entries.RemoveAt(existing);
                _entries.Insert(0, entry);
            }
            else
            {
                _entries.Insert(0, new Entry
                {
                    Id = Guid.NewGuid().ToString("N"),
                    Key = key,
                    Pid = (int)pid,
                    App = appName,
                    Detail = detail,
                    Field = isField,
                    Window = root,
                    Focus = focus,
                    Icon = IconFor((int)pid)
                });
                if (_entries.Count > MaxCount)
                {
                    _entries.RemoveAt(_entries.Count - 1);
                }
            }
            snapshot = _entries.Select(item => item.Snapshot(item.Key == _lastKey)).ToArray();
        }

        Changed?.Invoke(snapshot);
    }

    private void PruneClosed()
    {
        IReadOnlyList<FocusTargetItem>? snapshot = null;
        lock (_entries)
        {
            var removed = _entries.RemoveAll(entry => !IsProcessRunning(entry.Pid));
            if (removed == 0)
            {
                return;
            }
            if (_entries.All(entry => entry.Key != _lastKey))
            {
                _lastKey = "";
            }
            snapshot = _entries.Select(item => item.Snapshot(item.Key == _lastKey)).ToArray();
        }
        if (snapshot != null)
        {
            Changed?.Invoke(snapshot);
        }
    }

    private static bool IsProcessRunning(int pid)
    {
        try
        {
            return !Process.GetProcessById(pid).HasExited;
        }
        catch (ArgumentException)
        {
            return false;
        }
    }

    private static bool IsFieldClass(string className) =>
        className.Contains("Edit", StringComparison.OrdinalIgnoreCase)
        || className.Contains("RichEdit", StringComparison.OrdinalIgnoreCase)
        || className.Contains("ComboBox", StringComparison.OrdinalIgnoreCase);

    private static IntPtr FocusedControl(IntPtr root)
    {
        var info = new GuiThreadInfo { cbSize = Marshal.SizeOf<GuiThreadInfo>() };
        if (Native.GetGUIThreadInfo(0, ref info) && info.hwndFocus != IntPtr.Zero)
        {
            return info.hwndFocus;
        }
        return root;
    }

    private static IntPtr FindProcessWindow(int pid)
    {
        try
        {
            var process = Process.GetProcessById(pid);
            return process.MainWindowHandle;
        }
        catch
        {
            return IntPtr.Zero;
        }
    }

    private static void ForceForeground(IntPtr hwnd)
    {
        var foreground = Native.GetForegroundWindow();
        var thisThread = Native.GetCurrentThreadId();
        var foregroundThread = Native.GetWindowThreadProcessId(foreground, out _);
        var targetThread = Native.GetWindowThreadProcessId(hwnd, out _);
        Native.AttachThreadInput(thisThread, foregroundThread, true);
        Native.AttachThreadInput(thisThread, targetThread, true);
        Native.BringWindowToTop(hwnd);
        Native.SetForegroundWindow(hwnd);
        Native.AttachThreadInput(thisThread, targetThread, false);
        Native.AttachThreadInput(thisThread, foregroundThread, false);
    }

    private static void FocusControl(IntPtr hwnd)
    {
        var thisThread = Native.GetCurrentThreadId();
        var targetThread = Native.GetWindowThreadProcessId(hwnd, out _);
        Native.AttachThreadInput(thisThread, targetThread, true);
        Native.SetFocus(hwnd);
        Native.AttachThreadInput(thisThread, targetThread, false);
    }

    private void SeedOpenWindows()
    {
        Native.EnumWindows((hwnd, _) =>
        {
            if (Native.IsWindowVisible(hwnd) && Native.GetWindow(hwnd, Native.GwOwner) == IntPtr.Zero)
            {
                Record(hwnd);
            }
            return true;
        }, IntPtr.Zero);
    }

    private byte[]? IconFor(int pid)
    {
        var cacheKey = pid.ToString();
        if (_icons.TryGetValue(cacheKey, out var cached))
        {
            return cached;
        }

        try
        {
            using var process = Process.GetProcessById(pid);
            var path = process.MainModule?.FileName;
            if (string.IsNullOrEmpty(path))
            {
                return null;
            }
            using var icon = Icon.ExtractAssociatedIcon(path);
            if (icon is null)
            {
                return null;
            }
            using var bitmap = icon.ToBitmap();
            using var stream = new MemoryStream();
            bitmap.Save(stream, ImageFormat.Png);
            var data = stream.ToArray();
            _icons[cacheKey] = data;
            return data;
        }
        catch
        {
            return null;
        }
    }

    private static string ExecutableName(int pid)
    {
        try
        {
            using var process = Process.GetProcessById(pid);
            return process.ProcessName;
        }
        catch
        {
            return "";
        }
    }

    private static string ProcessName(int pid)
    {
        try
        {
            using var process = Process.GetProcessById(pid);
            var description = process.MainModule?.FileVersionInfo.FileDescription;
            if (!string.IsNullOrWhiteSpace(description))
            {
                return description.Trim();
            }
            return string.IsNullOrWhiteSpace(process.ProcessName) ? "" : process.ProcessName;
        }
        catch
        {
            return "";
        }
    }

    private static string WindowText(IntPtr hwnd)
    {
        var length = Native.GetWindowTextLength(hwnd);
        if (length <= 0)
        {
            return "";
        }
        var builder = new StringBuilder(length + 1);
        Native.GetWindowText(hwnd, builder, builder.Capacity);
        return builder.ToString().Trim();
    }

    private static string ClassName(IntPtr hwnd)
    {
        var builder = new StringBuilder(256);
        Native.GetClassName(hwnd, builder, builder.Capacity);
        return builder.ToString();
    }

    private static string Truncate(string text) =>
        text.Length <= 42 ? text : text[..41] + "…";

    private sealed class Entry
    {
        public required string Id { get; init; }
        public required string Key { get; init; }
        public required int Pid { get; init; }
        public string App { get; set; } = "";
        public string Detail { get; set; } = "";
        public bool Field { get; set; }
        public IntPtr Window { get; set; }
        public IntPtr Focus { get; set; }
        public byte[]? Icon { get; init; }

        public FocusTargetItem Snapshot(bool current) => new(Id, Key, App, Detail, Field, Icon, current);
    }

    private delegate void WinEventDelegate(
        IntPtr hWinEventHook,
        uint eventType,
        IntPtr hwnd,
        int idObject,
        int idChild,
        uint dwEventThread,
        uint dwmsEventTime);

    [StructLayout(LayoutKind.Sequential)]
    private struct GuiThreadInfo
    {
        public int cbSize;
        public int flags;
        public IntPtr hwndActive;
        public IntPtr hwndFocus;
        public IntPtr hwndCapture;
        public IntPtr hwndMenuOwner;
        public IntPtr hwndMoveSize;
        public IntPtr hwndCaret;
        public Rect rcCaret;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct Rect
    {
        public int Left;
        public int Top;
        public int Right;
        public int Bottom;
    }

    private static class Native
    {
        public const int GaRoot = 2;
        public const int SwShow = 5;
        public const int SwRestore = 9;
        public const uint GwOwner = 4;

        public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

        [DllImport("user32.dll")]
        public static extern IntPtr GetForegroundWindow();

        [DllImport("user32.dll")]
        public static extern bool SetForegroundWindow(IntPtr hWnd);

        [DllImport("user32.dll")]
        public static extern bool BringWindowToTop(IntPtr hWnd);

        [DllImport("user32.dll")]
        public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

        [DllImport("user32.dll")]
        public static extern bool IsWindow(IntPtr hWnd);

        [DllImport("user32.dll")]
        public static extern bool IsWindowVisible(IntPtr hWnd);

        [DllImport("user32.dll")]
        public static extern bool IsIconic(IntPtr hWnd);

        [DllImport("user32.dll")]
        public static extern IntPtr GetWindow(IntPtr hWnd, uint uCmd);

        [DllImport("user32.dll")]
        public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

        [DllImport("user32.dll")]
        public static extern IntPtr SetFocus(IntPtr hWnd);

        [DllImport("user32.dll")]
        public static extern IntPtr GetAncestor(IntPtr hWnd, uint gaFlags);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        public static extern int GetWindowText(IntPtr hWnd, StringBuilder lpString, int nMaxCount);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        public static extern int GetWindowTextLength(IntPtr hWnd);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        public static extern int GetClassName(IntPtr hWnd, StringBuilder lpClassName, int nMaxCount);

        [DllImport("user32.dll")]
        public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

        [DllImport("kernel32.dll")]
        public static extern uint GetCurrentThreadId();

        [DllImport("user32.dll")]
        public static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);

        [DllImport("user32.dll")]
        public static extern bool GetGUIThreadInfo(uint idThread, ref GuiThreadInfo pgui);

        [DllImport("user32.dll")]
        public static extern IntPtr SetWinEventHook(
            uint eventMin,
            uint eventMax,
            IntPtr hmodWinEventProc,
            WinEventDelegate lpfnWinEventProc,
            uint idProcess,
            uint idThread,
            uint dwFlags);

        [DllImport("user32.dll")]
        public static extern bool UnhookWinEvent(IntPtr hWinEventHook);
    }
}
