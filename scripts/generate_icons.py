#!/usr/bin/env python3
"""Generate the app icon PNGs with the Python standard library only.

The public GitHub repo stores text sources only, so Codemagic/GitHub
Actions run this before building to recreate the icon set declared in
Assets.xcassets/AppIcon.appiconset/Contents.json. Own artwork: teal
gradient, white speech bubble, three teal dots.
"""
import json
import os
import struct
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ICON_DIR = os.path.join(
    ROOT, "KhoiChat/Assets.xcassets/AppIcon.appiconset")


def write_png(path, size, pixel):
    rows = []
    for y in range(size):
        row = bytearray()
        row.append(0)  # filter type none
        for x in range(size):
            row.extend(pixel(x, y, size))
        rows.append(bytes(row))
    raw = b"".join(rows)

    def chunk(tag, data):
        return (struct.pack(">I", len(data)) + tag + data
                + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))

    png = (b"\x89PNG\r\n\x1a\n"
           + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size,
                                        8, 2, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress(raw, 6))
           + chunk(b"IEND", b""))
    with open(path, "wb") as f:
        f.write(png)


def in_rounded_rect(x, y, x0, y0, x1, y1, radius):
    if x < x0 or x > x1 or y < y0 or y > y1:
        return False
    cx = min(max(x, x0 + radius), x1 - radius)
    cy = min(max(y, y0 + radius), y1 - radius)
    return (x - cx) ** 2 + (y - cy) ** 2 <= radius ** 2


def make_pixel(x, y, size):
    # Diagonal teal gradient background.
    t = (x + y) / (2 * size)
    r = int(8 + 10 * t)
    g = int(110 + 55 * t)
    b = int(105 + 45 * t)
    # White speech bubble.
    x0, y0, x1, y1 = (0.20 * size, 0.24 * size,
                      0.80 * size, 0.66 * size)
    radius = 0.11 * size
    bubble = in_rounded_rect(x, y, x0, y0, x1, y1, radius)
    # Bubble tail: small triangle below-left.
    tail = (0.30 * size <= x <= 0.46 * size
            and y1 - 2 <= y <= 0.80 * size
            and (y - y1) <= (x - 0.30 * size) * 0.9)
    if bubble or tail:
        # Three teal dots inside the bubble.
        for cx in (0.38, 0.50, 0.62):
            dx = x - cx * size
            dy = y - 0.45 * size
            if dx * dx + dy * dy <= (0.045 * size) ** 2:
                return (10, 130, 120)
        return (255, 255, 255)
    return (r, g, b)


def main():
    with open(os.path.join(ICON_DIR, "Contents.json"),
              encoding="utf-8") as f:
        catalog = json.load(f)
    for entry in catalog["images"]:
        pt = float(entry["size"].split("x")[0])
        scale = int(entry["scale"].rstrip("x"))
        size = int(round(pt * scale))
        write_png(os.path.join(ICON_DIR, entry["filename"]),
                  size, make_pixel)
        print(f"generated {entry['filename']} {size}x{size}")


if __name__ == "__main__":
    main()
