"""Piston tools, swing weapons and cutting machinery."""

from math import cos, pi, sin, tau

import armory as a
import kit as k
from armory import SIDES
from make_core import globe, tank
from make_legs import shoe_pose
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


def build(p, end):
    tag = p["id"]
    model = p["model"]
    y = end[1]
    if model == "hammer":
        hammer(tag, y)
    elif model in {"club", "mace"} or tag == "chain_whip":
        bludgeon(tag, y)
    elif model in {"fist", "ram", "prod"}:
        driver(tag, y)
    elif model == "claw":
        claws(tag, y)
    elif model in {"cleaver", "blade"}:
        edge(tag, y)
    elif model == "drill":
        boring(tag, y)
    elif model in {"chainsaw", "saw"}:
        saw(tag, y)
    else:
        raise KeyError(tag)


def socket(coat=paint):
    cyl((0, 0.256, 0), 0.159, 0.126, black, 1, 0.006, 12)
    cyl((0, 0.331, 0), 0.164, 0.083, coat, 1, 0.005, 12)
    cyl((0, 0.386, 0), 0.138, 0.054, graphite, 1, 0.004, 16)
    ring((0, 0.363, 0), 0.154, 0.009, trim, 1, 20)
    for i in range(6):
        t = tau * i / 6
        bolt(0.114 * cos(t), 0.416, 0.114 * sin(t), r=0.013)
    for s in SIDES:
        hose(
            [
                (s * 0.159, 0.148, -0.082),
                (s * 0.202, 0.253, -0.068),
                (s * 0.179, 0.318, -0.048),
                (s * 0.147, 0.339, -0.032),
            ],
            0.017,
            rubber if s < 0 else copper,
        )


def haft(end, r=0.082, material=graphite, actuator=True):
    socket()
    cyl((0, (end + 0.291) * 0.5, 0), r, end - 0.291, material, 1, 0.004, 12)
    for t in (0.476, 0.533, end - 0.113):
        sleeve((0, t, 0), r * 0.943, r * 1.268, 0.047, brass if t == 0.533 else black, 1, 14, 0.002)
    if actuator:
        for s in SIDES:
            k.ram((s * 0.109, 0.388, 0), (s * 0.085, end - 0.029, 0), 0.031, black)
        # Slide two protective cuffs along the fixed piston rods.
        mount(joint("Punch", (0, 0.589, 0)))
        sleeve((0, 0, 0), r * 1.065, 0.136, 0.121, paint, 1, 12, 0.003)
        ring((0, 0.035, 0), 0.136, 0.009, trim, 1, 20)
        for s in SIDES:
            bolt(s * 0.136, 0, 0, 0, s, 0.012)
        mount()


def saw(tag, y):
    if tag == "comp_snip_saw":
        socket()
        for s in SIDES:
            x = s * 0.071
            plate((x, 0.516, 0), (0.057, 0.384, 0.129), paint, 0.006, 0.063, 0)
            k.dial((s * 0.098, 0.648, 0), 0.074, 0, s, False, 6)
        arc((0, 0.648, 0), 0.25, 0.282, 0.843, pi - 0.209, 0.101, ivory, 0, 16, 0.005)
        mount(joint("DriveXSnip", (0, 0.648, 0)))
        sleeve((0, 0, 0), 0.093, 0.213, 0.032, accent, 0, 32, 0.002)
        for i in range(18):
            t = i * tau / 18
            pts = [
                (r * cos(t + u), r * sin(t + u))
                for r, u in ((0.194, 0), (0.247, 0.031), (0.254, 0.251), (0.204, 0.176))
            ]
            prism((0, 0, 0), pts, 0.033, trim, 0.002, 0)
        for i in range(5):
            t = i * tau / 5
            plate(
                (0, 0.064 * cos(t), 0.064 * sin(t)),
                (0.026, 0.129, 0.039),
                graphite,
                0.003,
                0.011,
                0,
                rot=(t, 0, 0),
            )
            bolt(0.019, 0.177 * cos(t), 0.177 * sin(t), 0, 1, 0.012)
        mount()
        return
    twin = tag == "grandmother_engine"
    leech = tag == "bloodletter"
    a.block(0.374, 0.341, 0.302, 0.033, paint if leech else ivory, False)
    if twin:
        # V-twin engine with finned cylinders, plugs and header pipes.
        for s in SIDES:
            x = 0.169 * s
            strut((x * 0.41, 0.296, 0.093), (x, 0.311, 0.331), 0.067, accent, 12)
            for i in range(5):
                plate(
                    (x * (0.626 + 0.076 * i), 0.301, 0.159 + i * 0.033),
                    (0.183, 0.187, 0.022),
                    graphite,
                    0.003,
                    0.018,
                    2,
                    rot=(0, s * 0.384, 0),
                )
            cyl((x, 0.314, 0.34), 0.037, 0.105, ceramic, 2, 0.003, 10)
            hose([(x, 0.314, 0.396), (s * 0.099, 0.212, 0.375), (s * 0.071, 0.182, 0.216)], 0.012, red)
            hose(
                [
                    (x, 0.257, 0.176),
                    (s * 0.258, 0.36, 0.032),
                    (s * 0.234, 0.418, -0.115),
                    (s * 0.147, 0.328, -0.221),
                ],
                0.037,
                copper,
            )
            plate((s * 0.154, 0.386, -0.226), (0.143, 0.238, 0.097), black, 0.007, 0.033, 0)
            k.vent((s * 0.228, 0.388, -0.227), 0.154, 0.074, 3, 0, s, brass, True)
        for i, x in enumerate((-0.101, 0.101)):
            saw_bar(x, 0.536, y, 0.123, 26, "AB"[i], False)
    else:
        if leech:
            # Crimson siphon lines draw from the lower heel into the reservoir.
            tank(0, 0.381, 0.021, 0.144, 0.575, glass, 7)
            for s in SIDES:
                hose(
                    [
                        (s * 0.127, 0.371, -0.205),
                        (s * 0.203, 0.597, -0.196),
                        (s * 0.147, 0.792, -0.159),
                        (s * 0.069, 0.845, -0.126),
                    ],
                    0.021,
                    red,
                )
                arc((0.081 * s, 1.172, -0.507), 0.64, 0.723, 0.985, 2.406, 0.058, paint, 0, 19, 0.005)
                k.flare((s * 0.086, 1.661, 0.077), (s * 0.082, 1.494, 0.078), 0.062, trim, 4)
                strut((s * 0.17, 0.357, 0.069), (s * 0.083, 0.754, 0.053), 0.039, brass)
        else:
            # Hinged chain brake, perforated chain guard and pull handle.
            for s in SIDES:
                k.vent((s * 0.185, 0.387, 0.067), 0.17, 0.117, 4, 0, s, accent)
                k.ram((s * 0.154, 0.402, -0.072), (s * 0.093, 0.747, -0.061), 0.029, graphite)
            hose(
                [(-0.162, 0.343, 0.096), (-0.188, 0.379, 0.289), (0.177, 0.379, 0.289), (0.162, 0.343, 0.096)],
                0.023,
                accent,
                False,
            )
            strut((-0.095, 0.379, 0.289), (0.095, 0.379, 0.289), 0.032, rubber)
            plate((0, 0.591, 0.163), (0.379, 0.079, 0.204), paint, 0.008, 0.053, 1, rot=(-0.36, 0, 0))
            k.hazard((0, 0.618, 0.219), 0.297, 0.055, 5, 1, -1)
        saw_bar(0, 0.531, y, 0.146, 24, "C", leech)


