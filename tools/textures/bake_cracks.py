#!/usr/bin/env python3
"""Bakes broken-slab decals (art/surfaces/crack_a.webp, crack_b.webp): the
only places plants may grow on concrete and tarmac.

RGB is the soil and broken edge, A is where the slab is open. Prints the
points along the cracks that scripts/visual/yard_grass.gd grows its tufts from.

  python3 tools/textures/bake_cracks.py
"""
import os

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage as ndi

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "art", "surfaces")
N = 512


def noise(rng, cells, octaves=5):
    out = np.zeros((N, N))
    amp = 1.0
    yy, xx = np.mgrid[0:N, 0:N] / N
    for _ in range(octaves):
        g = rng.random((cells + 3, cells + 3))
        out += amp * ndi.map_coordinates(g, [yy * cells + 1, xx * cells + 1], order=3)
        amp *= 0.55
        cells *= 2
    lo, hi = np.percentile(out, [1, 99])
    return np.clip((out - lo) / (hi - lo), 0, 1)


def walk(rng, p, a, length, wander):
    """A break runs straight, then kinks; its heading hardly drifts."""
    pts = [p]
    gone = 0.0
    while gone < length:
        step = rng.uniform(0.018, 0.055)
        gone += step
        t = a + rng.normal(0, wander)
        p = p + step * np.array([np.cos(t), np.sin(t)])
        if np.abs(p).max() > 0.47:
            break
        pts.append(p)
    return pts, a


def sprite(seed, hole):
    rng = np.random.default_rng(seed)
    lines = []
    mid = rng.uniform(-0.06, 0.06, 2)
    a0 = rng.random() * np.pi
    for i in range(4 if hole else 3):
        a = a0 + i * (1.57 if hole else 2.6) + rng.normal(0, 0.25)
        pts, end = walk(rng, mid, a, rng.uniform(0.42, 0.62), 0.62)
        lines.append((pts, 0.0052))
        for turn in (-1, 1):
            if len(pts) > 6 and rng.random() < 0.8:
                k = rng.integers(2, len(pts) - 2)
                side, _ = walk(rng, pts[k], end + turn * rng.uniform(0.6, 1.2), rng.uniform(0.10, 0.28), 0.6)
                lines.append((side, 0.0026))
    big = 2
    dist = np.full((N, N), 9.0)
    for pts, w in lines:
        im = Image.new("L", (N * big, N * big), 255)
        ImageDraw.Draw(im).line([tuple((np.array(p) + 0.5) * N * big) for p in pts], fill=0, width=2)
        d = ndi.distance_transform_edt(np.asarray(im)) / (N * big)
        d = d[::big, ::big]
        # Taper along the crack: thinner toward its far end.
        yy, xx = np.mgrid[0:N, 0:N] / N - 0.5
        far = np.hypot(xx - mid[0], yy - mid[1])
        dist = np.minimum(dist, d - w * np.clip(1.15 - far * 1.7, 0.18, 1.0))
    n1, n2, n3 = noise(rng, 34), noise(rng, 9), noise(rng, 60, 3)
    if hole:
        yy, xx = np.mgrid[0:N, 0:N] / N - 0.5
        # A slab corner broke out: a straight-sided gap, not a round one.
        t = np.sort(rng.uniform(0, 2 * np.pi, 7))
        r = rng.uniform(0.09, 0.17, 7)
        poly = [((mid[0] + q * np.cos(w) + 0.5) * N * big, (mid[1] + q * np.sin(w) + 0.5) * N * big) for w, q in zip(t, r)]
        im = Image.new("L", (N * big, N * big), 0)
        ImageDraw.Draw(im).polygon(poly, fill=255)
        im = np.asarray(im) > 0
        d = (ndi.distance_transform_edt(~im) - ndi.distance_transform_edt(im)) / (N * big)
        dist = np.minimum(dist, d[::big, ::big])
    dist = dist + (n1 - 0.5) * 0.009
    open_ = np.clip(0.5 - dist * N / 2.2, 0, 1)
    chip = np.clip(1 - np.abs(dist - 0.005) / 0.004, 0, 1) * np.clip((n2 - 0.45) * 6, 0, 1)
    soil = np.array([0.20, 0.15, 0.10]) * (0.55 + 0.75 * n3[..., None]) * (0.8 + 0.4 * n1[..., None])
    deep = np.clip(1 + dist / 0.014, 0, 1)[..., None]      # shadow under the slab's lip
    soil = soil * (1 - 0.72 * deep)
    lip = np.array([0.60, 0.585, 0.55]) * (0.75 + 0.35 * n3[..., None])
    col = soil * open_[..., None] + lip * (1 - open_[..., None])
    a = np.maximum(open_, chip * 0.5)
    im = np.dstack([np.clip(col, 0, 1) ** (1 / 2.2), a])
    spots = []
    for pts, w in lines:
        for p in pts[1::2]:
            if np.hypot(*(p - mid)) < 0.36:
                spots.append((round(float(p[0]), 3), round(float(p[1]), 3)))
    if hole:
        for i in range(7):
            t, r = rng.random() * 6.28, 0.09 * np.sqrt(rng.random())
            spots.append((round(float(mid[0] + r * np.cos(t)), 3), round(float(mid[1] + r * np.sin(t)), 3)))
    return im, spots


def main():
    for name, seed, hole in (("crack_a", 11, True), ("crack_b", 29, False)):
        im, spots = sprite(seed, hole)
        Image.fromarray((im * 255 + 0.5).astype(np.uint8), "RGBA").save(
            os.path.join(OUT, name + ".webp"), quality=92, method=5, exact=True, alpha_quality=95)
        print('\t"%s": [%s],' % (name, ", ".join("Vector2(%g, %g)" % s for s in spots)))


if __name__ == "__main__":
    main()
