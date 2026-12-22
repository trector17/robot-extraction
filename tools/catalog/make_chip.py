"""Internal AI boards, cartridges, logic arrays and crystalline processors.

These are inventory models. The chip never adds a silhouette to the hull.
"""

from math import cos, pi, sin, tau

import kit as k
from workshop import (
    accent,
    arc,
    black,
    bolt,
    brass,
    ceramic,
    copper,
    cyl,
    glass,
    glow,
    graphite,
    hose,
    ivory,
    joint,
    lathe,
    light,
    mount,
    paint,
    plate,
    prism,
    red,
    ring,
    rubber,
    sleeve,
    stencil,
    strut,
    trim,
    yellow,
)

SIDES = (-1, 1)


def trace(path, mat=brass):
    for a, b in zip(path, path[1:]):
        strut((*a, 0.015), (*b, 0.015), 0.0018, mat, 5)
    cyl((*path[-1], 0.016), 0.005, 0.004, trim, 2, 0, 8)


def chip(x, y, scale=1):
    """Surface mount logic with gull-wing leads and a pin one mark."""
    plate((x, y, 0.023), (0.048 * scale, 0.063 * scale, 0.02), rubber, 0.003, 0.006, 2)
    for s in SIDES:
        for i in range(4):
            plate(
                (x + s * 0.027 * scale, y + 0.014 * scale * (i - 1.5), 0.019), (0.014, 0.006, 0.008), trim, 0.001
            )
    cyl((x - 0.013 * scale, y + 0.016 * scale, 0.033), 0.004, 0.003, ceramic, 2, 0, 8)


