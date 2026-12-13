#!/usr/bin/env python3
"""Generate CineFinder 1024x1024 app icon (pure stdlib PNG)."""
import math, os, struct, sys, zlib

S = 1024
out = sys.argv[1] if len(sys.argv) > 1 else "icon-1024.png"
os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)

def lerp(a, b, t): return a + (b - a) * t
def clamp(v): return max(0, min(255, int(v)))

rows = []
cx = cy = S / 2
for y in range(S):
    row = bytearray()
    for x in range(S):
        # deep navy -> violet diagonal gradient with radial glow
        t = (x + y) / (2 * S)
        r = lerp(8, 38, t); g = lerp(10, 18, t); b = lerp(28, 78, t)
        d = math.hypot(x - cx, y - cy) / (S * 0.72)
        glow = max(0.0, 1 - d) ** 2
        r += 70 * glow; g += 40 * glow; b += 130 * glow
        # film aperture rings
        dist = math.hypot(x - cx, y - cy)
        for rad, width, strength in [(372, 10, 0.85), (318, 5, 0.45), (428, 4, 0.35)]:
            if abs(dist - rad) < width:
                a = strength * (1 - abs(dist - rad) / width)
                r = lerp(r, 150, a); g = lerp(g, 130, a); b = lerp(b, 255, a)
        # sprocket holes around outer ring
        ang = math.atan2(y - cy, x - cx)
        seg = (ang + math.pi) / (2 * math.pi) * 24
        if abs(dist - 372) < 34 and abs(seg - round(seg)) < 0.16:
            r, g, b = 10, 10, 24
        # glowing play triangle (shifted right for optical center)
        tx, ty = x - (cx + 26), y - cy
        # triangle vertices (-150,-190) (-150,190) (210,0)
        if tx >= -150:
            edge = 190 * (1 - (tx + 150) / 360)
            if abs(ty) <= edge:
                # soft edge
                a = min(1.0, (edge - abs(ty)) / 6 + 0.5)
                gt = (tx + 150) / 360
                pr, pg, pb = lerp(255, 190, gt), lerp(255, 170, gt), 255
                r = lerp(r, pr, a); g = lerp(g, pg, a); b = lerp(b, pb, a)
        row += bytes((clamp(r), clamp(g), clamp(b), 255))
    rows.append(b"\x00" + bytes(row))

def chunk(tag, data):
    c = struct.pack(">I", len(data)) + tag + data
    return c + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)

png = b"\x89PNG\r\n\x1a\n"
png += chunk(b"IHDR", struct.pack(">IIBBBBB", S, S, 8, 6, 0, 0, 0))
png += chunk(b"IDAT", zlib.compress(b"".join(rows), 6))
png += chunk(b"IEND", b"")
with open(out, "wb") as f:
    f.write(png)
print("wrote", out, len(png))
