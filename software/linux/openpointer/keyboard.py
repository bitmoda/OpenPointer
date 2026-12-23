"""Keyboard, dictation, search, and image paste."""

from __future__ import annotations

import threading
import time
from typing import Callable

from .portal import PortalInput
from .xtest import XTest

KEYSYMS = {
    "ENTER": 0xFF0D,
    "ESCAPE": 0xFF1B,
    "TAB": 0xFF09,
    "BACKSPACE": 0xFF08,
    "SPACE": 0x20,
    "META": 0xFFEB,
    "ARROW_LEFT": 0xFF51,
    "ARROW_UP": 0xFF52,
    "ARROW_RIGHT": 0xFF53,
    "ARROW_DOWN": 0xFF54,
    "HOME": 0xFF50,
    "END": 0xFF57,
    "PAGE_UP": 0xFF55,
    "PAGE_DOWN": 0xFF56,
    "DELETE": 0xFFFF,
    "F1": 0xFFBE,
    "F2": 0xFFBF,
    "F3": 0xFFC0,
    "F4": 0xFFC1,
    "F5": 0xFFC2,
    "F6": 0xFFC3,
    "F7": 0xFFC4,
    "F8": 0xFFC5,
    "F9": 0xFFC6,
    "F10": 0xFFC7,
    "F11": 0xFFC8,
    "F12": 0xFFC9,
}

MOD_KEYSYMS = {
    "CTRL": 0xFFE3,
    "ALT": 0xFFE9,
    "SHIFT": 0xFFE1,
    "META": 0xFFEB,
}


class KeyboardController:
    def __init__(self, xtest: XTest, paste_image: Callable[[bytes], None] | None = None, portal: PortalInput | None = None) -> None:
        self._xtest = xtest
        self._portal = portal
        self._paste_image = paste_image
        self._last_insert: str | None = None
        self._last_replace = False
        self._lock = threading.Lock()

    def type_text(self, text: str, replace: bool = False) -> None:
        with self._lock:
            if replace:
                self._press_locked("A", ["CTRL"])
                time.sleep(0.03)
            if not replace and not self._last_replace and self._last_insert:
                self._last_insert += text
            else:
                self._last_insert = text
            self._last_replace = replace
            self._type_text(text)

    def open_search(self) -> None:
        self.press("META")

    def press(self, key: str, modifiers: list[str] | None = None) -> None:
        with self._lock:
            self._press_locked(key, modifiers or [])

    def undo_insert(self) -> None:
        with self._lock:
            text = self._last_insert
            if not text:
                return
            if self._last_replace:
                self._press_locked("Z", ["CTRL"])
            else:
                for _ in text:
                    self._press_locked("BACKSPACE", [])
            self._last_insert = None
            self._last_replace = False

    def paste_image(self, data: bytes) -> None:
        if data and self._paste_image:
            self._paste_image(data)

    def paste_clipboard_shortcut(self) -> None:
        self.press("V", ["CTRL"])

    def _press_locked(self, key: str, modifiers: list[str]) -> None:
        is_word_delete = key.upper() == "DELETE_WORD" or (
            key.upper() == "BACKSPACE" and modifiers == ["ALT"]
        )
        if is_word_delete:
            self._press_locked("BACKSPACE", ["CTRL"])
            self._last_insert = None
            self._last_replace = False
            return
        for modifier in modifiers:
            self._keysym(MOD_KEYSYMS[modifier], True)
        if key.upper() == "BACKSPACE" and not modifiers:
            self._shrink_last_insert()
        keysym = _keysym(key)
        if keysym:
            self._tap_keysym(keysym)
        elif len(key) == 1:
            self._type_text(key)
        for modifier in reversed(modifiers):
            self._keysym(MOD_KEYSYMS[modifier], False)

    def _portal_ready(self) -> bool:
        return self._portal is not None and self._portal.ready

    def _type_text(self, text: str) -> None:
        if self._portal_ready():
            self._portal.type_text(text)
        else:
            self._xtest.type_text(text)

    def _keysym(self, keysym: int, down: bool) -> None:
        if self._portal_ready():
            self._portal.keysym(keysym, down)
        else:
            self._xtest.keysym(keysym, down)

    def _tap_keysym(self, keysym: int) -> None:
        if self._portal_ready():
            self._portal.tap_keysym(keysym)
        else:
            self._xtest.tap_keysym(keysym)

    def _shrink_last_insert(self) -> None:
        if not self._last_insert:
            return
        if len(self._last_insert) <= 1:
            self._last_insert = None
            return
        self._last_insert = self._last_insert[:-1]


def _keysym(key: str) -> int:
    upper = key.upper()
    if upper in KEYSYMS:
        return KEYSYMS[upper]
    if len(upper) == 1 and ("A" <= upper <= "Z" or "0" <= upper <= "9"):
        return ord(upper.lower() if upper.isalpha() else upper)
    return 0
