"""Pairing ticket and LAN addresses."""

from __future__ import annotations

import ipaddress
import socket
from urllib.parse import quote


def all_ipv4() -> list[str]:
    found: list[tuple[int, str]] = []
    seen: set[str] = set()
    try:
        hostname = socket.gethostname()
        infos = socket.getaddrinfo(hostname, None, socket.AF_INET, socket.SOCK_STREAM)
    except OSError:
        infos = []
    candidates = [item[4][0] for item in infos]
    candidates.extend(_iface_addresses())
    for ip in candidates:
        if ip in seen or ip.startswith("127.") or ip.startswith("169.254."):
            continue
        try:
            parsed = ipaddress.IPv4Address(ip)
        except ipaddress.AddressValueError:
            continue
        if parsed.is_loopback or parsed.is_link_local or parsed.is_multicast:
            continue
        seen.add(ip)
        found.append((_rank(ip), ip))
    found.sort(key=lambda item: (item[0], item[1]))
    return [ip for _, ip in found]


def pairing_url(name: str, port: int, code: str, hosts: list[str], computer_id: str) -> str | None:
    clean_hosts = []
    for host in hosts:
        host = host.strip()
        if host and host not in clean_hosts:
            clean_hosts.append(host)
    computer_id = computer_id.strip()
    if port < 1 or port > 65535 or not code or (not clean_hosts and not computer_id):
        return None
    items = ["v=1", f"port={port}", "code=" + quote(code, safe="")]
    if name.strip():
        items.append("name=" + quote(name, safe=""))
    if computer_id:
        items.append("id=" + quote(computer_id, safe=""))
    items.append("platform=linux")
    items.extend("host=" + quote(host, safe="") for host in clean_hosts)
    return "openpointer://pair?" + "&".join(items)


def _rank(ip: str) -> int:
    if ip.startswith("192.168."):
        return 0
    if ip.startswith("10."):
        return 1
    return 2


def _iface_addresses() -> list[str]:
    addresses: list[str] = []
    try:
        import fcntl
        import struct
        from pathlib import Path
    except ImportError:
        return _route_address()
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        names = []
        net = Path("/sys/class/net")
        if net.is_dir():
            names = [entry.name for entry in net.iterdir()]
        for name in names:
            if not name or name == "lo":
                continue
            try:
                packed = fcntl.ioctl(sock.fileno(), 0x8915, struct.pack("256s", name.encode("utf-8")[:15]))
            except OSError:
                continue
            addresses.append(socket.inet_ntoa(packed[20:24]))
    finally:
        sock.close()
    if not addresses:
        addresses.extend(_route_address())
    return addresses


def _route_address() -> list[str]:
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.connect(("192.168.1.1", 80))
        ip = sock.getsockname()[0]
        return [ip] if ip and not ip.startswith("127.") else []
    except OSError:
        return []
    finally:
        sock.close()
