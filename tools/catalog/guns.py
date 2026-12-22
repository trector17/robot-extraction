"""Ballistic arms. Each moving assembly is bound by RobotModels."""

from math import cos, pi, sin, tau

import armory as a
import kit as k
from armory import SIDES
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
    lathe,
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


def build(p, end, rotor):
    tag = p["id"]
    model = p["model"]
    x, y, z = end
    if rotor is not None:
        gatling(tag, end, rotor)
    elif model in {"gun", "smg", "rifle"}:
        carbine(tag, y, z)
    elif model in {"burst", "chaingun"}:
        burst(tag, y)
    elif model in {"shotgun", "scatter"}:
        shotgun(tag, y, z)
    elif model in {"sniper", "railgun"}:
        precision(tag, y, z)
    elif model in {"cannon", "howitzer"}:
        heavy(tag, y, z)
    else:
        raise KeyError(tag)


def carbine(tag, y, z):
    if tag in ("rivet_gun", "comp_tack_driver"):
        junk = tag == "rivet_gun"
        a.block(0.444, 0.261, 0.269, z, paint if junk else ivory)
        a.pipe(0, 0.491, y, z, 0.069)
        if junk:
            # Knurled gas line and makeshift angle iron sights.
            for i in range(3):
                sleeve((0, 0.643 + i * 0.174, z), 0.061, 0.085, 0.087, accent, 1, 10, 0.004)
            for s in SIDES:
                plate((s * 0.1, 0.718, z - 0.023), (0.026, 0.339, 0.112), ivory, 0.006, 0.023, 0)
                for t in SIDES:
                    bolt(s * 0.115, 0.719 + t * 0.119, z - 0.022, 0, s, 0.011)
                strut((s * 0.072, 0.629, z + 0.043), (s * 0.02, 1.026, z + 0.086), 0.011, brass)
            k.spring((0, 0.743, z), (0, 1.046, z), 0.096, 0.008, 9)
            plate((0, 0.373, 0.196), (0.171, 0.171, 0.101), graphite, 0.008, 0.031)
            for i in range(4):
                cyl(((i - 1.5) * 0.034, 0.373, 0.275), 0.015, 0.116, brass, 2, 0.001, 10)
            a.brake(0, y, z, 0.099, 4, 0.13, accent)
            k.hazard((0, 0.376, 0.246), 0.132, 0.065, 4, 2)
        else:
            # Short-reach utility head and clip-on nail cassette.
            a.jacket(0.814, z, 0.124, 0.397, paint, 8)
            for i in range(4):
                sleeve((0, 1.035 + i * 0.038, z), 0.061, 0.093, 0.026, graphite if i % 2 else brass, 1, 12, 0)
            a.clip(0.393, 0.14, 0.204, 0.181, -0.022)
            a.rail(0.361, 0.191, 0.353, 6)
            k.dial((0, 0.631, z - 0.089), 0.043, 1, 1, True, 3)
    elif tag == "staple_driver":
        # Paired runners and an exposed stick of staples under the jaw.
        a.block(0.456, 0.311, 0.236, z)
        a.pipe(0, 0.482, y, z, 0.051)
        for s in SIDES:
            x = s * 0.102
            plate((x, 0.967, z), (0.063, 0.874, 0.181), paint, 0.009, 0.038, 0)
            plate((s * 0.137, 0.967, z + 0.009), (0.023, 0.653, 0.068), rubber, 0.004, 0.014, 0)
            for i in range(7):
                plate(
                    (s * 0.151, 0.709 + i * 0.086, z + 0.009),
                    (0.011, 0.031, 0.055),
                    accent,
                    0.001,
                    0.005,
                    0,
                    rot=(0.201, 0, 0),
                )
            for e in SIDES:
                bolt(s * 0.135, 0.951 + e * 0.358, z + 0.031, 0, s, 0.013)
            k.ram((s * 0.112, 0.277, -0.147), (s * 0.131, 1.162, -0.127), 0.041, black)
            plate((s * 0.082, 1.406, z), (0.069, 0.163, 0.222), graphite, 0.006, 0.032, 0)
            plate((s * 0.082, 1.487, z), (0.047, 0.015, 0.144), trim, 0.002, 0.009)
        plate((0, 0.711, -0.144), (0.193, 0.973, 0.067), black, 0.004, 0.021, 2)
        for i in range(16):
            plate(
                (0, 0.45 + 0.041 * i, -0.178), (0.159, 0.024, 0.024), brass if i % 4 == 0 else trim, 0.002, 0.005
            )
        k.vent((0, 0.397, 0.17), 0.213, 0.238, 7, 2, 1, graphite)
    elif tag == "mule_carbine":
        a.block(0.611, 0.346, 0.298, z)
        a.rail(0.537, 0.209, 0.673, 10)
        a.scope(0.45, 0.32, 0.062, 0.336, False)
        a.clip(0.517, 0.171, 0.286, 0.195, 0.126)
        a.pipe(0, 0.627, y, z, 0.081)
        a.jacket(0.979, z, 0.156, 0.381, paint, 7)
        a.brake(0, y, z, 0.125, 8, 0.191)
        for s in SIDES:
            k.ram((s * 0.127, 0.457, -0.112), (s * 0.098, 1.148, -0.077), 0.022, accent)
            k.marker((s * 0.191, 0.593, 0.131), "MULE", 0.135, 0, s)
        cyl((0, 1.235, 0.116), 0.026, 0.137, black, 2, 0.002, 8)
        cyl((0, 1.235, 0.187), 0.013, 0.014, glow, 2, 0, 10)
    elif tag == "tack_spitter":
        a.block(0.432, 0.278, 0.235, z, paint)
        a.rail(0.392, 0.168, 0.359, 5)
        a.pipe(0, 0.516, y, z, 0.057)
        a.jacket(0.702, z, 0.099, 0.196, ivory, 4)
        a.clip(0.365, 0.118, 0.322, 0.107, -0.061)
        a.brake(0, y, z, 0.086, 4, 0.116)
        # Sheet metal guard curves over the receiver, open at both ends.
        for s in SIDES:
            hose(
                [
                    (s * 0.094, 0.234, 0.158),
                    (s * 0.108, 0.271, 0.241),
                    (s * 0.096, 0.486, 0.241),
                    (s * 0.096, 0.574, 0.154),
                ],
                0.019,
                trim,
            )
        k.dial((0, 0.601, -0.047), 0.041, 1, 1, True, 4)
    elif tag == "rattler_smg":
        a.block(0.46, 0.303, 0.279, z)
        a.pipe(0, 0.568, y, z, 0.066)
        a.drum(0.453, -0.159, 0.139, 0.315)
        a.belt(0.18, 0.42, 0.031, 5)
        for s in SIDES:
            plate((s * 0.111, 0.607, 0.142), (0.086, 0.414, 0.084), paint, 0.006, 0.029, 0, rot=(-0.162, 0, 0))
            plate((s * 0.111, 0.617, 0.192), (0.028, 0.314, 0.014), glow, 0.002, 0.006, 2, rot=(-0.162, 0, 0))
        a.brake(0, y, z, 0.127, 6, 0.269, black)
        a.scope(0.313, 0.254, 0.051, 0.22, False)
    else:
        raise KeyError(tag)


