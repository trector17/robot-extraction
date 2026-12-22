"""Sensor heads. The scale and aiming pivot belong to the Godot head slot."""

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
    lathe,
    light,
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


def bearing():
    for r, z, h, m in (
        (0.114, -0.161, 0.026, graphite),
        (0.141, -0.141, 0.023, accent),
        (0.132, -0.125, 0.025, rubber),
        (0.149, -0.108, 0.033, black),
    ):
        cyl((0, 0, z), r, h, m, 2, 0.002, 24)
    ring((0, 0, -0.135), 0.14, 0.005, brass, 2, 28)


def case(size, code, rail=True):
    """Enclosed sensor box, die-cast flanks and rear camera service door."""
    w, d, h = size
    plate((0, -0.011, 0.026), (w, d, h), black, 0.011, 0.062, 1)
    plate((0, -d * 0.47, 0.026), (w * 0.943, 0.068, h * 0.83), ivory, 0.009, 0.035)
    k.vent((0, -d * 0.47 - 0.036, 0.052), w * 0.67, h * 0.352, 5, 1, -1, accent)
    k.marker((0, -d * 0.47 - 0.041, 0.026 - h * 0.233), code, min(0.239, w * 0.599), 1, -1)
    for s in SIDES:
        x = (w * 0.5) * s
        plate((x, -0.005, 0.024), (0.059, d * 0.873, h * 0.86), paint, 0.008, 0.041, 0)
        k.dial((x + 0.029 * s, -0.014, 0.039), min(h * 0.317, d * 0.331), 0, s, False, 5, black)
        for f in SIDES:
            bolt(x + 0.031 * s, d * 0.306 * f, 0.024 - h * 0.275, 0, s, 0.01)
        hose(
            [
                (x + 0.022 * s, -0.022, -0.053),
                (x + 0.042 * s, -0.076, -0.103),
                (x + 0.038 * s, -d * 0.478, -0.079),
                (x * 0.779, -d * 0.49, -0.017),
            ],
            0.01,
            copper if s > 0 else red,
        )
        plate((x * 0.778, -d * 0.47 - 0.039, 0.046), (0.018, 0.013, h * 0.385), glow, 0.002, 0.004)
        if rail:
            plate((x * 0.801, -0.011, 0.031 + h * 0.5), (0.043, d * 0.848, 0.024), accent, 0.003, 0.005, 2)
            for e in SIDES:
                bolt(x * 0.798, d * 0.273 * e, 0.043 + h * 0.5, 2, 1, 0.006)


def optic(pos, r, fasteners=6, shutter=False):
    """Autofocus stack with an inset objective and segmented focus ring."""
    x, y, z = pos
    for radius, depth, at, m in (
        (1, 0.36, 0.05, rubber),
        (0.927, 0.174, 0.252, accent),
        (0.83, 0.168, 0.357, black),
        (0.741, 0.174, 0.407, trim),
        (0.687, 0.097, 0.46, glass),
    ):
        cyl((x, y + r * at, z), r * radius, r * depth, m, 1, r * 0.017, 32)
    for radius, t, depth, m in (
        (0.779, 0.026, 0.462, brass),
        (0.641, 0.034, 0.52, glow),
        (0.528, 0.019, 0.509, trim),
        (0.441, 0.025, 0.525, glow),
    ):
        ring((x, y + r * depth, z), r * radius, r * t, m, 1, 32)
    for i in range(fasteners):
        t = tau * i / fasteners
        bolt(x + 0.857 * r * cos(t), y + 0.387 * r, z + 0.857 * r * sin(t), r=r * 0.055)
    if shutter:
        for i in range(8):
            t = tau * i / 8
            pts = [
                (v * r * cos(t + d), v * r * sin(t + d))
                for v, d in ((0.424, 0), (0.291, 0.206), (0.242, 0.686), (0.358, 0.571))
            ]
            prism((x, y + 0.527 * r, z), pts, 0.002, accent, 0)
    cyl((x, y + r * 0.537, z), r * 0.308, r * 0.03, glow, 1, 0, 24)
    cyl((x, y + r * 0.561, z), r * 0.204, r * 0.034, glass, 1, 0, 24)
    cyl((x - 0.044 * r, y + r * 0.584, z + r * 0.061), r * 0.087, r * 0.007, light, 1, 0, 12)
    cyl((x - r * 0.238, y + r * 0.552, z + r * 0.255), r * 0.053, 0.002, ceramic, 1, 0, 12)


