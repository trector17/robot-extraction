"""Load-bearing frames. Each shell has a standard ring, arm bosses, backplane and stencil sockets."""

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

# Short codes stamped into the front apron. The player's hull number can
# replace the stamp without hiding the metal frame that holds it.
STAMPS = {
    "brawler_hull": "BH / 12",
    "junk_frame": "JX / 0",
    "ore_drum": "ORE 8",
    "scrapper_cage": "C / 09",
    "tinker_crate": "T / 16",
    "gantry_frame": "G / 20",
    "kiln_hull": "K / 21",
    "relay_frame": "RF / 4",
    "stilt_rig": "S / 18",
    "turtle_dome": "TD / 8",
    "wasp_frame": "W / 11",
    "bunker_crate": "BK / 3",
    "conductor_frame": "AC / 9",
    "razorback_wedge": "R / 27",
    "siege_body": "SB / 14",
    "slag_bulwark": "SL / 5",
    "hornet_hull": "H / 40",
    "nightglass_hull": "NG / 4",
    "pagoda_frame": "PG / 8",
    "reliquary_frame": "RQ / 5",
    "ribcage_hull": "RC / 6",
    "bastion_hull": "B / 54",
    "thornback": "TH / 5",
    "vanguard_shell": "V / 55",
    "hollow_monolith": "Ø / 6",
    "iron_choir": "IC / 6",
    "wardens_aegis": "VA / 6",
    "comp_shell_skitter": "SK / 1",
    "comp_shell_tinker": "TK / 1",
    "comp_shell_bulwark": "BW / 2",
    "comp_shell_hound": "HD / 3",
}