def board(tag, tier):
    """Populate an actual printed circuit on both sides of the card."""
    cut = [0.012, 0.018, 0.048, 0.024, 0.073, 0.033, 0.087][tier]
    width = [0.447, 0.473, 0.51, 0.459, 0.546, 0.539, 0.563][tier]
    depth = [0.341, 0.343, 0.367, 0.403, 0.404, 0.393, 0.431][tier]
    plate((0, 0, -0.007), (width, depth, 0.023), black, 0.004, cut, 2)
    plate((0, 0, 0.006), (width - 0.007, depth - 0.006, 0.016), ivory, 0.003, cut, 2)
    # Two banks of edge contacts with a real key gap.
    for s in SIDES:
        y = -depth * 0.5
        plate((s * 0.086, y - 0.012, 0), (0.155, 0.064, 0.023), ivory, 0.002, 0.009, 2)
        for i in range(7):
            x = s * (0.024 + 0.021 * i)
            plate((x, y - 0.018, 0.001), (0.016, 0.047, 0.029), brass, 0.002, 0.004, 2)
            trace(
                [(x, y + 0.009), (x, y + 0.019), (x * 0.863, y + 0.037), (x * 0.86, -0.094)],
                copper if i % 3 == 1 else brass,
            )
        # Gold test pads carry signal down either side of the die.
        for i in range(5):
            x = s * (width * 0.488 - 0.029 - i * 0.014)
            t = 0.069 + i * 0.012
            trace(
                [(s * 0.079, 0.04 + i * 0.01), (s * 0.126, 0.04 + i * 0.01), (x, t), (x, depth * 0.5 - 0.049)],
                brass,
            )
        for t in SIDES:
            x = s * (width * 0.5 - 0.049)
            y = t * (depth * 0.5 - 0.053)
            ring((x, y, 0.015), 0.014, 0.004, copper, 2, 14)
            bolt(x, y, 0.019, 2, 1, 0.011)
        for i in (-1, 0, 1):
            x = s * (0.104 + i * 0.027)
            plate((x, 0.134, 0.022), (0.018, 0.034, 0.016), graphite, 0.002, 0.003, 2)
            plate((x, 0.135, 0.032), (0.014, 0.017, 0.006), glow if i <= 0 else brass, 0.001)
        # The underside is visible when the chip is tilted in the bench.
        plate((s * 0.081, 0, -0.026), (0.112, 0.209, 0.023), graphite, 0.004, 0.015, 2)
        for i in range(9):
            plate((s * 0.141, 0.02 * (i - 4), -0.025), (0.029, 0.011, 0.016), accent, 0.001)
        for i in range(5):
            cyl((s * 0.167, (i - 2) * 0.031, -0.02), 0.008, 0.007, brass, 2, 0, 8)
        for j in range(3):
            at = (j - 1) * 0.052
            strut((s * 0.137, at, -0.025), (s * 0.214, at + 0.012, -0.021), 0.003, copper, 5)
    plate((0, 0, -0.04), (0.091, 0.184, 0.017), black, 0.003, 0.021, 2)
    for t in SIDES:
        bolt(0, 0.065 * t, -0.049, 2, -1, 0.011)
    # Die catalog number is read with contacts down.
    label = "".join(a[0] for a in tag.split("_")).upper()
    label_y = 0.137 if tier < 3 else depth * 0.5 - 0.024
    plate((0, label_y, 0.022), (0.131, 0.039, 0.017), rubber, 0.002, 0.006, 2)
    stencil(f"{label}/{tier}{len(tag)%10}", (0, label_y, 0.032), 0.037, ceramic, "board")
    if tier < 2:
        for s in SIDES:
            chip(s * 0.161, 0.05)
            chip(s * 0.161, -0.044, 0.92)
            plate((s * 0.206, 0.006, 0.025), (0.024, 0.157, 0.026), paint, 0.002, 0.005, 2)
            for i in range(6):
                plate((s * 0.206, (i - 2.5) * 0.024, 0.04), (0.016, 0.012, 0.005), accent, 0.001)
        plate((0, 0, 0.026), (0.22, 0.214, 0.031), rubber, 0.005, 0.017, 2)
        plate((0, 0, 0.042), (0.206, 0.198, 0.014), paint, 0.003, 0.025, 2)
        plate((0, 0, 0.05), (0.187, 0.183, 0.014), black, 0.003, 0.022, 2)
        for i in range(9):
            for s in SIDES:
                plate((s * 0.111, 0.019 * (i - 4), 0.026), (0.024, 0.011, 0.013), trim, 0.001)
    elif tier == 2:
        for s in SIDES:
            for i in range(3):
                x = 0.17 * s
                y = (i - 1) * 0.069
                cyl((x, y, 0.034), 0.026, 0.052, graphite, 2, 0.002, 12)
                ring((x, y, 0.056), 0.024, 0.004, paint, 2, 16)
                cyl((x, y, 0.063), 0.021, 0.006, trim, 2, 0, 12)
                plate((x, y, 0.067), (0.029, 0.005, 0.003), rubber, 0.001, rot=(0, 0, i * 0.584))
            chip(s * 0.218, 0.021, 0.73)
            plate((s * 0.219, -0.051, 0.028), (0.038, 0.051, 0.034), brass, 0.004, 0.008, 2)
        cyl((0, 0, 0.037), 0.126, 0.05, black, 2, 0.004, 12)
        sleeve((0, 0, 0.052), 0.101, 0.13, 0.023, trim, 2, 12, 0.002)
        ring((0, 0, 0.064), 0.107, 0.004, glow, 2, 28)
    elif tier == 3:
        plate((0, -0.009, 0.036), (0.419, 0.269, 0.052), paint, 0.008, 0.028, 2)
        for s in SIDES:
            x = s * 0.167
            plate((x, 0, 0.052), (0.084, 0.314, 0.054), black, 0.006, 0.019, 2)
            for j in range(8):
                plate(
                    (x, (j - 3.5) * 0.031, 0.08), (0.072, 0.018, 0.019), trim if j % 3 else brass, 0.002, 0.005, 2
                )
            for j in SIDES:
                bolt(x, j * 0.137, 0.081, 2, 1, 0.01)
        plate((0, 0, 0.049), (0.234, 0.219, 0.051), ivory, 0.005, 0.02, 2)
        plate((0, 0, 0.078), (0.214, 0.203, 0.013), rubber, 0.002, 0.019, 2)
        plate((0, -0.121, 0.065), (0.166, 0.023, 0.011), glass, 0.002, 0.004, 2)
        for j in range(5):
            plate(((j - 2) * 0.028, -0.121, 0.074), (0.019, 0.011, 0.009), glow, 0.001)
    elif tier == 4:
        # Mirrored processor banks, ribbon traces fan out from the center.
        for s in SIDES:
            for j in SIDES:
                x = s * 0.188
                y = j * 0.063
                plate((x, y, 0.036), (0.112, 0.114, 0.044), black, 0.004, 0.022, 2)
                plate((x, y, 0.059), (0.086, 0.085, 0.029), paint, 0.003, 0.016, 2)
                plate((x, y, 0.076), (0.064, 0.061, 0.013), glass, 0.002, 0.014, 2)
                cyl((x, y, 0.085), 0.021, 0.011, glow, 2, 0, 6)
                for m in range(4):
                    strut(
                        (s * 0.109, j * (0.021 + m * 0.012), 0.054),
                        (s * 0.153, j * (0.033 + m * 0.014), 0.07),
                        0.004,
                        brass,
                        6,
                    )
        cyl((0, 0, 0.039), 0.132, 0.055, graphite, 2, 0.005, 8)
        cyl((0, 0, 0.068), 0.123, 0.023, ivory, 2, 0.003, 8)
        ring((0, 0, 0.074), 0.112, 0.006, brass, 2, 28)
        chip(0, -0.131, 0.679)
    elif tier == 5:
        plate((0, 0, 0.032), (0.52, 0.233, 0.037), graphite, 0.004, 0.039, 2)
        for s in SIDES:
            x = 0.182 * s
            prism(
                (x, 0, 0.063),
                [
                    (s * u, v)
                    for u, v in (
                        (-0.064, -0.121),
                        (0.004, -0.174),
                        (0.078, -0.086),
                        (0.076, 0.096),
                        (0.02, 0.164),
                        (-0.064, 0.11),
                    )
                ],
                0.081,
                paint,
                0.006,
                2,
            )
            k.vent((x, 0, 0.107), 0.105, 0.163, 6, 2, 1, graphite, True)
            for j in SIDES:
                bolt(x, j * 0.109, 0.105, 2, 1, 0.011)
                strut((s * 0.096, j * 0.066, 0.066), (s * 0.126, j * 0.132, 0.053), 0.008, copper)
        cyl((0, 0, 0.043), 0.138, 0.054, black, 2, 0.005, 16)
        for i in range(12):
            t = i * tau / 12
            arc((0, 0, 0.074), 0.106, 0.139, t + 0.037, t + 0.494, 0.036, trim if i % 2 else paint, 2, 3, 0.002)
        ring((0, 0, 0.075), 0.107, 0.006, glow, 2, 32)
    else:
        # Faceted ceramic cradle and polished high-voltage rails.
        for s in SIDES:
            for j in (-1, 0, 1):
                x = s * (0.236 - 0.023 * abs(j))
                y = j * 0.085
                cyl((x, y, 0.041), 0.043, 0.062, graphite, 2, 0.004, 6)
                sleeve((x, y, 0.069), 0.026, 0.042, 0.019, brass, 2, 6, 0.002)
                k.flare((x, y, 0.131 - abs(j) * 0.024), (x, y, 0.067), 0.026, glow, 6)
            k.ram((s * 0.146, -0.146, 0.06), (s * 0.146, 0.137, 0.06), 0.019, paint)
            hose(
                [
                    (s * 0.127, -0.109, 0.039),
                    (s * 0.183, -0.114, 0.104),
                    (s * 0.183, 0.093, 0.102),
                    (s * 0.126, 0.114, 0.041),
                ],
                0.008,
                trim,
            )
        cyl((0, 0, 0.041), 0.157, 0.055, paint, 2, 0.005, 12)
        cyl((0, 0, 0.067), 0.142, 0.053, black, 2, 0.006, 12)
        ring((0, 0, 0.096), 0.133, 0.006, brass, 2, 36)
        for i in range(8):
            t = (i + 0.5) * tau / 8
            bolt(0.119 * cos(t), 0.119 * sin(t), 0.096, 2, 1, 0.008)
    return (0.058, 0.058, 0.062, 0.086, 0.081, 0.071, 0.096)[tier]


