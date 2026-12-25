#!/usr/bin/env python3
"""Bakes the tiling surface textures in art/surfaces/ (needs numpy, scipy, Pillow).

    python3 tools/textures/bake_surfaces.py [--only=brick,wood] [--preview=/tmp/sheet.jpg]

Everything is generated here from noise and layout rules, so there is nothing
to license. One material = two images that tile in both directions:

  <name>_c.webp  RGB  colour, relative to the mesh's own base colour. 1.0 means
                      GAIN times the base colour (SurfaceMats.SURFACES has the
                      same gain), so a mean texel leaves the base colour alone.
                 A    0 = tinted by the base colour, 1 = the texel's own colour
                      (mortar, bare metal under chipped paint, rust runs).
  <name>_n.webp  RG   normal map (OpenGL, +Y up)
                 B    roughness, multiplied with the material's roughness
                 A    cavity (1 = open face, 0 = deep in a joint or crack)

Rules that keep surfaces from reading as "flat colour with dirty spots":
no soft dark clouds. Large-scale change is faint (a few percent); the contrast
sits in things a real material has at its own scale: aggregate, grain, pores,
seams, chips with a hard edge, runs under a bolt.
"""
import os
import sys

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage as ndi
from scipy.spatial import cKDTree

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "art", "surfaces")


# ---------------------------------------------------------------- noise kit
class Kit:
    def __init__(self, n, seed):
        self.n = n
        self.rng = np.random.default_rng(seed)
        f = np.fft.fftfreq(n) * n
        self.fx, self.fy = np.meshgrid(f, f)
        y, x = np.mgrid[0:n, 0:n]
        self.u, self.v = (x + 0.5) / n, (y + 0.5) / n

    def noise(self, lo, hi, beta=1.0, ax=1.0, ay=1.0):
        """Periodic noise, mean 0, std 1. lo..hi in cycles per tile, energy
        falls as 1/f^beta. ax > 1 squeezes features along x."""
        r = np.hypot(self.fx / ax, self.fy / ay)
        amp = np.where((r >= lo) & (r <= hi), 1.0 / np.maximum(r, 1e-6) ** beta, 0.0)
        w = np.fft.fft2(self.rng.standard_normal((self.n, self.n)))
        z = np.real(np.fft.ifft2(w * amp))
        return ((z - z.mean()) / (z.std() + 1e-9)).astype(np.float32)

    def warp(self, img, dx, dy):
        """Resample img, offset by dx, dy pixels, wrapping."""
        y, x = np.mgrid[0:self.n, 0:self.n].astype(np.float32)
        return ndi.map_coordinates(img, [y + dy, x + dx], order=1, mode="grid-wrap").astype(np.float32)

    def cells(self, count, ax=1.0, warp=0.0):
        """Periodic Voronoi. Returns F1, F2 (in tiles) and a cell index map."""
        p = self.rng.random((count, 2))
        p[:, 0] *= ax
        t = cKDTree(p, boxsize=[ax, 1.0])
        u, v = self.u, self.v
        if warp:
            u = (u + self.noise(3, 40, 1.4) * warp) % 1.0
            v = (v + self.noise(3, 40, 1.4) * warp) % 1.0
        d, i = t.query(np.stack([u * ax % ax, v % 1.0], -1).reshape(-1, 2), k=2, workers=-1)
        s = (self.n, self.n)
        return d[:, 0].reshape(s).astype(np.float32), d[:, 1].reshape(s).astype(np.float32), i[:, 0].reshape(s)

    def scratches(self, count, length, width=1, angle=None, spread=0.5):
        """Thin lines, 0..1, wrapping. length in tiles."""
        n = self.n
        im = Image.new("L", (n, n), 0)
        d = ImageDraw.Draw(im)
        for _ in range(count):
            a = (self.rng.uniform(0, np.pi) if angle is None else angle + self.rng.normal(0, spread))
            l = length * self.rng.uniform(0.3, 1.0) * n
            x, y = self.rng.uniform(0, n, 2)
            bend = self.rng.normal(0, 0.06) * l
            c, s = np.cos(a), np.sin(a)
            pts = [(x + c * l * t - s * bend * t * t, y + s * l * t + c * bend * t * t) for t in np.linspace(0, 1, 9)]
            shade = int(self.rng.uniform(70, 255))
            for ox in (-n, 0, n):
                for oy in (-n, 0, n):
                    d.line([(px + ox, py + oy) for px, py in pts], fill=shade, width=width)
        return np.asarray(im, np.float32) / 255.0

    def drips(self, spots, length, width):
        """Runs below a list of (u, v, strength), 0..1, fading downwards."""
        out = np.zeros((self.n, self.n), np.float32)
        wob = self.noise(1, 8, 1.5) * width * 0.35
        for (x, y, s) in spots:
            dv = (self.v - y) % 1.0
            l = length * self.rng.uniform(0.5, 1.2)
            du = (self.u - x + wob + 0.5) % 1.0 - 0.5
            w = width * self.rng.uniform(0.6, 1.3) * (0.5 + dv / l)
            out = np.maximum(out, s * np.exp(-(du / w) ** 2) * np.clip(1 - dv / l, 0, 1) ** 1.3)
        return out


def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return (t * t * (3 - 2 * t)).astype(np.float32)


def blur(x, s):
    return ndi.gaussian_filter(x, s, mode="wrap").astype(np.float32)


def rgb(*c):
    """sRGB 0..255 to linear."""
    c = np.array(c, np.float32) / 255.0
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4).astype(np.float32)


def tone(m, tint=(0, 0, 0)):
    """Grey multiplier to RGB with a slight hue push per unit of deviation."""
    d = m - 1.0
    return np.stack([m + d * tint[0], m + d * tint[1], m + d * tint[2]], -1)


