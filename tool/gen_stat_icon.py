#!/usr/bin/env python3
"""Render Sona's monochrome status-bar icon at every density.

Glyph: one bold candlestick (wick + body), white on transparent, drawn on a
24dp grid with 4x4 supersampling so each density gets clean edges.
Android tints the alpha channel, so only alpha matters.
"""
import pathlib
import struct
import sys
import zlib

RES = pathlib.Path(__file__).resolve().parent.parent / 'android/app/src/main/res'


def write_mono_png(path, grid, size):
    """Write an RGBA PNG: white pixels, alpha from the grid (Android tints
    the alpha channel for the status bar, so only alpha matters)."""
    rows = []
    for y in range(size):
        row = bytearray()
        for x in range(size):
            row += bytes((255, 255, 255, grid[y][x]))
        rows.append(bytes(row))
    raw = b''.join(b'\x00' + rows[y] for y in range(size))

    def chunk(tag, data):
        return (struct.pack('>I', len(data)) + tag + data +
                struct.pack('>I', zlib.crc32(tag + data) & 0xffffffff))

    out = (b'\x89PNG\r\n\x1a\n' +
           chunk(b'IHDR', struct.pack('>IIBBBBB', size, size, 8, 6, 0, 0, 0)) +
           chunk(b'IDAT', zlib.compress(raw, 9)) +
           chunk(b'IEND', b''))
    path.write_bytes(out)

# Geometry in dp inside a 24dp box.
WICK_X0, WICK_X1 = 11.0, 13.0
WICK_Y0, WICK_Y1 = 3.2, 20.8
BODY_X0, BODY_X1 = 6.4, 17.6
BODY_Y0, BODY_Y1 = 6.2, 17.8
BODY_R = 1.7


def in_round_rect(x, y, x0, y0, x1, y1, r):
    if x < x0 or x > x1 or y < y0 or y > y1:
        return False
    cx = min(max(x, x0 + r), x1 - r)
    cy = min(max(y, y0 + r), y1 - r)
    return (x - cx) ** 2 + (y - cy) ** 2 <= r * r


def coverage(px, py, size, ss=4):
    """Alpha 0-255 for pixel (px,py) at the given pixel size."""
    dp = 24.0 / size
    hits = 0
    for sy in range(ss):
        for sx in range(ss):
            x = (px + (sx + 0.5) / ss) * dp
            y = (py + (sy + 0.5) / ss) * dp
            if (WICK_X0 <= x <= WICK_X1 and WICK_Y0 <= y <= WICK_Y1) or \
               in_round_rect(x, y, BODY_X0, BODY_Y0, BODY_X1, BODY_Y1, BODY_R):
                hits += 1
    return int(round(255 * hits / (ss * ss)))


def render(size):
    return [[coverage(x, y, size) for x in range(size)] for y in range(size)]


def write(path, size):
    write_mono_png(path, render(size), size)


DENSITIES = [('mdpi', 24), ('hdpi', 36), ('xhdpi', 48),
             ('xxhdpi', 72), ('xxxhdpi', 96)]


def main():
    out = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else RES
    for folder, size in DENSITIES:
        path = out / f'drawable-{folder}' / 'ic_stat_sona.png'
        path.parent.mkdir(parents=True, exist_ok=True)
        write_mono_png(path, render(size), size)
        print('wrote', path, size, 'px')


if __name__ == '__main__':
    main()
