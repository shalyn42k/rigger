"""Made-up rigs for run 4 of tests/qml_load.sh: their palette JSONs and
wallpapers in the folder given, their `rigger scan` lines on stdout."""

import json
import struct
import sys
import zlib
from pathlib import Path

out = Path(sys.argv[1])


def png(name, *colours):
    """Vertical stripes of the colours, 64x64."""
    def chunk(kind, body):
        return (struct.pack(">I", len(body)) + kind + body
                + struct.pack(">I", zlib.crc32(kind + body)))
    row = b"\0" + b"".join(bytes(colours[x * len(colours) // 64]) for x in range(64))
    path = out / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(b"\x89PNG\r\n\x1a\n"
                     + chunk(b"IHDR", struct.pack(">IIBBBBB", 64, 64, 8, 2, 0, 0, 0))
                     + chunk(b"IDAT", zlib.compress(row * 64))
                     + chunk(b"IEND", b""))
    return str(path)


def text(name, body):
    path = out / name
    path.write_text(body if isinstance(body, str) else json.dumps(body))
    return str(path)


grey = png("grey.png", (40, 40, 40), (128, 128, 128), (200, 200, 200))
red = png("red.png", (200, 30, 30), (60, 60, 60))
blue = png("dir with space/#1 100% обои.png", (20, 40, 200), (50, 50, 50))

keys = ["surface", "surfaceContainer", "surfaceContainerLow", "onSurface",
        "onSurfaceVariant", "primary", "secondaryContainer",
        "onSecondaryContainer", "outline", "outlineVariant", "errorContainer",
        "onErrorContainer"]
# What is drawn on the surfaces is light, or it would be made so.
drawn = ("onSurface", "onSurfaceVariant", "primary", "onSecondaryContainer",
         "text", "subtext0", "blue", "subtext1")
full = {k: "%06x" % (0x102030 + i * 0x050505 + (k in drawn) * 0x909090) for i, k in enumerate(keys)}

catppuccin = ["base", "surface0", "mantle", "text", "subtext0", "blue", "surface1",
              "subtext1", "overlay0", "surface2", "red", "maroon"]
mocha = {k: "#%06x" % (0x203040 + i * 0x070707 + (k in drawn) * 0x808080) for i, k in enumerate(catppuccin)}

# name, wallpaper, role, palette, style
rigs = [
    ("json-full", red, "", text("full.json", full), "grid"),
    ("json-part", "", "work", text("part.json", {"colours": {
        "primary": "#e0a040", "surface": "181008", "onSurface": "#f0e0d0",
        "surfaceContainer": "red", "surfaceContainerLow": "#12345",
        "outline": 123456, "outlineVariant": "12345g",
        "onSurfaceVariant": None}}), "serpentine"),
    ("json-cat", "", "work", text("cat.json", {"colors": mocha}), ""),
    ("json-broken", grey, "", text("broken.json", "{not json"), ""),
    ("json-unknown", red, "", text("unknown.json", {"primary": "#00ff00"}), ""),
    ("json-null", red, "", text("null.json", "null"), ""),
    ("json-big", "", "", text("big.json", json.dumps(full) [:-1]
                              + ', "pad": "' + "x" * 300000 + '"}'), ""),
    ("json-gone", blue, "", str(out / "nothing.json"), ""),
    ("grey", grey, "", "", ""),
    ("red", red, "", "", ""),
    ("odd-path", blue, "third", "", "drift"),
    ("not-a-picture", text("words.png", "not a picture"), "", "", ""),
    ("bare", "", "", "", ""),
]
for name, wallpaper, role, palette, style in rigs:
    print("\t".join([name, "lua", wallpaper, role, "", "", palette, style, "1:2:3" if wallpaper else ""]))
