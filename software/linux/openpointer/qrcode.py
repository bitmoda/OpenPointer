"""Byte-mode QR image, error correction M, versions 1 through 15."""

from __future__ import annotations

ECC_M = [
    None,
    (16, 10, 1, 16, 0, 0),
    (28, 16, 1, 28, 0, 0),
    (44, 26, 1, 44, 0, 0),
    (64, 18, 2, 32, 0, 0),
    (86, 24, 2, 43, 0, 0),
    (108, 16, 4, 27, 0, 0),
    (124, 18, 4, 31, 0, 0),
    (154, 22, 2, 38, 2, 39),
    (182, 22, 3, 36, 2, 37),
    (216, 26, 4, 43, 1, 44),
    (254, 30, 1, 50, 4, 51),
    (290, 22, 6, 36, 2, 37),
    (334, 22, 8, 37, 1, 38),
    (365, 24, 4, 40, 5, 41),
    (415, 24, 5, 41, 5, 42),
]

ALIGN = [
    [],
    [],
    [6, 18],
    [6, 22],
    [6, 26],
    [6, 30],
    [6, 34],
    [6, 22, 38],
    [6, 24, 42],
    [6, 26, 46],
    [6, 28, 50],
    [6, 30, 54],
    [6, 32, 58],
    [6, 34, 62],
    [6, 26, 46, 66],
    [6, 26, 48, 70],
]

GF_EXP = [0] * 512
GF_LOG = [0] * 256


def _init_gf() -> None:
    x = 1
    for i in range(255):
        GF_EXP[i] = x
        GF_LOG[x] = i
        x <<= 1
        if x & 0x100:
            x ^= 0x11D
    for i in range(255, 512):
        GF_EXP[i] = GF_EXP[i - 255]


_init_gf()


def encode(text: str) -> list[list[int]] | None:
    payload = text.encode("utf-8")
    version = _choose_version(len(payload))
    if version == 0:
        return None
    data = _encode_data(payload, version)
    codewords = _interleave(data, version)
    n = 21 + 4 * (version - 1)
    modules = [[-1] * n for _ in range(n)]
    reserved = [[False] * n for _ in range(n)]
    _draw_finder(modules, reserved, 0, 0)
    _draw_finder(modules, reserved, 0, n - 7)
    _draw_finder(modules, reserved, n - 7, 0)
    _draw_alignment(modules, reserved, version)
    _draw_timing(modules, reserved)
    _reserve_format(reserved, n)
    modules[n - 8][8] = 1
    reserved[n - 8][8] = True
    _draw_version(modules, reserved, version)
    _place_data(modules, reserved, codewords, version)

    best = None
    best_score = 1 << 30
    for mask in range(8):
        candidate = [row[:] for row in modules]
        for r in range(n):
            for c in range(n):
                if not reserved[r][c] and _mask(mask, r, c):
                    candidate[r][c] ^= 1
        _draw_format(candidate, mask)
        score = _penalty(candidate)
        if score < best_score:
            best_score = score
            best = candidate
    return best


def render_png(text: str, scale: int = 8, quiet: int = 4) -> bytes | None:
    modules = encode(text)
    if modules is None:
        return None
    try:
        from PIL import Image
    except ImportError:
        return _render_png_fallback(modules, scale, quiet)

    n = len(modules)
    dim = (n + quiet * 2) * scale
    image = Image.new("RGB", (dim, dim), "white")
    pixels = image.load()
    for y in range(dim):
        my = y // scale - quiet
        for x in range(dim):
            mx = x // scale - quiet
            if 0 <= my < n and 0 <= mx < n and modules[my][mx] == 1:
                pixels[x, y] = (0, 0, 0)
    from io import BytesIO

    out = BytesIO()
    image.save(out, format="PNG")
    return out.getvalue()


