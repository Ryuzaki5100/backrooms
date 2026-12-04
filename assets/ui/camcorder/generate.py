"""Generates the camcorder overlay PNGs (grain, vignette, scanlines, static).
Run: python3 -I assets/ui/camcorder/generate.py  (deterministic, seed fixed)."""
import random, struct, zlib, os

def png(path, w, h, rows):  # rows: list of bytes, RGBA
    raw = b"".join(b"\x00" + r for r in rows)
    def chunk(t, d):
        c = struct.pack(">I", len(d)) + t + d
        return c + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    data = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
    data += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    open(path, "wb").write(data)

here = os.path.dirname(os.path.abspath(__file__))
rng = random.Random(1983)

def noise(name, size, alpha):
    rows = []
    for _ in range(size):
        r = bytearray()
        for _ in range(size):
            v = rng.randint(0, 255)
            r += bytes((v, v, v, rng.randint(alpha // 2, alpha)))
        rows.append(bytes(r))
    png(os.path.join(here, name), size, size, rows)

noise("grain.png", 128, 255)
noise("static.png", 128, 255)

n = 256
rows = []
for y in range(n):
    r = bytearray()
    for x in range(n):
        d = (((x - n / 2) / (n / 2)) ** 2 + ((y - n / 2) / (n / 2)) ** 2) ** 0.5
        a = max(0.0, min(1.0, (d - 0.55) / 0.85))
        r += bytes((0, 0, 0, int(255 * a * a)))
    rows.append(bytes(r))
png(os.path.join(here, "vignette.png"), n, n, rows)

rows = []
for y in range(4):
    rows.append(bytes((0, 0, 0, 90 if y >= 2 else 0)) * 4)
png(os.path.join(here, "scanlines.png"), 4, 4, rows)