def saw_bar(x, start, end, r, count, code, leech):
    """Use the same closed path as a tracked undercarriage. Every cutter
    link instances a single surface and travels independently of the bar."""
    finish = end - r - 0.028
    center = (start + finish) * 0.5
    run = (finish - start) * 0.5
    width = 0.061 if code != "C" else 0.083
    plate((x, center, 0), (width, 2 * run, r * 1.81), graphite, 0.004)
    for t in (start, finish):
        cyl((x, t, 0), r * 0.913, width, graphite, 0, 0.003, 24)
        for s in SIDES:
            k.dial((x + s * width * 0.498, t, 0), r * 0.691, 0, s, leech, 4, paint)
    for s in SIDES:
        side = x + s * width * 0.5
        plate((side, center, 0), (0.013, 2 * run - 0.111, r * 1.426), ivory, 0.003, 0.038, 0)
        plate((side + s * 0.008, center, -0.008), (0.008, 2 * run - 0.196, r * 0.564), black, 0.002, 0.024, 0)
        if leech:
            plate((side + s * 0.013, center, -0.011), (0.005, 2 * run - 0.241, 0.021), red, 0.001, 0.006, 0)
        else:
            k.marker((side + s * 0.014, center, -0.007), "V2 / 66" if code != "C" else "RIP / 42", 0.232, 0, s)
        for y in (start + 0.156, finish - 0.156):
            bolt(side + s * 0.009, y, 0, 0, s, 0.011)
    chain = joint("Chain" + code, (x, center, 0))
    inc = (run * 4 + tau * r) / count
    node = joint("Shoe" + code + "00", (0, -run, r), chain)
    mount(node)
    plate((0, 0, -0.004), (width * 1.17, inc * 0.937, 0.033), graphite, 0.002, 0.011, 0)
    prism(
        (0, 0, 0),
        [(-inc * 0.391, 0.012), (0.197 * inc, 0.012), (0.406 * inc, 0.047), (-0.124 * inc, 0.042)],
        width * 1.169,
        trim,
        0.002,
        0,
    )
    cyl((0, -inc * 0.246, -0.003), 0.009, width * 1.217, brass, 0, 0, 8)
    mount()
    for i in range(1, count):
        y, z, angle = shoe_pose(i * inc, run, r)
        k.replicate(node, code + "00", code + f"{i:02d}", (0, y, z), (angle, 0, 0))


