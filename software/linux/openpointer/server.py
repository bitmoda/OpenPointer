"""Wi-Fi WebSocket control server."""

from __future__ import annotations

import base64
import hashlib
import socket
import struct
import threading
import time
from typing import Callable

from . import protocol
from .audio import AudioController
from .focus import FocusTracker
from .keyboard import KeyboardController
from .lens import LensController
from .mouse import MouseController
from .settings import AppSettings

GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
MAX_MESSAGE = 4 * 1024 * 1024


class ControlServer:
    def __init__(
        self,
        settings: AppSettings,
        mouse: MouseController,
        keyboard: KeyboardController,
        focus: FocusTracker,
        audio: AudioController,
        lens: LensController,
    ) -> None:
        self.settings = settings
        self.mouse = mouse
        self.keyboard = keyboard
        self.focus = focus
        self.audio = audio
        self.lens = lens
        self.on_client_change: Callable[[str | None], None] | None = None
        self.on_error: Callable[[str], None] | None = None
        self._gate = threading.Lock()
        self._sock: socket.socket | None = None
        self._thread: threading.Thread | None = None
        self._stop = threading.Event()
        self._active: Client | None = None
        self._active_client_id = ""
        self._revoked_client_ids: set[str] = set()
        self.focus.set_changed(self._focus_changed)

    def start(self) -> None:
        self.stop()
        self._stop.clear()
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        sock.bind(("0.0.0.0", self.settings.port))
        sock.listen(16)
        sock.settimeout(0.5)
        self._sock = sock
        self.focus.start()
        self._thread = threading.Thread(target=self._accept_loop, name="openpointer-accept", daemon=True)
        self._thread.start()

    def stop(self) -> None:
        self.disconnect_client()
        self._stop.set()
        sock = self._sock
        self._sock = None
        if sock is not None:
            try:
                sock.close()
            except OSError:
                pass
        thread = self._thread
        self._thread = None
        if thread and thread.is_alive() and thread is not threading.current_thread():
            thread.join(timeout=1)
        self.focus.stop()

    def disconnect_client(self, notifying_phone: bool = False) -> None:
        client = None
        with self._gate:
            client = self._active
            self._active = None
            self._active_client_id = ""
        if client is not None:
            if notifying_phone:
                client.send_text(protocol.disconnect())
            client.close()
        self._release_session()
        if self.on_client_change:
            self.on_client_change(None)

    def send_to_client(self, text: str) -> None:
        with self._gate:
            client = self._active
        if client is not None:
            client.send_text(text)

    def _accept_loop(self) -> None:
        while not self._stop.is_set():
            sock = self._sock
            if sock is None:
                return
            try:
                conn, _addr = sock.accept()
            except socket.timeout:
                continue
            except OSError:
                return
            thread = threading.Thread(target=self._handle_client, args=(conn,), daemon=True)
            thread.start()

    def _handle_client(self, conn: socket.socket) -> None:
        client = Client(conn)
        authenticated = False
        deadline = time.time() + 8
        try:
            conn.settimeout(8)
            if not client.handshake():
                client.close()
                return
            while not self._stop.is_set():
                if not authenticated:
                    remaining = deadline - time.time()
                    if remaining <= 0:
                        return
                    conn.settimeout(remaining)
                else:
                    conn.settimeout(60)
                message = client.receive_text()
                if message is None:
                    return
                command = protocol.parse(message)
                if command is None:
                    continue
                kind = command["type"]
                if kind == "hello":
                    result = self._hello(client, command)
                    if result == "ok":
                        authenticated = True
                    else:
                        return
                elif kind == "ping":
                    client.send_text(protocol.pong())
                elif authenticated and self._is_active(client):
                    self._dispatch(command)
        except (OSError, TimeoutError, ConnectionError):
            return
        finally:
            ended = False
            with self._gate:
                if self._active is client:
                    self._active = None
                    self._active_client_id = ""
                    ended = True
            client.close()
            if ended:
                self._release_session()
                if self.on_client_change:
                    self.on_client_change(None)

    def _hello(self, client: "Client", command: dict) -> str:
        computer_id = command.get("computerId") or ""
        if computer_id and computer_id.lower() != self.settings.computer_id.lower():
            client.send_text(protocol.error("wrong_computer", "This pairing is for a different computer."))
            client.close()
            return "reject"
        if command.get("auth") != self.settings.pin:
            client.send_text(protocol.error("unauthorized", "Invalid pairing code"))
            client.close()
            return "reject"
        name = command.get("name") or "iPhone"
        client_id = command.get("clientId") or ""
        pair = bool(command.get("pair"))
        previous = None
        previous_id = ""
        busy = False
        revoked = False
        with self._gate:
            same = bool(client_id) and client_id == self._active_client_id
            if client_id and client_id in self._revoked_client_ids and not pair:
                revoked = True
            elif self._active is not None and self._active is not client and not same and not pair:
                busy = True
            else:
                previous = None if self._active is client else self._active
                previous_id = self._active_client_id if previous is not None else ""
                self._active = client
                self._active_client_id = client_id
                if client_id:
                    self._revoked_client_ids.discard(client_id)
                if pair and previous is not None and previous_id and previous_id != client_id:
                    self._revoked_client_ids.add(previous_id)
        if revoked:
            client.send_text(protocol.error("rescan", "Another phone connected by scanning the pairing code. Scan the code to connect again."))
            client.close()
            return "reject"
        if busy:
            client.send_text(protocol.error("busy", "This computer is already connected to another phone."))
            client.close()
            return "reject"
        if previous is not None:
            self._release_session()
            if pair:
                previous.send_text(protocol.error("rescan", "Another phone connected by scanning the pairing code. Scan the code to connect again."))
            previous.close()
        client.send_text(protocol.hello_ack(self.settings.computer_id, self.settings.computer_name))
        if command.get("resetFocus"):
            self.focus.reset()
        client.send_text(protocol.focus_targets(self.focus.snapshots()))
        if self.on_client_change:
            self.on_client_change(name)
        return "ok"

    def _is_active(self, client: "Client") -> bool:
        with self._gate:
            return self._active is client

    def _dispatch(self, command: dict) -> None:
        kind = command["type"]
        if kind == "mouse_move":
            self.mouse.move(command["dx"], command["dy"])
        elif kind == "mouse_click":
            self.mouse.click(command["button"], command["count"])
        elif kind == "tap_anchor":
            self.mouse.note_tap_anchor()
        elif kind == "tap_restore":
            self.mouse.restore_tap_anchor()
        elif kind == "tap_cancel":
            self.mouse.cancel_tap_anchor()
        elif kind == "mouse_down":
            self.mouse.down(command["button"])
        elif kind == "mouse_up":
            self.mouse.up(command["button"])
        elif kind == "scroll":
            self.mouse.scroll(command["dx"], command["dy"])
        elif kind == "text":
            self.keyboard.type_text(command["text"], replace=command.get("mode", "").lower() == "replace")
        elif kind == "key":
            self.keyboard.press(command["key"], command.get("modifiers") or [])
        elif kind == "undo_insert":
            self.keyboard.undo_insert()
        elif kind == "image" and command.get("data"):
            self.keyboard.paste_image(command["data"])
        elif kind == "focus_target":
            self.focus.activate(command["id"])
        elif kind == "mute":
            self.audio.set_session_muted(command["on"])
        elif kind == "zoom":
            self.lens.set(command["on"], command.get("amount") or 0)
        elif kind == "search":
            self.keyboard.open_search()

    def _focus_changed(self, items: list[dict]) -> None:
        self.send_to_client(protocol.focus_targets(items))

    def _release_session(self) -> None:
        self.mouse.release_buttons()
        self.mouse.cancel_tap_anchor()
        self.audio.restore_if_needed()
        self.lens.hide()