def slit(w, y, z, slope=0):
    for s in SIDES:
        x = s * w * 0.241
        for at, d, h, m in (
            (0, 0.055, 0.098, rubber),
            (0.028, 0.024, 0.071, accent),
            (0.044, 0.009, 0.054, glass),
            (0.051, 0.008, 0.018, glow),
        ):
            plate(
                (x, y + at, z), (w * 0.503 if not at else w * 0.45, d, h), m, 0.003, 0.011, rot=(0, -s * slope, 0)
            )


def salvage(tag):
    if tag == "junk_bucket":
        # Dented steel pail, faded warning label and one patched-over lens.
        lathe(
            (0, 0, 0),
            [(0.214, -0.14), (0.26, -0.081), (0.219, 0.199), (0.185, 0.214), (0.021, 0.214), (0.021, -0.11)],
            ivory,
            2,
            16,
            0.002,
            False,
        )
        for z, r in ((-0.109, 0.248), (0.169, 0.226), (0.202, 0.213)):
            ring((0, 0, z), r, 0.009, accent, 2, 20)
        cyl((0, 0, 0.214), 0.176, 0.017, paint, 2, 0.002, 16)
        optic((-0.046, 0.23, 0.043), 0.102, 4)
        for dx, dz in ((-0.028, 0.06), (0.031, 0.041), (-0.056, -0.029)):
            hose(
                [
                    (-0.067, 0.292, 0.035),
                    (-0.054 + dx * 0.47, 0.292, 0.044 + dz * 0.78),
                    (-0.046 + dx, 0.292, 0.043 + dz),
                ],
                0.0018,
                rubber,
                False,
            )
        plate((0.124, 0.215, 0.032), (0.133, 0.074, 0.143), graphite, 0.005, 0.017, 1, rot=(0, -0.147, -0.164))
        for i in SIDES:
            plate((0.129, 0.251, 0.029), (0.021, 0.015, 0.144), copper, 0.001, 0.006, rot=(0, i * 0.661, 0))
            bolt(0.128, 0.263, 0.021 + i * 0.045, r=0.011)
        arc((0, 0.009, 0.048), 0.273, 0.292, 0.05, pi - 0.05, 0.023, accent, 1, 19, 0.002)
        cyl((0, 0.009, 0.332), 0.021, 0.198, rubber, 0, 0.002, 12)
        for s in SIDES:
            k.dial((s * 0.232, 0, 0.044), 0.066, 0, s, False, 4)
        k.hazard((0, 0.249, -0.078), 0.152, 0.049, 3)
        k.vent((0, -0.215, 0.016), 0.229, 0.137, 5, 1, -1, graphite)
    elif tag == "bucket_helm":
        lathe(
            (0, -0.009, 0.012),
            [(0.212, -0.137), (0.246, -0.095), (0.265, 0.084), (0.209, 0.197), (0.113, 0.227), (0.051, -0.088)],
            paint,
            2,
            28,
        )
        cyl((0, -0.009, 0.227), 0.149, 0.026, graphite, 2, 0.004, 24)
        ring((0, -0.009, 0.081), 0.265, 0.015, trim, 2, 28)
        arc((0, -0.009, 0.116), 0.239, 0.319, 0.379, pi - 0.379, 0.043, ivory, 2, 16, 0.006)
        plate((0, 0.215, 0.03), (0.459, 0.129, 0.163), black, 0.011, 0.052)
        plate((0, 0.283, 0.053), (0.374, 0.019, 0.057), glass, 0.004, 0.011)
        plate((0, 0.296, 0.048), (0.324, 0.015, 0.017), glow, 0.002, 0.006)
        for i in range(-3, 4):
            plate((i * 0.041, 0.271, -0.056), (0.019, 0.03, 0.077), accent, 0.002, 0.006)
        for s in SIDES:
            bolt(s * 0.205, 0.279, 0.051, r=0.012)
            k.dial((s * 0.236, -0.02, 0.024), 0.104, 0, s, False, 6, ivory)
            k.ram((s * 0.124, -0.184, -0.092), (s * 0.198, -0.155, 0.125), 0.025, trim)
        k.vent((0, -0.241, 0.025), 0.276, 0.128, 6, 1, -1, hot=True)
        k.marker((0, -0.233, -0.068), "CAST / B", 0.166, 1, -1)
    elif tag == "welder_mask":
        case((0.388, 0.323, 0.27), "ARC / 2")
        mask = [
            (-0.241, 0.182),
            (-0.175, 0.231),
            (0.184, 0.231),
            (0.244, 0.16),
            (0.192, -0.134),
            (0.118, -0.172),
            (-0.123, -0.172),
            (-0.192, -0.132),
        ]
        prism((0, 0.195, 0), mask, 0.074, ivory, 0.009)
        prism((0, 0.235, 0.011), [(x * 0.91, z * 0.901) for x, z in mask], 0.012, paint, 0.004)
        for w, h, y, m in (
            (0.373, 0.163, 0.243, rubber),
            (0.345, 0.128, 0.258, trim),
            (0.311, 0.103, 0.267, glass),
        ):
            plate((0, y, 0.069), (w, 0.023, h), m, 0.004, 0.018)
        for i in range(-1, 2):
            plate((0, 0.282, 0.065 + i * 0.023), (0.251, 0.008, 0.007), glow if not i else accent, 0.001)
        for s in SIDES:
            cyl((s * 0.223, 0.069, 0.169), 0.05, 0.068, accent, 0, 0.002, 16)
            plate((s * 0.222, 0.119, 0.159), (0.057, 0.173, 0.064), black, 0.006, 0.013, 0)
            for z in (0.177, -0.085):
                bolt(s * (0.176 if z > 0 else 0.15), 0.245, z, r=0.01)
        k.vent((0, 0.247, -0.078), 0.194, 0.093, 4)
        k.hazard((0, 0.242, 0.178), 0.194, 0.044, 5)
    else:
        case((0.447, 0.363, 0.258), "BH / JAW")
        slit(0.421, 0.177, 0.047, 0.214)
        for s in SIDES:
            plate((s * 0.13, 0.124, 0.152), (0.239, 0.267, 0.062), ivory, 0.007, 0.031, rot=(0, -0.187 * s, 0))
            plate((s * 0.172, 0.201, -0.091), (0.177, 0.151, 0.129), paint, 0.009, 0.036)
            k.ram((s * 0.272, 0.019, 0.016), (s * 0.231, 0.218, -0.115), 0.032, brass)
            k.dial((s * 0.242, 0.193, -0.072), 0.059, 0, s, False, 4)
            k.flare((s * 0.22, 0.326, 0.025), (s * 0.198, 0.24, -0.134), 0.042, trim)
        plate((0, 0.274, -0.114), (0.354, 0.079, 0.088), black, 0.008, 0.023)
        for i in range(-3, 4):
            plate(
                (i * 0.045, 0.298, -0.072),
                (0.036, 0.069, 0.113 - 0.012 * abs(i)),
                trim,
                0.004,
                0.01,
                0,
                rot=(-0.165, 0, 0),
            )