def gatling(tag, end, hub):
    x, y, z = end
    scrap = tag == "rivet_storm"
    a.block(0.336, 0.369, 0.352, 0.002, ivory, False)
    cyl((0, 0.469, 0), 0.199, 0.15, paint, 1, 0.006, 16)
    ring((0, 0.531, 0), 0.19, 0.015, trim, 1, 24)
    if scrap:
        # The reinforced rivet hopper rides on the stationary part.
        plate((0, 0.238, 0.243), (0.299, 0.318, 0.215), paint, 0.011, 0.036)
        prism(
            (0, 0.24, 0.36),
            [(-0.131, -0.041), (0.131, -0.041), (0.193, 0.106), (-0.193, 0.106)],
            0.362,
            graphite,
            0.009,
        )
        plate((0, 0.24, 0.47), (0.433, 0.388, 0.041), ivory, 0.006, 0.031, 2)
        for i in range(5):
            xx = (i - 2) * 0.071
            for j in range(3):
                top = 0.526 + 0.016 * sin(i + j * 2.324)
                cyl((xx, 0.14 + j * 0.095, top - 0.044), 0.024, 0.091, brass, 2, 0, 10)
                cyl((xx, 0.14 + j * 0.095, top), 0.029, 0.014, trim, 2, 0, 10)
        for s in SIDES:
            k.hazard((s * 0.154, 0.234, 0.268), 0.221, 0.076, 5, 0, s)
            k.ram((s * 0.175, 0.351, 0.414), (s * 0.116, 0.512, 0.097), 0.022, brass)
        a.belt(0.196, 0.306, 0.167, 6)
    else:
        a.drum(0.367, -0.202, 0.153, 0.36)
        a.belt(0.192, 0.351, 0.023)
        for s in SIDES:
            k.ram((s * 0.154, 0.195, 0.141), (s * 0.126, 0.69, 0.133), 0.034, brass)
            k.vent((s * 0.201, 0.343, 0.039), 0.19, 0.152, 5, 0, s, hot=True)
        a.rail(0.327, 0.205, 0.24, 4)
    # Each tube is hollow. Muzzle follows tube zero at the legacy radius.
    node = joint("DriveYBarrels", (0, hub, 0))
    mount(node)
    joint("Muzzle", (x, y - hub, z), node)
    length = y - 0.48
    cyl((0, 0.499 + length * 0.492 - hub, 0), 0.059, length * 0.991, graphite, 1, 0.002, 16)
    for i in range(6):
        t = i * tau / 6
        xx = x * cos(t)
        zz = x * sin(t)
        a.pipe(xx, 0.456 - hub, y - hub, zz, 0.038 if scrap else 0.044, 0.35, accent if scrap else graphite, 14)
        sleeve((xx, y - hub - 0.091, zz), 0.036, 0.049, 0.073, black if scrap else brass, 1, 14, 0)
    for j, u in enumerate((0.144, 0.572, 0.824)):
        at = 0.476 + u * length - hub
        cyl((0, at, 0), 0.167, 0.061, black if j != 1 else ivory, 1, 0.003, 24)
        ring((0, at, 0), 0.167, 0.008, copper if scrap else brass, 1, 24)
        for i in range(6):
            t = (i + 0.5) * tau / 6
            bolt(0.141 * cos(t), at + 0.031, 0.141 * sin(t), 1, 1, 0.009)
    k.dial((0, y - hub - 0.033, 0), 0.053, 1, 1, False, 0)
    mount()