def auger(x, z, start, end, r, reverse=False):
    """Tapered helical cutting flights on a separate driven spindle."""
    from workshop import obj

    node = joint("DriveYBitReverse" if reverse else "DriveYBit", (x, start, z))
    mount(node)
    d = end - start
    n = 56
    k.flare((0, d, 0), (0, 0.013, 0), r * 0.738, graphite, 16)
    for step in range(2):
        vertices = []
        for i in range(n + 1):
            f = i / n
            t = step * pi + f * tau * 2.416 * (-1 if reverse else 1)
            for width, dy in ((0.5, -0.062), (1, -0.024), (1.02, 0.012), (0.5, 0.051)):
                radius = r * width * (1 - f * 0.881)
                vertices.append((radius * cos(t), d * (0.057 + 0.861 * f + dy * (1 - 0.73 * f)), radius * sin(t)))
        faces = [(0, 1, 2, 3), tuple(4 * n + j for j in range(4))]
        for i in range(n):
            for j in range(4):
                u = i * 4 + j
                v = i * 4 + (j + 1) % 4
                faces.append((u, v, v + 4, u + 4))
        obj(vertices, faces, (0, 0, 0), trim if not step else accent, 0.001, "Flight")
        for i in range(0, n, 5):
            u = i * 4
            strut(vertices[u + 1], vertices[u + 5], r * 0.064 * (1 - i * 0.54 / n), brass, 5)
    k.flare((0, d, 0), (0, 0.865 * d, 0), r * 0.211, trim, 6)
    for t, scale, m in ((-0.03, 0.97, black), (-0.001, 1.076, paint), (0.041, 0.886, graphite)):
        cyl((0, t, 0), r * scale, r * 0.234, m, 1, 0.002, 16)
    ring((0, 0.029, 0), r * 0.984, 0.007, glow, 1, 18)
    mount()


def boring(tag, y):
    if tag == "tunnelmouth_excavator":
        a.block(0.491, 0.334, 0.299, 0, paint, False)
        r = 0.423
        center = y - r
        for s in SIDES:
            x = 0.135 * s
            profile = [
                (0.428, -0.11),
                (0.635, -0.195),
                (1.303, -0.101),
                (1.374, 0),
                (1.29, 0.112),
                (0.607, 0.157),
                (0.41, 0.111),
            ]
            prism((x, 0, 0), profile, 0.077, ivory, 0.009, 0)
            k.ram((s * 0.179, 0.403, -0.11), (s * 0.16, 1.229, -0.067), 0.042, brass)
            k.dial((s * 0.171, center, 0), 0.111, 0, s, True, 6, paint)
            k.hazard((s * 0.176, 0.861, 0.062), 0.388, 0.089, 7, 0, s)
        mount(joint("DriveXBuckets", (0, center, 0)))
        sleeve((0, 0, 0), 0.235, 0.319, 0.167, black, 0, 32, 0.005)
        ring((0, 0, 0), 0.233, 0.024, brass, 0, 32)
        cyl((0, 0, 0), 0.104, 0.259, graphite, 0, 0.003, 16)
        for i in range(10):
            t = i * tau / 10
            strut(
                (0, 0.039 * cos(t), 0.039 * sin(t)),
                (0, 0.291 * cos(t + 0.249), 0.291 * sin(t + 0.249)),
                0.031,
                trim,
                8,
            )
            # Each mining bucket is open on its cutting edge.
            p = [(0.296, -0.056), (0.407, -0.04), (0.424, 0.043), (0.399, 0.081), (0.368, 0.018), (0.291, 0.011)]
            prism((0, 0, 0), p, 0.195, paint, 0.004, 0, rot=(t, 0, 0))
            for s in SIDES:
                prism(
                    (s * 0.093, 0, 0),
                    [(0.293, -0.052), (0.403, -0.031), (0.413, 0.064), (0.306, 0.056)],
                    0.021,
                    accent,
                    0.003,
                    0,
                    rot=(t, 0, 0),
                )
                bolt(s * 0.106, 0.364 * cos(t), 0.364 * sin(t), 0, s, 0.012)
            for j in (-1, 0, 1):
                plate(
                    (j * 0.061, 0.409 * cos(t + 0.155), 0.409 * sin(t + 0.155)),
                    (0.042, 0.026, 0.078),
                    trim,
                    0.003,
                    0.009,
                    0,
                    rot=(t + 0.238, 0, 0),
                )
        mount()
        return
    triple = tag == "mantle_bore"
    a.block(0.394, 0.352, 0.338, 0, ivory, False)
    r = 0.246 if triple else 0.193
    cyl((0, 0.513, 0), r, 0.22, black, 1, 0.006, 12)
    for i in range(4):
        cyl((0, 0.466 + i * 0.044, 0), r + 0.011, 0.024, paint if i % 2 else accent, 1, 0.002, 14)
    for s in SIDES:
        k.ram((s * 0.139, 0.204, 0.109), (s * r, 0.641, 0.084), 0.037, brass)
        k.dial((s * r, 0.483, 0.007), 0.071, 0, s, False, 4)
        hose(
            [
                (s * 0.137, 0.167, -0.104),
                (s * 0.237, 0.286, -0.146),
                (s * 0.216, 0.491, -0.177),
                (s * 0.132, 0.581, -0.089),
            ],
            0.018,
            rubber,
        )
    if triple:
        cyl((0, 0.641, 0), 0.278, 0.083, ivory, 1, 0.007, 12)
        for i in range(3):
            t = i * tau / 3 + pi * 0.5
            x, z = 0.146 * cos(t), 0.146 * sin(t)
            cyl((x, 0.702, z), 0.133, 0.089, graphite, 1, 0.004, 16)
            auger(x, z, 0.768, y if i == 0 else y - 0.054, 0.107, i == 1)
            bolt(0.215 * cos(t + 1.043), 0.685, 0.215 * sin(t + 1.043), r=0.017)
    else:
        k.hazard((0, 0.327, 0.189), 0.254, 0.106, 5, 2)
        auger(0, 0, 0.679, y, 0.187)


