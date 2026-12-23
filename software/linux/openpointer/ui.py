"""GTK companion window, pairing code, and optional tray icon."""

from __future__ import annotations

import ctypes
import os
from pathlib import Path

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import Gdk, GdkPixbuf, GLib, Gtk

from . import protocol
from .pairing import all_ipv4, pairing_url
from .qrcode import render_png
from .settings import AppSettings

ASSETS = Path(__file__).resolve().parent.parent / "assets"


class CompanionUI:
    def __init__(self, app: "CompanionApp") -> None:
        self.app = app
        self.settings = app.settings
        self.client_name: str | None = None
        self.window: Gtk.Window | None = None
        self.status_label: Gtk.Label | None = None
        self.qr_image: Gtk.Image | None = None
        self.hint_label: Gtk.Label | None = None
        self.name_entry: Gtk.Entry | None = None
        self.port_entry: Gtk.SpinButton | None = None
        self.startup_check: Gtk.CheckButton | None = None
        self._indicator = None
        self._tray_menu = None
        self._build_window()
        self._build_tray()
        self.refresh()

    def show(self) -> None:
        if self.window is None:
            self._build_window()
        assert self.window is not None
        self.window.show_all()
        self.window.present()

    def set_client(self, name: str | None) -> None:
        self.client_name = name
        self.refresh()

    def refresh(self) -> None:
        if self.status_label is not None:
            if self.client_name:
                self.status_label.set_text(f"Phone connected: {self.client_name}")
            else:
                self.status_label.set_text("Waiting for a phone")
        self._refresh_qr()
        self._rebuild_tray_menu()

    def run_on_ui(self, callback) -> None:
        GLib.idle_add(self._run_idle, callback)

    def _run_idle(self, callback) -> bool:
        callback()
        return False

    def _build_window(self) -> None:
        window = Gtk.Window(title="OpenPointer Companion")
        window.set_default_size(420, 640)
        window.set_resizable(False)
        window.set_position(Gtk.WindowPosition.CENTER)
        icon = _pixbuf(ASSETS / "icon-light.png") or _pixbuf(ASSETS / "mark.png")
        if icon is not None:
            window.set_icon(icon)
        window.connect("delete-event", self._on_delete)

        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        box.set_border_width(18)
        window.add(box)

        header = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        mark = _image(ASSETS / "mark.png", 32)
        if mark is not None:
            header.pack_start(mark, False, False, 0)
        title = Gtk.Label()
        title.set_markup("<b>OpenPointer</b>")
        title.set_xalign(0)
        header.pack_start(title, True, True, 0)
        box.pack_start(header, False, False, 0)

        self.status_label = Gtk.Label(label="Waiting for a phone")
        self.status_label.set_xalign(0)
        box.pack_start(self.status_label, False, False, 0)

        grid = Gtk.Grid(column_spacing=12, row_spacing=8)
        name_label = Gtk.Label(label="Computer name")
        name_label.set_xalign(0)
        self.name_entry = Gtk.Entry()
        self.name_entry.set_text(self.settings.computer_name)
        port_label = Gtk.Label(label="Port")
        port_label.set_xalign(0)
        self.port_entry = Gtk.SpinButton.new_with_range(1, 65535, 1)
        self.port_entry.set_value(self.settings.port)
        grid.attach(name_label, 0, 0, 1, 1)
        grid.attach(self.name_entry, 1, 0, 1, 1)
        grid.attach(port_label, 0, 1, 1, 1)
        grid.attach(self.port_entry, 1, 1, 1, 1)
        box.pack_start(grid, False, False, 0)

        qr_frame = Gtk.EventBox()
        qr_frame.override_background_color(Gtk.StateFlags.NORMAL, Gdk.RGBA(1, 1, 1, 1))
        self.qr_image = Gtk.Image()
        self.qr_image.set_size_request(280, 280)
        qr_frame.add(self.qr_image)
        qr_align = Gtk.Alignment.new(0.5, 0.5, 0, 0)
        qr_align.add(qr_frame)
        box.pack_start(qr_align, False, False, 0)

        self.hint_label = Gtk.Label()
        self.hint_label.set_line_wrap(True)
        self.hint_label.set_justify(Gtk.Justification.CENTER)
        box.pack_start(self.hint_label, False, False, 0)

        regen = Gtk.Button(label="New code")
        regen.connect("clicked", self._on_new_code)
        regen_align = Gtk.Alignment.new(0.5, 0.5, 0, 0)
        regen_align.add(regen)
        box.pack_start(regen_align, False, False, 0)

        self.startup_check = Gtk.CheckButton(label="Start with Linux")
        self.startup_check.set_active(self.settings.launch_at_login)
        box.pack_start(self.startup_check, False, False, 0)

        buttons = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        buttons.set_halign(Gtk.Align.END)
        disconnect = Gtk.Button(label="Disconnect")
        disconnect.connect("clicked", lambda *_: self.app.disconnect_phone())
        save = Gtk.Button(label="Save")
        save.connect("clicked", self._on_save)
        close = Gtk.Button(label="Close")
        close.connect("clicked", lambda *_: window.hide())
        buttons.pack_start(disconnect, False, False, 0)
        buttons.pack_start(save, False, False, 0)
        buttons.pack_start(close, False, False, 0)
        box.pack_end(buttons, False, False, 0)

        self.window = window

    def _on_delete(self, *_args) -> bool:
        if self.window is not None:
            self.window.hide()
        return True

    def _on_new_code(self, *_args) -> None:
        self.settings.regenerate_pin()
        self.app.server.disconnect_client()
        self.refresh()

    def _on_save(self, *_args) -> None:
        assert self.name_entry is not None and self.port_entry is not None and self.startup_check is not None
        port_changed = self.settings.port != int(self.port_entry.get_value())
        name = self.name_entry.get_text().strip() or self.settings.computer_name
        if len(name) > 64:
            name = name[:64]
        name_changed = name != self.settings.computer_name
        self.settings.computer_name = name
        self.settings.port = int(self.port_entry.get_value())
        self.settings.launch_at_login = self.startup_check.get_active()
        self.settings.save()
        self.app.apply_launch_at_login(self.settings.launch_at_login)
        if name_changed:
            self.app.server.send_to_client(protocol.computer_name(name))
        if port_changed:
            self.app.restart_server()
        self.refresh()
        if self.window is not None:
            self.window.hide()

    def _refresh_qr(self) -> None:
        if self.qr_image is None or self.hint_label is None:
            return
        hosts = all_ipv4()
        ticket = pairing_url(self.settings.computer_name, self.settings.port, self.settings.pin, hosts, self.settings.computer_id)
        png = render_png(ticket, scale=8, quiet=4) if ticket else None
        if png:
            loader = GdkPixbuf.PixbufLoader.new_with_type("png")
            loader.write(png)
            loader.close()
            pixbuf = loader.get_pixbuf()
            if pixbuf is not None:
                scaled = pixbuf.scale_simple(280, 280, GdkPixbuf.InterpType.NEAREST)
                self.qr_image.set_from_pixbuf(scaled)
        if hosts:
            hint = "Scan this code in the phone app. The phone and this computer need the same Wi-Fi."
        else:
            hint = "Connect this computer to Wi-Fi, then scan this code in the phone app."
        if not self.app.portal.ready:
            hint += " Allow remote desktop control if Ubuntu asks, so the pointer can move on this screen."
        self.hint_label.set_text(hint)

    def _build_tray(self) -> None:
        try:
            self._indicator = _AppIndicator()
        except Exception:
            self._indicator = None
        self._rebuild_tray_menu()

    def _rebuild_tray_menu(self) -> None:
        if self._indicator is None:
            return
        menu = Gtk.Menu()
        title = Gtk.MenuItem(label="OpenPointer")
        title.set_sensitive(False)
        menu.append(title)
        status = Gtk.MenuItem(label=("Waiting for a phone" if not self.client_name else f"Phone connected: {self.client_name}"))
        status.set_sensitive(False)
        menu.append(status)
        menu.append(Gtk.SeparatorMenuItem())
        computer = Gtk.MenuItem(label=f"Computer: {self.settings.computer_name}")
        computer.set_sensitive(False)
        menu.append(computer)
        port = Gtk.MenuItem(label=f"Port: {self.settings.port}")
        port.set_sensitive(False)
        menu.append(port)
        hint = Gtk.MenuItem(label="Open Settings and scan the pairing code")
        hint.set_sensitive(False)
        menu.append(hint)
        menu.append(Gtk.SeparatorMenuItem())
        settings_item = Gtk.MenuItem(label="Settings")
        settings_item.connect("activate", lambda *_: self.show())
        menu.append(settings_item)
        if self.client_name:
            disconnect = Gtk.MenuItem(label="Disconnect phone")
            disconnect.connect("activate", lambda *_: self.app.disconnect_phone())
            menu.append(disconnect)
        quit_item = Gtk.MenuItem(label="Quit")
        quit_item.connect("activate", lambda *_: self.app.quit())
        menu.append(quit_item)
        menu.show_all()
        self._tray_menu = menu
        self._indicator.set_menu(menu)

    def paste_image_bytes(self, data: bytes) -> None:
        def run() -> None:
            try:
                loader = GdkPixbuf.PixbufLoader()
                loader.write(data)
                loader.close()
                pixbuf = loader.get_pixbuf()
                if pixbuf is None:
                    return
                clipboard = Gtk.Clipboard.get(Gdk.SELECTION_CLIPBOARD)
                clipboard.set_image(pixbuf)
                clipboard.store()
            except Exception:
                return
            GLib.timeout_add(80, self._paste_after_clipboard)

        self.run_on_ui(run)

    def _paste_after_clipboard(self) -> bool:
        self.app.keyboard.paste_clipboard_shortcut()
        return False


