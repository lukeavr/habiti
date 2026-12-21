"""Draws the app icons: a heat map whose darkest tiles form an "H" (design section 2.5, Figure 2).

There is one icon for each accent colour, each in a light, a dark and a tinted version (functional
spec 12.4). Teal is the main icon, and the others are alternate icons that the app switches to when
the accent colour changes. The shades match AppIconPreview in the app. Usage:
    python3 scripts/make_icons.py Habiti/Assets.xcassets
"""
import json
import pathlib
import sys

from PIL import Image, ImageDraw

SIZE = 1024
SCALE = 2  # Drawn larger and scaled down, for smooth corners.

# Light and dark versions of each colour.
COLOURS = {
    "Teal": ((0, 150, 136), (45, 200, 184)),
    "Blue": ((0, 122, 255), (10, 132, 255)),
    "Indigo": ((88, 86, 214), (94, 92, 230)),
    "Purple": ((175, 82, 222), (191, 90, 242)),
    "Pink": ((255, 45, 85), (255, 55, 95)),
    "Orange": ((255, 149, 0), (255, 159, 10)),
    "Green": ((52, 199, 89), (48, 209, 88)),
    "Graphite": ((110, 110, 115), (152, 152, 157)),
}
SHADES = [
    [0.20, 0.85, 0.25, 0.85, 0.15],
    [0.40, 1.00, 0.35, 1.00, 0.35],
    [0.25, 0.85, 1.00, 0.85, 0.25],
    [0.35, 1.00, 0.30, 1.00, 0.40],
    [0.15, 0.85, 0.20, 0.85, 0.20],
]


def tiles(colour):
    side = SIZE * SCALE
    image = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    gap = side * 0.03
    cell = (side * 0.72 - 4 * gap) / 5
    margin = side * 0.14
    for row, line in enumerate(SHADES):
        for column, shade in enumerate(line):
            x = margin + column * (cell + gap)
            y = margin + row * (cell + gap)
            draw.rounded_rectangle((x, y, x + cell, y + cell), radius=cell * 0.25, fill=(*colour, round(shade * 255)))
    return image.resize((SIZE, SIZE), Image.LANCZOS)


def light(colour):
    """Opaque: the colour at 8% over white behind the tiles."""
    background = tuple(round(255 - (255 - c) * 0.08) for c in colour)
    image = Image.new("RGBA", (SIZE, SIZE), (*background, 255))
    image.alpha_composite(tiles(colour))
    return image.convert("RGB")


def main(catalogue):
    for name, (day, night) in COLOURS.items():
        folder = pathlib.Path(catalogue) / ("AppIcon.appiconset" if name == "Teal" else f"AppIcon-{name}.appiconset")
        folder.mkdir(parents=True, exist_ok=True)
        light(day).save(folder / "Light.png")
        tiles(night).save(folder / "Dark.png")  # iOS draws its own dark background behind this.
        tiles((255, 255, 255)).convert("LA").save(folder / "Tinted.png")  # iOS adds the tint.

        def entry(filename, luminosity=None):
            result = {"filename": filename, "idiom": "universal", "platform": "ios", "size": "1024x1024"}
            if luminosity:
                result["appearances"] = [{"appearance": "luminosity", "value": luminosity}]
            return result

        contents = {
            "images": [entry("Light.png"), entry("Dark.png", "dark"), entry("Tinted.png", "tinted")],
            "info": {"author": "xcode", "version": 1},
        }
        (folder / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n")


if __name__ == "__main__":
    main(sys.argv[1])
