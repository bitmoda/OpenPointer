"""Protocol v1 command parsing and replies."""

from __future__ import annotations

import base64
import json
import os
from pathlib import Path
from typing import Any


def parse(raw: bytes | str) -> dict[str, Any] | None:
    try:
        if isinstance(raw, bytes):
            raw = raw.decode("utf-8")
        root = json.loads(raw)
    except (UnicodeDecodeError, json.JSONDecodeError):
        return None
    if not isinstance(root, dict) or "type" not in root:
        return None
    kind = root.get("type")
    if kind == "hello":
        return {
            "type": "hello",
            "clientId": _str(root, "clientId"),
            "name": _str(root, "name"),
            "auth": _str(root, "auth"),
            "resetFocus": _flag(root, "resetFocus"),
            "computerId": _str(root, "computerId"),
            "pair": _flag(root, "pair"),
        }
    if kind == "mouse_move":
        return {"type": "mouse_move", "dx": _num(root, "dx"), "dy": _num(root, "dy")}
    if kind == "mouse_down":
        return {"type": "mouse_down", "button": _button(root)}
    if kind == "mouse_up":
        return {"type": "mouse_up", "button": _button(root)}
    if kind == "mouse_click":
        return {"type": "mouse_click", "button": _button(root), "count": max(1, _int(root, "count", 1))}
    if kind in {"tap_anchor", "tap_restore", "tap_cancel", "undo_insert", "search", "ping"}:
        return {"type": kind}
    if kind == "scroll":
        return {"type": "scroll", "dx": _num(root, "dx"), "dy": _num(root, "dy")}
    if kind == "text":
        return {"type": "text", "text": _str(root, "text"), "mode": _str(root, "mode")}
    if kind == "key":
        return {"type": "key", "key": _str(root, "key"), "modifiers": _mods(root)}
    if kind == "image":
        return {"type": "image", "mime": _str(root, "mime"), "data": _b64(root, "data")}
    if kind == "focus_target":
        return {"type": "focus_target", "id": _str(root, "id")}
    if kind == "mute":
        return {"type": "mute", "on": _flag(root, "on")}
    if kind == "zoom":
        amount = 0.0
        if "amount" in root:
            amount = max(0.0, min(1.0, _num(root, "amount")))
        return {"type": "zoom", "on": _flag(root, "on"), "amount": amount}
    return None


def hello_ack(computer_id: str, computer_name: str) -> str:
    return json.dumps(
        {
            "v": 1,
            "type": "hello_ack",
            "ok": True,
            "computerId": computer_id,
            "computerName": computer_name,
            "protocol": 1,
            "buildStamp": build_stamp(),
            "platform": "linux",
        },
        separators=(",", ":"),
    )


def error(code: str, message: str) -> str:
    return json.dumps({"v": 1, "type": "error", "code": code, "message": message}, separators=(",", ":"))


def pong() -> str:
    return '{"v":1,"type":"pong"}'


def disconnect() -> str:
    return '{"v":1,"type":"disconnect"}'


def computer_name(name: str) -> str:
    return json.dumps({"v": 1, "type": "computer_name", "name": name}, separators=(",", ":"))


def focus_targets(items: list[dict[str, Any]]) -> str:
    encoded = []
    for item in items:
        row = {
            "id": item["id"],
            "key": item["key"],
            "app": item["app"],
            "detail": item["detail"],
            "field": bool(item.get("field")),
            "current": bool(item.get("current")),
        }
        icon = item.get("icon")
        if icon:
            row["icon"] = base64.b64encode(icon).decode("ascii")
        encoded.append(row)
    return json.dumps({"v": 1, "type": "focus_targets", "items": encoded}, separators=(",", ":"))


def build_stamp() -> str:
    try:
        path = Path(__file__).resolve()
        newest = path.stat().st_mtime
        package = path.parent
        for child in package.glob("*.py"):
            newest = max(newest, child.stat().st_mtime)
        return str(int(newest * 1_000_000_000))
    except OSError:
        return ""


def _str(root: dict[str, Any], name: str) -> str:
    value = root.get(name)
    return value if isinstance(value, str) else ""


def _flag(root: dict[str, Any], name: str) -> bool:
    value = root.get(name)
    if value is True:
        return True
    if isinstance(value, (int, float)) and value != 0:
        return True
    if isinstance(value, str) and value in {"true", "1"}:
        return True
    return False


def _num(root: dict[str, Any], name: str) -> float:
    value = root.get(name)
    if isinstance(value, (int, float)):
        return float(value)
    if isinstance(value, str):
        try:
            return float(value)
        except ValueError:
            return 0.0
    return 0.0


def _int(root: dict[str, Any], name: str, fallback: int) -> int:
    value = root.get(name)
    if isinstance(value, bool):
        return fallback
    if isinstance(value, int):
        return value
    if isinstance(value, float):
        return int(value)
    return fallback


def _button(root: dict[str, Any]) -> str:
    value = _str(root, "button")
    if value in {"right", "middle"}:
        return value
    return "left"


def _mods(root: dict[str, Any]) -> list[str]:
    value = root.get("modifiers")
    if not isinstance(value, list):
        return []
    allowed = {"CTRL", "ALT", "SHIFT", "META"}
    mods = []
    for item in value:
        if isinstance(item, str) and item.upper() in allowed:
            mods.append(item.upper())
    return mods


def _b64(root: dict[str, Any], name: str) -> bytes:
    text = _str(root, name)
    if not text:
        return b""
    try:
        return base64.b64decode(text, validate=False)
    except (ValueError, TypeError):
        return b""
