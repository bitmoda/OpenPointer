"""On-screen pointer sprite for GNOME sessions that move the pointer without painting the cursor."""

from __future__ import annotations

from .xtest import XTest


class CursorOverlay:
    def __init__(self, xtest: XTest) -> None:
        self._xtest = xtest
        self._on_ui = None
        self._window = None
        self._visible = False
        self._ticking = False
        self._last_key: tuple | None = None

    def bind_ui(self, callback) -> None:
        self._on_ui = callback

    def show(self) -> None:
        self._run(self._show)

    def hide(self) -> None:
        self._run(self._hide)

    def follow(self) -> None:
        self._run(self._follow)

    def _run(self, callback) -> None:
        if self._on_ui:
            self._on_ui(callback)
            return
        callback()

    def _show(self) -> None:
        if self._window is None:
            self._window = _CursorWindow(self._xtest)
        self._visible = True
        self._window.show()
        self._follow()
        if not self._ticking:
            self._ticking = True
            from gi.repository import GLib

            GLib.timeout_add(16, self._tick)

    def _hide(self) -> None:
        self._visible = False
        self._ticking = False
        if self._window is not None:
            self._window.hide()

    def _follow(self) -> None:
        if self._visible and self._window is not None:
            self._window.follow()

    def _tick(self) -> bool:
        if not self._visible or self._window is None:
            self._ticking = False
            return False
        self._window.follow()
        return True


class _CursorWindow:
    def __init__(self, xtest: XTest) -> None:
        import gi

        gi.require_version("Gtk", "3.0")
        gi.require_version("Gdk", "3.0")
        gi.require_version("GdkPixbuf", "2.0")
        from gi.repository import Gdk, GdkPixbuf, Gtk

        self._xtest = xtest
        self._GdkPixbuf = GdkPixbuf
        self._last_image: bytes | None = None
        self.window = Gtk.Window(type=Gtk.WindowType.TOPLEVEL)
        self.window.set_title("OpenPointer Cursor")
        self.window.set_decorated(False)
        self.window.set_keep_above(True)
        self.window.set_accept_focus(False)
        self.window.set_focus_on_map(False)
        self.window.set_skip_taskbar_hint(True)
        self.window.set_skip_pager_hint(True)
        self.window.set_app_paintable(True)
        self.window.set_resizable(False)
        self.window.set_type_hint(Gdk.WindowTypeHint.NOTIFICATION)
        self.window.stick()
        screen = self.window.get_screen()
        visual = screen.get_rgba_visual()
        if visual is not None:
            self.window.set_visual(visual)
        self.image = Gtk.Image()
        self.window.add(self.image)
        self.window.override_background_color(Gtk.StateFlags.NORMAL, Gdk.RGBA(0, 0, 0, 0))
        self.window.connect("realize", self._on_realize)
        self.window.connect("map-event", self._on_realize)

    def show(self) -> None:
        self.window.show_all()
        self._make_click_through()

    def hide(self) -> None:
        self.window.hide()

    def follow(self) -> None:
        sprite = None
        try:
            sprite = self._xtest.cursor_image()
        except Exception:
            sprite = None
        if sprite is None:
            try:
                x, y = self._xtest.pointer()
            except Exception:
                return
            hot_x, hot_y, width, height, rgba = 0, 0, 12, 19, _fallback_rgba()
        else:
            x, y, hot_x, hot_y, width, height, rgba = sprite
        self.window.move(int(x - hot_x), int(y - hot_y))
        gdk_window = self.window.get_window()
        if gdk_window is not None:
            gdk_window.raise_()
        if rgba != self._last_image:
            pixbuf = self._GdkPixbuf.Pixbuf.new_from_bytes(
                _as_bytes(rgba),
                self._GdkPixbuf.Colorspace.RGB,
                True,
                8,
                width,
                height,
                width * 4,
            )
            self.image.set_from_pixbuf(pixbuf)
            self.window.resize(width, height)
            self._last_image = rgba
            self._make_click_through()
        self.window.queue_draw()

    def _on_realize(self, *_args) -> bool:
        self._make_click_through()
        return False

    def _make_click_through(self) -> None:
        make_window_click_through(self.window)

