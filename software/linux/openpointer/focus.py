"""Open-app list from AT-SPI, with an X11 fallback."""

from __future__ import annotations

import threading
import time
import uuid
from typing import Callable

SKIP_APPS = {
    "gnome-shell",
    "gsd-keyboard",
    "gsd-color",
    "gsd-power",
    "gsd-media-keys",
    "gsd-wacom",
    "gsd-xsettings",
    "ibus-extension-gtk3",
    "ibus-x11",
    "xdg-desktop-portal-gtk",
    "xdg-desktop-portal-gnome",
    "evolution-alarm-notify",
    "update-notifier",
    "mutter-x11-frames",
    "gjs",
    "krfb",
    "openpointer",
    "openpointer-companion",
    "openpointer companion",
    "python3",
    "__main__.py",
}


class FocusTracker:
    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._entries: list[dict] = []
        self._last_key = ""
        self._changed: Callable[[list[dict]], None] | None = None
        self._stop = threading.Event()
        self._thread: threading.Thread | None = None
        self._atspi = None

    def set_changed(self, callback: Callable[[list[dict]], None] | None) -> None:
        self._changed = callback

    def start(self) -> None:
        self.stop()
        self._stop.clear()
        self._thread = threading.Thread(target=self._run, name="openpointer-focus", daemon=True)
        self._thread.start()

    def stop(self) -> None:
        self._stop.set()
        thread = self._thread
        self._thread = None
        if thread and thread.is_alive() and thread is not threading.current_thread():
            thread.join(timeout=1)

    def reset(self) -> None:
        with self._lock:
            self._entries = []
            self._last_key = ""
        self._refresh(force=True)

    def snapshots(self) -> list[dict]:
        with self._lock:
            return [self._snapshot(item, item["key"] == self._last_key) for item in self._entries]

    def activate(self, target_id: str) -> None:
        entry = None
        with self._lock:
            for item in self._entries:
                if item["id"] == target_id or item["key"] == target_id:
                    entry = item
                    break
        if entry is None:
            return
        self._activate_entry(entry)
        snapshot = None
        with self._lock:
            index = next((i for i, item in enumerate(self._entries) if item["id"] == entry["id"]), -1)
            if index > 0:
                chosen = self._entries.pop(index)
                self._entries.insert(0, chosen)
            self._last_key = entry["key"]
            snapshot = [self._snapshot(item, item["key"] == self._last_key) for item in self._entries]
        if snapshot is not None and self._changed:
            self._changed(snapshot)

    def _run(self) -> None:
        self._init_atspi()
        self._refresh(force=True)
        while not self._stop.wait(0.7):
            self._refresh(force=False)

    def _init_atspi(self) -> None:
        try:
            import gi

            gi.require_version("Atspi", "2.0")
            from gi.repository import Atspi

            Atspi.init()
            self._atspi = Atspi
        except Exception:
            self._atspi = None

    def _refresh(self, force: bool) -> None:
        windows = self._list_windows()
        current_key = ""
        for window in windows:
            if window.get("current"):
                current_key = window["key"]
                break
        snapshot = None
        with self._lock:
            alive = {item["key"] for item in windows}
            before = [item["key"] for item in self._entries]
            self._entries = [item for item in self._entries if item["key"] in alive]
            for window in windows:
                existing = next((item for item in self._entries if item["key"] == window["key"]), None)
                if existing:
                    existing["app"] = window["app"]
                    existing["detail"] = window["detail"]
                    existing["handle"] = window["handle"]
                    existing["field"] = window["field"]
                else:
                    self._entries.append(
                        {
                            "id": uuid.uuid4().hex,
                            "key": window["key"],
                            "app": window["app"],
                            "detail": window["detail"],
                            "field": window["field"],
                            "handle": window["handle"],
                            "icon": None,
                        }
                    )
            if current_key and current_key != self._last_key:
                index = next((i for i, item in enumerate(self._entries) if item["key"] == current_key), -1)
                if index > 0:
                    chosen = self._entries.pop(index)
                    self._entries.insert(0, chosen)
                self._last_key = current_key
            if len(self._entries) > 32:
                self._entries = self._entries[:32]
            after = [item["key"] for item in self._entries]
            if force or before != after or current_key:
                snapshot = [self._snapshot(item, item["key"] == self._last_key) for item in self._entries]
        if snapshot is not None and self._changed:
            self._changed(snapshot)

    def _list_windows(self) -> list[dict]:
        windows = self._list_atspi()
        if windows:
            return windows
        return self._list_wnck()

    def _list_atspi(self) -> list[dict]:
        atspi = self._atspi
        if atspi is None:
            return []
        found: list[dict] = []
        try:
            desktop = atspi.get_desktop(0)
            for i in range(desktop.get_child_count()):
                app = desktop.get_child_at_index(i)
                if app is None:
                    continue
                app_name = (app.get_name() or "").strip()
                if not app_name or app_name.lower() in SKIP_APPS:
                    continue
                pid = 0
                try:
                    pid = int(app.get_process_id())
                except Exception:
                    pid = 0
                for j in range(app.get_child_count()):
                    frame = app.get_child_at_index(j)
                    if frame is None:
                        continue
                    role = (frame.get_role_name() or "").lower()
                    if role not in {"frame", "window", "dialog", "alert"}:
                        continue
                    title = (frame.get_name() or "").strip()
                    if not title and role == "frame":
                        continue
                    current = False
                    try:
                        states = frame.get_state_set()
                        current = bool(states.contains(atspi.StateType.ACTIVE) or states.contains(atspi.StateType.FOCUSED))
                    except Exception:
                        current = False
                    detail = "" if not title or title.lower() == app_name.lower() else _truncate(title)
                    key = f"{pid}|{app_name}|{title}"
                    found.append(
                        {
                            "key": key,
                            "app": app_name,
                            "detail": detail,
                            "field": False,
                            "current": current,
                            "handle": frame,
                        }
                    )
        except Exception:
            return found
        found.sort(key=lambda item: (not item["current"], item["app"].lower()))
        return found

    def _list_wnck(self) -> list[dict]:
        try:
            import gi

            gi.require_version("Gtk", "3.0")
            gi.require_version("Wnck", "3.0")
            from gi.repository import Wnck
        except Exception:
            return []
        found: list[dict] = []
        try:
            screen = Wnck.Screen.get_default()
            if screen is None:
                return []
            screen.force_update()
            active = screen.get_active_window()
            for window in screen.get_windows():
                if window.is_skip_tasklist():
                    continue
                title = (window.get_name() or "").strip()
                pid = int(window.get_pid() or 0)
                app = title or f"Window {pid}"
                key = f"{pid}|{window.get_xid()}"
                found.append(
                    {
                        "key": key,
                        "app": app,
                        "detail": "",
                        "field": False,
                        "current": active is not None and window.get_xid() == active.get_xid(),
                        "handle": window,
                    }
                )
        except Exception:
            return found
        return found

    def _activate_entry(self, entry: dict) -> None:
        handle = entry.get("handle")
        if handle is None:
            return
        try:
            if hasattr(handle, "grab_focus"):
                handle.grab_focus()
                return
        except Exception:
            pass
        try:
            if hasattr(handle, "activate"):
                handle.activate(int(time.time()))
        except Exception:
            return

    def _snapshot(self, item: dict, current: bool) -> dict:
        return {
            "id": item["id"],
            "key": item["key"],
            "app": item["app"],
            "detail": item["detail"],
            "field": item["field"],
            "current": current,
            "icon": item.get("icon"),
        }


def _truncate(text: str) -> str:
    return text if len(text) <= 42 else text[:41] + "…"
