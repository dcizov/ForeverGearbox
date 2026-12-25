#!/usr/bin/env python3
"""Writes DoT Kill Prediction's two textures (white, tinted in game):

Textures/DotStripes.tga: diagonal stripes. A 16 x 16 tile of two stripes, each 3 pixels and a gap of 5, that
repeats without a seam both ways.
Textures/DotShape.tga: the mask that cuts them to a nameplate's health bar, whose own texture has cut
corners and a rim that darkens over five pixels. Stretched over the bar as that texture is.

Run from the addon's folder; needs nothing installed. The game reads a new texture file only after a full
restart.
"""
import struct

TILE = 16
PERIOD, STRIPE = 8, 3  # pixels along a row; PERIOD has to divide TILE
SAMPLES = 8  # per axis and pixel: smooth edges
SHAPE = (256, 32)
BAR = (248, 20)  # the health bar texture's own pixels, which the rim is measured in
CORNER = 5
RIM = (0, 0.23, 0.49, 0.71, 0.87, 0.97, 1)  # how much shows this many pixels from the edge


def stripe(x, y):
    """How much of pixel x, y the stripe covers, 0 to 1. Stripes rise to the right."""
    inside = 0
    for i in range(SAMPLES):
        for j in range(SAMPLES):
            along = (x + (i + 0.5) / SAMPLES + y + (j + 0.5) / SAMPLES) % PERIOD
            inside += along < STRIPE
    return inside / SAMPLES ** 2


def shape(x, y):
    """How much shows at pixel x, y: by its distance from the edge of a bar with round corners."""
    across = min(x + 0.5, SHAPE[0] - x - 0.5) * BAR[0] / SHAPE[0]
    down = min(y + 0.5, SHAPE[1] - y - 0.5) * BAR[1] / SHAPE[1]
    if across < CORNER and down < CORNER:
        edge = CORNER - ((CORNER - across) ** 2 + (CORNER - down) ** 2) ** 0.5
    else:
        edge = min(across, down)
    edge = max(0, min(edge, len(RIM) - 1))
    step = min(int(edge), len(RIM) - 2)
    return RIM[step] + (RIM[step + 1] - RIM[step]) * (edge - step)


def write(name, width, height, alpha):
    """An uncompressed 32 bit TGA, 8 alpha bits, rows from the top."""
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, width, height, 32, 0x28)
    pixels = b"".join(bytes((255, 255, 255, round(255 * alpha(x, y)))) for y in range(height) for x in range(width))
    with open(f"Textures/{name}.tga", "wb") as out:
        out.write(header + pixels)


write("DotStripes", TILE, TILE, stripe)
write("DotShape", *SHAPE, shape)
