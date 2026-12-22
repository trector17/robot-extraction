"""Procedural powder coating, shared by all six parts, in panel UV space."""

from math import cos, sin

import bpy
import numpy as np


def make(folder):
    N = 2048
    rng = np.random.default_rng(81)
    v, u = np.mgrid[:N, :N].astype("f") / N

    def noise(f, g=None):
        g = g or f
        a = rng.standard_normal((g, f), dtype="f")
        x = u * f
        y = v * g
        i = x.astype("i")
        j = y.astype("i")
        x = x - i.astype("f")
        y = y - j.astype("f")
        x = x * x * (3 - 2 * x)
        y = y * y * (3 - 2 * y)
        return (1 - y) * ((1 - x) * a[j, i] + x * a[j, (i + 1) % f]) + y * (
            (1 - x) * a[(j + 1) % g, i] + x * a[(j + 1) % g, (i + 1) % f]
        )

    def texture(name, arr):
        t = bpy.data.images.new(name, N, N, alpha=False, float_buffer=False)
        t.colorspace_settings.name = "Non-Color"
        val = np.ones((N, N, 4), dtype="f")
        val[:, :, :3] = np.clip(arr, 0.0, 1.0)
        t.pixels.foreach_set(val.ravel())
        t.filepath_raw = str(folder / (name + ".png"))
        t.file_format = "PNG"
        t.save()
        bpy.data.images.remove(t)

    grain = noise(550)
    med = noise(85)
    dust = noise(11)
    q = noise(27) * 0.32 + noise(60) * 0.22 + noise(175) * 0.17 + grain * 0.12
    edge = np.minimum.reduce([u, v, 1 - u, 1 - v])
    scuff = np.clip((q + 1.21 * np.exp(-edge * 39) - 1.11) * 10, 0, 1)
    scratch = np.zeros_like(u)
    for _ in range(1300):
        x, y = rng.integers(N, size=2)
        length = int(min(230, 4 + rng.exponential(34)))
        a = rng.uniform(-1, 1) + rng.choice([0, 0, 0, 1.57])
        p = np.arange(length)
        scratch[(y + sin(a) * p).astype(int) % N, (x + cos(a) * p).astype(int) % N] = rng.random() * 0.88
    scuff = np.maximum(scuff, scratch)
    grime = np.clip(-q + dust * 0.23 - 0.18, 0, 0.97)
    stain = 0.019 * grain + 0.022 * med + 0.027 * dust - 0.21 * grime + 0.012 * noise(170, 6)
    # Dark residue pools around panel boundaries and irregular clusters of
    # chips. The sharp cuts in the coat expose the brighter steel below.
    stain -= 0.135 * np.exp(-edge * 16) * np.clip(noise(16) + 0.86, 0, 1)
    # Multiply against any paint colour. Channels G, B on the packed map
    # contain the roughness and exposed metal masks respectively.
    albedo = 0.978 + stain - 0.54 * scuff
    texture("enamel_wear", albedo[:, :, None])
    rm = np.stack(
        [np.ones_like(u), 0.83 + stain * 1.8 + grain * 0.025 + med * 0.03 - 0.25 * scuff, 0.18 + scuff * 0.74],
        axis=2,
    )
    texture("enamel_rm", np.round(rm * 63) / 63)
    dy, dx = np.gradient(grain * 0.039 + med * 0.104 - 0.36 * scuff + noise(1000) * 0.014)
    texture("enamel_normal", np.round(np.stack([0.5 - dx, 0.5 - dy, np.ones_like(dx)], 2) * 127) / 127)

    # Mill marks, broad oxidised smudges and radial machining lines. This
    # tile also breaks up large bare-metal faces on the blade and wheel hubs.
    r = np.sqrt((u - 0.5) ** 2 + (v - 0.5) ** 2)
    brushing = noise(17, 855) * 0.037 + np.sin(r * 2210) * 0.023
    alloy = 0.931 + brushing + 0.036 * noise(8) + 0.038 * med + 0.023 * grain - 0.16 * grime - 0.31 * scratch
    texture("alloy", np.round(alloy[:, :, None] * 127) / 127)
