#!/usr/bin/env python3
"""Bakes the smoke and steam sprites in art/fx/ (all procedural, nothing licensed).

  smoke_puff.webp   one billow, 256 px: battle smoke, dust, exhaust
  steam_wisps.webp  2 x 2 sheet of drawn-out wisps, 512 px: steam and vapour

Both are white with the shape in alpha and a little self-shading in the colour,
so the particle's own colour still applies. No sprite has a round outline.

  python3 tools/textures/bake_smoke.py
"""
import os

import numpy as np
from PIL import Image
from scipy import ndimage as ndi

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "art", "fx")


def fbm(rng, n, cells, octaves=5, gain=0.5, stretch=1.0):
    out = np.zeros((n, n))
    amp = 1.0
    for _ in range(octaves):
        cy, cx = max(2, int(cells / stretch)), int(cells)
        g = rng.random((cy + 3, cx + 3))
        yy, xx = np.mgrid[0:n, 0:n] / n
        out += amp * ndi.map_coordinates(g, [yy * cy + 1, xx * cx + 1], order=3)
        amp *= gain
        cells *= 2
    lo, hi = np.percentile(out, [2, 98])
    return np.clip((out - lo) / (hi - lo), 0, 1)


def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def sprite(seed, n, wispy):
    rng = np.random.default_rng(seed)
    yy, xx = np.mgrid[0:n, 0:n] / n * 2 - 1
    # Fold the noise through itself so it curls instead of blotching.
    wx = fbm(rng, n, 3, 4) - 0.5
    wy = fbm(rng, n, 3, 4) - 0.5
    d = fbm(rng, n, 5, 6, 0.55, 1.7 if wispy else 1.0)
    k = n * (0.30 if wispy else 0.16)
    iy, ix = np.mgrid[0:n, 0:n].astype(float)
    d = ndi.map_coordinates(d, [iy + wy * k, ix + wx * k], order=1, mode="reflect")
    if wispy:
        # Three strands that weave about the middle and thin out upward.
        body = np.zeros((n, n))
        for i in range(3):
            ph = rng.random() * 6.28
            c = (i - 1) * 0.24 + 0.17 * np.sin(yy * (2.1 + rng.random()) + ph) + wx * 0.45
            w = (0.13 + 0.12 * rng.random()) * (1.15 - 0.45 * yy)
            body += np.exp(-((xx - c) / w) ** 2) * (0.6 + 0.4 * rng.random())
        body = np.clip(body, 0, 1) * ss(1.0, 0.35, np.abs(yy)) * ss(0.98, 0.5, np.abs(xx))
        a = body * (0.25 + 0.95 * d ** 1.4)
    else:
        # A clump of lobes; noise eats into the rim.
        body = np.zeros((n, n))
        for i in range(9):
            r = 0.42 * np.sqrt(rng.random())
            t = i * 2.4 + rng.random()
            s = 0.36 + 0.18 * rng.random()
            body = np.maximum(body, np.exp(-(((xx - r * np.cos(t)) ** 2 + (yy - r * np.sin(t)) ** 2) / s ** 2)))
        edge = ss(0.99, 0.55, np.hypot(xx, yy))
        a = ss(0.08, 0.98, body * edge * (0.28 + 0.95 * d))
    a = ndi.gaussian_filter(a, n / 256 * 0.8)
    a[[0, -1], :] = 0
    a[:, [0, -1]] = 0
    light = a - np.roll(ndi.gaussian_filter(a, n / 40), (-n // 26, n // 40), (0, 1))
    shade = np.clip(0.86 + 0.45 * light + 0.16 * (d - 0.5), 0.62, 1.0)
    return a, shade


def save(name, a, shade):
    g = (shade * 255).astype(np.uint8)
    im = Image.fromarray(np.dstack([g, g, g, (np.clip(a, 0, 1) * 255).astype(np.uint8)]), "RGBA")
    im.save(os.path.join(OUT, name), quality=90, method=5, exact=True, alpha_quality=90)
    return im


def main():
    os.makedirs(OUT, exist_ok=True)
    p = save("smoke_puff.webp", *sprite(3, 256, False))
    parts = [sprite(20 + i, 256, True) for i in range(4)]
    sheet = [np.block([[parts[0][j], parts[1][j]], [parts[2][j], parts[3][j]]]) for j in range(2)]
    w = save("steam_wisps.webp", *sheet)
    return p, w


if __name__ == "__main__":
    main()