def burst(tag, y):
    if tag == "bolt_burster":
        a.block(0.397, 0.329, 0.361, -0.025)
        a.drum(0.361, -0.144, 0.158, 0.393, ivory)
        for z in (0, -0.135):
            a.pipe(0, 0.548, y, z, 0.058)
            a.brake(0, y, z, 0.071, 4, 0.149, paint if z else black)
        for t in (0.611, 0.877):
            plate((0, t, -0.062), (0.214, 0.071, 0.327), paint, 0.006, 0.049)
            for s in SIDES:
                bolt(s * 0.077, t + 0.036, -0.064, r=0.011)
        a.rail(0.418, 0.18, 0.426, 6)
        k.vent((0, 0.522, 0.137), 0.171, 0.078, 3, 1, 1, graphite, True)
        a.belt(0.207, 0.307, 0.036, 5)
    elif tag == "triplet_carbine":
        a.block(0.447, 0.298, 0.268, -0.031)
        a.clip(0.436, 0.17, 0.266, 0.159, 0.023)
        profile = [(-0.214, -0.18), (0.214, -0.18), (0.035, 0.094), (-0.035, 0.094)]
        for at, m, d in ((0.621, black, 0.184), (0.807, paint, 0.27), (1.012, trim, 0.148)):
            prism((0, at, 0), profile, d, m, 0.008)
        for s in SIDES:
            plate(
                (s * 0.129, 0.821, -0.042), (0.063, 0.438, 0.154), ivory, 0.004, 0.019, 0, rot=(0, -s * 0.572, 0)
            )
            plate((s * 0.15, 0.819, -0.021), (0.035, 0.314, 0.041), glow, 0.002, 0.013, 0, rot=(0, -s * 0.572, 0))
            bolt(s * 0.066, 1.088, -0.039, r=0.011)
        for i in (-1, 0, 1):
            a.pipe(i * 0.083, 0.985, y, -0.112 if i else 0, 0.05)
        a.rail(0.409, 0.12, 0.326, 6)
        plate((0, 0.428, 0.187), (0.101, 0.091, 0.077), black, 0.005, 0.017)
        k.dial((0, 0.474, 0.187), 0.035, 1, 1, True)
    elif tag == "harrier_burst":
        a.block(0.672, 0.249, 0.297, 0, paint)
        a.clip(0.138, 0.163, 0.238, 0.232, -0.079)
        a.rail(0.537, 0.176, 0.659, 11)
        a.scope(0.451, 0.289, 0.076, 0.473)
        a.pipe(0, 0.77, y, 0, 0.062)
        a.jacket(0.964, 0, 0.123, 0.239, ivory, 5)
        for s in SIDES:
            plate((s * 0.097, 0.769, -0.065), (0.081, 0.676, 0.14), ivory, 0.009, 0.048, 0, rot=(0.134, 0, 0))
            for i in range(5):
                plate(
                    (s * 0.139, 0.771 + i * 0.055, -0.056 + i * 0.008),
                    (0.009, 0.023, 0.068),
                    graphite,
                    0.001,
                    0.005,
                    0,
                    rot=(-0.413, 0, 0),
                )
            prism(
                (s * 0.081, 0, 0),
                [(1.16, -0.073), (1.349, -0.088), (1.484, 0.08), (1.23, 0.093)],
                0.073,
                paint,
                0.005,
                0,
            )
            for k0 in range(3):
                plate(
                    (s * 0.119, 1.276 + k0 * 0.042, 0.006),
                    (0.008, 0.021, 0.103),
                    black,
                    0.001,
                    0.008,
                    0,
                    rot=(-0.511, 0, 0),
                )
        sleeve((0, 1.22, 0), 0.062, 0.101, 0.079, trim, 1, 16, 0.003)
    elif tag == "nightwatch_lmg":
        a.block(0.713, 0.356, 0.311, 0.012)
        a.rail(0.518, 0.193, 0.578, 10)
        a.scope(0.393, 0.291, 0.064, 0.327, False)
        a.clip(0.46, 0.366, 0.257, 0.362, 0.021, -0.121)
        a.belt(0.207, 0.484, 0.114, 9)
        a.pipe(0, 0.804, y, 0, 0.062)
        for i in range(9):
            t = 0.876 + i * 0.102
            sleeve((0, t, 0), 0.057, 0.107, 0.033, accent if i % 3 == 0 else black, 1, 20, 0.002)
            if i < 8:
                for j in range(6):
                    u = tau * j / 6
                    arc((0, t + 0.05, 0), 0.094, 0.106, u - 0.19, u + 0.19, 0.077, black, 1, 2, 0)
        for s in SIDES:
            k.ram((s * 0.105, 1.582, -0.015), (s * 0.178, 0.834, -0.234), 0.033, trim)
            plate((s * 0.18, 0.809, -0.232), (0.069, 0.097, 0.046), rubber, 0.004, 0.013)
            k.dial((s * 0.098, 1.582, -0.017), 0.057, 0, s, False, 3)
        a.brake(0, y, 0, 0.112, 7, 0.185)
    elif tag == "requiem":
        # Staggered ecclesiastical pipes with column collars and apertures.
        a.block(0.39, 0.478, 0.341, 0, paint)
        for i in range(-2, 3):
            x = i * 0.105
            length = y - abs(i) * 0.206
            a.pipe(x, 0.473, length, 0, 0.045, 0.287, brass, 16)
            for t in (0.686, 0.936, length - 0.059):
                sleeve((x, t, 0), 0.039, 0.052, 0.033, trim if t < 1 else paint, 1, 16, 0.002)
            plate((x, 0.631, 0.046), (0.056, 0.071, 0.015), rubber, 0.001, 0.005, 2)
            plate((x, 0.651, 0.055), (0.044, 0.009, 0.006), glow)
            h = 0.232 + 0.082 * (2 - abs(i))
            cyl((x, 0.363, h * 0.621), 0.044, h * 0.769, brass, 2, 0.002, 12)
            cyl((x, 0.363, h), 0.049, 0.033, black, 2, 0.002, 12)
            k.flare((x, 0.363, h + 0.093), (x, 0.363, h), 0.041, trim, 6)
            k.dial((x, 0.403, h - 0.059), 0.036, 1, 1, True)
        for s in SIDES:
            for i in range(3):
                h = 0.131 - i * 0.125
                hose(
                    [
                        (s * 0.164, 0.135, h),
                        (s * 0.271, 0.36, h),
                        (s * 0.259, 0.594, h),
                        (s * 0.226, 0.797, 0.011),
                    ],
                    0.016,
                    copper if i else trim,
                )
        for t in (0.831, 1.052):
            plate((0, t, -0.061), (0.531, 0.063, 0.043), black, 0.004, 0.014, 2)
            plate((0, t, -0.085), (0.436, 0.029, 0.014), glow, 0.002, 0.004)
        a.drum(0.343, -0.143, 0.113, 0.481, black)
    else:
        raise KeyError(tag)