def hammer(tag, y):
    # Ferrules and striking faces are separate castings across all four tools.
    gavel = tag == "wardens_gavel"
    night = tag == "nightfall_maul"
    t = y - 0.196
    haft(t, 0.092, black)
    if gavel:
        cyl((0, t, 0), 0.184, 0.594, ivory, 2, 0.007, 16)
        for s in SIDES:
            z = 0.292 * s
            cyl((0, t, z), 0.213, 0.179, paint, 2, 0.009, 16)
            for at, r, m in (
                (0.197, 0.213, brass),
                (0.248, 0.216, brass),
                (0.34, 0.231, trim),
                (0.388, 0.237, black),
            ):
                cyl((0, t, s * at), r, 0.033, m, 2, 0.004, 16)
            for j in range(12):
                u = tau * j / 12
                x = 0.216 * cos(u)
                yy = t + 0.216 * sin(u)
                # The gavel's seal is carved all the way around both bands.
                plate(
                    (x, yy, 0.296 * s), (0.054, 0.012, 0.051), brass, 0.002, 0.011, 1, rot=(0, 0.633, u + pi * 0.5)
                )
                plate(
                    (x * 1.02, t + (yy - t) * 1.02, 0.296 * s),
                    (0.022, 0.013, 0.031),
                    glow,
                    0.001,
                    0.004,
                    1,
                    rot=(0, -0.373, u + pi * 0.5),
                )
                bolt(0.194 * cos(u), t + 0.194 * sin(u), 0.403 * s, 2, s, 0.011)
            k.dial((0, t, s * 0.402), 0.167, 2, s, True, 8, paint)
            k.dial((s * 0.181, t, 0), 0.134, 0, s, False, 7, brass)
            k.ram((s * 0.139, 0.469, -0.062), (s * 0.147, 1.234, -0.088), 0.031, brass)
            for i in range(3):
                plate(
                    (s * 0.121, 0.871 + 0.083 * i, 0.051),
                    (0.046, 0.048, 0.161),
                    paint,
                    0.006,
                    0.014,
                    0,
                    rot=(0.31, 0, 0),
                )
        k.marker((0, y - 0.011, 0), "VI", 0.119, 1, 1, True)
    elif night:
        # Split ram head, plated striking sole with an illuminated honeycomb.
        plate((0, t, -0.011), (0.351, 0.405, 0.48), ivory, 0.014, 0.075, 0)
        plate((0, t, 0.241), (0.313, 0.321, 0.103), paint, 0.007, 0.031, 2)
        for s in SIDES:
            for e in SIDES:
                x = 0.144 * s
                at = t + 0.136 * e
                k.ram((x, at, 0.26), (x, at, -0.331), 0.054, brass)
                bolt(x, at, 0.261, 2, 1, 0.016)
            k.vent((s * 0.177, t, 0.074), 0.176, 0.196, 5, 0, s, trim, True)
            hose(
                [
                    (s * 0.166, 0.525, 0.017),
                    (s * 0.221, 0.786, 0.081),
                    (s * 0.215, 0.931, 0.147),
                    (s * 0.131, t, 0.211),
                ],
                0.021,
                copper,
            )
        plate((0, t, -0.31), (0.456, 0.449, 0.102), graphite, 0.009, 0.058, 2)
        plate((0, t, -0.364), (0.416, 0.408, 0.061), paint, 0.006, 0.036, 2)
        for i in range(7):
            u = tau * i / 6
            r = 0.114 if i else 0
            cyl((r * cos(u), t + r * sin(u), -0.401), 0.061, 0.035, glow, 2, 0.003, 6)
        k.dial((0, y + 0.007, 0), 0.099, 1, 1, True, 6)
    elif tag == "anvil_hammer":
        plate((0, t, -0.037), (0.35, 0.383, 0.441), graphite, 0.014, 0.063, 0)
        plate((0, t, 0.147), (0.32, 0.329, 0.207), paint, 0.011, 0.055, 0)
        k.flare((0, t, 0.423), (0, t, 0.193), 0.147, accent, 8)
        for z, h, w, m in (
            (-0.232, 0.072, 0.323, ivory),
            (-0.273, 0.041, 0.39, black),
            (-0.324, 0.085, 0.431, trim),
        ):
            plate((0, t, z), (w, w, h), m, 0.008, 0.039, 2)
        for s in SIDES:
            k.dial((s * 0.173, t, -0.019), 0.124, 0, s, False, 7)
            k.hazard((s * 0.215, t, -0.324), 0.276, 0.068, 6, 0, s)
            strut((s * 0.143, t - 0.191, 0.051), (s * 0.091, 0.742, 0), 0.026, accent)
        k.vent((0, y - 0.004, -0.009), 0.222, 0.199, 6, 1, 1, trim, True)
    else:
        # Slag vents expose the hot billet between refractory cheek plates.
        plate((0, t, 0), (0.302, 0.328, 0.607), black, 0.009, 0.044)
        for s in SIDES:
            z = 0.234 * s
            cyl((0, t, z), 0.219, 0.18, paint, 2, 0.008, 8)
            for i in range(8):
                u = tau * i / 8
                plate(
                    (0.213 * cos(u), t + 0.213 * sin(u), z),
                    (0.014, 0.058, 0.139),
                    glow,
                    0.002,
                    0.014,
                    0,
                    rot=(0, 0, -u),
                )
            cyl((0, t, 0.321 * s), 0.194, 0.078, graphite, 2, 0.006, 8)
            cyl((0, t, 0.365 * s), 0.162, 0.044, accent, 2, 0.003, 8)
            k.dial((0.151 * s, t, 0), 0.139, 0, s, True, 7, ivory)
            hose([(s * 0.105, 0.461, 0.054), (s * 0.126, 0.803, 0.144), (s * 0.174, 1.018, 0.185)], 0.019, copper)
        k.hazard((0, y - 0.027, 0.006), 0.211, 0.094, 5)