def _render_png_fallback(modules: list[list[int]], scale: int, quiet: int) -> bytes:
    import struct
    import zlib

    n = len(modules)
    dim = (n + quiet * 2) * scale
    raw = bytearray()
    for y in range(dim):
        raw.append(0)
        my = y // scale - quiet
        for x in range(dim):
            mx = x // scale - quiet
            dark = 0 <= my < n and 0 <= mx < n and modules[my][mx] == 1
            raw.extend((0, 0, 0) if dark else (255, 255, 255))

    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    ihdr = struct.pack(">IIBBBBB", dim, dim, 8, 2, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")


def _choose_version(nbytes: int) -> int:
    for version in range(1, 16):
        count_bits = 8 if version < 10 else 16
        needed = 4 + count_bits + 8 * nbytes
        if needed <= ECC_M[version][0] * 8:
            return version
    return 0


def _encode_data(payload: bytes, version: int) -> bytes:
    data_cw = ECC_M[version][0]
    bits: list[int] = []
    _put(bits, 0b0100, 4)
    _put(bits, len(payload), 8 if version < 10 else 16)
    for value in payload:
        _put(bits, value, 8)
    capacity = data_cw * 8
    _put(bits, 0, min(4, capacity - len(bits)))
    while len(bits) % 8:
        bits.append(0)
    pad = (0xEC, 0x11)
    pad_index = 0
    while len(bits) < capacity:
        _put(bits, pad[pad_index % 2], 8)
        pad_index += 1
    output = bytearray(data_cw)
    for i in range(data_cw):
        value = 0
        for b in range(8):
            value = (value << 1) | bits[i * 8 + b]
        output[i] = value
    return bytes(output)


def _put(bits: list[int], value: int, width: int) -> None:
    for i in range(width - 1, -1, -1):
        bits.append((value >> i) & 1)


def _interleave(data: bytes, version: int) -> bytes:
    _data, ecc_len, g1, d1, g2, d2 = ECC_M[version]
    blocks: list[bytes] = []
    eccs: list[bytes] = []
    offset = 0
    for _ in range(g1):
        block = data[offset : offset + d1]
        offset += d1
        blocks.append(block)
        eccs.append(_rs_encode(block, ecc_len))
    for _ in range(g2):
        block = data[offset : offset + d2]
        offset += d2
        blocks.append(block)
        eccs.append(_rs_encode(block, ecc_len))
    output = bytearray()
    max_data = max(len(block) for block in blocks)
    for i in range(max_data):
        for block in blocks:
            if i < len(block):
                output.append(block[i])
    for i in range(ecc_len):
        for ecc in eccs:
            output.append(ecc[i])
    return bytes(output)


def _rs_encode(data: bytes, ecc_len: int) -> bytes:
    gen = _rs_generator(ecc_len)
    ecc = [0] * ecc_len
    for value in data:
        factor = value ^ ecc[0]
        ecc = ecc[1:] + [0]
        if factor == 0:
            continue
        for i in range(ecc_len):
            ecc[i] ^= _gf_mul(gen[i + 1], factor)
    return bytes(ecc)


def _rs_generator(degree: int) -> list[int]:
    poly = [1]
    for i in range(degree):
        nxt = [0] * (len(poly) + 1)
        for j, coeff in enumerate(poly):
            nxt[j] ^= coeff
            nxt[j + 1] ^= _gf_mul(coeff, GF_EXP[i])
        poly = nxt
    return poly


def _gf_mul(a: int, b: int) -> int:
    if a == 0 or b == 0:
        return 0
    return GF_EXP[GF_LOG[a] + GF_LOG[b]]


def _set_fn(modules: list[list[int]], reserved: list[list[bool]], r: int, c: int, dark: bool) -> None:
    modules[r][c] = 1 if dark else 0
    reserved[r][c] = True


def _draw_finder(modules: list[list[int]], reserved: list[list[bool]], r0: int, c0: int) -> None:
    n = len(modules)
    for r in range(-1, 8):
        for c in range(-1, 8):
            rr = r0 + r
            cc = c0 + c
            if rr < 0 or cc < 0 or rr >= n or cc >= n:
                continue
            dark = r in (0, 6) or c in (0, 6) or (2 <= r <= 4 and 2 <= c <= 4)
            if r in (-1, 7) or c in (-1, 7):
                dark = False
            _set_fn(modules, reserved, rr, cc, dark)


def _draw_alignment(modules: list[list[int]], reserved: list[list[bool]], version: int) -> None:
    for r in ALIGN[version]:
        for c in ALIGN[version]:
            if reserved[r][c]:
                continue
            for dr in range(-2, 3):
                for dc in range(-2, 3):
                    _set_fn(modules, reserved, r + dr, c + dc, max(abs(dr), abs(dc)) != 1)


def _draw_timing(modules: list[list[int]], reserved: list[list[bool]]) -> None:
    n = len(modules)
    for i in range(n):
        if not reserved[6][i]:
            _set_fn(modules, reserved, 6, i, i % 2 == 0)
        if not reserved[i][6]:
            _set_fn(modules, reserved, i, 6, i % 2 == 0)


def _reserve_format(reserved: list[list[bool]], n: int) -> None:
    for i in range(9):
        if i == 6:
            continue
        reserved[8][i] = True
        reserved[i][8] = True
    for i in range(8):
        reserved[8][n - 1 - i] = True
        reserved[n - 1 - i][8] = True


def _draw_version(modules: list[list[int]], reserved: list[list[bool]], version: int) -> None:
    if version < 7:
        return
    bits = _version_bits(version)
    n = len(modules)
    for i in range(18):
        dark = ((bits >> i) & 1) == 1
        r = i // 3
        c = i % 3
        _set_fn(modules, reserved, r, n - 11 + c, dark)
        _set_fn(modules, reserved, n - 11 + c, r, dark)


def _version_bits(version: int) -> int:
    value = version << 12
    gen = 0x1F25
    for i in range(5, -1, -1):
        if value & (1 << (i + 12)):
            value ^= gen << i
    return (version << 12) | value


def _format_bits(mask: int) -> int:
    data = mask
    value = data << 10
    gen = 0x537
    for i in range(4, -1, -1):
        if value & (1 << (i + 10)):
            value ^= gen << i
    return ((data << 10) | value) ^ 0x5412


def _draw_format(modules: list[list[int]], mask: int) -> None:
    bits = _format_bits(mask)
    n = len(modules)
    first = [
        (8, 0), (8, 1), (8, 2), (8, 3), (8, 4), (8, 5), (8, 7), (8, 8),
        (7, 8), (5, 8), (4, 8), (3, 8), (2, 8), (1, 8), (0, 8),
    ]
    second = [
        (n - 1, 8), (n - 2, 8), (n - 3, 8), (n - 4, 8), (n - 5, 8), (n - 6, 8), (n - 7, 8),
        (8, n - 8), (8, n - 7), (8, n - 6), (8, n - 5), (8, n - 4), (8, n - 3), (8, n - 2), (8, n - 1),
    ]
    for i in range(15):
        dark = ((bits >> (14 - i)) & 1) == 1
        modules[first[i][0]][first[i][1]] = 1 if dark else 0
        modules[second[i][0]][second[i][1]] = 1 if dark else 0


def _mask(mask: int, r: int, c: int) -> bool:
    if mask == 0:
        return (r + c) % 2 == 0
    if mask == 1:
        return r % 2 == 0
    if mask == 2:
        return c % 3 == 0
    if mask == 3:
        return (r + c) % 3 == 0
    if mask == 4:
        return (r // 2 + c // 3) % 2 == 0
    if mask == 5:
        return (r * c) % 2 + (r * c) % 3 == 0
    if mask == 6:
        return ((r * c) % 2 + (r * c) % 3) % 2 == 0
    return ((r + c) % 2 + (r * c) % 3) % 2 == 0


def _place_data(modules: list[list[int]], reserved: list[list[bool]], codewords: bytes, version: int) -> None:
    n = len(modules)
    bits: list[int] = []
    for value in codewords:
        for i in range(7, -1, -1):
            bits.append((value >> i) & 1)
    remainder = 0 if version == 1 else 7 if version < 7 else 0 if version < 14 else 3
    bits.extend([0] * remainder)
    index = 0
    upward = True
    c = n - 1
    while c > 0:
        if c == 6:
            c -= 1
        for i in range(n):
            r = n - 1 - i if upward else i
            for dc in (0, -1):
                cc = c + dc
                if reserved[r][cc]:
                    continue
                modules[r][cc] = bits[index] if index < len(bits) else 0
                index += 1
        upward = not upward
        c -= 2


def _penalty(modules: list[list[int]]) -> int:
    n = len(modules)
    score = 0
    for r in range(n):
        run = 1
        for c in range(1, n):
            if modules[r][c] == modules[r][c - 1]:
                run += 1
            else:
                if run >= 5:
                    score += run - 2
                run = 1
        if run >= 5:
            score += run - 2
    for c in range(n):
        run = 1
        for r in range(1, n):
            if modules[r][c] == modules[r - 1][c]:
                run += 1
            else:
                if run >= 5:
                    score += run - 2
                run = 1
        if run >= 5:
            score += run - 2
    for r in range(n - 1):
        for c in range(n - 1):
            if (
                modules[r][c] == modules[r][c + 1]
                and modules[r][c] == modules[r + 1][c]
                and modules[r][c] == modules[r + 1][c + 1]
            ):
                score += 3
    pattern = [1, 0, 1, 1, 1, 0, 1, 0, 0, 0, 0]
    pattern2 = [0, 0, 0, 0, 1, 0, 1, 1, 1, 0, 1]
    for r in range(n):
        for c in range(n - 10):
            if _match(modules, r, c, pattern, True) or _match(modules, r, c, pattern2, True):
                score += 40
    for c in range(n):
        for r in range(n - 10):
            if _match(modules, r, c, pattern, False) or _match(modules, r, c, pattern2, False):
                score += 40
    dark = sum(cell for row in modules for cell in row)
    percent = dark * 100 // (n * n)
    score += abs(percent - 50) // 5 * 10
    return score


def _match(modules: list[list[int]], r: int, c: int, pattern: list[int], row: bool) -> bool:
    for i, value in enumerate(pattern):
        cell = modules[r][c + i] if row else modules[r + i][c]
        if cell != value:
            return False
    return True
