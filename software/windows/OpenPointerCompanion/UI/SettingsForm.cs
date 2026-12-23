using Microsoft.Win32;
using OpenPointerCompanion.Pairing;

namespace OpenPointerCompanion.UI;

internal sealed class SettingsForm : Form
{
    private readonly AppSettings _settings;
    private readonly TextBox _nameBox;
    private readonly NumericUpDown _portBox;
    private readonly PictureBox _qrBox;
    private readonly Label _hintLabel;
    private readonly CheckBox _startupBox;

    public event Action? RestartRequested;
    public event Action? PinRegenerated;
    public event Action<bool>? LaunchAtLoginChanged;
    public event Action<string>? NameChanged;

    public SettingsForm(AppSettings settings)
    {
        _settings = settings;
        Text = "OpenPointer Companion";
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(420, 608);
        Font = new Font("Segoe UI", 9F);
        Icon = CompanionBrand.TrayIcon();
        CompanionTheme.Apply(this);
        SystemEvents.UserPreferenceChanged += OnPreferenceChanged;
        FormClosed += (_, _) => SystemEvents.UserPreferenceChanged -= OnPreferenceChanged;

        var markBox = new PictureBox
        {
            Left = 20,
            Top = 16,
            Width = 32,
            Height = 32,
            SizeMode = PictureBoxSizeMode.Zoom,
            Image = CompanionBrand.MarkImage(),
            Tag = "mark"
        };
        var brandLabel = new Label
        {
            Text = "OpenPointer",
            Left = 60,
            Top = 20,
            Width = 200,
            Height = 24,
            Font = new Font("Segoe UI", 12F, FontStyle.Bold)
        };

        var nameLabel = new Label { Text = "Computer name", Left = 20, Top = 68, Width = 120 };
        _nameBox = new TextBox { Left = 150, Top = 64, Width = 240, Text = settings.ComputerName };

        var portLabel = new Label { Text = "Port", Left = 20, Top = 106, Width = 120 };
        _portBox = new NumericUpDown
        {
            Left = 150,
            Top = 102,
            Width = 240,
            Minimum = 1,
            Maximum = 65535,
            Value = Math.Clamp(settings.Port, 1, 65535)
        };

        _qrBox = new PictureBox
        {
            Left = 110,
            Top = 144,
            Width = 200,
            Height = 200,
            SizeMode = PictureBoxSizeMode.Zoom,
            BackColor = Color.White,
            BorderStyle = BorderStyle.FixedSingle,
            Tag = "qr"
        };
        _hintLabel = new Label
        {
            Left = 20,
            Top = 354,
            Width = 380,
            Height = 48,
            TextAlign = ContentAlignment.TopCenter
        };
        var regen = new Button { Text = "New code", Left = 160, Top = 406, Width = 100 };
        regen.Click += (_, _) =>
        {
            settings.RegeneratePin();
            RefreshQr();
            PinRegenerated?.Invoke();
        };

        _startupBox = new CheckBox
        {
            Text = "Start with Windows",
            Left = 20,
            Top = 452,
            Width = 200,
            Checked = settings.LaunchAtLogin
        };

        var save = new Button { Text = "Save", Left = 210, Top = 548, Width = 85 };
        var close = new Button { Text = "Close", Left = 305, Top = 548, Width = 85 };
        save.Click += (_, _) => Save();
        close.Click += (_, _) => Close();

        Controls.AddRange(new Control[] { markBox, brandLabel, nameLabel, _nameBox, portLabel, _portBox, _qrBox, _hintLabel, regen, _startupBox, save, close });
        CompanionTheme.Apply(this);
        _hintLabel.ForeColor = CompanionTheme.Secondary;
        RefreshQr();
    }

    private void OnPreferenceChanged(object sender, UserPreferenceChangedEventArgs e)
    {
        if (e.Category is not (UserPreferenceCategory.General or UserPreferenceCategory.VisualStyle or UserPreferenceCategory.Color))
        {
            return;
        }

        CompanionTheme.Apply(this);
        _hintLabel.ForeColor = CompanionTheme.Secondary;
        _qrBox.BackColor = Color.White;
    }

    private void RefreshQr()
    {
        var hosts = LocalAddress.AllIPv4();
        var ticket = PairingTicket.Url(_settings.ComputerName, _settings.Port, _settings.Pin, hosts, _settings.ComputerId);
        _qrBox.Image?.Dispose();
        _qrBox.Image = ticket == null ? null : QrCode.Render(ticket);
        _hintLabel.Text = hosts.Count == 0
            ? "Connect this PC to Wi-Fi, then scan this code in the iPhone app."
            : "Scan this code in the iPhone app. The phone and this PC need the same Wi-Fi.";
    }

    private void Save()
    {
        var portChanged = _settings.Port != (int)_portBox.Value;
        var nextName = string.IsNullOrWhiteSpace(_nameBox.Text) ? Environment.MachineName : _nameBox.Text.Trim();
        if (nextName.Length > 64)
        {
            nextName = nextName[..64];
        }
        var nameChanged = !string.Equals(_settings.ComputerName, nextName, StringComparison.Ordinal);
        _settings.ComputerName = nextName;
        _settings.Port = (int)_portBox.Value;
        _settings.LaunchAtLogin = _startupBox.Checked;
        _settings.Save();
        LaunchAtLoginChanged?.Invoke(_settings.LaunchAtLogin);
        if (nameChanged)
        {
            NameChanged?.Invoke(nextName);
        }
        if (portChanged)
        {
            RestartRequested?.Invoke();
        }
        Close();
    }
}
