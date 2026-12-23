"""Mute and restore the default playback sink."""

from __future__ import annotations

import shutil
import subprocess


class AudioController:
    def __init__(self) -> None:
        self._restore_muted: bool | None = None

    def set_session_muted(self, muted: bool) -> None:
        try:
            if muted:
                if self._restore_muted is None:
                    self._restore_muted = self._is_muted()
                self._set_mute(True)
            elif self._restore_muted is not None:
                self._set_mute(self._restore_muted)
                self._restore_muted = None
            else:
                self._set_mute(False)
        except (OSError, subprocess.SubprocessError):
            return

    def restore_if_needed(self) -> None:
        if self._restore_muted is not None:
            self.set_session_muted(False)

    def _is_muted(self) -> bool:
        output = self._wpctl(["get-volume", "@DEFAULT_AUDIO_SINK@"])
        return "MUTED" in output.upper()

    def _set_mute(self, muted: bool) -> None:
        self._wpctl(["set-mute", "@DEFAULT_AUDIO_SINK@", "1" if muted else "0"])

    def _wpctl(self, args: list[str]) -> str:
        binary = shutil.which("wpctl")
        if not binary:
            raise FileNotFoundError("wpctl")
        result = subprocess.run([binary, *args], check=False, capture_output=True, text=True, timeout=2)
        return (result.stdout or "") + (result.stderr or "")
