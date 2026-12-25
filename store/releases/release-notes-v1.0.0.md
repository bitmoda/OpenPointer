## OpenPointer Companion 1.0.0

The companion that lets the OpenPointer iPhone and Android apps control a Mac, Windows PC, or Linux computer. Install the download for your computer, open it, and scan its pairing code with the OpenPointer app on your phone.

| Computer | Download | Requires |
| --- | --- | --- |
| macOS | `OpenPointer-Companion-macOS-1.0.0.zip` | macOS 14 or later |
| Windows | `OpenPointerCompanion-win-x64-1.0.0.zip` | Windows 10 or later, 64-bit, .NET 8 Desktop Runtime (x64) |
| Linux | `OpenPointer-Companion-linux-1.0.0.tar.gz` | Python 3, GTK 3, PyGObject |

### macOS

Unzip, move **OpenPointer Companion** to Applications, and open it. It appears in the menu bar. Grant **Accessibility** so it can move the pointer and type, and **Screen Recording** the first time you use Zoom. The phone connects over Wi-Fi on the same network, or over Bluetooth when that network cannot reach the Mac.

### Windows

Unzip and run `OpenPointerCompanion.exe`. It appears in the system tray. Allow the Windows Firewall prompt for private networks, then open Settings from the tray icon to see the pairing code. The phone and the PC need the same Wi-Fi network.

### Linux

Extract, run `./install.sh` in the `linux` folder (installs to `~/.local`, no sudo), then start `~/.local/bin/openpointer-companion`. The phone and the computer need the same Wi-Fi network. The companion listens on port 48123.

### First release

- Pairing by QR code, with saved computers and automatic reconnect.
- Pointer, clicks, drags, scrolling, keyboard, and dictation from the phone.
- Zoom lens, Search, open apps, and photo sending.

Setup help: https://openpointer.org/support