def bludgeon(tag, y):
    if tag == "chain_whip":
        socket()
        # The guide ferrule extends with the arm on a strike. Interlocking
        # chain links connect the handle to a heavy hexagonal end weight.
        cyl((0, 0.483, 0), 0.067, 0.291, black, 1, 0.003, 12)
        mount(joint("Punch", (0, 0.496, 0)))
        sleeve((0, 0, 0), 0.058, 0.094, 0.171, ivory, 1, 12, 0.003)
        for t in (-0.067, 0.067):
            ring((0, t, 0), 0.093, 0.011, brass, 1, 16)
        mount()
        a.chain(0.603, y - 0.149, 10, 0.047, 0.011, trim)
        cyl((0, y - 0.082, 0), 0.116, 0.164, graphite, 1, 0.005, 6)
        sleeve((0, y - 0.054, 0), 0.107, 0.131, 0.043, paint, 1, 6, 0.002)
        k.dial((0, y - 0.011, 0), 0.09, 1, 1, False, 5)
        for i in range(6):
            u = tau * i / 6
            k.flare(
                (0.173 * cos(u), y - 0.08, 0.173 * sin(u)),
                (0.107 * cos(u), y - 0.092, 0.107 * sin(u)),
                0.031,
                brass,
            )
        return
    if tag == "pipe_club":
        haft(0.919, 0.072, accent)
        a.pipe(0, 0.809, y, 0, 0.139, 0.367, graphite, 14)
        for t in (0.894, 1.086, 1.211):
            sleeve((0, t, 0), 0.134, 0.171, 0.049, ivory, 1, 10, 0.002)
            for j in range(5):
                u = tau * j / 5
                strut((0.13 * cos(u), t, 0.13 * sin(u)), (0.192 * cos(u), t, 0.192 * sin(u)), 0.026, brass, 6)
        k.spring((0, 0.864, 0), (0, 1.23, 0), 0.152, 0.012, 4, copper)
        return
    royal = tag == "scrap_kings_scepter"
    t = y - (0.214 if royal else 0.192)
    haft(t, 0.076, trim)
    if royal:
        for s in SIDES:
            hose(
                [
                    (s * 0.085, 0.733, 0),
                    (s * 0.18, 0.961, 0.073),
                    (s * 0.204, 1.144, 0.043),
                    (s * 0.149, 1.286, 0.017),
                ],
                0.043,
                accent,
            )
            k.dial((s * 0.176, t, 0), 0.168, 0, s, True, 7, ivory)
        globe((0, t, 0), 0.174, black)
        cyl((0, t, 0.158), 0.143, 0.053, brass, 2, 0.002, 12)
        for j in range(8):
            u = tau * j / 8
            k.flare(
                (0.192 * cos(u), t + 0.192 * sin(u), 0.351 if j % 2 == 0 else 0.296),
                (0.119 * cos(u), t + 0.119 * sin(u), 0.167),
                0.036,
                trim,
                5,
            )
        k.dial((0, y - 0.071, 0), 0.158, 1, 1, False, 8, paint)
        strut((0, t, -0.11), (0, t, -0.231), 0.091, trim)
        cyl((0, t, -0.223), 0.114, 0.061, black, 2, 0.003, 12)
        k.dial((0, t, -0.25), 0.091, 2, -1, False, 4)
    else:
        globe((0, t, 0), 0.176, graphite, 20)
        for i in range(12):
            u = tau * i / 12
            arc((0, t, 0), 0.147, 0.207, u, u + 0.356, 0.145, paint if i % 2 else accent, 1, 3, 0.003)
            k.flare(
                (0.279 * cos(u + 0.149), t, 0.279 * sin(u + 0.149)),
                (0.178 * cos(u + 0.149), t, 0.178 * sin(u + 0.149)),
                0.046,
                trim,
                5,
            )
            bolt(0.176 * cos(u + 0.149), t + 0.073, 0.176 * sin(u + 0.149), r=0.011)
        ring((0, t + 0.094, 0), 0.15, 0.018, brass, 1, 32)
        k.dial((0, t + 0.151, 0), 0.102, 1, 1, False, 6)


