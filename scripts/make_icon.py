"""Draws the app icon: the robot of the squad on a night-sky tile."""
import os
import sys
from PIL import Image, ImageDraw

ROBOT = [
    ".......AA.......",
    ".......OO.......",
    "..OOOOOOOOOOOO..",
    "..OBBBBBBBBBBO..",
    "..OBHHBBBBBBBO..",
    "..OBeeBBBBeeBO..",
    "..OBeeBBBBeeBO..",
    "..OBBBBBBBBBBO..",
    "..OBBmmmmmmBBO..",
    "..OOOOOOOOOOOO..",
    ".AOSBBBBBBBBSOA.",
    ".AOSBBAABBBBSOA.",
    "..OSSSSSSSSSSO..",
    "..OOOOOOOOOOOO..",
    "...LL......RR...",
    "...LL......RR...",
]
COLORS = {
    "O": (26, 21, 48), "B": (255, 201, 61), "S": (214, 150, 20), "H": (255, 238, 180),
    "A": (255, 107, 157), "m": (26, 21, 48), "L": (26, 21, 48), "R": (26, 21, 48),
}
STARS = [(0.16, 0.2, "A"), (0.82, 0.16, "M"), (0.86, 0.62, "A"), (0.13, 0.7, "M"), (0.72, 0.84, "W"), (0.3, 0.12, "W")]
STAR_COLORS = {"A": (255, 107, 157), "M": (79, 227, 200), "W": (244, 241, 255)}


def draw(size):
    scale = 4
    side = size * scale
    image = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    tile = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    pen = ImageDraw.Draw(tile)
    margin = int(side * 0.098)
    box = (margin, margin, side - margin, side - margin)
    for y in range(box[1], box[3]):
        t = (y - box[1]) / (box[3] - box[1])
        color = tuple(int(a + (b - a) * t) for a, b in zip((52, 36, 122), (13, 10, 28)))
        pen.line([(box[0], y), (box[2], y)], fill=color + (255,))
    mask = Image.new("L", (side, side), 0)
    ImageDraw.Draw(mask).rounded_rectangle(box, radius=int((box[2] - box[0]) * 0.225), fill=255)
    image.paste(tile, (0, 0), mask)

    pen = ImageDraw.Draw(image)
    inner = box[2] - box[0]
    star = max(scale, int(inner * 0.028))
    for x, y, key in STARS:
        left = box[0] + int(inner * x)
        top = box[1] + int(inner * y)
        pen.rectangle((left, top, left + star, top + star), fill=STAR_COLORS[key] + (230,))

    pixel = int(inner * 0.72) // 16
    left = box[0] + (inner - pixel * 16) // 2
    top = box[1] + (inner - pixel * 16) // 2 + pixel // 2
    for row, line in enumerate(ROBOT):
        for column, cell in enumerate(line):
            if cell == ".":
                continue
            if cell == "e":
                inner_side = column in (5, 10)
                color = (26, 21, 48) if inner_side else (255, 255, 255)
            else:
                color = COLORS[cell]
            pen.rectangle(
                (left + column * pixel, top + row * pixel, left + (column + 1) * pixel - 1, top + (row + 1) * pixel - 1),
                fill=color + (255,),
            )
    return image.resize((size, size), Image.LANCZOS)


def main(folder):
    os.makedirs(folder, exist_ok=True)
    entries = []
    for points in (16, 32, 128, 256, 512):
        for factor in (1, 2):
            name = f"icon_{points}x{points}{'@2x' if factor == 2 else ''}.png"
            draw(points * factor).save(os.path.join(folder, name))
            entries.append(
                f'    {{ "idiom" : "mac", "scale" : "{factor}x", "size" : "{points}x{points}", "filename" : "{name}" }}'
            )
    with open(os.path.join(folder, "Contents.json"), "w") as handle:
        handle.write('{\n  "images" : [\n' + ",\n".join(entries) + '\n  ],\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n')


if __name__ == "__main__":
    main(sys.argv[1])