def scope(tag):
    if tag == "periscope_mast":
        plate((0, -0.022, -0.043), (0.316, 0.318, 0.176), ivory, 0.012, 0.058)
        for s in SIDES:
            k.ram((s * 0.075, -0.015, -0.092), (s * 0.075, -0.028, 0.296), 0.056, black)
            ring((s * 0.075, -0.024, 0.167), 0.054, 0.006, brass, 2, 16)
        plate((0, 0.044, 0.247), (0.322, 0.316, 0.148), paint, 0.013, 0.044)
        plate((0, 0.201, 0.251), (0.267, 0.058, 0.121), rubber, 0.004, 0.026)
        for s in SIDES:
            optic((s * 0.066, 0.227, 0.248), 0.057, 4)
            bolt(s * 0.126, 0.177, 0.323, 2, 1, 0.011)
        k.vent((0, -0.113, 0.248), 0.214, 0.108, 4, 1, -1, hot=True)
        k.marker((0, 0.143, -0.038), "UP / 02", 0.188)
    elif tag == "lookout_dome":
        # Curved, segmented observation glass with a steel cage.
        cyl((0, 0, -0.037), 0.266, 0.162, ivory, 2, 0.009, 32)
        lathe(
            (0, 0, 0.015),
            [
                (0.237, 0),
                (0.233, 0.074),
                (0.199, 0.131),
                (0.146, 0.184),
                (0.053, 0.216),
                (0.007, 0.219),
                (0.007, 0.06),
            ],
            glass,
            2,
            36,
        )
        for z, m in ((-0.086, black), (0.016, trim), (0.046, glow)):
            ring((0, 0, z), 0.252, 0.013, m, 2, 32)
        for i in range(6):
            t = tau * i / 6 + 0.53
            hose(
                [
                    (r * cos(t), r * sin(t), z)
                    for r, z in ((0.253, 0.029), (0.232, 0.119), (0.177, 0.179), (0.047, 0.231))
                ],
                0.012,
                accent,
            )
            bolt(0.249 * cos(t), 0.249 * sin(t), 0.022, 2, 1, 0.011)
        cyl((0, 0, 0.235), 0.076, 0.018, trim, 2, 0.002, 16)
        optic((0, 0.213, 0.112), 0.064, 6)
        for s in SIDES:
            k.dial((s * 0.249, 0, -0.039), 0.061, 0, s, True, 3)
        plate((0, 0.249, -0.043), (0.205, 0.051, 0.076), paint, 0.005, 0.015)
        k.vent((0, 0.275, -0.041), 0.171, 0.054, 3)
        for s in SIDES:
            for i in range(3):
                a = (0.514 + 0.175 * i) * s + pi * 0.5
                arc((0, 0, -0.041), 0.264, 0.272, a - 0.049, a + 0.049, 0.068, black, 2, 4, 0.002)
        k.marker((0, -0.261, -0.037), "LOOKOUT", 0.176, 1, -1)
    elif tag in ("marksman_eye", "twin_lens_binoculars"):
        twin = tag == "twin_lens_binoculars"
        case((0.432, 0.268, 0.254), "BINO / 4" if twin else "OPT / 2")
        for x in (-0.126, 0.126) if twin else (0,):
            r = 0.119 if twin else 0.157
            z = 0.046
            cyl((x, 0.136, z), r, 0.291, ivory, 1, 0.008, 28)
            for i in range(5):
                sleeve(
                    (x, 0.092 + i * 0.031, z),
                    r * 0.96,
                    r * 1.072,
                    0.018,
                    accent if i != 2 else paint,
                    1,
                    24,
                    0.002,
                )
            optic((x, 0.231, z), r * 1.025, 9, True)
            arc((x, 0.238, z), r * 1.013, r * 1.119, 0.495, pi - 0.495, 0.205, paint, 1, 21, 0.004)
            for i in (-1, 1):
                bolt(x + i * r * 0.683, 0.311, z + r * 0.829, 2, 1, 0.008)
        if twin:
            k.fins((0, -0.063, 0.15), 0.244, 0.096, -0.099, 0.037, 4, 0)
        else:
            k.vent((-0.187, 0.131, 0.021), 0.092, 0.138, 5)
            k.dial((0.185, 0.139, 0.031), 0.057, 1, 1, True, 4)
            k.hazard((0, -0.033, 0.158), 0.214, 0.064, 6, 2)
    elif tag == "compound_eye":
        case((0.362, 0.276, 0.267), "HEX / 3", False)
        for s in SIDES:
            cyl((s * 0.138, 0.125, 0.049), 0.163, 0.169, paint, 1, 0.008, 12)
            for i in range(7):
                ang = tau * i / 6 + 0.52
                r = 0.089 if i else 0
                x = s * 0.138 + r * cos(ang)
                z = 0.049 + r * sin(ang)
                cyl((x, 0.217, z), 0.049, 0.058, trim, 1, 0.002, 6)
                cyl((x, 0.246, z), 0.038, 0.031, glass, 1, 0.002, 6)
                cyl((x, 0.264, z), 0.027, 0.023, glow, 1, 0, 6)
                cyl((x, 0.277, z), 0.014, 0.011, light, 1, 0, 6)
                bolt(x, 0.252, z + 0.04, r=0.005)
            hose(
                [(s * 0.227, -0.006, 0.113), (s * 0.346, -0.139, 0.187), (s * 0.373, -0.206, 0.063)], 0.012, copper
            )
        k.vent((0, 0.207, -0.116), 0.198, 0.056, 3)
    else:
        # Open rangefinder. Four interrupted targeting circles and brackets.
        case((0.336, 0.223, 0.219), "SIGHT / 4")
        optic((0, 0.125, 0.037), 0.068, 6)
        for j in range(4):
            radius = 0.13 + j * 0.029
            y = 0.143 + j * 0.029
            for i in range(4):
                a = tau * i / 4 + j * 0.156
                arc(
                    (0, y, 0.041),
                    radius - 0.012,
                    radius,
                    a + 0.063,
                    a + pi * 0.5 - 0.14,
                    0.018,
                    glow if j in (0, 2) else trim,
                    1,
                    12,
                    0.001,
                )
        for s in SIDES:
            plate((s * 0.222, 0.114, 0.038), (0.061, 0.274, 0.156), paint, 0.007, 0.028, 0)
            for i in range(-2, 3):
                plate(
                    (s * 0.206, 0.257, 0.039 + i * 0.029),
                    (0.082 if not i else 0.038, 0.012, 0.009),
                    light if not i else accent,
                    0,
                )