def mix(a, b, t):
    if np.ndim(t) == 2 and max(np.ndim(a), np.ndim(b)) == 3:
        t = t[..., None]
    return a * (1 - t) + b * t


class Surf:
    """rel: RGB multiplier (or own colour where own = 1), h: height in mm."""
    def __init__(self, k, size):
        n = k.n
        self.k, self.size = k, size   # size in metres (w, h)
        self.rel = np.ones((n, n, 3), np.float32)
        self.own = np.zeros((n, n), np.float32)
        self.h = np.zeros((n, n), np.float32)
        self.rough = np.ones((n, n), np.float32)
        self.cav = np.ones((n, n), np.float32)
        self.bump = 1.0
        self.fixed = None   # mean colour (linear) of a surface stored without a gain

    def paint(self, mask, colour):
        """Lay an own-colour layer (linear RGB, scalar or per-texel) over the surface.
        The game draws rel * (base * (1 - own) + own), so a half-covered texel
        has to be worked out for some base: a mid-dark one. (Plain mixing turns
        thin rust into pale blotches on dark paint.)"""
        mid = 0.12
        t = np.broadcast_to(mask, self.own.shape)[..., None]
        own = self.own[..., None]
        seen = self.rel * (mid * (1 - own) + own) * (1 - t) + np.broadcast_to(colour, self.rel.shape) * t
        own = own * (1 - t) + t
        self.rel = seen / (mid * (1 - own) + own)
        self.own = own[..., 0].astype(np.float32)


def layout(k, rects, size, wob=0.0):
    """rects: (x, y, w, h) in metres, covering the tile. Returns distance to the
    block edge in metres and a block index."""
    u, v = k.u * size[0], k.v * size[1]
    if wob:
        u = (u + k.noise(6, 90, 1.2) * wob) % size[0]
        v = (v + k.noise(6, 90, 1.2) * wob) % size[1]
    d = np.zeros((k.n, k.n), np.float32)
    ix = np.zeros((k.n, k.n), np.int32)
    lx = np.zeros((k.n, k.n), np.float32)
    ly = np.zeros((k.n, k.n), np.float32)
    for i, (x, y, w, h) in enumerate(rects):
        du, dv = (u - x) % size[0], (v - y) % size[1]
        inside = (du < w) & (dv < h)
        e = np.minimum(np.minimum(du, w - du), np.minimum(dv, h - dv))
        d[inside] = e[inside]
        ix[inside] = i
        lx[inside] = du[inside]
        ly[inside] = dv[inside]
    return d, ix, lx, ly


def bond(size, bw, bh, shift=0.5):
    out = []
    rows = round(size[1] / bh)
    cols = round(size[0] / bw)
    for r in range(rows):
        for c in range(cols):
            out.append(((c + shift * (r % 2)) * bw % size[0], r * bh, bw, bh))
    return out


def per(k, ix, lo, hi):
    return k.rng.uniform(lo, hi, ix.max() + 1).astype(np.float32)[ix]


# ---------------------------------------------------------------- materials
def concrete(k):
    """Cast concrete: fine sand, small pin holes, faint board marks, hairlines."""
    s = Surf(k, (4.0, 4.0))
    sand = k.noise(90, 512, 0.2)
    clouds = k.noise(2, 14, 1.3)
    mid = k.noise(12, 90, 0.9)
    m = 1 + sand * 0.05 + mid * 0.035 + clouds * 0.022
    f1, _, ids = k.cells(2600)
    r = (0.0036 * k.rng.random(2600) ** 2.2)[ids] * (k.rng.random(2600) < 0.6)[ids]
    pin = ss(0.0, 0.0012, r - f1)
    c1, c2, _ = k.cells(7, warp=0.02)
    lines = ss(0.0014, 0.0003, c2 - c1) * ss(0.15, 0.9, k.noise(1, 5, 1.0))
    m *= (1 - pin * 0.24) * (1 - lines * 0.5)
    s.rel = tone(m, (0.02, 0, -0.03))
    s.h = sand * 0.10 + mid * 0.22 - pin * 1.6 - lines * 1.4
    s.rough = 0.93 + sand * 0.02 - mid * 0.02
    s.cav = 1 - pin * 0.6 - lines * 0.6
    return s


def asphalt(k):
    """Rolled asphalt: packed 4 to 12 mm stone chips in black binder."""
    s = Surf(k, (2.0, 2.0))
    f1, f2, ids = k.cells(26000)
    cnt = 26000
    edge = f2 - f1
    stone = ss(0.0004, 0.0016, edge)
    shade = k.rng.normal(1.0, 0.22, cnt)
    pale = k.rng.random(cnt) < 0.055
    shade[pale] = k.rng.uniform(1.9, 3.0, pale.sum())
    dark = k.rng.random(cnt) < 0.25
    shade[dark] *= 0.62
    worn = ss(-0.6, 1.6, k.noise(2, 16, 1.1))   # wheel-polished areas show more stone
    chip = shade[ids].astype(np.float32)
    m = mix(np.full_like(chip, 0.60), chip, stone * (0.55 + 0.45 * worn))
    hue = k.rng.uniform(-1, 1, cnt)[ids].astype(np.float32)
    fine = k.noise(180, 512, 0.0)
    m = np.clip(m * (1 + fine * 0.09), 0.2, 3.2)
    s.rel = np.stack([m * (1 + 0.05 * hue), m, m * (1 - 0.06 * hue)], -1)
    c1, c2, _ = k.cells(5, warp=0.035)
    crack = ss(0.0032, 0.0006, c2 - c1) * ss(0.2, 0.8, k.noise(1, 4, 1.0))
    s.rel *= (1 - 0.72 * crack)[..., None]
    lift = k.rng.uniform(0.5, 1.0, cnt)[ids].astype(np.float32)
    s.h = stone * lift * 1.5 + fine * 0.1 - crack * 5
    s.rough = 0.98 - 0.22 * stone * worn
    s.cav = 0.55 + 0.45 * stone - crack * 0.4
    s.bump = 0.8
    return s