class Hull:
    def __init__(self, p):
        self.id = p["id"]
        self.tier = p["tier"]
        self.a, self.c, self.b = [v / 2 for v in p.get("size", [1.2, 1.0, 1.0])]
        self.edge = brass if self.tier == 5 else trim
        self.neck_y = 0.24 * self.b

    def fittings(self):
        a, b, c = self.a, self.b, self.c
        # Upper neck bearing. No head is part of the chassis.
        plate((0, self.neck_y, c - 0.092), (0.67, 0.57, 0.106), black, 0.012, 0.11, 2)
        for radius, z, d, mat in [
            (0.285, -0.052, 0.048, rubber),
            (0.252, -0.028, 0.03, accent),
            (0.212, -0.012, 0.02, graphite),
            (0.168, 0, 0.027, brass),
        ]:
            cyl((0, self.neck_y, c + z), radius, d, mat, 2, 0.002, 32)
        for i in range(8):
            t = tau * i / 8
            bolt(0.233 * cos(t), self.neck_y + 0.233 * sin(t), c - 0.013, 2, 1, 0.009)
        # Annotated top cover and inset inboard sockets for a custom emblem.
        plate((0, -b * 0.54, c - 0.072), (0.53, 0.247, 0.083), black, 0.009, 0.039, 2)
        plate((0, -b * 0.54, c - 0.023), (0.445, 0.21, 0.021), ivory, 0.005, 0.029, 2)
        joint("BadgeTop", (0, -b * 0.54, c - 0.010))
        for s in (-1, 1):
            bolt(0.18 * s, -b * 0.54, c - 0.012, 2, 1, 0.012)
            cyl((s * (a - 0.09), 0, 0), min(0.27, c * 0.66), 0.21, rubber, 0, 0.004, 20)
            cyl((s * (a - 0.018), 0, 0), min(0.215, c * 0.52), 0.095, accent, 0, 0.003, 20)
            # Flush service hatch just behind each shoulder.
            x = a + 0.01
            y = -b * 0.59
            z = c * 0.45
            plate((s * (x - 0.105), y, z), (0.221, 0.263, 0.223), black, 0.009, 0.035, 0)
            plate((s * (x + 0.007), y, z), (0.029, 0.221, 0.188), paint, 0.006, 0.029, 0)
            joint("BadgeR" if s > 0 else "BadgeL", (s * (x + 0.024), y, z))
            for e in (-1, 1):
                bolt(s * (x + 0.022), y + e * 0.087, z - 0.065, 0, s, 0.008)
            # Rear lamps and a bus bar leading to the detachable battery.
            p = (s * (a * 0.74), -b + 0.013, c * 0.35)
            plate(p, (0.159, 0.127, 0.143), black, 0.009, 0.022)
            cyl((p[0], -b - 0.052, p[2]), 0.059, 0.024, accent, 1, 0.002, 16)
            cyl((p[0], -b - 0.068, p[2]), 0.047, 0.013, glass, 1, 0, 16)
            joint("TailR" if s > 0 else "TailL", (p[0], -b - 0.078, p[2]))
            hose(
                [
                    (s * 0.22, -b, 0.154),
                    (s * (a * 0.58), -b - 0.008, 0.04),
                    (s * (a * 0.64), -b + 0.018, -0.14),
                    (s * (a * 0.47), -b + 0.104, -c * 0.55),
                ],
                0.022,
                red if s == 1 else copper,
            )
        plate((0, -b + 0.042, 0), (0.67, 0.112, 0.6), graphite, 0.014, 0.084)
        plate((0, -b - 0.01, 0), (0.54, 0.054, 0.49), rubber, 0.009, 0.066)
        for x in (-0.195, 0, 0.195):
            cyl((x, -b - 0.04, 0), 0.064, 0.029, brass, 1, 0.004, 12)
        # Lower bearing fits the canonical locomotion height on every build.
        plate((0, 0, -c + 0.105), (1.43 * a, 1.35 * b, 0.145), black, 0.017, 0.10, 2)
        cyl((0, 0, -c + 0.045), min(a, b) * 0.66, 0.108, accent, 2, 0.008, 24)

    def apron(self, depth, tag_height, lamp_height):
        # Use the physical plate and the locator itself for personal numbers.
        pos = (0, depth, tag_height)
        plate(pos, (0.46, 0.092, 0.178), self.edge, 0.009, 0.032)
        plate((0, depth + 0.047, tag_height), (0.417, 0.028, 0.146), rubber, 0.005, 0.026)
        for s in (-1, 1):
            bolt(s * 0.188, depth + 0.062, tag_height, r=0.009)
        node = joint("FactoryTag", (0, depth + 0.064, tag_height))
        mount(node)
        stencil(STAMPS[self.id], (0, 0, 0), 0.113, ceramic)
        mount()
        for r, y, d, m in [
            (0.103, 0.001, 0.094, graphite),
            (0.088, 0.05, 0.024, self.edge),
            (0.067, 0.064, 0.013, glass),
        ]:
            cyl((0, depth + y, lamp_height), r, d, m, 1, 0.0025, 24)
        joint("IFF", (0, depth + 0.074, lamp_height))

    def brawler(self):
        # Short-wheelbase hydraulic freight body. Split nose cheeks carry a
        # welded bull bar, twin vertical shocks and an oil cooler.
        plate((0, -0.026, 0.016), (1.494, 1.103, 0.96), graphite, 0.032, 0.172, 2)
        plate((0, -0.055, 0.381), (1.512, 1.127, 0.232), ivory, 0.017, 0.169, 2)
        plate((0, 0.02, 0.493), (1.25, 0.982, 0.109), ivory, 0.013, 0.15, 2)
        plate((0, 0.458, 0.11), (1.311, 0.291, 0.731), rubber, 0.018, 0.142)
        plate((0, 0.539, 0.303), (1.04, 0.18, 0.347), ivory, 0.015, 0.105)
        plate((0, 0.54, 0.006), (0.886, 0.162, 0.395), accent, 0.011, 0.065)
        k.vent((0, 0.625, 0.005), 0.799, 0.324, 6, trim=graphite)
        for x in (-0.182, 0.182):
            plate((x, 0.652, 0.008), (0.022, 0.024, 0.296), trim, 0.003, 0.006)
        # Frame rails below the cooling core.
        plate((0, 0.424, -0.315), (1.472, 0.342, 0.286), black, 0.018, 0.083)
        plate((0, 0.573, -0.331), (1.32, 0.156, 0.226), paint, 0.015, 0.063)
        plate((0, 0.531, -0.488), (0.76, 0.17, 0.108), graphite, 0.012, 0.043)
        self.apron(0.621, -0.325, 0.313)
        for s in (-1, 1):
            # Four-piece cast cheek and cast-in strip headlamp.
            outline = [
                (0.341, 0.433),
                (0.47, 0.536),
                (0.627, 0.536),
                (0.755, 0.404),
                (0.799, 0.162),
                (0.703, -0.165),
                (0.561, -0.17),
                (0.5, 0.12),
                (0.418, 0.214),
            ]
            prism((0, 0.443, 0), [(s * x, z) for x, z in outline], 0.293, ivory, 0.019)
            inlay = [
                (0.515, 0.407),
                (0.639, 0.42),
                (0.709, 0.313),
                (0.732, 0.14),
                (0.666, -0.091),
                (0.593, -0.091),
                (0.56, 0.16),
            ]
            prism((0, 0.59, 0), [(s * x, z) for x, z in inlay], 0.041, paint, 0.006)
            for x, z in ((0.552, 0.336), (0.65, -0.027), (0.714, 0.235)):
                bolt(s * x, 0.612, z, r=0.017)
            plate((s * 0.304, 0.625, 0.319), (0.293, 0.056, 0.149), graphite, 0.007, 0.04)
            plate((s * 0.304, 0.655, 0.319), (0.223, 0.021, 0.089), glass, 0.003, 0.018)
            for x in (0.237, 0.305, 0.373):
                plate((s * x, 0.67, 0.32), (0.049, 0.014, 0.056), glow if x != 0.305 else light, 0.003, 0.008)
            plate((s * 0.31, 0.623, 0.421), (0.351, 0.079, 0.039), paint, 0.007, 0.015)
            # Slanted steel brush guards tied to the tow eyes.
            k.ram((s * 0.61, 0.674, -0.312), (s * 0.498, 0.688, 0.178), 0.048, black)
            for x, y, z in ((0.60, 0.645, -0.306), (0.496, 0.638, 0.157)):
                plate((s * x, y, z), (0.158, 0.119, 0.108), graphite, 0.009, 0.021)
                bolt(s * x, y + 0.062, z, r=0.017)
            k.hazard((s * 0.351, 0.653, -0.326), 0.178, 0.079, 3)
            ring((s * 0.497, 0.556, -0.48), 0.064, 0.014, brass, 1, 18)
            plate((s * 0.498, 0.489, -0.442), (0.124, 0.146, 0.094), accent, 0.007, 0.023)
            # Twin heat exchangers under the outboard covers.
            plate((s * 0.674, -0.037, 0.42), (0.234, 0.728, 0.277), paint, 0.015, 0.067, 2)
            k.vent((s * 0.68, -0.054, 0.562), 0.167, 0.417, 7, 2, 1, graphite)
            for y in (-0.321, 0.233):
                bolt(s * 0.675, y, 0.562, 2, 1, 0.015)
            plate((s * 0.745, -0.014, -0.265), (0.116, 0.613, 0.191), ivory, 0.009, 0.033, 0)
            k.marker((s * 0.807, -0.039, -0.279), "P / 320", 0.287, 0, s)
            for x in (0.428, 0.516):
                k.ram((s * x, -0.565, -0.414), (s * x, -0.571, 0.369), 0.042, paint)
            k.vent((s * 0.591, -0.571, -0.046), 0.146, 0.357, 7, 1, -1, accent)
            hose(
                [
                    (s * 0.642, -0.401, 0.51),
                    (s * 0.627, -0.61, 0.432),
                    (s * 0.432, -0.626, 0.387),
                    (s * 0.327, -0.578, 0.212),
                ],
                0.024,
                rubber,
            )
            for i in range(3):
                bolt(s * (0.09 + i * 0.103), 0.622, -0.481, r=0.016)

    def cradle(self, width=0.79):
        """A shoulder bridge and waist sill on open or underslung frames."""
        a, b, c = self.a, self.b, self.c
        plate((0, 0, c - 0.13), (1.8 * a, b * 1.555, 0.148), black, 0.014, 0.103, 2)
        plate((0, 0, c - 0.064), (a * 1.623, b * 1.583, 0.066), ivory, 0.01, 0.086, 2)
        plate((0, 0, -c + 0.163), (a * 1.675, b * 1.636, 0.139), ivory, 0.012, 0.1, 2)
        cyl((0, 0, 0), 0.188, a * 2, graphite, 0, 0.004, 20)
        for s in (-1, 1):
            plate((s * a * width, -0.541 * b, 0.236 * c), (0.162, 0.326, 0.937 * c), paint, 0.008, 0.052, 0)
            k.vent((s * 0.572 * a, -b * 0.807, c - 0.113), a * 0.39, 0.132, 4, 1, -1)
            for f in (-1, 1):
                bolt(s * a * 0.642, b * f * 0.488, c - 0.031, 2, 1, 0.015)
        plate((0, b * 0.769, -c * 0.56), (0.552, b * 0.396, 0.236), black, 0.015, 0.047)
        plate((0, b * 0.728, c * 0.471), (0.365, b * 0.466, 0.253), paint, 0.016, 0.041)
        self.apron(b * 0.964, -c * 0.561, c * 0.476)

    def scrap(self):
        a, b, c = self.a, self.b, self.c
        self.cradle()
        if self.id == "junk_frame":
            # Bent angle iron, an exposed pulley, hose clamps and a riveted
            # door from another machine. The asymmetric tow loop is deliberate.
            plate((0, 0, 0.012), (0.877, 0.779, 0.59), graphite, 0.018, 0.055, 2)
            for i in range(4):
                plate(
                    (0, 0.388, 0.257 - 0.138 * i),
                    (0.885 - 0.055 * i, 0.049, 0.124),
                    [ivory, black, accent, paint][i],
                    0.009,
                    0.013,
                    1,
                    rot=(0.07, (-1) ** i * 0.056, 0),
                )
            for s in (-1, 1):
                for f in (-1, 1):
                    strut((s * 0.427, f * 0.317, -0.3), (s * 0.476, f * 0.318, 0.337), 0.042, copper, 8)
                plate((s * 0.495, 0, 0), (0.032, 0.523, 0.506), ivory, 0.005, 0.034, 0, rot=(s * 0.108, 0, 0))
                for y in (-0.18, 0.18):
                    for z in (-0.19, 0.18):
                        bolt(s * 0.513, y, z, 0, s, 0.019)
            plate((-0.31, 0.418, 0.078), (0.325, 0.045, 0.44), paint, 0.007, 0.041, 1, rot=(0, -0.16, 0))
            k.vent((-0.301, 0.443, 0.05), 0.215, 0.236, 5, trim=graphite)
            k.dial((0.274, 0.422, 0.061), 0.139, 1, 1, False, 5)
            hose(
                [(0.343, 0.437, -0.042), (0.177, 0.485, -0.121), (0.089, 0.466, 0.021), (-0.135, 0.435, 0.14)],
                0.019,
                red,
            )
            for x in (-0.402, -0.208):
                bolt(x, 0.441, 0.235, r=0.023)
            ring((-0.378, 0.436, -0.289), 0.089, 0.018, brass, 1, 16)
            k.hazard((0.285, 0.43, -0.201), 0.187, 0.053, 3)
            return
        if self.id == "tinker_crate":
            # Interlocked panels, a row of drawers and actual lifting catches.
            plate((0, 0, 0), (a * 1.91, b * 1.72, c * 1.665), ivory, 0.02, 0.092, 2)
            for f in (-1, 1):
                for i in range(-4, 5):
                    plate((i * 0.13, f * b * 0.86, 0), (0.081, 0.046, 0.794), black, 0.004, 0.013)
            for s in (-1, 1):
                for f in (-1, 1):
                    plate((s * 0.61, f * 0.486, 0), (0.131, 0.156, 0.973), paint, 0.009, 0.027, 2)
                    for z in (-0.348, 0.348):
                        plate((s * 0.608, f * 0.563, z), (0.106, 0.033, 0.14), graphite, 0.003, 0.012)
                        bolt(s * 0.61, f * 0.589, z, 1, f, 0.019)
                for i in range(3):
                    z = 0.282 - i * 0.237
                    plate((s * 0.392, 0.552, z), (0.284, 0.071, 0.179), paint if i == 1 else ivory, 0.007, 0.023)
                    plate((s * 0.392, 0.594, z + 0.026), (0.146, 0.038, 0.041), accent, 0.003, 0.008)
                    bolt(s * 0.392, 0.594, z - 0.049, r=0.013)
                k.marker((s * 0.673, 0.104, 0.317), "STORE", 0.264, 0, s)
                hose(
                    [
                        (s * 0.438, 0.221, 0.424),
                        (s * 0.44, 0.175, 0.564),
                        (s * 0.521, -0.187, 0.563),
                        (s * 0.524, -0.22, 0.39),
                    ],
                    0.023,
                    accent,
                    False,
                )
            k.vent((0, 0.539, 0.001), 0.402, 0.165, 4, hot=True)
            return
        # A full tubular cage and a diagonal anti-intrusion bar. The gantry's
        # open lattice and overhead hoist share only the interface pieces.
        for s in (-1, 1):
            if self.id == "scrapper_cage":
                for f in (-1, 1):
                    hose(
                        [
                            (s * 0.396, f * 0.287, -0.43),
                            (s * 0.509, f * 0.373, -0.216),
                            (s * 0.513, f * 0.384, 0.201),
                            (s * 0.426, f * 0.354, 0.387),
                            (s * 0.066, f * 0.348, 0.385),
                        ],
                        0.043,
                        paint,
                    )
                    for z in (-0.22, 0.192):
                        cyl((s * 0.511, f * 0.373, z), 0.052, 0.073, accent, 2, 0.001, 12)
                strut((s * 0.507, -0.317, -0.272), (s * 0.511, 0.311, 0.297), 0.03, brass)
                strut((s * 0.507, 0.311, -0.272), (s * 0.513, -0.317, 0.297), 0.03, graphite)
                for y in (-0.136, 0.145):
                    k.ram((s * 0.332, y, -0.364), (s * 0.301, y, 0.294), 0.057, accent)
                k.dial((s * 0.339, 0.334, 0.014), 0.111, 1, 1, True, 5)
            else:
                for f in (-1, 1):
                    x = s * 0.471
                    y = f * 0.351
                    for dx in (-0.056, 0.056):
                        plate((x + dx, y, 0), (0.032, 0.094, 0.776), paint, 0.004)
                    for i in range(5):
                        strut(
                            (x - 0.054, y, -0.348 + 0.14 * i), (x + 0.053, y, -0.208 + 0.14 * i), 0.019, accent, 8
                        )
                for z in (-0.273, 0.311):
                    plate((s * 0.49, 0, z), (0.167, 0.811, 0.071), paint, 0.007, 0.02, 2)
                strut((s * 0.495, -0.353, 0.312), (s * 0.491, 0.339, -0.29), 0.027, trim)
                k.hazard((s * 0.467, 0.412, 0.002), 0.098, 0.49, 3)
        if self.id == "gantry_frame":
            cyl((0, 0.096, 0.037), 0.163, 0.484, graphite, 0, 0.004, 24)
            for i in range(9):
                ring((-0.18 + i * 0.045, 0.096, 0.037), 0.157, 0.021, copper, 0, 20)
            strut((-0.075, 0.254, 0.034), (-0.075, 0.412, -0.144), 0.012, rubber)
            strut((0.075, 0.254, 0.034), (0.075, 0.412, -0.144), 0.012, rubber)
            k.hazard((0, 0.409, -0.126), 0.235, 0.077)
        else:
            cyl((0, 0, 0), 0.214, 0.493, rubber, 2, 0.005, 16)
            for i in range(-2, 3):
                ring((0, 0, i * 0.08), 0.224, 0.023, brass, 2, 16)
            strut((-0.423, 0.409, -0.251), (0.401, 0.409, 0.276), 0.03, graphite)

    def barrel(self):
        ore = self.id == "ore_drum"
        # A pressed ore hopper vs a refractory-lined foundry furnace.
        profile = (
            [
                (0.44, -0.557),
                (0.59, -0.323),
                (0.618, 0.288),
                (0.645, 0.415),
                (0.558, 0.502),
                (0.355, 0.509),
                (0.326, -0.456),
            ]
            if ore
            else [
                (0.456, -0.501),
                (0.543, -0.42),
                (0.573, 0.219),
                (0.512, 0.409),
                (0.39, 0.494),
                (0.29, 0.48),
                (0.283, -0.434),
            ]
        )
        lathe((0, 0, 0), profile, ivory if ore else black, 2, 24)
        for z, r in (
            ((-0.317, 0.61), (0.305, 0.636), (0.427, 0.648))
            if ore
            else ((-0.413, 0.555), (-0.196, 0.568), (0.211, 0.587), (0.37, 0.541))
        ):
            sleeve((0, 0, z), r - 0.063, r, 0.068, graphite if ore else brass, 2, 32, 0.003)
            for i in range(12):
                a0 = i * tau / 12
                cyl((r * cos(a0), r * sin(a0), z + 0.034), 0.017, 0.014, trim, 2, 0, 6)
        for s in (-1, 1):
            cyl((s * 0.616, 0, 0), 0.216, 0.189, accent, 0, 0.007, 20)
            plate((s * 0.529, -0.341, 0.231), (0.286, 0.229, 0.24), ivory, 0.014, 0.053, 2)
            x = s * (0.498 if ore else 0.555)
            if ore:
                k.ram((x, 0.398, -0.353), (x, 0.286, 0.418), 0.047, trim)
                plate((x, 0.369, 0.176), (0.156, 0.178, 0.462), paint, 0.011, 0.046, 2)
                k.hazard((x, 0.46, 0.219), 0.134, 0.107, 3)
                ring((x, -0.23, 0.436), 0.105, 0.022, trim, 0, 16)
                for i in range(3):
                    hose(
                        [
                            (x * 0.6, -0.335, 0.38),
                            (x * 0.739, -0.561, 0.252),
                            (x * 0.825, -0.542, -0.211),
                            (x * 0.704, -0.439, -0.377),
                        ],
                        0.018,
                        red if i == 0 else rubber,
                    )
                    x += s * 0.046
            else:
                for i in range(-2, 3):
                    a0 = i * 0.333
                    plate(
                        (s * 0.566 * cos(a0), 0.566 * sin(a0), -0.006),
                        (0.067, 0.141, 0.572),
                        ivory,
                        0.007,
                        0.021,
                        0,
                        rot=(0, 0, a0 * s),
                    )
                    plate(
                        (s * 0.604 * cos(a0), 0.604 * sin(a0), 0.018),
                        (0.016, 0.029, 0.341),
                        glow,
                        0.001,
                        0.009,
                        0,
                        rot=(0, 0, a0 * s),
                    )
                cyl((s * 0.461, -0.418, 0.281), 0.112, 0.695, graphite, 2, 0.005, 16)
                for j in range(5):
                    sleeve((s * 0.461, -0.418, 0.427 + j * 0.048), 0.097, 0.124, 0.024, trim, 2, 16, 0)
                cyl((s * 0.461, -0.418, 0.639), 0.082, 0.024, glow, 2, 0, 16)
        if ore:
            plate((0, 0.578, 0.042), (0.592, 0.14, 0.506), ivory, 0.012, 0.103)
            k.vent((0, 0.65, 0.051), 0.43, 0.251, 5, trim=graphite)
            k.marker((0, 0.652, -0.142), "MAX  480", 0.337)
            plate((0, 0.57, -0.303), (0.724, 0.141, 0.217), paint, 0.008, 0.045)
        else:
            cyl((0, 0.549, 0.035), 0.329, 0.155, paint, 1, 0.007, 24)
            cyl((0, 0.631, 0.035), 0.286, 0.036, rubber, 1, 0.003, 24)
            cyl((0, 0.655, 0.035), 0.223, 0.029, glow, 1, 0.003, 24)
            for i in range(-3, 4):
                plate((i * 0.063, 0.679, 0.035), (0.034, 0.023, 0.427 - 0.013 * i * i), graphite, 0.002, 0.011)
            ring((0, 0.681, 0.035), 0.237, 0.018, copper)
            for j in range(8):
                t = tau * j / 8
                bolt(0.292 * cos(t), 0.641, 0.035 + 0.292 * sin(t), r=0.015)
            plate((0, 0.481, -0.356), (0.607, 0.277, 0.212), black, 0.009, 0.05)
            plate((0, 0.513, 0.387), (0.37, 0.245, 0.21), paint, 0.013, 0.061)
        self.apron(0.647 if ore else 0.627, -0.315 if ore else -0.358, 0.311 if ore else 0.384)

    def spine(self):
        tag = self.id
        a, b, c = self.a, self.b, self.c
        self.cradle()
        plate((0, -0.147, 0), (0.388, 0.464, 1.661 * c), black, 0.011, 0.074)
        for z in (-0.42 * c, 0.06 * c, 0.501 * c):
            plate((0, 0.003, z), (0.594, 0.645, 0.082), graphite, 0.009, 0.118, 2)
        for s in (-1, 1):
            k.ram((s * a * 0.692, -0.412 * b, -0.736 * c), (s * a * 0.701, -0.5 * b, 0.747 * c), 0.062, ivory)
            hose(
                [
                    (s * 0.26, -0.408 * b, c * 0.626),
                    (s * a * 0.642, -0.654 * b, 0.113),
                    (s * a * 0.735, -0.656 * b, -0.222),
                    (s * 0.236, -0.362 * b, -0.68 * c),
                ],
                0.022,
                red if s < 0 else copper,
            )
        if tag == "stilt_rig":
            # Paired long booms leave daylight through the pilot's chest.
            for s in (-1, 1):
                for x, mat in ((0.31, paint), (0.432, ivory)):
                    plate((s * x, 0.189, 0), (0.091, 0.207, 1.054), mat, 0.008, 0.026, 2)
                    for z in (-0.376, -0.123, 0.163, 0.393):
                        bolt(s * x, 0.303, z, r=0.013)
                k.ram((s * 0.278, 0.331, -0.566), (s * 0.309, 0.354, 0.566), 0.04, trim)
                k.dial((s * 0.37, 0.298, 0.018), 0.11, 1, 1, True, 4)
                plate((s * 0.372, -0.147, 0.462), (0.094, 0.129, 0.763), black, 0.008, 0.026)
                cyl((s * 0.372, -0.147, 0.851), 0.033, 0.042, glow, 2, 0, 12)
        elif tag == "relay_frame":
            for s in (-1, 1):
                plate((s * 0.326, 0.179, 0), (0.266, 0.318, 0.728), ivory, 0.013, 0.079, 0)
                k.vent((s * 0.333, 0.342, 0.024), 0.204, 0.318, 8, hot=True)
                for j in range(2):
                    x = s * (0.397 + 0.101 * j)
                    y = -0.206 + 0.216 * j
                    k.ram((x, y, 0.007), (x, y, 0.816 - 0.183 * j), 0.038, black)
                    cyl((x, y, 0.805 - 0.183 * j), 0.022, 0.047, glow, 2, 0, 12)
                    for i in range(3):
                        plate((x, y, 0.515 + 0.066 * i - 0.171 * j), (0.123, 0.041, 0.022), trim, 0.003, 0.005)
                for i in range(4):
                    plate((s * 0.376, -0.302, 0.076 - i * 0.075), (0.343, 0.266, 0.045), paint, 0.006, 0.023, 2)
            k.dial((0, 0.382, 0.018), 0.125, 1, 1, True, 6)
        elif tag == "conductor_frame":
            # Porcelain insulators and a central copper winding.
            cyl((0, 0.203, 0), 0.177, 0.789, glass, 2, 0.005, 24)
            k.spring((0, 0.203, -0.317), (0, 0.203, 0.333), 0.187, 0.021, 10, copper)
            for s in (-1, 1):
                x = s * 0.478
                cyl((x, 0.168, 0.042), 0.134, 0.924, black, 2, 0.005, 20)
                for i in range(10):
                    z = -0.322 + i * 0.079
                    sleeve((x, 0.168, z), 0.118, 0.162, 0.033, ivory if i in (0, 9) else copper, 2, 20, 0.002)
                    ring((x, 0.168, z + 0.027), 0.136, 0.009, glow, 2, 20)
                for j in range(3):
                    z = (j - 1) * 0.157
                    hose(
                        [(s * 0.236, 0.225, z), (s * 0.299, 0.358, z + 0.115), (s * 0.415, 0.283, z + 0.094)],
                        0.028,
                        trim,
                    )
                k.dial((x, 0.166, 0.493), 0.128, 2, 1, True)
                k.vent((s * 0.497, -0.497, -0.032), 0.281, 0.467, 7, 1, -1, brass)
        else:
            # Ribcage. Tapered strakes surround a suspended flux vessel.
            lathe(
                (0, 0.149, 0),
                [(0.116, -0.317), (0.195, -0.21), (0.195, 0.11), (0.095, 0.343), (0.048, 0)],
                glass,
                2,
                24,
            )
            for s in (-1, 1):
                for i in range(5):
                    z = (i - 2) * 0.149
                    x = (0.62 - 0.035 * abs(i - 2)) * s
                    pts = [
                        (s * 0.181, -0.34, z + 0.072),
                        (x, -0.3, z + 0.037),
                        (x, 0.226, z),
                        (s * 0.422, 0.528, z - 0.011),
                        (s * 0.145, 0.597, z - 0.057),
                    ]
                    hose(pts, 0.049, ivory)
                    hose([(x0, y0, z0 + 0.04) for x0, y0, z0 in pts], 0.011, glow)
                    k.flare((s * 0.06, 0.638, z - 0.042), pts[-1], 0.05, trim)
            for j in range(4):
                ring((0, 0.149, -0.189 + j * 0.119), 0.212, 0.018, glow, 2, 28)

    def tapered(self):
        # Wasp heat-exchange wedges, razorbacks and two swept interceptors.
        tag = self.id
        a, b, c = self.a, self.b, self.c
        spear = tag == "vanguard_shell"
        hornet = tag == "hornet_hull"
        steel = tag == "razorback_wedge"
        profile = [
            (-0.922, -0.611),
            (-0.665, -0.862),
            (0.587, -0.811),
            (1.014, -0.282),
            (0.966, 0.062),
            (0.261, 0.811),
            (-0.634, 0.815),
            (-0.919, 0.497),
        ]
        prism((0, 0, 0), [(y * b, z * c) for y, z in profile], 1.768 * a, black, 0.019, 0)
        top = [
            (-0.77, 0.413),
            (-0.221, 0.341),
            (0.683, 0.036),
            (1.01, -0.137),
            (0.641, 0.443),
            (0.159, 0.915),
            (-0.649, 0.91),
        ]
        for s in (-1, 1):
            x = a * 0.59 * s
            prism((x, 0, 0), [(y * b, z * c) for y, z in top], a * 0.707, ivory, 0.013, 0)
            edge = [(-0.59, 0.533), (0.869, -0.148), (0.705, 0.113), (0.097, 0.762), (-0.427, 0.745)]
            prism((a * 0.944 * s, 0, 0), [(y * b, z * c) for y, z in edge], 0.052, paint, 0.006, 0)
            for y, z in ((-0.406, 0.626), (0.578, 0.151)):
                bolt(s * (a * 0.944 + 0.027), b * y, c * z, 0, s, 0.013)
            k.dial((s * a * 0.516, b * 0.859, 0.014), 0.087, 1, 1, True, 3)
            k.ram((s * a * 0.648, -b * 0.552, -c * 0.521), (s * a * 0.489, b * 0.682, -c * 0.318), 0.047, accent)
            if hornet:
                for j in range(4):
                    plate(
                        (x, b * (0.021 + 0.163 * j), c * (0.897 - 0.132 * j)),
                        (0.387, 0.058, 0.078),
                        yellow if j % 2 else graphite,
                        0.005,
                        0.014,
                        rot=(-0.583, 0, 0),
                    )
                for j in range(2):
                    k.flare(
                        (s * (a + 0.218 - j * 0.136), -b - 0.366, c + 0.152 - j * 0.252),
                        (x, -0.223, 0.311 - j * 0.089),
                        0.127,
                        trim,
                    )
                k.vent((x, -0.473, 0.021), 0.209, 0.205, 4, 1, -1, hot=True)
            elif steel:
                for j in range(4):
                    t = b * (-0.735 + j * 0.359)
                    prism(
                        (x, t, c * 0.782),
                        [(-0.16, -0.081), (0.091, -0.023), (0.029, 0.119), (-0.231, 0.246)],
                        0.041,
                        trim,
                        0.004,
                        0,
                    )
                plate((s * a * 0.812, b * 0.321, -0.131), (0.176, 0.854, 0.152), paint, 0.013, 0.049, 2)
                k.flare((s * 0.523, 0.866, -0.197), (x, 0.324, -0.138), 0.118, accent)
            elif spear:
                wing = [
                    (-0.224, 0.011),
                    (-0.418, 0.149),
                    (-0.814, 0.132),
                    (-0.481, 0.498),
                    (-0.056, 0.235),
                    (0.172, 0.049),
                ]
                prism((s * 0.484, -0.124, 0.135), wing, 0.187, ivory, 0.011, 0)
                k.fins((s * 0.577, -0.31, 0.356), 0.406, 0.278, -0.237, 0.044, 4, 0, s, brass)
                k.flare((s * 0.335, 0.91, -0.024), (s * 0.364, 0.256, 0.168), 0.151, trim)
                strut((s * 0.34, 0.812, -0.024), (s * 0.358, 0.28, 0.173), 0.023, glow)
            else:
                k.vent((x, -0.413, 0.036), 0.271, 0.269, 6, 1, -1, accent)
                plate((s * 0.313, -0.252, 0.363), (0.164, 0.576, 0.065), paint, 0.006, 0.053, 2, rot=(0.236, 0, 0))
                hose(
                    [(s * 0.43, -0.201, 0.096), (s * 0.469, 0.127, 0.226), (s * 0.366, 0.33, -0.024)],
                    0.019,
                    copper,
                )
        plate((0, b * 0.79, -c * 0.415), (0.537, b * 0.498, 0.229), paint, 0.013, 0.056)
        plate((0, b * 0.713, c * 0.136), (0.361, b * 0.585, 0.278), black, 0.012, 0.058)
        self.apron(b * 1.025, -c * 0.42, c * 0.155)
        k.vent((0, b * 0.821, c * 0.475), 0.327, 0.098, 3, hot=hornet or spear)

    def shell(self):
        tag = self.id
        a, b, c = self.a, self.b, self.c
        # A shell built from formed radial panels over an elliptical engine block.
        r = min(a, b)
        plate((0, 0, -c * 0.207), (1.78 * a, 1.66 * b, c * 1.054), black, 0.023, 0.264, 2)
        profile = [
            (0.443, -0.721),
            (0.834, -0.624),
            (1.008, -0.21),
            (0.95, 0.241),
            (0.742, 0.663),
            (0.401, 0.88),
            (0.208, 0.866),
            (0.198, -0.36),
        ]
        lathe((0, 0, 0), [(rad * r, z * c) for rad, z in profile], ivory, 2, 24, 0, False)
        belt = paint if self.tier <= 3 else trim
        for z, rr in ((-0.35, 0.986), (0.197, 0.978), (0.491, 0.873)):
            ring((0, 0, c * z), r * rr, 0.032, belt, 2, 24)
        for j in range(12):
            u = tau * j / 12
            x, y = cos(u), sin(u)
            for rr, z in ((0.954, 0.16), (0.881, 0.401), (0.718, 0.674)):
                plate(
                    (x * rr * r, y * rr * r, z * c),
                    (0.057, 0.048, 0.167),
                    graphite,
                    0.004,
                    0.015,
                    0,
                    rot=(0, -0.627, u),
                )
            if tag == "thornback":
                for z, rr in ((0.15, 1.01), (0.581, 0.816)):
                    v = 1 + 0.144 * cos(3 * u)
                    tip = (x * r * 1.331 * v, y * r * 1.323 * v - 0.113, c * (z + 0.488 * v))
                    base = (x * r * rr * 0.943, y * r * rr * 0.943, c * z)
                    k.flare(tip, base, 0.131, trim, 6)
                    strut(base, k.Vector(base).lerp(k.Vector(tip), 0.224), 0.126, graphite, 8)
                    strut(
                        k.Vector(base).lerp(k.Vector(tip), 0.23),
                        k.Vector(base).lerp(k.Vector(tip), 0.295),
                        0.119,
                        glow,
                        8,
                    )
            elif tag == "slag_bulwark":
                plate(
                    (x * 0.94 * r, y * 0.94 * r, 0.057),
                    (0.196, 0.335, 0.579),
                    paint if j % 3 else graphite,
                    0.017,
                    0.064,
                    0,
                    rot=(0, -0.226, u),
                )
                for t in (-0.128, 0, 0.128):
                    plate(
                        (x * 1.068 * r, y * 1.068 * r, 0.054 + t),
                        (0.061, 0.226, 0.039),
                        glow if j % 2 else trim,
                        0.003,
                        0.009,
                        0,
                        rot=(0, -0.226, u),
                    )
            else:
                cyl((x * r * 0.853, y * r * 0.853, 0.314), 0.075, 0.08, graphite, 2, 0.003, 6)
                bolt(x * r * 0.853, y * r * 0.853, 0.354, 2, 1, 0.027)
        for s in (-1, 1):
            x = s * a * 0.713
            plate((x, -b * 0.581, c * 0.31), (0.317, 0.271, 0.36), black, 0.009, 0.07, 2)
            k.vent((x, -b * 0.718, c * 0.34), 0.178, 0.224, 6, 1, -1, hot=tag != "turtle_dome")
            k.dial((x, b * 0.677, -0.084), 0.112, 1, 1, True, 5)
        plate((0, b * 0.875, -c * 0.409), (0.607, b * 0.389, 0.279), paint, 0.011, 0.067)
        plate((0, b * 0.788, c * 0.31), (0.49, b * 0.481, 0.333), black, 0.013, 0.098)
        self.apron(b * 1.052, -c * 0.398, c * 0.28)

    def armor(self):
        a, b, c = self.a, self.b, self.c
        tag = self.id
        # Tracked hulls and the royal citadel use a double-floor load path.
        plate((0, -0.044, 0), (a * 1.831, b * 1.641, c * 1.571), black, 0.026, 0.197, 2)
        for z in (-0.743, 0.737):
            plate((0, 0, c * z), (1.894 * a, 1.778 * b, 0.144), accent, 0.014, 0.179, 2)
        plate((0, 0, c * 0.831), (a * 1.804, b * 1.78, 0.105), ivory, 0.013, 0.16, 2)
        for s in (-1, 1):
            # Three ratcheting locks and a protected rear radiator.
            x = s * 0.667 * a
            k.vent((x, -b * 0.876, -c * 0.244), 0.357, 0.473, 9, 1, -1, hot=self.tier >= 4)
            for j in range(3):
                y = (j - 1) * 0.473 * b
                plate((s * 0.915 * a, y, -0.475 * c), (0.106, 0.319, 0.303), ivory, 0.011, 0.061, 0)
                plate((s * (0.915 * a + 0.06), y, -0.475 * c), (0.032, 0.086, 0.216), trim, 0.005, 0.011, 0)
                for z in (-0.066, 0.066):
                    bolt(s * (0.915 * a + 0.076), y, -0.475 * c + z, 0, s, 0.016)
            k.ram((x, -b * 0.571, c * 0.756), (x, b * 0.58, c * 0.762), 0.063, paint)
        if tag == "bunker_crate":
            # Recessed vision port, fixed horizontal glacis and offset hatch.
            for z, d in ((-0.389, 0.203), (-0.144, 0.196), (0.359, 0.309)):
                plate((0, 0.661, z), (1.714, 0.285, d), ivory, 0.015, 0.119, 2)
            plate((0, 0.72, 0.128), (1.429, 0.071, 0.167), rubber, 0.011, 0.047)
            plate((0, 0.767, 0.13), (1.309, 0.026, 0.088), glass, 0.004, 0.015)
            for i in range(-4, 5):
                plate((i * 0.151, 0.786, 0.13), (0.112, 0.012, 0.038), glow if i % 2 else accent, 0.002, 0.007)
            for s in (-1, 1):
                for z in (-0.407, -0.16, 0.319):
                    bolt(s * 0.651, 0.809, z, r=0.019)
                k.hazard((s * 0.443, 0.806, -0.376), 0.287, 0.089, 5)
            k.dial((-0.506, 0.018, 0.57), 0.202, 2, 1, False, 8)
            plate((0.473, 0.017, 0.561), (0.366, 0.581, 0.128), black, 0.012, 0.081, 2)
            k.vent((0.473, 0.017, 0.627), 0.304, 0.452, 8, 2)
            self.apron(0.802, -0.372, 0.345)
        elif tag == "siege_body":
            # A deep V-shaped prow with vertical louvres and two bumper rams.
            for s in (-1, 1):
                top = [
                    (0.029, 0.857),
                    (0.133, 0.099),
                    (0.759, -0.521),
                    (0.966, 0.315),
                    (0.892, 0.639),
                    (0.618, 0.746),
                ]
                prism((0, 0, 0.024), [(s * x, y) for x, y in top], 0.922, ivory, 0.023, 2)
                k.ram((s * 0.758, 0.689, -0.499), (s * 0.704, 0.584, 0.476), 0.093, black)
                plate((s * 0.738, 0.658, -0.411), (0.367, 0.319, 0.229), paint, 0.013, 0.074)
                k.hazard((s * 0.738, 0.819, -0.403), 0.242, 0.078, 5)
                plate((s * 0.703, 0.537, 0.407), (0.569, 0.452, 0.311), black, 0.018, 0.07, 2)
                k.vent((s * 0.708, 0.759, 0.409), 0.424, 0.193, 4, hot=True)
                for j in range(3):
                    x = s * (0.304 + j * 0.128)
                    plate((x, 0.806 - j * 0.011, 0.034), (0.089, 0.087, 0.544), graphite, 0.008, 0.032)
                    plate((x, 0.852 - j * 0.011, 0.043), (0.017, 0.009, 0.341), trim, 0.001, 0.006)
                ring((s * 0.458, 0.693, -0.518), 0.105, 0.027, brass, 1, 20)
            plate((0, 0.689, 0.002), (0.518, 0.361, 1.142), black, 0.019, 0.103)
            plate((0, 0.871, -0.029), (0.208, 0.087, 0.686), paint, 0.009, 0.042)
            k.vent((0, 0.922, 0.04), 0.166, 0.361, 7)
            self.apron(0.903, -0.392, 0.347)
        elif tag == "nightglass_hull":
            # Three inclined windshields with individual metal mullions.
            plate((0, 0.728, -0.296), (1.731, 0.297, 0.486), ivory, 0.022, 0.129)
            for i in (-1, 0, 1):
                ang = 0.29 * i
                x = i * 0.606
                for off, width, mat in ((0, 0.686, accent), (0.038, 0.627, black), (0.074, 0.583, glass)):
                    plate(
                        (x, 0.712 - 0.105 * abs(i) + off, 0.227),
                        (width, 0.127, 0.597),
                        mat,
                        0.014,
                        0.071,
                        1,
                        rot=(0.204, 0, -ang),
                    )
                for j in (0, 1):
                    plate(
                        (x, 0.851 - 0.102 * abs(i), 0.034 + 0.067 * j),
                        (0.502, 0.012, 0.027),
                        glow if not j else trim,
                        0.002,
                        0.009,
                        1,
                        rot=(0, 0, -ang),
                    )
                for e in (-1, 1):
                    bolt(x + e * 0.253, 0.807 - 0.092 * abs(i), 0.457, r=0.017)
            for s in (-1, 1):
                for j in range(4):
                    plate(
                        (s * 0.859, 0.441 - j * 0.245, 0.464),
                        (0.433, 0.124, 0.462),
                        paint,
                        0.012,
                        0.047,
                        0,
                        rot=(0.403, s * 0.245, 0),
                    )
                k.vent((s * 0.514, 0.881, -0.29), 0.448, 0.296, 6, trim=trim)
                k.dial((s * 0.958, 0.115, 0.239), 0.134, 0, s, True, 6)
            self.apron(0.885, -0.311, 0.171)
        else:
            # Citadel. Crenellated bastions, a portcullis and twin lookout
            # towers wrap around the independent head mount.
            plate((0, 0.794, -0.021), (1.204, 0.317, 1.131), ivory, 0.021, 0.122)
            k.vent((0, 0.962, 0.045), 0.779, 0.747, 11, trim=graphite)
            for i in range(-3, 4):
                plate((i * 0.099, 0.985, 0.039), (0.028, 0.047, 0.68), brass, 0.005, 0.009)
            for s in (-1, 1):
                for f in (-1, 1):
                    x, y = s * 0.846, f * 0.619
                    cyl((x, y, 0.066), 0.328, 1.264, ivory, 2, 0.013, 8)
                    for z in (-0.507, -0.262, 0.351, 0.647):
                        sleeve((x, y, z), 0.263, 0.364, 0.077, brass, 2, 8, 0.004)
                    for j in range(8):
                        t = j * tau / 8 + pi / 8
                        plate(
                            (x + 0.307 * cos(t), y + 0.307 * sin(t), 0.779),
                            (0.124, 0.159, 0.221),
                            paint,
                            0.008,
                            0.021,
                            0,
                            rot=(0, 0, t),
                        )
                        plate(
                            (x + 0.312 * cos(t), y + 0.312 * sin(t), 0.06),
                            (0.034, 0.049, 0.411),
                            glow,
                            0.003,
                            0.011,
                            0,
                            rot=(0, 0, t),
                        )
                k.dial((s * 0.827, 0.945, 0.026), 0.165, 1, 1, True, 6, brass)
                k.fins((s * 0.677, -0.399, 0.611), 0.498, 0.426, -0.236, 0.066, 5, 0, s, trim)
            self.apron(0.996, -0.428, 0.488)

    def shrine(self):
        tag = self.id
        if tag == "pagoda_frame":
            # Each deck has eaves with turned-up tips and recessed windows.
            plate((0, 0, 0), (1.184, 1.023, 1.213), black, 0.02, 0.143, 2)
            for i in range(3):
                z = -0.368 + 0.423 * i
                r = 0.794 - 0.064 * i
                plate((0, 0, z), (1.674 * r, 1.507 * r, 0.241), paint, 0.011, 0.069, 2)
                for j in range(-3, 4):
                    plate(
                        (j * r * 0.197, 0.769 * r, z), (0.073, 0.041, 0.163), glow if j % 2 else trim, 0.005, 0.017
                    )
                beam = [
                    (-1.113, 0.095),
                    (-0.932, -0.048),
                    (0.932, -0.048),
                    (1.113, 0.095),
                    (0.931, 0.045),
                    (0.66, 0.125),
                    (-0.66, 0.125),
                    (-0.931, 0.045),
                ]
                prism((0, 0, z + 0.126), [(x * r, y) for x, y in beam], 1.958 * r, ivory, 0.011)
                for s in (-1, 1):
                    plate((0, s * 0.98 * r, z + 0.111), (r * 1.91, 0.043, 0.039), trim, 0.004, 0.01)
                    for f in (-1, 1):
                        k.flare(
                            (s * r * 1.155, f * r * 1.061, z + 0.359),
                            (s * r * 0.97, f * r * 0.897, z + 0.17),
                            0.054,
                            brass,
                        )
            for s in (-1, 1):
                k.ram((s * 0.709, 0.473, -0.489), (s * 0.655, 0.384, 0.418), 0.042, trim)
            plate((0, 0.697, -0.039), (0.451, 0.192, 1.112), black, 0.013, 0.071)
            k.dial((0, 0.797, 0.039), 0.168, 1, 1, True, 8)
            self.apron(0.797, -0.394, 0.436)
        elif tag == "reliquary_frame":
            self.cradle()
            plate((0, -0.037, 0), (0.854, 0.57, 0.764), black, 0.012, 0.111)
            for s in (-1, 1):
                k.ram((s * 0.381, 0.316, -0.362), (s * 0.381, 0.314, 0.36), 0.072, trim)
                arc(
                    (0, 0.337, 0),
                    0.293,
                    0.37,
                    0 if s == 1 else pi * 0.5,
                    pi * 0.5 if s == 1 else pi,
                    0.087,
                    paint,
                    1,
                    15,
                    0.005,
                )
                for j in range(3):
                    k.flare(
                        (s * (0.45 + 0.047 * j), -0.21, 0.483 + 0.11 * j),
                        (s * (0.281 + 0.071 * j), -0.138, 0.11),
                        0.073,
                        trim,
                    )
                for j in range(3):
                    hose(
                        [
                            (s * 0.439, 0.224, 0.25 - j * 0.09),
                            (s * 0.516, 0.278, 0.082 - j * 0.133),
                            (s * 0.405, 0.306, -0.248),
                        ],
                        0.012,
                        brass,
                    )
            k.dial((0, 0.301, 0.018), 0.23, 1, 1, True, 9, trim)
            for j in range(8):
                a0 = tau * j / 8
                k.flare(
                    (0.298 * cos(a0), 0.44, 0.298 * sin(a0)),
                    (0.163 * cos(a0), 0.444, 0.163 * sin(a0)),
                    0.041,
                    paint,
                    4,
                )
        else:
            # The Iron Choir has independent organ pipes and a radial grille.
            plate((0, -0.224, -0.054), (1.964, 1.328, 1.627), ivory, 0.029, 0.195, 2)
            plate((0, 0.379, -0.031), (1.218, 1.069, 1.579), black, 0.018, 0.194)
            for s in (-1, 1):
                for i in range(4):
                    x = s * (0.568 + i * 0.155)
                    z = 0.723 + 0.24 * sin(i * 1.56) + 0.112 * i
                    cyl((x, 0.65, (z - 0.585) * 0.5), 0.093, z + 0.585, trim, 2, 0.003, 16)
                    sleeve((x, 0.65, z), 0.069, 0.106, 0.147, graphite, 2, 16, 0.002)
                    cyl((x, 0.65, z + 0.016), 0.067, 0.011, glow, 2, 0, 16)
                    k.flare((x, 0.615, z + 0.312), (x, 0.63, z + 0.069), 0.097, paint, 6)
                    for h in (-0.405, 0.141, 0.515):
                        sleeve((x, 0.65, h), 0.076, 0.107, 0.053, brass, 2, 16, 0.003)
                for j in range(3):
                    x = s * (0.608 + j * 0.172)
                    plate((x, -0.393, 0.689), (0.161, 0.534, 0.581), paint, 0.011, 0.067, 0)
                    k.flare((x, -0.393, 0.953 + j * 0.109), (x, -0.394, 0.879), 0.113, trim)
                plate((s * 0.716, 0.667, -0.566), (0.724, 0.541, 0.304), paint, 0.018, 0.09)
                k.vent((s * 0.717, 0.946, -0.556), 0.534, 0.173, 4, hot=True)
            for r, m in [(0.484, brass), (0.438, trim), (0.351, paint), (0.151, glow)]:
                ring((0, 0.927, 0.014), r, 0.021, m, 1, 36)
            for j in range(12):
                t = j * tau / 12
                k.flare(
                    (0.39 * cos(t), 0.946, 0.39 * sin(t)), (0.166 * cos(t), 0.943, 0.166 * sin(t)), 0.055, trim, 4
                )
                cyl((0.405 * cos(t), 0.953, 0.405 * sin(t)), 0.026, 0.028, glow, 1, 0, 8)
            self.apron(0.931, -0.656, 0.017)

    def lockbox(self):
        # Revolving lock teeth frame the Aegis. The Monolith is a genuinely
        # open torso with segments held apart by the magnetic spine.
        if self.id == "wardens_aegis":
            plate((0, -0.088, 0.017), (2.365, 1.703, 1.612), ivory, 0.033, 0.276, 2)
            plate((0, 0.673, 0.043), (2.108, 0.421, 1.385), black, 0.021, 0.151)
            for radius, y, mat in [
                (0.687, 0.848, paint),
                (0.606, 0.908, trim),
                (0.536, 0.959, graphite),
                (0.414, 0.976, accent),
                (0.334, 0.992, ivory),
            ]:
                cyl((0, y, 0.054), radius, 0.081, mat, 1, 0.007, 24)
            for j in range(12):
                t = j * pi / 6
                pos = (0.558 * cos(t), 0.992, 0.054 + 0.558 * sin(t))
                plate(pos, (0.239, 0.117, 0.136), trim if j % 3 else paint, 0.008, 0.029, rot=(0, -t, 0))
                bolt(pos[0], 1.054, pos[2], r=0.027)
                plate(
                    (0.417 * cos(t), 1.004, 0.054 + 0.417 * sin(t)),
                    (0.098, 0.075, 0.051),
                    glow,
                    0.003,
                    0.011,
                    rot=(0, -t, 0),
                )
            ring((0, 1.036, 0.054), 0.307, 0.033, brass, 1, 32)
            for j in range(3):
                t = j * tau / 3
                strut((0, 1.056, 0.054), (0.305 * cos(t), 1.068, 0.054 + 0.305 * sin(t)), 0.035, trim)
            plate((0, 0.845, -0.663), (0.981, 0.396, 0.297), graphite, 0.016, 0.079)
            self.apron(1.064, -0.64, 0.054)
            for s in (-1, 1):
                for i in (-1, 0, 1):
                    plate(
                        (s * 0.954, 0.765, i * 0.419),
                        (0.397, 0.429, 0.392),
                        paint if not i else ivory,
                        0.014,
                        0.073,
                    )
                    k.dial((s * 0.963, 0.973, i * 0.419), 0.141, 1, 1, not i, 6, graphite)
                k.vent((s * 0.817, -0.93, 0.051), 0.616, 0.798, 11, 1, -1, hot=True)
                for i in range(3):
                    cyl((s * 1.138, -0.456 + 0.319 * i, 0.396), 0.117, 0.942, graphite, 2, 0.006, 16)
                    k.dial((s * 1.138, -0.456 + 0.319 * i, 0.865), 0.115, 2, 1, True, 4)
        else:
            plate((0, -0.176, 0.662), (2.367, 1.536, 0.319), ivory, 0.018, 0.236, 2)
            plate((0, -0.083, -0.647), (2.288, 1.577, 0.291), black, 0.021, 0.211, 2)
            for s in (-1, 1):
                # Tapered outer pylons with an inner glowing fault in three pieces.
                outline = [
                    (0.493, -0.687),
                    (0.956, -0.716),
                    (1.236, -0.473),
                    (1.226, 0.561),
                    (0.944, 0.886),
                    (0.641, 0.764),
                    (0.548, 0.372),
                ]
                prism((0, -0.062, 0), [(s * x, z) for x, z in outline], 1.436, ivory, 0.022)
                for i in (-1, 0, 1):
                    z = 0.435 * i
                    plate(
                        (s * 0.886, 0.729, z), (0.662, 0.288, 0.416), black, 0.016, 0.063, 1, rot=(0, -s * 0.07, 0)
                    )
                    plate(
                        (s * 0.758, 0.874, z), (0.092, 0.057, 0.397), glow, 0.003, 0.035, 1, rot=(0, -s * 0.154, 0)
                    )
                    plate((s * 1.003, 0.877, z), (0.261, 0.064, 0.378), paint, 0.009, 0.056)
                    bolt(s * 1.057, 0.918, z - 0.021, r=0.026)
                strut((s * 0.524, 0.227, -0.577), (s * 0.553, 0.118, 0.629), 0.051, brass)
                for j in range(3):
                    x = s * (0.638 + j * 0.226)
                    k.flare((x, -0.214, 0.967 + 0.126 * j), (x, -0.183, 0.614), 0.127, trim, 4)
                    k.vent((x, -0.82, 0.093), 0.159, 0.785, 12, 1, -1, trim=accent, hot=True)
            # Faceted load in the centre of an otherwise empty aperture.
            for s in (-1, 1):
                k.flare((0, 0.346, s * 0.431), (0, 0.346, 0), 0.204, glow, 6)
                arc(
                    (0, 0.33, 0),
                    0.353,
                    0.412,
                    0.158 + 0.5 * pi * (1 - s),
                    pi - 0.158 + 0.5 * pi * (1 - s),
                    0.183,
                    trim,
                    1,
                    19,
                    0.004,
                )
            plate((0, 0.518, 0.64), (1.537, 0.603, 0.342), black, 0.017, 0.064)
            plate((0, 0.52, -0.603), (1.62, 0.643, 0.293), ivory, 0.016, 0.074)
            self.apron(0.838, -0.638, 0.646)

    def companion(self):
        tag = self.id
        a, b, c = self.a, self.b, self.c
        plate((0, -0.024, 0), (1.834 * a, 1.619 * b, 1.599 * c), black, 0.017, 0.169, 2)
        plate((0, 0.013, 0.612 * c), (1.914 * a, 1.716 * b, 0.166), ivory, 0.014, 0.12, 2)
        if tag == "comp_shell_hound":
            # Canine silhouette with long jaw plates and two pointed aerials.
            for s in (-1, 1):
                x = s * 0.346
                prism(
                    (x, 0, 0),
                    [(-0.531, 0.142), (0.377, 0.314), (0.743, -0.047), (0.616, -0.182), (-0.315, -0.204)],
                    0.217,
                    ivory,
                    0.011,
                    0,
                )
                k.flare((s * 0.442, -0.336, 0.689), (s * 0.342, -0.077, 0.216), 0.104, trim)
                k.ram((x, -0.37, -0.293), (x, 0.632, -0.201), 0.037, paint)
                for j in range(4):
                    k.flare((x, 0.204 + j * 0.11, -0.371), (x, 0.219 + j * 0.113, -0.119), 0.049, accent)
        elif tag == "comp_shell_bulwark":
            for s in (-1, 1):
                plate((s * 0.431, 0.283, 0.015), (0.414, 0.446, 0.728), ivory, 0.014, 0.096)
                for i in (-1, 0, 1):
                    plate((s * 0.431, 0.509, i * 0.164), (0.368, 0.087, 0.11), paint, 0.007, 0.026)
                    bolt(s * 0.492, 0.556, i * 0.164, r=0.016)
                k.vent((s * 0.431, -0.485, -0.009), 0.306, 0.317, 6, 1, -1)
        elif tag == "comp_shell_tinker":
            for s in (-1, 1):
                plate((s * 0.343, 0.207, 0.039), (0.211, 0.365, 0.584), paint, 0.013, 0.043)
                k.dial((s * 0.329, 0.385, 0.091), 0.099, 1, 1, True, 4)
                k.ram((s * 0.421, -0.204, 0.035), (s * 0.448, -0.204, 0.571), 0.039, black)
                cyl((s * 0.448, -0.204, 0.594), 0.032, 0.039, glow, 2, 0, 12)
                hose(
                    [(s * 0.456, -0.224, 0.139), (s * 0.528, -0.21, 0.276), (s * 0.409, 0.176, 0.318)],
                    0.021,
                    copper,
                )
        else:
            for s in (-1, 1):
                arc(
                    (0, 0, 0),
                    0.334,
                    0.43,
                    0.183 + (1 - s) * pi / 4,
                    pi * 0.5 - 0.066 + (1 - s) * pi / 4,
                    0.783,
                    paint,
                    1,
                    11,
                    0.005,
                )
                for i in (-1, 0, 1):
                    plate(
                        (s * 0.373, 0.306 * i, 0.149),
                        (0.183, 0.223, 0.207),
                        ivory,
                        0.009,
                        0.047,
                        0,
                        rot=(0, s * 0.393, 0),
                    )
                k.ram((s * 0.331, 0.309, -0.194), (s * 0.208, 0.491, 0.211), 0.041, accent)
        plate((0, b * 0.828, 0), (0.475, b * 0.341, c * 1.53), black, 0.009, 0.051)
        self.apron(b * 0.989, -0.474 * c, 0.324 * c)


def build(p):
    h = Hull(p)
    h.fittings()
    if h.id == "brawler_hull":
        h.brawler()
    elif h.id in ("junk_frame", "scrapper_cage", "gantry_frame", "tinker_crate"):
        h.scrap()
    elif h.id in ("ore_drum", "kiln_hull"):
        h.barrel()
    elif h.id in ("stilt_rig", "relay_frame", "conductor_frame", "ribcage_hull"):
        h.spine()
    elif h.id in ("wasp_frame", "razorback_wedge", "hornet_hull", "vanguard_shell"):
        h.tapered()
    elif h.id in ("turtle_dome", "slag_bulwark", "thornback"):
        h.shell()
    elif h.id in ("bunker_crate", "siege_body", "nightglass_hull", "bastion_hull"):
        h.armor()
    elif h.id in ("pagoda_frame", "reliquary_frame", "iron_choir"):
        h.shrine()
    elif h.id in ("hollow_monolith", "wardens_aegis"):
        h.lockbox()
    elif p.get("companion_only"):
        h.companion()
    else:
        raise ValueError(h.id)