def build(p):
    bearing()
    tag = p["id"]
    if tag in {"junk_bucket", "bucket_helm", "welder_mask", "brawler_jaw"}:
        salvage(tag)
    elif tag in {
        "periscope_mast",
        "lookout_dome",
        "marksman_eye",
        "twin_lens_binoculars",
        "compound_eye",
        "crosshair_ring",
    }:
        scope(tag)
    elif tag in {"kiln_crest", "nightjar_crest", "arc_antennae", "stag_skull"}:
        crest(tag)
    elif tag in {"duskcowl_hood", "seer_lantern"}:
        beacon(tag)
    elif tag in {"bastion_cupola", "war_mask"}:
        fortress(tag)
    elif tag in {"crown_of_wires", "oracle_halo"}:
        oracle(tag)
    else:
        raise KeyError(tag)


def crest(tag):
    """Interchangeable heat sinks, signal fins, induction forks or a ram rack."""
    if tag == "kiln_crest":
        case((0.411, 0.323, 0.252), "KILN / 2")
        slit(0.359, 0.163, 0.047)
        k.vent((0, 0.159, -0.058), 0.241, 0.067, 3, hot=True)
        plate((0, -0.012, 0.161), (0.151, 0.33, 0.041), paint, 0.005, 0.017, 2)
        for i in range(8):
            y = 0.145 - i * 0.044
            h = 0.132 + 0.052 * sin((i + 1) * pi / 9)
            prism(
                (0, y, 0.173),
                [(-0.019, 0), (0.016, 0), (-0.014, h), (-0.049, h * 0.8)],
                0.094,
                accent if i % 3 else paint,
                0.004,
                0,
            )
            plate((0, y - 0.022, 0.159 + h), (0.082, 0.032, 0.017), glow, 0.003, 0.004, 2)
        for s in SIDES:
            hose(
                [
                    (s * 0.063, 0.137, 0.18),
                    (s * 0.11, 0.037, 0.188),
                    (s * 0.12, -0.159, 0.17),
                    (s * 0.192, -0.156, 0.118),
                ],
                0.014,
                copper,
            )
    elif tag == "nightjar_crest":
        case((0.382, 0.348, 0.217), "NJ / 4", False)
        slit(0.363, 0.165, 0.052, 0.179)
        k.flare((0, 0.312, -0.07), (0, 0.184, 0.025), 0.064, trim, 4)
        for s in SIDES:
            for i in range(3):
                # Swept vanes carry the fine sensor traces back from the beak.
                x = s * (0.068 + i * 0.077)
                h = 0.244 - i * 0.046
                y = 0.232 - i * 0.023
                pts = [
                    (y, 0.094 - i * 0.046),
                    (y - 0.099, 0.152 - i * 0.038),
                    (-0.276 - 0.043 * i, h),
                    (-0.399 - 0.029 * i, h + 0.028),
                    (-0.274, h - 0.093),
                    (0.011, -0.009 - i * 0.045),
                ]
                prism((x, 0, 0), pts, 0.086, ivory if i != 1 else paint, 0.005, 0)
                strut((x, y - 0.093, 0.157 - i * 0.038), (x, -0.277 - 0.043 * i, h + 0.003), 0.009, glow, 8)
                bolt(x + s * 0.044, 0.079, 0.113 - i * 0.046, 0, s, 0.009)
            k.dial((s * 0.253, 0.108, 0.016), 0.044, 0, s, True, 4)
        plate((0, 0.078, 0.148), (0.076, 0.2, 0.081), black, 0.006, 0.018, 0)
        optic((0, 0.187, 0.152), 0.041, 4)
    elif tag == "arc_antennae":
        case((0.398, 0.317, 0.239), "HV / 03")
        optic((0, 0.156, 0.032), 0.123, 7, True)
        for s in SIDES:
            a = (s * 0.183, -0.047, 0.112)
            b = (s * 0.285, -0.082, 0.364)
            c = (s * 0.31, -0.092, 0.448)
            strut(a, c, 0.023, trim, 12)
            k.spring(a, b, 0.042, 0.01, 6, copper)
            strut(a, (s * 0.211, -0.05, 0.17), 0.058, black)
            strut(b, c, 0.035, graphite)
            k.flare((s * 0.313, -0.094, 0.477), b, 0.044, glow, 7)
            k.flare((s * 0.313, -0.094, 0.492), c, 0.018, light, 6)
            hose(
                [
                    (s * 0.143, 0.167, 0.022),
                    (s * 0.172, 0.202, -0.067),
                    (s * 0.283, 0.053, -0.043),
                    (s * 0.233, -0.044, 0.153),
                ],
                0.012,
                copper,
            )
            for h in range(3):
                plate((s * 0.155, 0.161, 0.037 + (h - 1) * 0.034), (0.043, 0.015, 0.015), glow, 0.002, 0.004)
        k.hazard((0, -0.037, 0.153), 0.191, 0.068, 4, 2)
    else:
        case((0.376, 0.285, 0.235), "HART / 3")
        # A tapered steel skull with sockets and branched hydraulic horns.
        face = [
            (-0.207, 0.167),
            (-0.054, 0.129),
            (0, 0.153),
            (0.054, 0.129),
            (0.207, 0.167),
            (0.198, 0.019),
            (0.074, -0.114),
            (0.047, -0.163),
            (-0.047, -0.163),
            (-0.074, -0.114),
            (-0.198, 0.019),
        ]
        prism((0, 0.142, 0), face, 0.088, paint, 0.008)
        slit(0.347, 0.181, 0.042, 0.301)
        for s in SIDES:
            prism(
                (0, 0.227, 0),
                [(s * x, z) for x, z in [(0, 0.116), (0.044, 0.05), (0.059, -0.131), (0.013, -0.16)]],
                0.053,
                ivory,
                0.004,
            )
            bolt(s * 0.033, 0.255, -0.079, r=0.009)
            a = (s * 0.195, -0.011, 0.071)
            b = (s * 0.32, -0.055, 0.213)
            c = (s * 0.357, -0.081, 0.327)
            k.ram(a, b, 0.047, brass)
            strut(b, c, 0.032, trim, 8)
            k.flare((s * 0.48, -0.112, 0.44), c, 0.037, trim, 6)
            k.flare((s * 0.305, -0.011, 0.469), c, 0.032, accent, 6)
            k.flare((s * 0.231, 0.007, 0.331), b, 0.03, trim)
            k.flare((s * 0.414, 0.073, 0.318), b, 0.028, brass)
            hose([a, (s * 0.183, -0.078, 0.147), (s * 0.228, -0.111, 0.188), b], 0.01, rubber)
            k.dial((s * 0.209, 0.003, 0.093), 0.059, 0, s, False, 5)
        k.vent((0, 0.157, 0.112), 0.082, 0.046, 3)