def build(p):
    tag = p["id"]
    tier = p["tier"]
    z = board(tag, tier)
    # Each signature gets its own real relief on the processor package.
    mount(joint("Die", (0, 0, z)))
    motif(p.get("look", "") if tag != "umbral_daemon" else "array_eclipse")
    mount()


def relief(points, m=trim, h=0.028, z=0.003, b=0.002):
    prism((0, 0, z + h * 0.5), [(x * 0.001, y * 0.001) for x, y in points], h, m, b, 2)


def motif(look):
    series, style = look.split("_", 1)
    if style == "tape":
        plate((0, 0, 0.006), (0.135, 0.123, 0.025), graphite, 0.003, 0.016, 2, rot=(0, 0, 0.161))
        for s in SIDES:
            plate(
                (0, 0, 0.024),
                (0.027, 0.192, 0.009),
                black if s < 0 else yellow,
                0.002,
                0.004,
                2,
                rot=(0, 0, s * 0.81),
            )
        hose(
            [
                (-0.072, 0.047, 0.034),
                (-0.033, 0.012, 0.034),
                (-0.053, -0.014, 0.034),
                (0.011, -0.033, 0.034),
                (0.016, -0.087, 0.034),
            ],
            0.004,
            rubber,
            False,
        )
        bolt(0.055, 0.061, 0.023, 2, 1, 0.009)
    elif style == "fan":
        sleeve((0, 0, 0.013), 0.071, 0.087, 0.04, accent, 2, 24, 0.002)
        ring((0, 0, 0.03), 0.077, 0.004, glow, 2, 24)
        k.fan((0, 0, 0.021), 0.073, 2, 1, 7)
    elif style == "crate":
        plate((0, 0, 0.017), (0.148, 0.138, 0.044), paint, 0.005, 0.016, 2)
        plate((0, 0, 0.041), (0.118, 0.109, 0.014), graphite, 0.003, 0.012, 2)
        for s in SIDES:
            plate((0, 0, 0.054), (0.026, 0.148, 0.011), brass, 0.002, 0.005, 2, rot=(0, 0, s * 0.746))
            for j in SIDES:
                bolt(0.063 * s, 0.058 * j, 0.04, 2, 1, 0.007)
    elif style == "magnet":
        twin = series == "array"
        for x in (-0.046, 0.046) if twin else (0,):
            r = 0.043 if twin else 0.076
            arc((x, -0.014, 0.019), r * 0.501, r, pi, tau, 0.041, trim if twin else red, 2, 12, 0.003)
            for s in SIDES:
                xx = x + s * r * 0.749
                plate((xx, 0.018, 0.019), (r * 0.493, 0.073, 0.041), paint if twin else red, 0.002, 0.005, 2)
                plate((xx, 0.066, 0.019), (r * 0.493, 0.028, 0.041), glow if twin else trim, 0.002, 0.004, 2)
                if twin:
                    for i in range(3):
                        plate((xx, 0.012 + 0.014 * i, 0.038), (0.026, 0.006, 0.009), brass, 0.001)
    elif style == "knuckle":
        for i in range(4):
            x = (i - 1.5) * 0.04
            plate((x, 0.016, 0.021), (0.036, 0.088, 0.049), trim, 0.006, 0.013, 2)
            bolt(x, 0.027, 0.045, 2, 1, 0.008)
        plate((-0.014, -0.039, 0.021), (0.13, 0.063, 0.044), brass, 0.006, 0.019, 2)
        plate((-0.057, -0.019, 0.053), (0.071, 0.032, 0.027), trim, 0.005, 0.011, 2, rot=(0, 0, -0.428))
    elif style == "trigger":
        relief([(-77, 66), (68, 66), (79, 28), (-11, 28), (-42, -67), (-82, -67), (-54, 21)])
        relief([(-72, 54), (64, 54), (63, 41), (-59, 41)], brass, 0.011, 0.029)
        arc((0.037, 0.021, 0.014), 0.046, 0.059, pi, pi * 1.56, 0.027, glow, 2, 9, 0.002)
        bolt(-0.057, -0.047, 0.032, 2, 1, 0.008)
    elif style == "tripwire":
        # Four trip points are connected by a tensioned filament.
        for s in SIDES:
            for j in SIDES:
                cyl((s * 0.062, j * 0.061, 0.016), 0.018, 0.043, trim, 2, 0.002, 12)
                bolt(s * 0.062, j * 0.061, 0.038, 2, 1, 0.009)
            strut((s * 0.062, -0.061, 0.026), (-s * 0.062, 0.061, 0.026), 0.006, red if s > 0 else brass)
        k.dial((0, 0, 0.014), 0.041, 2, 1, True)
    elif style in ("shield", "ward"):
        relief([(-83, 56), (0, 87), (83, 56), (72, -32), (0, -95), (-72, -32)], trim, 0.031)
        relief([(-64, 47), (0, 68), (64, 47), (56, -24), (0, -74), (-56, -24)], paint, 0.017, 0.033)
        if style == "shield":
            plate((0, 0, 0.052), (0.023, 0.118, 0.011), trim, 0.002, 0.007, 2)
            plate((0, 0.022, 0.054), (0.091, 0.021, 0.011), trim, 0.002, 0.006, 2)
        else:
            k.dial((0, 0.001, 0.048), 0.049, 2, 1, False, 6, brass)
            ring((0, 0, 0.074), 0.061, 0.004, glow, 2, 24)
            for s in SIDES:
                strut((s * 0.075, 0.069, 0.038), (s * 0.104, 0.096, 0.108), 0.012, brass)
                k.flare((s * 0.113, 0.122, 0.151), (s * 0.102, 0.092, 0.096), 0.018, light, 5)
    elif style == "wing":
        for i in range(4):
            y = i * 0.029 - 0.057
            prism(
                (0, y, 0.018 + i * 0.006),
                [(-0.078, 0.038), (0.033 + 0.017 * i, 0.031), (0.004 + 0.016 * i, -0.003), (-0.061, -0.006)],
                0.023,
                trim if i % 2 else paint,
                0.003,
                2,
                rot=(0, 0, 0.263),
            )
        k.dial((-0.051, -0.027, 0.048), 0.029, 2, 1, True)
    elif style in ("spring", "coil"):
        coil = style == "coil"
        if coil:
            for i in range(3):
                r = 0.034 + i * 0.024
                ring((0, 0, 0.017 + i * 0.013), r, 0.009, copper, 2, 24)
            cyl((0, 0, 0.029), 0.021, 0.063, glow, 2, 0.004, 16)
            for s in SIDES:
                strut((s * 0.061, -0.053, 0.041), (s * 0.043, 0.059, 0.027), 0.006, trim)
        else:
            k.spring((0, -0.071, 0.041), (0, 0.071, 0.041), 0.038, 0.008, 5, trim)
            for s in SIDES:
                cyl((0, s * 0.074, 0.041), 0.048, 0.023, brass, 1, 0.003, 16)
    elif style in ("flame", "pyre"):
        if style == "pyre":
            for s in SIDES:
                for j in SIDES:
                    k.flare((0.074 * s, 0.052 * j, 0.111), (0.067 * s, 0.043 * j, 0.008), 0.024, trim, 6)
            ring((0, 0, 0.017), 0.089, 0.009, brass, 2, 24)
        relief(
            [
                (-12, 91),
                (28, 52),
                (39, 26),
                (59, 47),
                (74, -6),
                (47, -67),
                (0, -86),
                (-51, -56),
                (-66, -12),
                (-41, 47),
                (-33, 11),
            ],
            paint,
            0.041,
        )
        relief([(1, 43), (37, -23), (5, -71), (-33, -34)], glow, 0.014, 0.042)
    elif style == "claw":
        for s in SIDES:
            relief(
                [
                    (s * x, y)
                    for x, y in ((0, 36), (47, 61), (86, 15), (64, -48), (37, -68), (52, 9), (31, 29), (0, 18))
                ],
                trim,
            )
        k.flare((0, -0.019, 0.068), (0, -0.019, 0.003), 0.041, glow, 5)
        k.dial((0, 0.047, 0.011), 0.039, 2, 1, False, 4)
    elif style == "valve":
        plate((0, 0, 0.009), (0.184, 0.062, 0.03), brass, 0.004, 0.009, 2)
        ring((0, 0, 0.04), 0.069, 0.012, red, 2, 28)
        for i in range(4):
            t = tau * i / 4
            strut((0, 0, 0.038), (0.07 * cos(t), 0.07 * sin(t), 0.038), 0.008, trim)
        k.dial((0, 0, 0.022), 0.036, 2, 1, False)
    elif style in ("lens", "eye"):
        if style == "eye":
            for s in SIDES:
                relief(
                    [
                        (-101, 0),
                        (-46, 57 * s),
                        (0, 77 * s),
                        (46, 57 * s),
                        (101, 0),
                        (74, 0),
                        (29, 38 * s),
                        (-29, 38 * s),
                        (-74, 0),
                    ],
                    brass,
                )
            k.flare((0, 0.001, 0.148), (0, 0, 0.021), 0.05, glow, 7)
            ring((0, 0, 0.088), 0.088, 0.007, trim, 2, 24)
        else:
            k.dial((0, 0, 0.009), 0.083, 2, 1, True, 7)
            for i in range(4):
                t = tau * i / 4
                plate(
                    (0.077 * cos(t), 0.077 * sin(t), 0.041), (0.043, 0.008, 0.007), ceramic, 0.001, rot=(0, 0, t)
                )
    elif series == "cart" or style == "bolt":
        cartridge(style, series)
    else:
        advanced(style)


