"""Persistent companion settings."""

from __future__ import annotations

import json
import os
import secrets
import socket
import uuid
from pathlib import Path


def settings_dir() -> Path:
    root = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config"))
    return root / "OpenPointer"


def settings_path() -> Path:
    return settings_dir() / "settings.json"


def make_pin() -> str:
    return f"{secrets.randbelow(1_000_000):06d}"


class AppSettings:
    def __init__(self) -> None:
        self.computer_id = str(uuid.uuid4())
        self.computer_name = socket.gethostname() or "Linux"
        self.port = 48123
        self.pin = make_pin()
        self.launch_at_login = False
        self.remote_desktop_token = ""

    @classmethod
    def load(cls) -> "AppSettings":
        settings = cls()
        path = settings_path()
        try:
            if path.is_file():
                loaded = json.loads(path.read_text(encoding="utf-8"))
                settings.computer_id = str(loaded.get("ComputerId") or loaded.get("computerId") or settings.computer_id)
                settings.computer_name = str(loaded.get("ComputerName") or loaded.get("computerName") or settings.computer_name)
                settings.port = int(loaded.get("Port") or loaded.get("port") or settings.port)
                settings.pin = str(loaded.get("Pin") or loaded.get("pin") or settings.pin)
                settings.launch_at_login = bool(loaded.get("LaunchAtLogin") or loaded.get("launchAtLogin") or False)
                settings.remote_desktop_token = str(loaded.get("RemoteDesktopToken") or loaded.get("remoteDesktopToken") or "")
        except (OSError, ValueError, TypeError, json.JSONDecodeError):
            settings = cls()
        if not settings.pin.strip():
            settings.pin = make_pin()
        if not settings.computer_id.strip():
            settings.computer_id = str(uuid.uuid4())
        if not settings.computer_name.strip():
            settings.computer_name = socket.gethostname() or "Linux"
        if settings.port < 1 or settings.port > 65535:
            settings.port = 48123
        settings.save()
        return settings

    def save(self) -> None:
        settings_dir().mkdir(parents=True, exist_ok=True)
        payload = {
            "ComputerId": self.computer_id,
            "ComputerName": self.computer_name,
            "Port": self.port,
            "Pin": self.pin,
            "LaunchAtLogin": self.launch_at_login,
            "RemoteDesktopToken": self.remote_desktop_token,
        }
        settings_path().write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")

    def regenerate_pin(self) -> None:
        self.pin = make_pin()
        self.save()
