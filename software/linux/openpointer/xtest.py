"""XTest pointer and keyboard injection for the graphical session."""

from __future__ import annotations

import ctypes
import ctypes.util
import os
import threading
import time
from pathlib import Path


class XTestError(RuntimeError):
    pass


class XTest:
    def __init__(self) -> None:
        self._lock = threading.RLock()
        self._x11 = ctypes.cdll.LoadLibrary(ctypes.util.find_library("X11") or "libX11.so.6")
        self._xtst = ctypes.cdll.LoadLibrary(ctypes.util.find_library("Xtst") or "libXtst.so.6")
        self._bind()
        self._display = None
        self._root = 0
        self._spare_keycode = 0
        self._xfixes = None
        self._open()

    def close(self) -> None:
        with self._lock:
            if self._display:
                self._x11.XCloseDisplay(self._display)
                self._display = None

    def pointer(self) -> tuple[int, int]:
        with self._lock:
            self._ensure()
            root_ret = ctypes.c_ulong()
            child = ctypes.c_ulong()
            rx = ctypes.c_int()
            ry = ctypes.c_int()
            wx = ctypes.c_int()
            wy = ctypes.c_int()
            mask = ctypes.c_uint()
            ok = self._x11.XQueryPointer(
                self._display,
                self._root,
                ctypes.byref(root_ret),
                ctypes.byref(child),
                ctypes.byref(rx),
                ctypes.byref(ry),
                ctypes.byref(wx),
                ctypes.byref(wy),
                ctypes.byref(mask),
            )
            if not ok:
                raise XTestError("Could not read the pointer position")
            return rx.value, ry.value

    def screens(self) -> list[tuple[int, int, int, int]]:
        with self._lock:
            self._ensure()
            width = self._x11.XDisplayWidth(self._display, self._x11.XDefaultScreen(self._display))
            height = self._x11.XDisplayHeight(self._display, self._x11.XDefaultScreen(self._display))
            rects = [(0, 0, int(width), int(height))]
            extra = self._randr_screens()
            return extra or rects

    def move_to(self, x: int, y: int) -> None:
        with self._lock:
            self._ensure()
            self._xtst.XTestFakeMotionEvent(self._display, -1, int(x), int(y), 0)
            self._x11.XFlush(self._display)

    def button(self, button: int, down: bool) -> None:
        with self._lock:
            self._ensure()
            self._xtst.XTestFakeButtonEvent(self._display, int(button), 1 if down else 0, 0)
            self._x11.XFlush(self._display)

    def click_button(self, button: int) -> None:
        self.button(button, True)
        self.button(button, False)

    def keysym(self, keysym: int, down: bool) -> None:
        with self._lock:
            self._ensure()
            keycode = self._keycode_for(keysym)
            self._xtst.XTestFakeKeyEvent(self._display, keycode, 1 if down else 0, 0)
            self._x11.XFlush(self._display)

    def tap_keysym(self, keysym: int) -> None:
        self.keysym(keysym, True)
        self.keysym(keysym, False)

    def type_text(self, text: str) -> None:
        for char in text:
            if char == "\n":
                self.tap_keysym(0xFF0D)
                continue
            self._type_char(char)

    def cursor_image(self) -> tuple[int, int, int, int, int, int, bytes] | None:
        with self._lock:
            self._ensure()
            if self._xfixes is None:
                return None
            image = self._xfixes.XFixesGetCursorImage(self._display)
            if not image:
                return None
            try:
                cursor = ctypes.cast(image, ctypes.POINTER(_XFixesCursorImage)).contents
                width = int(cursor.width)
                height = int(cursor.height)
                if width <= 0 or height <= 0 or not cursor.pixels:
                    return None
                rgba = bytearray(width * height * 4)
                nonzero = 0
                for index in range(width * height):
                    pixel = int(cursor.pixels[index]) & 0xFFFFFFFF
                    alpha = (pixel >> 24) & 0xFF
                    red = (pixel >> 16) & 0xFF
                    green = (pixel >> 8) & 0xFF
                    blue = pixel & 0xFF
                    if alpha:
                        nonzero += 1
                        if alpha < 255:
                            red = min(255, red * 255 // alpha)
                            green = min(255, green * 255 // alpha)
                            blue = min(255, blue * 255 // alpha)
                    dest = index * 4
                    rgba[dest] = red
                    rgba[dest + 1] = green
                    rgba[dest + 2] = blue
                    rgba[dest + 3] = alpha
                if nonzero == 0:
                    return None
                return (
                    int(cursor.x),
                    int(cursor.y),
                    int(cursor.xhot),
                    int(cursor.yhot),
                    width,
                    height,
                    bytes(rgba),
                )
            finally:
                self._x11.XFree(image)

    def capture(self, x: int, y: int, width: int, height: int) -> bytes | None:
        with self._lock:
            self._ensure()
            if width <= 0 or height <= 0:
                return None
            image = self._x11.XGetImage(self._display, self._root, int(x), int(y), int(width), int(height), ctypes.c_ulong(-1).value, 2)
            if not image:
                return None
            try:
                img = ctypes.cast(image, ctypes.POINTER(_XImage)).contents
                if not img.data or img.bits_per_pixel < 24:
                    return None
                raw = ctypes.string_at(img.data, img.bytes_per_line * img.height)
                return _bgra_to_rgb(raw, img.width, img.height, img.bytes_per_line, img.bits_per_pixel)
            finally:
                self._x11.XDestroyImage(image)

    def _type_char(self, char: str) -> None:
        code = ord(char)
        keysym = code if code < 0x100 else (0x01000000 | code)
        with self._lock:
            self._ensure()
            keycode, shift, level_alt = self._lookup_keysym(keysym)
            if keycode:
                if level_alt:
                    self._xtst.XTestFakeKeyEvent(self._display, self._keycode_for(0xFE03), 1, 0)
                if shift:
                    self._xtst.XTestFakeKeyEvent(self._display, self._keycode_for(0xFFE1), 1, 0)
                self._xtst.XTestFakeKeyEvent(self._display, keycode, 1, 0)
                self._xtst.XTestFakeKeyEvent(self._display, keycode, 0, 0)
                if shift:
                    self._xtst.XTestFakeKeyEvent(self._display, self._keycode_for(0xFFE1), 0, 0)
                if level_alt:
                    self._xtst.XTestFakeKeyEvent(self._display, self._keycode_for(0xFE03), 0, 0)
                self._x11.XFlush(self._display)
                return
            spare = self._spare()
            mapping = (ctypes.c_ulong * 1)(keysym)
            self._x11.XChangeKeyboardMapping(self._display, spare, 1, mapping, 1)
            self._x11.XSync(self._display, 0)
            self._xtst.XTestFakeKeyEvent(self._display, spare, 1, 0)
            self._xtst.XTestFakeKeyEvent(self._display, spare, 0, 0)
            self._x11.XFlush(self._display)
            time.sleep(0.002)

    def _lookup_keysym(self, keysym: int) -> tuple[int, bool, bool]:
        min_code = ctypes.c_int()
        max_code = ctypes.c_int()
        self._x11.XDisplayKeycodes(self._display, ctypes.byref(min_code), ctypes.byref(max_code))
        for keycode in range(min_code.value, max_code.value + 1):
            for index, (shift, alt) in enumerate(((False, False), (True, False), (False, True), (True, True))):
                found = self._x11.XKeycodeToKeysym(self._display, keycode, index)
                if found == keysym:
                    return keycode, shift, alt
        direct = self._x11.XKeysymToKeycode(self._display, keysym)
        if direct:
            return int(direct), False, False
        return 0, False, False

    def _keycode_for(self, keysym: int) -> int:
        keycode = int(self._x11.XKeysymToKeycode(self._display, keysym))
        if keycode:
            return keycode
        spare = self._spare()
        mapping = (ctypes.c_ulong * 1)(keysym)
        self._x11.XChangeKeyboardMapping(self._display, spare, 1, mapping, 1)
        self._x11.XSync(self._display, 0)
        return spare

    def _spare(self) -> int:
        if self._spare_keycode:
            return self._spare_keycode
        min_code = ctypes.c_int()
        max_code = ctypes.c_int()
        self._x11.XDisplayKeycodes(self._display, ctypes.byref(min_code), ctypes.byref(max_code))
        for keycode in range(max_code.value, min_code.value - 1, -1):
            if self._x11.XKeycodeToKeysym(self._display, keycode, 0) == 0:
                self._spare_keycode = keycode
                return keycode
        self._spare_keycode = max_code.value
        return self._spare_keycode

    def _randr_screens(self) -> list[tuple[int, int, int, int]]:
        try:
            xrandr = ctypes.cdll.LoadLibrary(ctypes.util.find_library("Xrandr") or "libXrandr.so.2")
        except OSError:
            return []
        xrandr.XRRGetScreenResourcesCurrent.restype = ctypes.c_void_p
        xrandr.XRRGetScreenResourcesCurrent.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
        resources = xrandr.XRRGetScreenResourcesCurrent(self._display, self._root)
        if not resources:
            return []
        res = ctypes.cast(resources, ctypes.POINTER(_XRRScreenResources)).contents
        rects: list[tuple[int, int, int, int]] = []
        xrandr.XRRGetCrtcInfo.restype = ctypes.c_void_p
        xrandr.XRRGetCrtcInfo.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_ulong]
        xrandr.XRRFreeCrtcInfo.argtypes = [ctypes.c_void_p]
        xrandr.XRRFreeScreenResources.argtypes = [ctypes.c_void_p]
        try:
            for i in range(res.ncrtc):
                crtc = res.crtcs[i]
                info_ptr = xrandr.XRRGetCrtcInfo(self._display, resources, crtc)
                if not info_ptr:
                    continue
                info = ctypes.cast(info_ptr, ctypes.POINTER(_XRRCrtcInfo)).contents
                if info.width > 0 and info.height > 0 and info.mode:
                    rects.append((int(info.x), int(info.y), int(info.x + info.width), int(info.y + info.height)))
                xrandr.XRRFreeCrtcInfo(info_ptr)
        finally:
            xrandr.XRRFreeScreenResources(resources)
        return rects

    def _ensure(self) -> None:
        if not self._display:
            self._open()

    def _open(self) -> None:
        _ensure_session_env()
        self._x11.XOpenDisplay.restype = ctypes.c_void_p
        display_name = os.environ.get("DISPLAY", ":0").encode("utf-8")
        display = self._x11.XOpenDisplay(display_name)
        if not display:
            raise XTestError("Could not open the X display for pointer and keyboard control")
        self._display = display
        self._root = self._x11.XDefaultRootWindow(display)
        self._xfixes = _load_xfixes()

    def _bind(self) -> None:
        x11 = self._x11
        xtst = self._xtst
        x11.XOpenDisplay.argtypes = [ctypes.c_char_p]
        x11.XCloseDisplay.argtypes = [ctypes.c_void_p]
        x11.XDefaultRootWindow.restype = ctypes.c_ulong
        x11.XDefaultRootWindow.argtypes = [ctypes.c_void_p]
        x11.XDefaultScreen.restype = ctypes.c_int
        x11.XDefaultScreen.argtypes = [ctypes.c_void_p]
        x11.XDisplayWidth.restype = ctypes.c_int
        x11.XDisplayWidth.argtypes = [ctypes.c_void_p, ctypes.c_int]
        x11.XDisplayHeight.restype = ctypes.c_int
        x11.XDisplayHeight.argtypes = [ctypes.c_void_p, ctypes.c_int]
        x11.XFlush.argtypes = [ctypes.c_void_p]
        x11.XSync.argtypes = [ctypes.c_void_p, ctypes.c_int]
        x11.XQueryPointer.restype = ctypes.c_int
        x11.XQueryPointer.argtypes = [
            ctypes.c_void_p,
            ctypes.c_ulong,
            ctypes.POINTER(ctypes.c_ulong),
            ctypes.POINTER(ctypes.c_ulong),
            ctypes.POINTER(ctypes.c_int),
            ctypes.POINTER(ctypes.c_int),
            ctypes.POINTER(ctypes.c_int),
            ctypes.POINTER(ctypes.c_int),
            ctypes.POINTER(ctypes.c_uint),
        ]
        x11.XKeysymToKeycode.restype = ctypes.c_uint
        x11.XKeysymToKeycode.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
        x11.XKeycodeToKeysym.restype = ctypes.c_ulong
        x11.XKeycodeToKeysym.argtypes = [ctypes.c_void_p, ctypes.c_uint, ctypes.c_int]
        x11.XDisplayKeycodes.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_int), ctypes.POINTER(ctypes.c_int)]
        x11.XChangeKeyboardMapping.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.POINTER(ctypes.c_ulong), ctypes.c_int]
        x11.XGetImage.restype = ctypes.c_void_p
        x11.XGetImage.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_int, ctypes.c_int, ctypes.c_uint, ctypes.c_uint, ctypes.c_ulong, ctypes.c_int]
        x11.XDestroyImage.argtypes = [ctypes.c_void_p]
        x11.XFree.argtypes = [ctypes.c_void_p]
        x11.XFree.restype = ctypes.c_int
        xtst.XTestFakeMotionEvent.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_ulong]
        xtst.XTestFakeButtonEvent.argtypes = [ctypes.c_void_p, ctypes.c_uint, ctypes.c_int, ctypes.c_ulong]
        xtst.XTestFakeKeyEvent.argtypes = [ctypes.c_void_p, ctypes.c_uint, ctypes.c_int, ctypes.c_ulong]