def driver(tag, y):
    if tag == "shock_prod":
        haft(0.982, 0.064, black)
        for s in SIDES:
            x = s * 0.108
            strut((s * 0.05, 0.796, 0), (x, 0.989, 0), 0.042, paint)
            strut((x, 0.941, 0), (x, y - 0.038, 0), 0.026, trim)
            k.spring((x, 0.939, 0), (x, 1.183, 0), 0.046, 0.009, 6, copper)
            for t in (0.977, 1.218):
                cyl((x, t, 0), 0.053, 0.04, rubber, 1, 0.002, 12)
            k.flare((x, y, 0), (x, y - 0.103, 0), 0.032, glow, 6)
            hose([(s * 0.082, 0.531, -0.073), (0.122 * s, 0.756, -0.091), (x, 0.983, -0.031)], 0.014, red)
        plate((0, 0.903, 0), (0.345, 0.12, 0.126), ivory, 0.007, 0.034)
        k.hazard((0, 0.907, 0.064), 0.218, 0.064, 5, 2)
        hose(
            [
                (-0.111, 1.371, 0),
                (-0.051, 1.39, 0.023),
                (-0.026, 1.347, -0.013),
                (0.042, 1.401, 0.012),
                (0.066, 1.368, -0.023),
                (0.116, 1.39, 0),
            ],
            0.005,
            light,
            False,
        )
        return
    fist = tag == "power_fist"
    socket()
    length = 0.542 if fist else 0.791
    cyl((0, (length + 0.29) * 0.5, 0), 0.151, length - 0.29, black, 1, 0.003, 14)
    for i in range(3):
        t = 0.422 + i * (0.049 if fist else 0.116)
        sleeve((0, t, 0), 0.141, 0.167, 0.034, trim if i % 2 else paint, 1, 16, 0.002)
    for s in SIDES:
        k.ram((s * 0.133, 0.258, 0.106), (s * 0.133, length + 0.137, 0.041), 0.039, brass)
        hose(
            [
                (s * 0.147, 0.153, -0.111),
                (s * 0.192, 0.38, -0.141),
                (s * 0.162, length, -0.101),
                (s * 0.12, length + 0.064, -0.029),
            ],
            0.017,
            red if s > 0 else rubber,
        )
    mount(joint("Punch", (0, y, 0)))
    cyl((0, length - y - 0.039, 0), 0.103, 0.43, trim, 1, 0.002, 16)
    for i in range(4):
        sleeve((0, length - y + 0.011 + i * 0.027, 0), 0.098, 0.124, 0.013, graphite, 1, 16, 0)
    if fist:
        # Three hinged phalanges per knuckle, a short opposing thumb and
        # recessed tie rods. The complete fist rides the telescoping piston.
        plate((0, -0.291, 0), (0.373, 0.296, 0.317), ivory, 0.011, 0.048, 0)
        plate((0, -0.231, 0.147), (0.401, 0.273, 0.087), paint, 0.008, 0.043, 2)
        for i in range(4):
            x = (i - 1.5) * 0.098
            plate((x, -0.114, 0.089), (0.091, 0.207, 0.147), black, 0.007, 0.033, 0)
            plate((x, -0.063, -0.022), (0.094, 0.116, 0.183), paint, 0.007, 0.027, 0)
            plate((x, -0.126, -0.136), (0.086, 0.147, 0.086), graphite, 0.006, 0.024, 0, rot=(-0.211, 0, 0))
            cyl((x, -0.102, 0.032), 0.033, 0.105, accent, 0, 0.002, 12)
            plate((x, -0.026, 0.053), (0.068, 0.049, 0.133), trim, 0.003, 0.017)
            bolt(x, -0.001, 0.061, r=0.012)
            strut((x, -0.122, 0.15), (x, -0.349, 0.202), 0.014, copper)
        plate((-0.209, -0.206, -0.063), (0.127, 0.281, 0.133), black, 0.009, 0.039, 0, rot=(0.173, 0, 0.069))
        k.dial((-0.269, -0.232, -0.068), 0.068, 0, -1, False, 4)
        k.dial((0.189, -0.279, -0.018), 0.086, 0, 1, True, 5)
    else:
        cyl((0, -0.349, 0), 0.112, 0.398, accent, 1, 0.004, 16)
        for s in SIDES:
            k.ram((s * 0.119, -0.562, 0), (s * 0.191, -0.125, 0), 0.035, black)
        sleeve((0, -0.239, 0), 0.106, 0.173, 0.136, paint, 1, 12, 0.004)
        plate((0, -0.133, 0), (0.493, 0.178, 0.426), ivory, 0.011, 0.072)
        plate((0, -0.061, 0), (0.477, 0.085, 0.408), black, 0.009, 0.066)
        for x in range(-2, 3):
            h = 0.329 if abs(x) < 2 else 0.263
            plate((0.08 * x, -0.023, 0), (0.054, 0.046, h), trim, 0.005, 0.013)
            for s in SIDES:
                bolt(0.08 * x, 0, h * 0.362 * s, r=0.012)
        for s in SIDES:
            k.hazard((s * 0.248, -0.137, 0.008), 0.159, 0.154, 3, 0, s)
    mount()


