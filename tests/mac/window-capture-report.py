#!/usr/bin/env python3
"""Describe a window capture in the log without publishing the image.

Prints the pixel size and a coarse luminance map, so a CI run leaves evidence that the window
really rendered (chat column, reader page) even when the PNG itself stays on the runner.
Usage: python3 tests/mac/window-capture-report.py PATH.png [columns]
"""
import subprocess
import sys
import tempfile
from pathlib import Path

RAMP = " .:-=+*#%@"


def bmp_pixels(path):
    raw = path.read_bytes()
    if raw[:2] != b"BM":
        raise SystemExit(f"{path}: not a BMP")
    offset = int.from_bytes(raw[10:14], "little")
    width = int.from_bytes(raw[18:22], "little", signed=True)
    height = int.from_bytes(raw[22:26], "little", signed=True)
    bpp = int.from_bytes(raw[28:30], "little")
    compression = int.from_bytes(raw[30:34], "little")
    if compression not in (0, 3) or bpp not in (24, 32):
        raise SystemExit(f"unsupported BMP: bpp={bpp} compression={compression}")
    top_down = height < 0
    height = abs(height)
    stride = ((width * bpp + 31) // 32) * 4
    step = bpp // 8

    def pixel(x, y):
        row = y if top_down else height - 1 - y
        i = offset + row * stride + x * step
        b, g, r = raw[i], raw[i + 1], raw[i + 2]
        return (r * 299 + g * 587 + b * 114) // 1000

    return width, height, pixel


def main():
    path = Path(sys.argv[1])
    cols = int(sys.argv[2]) if len(sys.argv) > 2 else 60
    size = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", str(path)],
                          capture_output=True, text=True)
    print("capture:", path.name, "bytes:", path.stat().st_size)
    for line in size.stdout.strip().splitlines():
        if "pixel" in line:
            print(line.strip())
    with tempfile.TemporaryDirectory() as tmp:
        bmp = Path(tmp) / "capture.bmp"
        conv = subprocess.run(["sips", "-s", "format", "bmp", str(path), "--out", str(bmp)],
                              capture_output=True, text=True)
        if conv.returncode != 0 or not bmp.exists():
            raise SystemExit("could not convert the capture to BMP: " + conv.stderr.strip())
        width, height, pixel = bmp_pixels(bmp)
    rows = max(1, round(cols * height / max(width, 1) / 2.1))
    print(f"map {cols}x{rows} of {width}x{height} (dark=@ light=space)")
    for ry in range(rows):
        line = []
        for rx in range(cols):
            x0, x1 = rx * width // cols, max(rx * width // cols + 1, (rx + 1) * width // cols)
            y0, y1 = ry * height // rows, max(ry * height // rows + 1, (ry + 1) * height // rows)
            total = count = 0
            for y in range(y0, y1, max(1, (y1 - y0) // 4)):
                for x in range(x0, x1, max(1, (x1 - x0) // 4)):
                    total += pixel(x, y)
                    count += 1
            level = total // max(count, 1)
            line.append(RAMP[min(len(RAMP) - 1, level * len(RAMP) // 256)])
        print("|" + "".join(line) + "|")


if __name__ == "__main__":
    main()
