#!/usr/bin/env python3
from __future__ import annotations

import shutil
import subprocess
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont


ROOT = Path.cwd()
RESOURCES = ROOT / "Resources"
ICONSET = RESOURCES / "AppIcon.iconset"
ICNS = RESOURCES / "AppIcon.icns"
PNG = RESOURCES / "AppIcon.png"
TIFF = RESOURCES / "AppIcon.tiff"


def scale(value: float, pixels: int) -> int:
    return round(value * pixels / 1024)


def load_font(size: int) -> ImageFont.FreeTypeFont:
    candidates = [
        "/System/Library/Fonts/PingFang.ttc",
        "/System/Library/Fonts/STHeiti Light.ttc",
        "/System/Library/Fonts/Supplemental/Arial Unicode.ttf",
        "/System/Library/Fonts/Supplemental/Arial Unicode MS.ttf",
    ]

    for candidate in candidates:
        path = Path(candidate)
        if path.exists():
            return ImageFont.truetype(str(path), size=size, index=0)

    return ImageFont.load_default()


def vertical_gradient(size: int) -> Image.Image:
    top = (14, 142, 210, 255)
    bottom = (24, 199, 158, 255)
    image = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    pixels = image.load()
    for y in range(size):
        ratio = y / max(size - 1, 1)
        color = tuple(round(top[channel] * (1 - ratio) + bottom[channel] * ratio) for channel in range(4))
        for x in range(size):
            pixels[x, y] = color
    return image


def rounded_mask(size: int, radius: int) -> Image.Image:
    mask = Image.new("L", (size, size), 0)
    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle((0, 0, size, size), radius=radius, fill=255)
    return mask


def draw_icon(pixels: int) -> Image.Image:
    image = Image.new("RGBA", (pixels, pixels), (0, 0, 0, 0))

    background_size = pixels - scale(128, pixels)
    background = vertical_gradient(background_size)
    background_mask = rounded_mask(background_size, scale(220, pixels))
    image.paste(background, (scale(64, pixels), scale(64, pixels)), background_mask)

    card_box = (
        scale(210, pixels),
        scale(220, pixels),
        scale(730, pixels),
        scale(780, pixels),
    )
    shadow = Image.new("RGBA", (pixels, pixels), (0, 0, 0, 0))
    shadow_draw = ImageDraw.Draw(shadow)
    shadow_draw.rounded_rectangle(
        (
            card_box[0],
            card_box[1] + scale(20, pixels),
            card_box[2],
            card_box[3] + scale(20, pixels),
        ),
        radius=scale(92, pixels),
        fill=(0, 0, 0, 58),
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(scale(26, pixels)))
    image.alpha_composite(shadow)

    draw = ImageDraw.Draw(image)
    draw.rounded_rectangle(card_box, radius=scale(92, pixels), fill=(255, 255, 255, 245))

    font = load_font(scale(390, pixels))
    text = "词"
    text_box = draw.textbbox((0, 0), text, font=font)
    text_width = text_box[2] - text_box[0]
    text_height = text_box[3] - text_box[1]
    text_x = card_box[0] + (card_box[2] - card_box[0] - text_width) / 2 - text_box[0]
    text_y = card_box[1] + scale(86, pixels) + (scale(390, pixels) - text_height) / 2 - text_box[1]
    draw.text((text_x, text_y), text, font=font, fill=(13, 46, 64, 255))

    bolt = [
        (scale(650, pixels), scale(204, pixels)),
        (scale(560, pixels), scale(499, pixels)),
        (scale(665, pixels), scale(489, pixels)),
        (scale(610, pixels), scale(779, pixels)),
        (scale(820, pixels), scale(414, pixels)),
        (scale(700, pixels), scale(429, pixels)),
    ]

    bolt_shadow = Image.new("RGBA", (pixels, pixels), (0, 0, 0, 0))
    shadow_draw = ImageDraw.Draw(bolt_shadow)
    shadow_draw.polygon([(x, y + scale(10, pixels)) for x, y in bolt], fill=(0, 0, 0, 58))
    bolt_shadow = bolt_shadow.filter(ImageFilter.GaussianBlur(scale(12, pixels)))
    image.alpha_composite(bolt_shadow)

    draw = ImageDraw.Draw(image)
    draw.polygon(bolt, fill=(255, 210, 40, 255))
    draw.line(bolt + [bolt[0]], fill=(238, 132, 24, 255), width=max(scale(16, pixels), 1), joint="curve")

    return image


def main() -> None:
    if ICONSET.exists():
        shutil.rmtree(ICONSET)
    if ICNS.exists():
        ICNS.unlink()
    if TIFF.exists():
        TIFF.unlink()

    icon = draw_icon(1024)
    icon.save(PNG)
    icon.save(TIFF)
    subprocess.run(["/usr/bin/tiff2icns", str(TIFF), str(ICNS)], check=True)
    TIFF.unlink()
    print(f"Generated {ICNS}")


if __name__ == "__main__":
    main()