def shotgun(tag, y, z):
    if tag in {"gutter_scattergun", "doublewide_breacher", "widowmaker"}:
        gutter = tag == "gutter_scattergun"
        widow = tag == "widowmaker"
        a.block(0.391 if gutter else 0.52, 0.37 if widow else 0.326, 0.233, z)
        for s in SIDES:
            x = 0.08 * s
            a.pipe(x, 0.473, y, z, 0.071, 0.223, graphite if not gutter else accent, 20)
            if widow:
                a.brake(x, y, z, 0.078, 5, 0.206, paint)
                for i in range(6):
                    sleeve((x, 0.735 + i * 0.048, z), 0.07, 0.084, 0.024, accent if i % 2 else copper, 1, 16, 0)
            elif gutter:
                for t in (0.702, 0.926, 1.217):
                    sleeve((x, t, z), 0.069, 0.085, 0.078, black if t < 1 else trim, 1, 12, 0.002)
            else:
                for i in range(5):
                    plate((x, 0.733 + 0.061 * i, z + 0.064), (0.105, 0.042, 0.038), paint, 0.003, 0.009)
            k.ram((s * 0.126, 0.289, -0.092), (s * 0.123, 0.914, -0.072), 0.034, brass if gutter else black)
        if gutter:
            # Improvised hose clamps and a battered shell holder.
            for t in (0.674, 0.904):
                plate((0, t, z), (0.361, 0.066, 0.202), ivory, 0.005, 0.048)
                bolt(0, t, z + 0.103, 2, 1, 0.014)
            for i in range(3):
                t = 0.279 + 0.084 * i
                cyl((0, t, 0.18), 0.035, 0.179, red, 0, 0.002, 12)
                for s in SIDES:
                    cyl((s * 0.097, t, 0.18), 0.037, 0.025, brass, 0, 0, 12)
        elif widow:
            a.drum(0.401, -0.143, 0.159, 0.36, ivory)
            a.scope(0.461, 0.245, 0.071, 0.414, False)
            for s in SIDES:
                prism(
                    (s * 0.179, 0, 0),
                    [(0.506, -0.071), (0.994, -0.102), (1.2, 0.127), (0.76, 0.099)],
                    0.049,
                    paint,
                    0.005,
                    0,
                )
                for i in range(5):
                    plate(
                        (s * 0.204, 0.761 + i * 0.062, 0.019),
                        (0.012, 0.023, 0.112),
                        black,
                        0.002,
                        0.006,
                        0,
                        rot=(-0.643, 0, 0),
                    )
                k.flare((s * 0.208, 1.429, -0.119), (s * 0.178, 0.984, -0.067), 0.039, trim, 4)
        else:
            a.rail(0.527, 0.169, 0.612, 11)
            a.clip(0.387, 0.197, 0.202, 0.183, -0.038)
            for t in (0.713, 1.053, 1.238):
                plate((0, t, z), (0.391, 0.048, 0.232), graphite, 0.005, 0.055)
                for s in SIDES:
                    bolt(s * 0.166, t + 0.025, z, r=0.011)
            for s in SIDES:
                k.hazard((s * 0.181, 0.862, 0.017), 0.32, 0.094, 6, 0, s)
                plate((s * 0.164, 0.858, 0.013), (0.033, 0.381, 0.145), ivory, 0.006, 0.033, 0)
                plate((s * 0.165, 1.192, -0.094), (0.059, 0.273, 0.056), accent, 0.005, 0.008)
        return
    a.block(0.405, 0.339, 0.304, 0)
    if tag == "pipe_scatter":
        for i in range(5):
            r = 0.109 if i else 0
            t = (i - 0.5) * pi * 0.5
            a.pipe(
                r * cos(t), 0.463, y - (i % 2) * 0.034, r * sin(t), 0.052, 0.225, accent if i % 2 else graphite, 14
            )
        for t in (0.618, 0.767, 0.923):
            sleeve((0, t, 0), 0.116, 0.165, 0.053, rubber if t != 0.767 else paint, 1, 12, 0.002)
            plate((0, t, 0.161), (0.103, 0.054, 0.033), brass, 0.003, 0.008)
            bolt(0, t, 0.179, 2, 1, 0.01)
        a.clip(0.402, 0.191, 0.192, 0.233, 0.072)
    elif tag == "riot_scattercannon":
        a.drum(0.471, -0.182, 0.197, 0.347)
        a.pipe(0, 0.478, 0.845, 0, 0.109)
        a.jacket(0.701, 0, 0.158, 0.19, ivory)
        lathe(
            (0, 0, 0),
            [
                (0.079, 0.773),
                (0.119, 0.783),
                (0.142, 0.999),
                (0.231, 1.139),
                (0.224, y),
                (0.199, y),
                (0.082, 0.943),
            ],
            paint,
            1,
            24,
            0.002,
        )
        ring((0, y - 0.032, 0), 0.221, 0.014, trim)
        for i in range(12):
            t = tau * i / 12
            strut(
                (0.139 * cos(t), 0.966, 0.139 * sin(t)), (0.225 * cos(t), 1.139, 0.225 * sin(t)), 0.011, graphite
            )
        a.rail(0.351, 0.178, 0.346, 6)
    elif tag == "maw_scattercannon":
        a.drum(0.414, -0.161, 0.147, 0.355, black)
        a.pipe(0, 0.479, y, 0, 0.147, 0.236)
        a.jacket(0.748, 0, 0.201, 0.304, paint, 7)
        for s in SIDES:
            k.dial((s * 0.186, 0.768, 0), 0.081, 0, s, True, 6)
            prism(
                (0, 0, 0),
                [
                    (0.648, 0.137 * s),
                    (0.797, 0.197 * s),
                    (1.209, 0.271 * s),
                    (1.343, 0.209 * s),
                    (1.022, 0.156 * s),
                ],
                0.346,
                ivory,
                0.008,
                0,
            )
            for i in range(6):
                x = (i - 2.5) * 0.057
                k.flare((x, 1.331, (0.078 if i in (0, 5) else 0.142) * s), (x, 1.251, 0.21 * s), 0.034, trim, 4)
            plate((0, 1.115, s * 0.267), (0.283, 0.052, 0.019), glow, 0.002, 0.008, 2)
    else:
        raise KeyError(tag)


