"""GNOME/Wayland pointer and keyboard control through the RemoteDesktop portal."""

from __future__ import annotations

import threading
import uuid

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib

PORTAL = "org.freedesktop.portal.Desktop"
PORTAL_PATH = "/org/freedesktop/portal/desktop"
REMOTE = "org.freedesktop.portal.RemoteDesktop"
REQUEST = "org.freedesktop.portal.Request"
SESSION = "org.freedesktop.portal.Session"

BTN_LEFT = 0x110
BTN_RIGHT = 0x111
BTN_MIDDLE = 0x112


class PortalInput:
    def __init__(self) -> None:
        self._lock = threading.RLock()
        self._bus: Gio.DBusConnection | None = None
        self._session = ""
        self.restore_token = ""
        self.ready = False

    def start(self, restore_token: str = "") -> str:
        with self._lock:
            self.close()
            self._bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
            sender = self._bus.get_unique_name()[1:].replace(".", "_")
            created = self._request(
                sender,
                REMOTE,
                "CreateSession",
                lambda token: GLib.Variant(
                    "(a{sv})",
                    ({
                        "handle_token": GLib.Variant("s", token),
                        "session_handle_token": GLib.Variant("s", "ops" + uuid.uuid4().hex[:10]),
                    },),
                ),
            )
            session = created.get("session_handle")
            if not session:
                raise RuntimeError("The remote desktop session did not start")
            self._session = str(session)
            select = {
                "types": GLib.Variant("u", 3),
                "persist_mode": GLib.Variant("u", 2),
            }
            if restore_token:
                select["restore_token"] = GLib.Variant("s", restore_token)
            self._request(
                sender,
                REMOTE,
                "SelectDevices",
                lambda token: GLib.Variant(
                    "(oa{sv})",
                    (self._session, {"handle_token": GLib.Variant("s", token), **select}),
                ),
            )
            started = self._request(
                sender,
                REMOTE,
                "Start",
                lambda token: GLib.Variant(
                    "(osa{sv})",
                    (self._session, "", {"handle_token": GLib.Variant("s", token)}),
                ),
                timeout=120,
            )
            devices = int(started.get("devices") or 0)
            if devices & 3 != 3:
                raise RuntimeError("Pointer and keyboard control was not allowed")
            self.restore_token = str(started.get("restore_token") or "")
            self.ready = True
            return self.restore_token

    def close(self) -> None:
        with self._lock:
            if self._bus and self._session:
                try:
                    self._bus.call_sync(
                        PORTAL,
                        self._session,
                        SESSION,
                        "Close",
                        None,
                        None,
                        Gio.DBusCallFlags.NONE,
                        2000,
                        None,
                    )
                except Exception:
                    pass
            self._session = ""
            self.ready = False

    def move(self, dx: float, dy: float) -> None:
        if dx == 0 and dy == 0:
            return
        self._notify("NotifyPointerMotion", GLib.Variant("(oa{sv}dd)", (self._session, {}, float(dx), float(dy))))

    def button(self, button: str, down: bool) -> None:
        code = BTN_RIGHT if button == "right" else BTN_MIDDLE if button == "middle" else BTN_LEFT
        self._notify("NotifyPointerButton", GLib.Variant("(oa{sv}iu)", (self._session, {}, code, 1 if down else 0)))

    def scroll(self, dx: float, dy: float) -> None:
        # Phone deltas are pixels. Positive dy scrolls up. Portal axis positive is down.
        if dx == 0 and dy == 0:
            return
        self._notify("NotifyPointerAxis", GLib.Variant("(oa{sv}dd)", (self._session, {}, float(dx), float(-dy))))

    def keysym(self, keysym: int, down: bool) -> None:
        self._notify("NotifyKeyboardKeysym", GLib.Variant("(oa{sv}iu)", (self._session, {}, int(keysym), 1 if down else 0)))

    def tap_keysym(self, keysym: int) -> None:
        self.keysym(keysym, True)
        self.keysym(keysym, False)

    def type_text(self, text: str) -> None:
        for char in text:
            if char == "\n":
                self.tap_keysym(0xFF0D)
                continue
            code = ord(char)
            keysym = code if code < 0x100 else (0x01000000 | code)
            self.tap_keysym(keysym)

    def _notify(self, method: str, params: GLib.Variant) -> None:
        with self._lock:
            if not self.ready or not self._bus or not self._session:
                raise RuntimeError("Remote desktop control is not ready")
            self._bus.call_sync(
                PORTAL,
                PORTAL_PATH,
                REMOTE,
                method,
                params,
                None,
                Gio.DBusCallFlags.NONE,
                2000,
                None,
            )

    def _request(self, sender: str, interface: str, method: str, variant_for_token, timeout: int = 15) -> dict:
        assert self._bus is not None
        token = "op" + uuid.uuid4().hex[:10]
        request_path = f"/org/freedesktop/portal/desktop/request/{sender}/{token}"
        loop = GLib.MainLoop()
        result: dict = {}

        def on_response(_conn, _sender, path, _iface, _signal, params) -> None:
            if path != request_path:
                return
            code, payload = params.unpack()
            result["code"] = code
            result["payload"] = payload
            loop.quit()

        subscription = self._bus.signal_subscribe(
            PORTAL,
            REQUEST,
            "Response",
            request_path,
            None,
            Gio.DBusSignalFlags.NONE,
            on_response,
        )
        try:
            self._bus.call_sync(
                PORTAL,
                PORTAL_PATH,
                interface,
                method,
                variant_for_token(token),
                GLib.VariantType.new("(o)"),
                Gio.DBusCallFlags.NONE,
                5000,
                None,
            )
            timeout_id = GLib.timeout_add_seconds(timeout, loop.quit)
            loop.run()
            if timeout_id:
                GLib.source_remove(timeout_id)
        finally:
            self._bus.signal_unsubscribe(subscription)
        if result.get("code") != 0:
            raise RuntimeError("Remote desktop control was not allowed")
        payload = result.get("payload") or {}
        return payload if isinstance(payload, dict) else {}
