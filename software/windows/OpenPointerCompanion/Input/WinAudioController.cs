using System.Runtime.InteropServices;

namespace OpenPointerCompanion.Input;

internal sealed class WinAudioController
{
    private bool? _restoreMuted;

    public void SetSessionMuted(bool muted)
    {
        try
        {
            using var volume = EndpointVolume.Open();
            if (volume is null)
            {
                return;
            }

            if (muted)
            {
                _restoreMuted ??= volume.GetMute();
                volume.SetMute(true);
            }
            else if (_restoreMuted is bool previous)
            {
                volume.SetMute(previous);
                _restoreMuted = null;
            }
            else
            {
                volume.SetMute(false);
            }
        }
        catch
        {
            // Some devices do not expose a mute control.
        }
    }

    public void RestoreIfNeeded()
    {
        if (_restoreMuted != null)
        {
            SetSessionMuted(false);
        }
    }

    private sealed class EndpointVolume : IDisposable
    {
        private readonly IAudioEndpointVolume _volume;

        private EndpointVolume(IAudioEndpointVolume volume)
        {
            _volume = volume;
        }

        public static EndpointVolume? Open()
        {
            var enumeratorType = Type.GetTypeFromCLSID(new Guid("BCDE0395-E52F-467C-8E3D-C4579291692E"));
            if (enumeratorType is null)
            {
                return null;
            }

            var enumerator = (IMMDeviceEnumerator)Activator.CreateInstance(enumeratorType)!;
            enumerator.GetDefaultAudioEndpoint(0, 1, out var device);
            if (device is null)
            {
                return null;
            }

            var iid = typeof(IAudioEndpointVolume).GUID;
            device.Activate(ref iid, 1, IntPtr.Zero, out var raw);
            Marshal.ReleaseComObject(device);
            Marshal.ReleaseComObject(enumerator);
            return raw is IAudioEndpointVolume volume ? new EndpointVolume(volume) : null;
        }

        public bool GetMute()
        {
            _volume.GetMute(out var muted);
            return muted;
        }

        public void SetMute(bool muted)
        {
            var context = Guid.Empty;
            _volume.SetMute(muted, ref context);
        }

        public void Dispose()
        {
            Marshal.ReleaseComObject(_volume);
        }
    }

    [ComImport]
    [Guid("A95664D2-9614-4F35-A746-DE8DB63617E6")]
    [InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IMMDeviceEnumerator
    {
        void NotImpl1();
        void GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice device);
    }

    [ComImport]
    [Guid("D666063F-1587-4E43-81F1-B948E807363F")]
    [InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IMMDevice
    {
        void Activate(ref Guid iid, int clsCtx, IntPtr activationParams, [MarshalAs(UnmanagedType.IUnknown)] out object endpoint);
    }

    [ComImport]
    [Guid("5CDF2C82-841E-4546-9722-0CF74078229A")]
    [InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IAudioEndpointVolume
    {
        void NotImpl1();
        void NotImpl2();
        void NotImpl3();
        void NotImpl4();
        void NotImpl5();
        void NotImpl6();
        void NotImpl7();
        void NotImpl8();
        void NotImpl9();
        void NotImpl10();
        void NotImpl11();
        void SetMute([MarshalAs(UnmanagedType.Bool)] bool mute, ref Guid eventContext);
        void GetMute([MarshalAs(UnmanagedType.Bool)] out bool mute);
    }
}