def pavement(k):
    """Sawn grey granite pavers in a mixed ashlar layout."""
    size = (2.4, 2.4)
    s = Surf(k, size)
    rects = [(0, 0, 1.2, 0.6), (1.2, 0, 0.6, 0.6), (1.8, 0, 0.6, 0.6),
             (0.0, 0.6, 0.6, 0.6), (0.6, 0.6, 1.2, 0.6), (1.8, 0.6, 0.6, 1.2),
             (0.0, 1.2, 0.6, 0.6), (0.6, 1.2, 0.6, 0.6), (1.2, 1.2, 0.6, 0.6),
             (0.3, 1.8, 0.9, 0.6), (1.2, 1.8, 0.6, 0.6), (1.8, 1.8, 0.9, 0.6)]
    d, ix, lx, ly = layout(k, rects, size, 0.0010)
    face = ss(0.004, 0.0075, d)
    bev = ss(0.004, 0.017, d)
    f1, f2, ids = k.cells(60000)
    cr = np.clip(k.rng.normal(1.0, 0.15, 60000), 0.55, 1.6)
    cr[k.rng.random(60000) < 0.07] *= 0.62
    cr[k.rng.random(60000) < 0.05] = 1.42
    crys = cr[ids].astype(np.float32)
    clouds = k.noise(3, 20, 1.2)
    m = per(k, ix, 0.84, 1.15) * crys * (1 + clouds * 0.028)
    f1c, _, idc = k.cells(420)
    chipr = (k.rng.uniform(0.0, 0.010, 420) * (k.rng.random(420) < 0.6))[idc]
    chip = ss(0, 0.0015, chipr - f1c + k.noise(40, 200, 0.6) * 0.0008) * ss(0.035, 0.008, d)
    m *= 1 - 0.18 * chip
    warm = per(k, ix, -1, 1)
    s.rel = np.stack([m * (1 + 0.025 * warm), m, m * (1 - 0.03 * warm)], -1)
    grit = 0.55 + 0.25 * k.noise(120, 512, 0.2)
    s.rel = mix(s.rel * (0.86 + 0.14 * bev)[..., None], s.rel * 0 + (0.36 * np.clip(grit * 1.6, 0.5, 1.6))[..., None], 1 - face)
    tilt = per(k, ix, -1, 1) * (lx - 0.3) * 1.2 + per(k, ix, -1, 1) * (ly - 0.3) * 1.2
    s.h = bev * 5.0 + tilt + (crys - 1) * 0.45 * face - chip * 2.2
    s.rough = mix(np.full_like(m, 1.0), 0.80 + 0.10 * (crys - 1) + per(k, ix, -0.05, 0.05), face)
    s.cav = 0.4 + 0.6 * face
    return s


def _masonry(k, size, bw, bh, joint, mortar, spread, face_noise, depth, hue):
    s = Surf(k, size)
    d, ix, lx, ly = layout(k, bond(size, bw, bh), size, joint * 0.10)
    edge = joint + k.noise(20, 140, 0.8) * joint * 0.13
    face = ss(edge * 0.85, edge * 1.35, d)
    bev = ss(edge, edge + 0.010, d)
    grain = k.noise(70, 512, 0.4)
    mid = k.noise(20, 90, 0.9)
    m = per(k, ix, 1 - spread, 1 + spread) * (1 + grain * face_noise + mid * face_noise * 0.6)
    h1 = per(k, ix, -1, 1)
    rel = np.stack([m * (1 + hue * h1), m, m * (1 - hue * 0.8 * h1)], -1)
    sand = 1 + k.noise(120, 512, 0.1) * 0.10 + mid * 0.05
    s.rel = rel * (0.82 + 0.18 * bev)[..., None]
    s.paint(1 - face, rgb(*mortar) * sand[..., None])
    s.h = bev * depth + grain * 0.22 * face + mid * 0.3 * face + per(k, ix, -0.8, 0.8) * face
    s.rough = 0.95 + grain * 0.02
    s.cav = 0.55 + 0.45 * face
    return s, d, ix, face


def brick(k):
    s, d, ix, face = _masonry(k, (2.0, 1.95), 0.25, 0.075, 0.0055, (150, 143, 132), 0.24, 0.075, 6.0, 0.10)
    f1, _, ids = k.cells(900)
    pit = ss(0, 0.002, (k.rng.uniform(0, 0.008, 900) * (k.rng.random(900) < 0.4))[ids] - f1) * face
    s.rel *= (1 - 0.35 * pit)[..., None]
    s.h -= pit * 2.0
    return s


def block(k):
    s, d, ix, face = _masonry(k, (2.4, 2.4), 0.4, 0.2, 0.005, (134, 131, 124), 0.09, 0.10, 4.5, 0.02)
    f1, _, ids = k.cells(9000)
    pit = ss(0, 0.0012, (k.rng.uniform(0, 0.0045, 9000) * (k.rng.random(9000) < 0.45))[ids] - f1) * face
    s.rel *= (1 - 0.38 * pit)[..., None]
    s.h -= pit * 2.2
    s.cav -= pit * 0.4
    return s


