## OpenPointer Companion for Linux 1.0.0

The companion that lets the OpenPointer iPhone and Android apps control this computer.

**Requires:** Ubuntu or another Linux desktop with Python 3, GTK 3, and PyGObject.

### Install

1. Download `OpenPointer-Companion-linux-1.0.0.tar.gz` and extract it.
2. In the extracted `linux` folder, run `./install.sh`. It installs to `~/.local` and does not need sudo.
3. Start `~/.local/bin/openpointer-companion`, or open OpenPointer Companion from the app list.
4. Scan the pairing code in the companion window with the OpenPointer app on your phone.

The phone and the computer need to be on the same Wi-Fi network. Linux does not accept the phone over Bluetooth. The companion listens on port 48123, which must be reachable on the local network. On Wayland, Ubuntu may ask to allow remote desktop control.

### First release

- Pairing by QR code, with saved computers and automatic reconnect.
- Pointer, clicks, drags, scrolling, keyboard, and dictation from the phone.
- Zoom lens, Search (Super key), open apps, and photo sending.

Setup help: https://openpointer.org/support