def cartridge(style, series):
    if style == "anvil":
        relief(
            [
                (-89, 52),
                (94, 52),
                (71, 16),
                (37, 3),
                (27, -26),
                (73, -49),
                (73, -72),
                (-65, -72),
                (-65, -49),
                (-27, -28),
                (-39, 14),
                (-89, 27),
            ],
            trim,
        )
        plate((-0.019, 0.057, 0.025), (0.164, 0.029, 0.046), graphite, 0.003, 0.008, 2)
        for s in SIDES:
            bolt(s * 0.018, -0.005, 0.031, 2, 1, 0.009)
    elif style == "bolt":
        if series == "array":
            for s in SIDES:
                arc(
                    (0, 0, 0.021),
                    0.074,
                    0.09,
                    (-0.981 if s > 0 else pi - 0.981),
                    (0.981 if s > 0 else pi + 0.981),
                    0.026,
                    trim,
                    2,
                    11,
                    0.002,
                )
            for j in range(8):
                a = tau * j / 8
                cyl((0.084 * cos(a), 0.084 * sin(a), 0.034), 0.011, 0.012, brass, 2, 0, 8)
        relief(
            [(3, 86), (53, 86), (15, 16), (64, 16), (-33, -94), (-12, -15), (-62, -15)],
            glow if series == "array" else brass,
            0.037,
        )
    elif style == "fangs":
        for s in SIDES:
            relief([(s * x, y) for x, y in [(65, 34), (32, 66), (-5, 47), (8, 6), (31, -11), (67, -81)]], trim)
            k.flare((s * 0.061, -0.079, 0.027), (s * 0.028, 0.026, 0.033), 0.026, ceramic)
            bolt(0.033 * s, 0.037, 0.036, 2, 1, 0.009)
        plate((0, 0.056, 0.051), (0.139, 0.037, 0.026), paint, 0.003, 0.008, 2)
    elif style == "gear":
        for x, y, r, n, m in ((0.031, 0.019, 0.055, 9, trim), (-0.048, -0.038, 0.035, 6, brass)):
            sleeve((x, y, 0.024), r * 0.456, r, 0.037, m, 2, 18, 0.002)
            for i in range(n):
                t = tau * i / n
                plate(
                    (x + r * cos(t), y + r * sin(t), 0.026),
                    (0.023, 0.024, 0.042),
                    m,
                    0.002,
                    0.003,
                    2,
                    rot=(0, 0, t),
                )
            bolt(x, y, 0.009, 2, 1, 0.013)
    elif style == "shoe":
        relief([(-76, 46), (-3, 53), (31, 3), (82, -18), (87, -53), (-77, -53)], paint, 0.031)
        plate((0, -0.051, 0.041), (0.167, 0.026, 0.031), trim, 0.003, 0.008, 2)
        for i in range(3):
            plate(
                (-0.024 + i * 0.021, 0.023 - i * 0.019, 0.036),
                (0.05, 0.013, 0.013),
                brass,
                0.002,
                0.005,
                2,
                rot=(0, 0, 0.473),
            )
    else:
        raise KeyError(style)