def plaster(k):
    """Hand-trowelled render with a few hard-edged spalls down to the base coat."""
    s = Surf(k, (4.0, 4.0))
    tr = k.warp(k.noise(6, 200, 1.1, ax=0.45, ay=1.0), k.noise(2, 9, 1.2) * 14, k.noise(2, 9, 1.2) * 14)
    fine = k.noise(120, 512, 0.2)
    m = 1 + tr * 0.03 + fine * 0.028 + k.noise(2, 10, 1.3) * 0.02
    s.rel = tone(m, (0.02, 0, -0.03))
    s.h = tr * 0.55 + fine * 0.1
    sp = k.noise(2, 60, 1.35)
    hole = ss(2.12, 2.17, sp)
    rim = ss(2.02, 2.12, sp) * (1 - hole)
    s.rel *= (1 + rim * 0.10)[..., None]
    grit = 1 + k.noise(80, 512, 0.2) * 0.14
    s.paint(hole, rgb(132, 118, 102) * grit[..., None])
    s.h -= hole * 6
    c1, c2, _ = k.cells(6, warp=0.03)
    crack = ss(0.0016, 0.0003, c2 - c1) * ss(0.2, 0.9, k.noise(1, 4, 1.0)) * (1 - hole)
    s.rel *= (1 - 0.45 * crack)[..., None]
    s.h -= crack * 1.5
    s.rough = 0.95 + fine * 0.02
    s.cav = 1 - 0.5 * crack
    return s


RUST_DARK, RUST_MID, RUST_LIT = rgb(66, 38, 25), rgb(122, 66, 36), rgb(171, 101, 54)


def _rust_colour(k, a=0.0):
    """Layered iron oxide, own colours: dark scale, brown body, ochre bloom."""
    b = k.noise(4, 160, 0.95)
    b = k.warp(b, k.noise(8, 60, 1.1) * 7, k.noise(8, 60, 1.1) * 7)
    f = k.noise(90, 512, 0.25)
    t = b * 0.75 + f * 0.55 + a
    c = mix(np.broadcast_to(RUST_DARK, (k.n, k.n, 3)), RUST_MID, ss(-1.5, 0.35, t))
    c = mix(c, RUST_LIT, ss(0.35, 2.2, t) * 0.8)
    return c * (1 + f * 0.10)[..., None], b, f


def paint(k):
    """Sprayed equipment enamel: even colour, orange peel, scuffs, and small
    hard-edged chips showing primer and bare or rusted steel."""
    s = Surf(k, (2.4, 2.4))
    peel = k.noise(60, 220, 0.4)
    m = 1 + k.noise(2, 12, 1.2) * 0.014 + peel * 0.008
    s.rough = 0.80 + peel * 0.025 + k.noise(3, 30, 1.0) * 0.045
    scuff = np.maximum(k.scratches(70, 0.16, 1), k.scratches(26, 0.4, 1, 0.1, 0.3) * 0.8)
    m += scuff * 0.16
    s.rel = tone(m)
    s.rough = s.rough + scuff * 0.12
    n = k.noise(8, 260, 0.85)
    clus = ss(0.2, 1.7, k.noise(2, 7, 1.0))   # chips come in groups, most of the panel is clean
    c = n + clus * 0.85
    prim = ss(4.45, 4.50, c)
    bare = ss(4.62, 4.67, c)
    s.paint(prim, rgb(142, 140, 134) * (1 + k.noise(100, 512, 0.2) * 0.06)[..., None])
    rc, _, rf = _rust_colour(k, 0.2)
    s.paint(bare, mix(rc, rgb(132, 132, 132), 0.6))
    s.h = peel * 0.018 - prim * 0.22 - bare * 0.12 - scuff * 0.05
    s.rough = mix(s.rough, np.full_like(m, 1.0), bare)
    s.cav = 1 - 0.25 * bare
    return s


def rust(k):
    """Old structural steel: oxide in layers, pits, flaking plates and what is
    left of the paint. The shader pulls the base colour toward real oxide."""
    s = Surf(k, (2.4, 2.4))
    c, b, f = _rust_colour(k)
    mean = c.reshape(-1, 3).mean(0)
    s.rel = np.clip(mix(np.ones_like(c), c / mean, 0.62), 0.15, 3.0)   # layers, not blotches
    c1, c2, ids = k.cells(150, warp=0.035)
    plate = ss(0.0, 0.010, c2 - c1)
    loose = (k.rng.random(150) < 0.35)[ids].astype(np.float32)
    rim = ss(0.0035, 0.0007, c2 - c1) * ss(-0.4, 0.6, k.noise(3, 20, 1.0))
    s.rel = s.rel * (1 - 0.42 * rim)[..., None] * (1 - 0.13 * loose * plate)[..., None]
    f1, _, idp = k.cells(5200)
    pit = ss(0, 0.0012, (k.rng.uniform(0, 0.0042, 5200) * (k.rng.random(5200) < 0.5))[idp] - f1)
    s.rel *= (1 - 0.16 * pit)[..., None]
    old = ss(1.55, 1.62, k.noise(3, 150, 1.05))
    s.rel = mix(s.rel, tone(1.15 + f * 0.04), old)
    s.h = b * 0.35 + f * 0.22 - pit * 0.6 - rim * 1.1 + loose * plate * 0.5 + old * 0.5
    s.rough = 0.95 + f * 0.03 - old * 0.25
    s.cav = 1 - 0.5 * pit - 0.4 * rim
    return s


def oxide(k):
    """Rust for robots, crates and props. Their StandardMaterial3D cannot pull
    the base colour toward oxide or apply a gain, so this one brings the
    orange-brown itself and is stored at its final brightness."""
    s = rust(k)
    s.fixed = np.array([0.93, 0.38, 0.14])
    return s


def steel(k):
    """Mill-finish plate: directional brushing, handling scratches, faint heat tint."""
    s = Surf(k, (2.0, 2.0))
    br = k.noise(3, 512, 0.35, ax=1.0, ay=60.0) * 0.6 + k.noise(3, 512, 0.2, ax=0.5, ay=130.0) * 0.4
    scr = np.maximum(k.scratches(130, 0.2, 1, 0.0, 0.25), k.scratches(50, 0.12, 1))
    cloud = k.noise(2, 12, 1.3)
    m = 1 + br * 0.055 + scr * 0.22 + cloud * 0.02
    s.rel = np.stack([m * (1 + 0.010 * cloud), m, m * (1 - 0.014 * cloud)], -1)
    s.h = br * 0.016 - scr * 0.05
    s.rough = np.clip(0.78 + br * 0.06 + cloud * 0.03 + scr * 0.12, 0.4, 1)
    return s