class _XFixesCursorImage(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_short),
        ("y", ctypes.c_short),
        ("width", ctypes.c_ushort),
        ("height", ctypes.c_ushort),
        ("xhot", ctypes.c_ushort),
        ("yhot", ctypes.c_ushort),
        ("cursor_serial", ctypes.c_ulong),
        ("pixels", ctypes.POINTER(ctypes.c_ulong)),
        ("atom", ctypes.c_ulong),
        ("name", ctypes.c_char_p),
    ]


class _XImage(ctypes.Structure):
    _fields_ = [
        ("width", ctypes.c_int),
        ("height", ctypes.c_int),
        ("xoffset", ctypes.c_int),
        ("format", ctypes.c_int),
        ("data", ctypes.c_void_p),
        ("byte_order", ctypes.c_int),
        ("bitmap_unit", ctypes.c_int),
        ("bitmap_bit_order", ctypes.c_int),
        ("bitmap_pad", ctypes.c_int),
        ("depth", ctypes.c_int),
        ("bytes_per_line", ctypes.c_int),
        ("bits_per_pixel", ctypes.c_int),
        ("red_mask", ctypes.c_ulong),
        ("green_mask", ctypes.c_ulong),
        ("blue_mask", ctypes.c_ulong),
    ]


class _XRRScreenResources(ctypes.Structure):
    _fields_ = [
        ("timestamp", ctypes.c_ulong),
        ("configTimestamp", ctypes.c_ulong),
        ("ncrtc", ctypes.c_int),
        ("crtcs", ctypes.POINTER(ctypes.c_ulong)),
        ("noutput", ctypes.c_int),
        ("outputs", ctypes.POINTER(ctypes.c_ulong)),
        ("nmode", ctypes.c_int),
        ("modes", ctypes.c_void_p),
    ]