def claws(tag, y):
    shovel = tag == "spade_claw"
    earth = tag == "gravedigger_claw"
    if shovel:
        haft(1.342, 0.093)
        for s in SIDES:
            k.ram((s * 0.113, 0.701, 0.066), (s * 0.181, 1.386, 0.044), 0.041, accent)
            strut((s * 0.154, 1.316, 0.172), (s * 0.122, 1.428, -0.061), 0.034, brass)
            prism(
                (s * 0.239, 0, 0),
                [(1.176, 0.107), (1.457, -0.126), (1.73, -0.145), (1.344, 0.186)],
                0.031,
                paint,
                0.004,
                0,
            )
            k.dial((s * 0.232, 1.311, 0.028), 0.079, 0, s, False, 6)
        prism(
            (0, 0, 0),
            [(1.202, 0.088), (1.306, 0.121), (1.434, -0.093), (1.746, -0.133), (1.721, -0.168), (1.386, -0.139)],
            0.483,
            ivory,
            0.006,
            0,
        )
        for i in range(-3, 4):
            plate((i * 0.068, 1.637, -0.132), (0.052, 0.252, 0.052), graphite, 0.004, 0.011, 0, rot=(-0.158, 0, 0))
            k.flare((i * 0.068, y, -0.157), (i * 0.068, 1.735, -0.149), 0.038, trim, 4)
        k.hazard((0, 1.413, -0.143), 0.294, 0.077, 7, 2, -1)
        return
    socket()
    cyl((0, 0.461, 0), 0.107, 0.225, graphite, 1, 0.004, 16)
    cyl((0, 0.563, 0), 0.182, 0.136, paint, 1, 0.006, 12)
    k.dial((0, 0.629, 0), 0.113, 1, 1, True, 7)
    count = 3 if earth else 2
    for i in range(count):
        u = i * tau / count
        axis = (0.145 * sin(u), 0.588, 0.145 * cos(u))
        # Each tine swings around a pin. Orient the local X pivot
        # radially, so a single negative pitch closes all of them.
        node = joint("Jaw" + str(i), axis)
        node.rotation_euler.y = u
        mount(node)
        pts = [
            (-0.071, 0.018),
            (0.022, -0.069),
            (0.306, 0.094),
            (0.485, 0.08),
            (0.601, 0.006),
            (0.541, 0.14),
            (0.314, 0.233),
            (0.123, 0.18),
        ]
        prism((0, 0, 0), pts, 0.079 if earth else 0.101, black, 0.007, 0)
        prism(
            (0, 0, 0),
            [(0.323, 0.13), (0.453, 0.087), (0.606, 0.004), (0.551, 0.137), (0.318, 0.227)],
            0.084 if earth else 0.115,
            trim,
            0.004,
            0,
        )
        plate((0, 0.17, 0.094), (0.123, 0.263, 0.124), ivory, 0.009, 0.027, 0, rot=(0.517, 0, 0))
        for s in SIDES:
            k.dial((s * 0.053, 0, 0.005), 0.068, 0, s, False, 4)
            bolt(s * 0.061, 0.256, 0.124, 0, s, 0.011)
            bolt(s * 0.061, 0.106, 0.063, 0, s, 0.011)
        k.ram((0, 0.058, 0.11), (0, 0.352, 0.207), 0.034, brass)
        if earth:
            k.flare((0, 0.62, -0.001), (0, 0.523, 0.084), 0.049, brass, 6)
        else:
            for j in range(3):
                k.flare((0, 0.391 + j * 0.049, 0.017), (0, 0.382 + j * 0.049, 0.114), 0.038, brass, 4)
        mount()