def panel(k):
    """Clean architectural cladding: satin composite panels with shadow gaps,
    a folded lip and countersunk fixings. For the hub's newer buildings."""
    size = (4.8, 4.8)
    s = Surf(k, size)
    rects = [(0, 0, 2.4, 1.2), (2.4, 0, 1.2, 1.2), (3.6, 0, 1.2, 1.2),
             (0, 1.2, 1.2, 1.2), (1.2, 1.2, 1.2, 1.2), (2.4, 1.2, 2.4, 1.2),
             (0, 2.4, 1.2, 2.4), (1.2, 2.4, 2.4, 1.2), (3.6, 2.4, 1.2, 1.2),
             (1.2, 3.6, 1.2, 1.2), (2.4, 3.6, 2.4, 1.2)]
    d, ix, lx, ly = layout(k, rects, size)
    face = ss(0.008, 0.013, d)
    lip = ss(0.013, 0.030, d)
    w = np.array([r[2] for r in rects], np.float32)[ix]
    hh = np.array([r[3] for r in rects], np.float32)[ix]
    ex, ey = np.minimum(lx, w - lx), np.minimum(ly, hh - ly)
    r = np.hypot(ex - 0.075, ey - 0.075)
    screw = ss(0.017, 0.013, r)
    slot = screw * ss(0.0045, 0.002, np.minimum(abs(ex - 0.075), abs(ey - 0.075))) * ss(0.012, 0.009, r)
    ring = ss(0.024, 0.020, r) * (1 - screw)
    br = k.noise(4, 512, 0.3, ax=1.0, ay=40.0)
    m = per(k, ix, 0.93, 1.07) * (1 + br * 0.012) * (0.90 + 0.10 * lip)
    m = m * (1 - 0.35 * ring) * (1 + 0.25 * screw) * (1 - 0.6 * slot)
    m = mix(m, np.full_like(m, 0.16), 1 - face)
    s.rel = tone(m, (-0.03, 0, 0.04))
    s.h = ss(0.008, 0.022, d) * 7.0 - ring * 0.8 - slot * 1.5 + br * 0.008
    s.rough = mix(np.full_like(m, 1.0), 0.72 + br * 0.03 + per(k, ix, -0.05, 0.05), face)
    s.cav = 0.25 + 0.75 * face - 0.3 * ring
    s.bump = 0.8
    return s


def corrugated(k):
    """Box-profile roofing sheet: galvanised, screw rows with short rust runs."""
    size = (2.56, 2.56)
    s = Surf(k, size)
    per_m = 0.16
    ph = (k.u * size[0] / per_m) % 1.0
    prof = ss(0.05, 0.22, ph) * ss(0.78, 0.61, ph)
    span = k.noise(30, 300, 0.3)
    f1, f2, ids = k.cells(5200, warp=0.004)
    m = (1 + (k.rng.normal(0, 0.035, 5200)[ids])) * (1 + span * 0.018) * (0.80 + 0.20 * prof)
    lap = np.minimum(abs(k.v - 0.5), 1 - abs(k.v - 0.5) * 1.0)
    seam = ss(0.0035, 0.0012, abs(k.v - 0.53))
    m *= 1 - 0.5 * seam
    s.rel = tone(m, (0, 0, 0.03))
    spots, sc, washer = [], np.zeros_like(m), np.zeros_like(m)
    for row in (0.03, 0.51):
        for i in range(0, 16, 2):
            x = (i + 0.42) / 16
            r = np.hypot(((k.u - x + 0.5) % 1 - 0.5) * size[0], ((k.v - row + 0.5) % 1 - 0.5) * size[1])
            washer = np.maximum(washer, ss(0.013, 0.011, r))
            sc = np.maximum(sc, ss(0.007, 0.0055, r))
            if k.rng.random() < 0.35:
                spots.append((x, row, k.rng.uniform(0.3, 0.8)))
    rc, b, f = _rust_colour(k, 0.15)
    streak = k.noise(20, 400, 0.4, ax=0.25, ay=6.0)
    run = k.drips(spots, 0.22, 0.007) * ss(-1.6, 0.8, streak)
    low = 0.8 * ss(0.09, 0.0, (0.53 - k.v) % 1.0) * ss(1.3, 2.4, k.noise(3, 60, 1.3))
    ru = np.clip(np.maximum(run * 0.85, low * 0.9), 0, 1)
    s.paint(ru, rc)
    s.rel = s.rel * (1 - 0.45 * (washer - sc))[..., None]
    s.h = prof * 18.0 + washer * 1.5 + sc * 2.5 - seam * 2.0 + span * 0.03 + ru * b * 0.08
    s.rough = mix(0.74 + span * 0.03, np.full_like(m, 1.0), ru)
    s.cav = 0.65 + 0.35 * prof
    return s


