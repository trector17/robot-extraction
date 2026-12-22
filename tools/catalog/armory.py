"""Shared tooling for shoulder modules. +Y is downrange, distances in metres.

The assembly stays reversible. Fire animation operates the moving parts,
never the shoulder or the firing point (except for multi-barrel rotors).
"""

from math import cos, pi, sin, tau

import kit as k
from workshop import (
    accent,
    arc,
    black,
    bolt,
    brass,
    copper,
    cyl,
    glass,
    glow,
    graphite,
    hose,
    ivory,
    joint,
    light,
    mount,
    paint,
    plate,
    prism,
    red,
    ring,
    rubber,
    sleeve,
    strut,
    trim,
)

SIDES = (-1, 1)


def action(y, x, z, travel=True):
    """Operating handle, cover and port. The slot accommodates full travel."""
    for s in SIDES:
        plate((s * x, y - 0.047, z), (0.019, 0.241, 0.078), rubber, 0.004, 0.022, 0)
        strut((s * (x + 0.007), y - 0.164, z), (s * (x + 0.007), y + 0.067, z), 0.011, graphite, 8)
    mount(joint("Slide" if travel else "Punch", (0, y, z)))
    for s in SIDES:
        plate((s * (x + 0.014), 0, 0), (0.024, 0.123, 0.052), brass, 0.003, 0.012, 0)
        cyl((s * (x + 0.032), 0.01, 0), 0.017, 0.052, trim, 0, 0, 12)
        plate((s * (x + 0.054), 0.014, 0), (0.018, 0.052, 0.045), black, 0.002, 0.008, 0)
    mount()


def block(length, width=0.32, height=0.291, z=0.021, coat=ivory, work=True):
    """Breech with paired cheek plates and a removable top cover."""
    y = 0.163 + length * 0.5
    x = width * 0.5
    plate((0, y, z), (width, length, height), black, 0.011, 0.049)
    plate((0, y, z + height * 0.447), (width * 0.918, length * 0.929, height * 0.203), coat, 0.007, 0.048, 2)
    for s in SIDES:
        plate((s * x, y, z), (0.031, length * 0.835, height * 0.737), coat, 0.006, 0.028, 0)
        for t in SIDES:
            bolt(s * (x + 0.016), y + length * 0.337 * t, z + height * 0.186, 0, s, 0.011)
        for i in range(4):
            plate(
                (s * (x + 0.017), y + (0.21 - 0.068 * i) * length, z - height * 0.18),
                (0.008, 0.029, height * 0.192),
                accent,
                0.001,
                0.004,
                0,
                rot=(0.357, 0, 0),
            )
        hose(
            [
                (s * 0.146, 0.145, -0.116),
                (s * (x + 0.025), 0.289, z - height * 0.417),
                (s * (x + 0.021), 0.159 + length * 0.823, z - height * 0.375),
                (s * x, 0.111 + length, z - 0.051),
            ],
            0.012,
            copper if s > 0 else rubber,
        )
    if work:
        action(y + 0.057, x + 0.017, z + height * 0.085)
    return 0.163 + length


def rail(y, z, d, n=7, w=0.133):
    plate((0, y, z), (w * 0.859, d, 0.043), graphite, 0.004, 0.013)
    for i in range(n):
        plate((0, y + d * ((i + 0.5) / n - 0.5), z + 0.024), (w, d * 0.588 / n, 0.022), accent, 0.002, 0.005)


def scope(y, z, r, length, hood=True):
    # Dual-end optical tube. Threaded elevation drum and two split rings.
    for s in SIDES:
        t = y + s * length * 0.276
        plate((0, t, z - r * 0.937), (r * 1.189, 0.06, r * 0.964), black, 0.004, 0.013)
        sleeve((0, t, z), 0.714 * r, r, 0.051, paint, 1, 20, 0.003)
        bolt(0, t, z + r, 2, 1, 0.009)
    cyl((0, y, z), 0.763 * r, length, graphite, 1, 0.002, 24)
    for s in SIDES:
        t = y + s * 0.497 * length
        cyl((0, t - 0.043 * s, z), r, 0.084, accent, 1, 0.003, 20)
        cyl((0, t, z), r * 0.948, 0.057, black, 1, 0.003, 24)
        cyl((0, t + 0.029 * s, z), r * 0.811, 0.015, glass, 1, 0, 24)
        ring((0, t + 0.038 * s, z), r * 0.651, r * 0.074, glow, 1, 24)
        cyl((r * 0.219, t + 0.041 * s, z + r * 0.29), r * 0.13, 0.011, light, 1, 0, 10)
    if hood:
        arc((0, y + length * 0.48, z), r * 0.964, r * 1.148, 0.12, pi - 0.12, 0.164, ivory, 1, 12, 0.003)
    cyl((0, y, z + r * 0.796), r * 0.519, r * 0.706, brass, 2, 0.003, 14)
    cyl((0, y, z + r * 1.162), r * 0.423, r * 0.133, black, 2, 0, 12)


