"""Circular magnifier that follows the pointer while zoom is held."""

from __future__ import annotations

import threading

from .xtest import XTest

DIAMETER = 720


class LensController:
    def __init__(self, xtest: XTest) -> None:
        self._xtest = xtest
        self._on_ui = None
        self._window = None
        self._amount = 0.0
        self._visible = False

    def bind_ui(self, callback) -> None:
        self._on_ui = callback

    def set(self, on: bool, amount: float = 0.0) -> None:
        if self._on_ui:
            self._on_ui(lambda: self._set_ui(on, amount))
            return
        self._set_ui(on, amount)

    def hide(self) -> None:
        self.set(False)

    def _set_ui(self, on: bool, amount: float) -> None:
        import gi

        gi.require_version("Gtk", "3.0")
        gi.require_version("Gdk", "3.0")
        from gi.repository import Gdk, GLib, Gtk

        if not on:
            self._visible = False
            if self._window is not None:
                self._window.hide()
            return
        self._amount = max(0.0, min(1.0, amount))
        if self._window is None:
            self._window = _LensWindow(self._xtest)
        self._window.set_amount(self._amount)
        self._visible = True
        self._window.follow()
        self._window.show_all()
        if not getattr(self._window, "_ticking", False):
            self._window._ticking = True

            def tick() -> bool:
                if not self._visible or self._window is None:
                    if self._window is not None:
                        self._window._ticking = False
                    return False
                self._window.follow()
                return True

            GLib.timeout_add(16, tick)


class _LensWindow:
    def __init__(self, xtest: XTest) -> None:
        import gi

        gi.require_version("Gtk", "3.0")
        gi.require_version("Gdk", "3.0")
        from gi.repository import Gdk, Gtk

        self._xtest = xtest
        self._magnification = 2.4
        self._ticking = False
        self.window = Gtk.Window(type=Gtk.WindowType.POPUP)
        self.window.set_decorated(False)
        self.window.set_keep_above(True)
        self.window.set_accept_focus(False)
        self.window.set_skip_taskbar_hint(True)
        self.window.set_skip_pager_hint(True)
        self.window.set_app_paintable(True)
        self.window.set_default_size(DIAMETER, DIAMETER)
        self.image = Gtk.Image()
        self.window.add(self.image)
        screen = self.window.get_screen()
        visual = screen.get_rgba_visual()
        if visual is not None:
            self.window.set_visual(visual)

    def set_amount(self, amount: float) -> None:
        self._magnification = 2.4 + amount * (4.8 - 2.4)

    def show_all(self) -> None:
        self.window.show_all()
        from .cursor import make_window_click_through

        make_window_click_through(self.window)

    def hide(self) -> None:
        self.window.hide()

    def follow(self) -> None:
        try:
            x, y = self._xtest.pointer()
        except Exception:
            return
        self.window.move(int(x - DIAMETER / 2), int(y - DIAMETER / 2))
        pixbuf = self._capture(x, y)
        if pixbuf is not None:
            self.image.set_from_pixbuf(pixbuf)
            self.image.queue_draw()

    def _capture(self, x: int, y: int):
        import gi

        gi.require_version("GdkPixbuf", "2.0")
        from gi.repository import GdkPixbuf

        side = max(8, int(round(DIAMETER / self._magnification)))
        left = int(x - side / 2)
        top = int(y - side / 2)
        rgb = None
        try:
            rgb = self._xtest.capture(left, top, side, side)
        except Exception:
            rgb = None
        if not rgb or _looks_empty(rgb):
            return None
        pixbuf = GdkPixbuf.Pixbuf.new_from_bytes(
            _as_bytes(rgb),
            GdkPixbuf.Colorspace.RGB,
            False,
            8,
            side,
            side,
            side * 3,
        )
        scaled = pixbuf.scale_simple(DIAMETER, DIAMETER, GdkPixbuf.InterpType.BILINEAR)
        return _circle_pixbuf(scaled)


def _as_bytes(data: bytes):
    from gi.repository import GLib

    return GLib.Bytes.new(data)


def _looks_empty(rgb: bytes) -> bool:
    sample = rgb[: min(len(rgb), 300)]
    return not sample or all(byte == 0 for byte in sample)


def _circle_pixbuf(pixbuf):
    import gi

    gi.require_version("GdkPixbuf", "2.0")
    from gi.repository import GdkPixbuf

    width = pixbuf.get_width()
    height = pixbuf.get_height()
    rgba = pixbuf.add_alpha(False, 0, 0, 0)
    pixels = rgba.get_pixels()
    rowstride = rgba.get_rowstride()
    channels = rgba.get_n_channels()
    cx = (width - 1) / 2
    cy = (height - 1) / 2
    radius = min(cx, cy)
    buf = bytearray(pixels)
    for y in range(height):
        for x in range(width):
            dx = x - cx
            dy = y - cy
            if dx * dx + dy * dy > radius * radius:
                index = y * rowstride + x * channels
                buf[index + 3] = 0
    return GdkPixbuf.Pixbuf.new_from_bytes(
        _as_bytes(bytes(buf)),
        GdkPixbuf.Colorspace.RGB,
        True,
        8,
        width,
        height,
        rowstride,
    )