def wood(k):
    """Weathered softwood boards along u: growth rings, knots, checks, end gaps."""
    size = (2.56, 1.28)
    s = Surf(k, size)
    rects = []
    for r in range(8):
        x0 = k.rng.uniform(0, 2.56)
        rects += [(x0, r * 0.16, 1.45, 0.16), ((x0 + 1.45) % 2.56, r * 0.16, 1.11, 0.16)]
    d, ix, lx, ly = layout(k, rects, size, 0.0008)
    gap = ss(0.0015, 0.0042, d)
    bev = ss(0.002, 0.010, d)
    # Growth rings: a slowly bending coordinate across the board.
    bend = k.noise(1, 9, 1.4, ax=1.0, ay=0.4) * 0.010
    y = ly + bend + per(k, ix, 0, 3.0)
    knot = np.zeros_like(y)
    for _ in range(13):
        kx, ky = k.rng.uniform(0, 2.56), k.rng.uniform(0, 1.28)
        kr = k.rng.uniform(0.010, 0.022)
        du = ((k.u * 2.56 - kx + 1.28) % 2.56 - 1.28)
        dv = ((k.v * 1.28 - ky + 0.64) % 1.28 - 0.64)
        rr = np.hypot(du / 2.4, dv)
        y = y + np.sign(dv) * kr * 1.6 * np.exp(-(rr / (kr * 2.6)) ** 2)
        knot = np.maximum(knot, ss(kr, kr * 0.75, np.hypot(du / 1.25, dv)))
    freq = per(k, ix, 85, 150)
    ph = (y * freq + k.noise(1, 14, 1.0, ax=0.6, ay=2.5) * 0.24) % 1.0
    ring = ss(0.0, 0.72, ph) * ss(1.0, 0.90, ph)   # soft early wood, sharp late wood line
    fib = k.noise(4, 512, 0.25, ax=1.0, ay=45.0)
    m = per(k, ix, 0.76, 1.2) * (1.10 - 0.33 * ring) * (1 + fib * 0.075)
    check = ss(2.35, 2.75, k.noise(2, 400, 0.45, ax=1.0, ay=38.0))
    m *= 1 - 0.55 * check
    m = mix(m, m * 0.42, knot)
    grey = per(k, ix, 0.0, 0.45) + 0.0
    col = np.stack([m * 1.05, m * 0.98, m * 0.90], -1)
    lum = col.mean(-1, keepdims=True) * np.array([1.02, 1.0, 0.97], np.float32)
    s.rel = mix(col, lum, grey) * (0.80 + 0.20 * bev)[..., None]
    s.rel *= (0.12 + 0.88 * gap)[..., None]
    nail = np.zeros_like(m)
    for (x, yy, w, h) in rects:
        for px in (0.035, w - 0.035):
            for py in (0.04, 0.12):
                r = np.hypot((k.u * 2.56 - x - px + 1.28) % 2.56 - 1.28, (k.v * 1.28 - yy - py + 0.64) % 1.28 - 0.64)
                nail = np.maximum(nail, ss(0.0052, 0.004, r))
    s.paint(nail * 0.9, rgb(70, 62, 56))
    s.h = bev * 3.0 - ring * 0.30 + fib * 0.10 - check * 1.6 - nail * 0.6 + per(k, ix, -0.6, 0.6)
    s.rough = 0.92 + fib * 0.02
    s.cav = (0.35 + 0.65 * gap) * (1 - 0.4 * check)
    return s


def plank(k):
    """One-piece timber for furniture and beams (no board gaps), oiled."""
    size = (2.0, 0.5)
    s = Surf(k, size)
    y = k.v * 0.5 + k.noise(1, 5, 1.6, ax=1.0, ay=0.6) * 0.012
    for _ in range(4):
        kx, ky, kr = k.rng.uniform(0, 2), k.rng.uniform(0, 0.5), k.rng.uniform(0.007, 0.014)
        du, dv = (k.u * 2 - kx + 1) % 2 - 1, (k.v * 0.5 - ky + 0.25) % 0.5 - 0.25
        y = y + np.sign(dv) * kr * 1.5 * np.exp(-((np.hypot(du / 3.0, dv)) / (kr * 2.6)) ** 2)
    ph = (y * 104 + k.noise(1, 12, 1.0, ax=0.5, ay=3.0) * 0.22) % 1.0
    ring = ss(0.0, 0.75, ph) * ss(1.0, 0.9, ph)
    fib = k.noise(4, 512, 0.3, ax=1.0, ay=30.0)
    pore = ss(1.7, 2.6, k.noise(10, 512, 0.2, ax=1.0, ay=26.0))
    m = (1.12 - 0.36 * ring) * (1 + fib * 0.07) * (1 - 0.32 * pore) * (1 + k.noise(1, 6, 1.0, ax=1.0, ay=0.3) * 0.05)
    s.rel = np.stack([m * 1.03, m * 0.98, m * 0.90], -1)
    s.h = -ring * 0.14 + fib * 0.06 - pore * 0.5
    s.rough = 0.82 + ring * 0.08 + fib * 0.02
    s.cav = 1 - 0.3 * pore
    return s


def rubber(k):
    s = Surf(k, (1.0, 1.0))
    f = k.noise(80, 256, 0.3)
    scr = k.scratches(40, 0.15, 1)
    s.rel = tone(1 + f * 0.05 + scr * 0.35)
    s.h = f * 0.10 - scr * 0.05
    s.rough = 0.92 + f * 0.03 + k.noise(2, 12, 1.0) * 0.02
    return s


def tarp(k):
    """Coated canvas: visible weave, long soft folds, worn crease lines."""
    s = Surf(k, (1.0, 1.0))
    q = 128 * 2 * np.pi
    a, b = np.sin(k.u * q), np.sin(k.v * q)
    weave = np.where(((k.u * 128).astype(int) + (k.v * 128).astype(int)) % 2 == 0, abs(a), abs(b)).astype(np.float32)
    fold = k.noise(1, 7, 1.6, ax=2.2, ay=0.6)
    crease = ss(0.12, 0.0, abs(k.noise(1, 5, 1.3, ax=1.5, ay=0.5)))
    m = (0.90 + 0.17 * weave) * (1 + crease * 0.09) * (1 + k.noise(20, 128, 0.4) * 0.025)
    s.rel = tone(m)
    s.h = weave * 0.35 + fold * 5.0 + crease * 0.4
    s.rough = 0.95 + weave * 0.03
    s.cav = 0.85 + 0.15 * weave
    s.bump = 0.9
    return s