def beacon(tag):
    if tag == "duskcowl_hood":
        # Folded hood plates leave the face in shadow. Slit spans the folds.
        case((0.345, 0.315, 0.218), "DUSK / 4", False)
        plate((0, 0.128, 0.03), (0.368, 0.153, 0.233), rubber, 0.011, 0.074)
        for s in SIDES:
            side = [
                (s * x, z)
                for x, z in [
                    (0, 0.152),
                    (0.125, 0.123),
                    (0.202, 0.013),
                    (0.223, -0.123),
                    (0.296, -0.107),
                    (0.248, 0.101),
                    (0.177, 0.194),
                    (0, 0.233),
                ]
            ]
            prism((0, 0.009, 0.002), side, 0.426, ivory, 0.011)
            prism((0, 0.219, 0.002), side, 0.028, paint, 0.005)
            for j in range(3):
                plate(
                    (s * (0.208 + j * 0.022), 0.029, 0.092 - 0.061 * j),
                    (0.093, 0.464, 0.04),
                    black,
                    0.004,
                    0.019,
                    0,
                    rot=(0, -s * 0.326, 0),
                )
            plate(
                (s * 0.202, 0.108, -0.098), (0.088, 0.288, 0.068), accent, 0.006, 0.032, 0, rot=(0, 0.601 * s, 0)
            )
            bolt(s * 0.212, 0.237, 0.107, r=0.01)
            bolt(s * 0.257, 0.237, -0.082, r=0.009)
        plate((0, 0.214, 0.021), (0.339, 0.028, 0.041), glass, 0.003, 0.018)
        plate((0, 0.231, 0.023), (0.311, 0.007, 0.014), glow, 0.002, 0.005)
        plate((0, 0.236, 0.023), (0.068, 0.003, 0.006), light, 0)
        k.dial((0, -0.127, 0.221), 0.054, 2, 1, True, 4)
    else:
        # Mantle, oil reservoir and protected viewing glass on an open frame.
        for z, r, h, m in [
            (-0.089, 0.208, 0.08, ivory),
            (-0.033, 0.229, 0.033, accent),
            (0.091, 0.161, 0.231, glass),
            (0.216, 0.233, 0.038, paint),
            (0.253, 0.17, 0.048, black),
            (0.283, 0.122, 0.023, brass),
        ]:
            cyl((0, 0, z), r, h, m, 2, 0.006, 24)
        for i in range(8):
            t = i * tau / 8 + pi / 8
            x = 0.195 * cos(t)
            y = 0.195 * sin(t)
            k.ram((x, y, -0.062), (x, y, 0.244), 0.014, brass)
            bolt(x, y, 0.236, 2, 1, 0.011)
            if i % 2 == 1:
                strut((0.16 * cos(t), 0.16 * sin(t), 0.007), (0.16 * cos(t), 0.16 * sin(t), 0.176), 0.012, glow)
        for z in (-0.017, 0.03, 0.142, 0.183, 0.2):
            ring((0, 0, z), 0.169, 0.008, glow if z in (0.03, 0.142) else trim, 2, 32)
        for s in SIDES:
            if s > 0:
                optic((0, 0.163, 0.083), 0.086, 5, True)
            else:
                k.dial((0, -0.16, 0.085), 0.079, 1, s, True, 6)
            k.dial((s * 0.216, 0, 0.218), 0.052, 0, s, False, 3)
        arc((0, 0, 0.129), 0.244, 0.261, 0.35, pi - 0.35, 0.021, brass, 1, 24, 0.003)
        strut((-0.085, 0, 0.376), (0.085, 0, 0.376), 0.025, rubber)
        k.marker((0, 0.205, -0.097), "LUX", 0.133)


