"""Launch tubes, shell feeders, line throwers and retrieval winches."""

from math import cos, sin, tau

import armory as a
import kit as k
from armory import SIDES
from workshop import (
    accent,
    black,
    bolt,
    brass,
    copper,
    cyl,
    glow,
    graphite,
    hose,
    ivory,
    lathe,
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


def build(p, end):
    tag = p["id"]
    if tag == "hailstorm_pod":
        vertical(end)
    elif tag in ("magpie_rack", "flock_pod", "skyhammer_launcher"):
        pod(tag, end)
    elif p["model"] == "flak":
        flak(tag, end[1])
    elif p["model"] == "grapple" or tag == "hook_harpoon":
        grapple(tag, end[1])
    else:
        raise KeyError(tag)


def rocket(x, y, z, r, loaded=True, seg=16):
    # The firing cell is always open. Its neighbors show capped warheads.
    sleeve((x, y - 0.094, z), r * 0.709, r, 0.188, graphite, 1, seg, 0.002)
    sleeve((x, y - 0.013, z), r * 0.702, r * 1.028, 0.026, trim, 1, seg, 0.002)
    cyl((x, y - 0.152, z), r * 0.827, 0.024, rubber, 1, 0, seg)
    if loaded:
        cyl((x, y - 0.069, z), r * 0.641, 0.104, ivory, 1, 0.002, seg)
        k.flare((x, y + 0.027, z), (x, y - 0.031, z), r * 0.613, red, seg)
        ring((x, y - 0.027, z), r * 0.574, 0.004, brass, 1, seg)
    else:
        ring((x, y - 0.041, z), r * 0.698, 0.006, glow, 1, seg)


def vertical(end):
    # Twelve upwards-facing cells and the open lid for bank A. A primer
    # block slides in the chassis below the box, leaving every tube fixed.
    x, y, z = end
    a.block(0.42, 0.435, 0.319, -0.031)
    plate((0, 0.366, 0.299), (0.557, 0.609, 0.418), ivory, 0.014, 0.047, 2)
    for h, m in ((0.154, black), (0.475, paint)):
        plate((0, 0.366, h), (0.59, 0.631, 0.066), m, 0.009, 0.051, 2)
    plate((0, 0.366, 0.518), (0.558, 0.591, 0.081), graphite, 0.006, 0.047, 2)
    for i in range(4):
        xx = x - i * x * 2 / 3
        for j in range(3):
            yy = y + j * 0.178
            plate((xx, yy, 0.552), (0.122, 0.152, 0.046), black, 0.004, 0.019, 2)
            sleeve((xx, yy, z - 0.019), 0.041, 0.056, 0.038, trim, 2, 14, 0.002)
            if i == 0 and j == 0:
                cyl((xx, yy, z - 0.034), 0.043, 0.01, rubber, 2, 0, 14)
                ring((xx, yy, z - 0.013), 0.041, 0.004, glow, 2, 16)
                plate(
                    (xx, yy - 0.066, z + 0.048), (0.106, 0.019, 0.137), paint, 0.004, 0.013, 1, rot=(0.235, 0, 0)
                )
                cyl((xx, yy - 0.051, z), 0.01, 0.106, accent, 0, 0, 12)
            else:
                cyl((xx, yy, z - 0.011), 0.039, 0.021, ivory, 2, 0, 14)
                k.flare((xx, yy, z + 0.023), (xx, yy, z - 0.001), 0.027, red, 10)
    for s in SIDES:
        k.marker((s * 0.283, 0.373, 0.369), "VLS / 12", 0.279, 0, s)
        k.hazard((s * 0.282, 0.369, 0.241), 0.396, 0.074, 7, 0, s)
        for t in SIDES:
            k.ram((s * 0.274, 0.373 + t * 0.213, 0.138), (s * 0.274, 0.373 + t * 0.231, 0.471), 0.022, graphite)
        plate((s * 0.221, 0.676, 0.319), (0.079, 0.023, 0.199), black, 0.003, 0.017)
        bolt(s * 0.22, 0.689, 0.389, r=0.011)
        bolt(s * 0.22, 0.689, 0.25, r=0.011)
    k.vent((0, 0.673, 0.312), 0.296, 0.201, 6, 1, 1, trim, True)


def pod(tag, end):
    _, y, z = end
    if tag == "skyhammer_launcher":
        a.block(0.443, 0.406, 0.353, -0.008)
        a.pipe(0, 0.486, y - 0.114, 0, 0.211, 0.239, graphite)
        lathe(
            (0, 0, 0),
            [(0.075, -0.303), (0.142, -0.297), (0.222, -0.51), (0.217, -0.559), (0.184, -0.56), (0.067, -0.354)],
            paint,
            1,
            24,
            0.003,
        )
        ring((0, -0.557, 0), 0.203, 0.014, trim, 1, 24)
        a.jacket(0.826, 0, 0.255, 0.391, ivory, 7)
        for s in SIDES:
            plate((s * 0.231, 1, 0.044), (0.065, 0.54, 0.167), paint, 0.006, 0.048, 0)
            k.vent((s * 0.265, 1, 0.053), 0.403, 0.14, 4, 0, s, trim, True)
            k.ram((s * 0.164, 0.326, -0.141), (s * 0.164, 1.134, -0.144), 0.039, accent)
        for t in (1.189, 1.281, 1.357):
            sleeve((0, t, 0), 0.202, 0.229, 0.044, trim if t != 1.281 else black, 1, 20, 0.002)
        lathe(
            (0, 0, 0),
            [(0.014, 1.232), (0.149, 1.224), (0.151, 1.361), (0.095, 1.442), (0.019, y)],
            ivory,
            1,
            24,
            0.002,
        )
        k.flare((0, y, 0), (0, y - 0.097, 0), 0.124, red, 16)
        a.scope(0.481, 0.315, 0.067, 0.393, False)
        return
    nine = tag == "magpie_rack"
    a.block(0.337, 0.404, 0.323, -0.049, paint, False)
    plate((0, y - 0.351, 0.058), (0.555, 0.503, 0.524 if nine else 0.506), black, 0.015, 0.066)
    plate((0, y - 0.188, 0.058), (0.578, 0.106, 0.551), ivory, 0.008, 0.061)
    for s in SIDES:
        x = 0.256 * s
        plate((x, y - 0.391, 0.052), (0.069, 0.466, 0.473), paint, 0.009, 0.041, 0)
        k.vent((s * 0.292, y - 0.392, 0.148), 0.342, 0.129, 4, 0, s, trim, True)
        for j in SIDES:
            bolt(s * 0.292, y - 0.396 + j * 0.176, 0.049, 0, s, 0.011)
    a.action(y - 0.335, 0.291, -0.047)
    if nine:
        for i in (-1, 0, 1):
            for j in (-1, 0, 1):
                rocket(i * 0.164, y, z + 0.162 * j, 0.078, i != 0 or j != 0)
        k.hazard((0, y - 0.39, 0.323), 0.417, 0.127, 8, 2)
    else:
        for s in SIDES:
            for j in (0, 1):
                rocket(0.14 * s, y, z + j * 0.249, 0.112, s < 0 or j > 0)
            strut((s * 0.208, 0.196, 0.144), (s * 0.196, 0.807, 0.246), 0.021, trim)
        a.rail(0.544, 0.326, 0.373, 7)
        k.dial((0, y - 0.148, 0.033), 0.052, 1, 1, True, 4)


def flak(tag, y):
    if tag == "flak_tosser":
        a.block(0.406, 0.357, 0.321, 0.009, paint)
        a.pipe(0, 0.451, y, 0, 0.151, 0.215)
        for i in range(5):
            sleeve((0, 0.592 + 0.052 * i, 0), 0.147, 0.189, 0.026, trim if i % 2 else black, 1, 16, 0.002)
        a.brake(0, y, 0, 0.193, 8, 0.224, black)
        # The shell elevator and fins make the round barrel read from above.
        prism(
            (0, 0.357, 0.216),
            [(-0.087, -0.119), (0.087, -0.119), (0.169, 0.137), (-0.169, 0.137)],
            0.296,
            ivory,
            0.007,
        )
        plate((0, 0.357, 0.35), (0.357, 0.314, 0.048), graphite, 0.006, 0.024, 2)
        for i in range(-1, 2):
            cyl((i * 0.099, 0.367, 0.368), 0.041, 0.268, brass, 1, 0.003, 12)
            cyl((i * 0.099, 0.496, 0.368), 0.043, 0.033, red, 1, 0.001, 12)
        for s in SIDES:
            k.fins((s * 0.154, 0.711, -0.114), 0.281, -0.142, -0.117, 0.045, 4, 0, s, paint)
            k.hazard((s * 0.123, 0.375, 0.239), 0.214, 0.075, 5, 0, s)
    elif tag == "skyburst_quad":
        a.block(0.396, 0.405, 0.331, 0.011)
        plate((0, 0.563, 0.029), (0.649, 0.077, 0.553), ivory, 0.007, 0.085, 1, rot=(-0.104, 0, 0))
        plate((0, 0.594, 0.034), (0.532, 0.052, 0.493), black, 0.005, 0.064)
        for s in SIDES:
            for t in SIDES:
                x = 0.121 * s
                z = 0.121 * t
                a.pipe(x, 0.611, y, z, 0.071, 0.291, graphite, 16)
                for yy in (0.677, 0.84, 0.919):
                    sleeve((x, yy, z), 0.063, 0.093, 0.041, paint if yy == 0.84 else trim, 1, 14, 0.002)
                bolt(0.274 * s, 0.602, 0.191 * t, r=0.014)
            k.ram((s * 0.19, 0.164, -0.138), (s * 0.264, 0.527, -0.163), 0.031, brass)
            plate((s * 0.292, 0.563, 0.046), (0.042, 0.094, 0.184), paint, 0.005, 0.016)
        k.hazard((0, 0.606, 0.28), 0.35, 0.051, 7)
        k.dial((0, 0.611, 0), 0.067, 1, 1, True, 5)
        a.drum(0.327, -0.153, 0.136, 0.344)
    else:
        a.block(0.403, 0.383, 0.369, 0.006, paint)
        cyl((0, 0.591, 0), 0.316, 0.296, black, 1, 0.008, 6)
        for i in range(7):
            t = tau * i / 6
            r = 0.179 if i else 0
            x, z = r * cos(t), r * sin(t)
            sleeve((x, y - 0.103, z), 0.076, 0.106, 0.19, brass, 1, 6, 0.003)
            rocket(x, y, z, 0.084, i != 0, 12)
        for i in range(6):
            t = (i + 0.5) * tau / 6
            xx = 0.255 * cos(t)
            zz = 0.255 * sin(t)
            plate(
                (xx, 0.592, zz), (0.074, 0.374, 0.238), paint if i % 2 else ivory, 0.007, 0.037, 0, rot=(0, -t, 0)
            )
            plate((xx * 1.147, 0.594, zz * 1.147), (0.014, 0.213, 0.027), glow, 0.002, 0.004, 0, rot=(0, -t, 0))
            bolt(xx, 0.785, zz, r=0.013)
        a.rail(0.391, 0.223, 0.238, 5)
        a.scope(0.29, 0.328, 0.066, 0.297, False)


def grapple(tag, y):
    king = tag == "kingfisher_grapple"
    anchor = tag == "the_undertow"
    winch = tag == "winch_grapple"
    a.block(0.418, 0.327, 0.279, 0.026, ivory, False)
    a.drum(0.439, -0.134, 0.178 if anchor else 0.147, 0.356, paint, True)
    for s in SIDES:
        k.ram((s * 0.139, 0.289, 0.084), (s * 0.102, 0.876, 0.029), 0.032, graphite)
        hose(
            [
                (s * 0.114, 0.315, 0.151),
                (s * 0.152, 0.494, 0.187),
                (s * 0.128, 0.715, 0.139),
                (s * 0.096, 0.871, 0.014),
            ],
            0.012,
            copper,
        )
        plate((s * 0.132, 0.394, 0.066), (0.103, 0.312, 0.089), paint, 0.007, 0.042, 0)
        for yy in (0.316, 0.489):
            bolt(s * 0.184, yy, 0.068, 0, s, 0.011)
    if anchor:
        # A folded salvage anchor with a real alternating-link cable.
        sleeve((0, 0.64, 0), 0.083, 0.163, 0.23, black, 1, 16, 0.004)
        ring((0, 0.754, 0), 0.125, 0.019, brass, 1, 24)
        a.chain(0.735, 1.231, 6, 0.045, 0.013, brass)
        for s in SIDES:
            strut((s * 0.107, 0.697, -0.015), (s * 0.097, 1.206, 0.011), 0.017, accent)
        sleeve((0, 1.184, 0), 0.047, 0.109, 0.097, paint, 1, 12, 0.004)
        cyl((0, 1.406, 0), 0.06, 0.438, graphite, 1, 0.005, 8)
        cyl((0, 1.311, 0), 0.037, 0.443, brass, 2, 0.003, 12)
        for s in SIDES:
            p = [
                (1.65, 0.01),
                (1.592, 0.194),
                (1.428, 0.329),
                (1.482, 0.373),
                (1.247, 0.389),
                (1.353, 0.196),
                (1.377, 0.247),
                (1.502, 0.139),
                (1.535, 0.035),
            ]
            prism((0, 0, 0), [(v, s * h) for v, h in p], 0.13, paint, 0.007, 0)
            prism(
                (0, 0, 0),
                [(v, s * h) for v, h in [(1.371, 0.291), (1.408, 0.36), (1.258, 0.377)]],
                0.146,
                trim,
                0.003,
                0,
            )
            strut((0, 1.592, s * 0.079), (0, 1.376, s * 0.296), 0.018, copper)
            k.dial((s * 0.051, 1.568, 0), 0.07, 0, s, True, 5)
            cyl((0, 1.311, s * 0.227), 0.052, 0.061, trim, 2, 0.004, 10)
        k.flare((0, y, 0), (0, 1.548, 0), 0.083, brass, 7)
        return
    a.pipe(0, 0.393, 0.889, 0, 0.097, 0.241, black)
    for i in range(5):
        sleeve((0, 0.594 + 0.05 * i, 0), 0.089, 0.126, 0.029, accent if i % 2 == 0 else paint, 1, 14, 0.002)
    if winch:
        cyl((0, 0.932, 0), 0.056, 0.298, trim, 1, 0.002, 16)
        cyl((0, 1.033, 0), 0.097, 0.155, paint, 1, 0.003, 12)
        k.flare((0, y, 0), (0, 1.08, 0), 0.067, brass, 6)
        for i in range(3):
            u = tau * i / 3
            # Hook geometry in its own local plane.
            pts = [
                (0.984, 0.071),
                (1.146, 0.203),
                (1.071, 0.289),
                (0.864, 0.216),
                (0.994, 0.195),
                (1.056, 0.183),
                (0.969, 0.126),
            ]
            prism((0, 0, 0), pts, 0.056, ivory, 0.006, 0, rot=(0, u, 0))
            strut((0.069 * sin(u), 1.157, 0.069 * cos(u)), (0.205 * sin(u), 1.056, 0.205 * cos(u)), 0.019, brass)
    else:
        # Split barbs, spring-loaded cable guides and a pointed spear.
        a.scope(0.399, 0.252, 0.063, 0.318, False)
        cyl((0, (0.851 + y - 0.136) * 0.5, 0), 0.039, y - 0.852 - 0.107, trim, 1, 0.002, 12)
        k.flare((0, y, 0), (0, y - 0.297, 0), 0.093, glow if king else trim, 6)
        for s in SIDES:
            pts = [(y - 0.413, 0.042 * s), (y - 0.169, 0.029 * s), (y - 0.421, 0.174 * s), (y - 0.364, 0.091 * s)]
            prism((0, 0, 0), pts, 0.064, paint if king else brass, 0.006, 0)
            if king:
                pts = [
                    (s * x, t)
                    for x, t in ((0.085, 0.806), (0.136, 0.778), (0.309, 1.204), (0.275, 1.351), (0.134, 1.117))
                ]
                prism((0, 0, 0), pts, 0.077, ivory, 0.007, 2)
                strut((s * 0.141, 0.903, 0.046), (s * 0.274, 1.269, 0.046), 0.011, glow)
                k.ram((s * 0.099, 0.768, -0.046), (s * 0.256, 1.261, -0.046), 0.024, brass)
            else:
                hose(
                    [
                        (s * 0.158, 0.493, -0.201),
                        (s * 0.074, 0.921, -0.175),
                        (s * 0.053, 1.257, -0.124),
                        (0, 1.431, -0.018),
                    ],
                    0.014,
                    rubber,
                )
        if not king:
            k.spring((0, 0.926, 0), (0, 1.336, 0), 0.047, 0.009, 10, brass)