def rock(k):
    """Fractured stone: planar breaks at several scales, mineral grain."""
    s = Surf(k, (4.0, 4.0))
    h = np.zeros((k.n, k.n), np.float32)
    shade = np.ones_like(h)
    for cnt, amp in ((26, 60.0), (130, 24.0), (700, 8.0)):
        f1, f2, ids = k.cells(cnt, warp=0.012)
        g = k.rng.normal(0, 1, (cnt, 2))
        cx = (k.u * 7.3 + g[ids, 0]) % 1.0
        h += amp * (k.rng.uniform(0, 1, cnt)[ids] * 0.5 + ss(0, 0.05 * (26 / cnt) ** 0.5, f2 - f1) * 0.5)
        shade *= 1 + (k.rng.uniform(-1, 1, cnt)[ids]) * 0.05
        shade *= 1 - 0.30 * ss(0.006 * (26 / cnt) ** 0.3, 0.0005, f2 - f1)
    fine = k.noise(60, 512, 0.45)
    mid = k.noise(8, 80, 0.9)
    m = shade * (1 + fine * 0.10 + mid * 0.045)
    s.rel = tone(m, (0.10, 0, -0.12))
    s.h = blur(h, 1.2) * 0.55 + fine * 0.9 + mid * 2.2
    s.rough = 0.94 + fine * 0.02
    s.cav = np.clip(shade, 0.5, 1)
    s.bump = 0.6
    return s


def dirt(k):
    """Dry packed earth: crumbs, gravel at two sizes, sparse straw. No clouds."""
    s = Surf(k, (3.0, 3.0))
    fine = k.noise(110, 512, 0.15)
    crumb = k.noise(26, 200, 0.55)
    broad = k.noise(2, 14, 1.2)
    m = 1 + fine * 0.085 + crumb * 0.085 + broad * 0.03
    hue = k.noise(3, 40, 1.0)
    s.rel = np.stack([m * (1 + 0.02 * hue), m, m * (1 - 0.035 * hue)], -1)
    s.h = crumb * 1.7 + fine * 0.5 + broad * 4.0
    s.rough = np.full_like(m, 0.98)
    for cnt, r0, r1, part in ((9000, 0.0010, 0.0032, 0.5), (900, 0.0030, 0.0085, 0.45)):
        f1, _, ids = k.cells(cnt, warp=0.0012)
        r = (k.rng.uniform(r0, r1, cnt) * (k.rng.random(cnt) < part))[ids]
        st = ss(0.0, 0.0010, r - f1)
        dome = np.sqrt(np.clip(1 - (f1 / np.maximum(r, 1e-5)) ** 2, 0, 1)) * st
        grey = (np.clip(k.rng.normal(1.05, 0.24, cnt), 0.5, 1.7))[ids]
        s.rel = mix(s.rel, np.stack([grey * 0.98, grey, grey * 1.05], -1), st * 0.92)
        sh = ss(0.0, 0.0028, (r + 0.0026) * (r > 0) - f1) * (1 - st)
        s.rel *= (1 - 0.34 * sh)[..., None]
        s.h += dome * r * s.size[0] * 1000 * 0.55
        s.cav *= 1 - 0.35 * sh
    straw = k.scratches(90, 0.03, 1)
    s.rel = mix(s.rel, s.rel * 0 + np.array([1.55, 1.42, 1.05], np.float32), straw * 0.7)
    s.h += straw * 1.0
    s.bump = 0.75
    return s


def sand(k):
    s = Surf(k, (3.0, 3.0))
    w = k.noise(1, 8, 1.4)
    rp = np.sin((k.v * 22 + w * 0.55) * 2 * np.pi)
    rp = np.sign(rp) * abs(rp) ** 0.8
    fine = k.noise(150, 512, 0.0)
    f1, _, ids = k.cells(2500)
    st = ss(0, 0.001, (k.rng.uniform(0, 0.0042, 2500) * (k.rng.random(2500) < 0.3))[ids] - f1)
    m = 1 + rp * 0.035 + fine * 0.075 + k.noise(3, 30, 1.0) * 0.018
    m = mix(m, np.full_like(m, 0.72), st * 0.8)
    s.rel = tone(m, (0.05, 0, -0.10))
    s.h = rp * 5.0 + fine * 0.4 + st * 2.0
    s.rough = 0.99 - st * 0.1
    s.bump = 0.7
    return s


def powder(k):
    """Powder coat and moulded plastic: a fine even stipple, faint handling marks.
    Default finish of small props, so it must never look dirty."""
    s = Surf(k, (1.0, 1.0))
    st = k.noise(50, 200, 0.25)
    scr = k.scratches(34, 0.14, 1)
    s.rel = tone(1 + st * 0.014 + scr * 0.09 + k.noise(2, 8, 1.0) * 0.008)
    s.h = st * 0.045 - scr * 0.03
    s.rough = 0.90 + st * 0.03 + scr * 0.08
    return s


def cloth(k):
    s = Surf(k, (0.5, 0.5))
    q = 96
    x, y = (k.u * q) % 1.0, (k.v * q) % 1.0
    over = ((np.floor(k.u * q) + 2 * np.floor(k.v * q)) % 4 < 2)   # twill
    th = np.where(over, np.sin(np.pi * y), np.sin(np.pi * x)).astype(np.float32)
    fib = k.noise(60, 256, 0.2)
    s.rel = tone((0.84 + 0.26 * th) * (1 + fib * 0.05))
    s.h = th * 0.4 + fib * 0.04 + k.noise(1, 5, 1.4) * 1.2
    s.rough = 0.98 + 0 * th
    s.cav = 0.8 + 0.2 * th
    return s


def card(k):
    s = Surf(k, (1.0, 1.0))
    fl = np.sin(k.u * 160 * 2 * np.pi)
    fib = k.noise(30, 256, 0.4, ax=1.0, ay=4.0)
    fleck = ss(2.3, 2.7, k.noise(60, 256, 0.3))
    s.rel = tone(1 + fl * 0.022 + fib * 0.045 - fleck * 0.22, (0.1, 0, -0.1))
    s.h = fl * 0.10 + fib * 0.04
    s.rough = 0.98 + 0 * fl
    return s