class Client:
    def __init__(self, conn: socket.socket) -> None:
        self.conn = conn
        self._send_lock = threading.Lock()
        self._closed = False

    def handshake(self) -> bool:
        data = b""
        while b"\r\n\r\n" not in data:
            chunk = self.conn.recv(4096)
            if not chunk:
                return False
            data += chunk
            if len(data) > 65536:
                return False
        header, _rest = data.split(b"\r\n\r\n", 1)
        lines = header.decode("iso-8859-1").split("\r\n")
        request = lines[0] if lines else ""
        headers = {}
        for line in lines[1:]:
            if ":" in line:
                key, value = line.split(":", 1)
                headers[key.strip().lower()] = value.strip()
        path = request.split(" ")[1] if len(request.split(" ")) > 1 else ""
        if request.startswith("GET / ") or path == "/":
            body = b"OpenPointer Companion"
            response = (
                b"HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: "
                + str(len(body)).encode("ascii")
                + b"\r\nConnection: close\r\n\r\n"
                + body
            )
            self.conn.sendall(response)
            return False
        if path.split("?", 1)[0] != "/ws":
            self.conn.sendall(b"HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n")
            return False
        if headers.get("upgrade", "").lower() != "websocket" or "sec-websocket-key" not in headers:
            self.conn.sendall(b"HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\nWebSocket required")
            return False
        accept = base64.b64encode(hashlib.sha1((headers["sec-websocket-key"] + GUID).encode("ascii")).digest()).decode("ascii")
        response = (
            "HTTP/1.1 101 Switching Protocols\r\n"
            "Upgrade: websocket\r\n"
            "Connection: Upgrade\r\n"
            f"Sec-WebSocket-Accept: {accept}\r\n"
            "\r\n"
        )
        self.conn.sendall(response.encode("ascii"))
        return True

    def receive_text(self) -> str | None:
        payload = bytearray()
        opcode = None
        while True:
            frame = self._read_frame()
            if frame is None:
                return None
            fin, frame_opcode, data = frame
            if frame_opcode == 0x8:
                return None
            if frame_opcode == 0x9:
                self._send_frame(0xA, data)
                continue
            if frame_opcode == 0xA:
                continue
            if frame_opcode in (0x1, 0x2):
                opcode = frame_opcode
                payload = bytearray(data)
            elif frame_opcode == 0x0:
                payload.extend(data)
            else:
                return None
            if len(payload) > MAX_MESSAGE:
                self.close()
                return None
            if fin:
                if opcode != 0x1:
                    payload = bytearray()
                    opcode = None
                    continue
                return payload.decode("utf-8", errors="replace")

    def send_text(self, text: str) -> None:
        self._send_frame(0x1, text.encode("utf-8"))

    def close(self) -> None:
        if self._closed:
            return
        self._closed = True
        try:
            self._send_frame(0x8, b"")
        except OSError:
            pass
        try:
            self.conn.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass
        try:
            self.conn.close()
        except OSError:
            pass

    def _read_frame(self) -> tuple[bool, int, bytes] | None:
        header = self._read_exact(2)
        if header is None:
            return None
        first, second = header
        fin = bool(first & 0x80)
        opcode = first & 0x0F
        masked = bool(second & 0x80)
        length = second & 0x7F
        if length == 126:
            extra = self._read_exact(2)
            if extra is None:
                return None
            length = struct.unpack("!H", extra)[0]
        elif length == 127:
            extra = self._read_exact(8)
            if extra is None:
                return None
            length = struct.unpack("!Q", extra)[0]
        if length > MAX_MESSAGE:
            return None
        mask = b""
        if masked:
            mask = self._read_exact(4) or b""
            if len(mask) != 4:
                return None
        data = self._read_exact(length) if length else b""
        if data is None:
            return None
        if masked:
            data = bytes(b ^ mask[i % 4] for i, b in enumerate(data))
        return fin, opcode, data

    def _read_exact(self, size: int) -> bytes | None:
        data = bytearray()
        while len(data) < size:
            chunk = self.conn.recv(size - len(data))
            if not chunk:
                return None
            data.extend(chunk)
        return bytes(data)

    def _send_frame(self, opcode: int, payload: bytes) -> None:
        if self._closed and opcode != 0x8:
            return
        header = bytearray()
        header.append(0x80 | opcode)
        length = len(payload)
        if length < 126:
            header.append(length)
        elif length < 65536:
            header.append(126)
            header.extend(struct.pack("!H", length))
        else:
            header.append(127)
            header.extend(struct.pack("!Q", length))
        with self._send_lock:
            try:
                self.conn.sendall(bytes(header) + payload)
            except OSError:
                self._closed = True
