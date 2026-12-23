"""Linux companion application."""

from __future__ import annotations

import os
import socket
import sys
from pathlib import Path

import gi

gi.require_version("Gtk", "3.0")
from gi.repository import GLib, Gtk

from .audio import AudioController
from .cursor import CursorOverlay
from .focus import FocusTracker
from .keyboard import KeyboardController
from .lens import LensController
from .mouse import MouseController
from .portal import PortalInput
from .server import ControlServer
from .settings import AppSettings, settings_dir
from .ui import CompanionUI
from .xtest import XTest, _ensure_session_env


class CompanionApp:
    def __init__(self) -> None:
        _ensure_session_env()
        os.environ.setdefault("GDK_BACKEND", "x11")
        GLib.set_prgname("openpointer-companion")
        GLib.set_application_name("OpenPointer Companion")
        self.settings = AppSettings.load()
        self.xtest = XTest()
        self.portal = PortalInput()
        self.mouse = MouseController(self.xtest, self.portal)
        self.keyboard = KeyboardController(self.xtest, portal=self.portal)
        self.focus = FocusTracker()
        self.audio = AudioController()
        self.lens = LensController(self.xtest)
        self.cursor = CursorOverlay(self.xtest)
        self.server = ControlServer(self.settings, self.mouse, self.keyboard, self.focus, self.audio, self.lens)
        self.ui = CompanionUI(self)
        self.keyboard._paste_image = self.ui.paste_image_bytes
        self.lens.bind_ui(self.ui.run_on_ui)
        self.cursor.bind_ui(self.ui.run_on_ui)
        self.mouse.bind_cursor(self.cursor)
        self.server.on_client_change = lambda name: self.ui.run_on_ui(lambda: self._client_changed(name))
        self.server.on_error = lambda message: self.ui.run_on_ui(lambda: self._show_error(message))
        self._lock_socket: socket.socket | None = None

    def run(self) -> int:
        if not self._claim_instance():
            self._notify_existing()
            return 0
        try:
            self.server.start()
        except OSError as exc:
            self._show_error(f"OpenPointer Companion could not start the listener on port {self.settings.port}.\n\n{exc}")
        self.apply_launch_at_login(self.settings.launch_at_login)
        self.ui.show()
        GLib.idle_add(self._start_remote_desktop)
        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, 2, self._on_signal)
        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, 15, self._on_signal)
        Gtk.main()
        return 0

    def _start_remote_desktop(self) -> bool:
        try:
            token = self.portal.start(self.settings.remote_desktop_token)
            if token and token != self.settings.remote_desktop_token:
                self.settings.remote_desktop_token = token
                self.settings.save()
            self.ui.refresh()
        except Exception as exc:
            self.portal.close()
            self._show_error(
                "OpenPointer Companion needs permission to move the pointer and type.\n\n"
                "Allow remote desktop control if Ubuntu asks, then reopen the companion.\n\n"
                f"{exc}"
            )
        return False

    def restart_server(self) -> None:
        self.server.stop()
        try:
            self.server.start()
        except OSError as exc:
            self._show_error(f"OpenPointer Companion could not start the listener on port {self.settings.port}.\n\n{exc}")
        self.ui.refresh()

    def disconnect_phone(self) -> None:
        self.server.disconnect_client(notifying_phone=True)
        self._client_changed(None)

    def _client_changed(self, name: str | None) -> None:
        self.ui.set_client(name)
        if name:
            self.cursor.show()
        else:
            self.cursor.hide()

    def apply_launch_at_login(self, enabled: bool) -> None:
        autostart = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config")) / "autostart"
        desktop = autostart / "openpointer-companion.desktop"
        try:
            if enabled:
                autostart.mkdir(parents=True, exist_ok=True)
                launcher = Path.home() / ".local" / "bin" / "openpointer-companion"
                desktop.write_text(
                    "\n".join(
                        [
                            "[Desktop Entry]",
                            "Type=Application",
                            "Name=OpenPointer Companion",
                            f"Exec={launcher}",
                            "X-GNOME-Autostart-enabled=true",
                            "",
                        ]
                    ),
                    encoding="utf-8",
                )
            elif desktop.exists():
                desktop.unlink()
        except OSError:
            return

    def quit(self) -> None:
        self.server.stop()
        self.cursor.hide()
        self.portal.close()
        self.xtest.close()
        if self._lock_socket is not None:
            try:
                self._lock_socket.close()
            except OSError:
                pass
        Gtk.main_quit()

    def _on_signal(self) -> bool:
        self.quit()
        return False

    def _show_error(self, message: str) -> None:
        dialog = Gtk.MessageDialog(
            transient_for=self.ui.window,
            flags=0,
            message_type=Gtk.MessageType.ERROR,
            buttons=Gtk.ButtonsType.OK,
            text="OpenPointer Companion",
        )
        dialog.format_secondary_text(message)
        dialog.run()
        dialog.destroy()

    def _claim_instance(self) -> bool:
        settings_dir().mkdir(parents=True, exist_ok=True)
        path = settings_dir() / "companion.sock"
        probe = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        try:
            probe.connect(str(path))
            probe.close()
            return False
        except OSError:
            probe.close()
        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        try:
            if path.exists():
                path.unlink()
            sock.bind(str(path))
            sock.listen(1)
            sock.setblocking(False)
            self._lock_socket = sock
            GLib.io_add_watch(sock.fileno(), GLib.IO_IN, self._on_instance_message)
            return True
        except OSError:
            sock.close()
            return False

    def _on_instance_message(self, *_args) -> bool:
        if self._lock_socket is None:
            return False
        try:
            conn, _addr = self._lock_socket.accept()
            conn.recv(64)
            conn.close()
        except OSError:
            return True
        self.ui.show()
        return True

    def _notify_existing(self) -> None:
        path = settings_dir() / "companion.sock"
        try:
            sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            sock.connect(str(path))
            sock.sendall(b"show")
            sock.close()
        except OSError:
            print("OpenPointer Companion is already running.", file=sys.stderr)


def main() -> int:
    app = CompanionApp()
    return app.run()
