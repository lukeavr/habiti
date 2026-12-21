"""Draws a placeholder app icon: a teal heat-map "H" on a 5 x 5 grid.

The real icon set (eight accent colours, light, dark and tinted) is made by a fuller script in a
later milestone (functional spec 12.4). Usage:
    python3 scripts/placeholder_icon.py Habiti/Assets.xcassets/AppIcon.appiconset/AppIcon.png
"""
import sys

from PIL import Image, ImageDraw

SIZE = 1024
BACKGROUND = (0, 150, 136)
CELL_ON = (255, 255, 255)
CELL_OFF = (38, 178, 164)
H = [
    "X...X",
    "X...X",
    "XXXXX",
    "X...X",
    "X...X",
]


def main(path: str) -> None:
    image = Image.new("RGB", (SIZE, SIZE), BACKGROUND)
    draw = ImageDraw.Draw(image)
    margin, gap = 192, 24
    cell = (SIZE - 2 * margin - 4 * gap) // 5
    for row, line in enumerate(H):
        for col, mark in enumerate(line):
            x = margin + col * (cell + gap)
            y = margin + row * (cell + gap)
            colour = CELL_ON if mark == "X" else CELL_OFF
            draw.rounded_rectangle((x, y, x + cell, y + cell), radius=cell // 4, fill=colour)
    image.save(path)


if __name__ == "__main__":
    main(sys.argv[1])