def fortress(tag):
    if tag == "bastion_cupola":
        # Cylindrical traverse, sloped blocks of spaced armor and a top hatch.
        cyl((0, 0, -0.087), 0.26, 0.093, black, 2, 0.009, 24)
        lathe(
            (0, 0, 0),
            [(0.253, -0.071), (0.299, -0.008), (0.267, 0.16), (0.17, 0.199), (0.078, 0.14), (0.04, -0.06)],
            ivory,
            2,
            12,
            0.008,
            False,
        )
        for i in range(10):
            a = i * tau / 10
            if i not in (2, 3):
                arc((0, 0, 0.049), 0.247, 0.322, a + 0.028, a + tau / 10 - 0.028, 0.193, black, 2, 3, 0.006)
                arc((0, 0, 0.07), 0.316, 0.336, a + 0.062, a + tau / 10 - 0.062, 0.123, paint, 2, 3, 0.003)
                bolt(0.299 * cos(a + 0.31), 0.299 * sin(a + 0.31), 0.146, 2, 1, 0.011)
                arc((0, 0, 0.052), 0.337, 0.342, a + 0.106, a + tau / 10 - 0.106, 0.016, glow, 2, 4, 0)
        plate((0, 0.241, 0.046), (0.34, 0.092, 0.211), accent, 0.009, 0.044)
        optic((-0.049, 0.282, 0.052), 0.094, 6, True)
        for z in (0.012, 0.086):
            k.dial((0.094, 0.282, z), 0.039, 1, 1, True, 0)
        cyl((0, -0.035, 0.198), 0.158, 0.062, paint, 2, 0.005, 20)
        k.dial((0, -0.035, 0.225), 0.134, 2, 1, False, 8, black)
        for s in SIDES:
            strut((s * 0.166, -0.132, 0.135), (s * 0.232, -0.171, 0.326 if s > 0 else 0.252), 0.012, trim)
            cyl((s * 0.174, -0.137, 0.187), 0.032, 0.077, rubber, 2, 0.003, 12)
        k.marker((0, -0.338, 0.057), "B / 05", 0.175, 1, -1)
        return
    # Vented gold menpō with flared eaves and paired projecting tusks.
    case((0.399, 0.318, 0.255), "ONI / 5", False)
    crest = [
        (-0.273, 0.116),
        (-0.127, 0.232),
        (0, 0.256),
        (0.127, 0.232),
        (0.273, 0.116),
        (0.167, 0.077),
        (0, 0.13),
        (-0.167, 0.077),
    ]
    prism((0, 0.051, 0.025), crest, 0.317, ivory, 0.009)
    prism((0, 0.212, 0.026), crest, 0.023, paint, 0.004)
    slit(0.376, 0.174, 0.054, 0.32)
    for s in SIDES:
        pts = [
            (s * x, z)
            for x, z in [(0.028, 0.026), (0.137, 0.078), (0.245, 0.138), (0.212, 0.053), (0.047, -0.003)]
        ]
        prism((0, 0.242, 0.069), pts, 0.034, trim, 0.004)
        jaw = [
            (s * x, z)
            for x, z in [
                (0.025, 0.014),
                (0.118, 0.004),
                (0.259, 0.067),
                (0.213, -0.046),
                (0.114, -0.156),
                (0.035, -0.133),
            ]
        ]
        prism((0, 0.176, 0.002), jaw, 0.118, paint, 0.007)
        for i in range(3):
            prism(
                (0.229 * s, 0, 0.026 - 0.056 * i),
                [(-0.178, 0.075), (0.111, 0.036), (0.16, -0.026), (-0.222 - 0.025 * i, -0.079)],
                0.068,
                paint if i == 1 else black,
                0.005,
                0,
            )
            bolt(s * 0.263, 0.061, 0.041 - 0.056 * i, 0, s, 0.009)
        k.flare((s * 0.216, 0.316, 0.032), (s * 0.136, 0.223, -0.097), 0.045, ceramic, 6)
        strut((s * 0.127, 0.122, 0.182), (s * 0.247, 0.122, 0.264), 0.044, brass, 8)
        k.flare((s * 0.293, 0.097, 0.411), (s * 0.235, 0.122, 0.237), 0.052, trim, 7)
        bolt(s * 0.192, 0.235, -0.013, r=0.012)
    k.flare((0, 0.321, -0.054), (0, 0.205, 0.085), 0.071, trim, 4)
    plate((0, 0.199, -0.108), (0.219, 0.115, 0.098), black, 0.008, 0.025)
    for i in range(-3, 4):
        plate(
            (i * 0.029, 0.257, -0.083 - 0.009 * abs(i)),
            (0.019, 0.021, 0.067),
            glow if i % 2 else brass,
            0.002,
            0.004,
        )
    k.dial((0, 0.235, 0.198), 0.059, 1, 1, True, 5)


