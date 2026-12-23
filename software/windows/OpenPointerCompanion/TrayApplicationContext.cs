using Microsoft.Win32;
using OpenPointerCompanion.Input;
using OpenPointerCompanion.Protocol;
using OpenPointerCompanion.Server;
using OpenPointerCompanion.UI;

namespace OpenPointerCompanion;

internal sealed class TrayApplicationContext : ApplicationContext
{
    private readonly AppSettings _settings;
    private readonly ControlServer _server;
    private readonly NotifyIcon _icon;
    private readonly SynchronizationContext _ui;
    private SettingsForm? _settingsForm;
    private string? _clientName;

    public TrayApplicationContext()
    {
        _ui = SynchronizationContext.Current ?? new WindowsFormsSynchronizationContext();
        WinKeyboardController.UiContext = _ui;
        _settings = AppSettings.Load();
        _server = new ControlServer(_settings);
        _server.ClientChanged += name => _ui.Post(_ => UpdateClient(name), null);
        _server.Failed += message => _ui.Post(_ =>
        {
            _icon.BalloonTipTitle = "OpenPointer Companion";
            _icon.BalloonTipText = message;
            _icon.ShowBalloonTip(4000);
        }, null);

        _icon = new NotifyIcon
        {
            Icon = CompanionBrand.TrayIcon(),
            Visible = true,
            Text = "OpenPointer Companion"
        };
        _icon.ContextMenuStrip = new ContextMenuStrip();
        _icon.ContextMenuStrip.Opening += (_, _) => RebuildMenu();
        SystemEvents.UserPreferenceChanged += OnPreferenceChanged;
        RebuildMenu();
        _icon.DoubleClick += (_, _) => ShowSettings();

        ApplyLaunchAtLogin(_settings.LaunchAtLogin);
        _ = StartServerAsync();
    }

    private void OnPreferenceChanged(object sender, UserPreferenceChangedEventArgs e)
    {
        _ui.Post(_ => RebuildMenu(), null);
    }

    private void RebuildMenu()
    {
        var menu = _icon.ContextMenuStrip;
        if (menu == null)
        {
            return;
        }

        menu.Items.Clear();
        CompanionTheme.Apply(menu);
        menu.Items.Add(new ToolStripLabel("OpenPointer")
        {
            Enabled = false,
            Image = CompanionBrand.MarkImage()
        });
        menu.Items.Add(new ToolStripLabel(string.IsNullOrEmpty(_clientName) ? "Waiting for iPhone" : $"iPhone connected: {_clientName}")
        {
            Enabled = false
        });
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(new ToolStripLabel($"Computer: {_settings.ComputerName}") { Enabled = false });
        menu.Items.Add(new ToolStripLabel($"Port: {_settings.Port}") { Enabled = false });
        menu.Items.Add(new ToolStripLabel("Open Settings and scan the pairing code") { Enabled = false });
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Settings", null, (_, _) => ShowSettings());
        if (!string.IsNullOrEmpty(_clientName))
        {
            menu.Items.Add("Disconnect iPhone", null, (_, _) => _server.DisconnectClient(notifyingPhone: true));
        }
        menu.Items.Add("Quit", null, (_, _) => Exit());
        CompanionTheme.Apply(menu);
    }

    private void UpdateClient(string? name)
    {
        _clientName = name;
        _icon.Text = string.IsNullOrEmpty(name) ? "OpenPointer Companion" : $"OpenPointer: {name}";
        RebuildMenu();
    }

    private void ShowSettings()
    {
        if (_settingsForm is { IsDisposed: false })
        {
            _settingsForm.Activate();
            return;
        }

        var form = new SettingsForm(_settings);
        _settingsForm = form;
        form.RestartRequested += () => _ = RestartServerAsync();
        form.PinRegenerated += () =>
        {
            _server.DisconnectClient();
            RebuildMenu();
        };
        form.LaunchAtLoginChanged += ApplyLaunchAtLogin;
        form.NameChanged += name =>
        {
            _server.SendToClient(CommandParser.ComputerName(name));
            RebuildMenu();
        };
        form.FormClosed += (_, _) => _settingsForm = null;
        form.Show();
    }

    private async Task StartServerAsync()
    {
        try
        {
            await _server.StartAsync();
        }
        catch (Exception ex)
        {
            _ui.Post(_ => MessageBox.Show(
                $"OpenPointer Companion could not start the listener on port {_settings.Port}.\n\n{ex.Message}",
                "OpenPointer Companion",
                MessageBoxButtons.OK,
                MessageBoxIcon.Error), null);
        }
    }

    private async Task RestartServerAsync()
    {
        await _server.StopAsync();
        await StartServerAsync();
        _ui.Post(_ => RebuildMenu(), null);
    }

    private static void ApplyLaunchAtLogin(bool enabled)
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run", writable: true);
            if (key == null)
            {
                return;
            }

            const string name = "OpenPointerCompanion";
            if (enabled)
            {
                key.SetValue(name, $"\"{Application.ExecutablePath}\"");
            }
            else
            {
                key.DeleteValue(name, false);
            }
        }
        catch
        {
            // Startup registration is optional.
        }
    }

    private void Exit()
    {
        _icon.Visible = false;
        _ = ShutdownAsync();
    }

    private async Task ShutdownAsync()
    {
        await _server.StopAsync();
        ExitThread();
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            SystemEvents.UserPreferenceChanged -= OnPreferenceChanged;
            _icon.Dispose();
        }
        base.Dispose(disposing);
    }
}