def make_window_click_through(window) -> None:
    """Let clicks pass through an overlay. Cairo GI bindings are often missing on Ubuntu."""
    gdk_window = window.get_window()
    if gdk_window is None:
        return
    if _empty_x11_input_shape(gdk_window):
        return
    try:
        import cairo

        gdk_window.input_shape_combine_region(cairo.Region(), 0, 0)
        return
    except Exception:
        pass
    try:
        import gi

        gi.require_version("cairo", "1.0")
        from gi.repository import cairo as cairo_repo

        gdk_window.input_shape_combine_region(cairo_repo.Region(), 0, 0)
    except Exception:
        return


def _empty_x11_input_shape(gdk_window) -> bool:
    xid = _gdk_xid(gdk_window)
    if not xid:
        return False
    try:
        import ctypes
        import ctypes.util

        x11 = ctypes.cdll.LoadLibrary(ctypes.util.find_library("X11"))
        xext = ctypes.cdll.LoadLibrary(ctypes.util.find_library("Xext"))
        x11.XOpenDisplay.restype = ctypes.c_void_p
        display = x11.XOpenDisplay(None)
        if not display:
            return False
        xext.XShapeCombineRectangles.argtypes = [
            ctypes.c_void_p,
            ctypes.c_ulong,
            ctypes.c_int,
            ctypes.c_int,
            ctypes.c_int,
            ctypes.c_void_p,
            ctypes.c_int,
            ctypes.c_int,
            ctypes.c_int,
        ]
        # ShapeInput = 2, ShapeSet = 0, Unsorted = 0. Zero rectangles means no input hit area.
        xext.XShapeCombineRectangles(display, xid, 2, 0, 0, None, 0, 0, 0)
        x11.XFlush(display)
        x11.XCloseDisplay(display)
        return True
    except Exception:
        return False


def _gdk_xid(gdk_window) -> int:
    getter = getattr(gdk_window, "get_xid", None)
    if callable(getter):
        try:
            return int(getter())
        except Exception:
            pass
    try:
        import gi

        gi.require_version("GdkX11", "3.0")
        from gi.repository import GdkX11

        return int(GdkX11.X11Window.get_xid(gdk_window))
    except Exception:
        return 0


def _as_bytes(data: bytes):
    from gi.repository import GLib

    return GLib.Bytes.new(data)


def _fallback_rgba() -> bytes:
    # Simple 12x19 arrow used only if the session cursor image is unavailable.
    width, height = 12, 19
    pixels = bytearray(width * height * 4)
    rows = [
        "#...........",
        "##..........",
        "#.#.........",
        "#..#........",
        "#...#.......",
        "#....#......",
        "#.....#.....",
        "#......#....",
        "#.......#...",
        "#........#..",
        "#.........#.",
        "#......#####",
        "#...#..#....",
        "#..#.#.#....",
        "#.#...#.#...",
        "##....#.#...",
        "#......#.#..",
        ".......#.#..",
        "........#...",
    ]
    for y, row in enumerate(rows):
        for x, cell in enumerate(row):
            if cell == ".":
                continue
            dest = (y * width + x) * 4
            if cell == "#":
                pixels[dest : dest + 4] = b"\x00\x00\x00\xff"
    # Fill the interior white so the arrow reads on dark and light backgrounds.
    interior = [
        (1, 2), (1, 3), (2, 3), (1, 4), (2, 4), (3, 4),
        (1, 5), (2, 5), (3, 5), (4, 5),
        (1, 6), (2, 6), (3, 6), (4, 6), (5, 6),
        (1, 7), (2, 7), (3, 7), (4, 7), (5, 7), (6, 7),
        (1, 8), (2, 8), (3, 8), (4, 8), (5, 8), (6, 8), (7, 8),
        (1, 9), (2, 9), (3, 9), (4, 9), (5, 9), (6, 9), (7, 9), (8, 9),
        (1, 10), (2, 10), (3, 10), (4, 10), (5, 10), (6, 10),
        (1, 11), (2, 11), (3, 11), (4, 11),
        (1, 12), (2, 12), (4, 12), (5, 12),
        (1, 13), (4, 13), (5, 13),
        (1, 14), (5, 14),
    ]
    for x, y in interior:
        dest = (y * width + x) * 4
        pixels[dest : dest + 4] = b"\xff\xff\xff\xff"
    return bytes(pixels)