def oracle(tag):
    from workshop import joint, mount

    if tag == "crown_of_wires":
        case((0.433, 0.298, 0.244), "REX / 6", False)
        cyl((0, -0.012, 0.144), 0.212, 0.072, graphite, 2, 0.006, 20)
        for i in range(9):
            a = i * tau / 9 + pi * 0.5
            at = lambda r, z: (r * cos(a), r * sin(a) - 0.012, z)
            h = 0.278 + 0.036 * (i % 2) + 0.101 * (i in (0, 3, 6))
            strut(at(0.185, 0.114), at(0.229, h), 0.021, trim)
            strut(at(0.186, 0.122), at(0.199, 0.183), 0.037, brass)
            k.flare(at(0.255, h + 0.039), at(0.225, h - 0.021), 0.025, glow, 6)
            b = a + tau / 9
            hose(
                [
                    at(0.19, 0.137),
                    at(0.242, h - 0.043),
                    (0.242 * cos(b), 0.242 * sin(b) - 0.012, 0.213),
                    (0.19 * cos(b), 0.19 * sin(b) - 0.012, 0.124),
                ],
                0.011,
                copper,
            )
        for i in (-1, 0, 1):
            hose(
                [
                    (
                        (0.217 + 0.012 * i) * cos(tau * j / 54),
                        (0.217 + 0.012 * i) * sin(tau * j / 54) - 0.012,
                        0.207 + i * 0.024 + 0.023 * cos(9 * tau * j / 54 + i * 1.32),
                    )
                    for j in range(55)
                ],
                0.01,
                copper,
                False,
            )
        for s in SIDES:
            plate((s * 0.165, 0.157, 0.021), (0.126, 0.055, 0.152), paint, 0.005, 0.026)
            for i in range(3):
                plate((s * 0.165, 0.187, -0.026 + 0.046 * i), (0.093, 0.012, 0.016), glow, 0.002, 0.006)
        optic((0, 0.164, 0.034), 0.105, 7, True)
        return
    # Independent gyroscope around the pupil. Stepped optical terminals on
    # each side act as the axial supports.
    case((0.348, 0.239, 0.214), "OR / 6", False)
    optic((0, 0.135, 0.051), 0.124, 8, True)
    for s in SIDES:
        plate((s * 0.235, 0.099, 0.046), (0.097, 0.273, 0.132), ivory, 0.009, 0.027, 0)
        k.dial((s * 0.28, 0.094, 0.046), 0.063, 0, s, True, 4)
        bolt(s * 0.23, 0.203, 0.115, 2, 1, 0.009)
    for j, (r, y) in enumerate(((0.162, 0.221), (0.217, 0.164), (0.267, 0.116))):
        mount(joint("RotorYHalo", (0, y, 0.052)) if j == 0 else None)
        pos = (0, 0, 0) if j == 0 else (0, y, 0.052)
        sleeve(pos, r - 0.014, r + 0.008, 0.031, trim if j == 0 else paint, 1, 40, 0.002)
        ring((pos[0], pos[1] + 0.018, pos[2]), r, 0.006, glow, 1, 40)
        for i in range(8):
            t = tau * i / 8 + j * pi / 8
            arc(
                pos,
                r + 0.006,
                r + 0.036 if i % 2 == 0 else r + 0.019,
                t - 0.082,
                t + 0.082,
                0.051,
                black if i % 2 else brass,
                1,
                3,
                0.002,
            )
            bolt((r + 0.016) * cos(t), pos[1] + 0.025, pos[2] + (r + 0.016) * sin(t), r=0.008)
    mount()