def clip(y, width=0.16, h=0.246, d=0.164, sweep=0.054, z=-0.076, coat=paint):
    plate((0, y, z), (width + 0.055, d + 0.046, 0.119), graphite, 0.009, 0.029, 2)
    prism(
        (0, y, z),
        [(-d * 0.5, 0.02), (d * 0.5, 0.02), (sweep + d * 0.511, -h), (sweep - d * 0.511, -h)],
        width,
        black,
        0.007,
        0,
    )
    plate((0, y + sweep, z - h), (width + 0.035, d + 0.026, 0.043), coat, 0.005, 0.019, 2)
    for s in SIDES:
        for i in (-1, 0, 1):
            path = [(width * 0.501 * s, y + i * d * 0.26 + sweep * t, z - h * t) for t in (0.254, 0.849)]
            strut(*path, 0.008, trim if i else brass, 6)
        plate((width * 0.504 * s, y + sweep * 0.28, z - h * 0.37), (0.011, d * 0.789, 0.027), red, 0.001, 0.007, 0)


def drum(y, z, r, width=0.307, material=paint, live=False):
    """Ribbed side-loading magazine or winch."""
    cyl((0, y, z), r, width, graphite, 0, 0.004, 20)
    if live:
        mount(joint("DriveXDrum", (0, y, z)))
        y = z = 0
    for i in range(12):
        a = tau * i / 12
        plate(
            (0, y + r * cos(a), z + r * sin(a)),
            (width * 0.835, 0.019, r * 0.319),
            material,
            0.003,
            0.008,
            0,
            rot=(a, 0, 0),
        )
    for s in SIDES:
        cyl((width * 0.5 * s, y, z), r * 1.041, 0.035, ivory, 0, 0.004, 20)
        k.dial(((width * 0.494 + 0.019) * s, y, z), 0.807 * r, 0, s, False, 6, material)
    if live:
        mount()


def pipe(x, start, end, z, r, wall=0.32, mat=graphite, seg=20):
    """Continuous, genuinely hollow bore with a recessed black throat."""
    length = end - start
    bore = r * (1 - wall)
    sleeve((x, start + 0.5 * length, z), bore, r, length, mat, 1, seg, 0)
    cyl((x, start + 0.061 * length, z), bore, 0.042, rubber, 1, 0, seg)
    sleeve((x, end - 0.012, z), bore * 0.973, r * 1.067, 0.024, trim, 1, seg, 0.002)
    sleeve((x, end - 0.029, z), r * 0.981, r * 1.127, 0.014, black, 1, seg, 0)


def brake(x, y, z, r, n=6, length=0.184, mat=black):
    """Segmented muzzle brake. The inner tube shows through open ports."""
    for t, w, m in ((0.87, 0.043, accent), (0.527, 0.014, mat), (0.182, 0.034, mat), (0.081, 0.013, trim)):
        sleeve((x, y - t * length, z), r * 0.62, r, w, m, 1, 16, 0.002)
    for i in range(n):
        a = tau * i / n
        arc(
            (x, y - 0.5 * length, z),
            r * 0.731,
            r * 0.981,
            a - 1.42 / n,
            a + 1.42 / n,
            length * 0.716,
            mat,
            1,
            3,
            0.002,
        )


def jacket(y, z, r, length, material=paint, n=5, x=0):
    """Threaded fins under a four-piece removable handguard."""
    for i in range(n):
        cyl(
            (x, y + length * ((i + 0.5) / n - 0.5), z),
            r * 0.846,
            length * 0.42 / n,
            copper if i in (0, n - 1) else accent,
            1,
            0.001,
            16,
        )
    for i in range(4):
        a = pi * 0.25 + i * pi * 0.5
        arc((x, y, z), r * 0.868, r, a - 0.524, a + 0.524, length, material, 1, 5, 0.003)
    for s in SIDES:
        sleeve((x, y + s * length * 0.5, z), r * 0.586, r * 1.047, 0.031, black, 1, 16, 0.002)


def belt(x, y, z, n=6):
    """Linked brass casings along a bowed feed."""
    for i in range(n):
        d = i / (n - 1)
        xx = x - 0.022 * cos(d * tau) + 0.025 * sin(d * pi)
        h = z - 0.041 * i
        cyl((xx, y, h), 0.019, 0.133, brass, 1, 0, 10)
        cyl((xx, y - 0.057, h), 0.022, 0.013, copper, 1, 0, 10)
        k.flare((xx, y + 0.106, h), (xx, y + 0.059, h), 0.018, trim, 6)
        plate((xx, y - 0.013, h), (0.048, 0.035, 0.046), graphite, 0.001, 0.007)


def chain(start, end, n, span, link, material=trim, x=0, z=0):
    """Interlinked oblong steel loops down the weapon's axis."""
    step = (end - start) / n
    reach = step * 0.5 - span * 0.433
    for i in range(n):
        at = start + (i + 0.5) * step
        axis = 2 if i % 2 else 0
        for s in SIDES:
            theta = 0 if s > 0 else pi
            begin = theta if axis == 2 else theta - pi * 0.5
            arc(
                (x, at + s * reach, z),
                span - link,
                span + link,
                begin,
                begin + pi,
                link * 2,
                material,
                axis,
                7,
                0.002,
            )
            dx = span * s if axis == 2 else 0
            dz = span * s if axis == 0 else 0
            strut((x + dx, at - reach, z + dz), (x + dx, at + reach, z + dz), link * 1.016, material, 6)
