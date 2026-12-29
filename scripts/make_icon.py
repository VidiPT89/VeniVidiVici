"""Builds every size of the app icon and logo from docs/VeniVidiVici_icon.jpeg.

Usage: python3 scripts/make_icon.py
Writes the app icon set, the in-app logo and docs/icon.png.
"""
import os
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = os.path.join(ROOT, "docs", "VeniVidiVici_icon.jpeg")
ASSETS = os.path.join(ROOT, "VeniVidiVici", "Assets.xcassets")
# The middle of the artwork (the V and the three robots), for sizes too small to show the whole crest.
CLOSE_UP = (0.20, 0.20, 0.80, 0.80)


def rounded(image, radius_share):
    """The image with rounded corners."""
    side = image.size[0]
    scale = 4
    mask = Image.new("L", (side * scale, side * scale), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, side * scale - 1, side * scale - 1), radius=int(side * scale * radius_share), fill=255
    )
    result = image.convert("RGBA")
    result.putalpha(mask.resize((side, side), Image.LANCZOS))
    return result


def tile(source, size):
    """A Mac icon: the artwork on a rounded tile with the usual margin around it."""
    art = source
    if size <= 64:
        width, height = source.size
        art = source.crop(tuple(int(share * (width if index % 2 == 0 else height)) for index, share in enumerate(CLOSE_UP)))
    inner = max(1, round(size * 824 / 1024))
    piece = rounded(art.resize((inner, inner), Image.LANCZOS), 0.225)
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    offset = (size - inner) // 2
    canvas.paste(piece, (offset, offset), piece)
    return canvas


def write_set(folder, entries):
    with open(os.path.join(folder, "Contents.json"), "w") as handle:
        handle.write('{\n  "images" : [\n' + ",\n".join(entries) + '\n  ],\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n')


def main():
    source = Image.open(SOURCE).convert("RGB")

    icons = os.path.join(ASSETS, "AppIcon.appiconset")
    os.makedirs(icons, exist_ok=True)
    entries = []
    for points in (16, 32, 128, 256, 512):
        for factor in (1, 2):
            name = f"icon_{points}x{points}{'@2x' if factor == 2 else ''}.png"
            tile(source, points * factor).save(os.path.join(icons, name))
            entries.append(
                f'    {{ "idiom" : "mac", "scale" : "{factor}x", "size" : "{points}x{points}", "filename" : "{name}" }}'
            )
    write_set(icons, entries)

    logo = os.path.join(ASSETS, "Logo.imageset")
    os.makedirs(logo, exist_ok=True)
    entries = []
    for factor in (1, 2):
        name = f"logo@{factor}x.png"
        side = 320 * factor
        rounded(source.resize((side, side), Image.LANCZOS), 0.18).save(os.path.join(logo, name))
        entries.append(f'    {{ "idiom" : "universal", "scale" : "{factor}x", "filename" : "{name}" }}')
    write_set(logo, entries)

    rounded(source.resize((512, 512), Image.LANCZOS), 0.18).save(os.path.join(ROOT, "docs", "icon.png"))


if __name__ == "__main__":
    main()
