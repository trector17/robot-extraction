"""Common field-swappable weapon trunnion. Reversible for either shoulder."""

from workshop import (
    accent,
    black,
    bolt,
    ceramic,
    copper,
    cos,
    cyl,
    glow,
    graphite,
    ivory,
    paint,
    pi,
    plate,
    red,
    ring,
    rubber,
    sin,
    stencil,
)


def coupling(serial):
    plate((0, 0, 0.002), (0.367, 0.493, 0.396), graphite, 0.017, 0.063, 0)
    plate((0, -0.198, 0), (0.374, 0.167, 0.368), ivory, 0.011, 0.057)
    plate((0, -0.278, 0), (0.326, 0.056, 0.311), rubber, 0.008, 0.047)
    plate((0, -0.31, 0.046), (0.251, 0.023, 0.146), accent, 0.006, 0.027)
    plate((0, -0.325, 0.046), (0.221, 0.019, 0.12), black, 0.004, 0.024)
    for i in range(3):
        plate((0, -0.337, 0.009 + 0.037 * i), (0.183, 0.011, 0.014), glow if i == 2 else accent, 0, 0.005)
    for side in (-1, 1):
        bolt(0.114 * side, -0.307, -0.095, 1, -1, 0.013)
        # Mirrored service plates allow the same part to change arms.
        for x, r, d, m in [
            (0.201, 0.191, 0.087, rubber),
            (0.236, 0.165, 0.038, accent),
            (0.26, 0.149, 0.037, black),
            (0.281, 0.112, 0.021, paint),
        ]:
            cyl((side * x, 0, 0), r, d, m, 0, 0.002, 20)
        ring((side * 0.255, 0, 0), 0.155, 0.009, copper, 0, 24)
        for k in range(6):
            a = pi * k / 3
            bolt(side * 0.278, 0.131 * cos(a), 0.131 * sin(a), 0, side, 0.011)
        plate((side * 0.292, 0, 0), (0.003, 0.185, 0.064), graphite, 0, 0.012, 0)
        stencil(serial, (side * 0.294, 0, 0), 0.061, ceramic, "side" if side > 0 else "other")
    plate((0, -0.31, -0.107), (0.151, 0.026, 0.042), red, 0.003, 0.009)
    plate((0, -0.087, 0.193), (0.282, 0.287, 0.047), black, 0.006, 0.031, 2)
    for i in range(4):
        plate((0, -0.188 + i * 0.046, 0.217), (0.19, 0.022, 0.014), accent, 0.002)