class _XRRCrtcInfo(ctypes.Structure):
    _fields_ = [
        ("timestamp", ctypes.c_ulong),
        ("x", ctypes.c_int),
        ("y", ctypes.c_int),
        ("width", ctypes.c_uint),
        ("height", ctypes.c_uint),
        ("mode", ctypes.c_ulong),
        ("rotation", ctypes.c_ushort),
        ("noutput", ctypes.c_int),
        ("outputs", ctypes.POINTER(ctypes.c_ulong)),
        ("rotations", ctypes.c_ushort),
        ("npossible", ctypes.c_int),
        ("possible", ctypes.POINTER(ctypes.c_ulong)),
    ]


def _bgra_to_rgb(raw: bytes, width: int, height: int, stride: int, bits: int) -> bytes:
    out = bytearray(width * height * 3)
    step = max(bits // 8, 3)
    for y in range(height):
        row = y * stride
        dest = y * width * 3
        for x in range(width):
            src = row + x * step
            out[dest] = raw[src + 2]
            out[dest + 1] = raw[src + 1]
            out[dest + 2] = raw[src]
            dest += 3
    return bytes(out)


def _load_xfixes():
    try:
        xfixes = ctypes.cdll.LoadLibrary(ctypes.util.find_library("Xfixes") or "libXfixes.so.3")
    except OSError:
        return None
    xfixes.XFixesGetCursorImage.restype = ctypes.c_void_p
    xfixes.XFixesGetCursorImage.argtypes = [ctypes.c_void_p]
    return xfixes


def _ensure_session_env() -> None:
    runtime = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
    os.environ.setdefault("XDG_RUNTIME_DIR", runtime)
    if not os.environ.get("DISPLAY"):
        os.environ["DISPLAY"] = ":0"
    if not os.environ.get("XAUTHORITY"):
        auth = _find_xauthority(runtime)
        if auth:
            os.environ["XAUTHORITY"] = auth
    if not os.environ.get("DBUS_SESSION_BUS_ADDRESS"):
        bus = Path(runtime) / "bus"
        if bus.exists():
            os.environ["DBUS_SESSION_BUS_ADDRESS"] = f"unix:path={bus}"
    if not os.environ.get("WAYLAND_DISPLAY") and (Path(runtime) / "wayland-0").exists():
        os.environ["WAYLAND_DISPLAY"] = "wayland-0"


def _find_xauthority(runtime: str) -> str | None:
    home = Path.home() / ".Xauthority"
    if home.is_file():
        return str(home)
    matches = sorted(Path(runtime).glob(".mutter-Xwaylandauth.*"))
    if matches:
        return str(matches[-1])
    return None