# name -> (builder, texture size, seed)
SETS = {
    "concrete": (concrete, 1024, 11), "asphalt": (asphalt, 1024, 12), "pavement": (pavement, 1024, 13),
    "brick": (brick, 1024, 14), "block": (block, 1024, 15), "plaster": (plaster, 1024, 16),
    "paint": (paint, 1024, 17), "rust": (rust, 1024, 18), "oxide": (oxide, 512, 18), "steel": (steel, 512, 19),
    "panel": (panel, 1024, 20), "corrugated": (corrugated, 1024, 21), "wood": (wood, 1024, 22),
    "plank": (plank, 1024, 23), "rubber": (rubber, 512, 24), "tarp": (tarp, 512, 25),
    "rock": (rock, 1024, 26), "dirt": (dirt, 1024, 27), "sand": (sand, 1024, 28),
    "powder": (powder, 512, 29), "cloth": (cloth, 512, 30), "card": (card, 512, 31),
}


def to_srgb(x):
    x = np.clip(x, 0, 1)
    return np.where(x <= 0.0031308, x * 12.92, 1.055 * x ** (1 / 2.4) - 0.055)


def bake(name):
    fn, n, seed = SETS[name]
    s = fn(Kit(n, seed))
    # Mean brightness of the tinted part is exactly 1, so a palette colour stays that colour.
    w = (1 - s.own)[..., None]
    s.rel = np.where(w > 0.5, s.rel / ((s.rel * w).sum() / (w.sum() * 3)), s.rel)
    gain = float(np.clip(np.percentile(s.rel, 99.6), 1.0, 2.6))
    if s.fixed is not None:
        s.rel = np.clip(s.rel * (s.fixed / s.rel.reshape(-1, 3).mean(0)), 0, 1)
        gain = 1.0
    col = to_srgb(s.rel / gain)
    px = np.array(s.size) / n * 1000.0   # mm per texel
    h = s.h * s.bump
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) / (2 * px[0])
    gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) / (2 * px[1])
    nz = 1 / np.sqrt(1 + gx * gx + gy * gy)
    nrm = np.stack([-gx * nz, gy * nz], -1) * 0.5 + 0.5
    c = np.dstack([col, np.clip(s.own, 0, 1)])
    m = np.dstack([nrm, np.clip(s.rough, 0, 1), np.clip(s.cav, 0, 1)])
    os.makedirs(OUT, exist_ok=True)
    for suffix, a, q in (("c", c, 92), ("n", m, 94)):
        im = Image.fromarray((a * 255 + 0.5).astype(np.uint8), "RGBA")
        im.save(os.path.join(OUT, "%s_%s.webp" % (name, suffix)), quality=q, method=5, exact=True, alpha_quality=95)
    print('\t"%s": [Vector2(%.2f, %.2f), %.3f],' % (name, s.size[0], s.size[1], gain), flush=True)
    return c, m, gain


def main():
    opt = dict(a[2:].split("=", 1) for a in sys.argv[1:] if a.startswith("--") and "=" in a)
    names = opt["only"].split(",") if "only" in opt else list(SETS)
    tiles = []
    for nm in names:
        c, m, gain = bake(nm)
        tiles.append((nm, c, m))
    if "preview" in opt:
        cols = min(4, len(tiles))
        rows = (len(tiles) + cols - 1) // cols
        P = 480
        sheet = Image.new("RGB", (cols * P, rows * P))
        base = {"brick": (0.32, 0.13, 0.09), "asphalt": (0.06, 0.06, 0.065), "paint": (0.05, 0.13, 0.32),
                "panel": (0.12, 0.14, 0.18), "wood": (0.3, 0.19, 0.1), "plank": (0.33, 0.15, 0.06),
                "dirt": (0.2, 0.13, 0.08), "rock": (0.18, 0.16, 0.13), "sand": (0.4, 0.3, 0.18),
                "rubber": (0.03, 0.03, 0.03), "tarp": (0.08, 0.14, 0.1), "rust": (0.2, 0.08, 0.04),
                "card": (0.4, 0.26, 0.14), "powder": (0.3, 0.06, 0.03), "cloth": (0.1, 0.12, 0.2)}
        L = np.array([-0.45, 0.55, 0.70])
        for i, (nm, c, m) in enumerate(tiles):
            lin = np.where(c[..., :3] <= 0.04045, c[..., :3] / 12.92, ((c[..., :3] + 0.055) / 1.055) ** 2.4)
            b = np.array(base.get(nm, (0.25, 0.25, 0.25)))
            a = c[..., 3:4]
            alb = lin * GAINS[nm] * (b * (1 - a) + a)
            nx, ny = m[..., 0] * 2 - 1, m[..., 1] * 2 - 1
            nz = np.sqrt(np.clip(1 - nx * nx - ny * ny, 0, 1))
            lit = np.clip(nx * L[0] + ny * L[1] + nz * L[2], 0, 1) / 0.70 * (0.7 + 0.3 * m[..., 3])
            im = Image.fromarray((to_srgb(alb * lit[..., None] * 1.15) * 255).astype(np.uint8))
            sheet.paste(im.resize((P - 6, P - 6), Image.LANCZOS if "full" not in opt else Image.NEAREST), ((i % cols) * P, (i // cols) * P))
            ImageDraw.Draw(sheet).text(((i % cols) * P + 6, (i // cols) * P + 6), nm, fill=(255, 255, 0))
        sheet.save(opt["preview"], quality=90)


GAINS = {}
_bake = bake


def bake(name):   # noqa: F811 (remembers the gain for the preview)
    r = _bake(name)
    GAINS[name] = r[2]
    return r


if __name__ == "__main__":
    main()