def precision(tag, y, z):
    if tag in ("needle_rail", "last_argument"):
        split = tag == "last_argument"
        a.block(0.633, 0.393 if split else 0.33, 0.329, 0)
        a.scope(0.419, 0.319, 0.091, 0.457, True)
        a.clip(0.476, 0.16, 0.216, 0.21, 0.036)
        target = 0.145 if split else 0.101
        for s in SIDES:
            x = s * target
            plate((x, (y + 0.593) / 2, 0), (0.088, y - 0.593, 0.185), black, 0.009, 0.031)
            plate((x + s * 0.032, (y + 0.764) / 2, 0.017), (0.071, y - 0.764, 0.134), paint, 0.006, 0.059, 0)
            for i in range(7 if split else 10):
                t = 0.815 + i * (0.181 if split else 0.113)
                plate((x + s * 0.074, t, 0.017), (0.016, 0.078, 0.086), graphite, 0.002, 0.016, 0)
                plate(
                    (x + s * 0.084, t, 0.017), (0.008, 0.038, 0.073), glow if i % 3 == 0 else trim, 0.001, 0.005, 0
                )
            plate((x - s * 0.044, 1.39, 0), (0.024, y - 0.764, 0.075), copper, 0.003, 0.009, 0)
            plate((x - s * 0.057, 1.39, 0), (0.009, y - 0.782, 0.036), glow, 0.002, 0.006, 0)
            for k0 in range(3):
                u = 0.605 + 0.122 * k0
                hose(
                    [(x, 0.419, 0.109), (s * 0.209, 0.54, 0.177), (x, u, 0.142), (x, u + 0.123, 0.069)],
                    0.011,
                    red if k0 == 1 else copper,
                )
            if split:
                prism(
                    (x, 0, 0),
                    [(1.62, 0.039), (1.815, 0.159), (2.105, 0.174), (1.919, 0.065)],
                    0.094,
                    trim,
                    0.005,
                    0,
                )
                k.flare((x, 2.121, -0.168), (x, 1.809, -0.06), 0.061, brass, 5)
        if split:
            for i in range(3):
                t = 1.046 + i * 0.274
                sleeve((0, t, 0), 0.235, 0.266, 0.079, graphite, 1, 24, 0.003)
                ring((0, t, 0), 0.268, 0.009, glow, 1, 32)
                for j in range(6):
                    u = tau * j / 6 + i * 0.334
                    arc((0, t, 0), 0.256, 0.295, u - 0.158, u + 0.158, 0.117, trim, 1, 4, 0.002)
                    bolt(0.277 * cos(u), t + 0.057, 0.277 * sin(u), 1, 1, 0.01)
            k.flare((0, y, 0), (0, 0.73, 0), 0.038, glow, 6)
        else:
            for t in (0.857, 1.236, 1.71):
                plate((0, t, -0.089), (0.302, 0.067, 0.051), ivory, 0.005, 0.024, 2)
                plate((0, t, 0.105), (0.308, 0.097, 0.047), ivory, 0.005, 0.018, 2)
                for s in SIDES:
                    bolt(s * 0.113, t, 0.129, 2, 1, 0.011)
            a.pipe(0, 0.713, y, 0, 0.032, 0.354, brass, 12)
        return
    veil = tag == "veilpiercer_rifle"
    a.block(0.721 if veil else 0.677, 0.258, 0.254, z)
    a.rail(0.514, 0.179, 0.642, 11)
    a.scope(0.579, 0.332 if veil else 0.313, 0.11 if veil else 0.093, 0.616 if veil else 0.578)
    a.clip(0.439, 0.15, 0.245, 0.18, 0.063)
    a.pipe(0, 0.684, y, z, 0.046 if veil else 0.054)
    a.jacket(1.081, z, 0.115, 0.482, paint, 9)
    if veil:
        # Suppressed barrel, thumbhole brace and swept aluminum stock.
        sleeve((0, 1.752, z), 0.038, 0.096, 0.472, black, 1, 24, 0.004)
        for t in (1.531, 1.581, 1.919, 1.971):
            sleeve((0, t, z), 0.054, 0.099, 0.023, trim if t < 1.6 else paint, 1, 24, 0.002)
        for s in SIDES:
            plate((s * 0.098, 1.739, 0.011), (0.009, 0.244, 0.041), ivory, 0.002, 0.012, 0)
            for i in range(4):
                plate((s * 0.103, 1.666 + 0.045 * i, 0.01), (0.005, 0.017, 0.033), glass, 0.001, 0.004, 0)
            hose(
                [
                    (s * 0.161, 0.134, -0.114),
                    (s * 0.137, -0.217, -0.149),
                    (s * 0.111, -0.245, -0.264),
                    (s * 0.085, 0.224, -0.281),
                    (s * 0.062, 0.319, -0.126),
                ],
                0.034,
                paint,
                False,
            )
            strut((s * 0.133, 0.03, -0.177), (s * 0.115, 0.079, -0.274), 0.029, black)
        k.marker((0, 1.08, 0.146), "VEIL", 0.135, 2)
    else:
        for t in (1.399, 1.708, 1.914):
            sleeve((0, t, z), 0.043, 0.079, 0.051, brass, 1, 16, 0.002)
        for s in SIDES:
            k.ram((s * 0.059, 1.234, -0.012), (s * 0.195, 1.663, -0.179), 0.026, graphite)
            plate((s * 0.195, 1.659, -0.182), (0.065, 0.108, 0.035), rubber, 0.003, 0.019, 2)
        a.brake(0, y, z, 0.097, 6, 0.206, graphite)