class _AppIndicator:
    def __init__(self) -> None:
        self._lib = ctypes.cdll.LoadLibrary("libayatana-appindicator3.so.1")
        self._lib.app_indicator_new.restype = ctypes.c_void_p
        self._lib.app_indicator_new.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_int]
        self._lib.app_indicator_set_status.argtypes = [ctypes.c_void_p, ctypes.c_int]
        self._lib.app_indicator_set_menu.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
        self._lib.app_indicator_set_title.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
        icon = str(ASSETS / "mark.png")
        if not os.path.isfile(icon):
            icon = "openpointer"
        self._ptr = self._lib.app_indicator_new(b"openpointer-companion", icon.encode("utf-8"), 0)
        if not self._ptr:
            raise RuntimeError("Could not create the tray icon")
        self._lib.app_indicator_set_status(self._ptr, 1)
        self._lib.app_indicator_set_title(self._ptr, b"OpenPointer Companion")

    def set_menu(self, menu: Gtk.Menu) -> None:
        pointer = _gpointer(menu)
        if pointer:
            self._lib.app_indicator_set_menu(self._ptr, pointer)


def _gpointer(obj) -> int:
    capsule = getattr(obj, "__gpointer__", None)
    if capsule is None:
        return 0
    getter = ctypes.pythonapi.PyCapsule_GetPointer
    getter.restype = ctypes.c_void_p
    getter.argtypes = [ctypes.py_object, ctypes.c_char_p]
    try:
        pointer = getter(capsule, None)
    except Exception:
        return 0
    return int(pointer or 0)


def _pixbuf(path: Path):
    if not path.is_file():
        return None
    try:
        return GdkPixbuf.Pixbuf.new_from_file(str(path))
    except Exception:
        return None


def _image(path: Path, size: int):
    pixbuf = _pixbuf(path)
    if pixbuf is None:
        return None
    scaled = pixbuf.scale_simple(size, size, GdkPixbuf.InterpType.BILINEAR)
    return Gtk.Image.new_from_pixbuf(scaled)
