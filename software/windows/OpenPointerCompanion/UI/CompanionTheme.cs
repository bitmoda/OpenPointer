using Microsoft.Win32;

namespace OpenPointerCompanion.UI;

internal static class CompanionTheme
{
    public static bool IsDark
    {
        get
        {
            try
            {
                using var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize");
                return key?.GetValue("AppsUseLightTheme") is int value && value == 0;
            }
            catch
            {
                return false;
            }
        }
    }

    public static Color Field => IsDark ? Color.Black : Color.FromArgb(0xF7, 0xF8, 0xFB);
    public static Color Ink => IsDark ? Color.White : Color.FromArgb(0x11, 0x11, 0x11);
    public static Color Secondary => IsDark ? Color.FromArgb(0xB8, 0xB8, 0xB8) : Color.FromArgb(0x5C, 0x65, 0x70);
    public static Color Input => IsDark ? Color.FromArgb(0x1C, 0x1C, 0x1E) : Color.White;
    public static Color Button => IsDark ? Color.FromArgb(0x2C, 0x2C, 0x2E) : Color.FromArgb(0xE8, 0xEA, 0xEF);

    public static void Apply(Control root)
    {
        ApplyOne(root);
        foreach (Control child in root.Controls)
        {
            Apply(child);
        }
    }

    public static void Apply(ToolStrip menu)
    {
        menu.BackColor = Field;
        menu.ForeColor = Ink;
        menu.Renderer = new ToolStripProfessionalRenderer(new CompanionColorTable());
        foreach (ToolStripItem item in menu.Items)
        {
            item.BackColor = Field;
            item.ForeColor = item.Enabled ? Ink : Secondary;
        }
    }

    private static void ApplyOne(Control control)
    {
        switch (control)
        {
        case Form form:
            form.BackColor = Field;
            form.ForeColor = Ink;
            break;
        case TextBox or NumericUpDown:
            control.BackColor = Input;
            control.ForeColor = Ink;
            break;
        case Button button:
            button.BackColor = Button;
            button.ForeColor = Ink;
            button.FlatStyle = FlatStyle.Flat;
            button.FlatAppearance.BorderColor = IsDark ? Color.FromArgb(0x3A, 0x3A, 0x3C) : Color.FromArgb(0xD5, 0xDA, 0xE2);
            break;
        case PictureBox picture when picture.Tag as string == "mark":
            picture.BackColor = Field;
            break;
        case PictureBox picture when picture.BackColor == Color.White || picture.Tag as string == "qr":
            picture.BackColor = Color.White;
            break;
        case Label label:
            label.ForeColor = Ink;
            label.BackColor = Field;
            break;
        case CheckBox check:
            check.ForeColor = Ink;
            check.BackColor = Field;
            break;
        default:
            control.BackColor = Field;
            control.ForeColor = Ink;
            break;
        }
    }

    private sealed class CompanionColorTable : ProfessionalColorTable
    {
        public override Color ToolStripDropDownBackground => Field;
        public override Color ImageMarginGradientBegin => Field;
        public override Color ImageMarginGradientMiddle => Field;
        public override Color ImageMarginGradientEnd => Field;
        public override Color MenuBorder => IsDark ? Color.FromArgb(0x3A, 0x3A, 0x3C) : Color.FromArgb(0xD5, 0xDA, 0xE2);
        public override Color MenuItemBorder => Color.FromArgb(0x62, 0xA8, 0xF0);
        public override Color MenuItemSelected => IsDark ? Color.FromArgb(0x2C, 0x2C, 0x2E) : Color.FromArgb(0xE8, 0xEA, 0xEF);
        public override Color SeparatorDark => IsDark ? Color.FromArgb(0x3A, 0x3A, 0x3C) : Color.FromArgb(0xD5, 0xDA, 0xE2);
        public override Color SeparatorLight => Field;
    }
}
