#!/usr/bin/env python3
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
"""Draws resources/AppIcon.icns, AppIcon.png and Logo.png from logo.png.

The icon is the moon emblem without the word mark, on a macOS-style rounded
square. Needs Pillow and NumPy; run it again only when logo.png changes.
"""
from pathlib import Path

import numpy
from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
SIZE = 1024
PLATE = 824  # Apple's icon grid: an 824 pt plate on a 1024 pt canvas
RADIUS = 185
EMBLEM = (351, 150, 1211, 612)  # the moon, ring and star in logo.png

logo = Image.open(ROOT / "logo.png").convert("RGB")
emblem = logo.crop(EMBLEM)
scale = PLATE * 0.98 / emblem.width
emblem = emblem.resize((round(emblem.width * scale), round(emblem.height * scale)), Image.LANCZOS)

# Night-sky background: dark blue that fades to near black at the edges.
glow = Image.new("L", (PLATE, PLATE), 0)
ImageDraw.Draw(glow).ellipse((PLATE * 0.1, PLATE * 0.1, PLATE * 0.9, PLATE * 0.9), fill=255)
glow = glow.filter(ImageFilter.GaussianBlur(PLATE * 0.16))
plate = Image.composite(
    Image.new("RGB", (PLATE, PLATE), (20, 28, 66)), Image.new("RGB", (PLATE, PLATE), (4, 6, 18)), glow
)

# "Lighter" keeps the bright emblem and lets the background show through.
layer = Image.new("RGB", (PLATE, PLATE), 0)
layer.paste(emblem, ((PLATE - emblem.width) // 2, (PLATE - emblem.height) // 2))
plate = ImageChops.lighter(plate, layer)

mask = Image.new("L", (PLATE * 4, PLATE * 4), 0)
ImageDraw.Draw(mask).rounded_rectangle((0, 0, PLATE * 4 - 1, PLATE * 4 - 1), RADIUS * 4, fill=255)
mask = mask.resize((PLATE, PLATE), Image.LANCZOS)

icon = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
icon.paste(plate, ((SIZE - PLATE) // 2,) * 2, mask)

icon.save(ROOT / "resources/AppIcon.png")
icon.save(ROOT / "resources/AppIcon.icns")
icon.resize((256, 256), Image.LANCZOS).save(ROOT / "docs/images/icon.png")

# The logo without its sky, which NightSky.swift draws behind it: each point is
# as transparent as it can be and still gives the same color in front of it.
# Towards the edges the stars and clouds fade away.
SKY = numpy.array((0, 1, 7))
points = numpy.asarray(logo).astype(float)
height, width, _ = points.shape
uneven = SKY + (0, 1, 3)
opacity = ((points - uneven) / (255 - uneven)).max(2).clip(0, 1)
colors = (SKY + (points - SKY) / numpy.maximum(opacity, 1e-6)[..., None]).clip(0, 255) * (opacity > 0)[..., None]


def fade(size: int, over: int) -> numpy.ndarray:
    place = numpy.arange(size)
    part = (numpy.minimum(place, size - 1 - place) / over).clip(0, 1)
    return part * part * (3 - 2 * part)


opacity *= fade(height, 170)[:, None] * fade(width, 260)[None, :]
layers = numpy.dstack([colors, opacity * 255]).round().astype("uint8")
Image.fromarray(layers, "RGBA").resize((1200, 800), Image.LANCZOS).save(ROOT / "resources/Logo.png", optimize=True)
