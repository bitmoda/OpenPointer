using System.Runtime.InteropServices;

namespace OpenPointerCompanion.Input;

/// <summary>Circular magnifier that follows the pointer while the phone holds zoom.</summary>
internal static class WinLens
{
    private static LensForm? _form;

    public static void Set(bool on, double amount = 0)
    {
        var ui = WinKeyboardController.UiContext;
        if (ui == null)
        {
            if (on) Show(amount);
            else Hide();
            return;
        }

        ui.Post(_ =>
        {
            if (on) Show(amount);
            else Hide();
        }, null);
    }

    private static void Show(double amount)
    {
        if (!MagInitialize())
        {
            return;
        }

        if (_form == null || _form.IsDisposed)
        {
            _form = new LensForm();
        }

        _form.SetAmount(amount);
        _form.FollowPointer();
        if (!_form.Visible)
        {
            _form.Show();
        }
    }

    private static void Hide()
    {
        if (_form == null)
        {
            return;
        }

        _form.Close();
        _form.Dispose();
        _form = null;
        MagUninitialize();
    }

    [DllImport("Magnification.dll")]
    private static extern bool MagInitialize();

    [DllImport("Magnification.dll")]
    private static extern bool MagUninitialize();

    private sealed class LensForm : Form
    {
        private float _magnification = 2.4f;
        private readonly System.Windows.Forms.Timer _timer = new() { Interval = 16 };
        private IntPtr _magnifier;
        private const int Diameter = 720;

        public LensForm()
        {
            FormBorderStyle = FormBorderStyle.None;
            ShowInTaskbar = false;
            TopMost = true;
            StartPosition = FormStartPosition.Manual;
            Width = Diameter;
            Height = Diameter;
            BackColor = Color.Black;
            _timer.Tick += (_, _) => FollowPointer();
        }

        protected override bool ShowWithoutActivation => true;

        protected override CreateParams CreateParams
        {
            get
            {
                var parameters = base.CreateParams;
                // WS_EX_LAYERED is required for WS_EX_TRANSPARENT to pass clicks through.
                parameters.ExStyle |= 0x00000008 | 0x00000080 | 0x00000020 | 0x00080000 | 0x08000000;
                return parameters;
            }
        }

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            var region = CreateEllipticRgn(0, 0, Diameter, Diameter);
            SetWindowRgn(Handle, region, true);
            _magnifier = CreateWindowEx(
                0,
                "Magnifier",
                "MagnifierWindow",
                0x40000000 | 0x10000000,
                0,
                0,
                Diameter,
                Diameter,
                Handle,
                IntPtr.Zero,
                IntPtr.Zero,
                IntPtr.Zero);
            ApplyTransform();
            // The magnifier child is excluded automatically. The host still has to be
            // listed, or the lens can magnify its own window and zoom in by itself.
            var host = Handle;
            MagSetWindowFilterList(_magnifier, 0, 1, ref host);
            _timer.Start();
        }

        public void SetAmount(double amount)
        {
            var held = Math.Clamp(amount, 0, 1);
            _magnification = (float)(2.4 + held * (4.8 - 2.4));
            ApplyTransform();
        }

        private void ApplyTransform()
        {
            if (_magnifier == IntPtr.Zero)
            {
                return;
            }

            var transform = new MagTransform { M11 = _magnification, M22 = _magnification, M33 = 1 };
            MagSetWindowTransform(_magnifier, ref transform);
        }

        protected override void OnFormClosed(FormClosedEventArgs e)
        {
            _timer.Stop();
            base.OnFormClosed(e);
        }

        public void FollowPointer()
        {
            if (!GetCursorPos(out var point) || _magnifier == IntPtr.Zero)
            {
                return;
            }

            Location = new Point(point.X - Diameter / 2, point.Y - Diameter / 2);
            var side = (int)Math.Round(Diameter / _magnification);
            var source = new Rect
            {
                Left = point.X - side / 2,
                Top = point.Y - side / 2,
                Right = point.X + side / 2,
                Bottom = point.Y + side / 2,
            };
            MagSetWindowSource(_magnifier, source);
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct Rect
        {
            public int Left;
            public int Top;
            public int Right;
            public int Bottom;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct MagTransform
        {
            public float M11;
            public float M12;
            public float M13;
            public float M21;
            public float M22;
            public float M23;
            public float M31;
            public float M32;
            public float M33;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct NativePoint
        {
            public int X;
            public int Y;
        }

        [DllImport("user32.dll")]
        private static extern bool GetCursorPos(out NativePoint point);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern IntPtr CreateWindowEx(
            int exStyle,
            string className,
            string windowName,
            int style,
            int x,
            int y,
            int width,
            int height,
            IntPtr parent,
            IntPtr menu,
            IntPtr instance,
            IntPtr param);

        [DllImport("Magnification.dll")]
        private static extern bool MagSetWindowSource(IntPtr hwnd, Rect rect);

        [DllImport("Magnification.dll")]
        private static extern bool MagSetWindowTransform(IntPtr hwnd, ref MagTransform transform);

        [DllImport("Magnification.dll")]
        private static extern bool MagSetWindowFilterList(IntPtr hwnd, int filterMode, int count, ref IntPtr windows);

        [DllImport("gdi32.dll")]
        private static extern IntPtr CreateEllipticRgn(int left, int top, int right, int bottom);

        [DllImport("user32.dll")]
        private static extern int SetWindowRgn(IntPtr hwnd, IntPtr region, bool redraw);
    }
}