def advanced(style):
    if style == "drop":
        relief([(0, 96), (66, -4), (62, -47), (29, -76), (-18, -80), (-56, -52), (-64, -8)], red, 0.028)
        k.flare((0, 0.016, 0.09), (0, -0.028, 0.032), 0.046, glow, 7)
        ring((0, -0.028, 0.038), 0.051, 0.005, brass, 2, 24)
    elif style == "wall":
        for i in range(3):
            for j in range(3):
                x = (j - 1) * 0.054 + 0.011 * (i % 2 * 2 - 1)
                plate(
                    (x, (i - 1) * 0.044, 0.026),
                    (0.051, 0.039, 0.047),
                    trim if (i + j) % 3 else paint,
                    0.003,
                    0.006,
                    2,
                )
        for i in range(3):
            plate(((i - 1) * 0.058, 0.074, 0.026), (0.034, 0.024, 0.044), brass, 0.002, 0.004, 2)
    elif style == "eclipse":
        cyl((0, 0, 0.012), 0.087, 0.026, glow, 2, 0.003, 28)
        cyl((0.017, 0.012, 0.031), 0.079, 0.028, graphite, 2, 0.004, 28)
        ring((0.017, 0.012, 0.047), 0.066, 0.006, paint, 2, 24)
        for i in range(6):
            t = tau * i / 6
            k.flare((0.064 * cos(t), 0.064 * sin(t), 0.092), (0.04 * cos(t), 0.04 * sin(t), 0.039), 0.016, trim, 5)
    elif style == "snow":
        for i in range(6):
            t = tau * i / 6
            strut((0, 0, 0.026), (0.098 * cos(t), 0.098 * sin(t), 0.026), 0.009, trim, 6)
            for s in SIDES:
                strut(
                    (0.042 * cos(t), 0.042 * sin(t), 0.026),
                    (0.077 * cos(t + s * 0.394), 0.077 * sin(t + s * 0.394), 0.026),
                    0.007,
                    glow,
                    6,
                )
        k.flare((0, 0, 0.114), (0, 0, 0.019), 0.034, light, 6)
    elif style == "ghost":
        relief(
            [
                (-71, -69),
                (-71, 32),
                (-46, 66),
                (0, 78),
                (44, 65),
                (71, 28),
                (71, -66),
                (38, -42),
                (0, -75),
                (-34, -42),
            ],
            trim,
            0.037,
        )
        for s in SIDES:
            plate((s * 0.034, 0.019, 0.041), (0.028, 0.051, 0.014), rubber, 0.003, 0.009, 2)
            plate((s * 0.034, 0.019, 0.05), (0.012, 0.021, 0.008), glow, 0.002, 0.004, 2)
        for i in range(3):
            plate((-0.082 + i * 0.012, 0.067 - i * 0.019, 0.056), (0.079, 0.008, 0.009), paint, 0.001)
    elif style == "dish":
        lathe(
            (0, 0, 0.006),
            [(0.016, 0.015), (0.089, 0.074), (0.093, 0.063), (0.052, 0.025), (0.013, -0.008)],
            trim,
            2,
            24,
        )
        ring((0, 0, 0.076), 0.089, 0.007, brass, 2, 24)
        for i in range(3):
            t = i * tau / 3
            strut((0.066 * cos(t), 0.066 * sin(t), 0.057), (0, 0, 0.115), 0.006, accent, 6)
        cyl((0, 0, 0.107), 0.017, 0.034, glow, 2, 0.002, 12)
    elif style == "halo":
        for i in range(3):
            ring((0, 0, 0.028 + 0.041 * i), 0.093 - i * 0.015, 0.008, glow if i == 2 else brass, 2, 24)
        for i in range(7):
            t = tau * i / 7
            k.flare(
                (0.059 * cos(t), 0.059 * sin(t), 0.177), (0.093 * cos(t), 0.093 * sin(t), 0.009), 0.013, trim, 5
            )
        k.flare((0, 0, 0.199), (0, 0, 0.018), 0.048, glass, 6)
        ring((0, 0, 0.015), 0.053, 0.006, light, 2, 24)
    else:
        raise KeyError(style)