def heavy(tag, y, z):
    if tag == "bunkerbuster":
        # Barrel and sled run uphill to the existing elevated firing point.
        a.block(0.424, 0.419, 0.337, -0.049, paint)
        for s in SIDES:
            x = s * 0.182
            prism(
                (x, 0, 0),
                [(0.164, -0.196), (0.591, -0.207), (0.913, 0.022), (0.438, 0.197), (0.244, 0.164)],
                0.084,
                ivory,
                0.009,
                0,
            )
            k.dial((s * 0.221, 0.436, 0.019), 0.121, 0, s, False, 8, black)
            k.ram((s * 0.22, 0.546, -0.139), (s * 0.201, 0.987, 0.212), 0.042, brass)
        plate((0, 0.601, -0.172), (0.492, 0.69, 0.088), graphite, 0.013, 0.051, 2)
        mount(joint("Elevated", (0, y, z)))
        # Parent coordinates have their origin at the barrel tip.
        import workshop

        workshop.pivot.rotation_euler.x = 0.374
        a.pipe(0, -0.861, 0, 0, 0.189, 0.217, black, 28)
        a.jacket(-0.571, 0, 0.246, 0.489, paint, 8)
        a.brake(0, 0, 0, 0.254, 9, 0.251, ivory)
        mount()
        return
    if tag == "thunderclap":
        a.block(0.533, 0.432, 0.518, 0.049, paint)
        a.drum(0.391, -0.242, 0.164, 0.41, black)
        a.belt(0.234, 0.506, 0.108, 8)
        for j in range(2):
            h = z - j * 0.276
            a.pipe(0, 0.483, y, h, 0.112, 0.277, graphite, 24)
            a.jacket(0.948, h, 0.144, 0.531, ivory if j else paint, 8)
            a.brake(0, y, h, 0.147, 8, 0.242, black)
            for s in SIDES:
                k.ram((s * 0.182, 0.557, h), (s * 0.138, 1.514, h), 0.033, brass)
        for t in (1.244, 1.507):
            plate((0, t, 0.062), (0.351, 0.093, 0.577), paint if t < 1.4 else black, 0.009, 0.066)
            for s in SIDES:
                bolt(0.12 * s, t + 0.047, 0.063, r=0.014)
        a.rail(0.643, 0.346, 0.512, 9)
        a.scope(0.478, 0.466, 0.083, 0.465)
        return
    if tag == "slag_mortar":
        a.block(0.606, 0.424, 0.362, z, paint)
        a.pipe(0, 0.518, y, z, 0.175, 0.214, graphite, 24)
        for i in range(7):
            sleeve((0, 0.812 + 0.067 * i, z), 0.154, 0.218, 0.038, accent if i % 2 else copper, 1, 20, 0.002)
        a.jacket(1.399, z, 0.232, 0.347, ivory)
        for s in SIDES:
            k.ram((s * 0.197, 0.391, -0.138), (s * 0.169, 1.568, -0.098), 0.052, black)
            hose(
                [
                    (s * 0.161, 0.212, 0.156),
                    (s * 0.22, 0.622, 0.256),
                    (s * 0.151, 0.962, 0.229),
                    (s * 0.067, 1.289, 0.184),
                ],
                0.021,
                copper,
            )
            plate((s * 0.224, 0.766, 0.019), (0.035, 0.434, 0.216), paint, 0.005, 0.041, 0)
            k.hazard((s * 0.242, 0.765, 0.02), 0.315, 0.108, 6, 0, s)
        a.brake(0, y, z, 0.242, 10, 0.343, black)
        ring((0, y - 0.052, z), 0.241, 0.012, glow, 1, 32)
        a.drum(0.436, -0.177, 0.153, 0.366)
        return
    pounder = tag == "pounder_cannon"
    dusk = tag == "duskbore_cannon"
    a.block(0.582, 0.41, 0.389, z, ivory if not dusk else paint)
    a.pipe(0, 0.661, y, z, 0.113 if dusk else 0.133, 0.27)
    if pounder:
        for s in SIDES:
            k.ram((s * 0.193, 0.419, -0.121), (s * 0.156, 1.39, -0.059), 0.067, paint)
            k.spring((s * 0.161, 0.619, 0.128), (s * 0.145, 1.208, 0.091), 0.047, 0.009, 8)
        a.jacket(0.992, z, 0.193, 0.484, black, 7)
        plate((0, 1.423, z), (0.416, 0.19, 0.31), ivory, 0.008, 0.067)
        for s in SIDES:
            k.hazard((s * 0.208, 1.428, z), 0.156, 0.122, 3, 0, s)
        a.brake(0, y, z, 0.195, 6, 0.183, black)
        a.clip(0.424, 0.27, 0.221, 0.274, -0.035, -0.124)
    elif dusk:
        a.scope(0.489, 0.349, 0.104, 0.587)
        for i in range(9):
            at = 0.781 + 0.074 * i
            sleeve((0, at, z), 0.105, 0.175 - i * 0.006, 0.035, accent if i % 2 else paint, 1, 12, 0.002)
        for s in SIDES:
            prism(
                (s * 0.143, 0, 0),
                [(0.531, -0.097), (1.091, -0.129), (1.612, 0.021), (1.037, 0.189), (0.719, 0.133)],
                0.084,
                ivory,
                0.008,
                0,
            )
            for j in range(3):
                plate(
                    (s * 0.187, 1.029, z + 0.049 * (j - 1)),
                    (0.013, 0.566 - abs(j - 1) * 0.131, 0.022),
                    glow if j == 1 else trim,
                    0.002,
                    0.005,
                    0,
                )
        a.brake(0, y, z, 0.169, 8, 0.281, paint)
        a.drum(0.379, -0.192, 0.148, 0.344)
    else:
        a.drum(0.513, -0.193, 0.174, 0.373, ivory)
        a.jacket(0.957, z, 0.204, 0.451, paint, 7)
        for i in range(3):
            sleeve((0, 1.261 + i * 0.066, z), 0.122, 0.155, 0.031, accent, 1, 16, 0.002)
        a.brake(0, y, z, 0.226, 9, 0.284)
        a.rail(0.377, 0.254, 0.326, 7)
        for s in SIDES:
            k.dial((s * 0.207, 0.768, z), 0.083, 0, s, False, 5, paint)
            plate((s * 0.177, 0.921, 0.061), (0.064, 0.44, 0.17), ivory, 0.007, 0.038, 0)
            k.vent((s * 0.21, 0.924, 0.057), 0.264, 0.127, 4, 0, s, hot=True)
