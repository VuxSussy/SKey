#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Draws the sample notification GIF: two thin rings that spread out from the notification.

    python3 scripts/make-notification-gif.py [--style tile] [--corner 0.5] [--scale 1.5] [--color F57940] [-o FILE]

SKey plays the GIF behind the language notification, on a panel padded by 70 pt on each side,
so the rings follow the notification's edge for the chosen style and corner size (Bo góc) at
any notification size. GIF has no partial transparency: the rings are drawn pixel for pixel
for a Retina screen at the given notification size (Kích thước thông báo) and fade by thinning
and dissolving instead of turning translucent.
Needs Pillow and NumPy.
"""
import argparse

import numpy as np
from PIL import Image, ImageDraw

STYLES = {"capsule": (182, 50, 25), "tile": (80, 72, 18), "banner": (202, 66, 13)}  # width, height, corner (pt)
PADDING = 70  # HUDStage.padding
SS = 4  # supersampling before the 1-bit cut
FRAME = 0.03  # seconds per frame
LOOP = 1.5  # seconds per loop
RINGS = [(0.0, 2.2), (0.3, 1.4)]  # start (s), starting line width (pt)
LIFE = 1.0  # seconds a ring takes to spread out
REACH = 46  # how far a ring spreads past the notification (pt)

# Ordered-dither thresholds: a fading ring loses pixels evenly instead of turning translucent.
BAYER = (np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]) + 0.5) / 16


def ease_out(t):
    return 1 - (1 - t) ** 3


def ring(size, px, badge, radius, outset, width):
    """Pixels covered by a rounded-rectangle outline around the notification; sizes in points."""
    w, h = size
    k = px * SS
    image = Image.new("L", (w * SS, h * SS), 0)
    edge = outset + width / 2  # PIL strokes inward from the box
    left, top = (w / px - badge[0]) / 2 - edge, (h / px - badge[1]) / 2 - edge
    box = (left * k, top * k, (left + badge[0] + 2 * edge) * k, (top + badge[1] + 2 * edge) * k)
    ImageDraw.Draw(image).rounded_rectangle(box, radius=(radius + edge) * k, outline=255, width=max(1, round(width * k)))
    return np.asarray(image.resize((w, h), Image.BOX)) >= 128


def frame(t, size, px, badge, radius, threshold):
    opaque = np.zeros((size[1], size[0]), dtype=bool)
    for start, width in RINGS:
        p = (t - start) / LIFE
        if not 0 <= p < 1:
            continue
        fade = 1 if p < 0.35 else ((1 - p) / 0.65) ** 1.2
        covered = ring(size, px, badge, radius, 1.5 + REACH * ease_out(p), width * (1 - 0.6 * p))
        opaque |= covered & (fade > threshold)
    return opaque


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--style", choices=STYLES, default="tile")
    parser.add_argument("--corner", type=float, default=0.5, help="Bo góc in SKey, 0 to 1.5")
    parser.add_argument("--scale", type=float, default=1.5, help="Kích thước thông báo in SKey, 0.65 to 1.75")
    parser.add_argument("--color", default="F57940", help="hex color of the rings")
    parser.add_argument("-o", "--output", default="resources/notification-ripple.gif")
    args = parser.parse_args()

    width, height, corner = STYLES[args.style]
    badge = (width, height)
    radius = min(corner * args.corner, height / 2)
    px = 2 * args.scale  # GIF pixels per point: Retina pixels at this notification size
    size = (round((width + 2 * PADDING) * px), round((height + 2 * PADDING) * px))
    tiles = (size[1] // 4 + 1, size[0] // 4 + 1)
    threshold = np.tile(BAYER, tiles)[: size[1], : size[0]]
    color = [int(args.color.lstrip("#")[i : i + 2], 16) for i in (0, 2, 4)]

    frames = []
    for index in range(round(LOOP / FRAME)):
        image = Image.fromarray(frame(index * FRAME, size, px, badge, radius, threshold).astype(np.uint8), "P")
        image.putpalette([0, 0, 0] + color)
        frames.append(image)
    frames[0].save(args.output, save_all=True, append_images=frames[1:], duration=round(FRAME * 1000),
                   loop=0, transparency=0, disposal=2)
    print(f"{args.output}: {size[0]}x{size[1]} px, {len(frames)} frames")


if __name__ == "__main__":
    main()
