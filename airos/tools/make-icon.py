#!/usr/bin/env python3
"""Moonlight's application icon for air/OS, in HVIF: app/res/moonlight.svg
(a grey disc, a white ring, an eight-pointed grey star) on the 64 x 64 icon
canvas, with a little shading on the disc in the manner of air/OS's icons.

    python3 airos/tools/make-icon.py airos/resources/moonlight.hvif [preview.png]

hvif.py is the workspace's HVIF writer (from apps/airpins). Pillow is needed
for the preview only.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import hvif  # noqa: E402

# moonlight.svg's 256-unit canvas onto the icon's, with a margin
MARGIN = 1.5
SCALE = (64.0 - 2 * MARGIN) / 256.0
KAPPA = 0.5522847498

STAR = [(137.66, 132), (224, 132), (224, 124), (137.66, 124), (198.71, 62.95),
        (193.05, 57.29), (132, 118.34), (132, 32), (124, 32), (124, 118.34),
        (62.95, 57.29), (57.29, 62.95), (118.34, 124), (32, 124), (32, 132),
        (118.34, 132), (57.29, 193.05), (62.95, 198.71), (124, 137.66),
        (124, 224), (132, 224), (132, 137.66), (193.05, 198.71),
        (198.71, 193.05)]


def p(x, y):
    return (MARGIN + x * SCALE, MARGIN + y * SCALE)


def circle(cx, cy, r):
    """A closed path of four cubic arcs, in svg units."""
    k = r * KAPPA
    points = []
    for ax, ay, ix, iy, ox, oy in (
            (cx + r, cy, cx + r, cy - k, cx + r, cy + k),
            (cx, cy + r, cx + k, cy + r, cx - k, cy + r),
            (cx - r, cy, cx - r, cy + k, cx - r, cy - k),
            (cx, cy - r, cx - k, cy - r, cx + k, cy - r)):
        points.append((p(ax, ay), p(ix, iy), p(ox, oy)))
    return {'closed': True, 'points': points}


def build():
    grey_top, grey, grey_bottom = (112, 119, 128, 255), (86, 92, 100, 255), (62, 67, 74, 255)
    styles = [
        # the disc, lit from above
        hvif.linear_gradient(p(128, 0), p(128, 256),
                             [(0.0, grey_top), (0.5, grey), (1.0, grey_bottom)]),
        # the ring: white, a touch of shade at the bottom
        hvif.linear_gradient(p(128, 32), p(128, 224),
                             [(0.0, (255, 255, 255, 255)), (1.0, (232, 234, 237, 255))]),
        {'color': grey},
        # a thin dark rim on the disc, at large sizes
        {'color': (40, 44, 50, 255)},
    ]
    paths = [
        circle(128, 128, 128),
        circle(128, 128, 96),
        {'closed': True, 'points': [p(x, y) for x, y in STAR]},
    ]
    shapes = [
        {'style': 0, 'paths': [0]},
        {'style': 3, 'paths': [0], 'lod': (0.75, 4.0),
         'transformers': [{'type': 'stroke', 'width': 0.6, 'join': 1, 'cap': 0, 'miter': 4}]},
        {'style': 1, 'paths': [1]},
        {'style': 2, 'paths': [2]},
    ]
    return {'styles': styles, 'paths': paths, 'shapes': shapes}


if __name__ == '__main__':
    out = sys.argv[1] if len(sys.argv) > 1 else 'moonlight.hvif'
    icon = build()
    data = hvif.encode(icon)
    hvif.decode(data)
    with open(out, 'wb') as f:
        f.write(data)
    print('%s: %d bytes' % (out, len(data)))
    if len(sys.argv) > 2:
        from PIL import Image
        sizes = [16, 32, 64, 128]
        sheet = Image.new('RGBA', (sum(sizes) + 10 * len(sizes), 128), (216, 216, 216, 255))
        x = 0
        for size in sizes:
            scale = size / 64.0
            visible = dict(icon)
            visible['shapes'] = [s for s in icon['shapes']
                                 if s.get('lod', (0, 4))[0] <= scale]
            image = hvif.preview(visible, size)
            sheet.paste(image, (x, 128 - size), image)
            x += size + 10
        sheet.save(sys.argv[2])