def edge(tag, y):
    if tag == "headsman_axe":
        haft(1.512, 0.079, trim)
        plate((0, 1.438, 0.019), (0.197, 0.224, 0.263), black, 0.008, 0.036, 0)
        # Forged crescent. Model a narrower steel blade and riveted cheeks
        # separately so the cutting line reads in profile and edge-on.
        p = [
            (1.31, 0.047),
            (1.594, 0.064),
            (1.574, -0.104),
            (1.676, -0.284),
            (1.798, -0.331),
            (1.639, -0.405),
            (1.462, -0.435),
            (1.25, -0.423),
            (1.058, -0.37),
            (0.949, -0.266),
            (1.114, -0.288),
            (1.26, -0.192),
        ]
        prism((0, 0, 0), p, 0.065, trim, 0.005, 0)
        q = [
            (1.304, 0.021),
            (1.551, 0.072),
            (1.552, -0.126),
            (1.671, -0.324),
            (1.403, -0.374),
            (1.156, -0.336),
            (1.298, -0.187),
        ]
        prism((0, 0, 0), q, 0.107, paint, 0.009, 0)
        k.flare((0, 1.556, 0.394), (0, 1.448, 0.031), 0.121, brass, 5)
        for s in SIDES:
            k.dial((s * 0.096, 1.446, 0.017), 0.109, 0, s, True, 7, paint)
            for i in range(5):
                bolt(s * 0.055, 1.259 + 0.076 * i, -0.277 - 0.026 * sin(i * 0.799), 0, s, 0.013)
            strut((s * 0.071, 0.728, -0.02), (s * 0.071, 1.362, -0.164), 0.019, brass)
            strut((s * 0.061, 1.324, -0.083), (s * 0.059, 1.409, -0.224), 0.011, glow)
        return
    if tag == "butcher_cleaver":
        haft(0.838)
        p = [
            (0.681, 0.107),
            (1.209, 0.107),
            (1.244, -0.131),
            (1.197, -0.231),
            (0.932, -0.261),
            (0.604, -0.197),
            (0.618, -0.063),
        ]
        prism((0, 0, 0), p, 0.093, accent, 0.007, 0)
        prism(
            (0, 0, 0),
            [(0.61, -0.146), (0.931, -0.224), (1.214, -0.19), (1.182, -0.258), (0.966, -0.284), (0.59, -0.217)],
            0.059,
            trim,
            0.003,
            0,
        )
        plate((0, 0.916, 0.079), (0.143, 0.569, 0.117), paint, 0.009, 0.026, 0)
        for s in SIDES:
            k.dial((s * 0.066, 0.706, 0.019), 0.076, 0, s, False, 6)
            k.hazard((s * 0.073, 0.97, 0.081), 0.242, 0.065, 4, 0, s)
            for t in (0.846, 1.146):
                bolt(s * 0.049, t, -0.058, 0, s, 0.014)
            plate((s * 0.048, 1.049, -0.111), (0.008, 0.134, 0.045), black, 0.002, 0.011, 0)
        return
    haft(0.837, 0.069, graphite)
    violet = tag == "violet_reaver"
    scrap = tag == "rebar_machete"
    if scrap:
        # Rebar spine, oxidized weld tabs and uneven filed teeth.
        p = [
            (0.701, 0.036),
            (1.604, 0.062),
            (1.449, -0.111),
            (1.312, -0.139),
            (0.997, -0.105),
            (0.871, -0.079),
            (0.729, -0.091),
        ]
        prism((0, 0, 0), p, 0.048, accent, 0.004, 0)
        for i in range(9):
            t = 0.888 + i * 0.068
            k.flare((0, t + 0.064, -0.144 - 0.013 * sin(i)), (0, t, -0.073), 0.039, trim, 4)
        for s in SIDES:
            strut((0.031 * s, 0.687, 0.041), (0.028 * s, 1.418, 0.044), 0.018, graphite)
            for j in range(10):
                t = 0.776 + 0.059 * j
                strut((0.049 * s, t - 0.021, 0.024), (0.049 * s, t + 0.014, 0.061), 0.006, brass, 6)
        plate((0, 0.745, -0.011), (0.146, 0.136, 0.241), paint, 0.009, 0.026, 0)
        for s in SIDES:
            bolt(0.073 * s, 0.748, -0.027, 0, s, 0.018)
        return
    if violet:
        p = [
            (0.694, 0.029),
            (0.921, 0.112),
            (1.294, 0.14),
            (1.523, 0.089),
            (1.604, -0.041),
            (1.447, -0.317),
            (1.436, -0.146),
            (1.287, -0.071),
            (0.894, -0.098),
        ]
        lower = [
            (0.811, -0.06),
            (1.338, -0.028),
            (1.514, -0.123),
            (1.454, -0.331),
            (1.398, -0.162),
            (1.271, -0.082),
            (0.874, -0.116),
        ]
        for s in SIDES:
            k.ram((s * 0.082, 0.408, 0.083), (s * 0.039, 1.271, 0.113), 0.029, brass)
            k.dial((s * 0.068, 1.377, 0.03), 0.068, 0, s, True, 5)
            for i in range(4):
                t = 1.021 + i * 0.062
                plate((s * 0.059, t, 0.033), (0.014, 0.03, 0.096), paint, 0.002, 0.01, 0, rot=(0.421, 0, 0))
    else:
        p = [(0.697, 0.076), (1.146, 0.088), (1.596, 0.013), (1.404, -0.117), (0.775, -0.134)]
        lower = [(0.799, -0.093), (1.393, -0.073), (1.603, 0.008), (1.421, -0.143), (0.778, -0.161)]
        for s in SIDES:
            for i in range(7):
                plate(
                    (s * 0.054, 0.916 + i * 0.057, 0.007),
                    (0.035, 0.029, 0.126),
                    paint,
                    0.003,
                    0.011,
                    0,
                    rot=(0.41, 0, 0),
                )
            hose([(s * 0.077, 0.482, 0.068), (s * 0.104, 0.754, 0.136), (s * 0.051, 1.018, 0.065)], 0.013, copper)
            k.dial((s * 0.067, 0.769, 0.008), 0.076, 0, s, False, 5)
    prism((0, 0, 0), p, 0.104, ivory, 0.005, 0)
    prism((0, 0, 0), lower, 0.077, glow, 0.003, 0)
    plate((0, 0.751, -0.025), (0.17, 0.086, 0.401), black, 0.007, 0.037, 1, rot=(-0.273, 0, 0))
    for s in SIDES:
        bolt(s * 0.085, 0.737, -0.066, 0, s, 0.014)
