#!/usr/bin/env python3
"""Convert a binary PPM (P6, 8 bit) to PNG with the standard library only.

QEMU's `screendump` writes a P6 PPM. This replaces ImageMagick's `convert` for that one job, so the runner needs no image
library (and none of its CVEs).

Usage: ppm2png.py <in.ppm> <out.png>
"""
import struct
import sys
import zlib


def read_ppm(path):
    with open(path, "rb") as f:
        data = f.read()
    pos = 0
    fields = []
    while len(fields) < 4:
        while data[pos : pos + 1].isspace():
            pos += 1
        if data[pos : pos + 1] == b"#":
            pos = data.index(b"\n", pos) + 1
            continue
        start = pos
        while not data[pos : pos + 1].isspace():
            pos += 1
        fields.append(data[start:pos])
    pos += 1  # the single whitespace byte after maxval
    magic, width, height, maxval = fields[0], int(fields[1]), int(fields[2]), int(fields[3])
    if magic != b"P6" or maxval != 255:
        sys.exit(f"{path}: only 8 bit P6 PPM is supported (got {magic.decode()} maxval {maxval})")
    pixels = data[pos:]
    if len(pixels) < width * height * 3:
        sys.exit(f"{path}: truncated, {len(pixels)} bytes of pixels for {width}x{height}")
    return width, height, pixels


def chunk(kind, payload):
    body = kind + payload
    return struct.pack(">I", len(payload)) + body + struct.pack(">I", zlib.crc32(body))


def write_png(path, width, height, pixels):
    stride = width * 3
    # filter type 0 (none) in front of every scanline
    raw = b"".join(b"\x00" + pixels[y * stride : (y + 1) * stride] for y in range(height))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n")
        f.write(chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)))
        f.write(chunk(b"IDAT", zlib.compress(raw, 6)))
        f.write(chunk(b"IEND", b""))


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    width, height, pixels = read_ppm(sys.argv[1])
    write_png(sys.argv[2], width, height, pixels)


if __name__ == "__main__":
    main()
