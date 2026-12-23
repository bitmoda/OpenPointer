"""Pointer movement, clicks, tap restore, and scroll."""

from __future__ import annotations

from .portal import PortalInput
from .xtest import XTest


class MouseController:
    def __init__(self, xtest: XTest, portal: PortalInput | None = None) -> None:
        self._xtest = xtest
        self._portal = portal
        self._cursor = None
        self._remainder_x = 0.0
        self._remainder_y = 0.0
        self._scroll_remain_x = 0.0
        self._scroll_remain_y = 0.0
        self._tap_origin: tuple[int, int] | None = None
        self._pressed: set[str] = set()

    def bind_cursor(self, cursor) -> None:
        self._cursor = cursor

    def move(self, dx: float, dy: float) -> None:
        self._remainder_x += dx
        self._remainder_y += dy
        ix = int(self._remainder_x)
        iy = int(self._remainder_y)
        self._remainder_x -= ix
        self._remainder_y -= iy
        if ix == 0 and iy == 0:
            return
        if self._portal_ready():
            self._portal.move(ix, iy)
            self._follow_cursor()
            return
        origin = self._xtest.pointer()
        placed = _place_on_screens(origin, ix, iy, self._xtest.screens())
        if placed != origin:
            self._xtest.move_to(*placed)
        self._follow_cursor()

    def note_tap_anchor(self) -> None:
        if self._tap_origin is None:
            self._tap_origin = self._xtest.pointer()

    def restore_tap_anchor(self) -> None:
        origin = self._tap_origin
        self._remainder_x = 0
        self._remainder_y = 0
        if origin is None:
            return
        current = self._xtest.pointer()
        if current != origin:
            if self._portal_ready():
                self._portal.move(origin[0] - current[0], origin[1] - current[1])
            else:
                self._xtest.move_to(*origin)
        self._follow_cursor()

    def cancel_tap_anchor(self) -> None:
        self._tap_origin = None

    def click(self, button: str, count: int) -> None:
        self._tap_origin = None
        for _ in range(max(1, count)):
            self.down(button)
            self.up(button)

    def down(self, button: str) -> None:
        self._tap_origin = None
        if self._portal_ready():
            self._portal.button(button, True)
        else:
            self._xtest.button(_button_number(button), True)
        self._pressed.add(button)

    def up(self, button: str) -> None:
        if self._portal_ready():
            self._portal.button(button, False)
        else:
            self._xtest.button(_button_number(button), False)
        self._pressed.discard(button)

    def release_buttons(self) -> None:
        for button in list(self._pressed):
            self.up(button)

    def scroll(self, dx: float, dy: float) -> None:
        pixels_per_notch = 8.0
        self._scroll_remain_y += dy
        self._scroll_remain_x += dx
        vertical = int(self._scroll_remain_y / pixels_per_notch)
        horizontal = int(self._scroll_remain_x / pixels_per_notch)
        self._scroll_remain_y -= vertical * pixels_per_notch
        self._scroll_remain_x -= horizontal * pixels_per_notch
        if self._portal_ready():
            if vertical:
                self._portal.scroll(0, vertical * pixels_per_notch)
            if horizontal:
                self._portal.scroll(horizontal * pixels_per_notch, 0)
            return
        # Positive dy scrolls up, which is X button 4.
        for _ in range(abs(vertical)):
            self._xtest.click_button(4 if vertical > 0 else 5)
        for _ in range(abs(horizontal)):
            self._xtest.click_button(7 if horizontal > 0 else 6)

    def _portal_ready(self) -> bool:
        return self._portal is not None and self._portal.ready

    def _follow_cursor(self) -> None:
        if self._cursor is not None:
            self._cursor.follow()


def _button_number(button: str) -> int:
    if button == "right":
        return 3
    if button == "middle":
        return 2
    return 1


def _place_on_screens(origin: tuple[int, int], dx: int, dy: int, screens: list[tuple[int, int, int, int]]) -> tuple[int, int]:
    if not screens:
        return origin[0] + dx, origin[1] + dy
    start = _on_screen(origin, screens) or _nearest(origin, screens) or origin
    target = (start[0] + dx, start[1] + dy)
    landed = _on_screen(target, screens)
    if landed:
        return landed
    last = start
    distance = max(abs(dx), abs(dy))
    steps = min(max(distance, 1), 4000)
    for step in range(1, steps + 1):
        point = (
            start[0] + int(round(dx * (step / steps))),
            start[1] + int(round(dy * (step / steps))),
        )
        on_screen = _on_screen(point, screens)
        if on_screen:
            last = on_screen
        else:
            break
    return last


def _on_screen(point: tuple[int, int], screens: list[tuple[int, int, int, int]]) -> tuple[int, int] | None:
    x, y = point
    for left, top, right, bottom in screens:
        if left <= x < right and top <= y < bottom:
            return _clamp(point, (left, top, right, bottom))
    for left, top, right, bottom in screens:
        if left - 2 <= x < right + 2 and top - 2 <= y < bottom + 2:
            return _clamp(point, (left, top, right, bottom))
    return None


def _nearest(point: tuple[int, int], screens: list[tuple[int, int, int, int]]) -> tuple[int, int] | None:
    best = None
    best_distance = float("inf")
    for screen in screens:
        near = _clamp(point, screen)
        distance = (point[0] - near[0]) ** 2 + (point[1] - near[1]) ** 2
        if distance < best_distance:
            best_distance = distance
            best = near
    return best


def _clamp(point: tuple[int, int], screen: tuple[int, int, int, int]) -> tuple[int, int]:
    left, top, right, bottom = screen
    return (
        min(max(point[0], left), max(left, right - 1)),
        min(max(point[1], top), max(top, bottom - 1)),
    )
