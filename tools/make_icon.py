#!/usr/bin/env python3
"""Draw the BestPoint app icon (1024x1024 PNG, no alpha) using only the standard library."""
import math
import os
import struct
import zlib

N = 1024
SS = 3  # supersampling factor for smooth edges
W = N * SS
BG = (11, 11, 11)
YEL = (245, 198, 26)


def in_bracket(u, v):
    ax, ay = abs(u), abs(v)
    t = 0.075
    outer = 0.80
    inner = outer - t
    rr = 0.16
    arm = 0.28
    if inner <= ay <= outer and inner - arm <= ax <= outer - rr:
        return True
    if inner <= ax <= outer and inner - arm <= ay <= outer - rr:
        return True
    dx = ax - (outer - rr)
    dy = ay - (outer - rr)
    if dx >= 0 and dy >= 0:
        d = math.hypot(dx, dy)
        if rr - t <= d <= rr:
            return True
    return False



def in_star(u, v):
    r = 0.34
    s = 0.58
    if abs(u) > r or abs(v) > r:
        return False
    return (abs(u) ** s + abs(v) ** s) <= (r ** s)


def pixel(x, y):
    u = (x + 0.5) / W * 2 - 1
    v = (y + 0.5) / W * 2 - 1
    if in_star(u, v) or in_bracket(u, v):
        return YEL
    return BG


def chunk(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)


def main():
    rows = []
    n = SS * SS
    for y in range(N):
        row = bytearray([0])
        for x in range(N):
            r = g = b = 0
            for sy in range(SS):
                for sx in range(SS):
                    pr, pg, pb = pixel(x * SS + sx, y * SS + sy)
                    r += pr
                    g += pg
                    b += pb
            row += bytes((r // n, g // n, b // n))
        rows.append(bytes(row))
    raw = b"".join(rows)
    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", N, N, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9))
    png += chunk(b"IEND", b"")
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    out_dir = os.path.join(root, "BestPoint", "Assets.xcassets", "AppIcon.appiconset")
    os.makedirs(out_dir, exist_ok=True)
    out = os.path.join(out_dir, "AppIcon.png")
    with open(out, "wb") as f:
        f.write(png)
    print("Wrote", out, len(png), "bytes")


if __name__ == "__main__":
    main()
