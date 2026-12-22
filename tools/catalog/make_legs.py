"""Undercarriages. All rigid parts are authored in the corresponding joint's space."""

from math import atan2, cos, pi, sin, tau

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
    strut,
    trim,
)

SIDES = ((-1, "L"), (1, "R"))


def deck(z):
    """Only the crossmember and its shield stretch on a wider chassis."""
    mount(joint("Crossmember"))
    plate((0, 0, z - 0.096), (0.891, 0.555, 0.17), black, 0.014, 0.086, 2)
    plate((0, 0, z - 0.021), (0.84, 0.603, 0.079), accent, 0.008, 0.064, 2)
    plate((0, 0.276, z - 0.115), (0.53, 0.067, 0.126), ivory, 0.009, 0.033)
    k.vent((0, 0.307, z - 0.114), 0.343, 0.085, 3, trim=graphite, hot=True)
    for s in (-1, 1):
        bolt(s * 0.223, 0.312, z - 0.111, r=0.014)
    plate((0, -0.28, z - 0.093), (0.591, 0.069, 0.127), paint, 0.008, 0.022)
    k.hazard((0, -0.317, z - 0.094), 0.303, 0.061, 6, 1, -1)
    mount()


def shoe(tag, breadth, toe):
    """Articulated ankle with a multi-pad sole. Local ground is at -.115 m."""
    b = breadth
    plate((0, 0.058, -0.044), (b, 0.502, 0.091), graphite, 0.009, 0.068, 2)
    plate((0, 0.062, -0.007), (b * 0.82, 0.414, 0.105), paint, 0.011, 0.056, 2)
    cyl((0, 0, 0.012), 0.084, b * 0.91, rubber, 0, 0.003, 16)
    for s in (-1, 1):
        cyl((s * b * 0.46, 0, 0.012), 0.061, 0.022, accent, 0, 0.002, 16)
        bolt(s * (b * 0.46 + 0.013), 0, 0.012, 0, s, 0.027)
    for i in range(5):
        plate((0, -0.138 + i * 0.094, -0.092), (b * 0.916, 0.071, 0.046), rubber, 0.003, 0.015, 2)
    if tag == "pogo_struts":
        cyl((0, 0, -0.06), 0.251, 0.064, rubber, 2, 0.004, 28)
        ring((0, 0, -0.045), 0.24, 0.019, brass, 2, 24)
    elif tag == "slag_walkers":
        plate((0, 0.285, 0.012), (0.505, 0.281, 0.177), black, 0.012, 0.042, 2)
        for i in range(-2, 3):
            plate((i * 0.09, 0.335, 0.032), (0.081, 0.23, 0.21), copper, 0.007, 0.023, 0)
            plate((i * 0.09, 0.45, 0.023), (0.055, 0.006, 0.101), glow, 0, 0.008)
    elif tag in ("lynx_runners", "prowler_stilts", "comp_hound_legs"):
        count = 3 if tag != "prowler_stilts" else 2
        for i in range(count):
            x = (i - (count - 1) * 0.5) * 0.118
            plate((x, 0.245, -0.019), (0.101, 0.233, 0.126), ivory, 0.009, 0.028, 0)
            k.flare((x, 0.478 - 0.35 * abs(x), -0.104), (x, 0.32, -0.016), 0.055)
    elif tag == "strider_legs":
        for s in (-1, 1):
            plate((s * b * 0.247, 0.296, -0.029), (b * 0.405, 0.285, 0.141), ivory, 0.008, 0.029, 0)
            plate((s * b * 0.247, 0.437, -0.011), (b * 0.27, 0.018, 0.027), glow, 0.002, 0.006)
        k.ram((0, -0.055, 0.045), (0, -0.299, -0.054), 0.043, black)
    else:
        profile = [(0.154, -0.074), (0.194, 0.074), (0.317, 0.074), (0.431, 0.012), (0.425, -0.085)]
        prism((0, 0, 0), profile, b * 0.933, ivory, 0.012, 0)
        plate((0, 0.391, -0.081), (b * 0.927, 0.095, 0.066), rubber, 0.005, 0.021, 2)
        for i in range(-1, 2):
            plate((i * b * 0.208, 0.422, -0.017), (0.048, 0.026, 0.039), accent, 0.003, 0.006)
        k.hazard((0, 0.246, 0.076), b * 0.62, 0.048, 5, 2)
    if toe:
        plate((0, -0.171, -0.031), (b * 0.75, 0.101, 0.117), accent, 0.006, 0.024, 2)


def biped(p):
    tag = p["id"]
    # lateral spacing, thrust line at knee, ankle width, piston diameter
    x, lead, b, r = {
        "walker_legs": (0.36, 0.128, 0.427, 0.052),
        "pogo_struts": (0.38, 0.018, 0.263, 0.067),
        "slag_walkers": (0.395, 0.144, 0.527, 0.069),
        "lynx_runners": (0.343, -0.166, 0.345, 0.041),
        "strider_legs": (0.365, 0.136, 0.355, 0.047),
        "prowler_stilts": (0.40, -0.121, 0.286, 0.034),
        "comp_skitter_legs": (0.305, 0.13, 0.301, 0.044),
        "comp_hound_legs": (0.335, -0.149, 0.31, 0.05),
    }[tag]
    deck(1.1)
    for s, code in SIDES:
        hip = joint("Hip" + code, (x * s, 0, 1.05))
        mount(hip)
        cyl((0, 0, 0), 0.127, 0.32, graphite, 0, 0.002, 20)
        k.dial((s * 0.15, 0, 0), 0.119, 0, s, False, 4)
        a = atan2(lead, 0.515)
        # Parallel rods in a cast yoke. The moving joint fits under the
        # side armour with clearance for the crouch and stagger poses.
        if tag == "pogo_struts":
            cyl((0, 0.012, -0.256), 0.098, 0.53, accent, 2, 0.004, 16)
            k.spring((0, 0.013, -0.452), (0, 0.013, -0.084), 0.136, 0.021, 7, paint)
            for z in (-0.444, -0.115):
                sleeve((0, 0.012, z), 0.099, 0.164, 0.047, graphite, 2, 20, 0.003)
        elif tag in ("lynx_runners", "prowler_stilts", "comp_hound_legs"):
            for e in (-1, 1):
                k.ram((e * 0.089, 0, 0), (e * 0.098, lead, -0.515), r, black if e == s else paint)
            profile = [
                (-0.101, 0.043),
                (0.112, 0.018),
                (0.069, -0.146),
                (lead + 0.095, -0.437),
                (lead, -0.507),
                (lead - 0.05, -0.343),
            ]
            prism((0, 0, 0), profile, 0.148, ivory, 0.009, 0)
            k.fins((s * 0.138, -0.057, -0.268), 0.189, 0.186, -0.176, 0.024, 3, 0, s, trim)
            if tag == "prowler_stilts":
                k.flare((s * 0.214, -0.39, 0.04), (s * 0.14, -0.087, -0.277), 0.062, trim)
                k.ram((s * 0.171, -0.012, -0.16), (s * 0.19, -0.274, -0.45), 0.028, paint)
        else:
            depth = 0.36 if tag == "slag_walkers" else 0.275
            plate((0, 0.5 * lead, -0.262), (b * 0.686, depth, 0.47), black, 0.015, 0.059, 0, rot=(a, 0, 0))
            plate(
                (0, 0.5 * lead + 0.079, -0.214),
                (b * 0.78, depth * 0.82, 0.318),
                ivory,
                0.013,
                0.053,
                0,
                rot=(a, 0, 0),
            )
            for e in (-1, 1):
                k.ram((e * b * 0.29, -0.092, -0.066), (e * b * 0.29, lead - 0.11, -0.493), r, paint)
                bolt(e * b * 0.235, 0.262, -0.269, r=0.011)
            if tag == "slag_walkers":
                for i in range(4):
                    plate((0, 0.231 + i * 0.018, -0.107 - i * 0.065), (0.371, 0.087, 0.055), copper, 0.006, 0.015)
            else:
                k.marker(
                    (s * b * 0.394, 0.106, -0.216), "HW / 02" if tag == "walker_legs" else "RUN / 3", 0.171, 0, s
                )
                plate((0, 0.228, -0.229), (b * 0.425, 0.062, 0.12), paint, 0.006, 0.023, rot=(a, 0, 0))
                plate((0, 0.263, -0.218), (0.105, 0.008, 0.024), glow, 0.002, 0.004)
        knee = joint("Knee" + code, (0, lead, -0.515), hip)
        mount(knee)
        cyl((0, 0, 0), 0.113, b * 0.86, graphite, 0, 0.004, 20)
        k.dial((s * b * 0.43, 0, 0), min(0.135, b * 0.346), 0, s, tag in ("strider_legs", "prowler_stilts"), 5)
        k.ram((0, 0, 0), (0, -lead, -0.42), r * 1.44, black)
        if tag == "pogo_struts":
            k.spring((0, 0, -0.35), (0, 0, -0.061), 0.108, 0.014, 5, brass)
            plate((0, 0.108, -0.025), (0.151, 0.08, 0.184), paint, 0.006, 0.031)
        elif tag == "slag_walkers":
            plate((0, 0.031, -0.26), (0.437, 0.322, 0.377), ivory, 0.013, 0.052)
            k.vent((0, 0.191, -0.261), 0.34, 0.25, 6, hot=True)
            k.hazard((s * 0.223, 0.045, -0.266), 0.196, 0.099, 4, 0, s)
        elif tag == "prowler_stilts":
            for e in (-1, 1):
                strut((e * 0.09, 0.024, -0.024), (e * 0.048, -lead, -0.4), 0.024, trim)
                k.flare((e * 0.179, -0.2, -0.04), (e * 0.092, 0.016, -0.179), 0.047, paint)
        elif tag == "strider_legs":
            for e in (-1, 1):
                k.ram((e * 0.104, 0.015, -0.05), (e * 0.107, -lead, -0.41), 0.031, ivory)
            k.spring((0, -0.194, -0.34), (0, -0.11, -0.021), 0.067, 0.013)
            prism(
                (0, 0.131, 0),
                [(-0.135, 0.086), (0.135, 0.086), (0.179, -0.005), (0, -0.242), (-0.179, -0.005)],
                0.087,
                paint,
                0.008,
            )
            plate((0, 0.177, -0.002), (0.197, 0.009, 0.037), glow, 0.002, 0.008)
        elif lead < 0:
            blade = [
                (0, 0.096),
                (0.089, 0.048),
                (-lead + 0.076, -0.404),
                (-lead - 0.007, -0.421),
                (-0.021, -0.199),
            ]
            prism((0, 0, 0), blade, b * 0.483, paint, 0.009, 0)
            k.spring((s * 0.063, 0.066, -0.318), (s * 0.068, -0.062, -0.101), 0.051, 0.012, 5, trim)
        else:
            shield = [
                (0.083, 0.127),
                (0.176, 0.079),
                (0.144, -0.118),
                (-lead + 0.137, -0.32),
                (-lead + 0.039, -0.351),
                (-0.022, -0.077),
            ]
            prism((0, 0, 0), shield, b * 0.762, ivory, 0.014, 0)
            plate((0, 0.149, 0.021), (b * 0.812, 0.064, 0.122), paint, 0.006, 0.025)
            plate((0, 0.185, 0.032), (b * 0.485, 0.015, 0.034), rubber, 0.003, 0.007)
            plate((0, 0.196, 0.032), (b * 0.372, 0.007, 0.018), glow, 0.001)
            for e in (-1, 1):
                k.ram((e * b * 0.242, -0.069, -0.011), (e * b * 0.236, -lead - 0.092, -0.38), r * 0.62, graphite)
                bolt(e * b * 0.335, 0.183, 0.025, r=0.013)
            hose(
                [
                    (s * 0.108, 0.006, -0.08),
                    (s * 0.145, -0.12, -0.166),
                    (s * 0.087, -lead - 0.114, -0.221),
                    (s * 0.068, -lead - 0.051, -0.371),
                ],
                0.014,
                red,
            )
        foot = joint("Foot" + code, (0, -lead, -0.42), knee)
        mount(foot)
        shoe(tag, b, lead > 0)
        mount()


def tire(r, width, tag, variant=0):
    """A complete round tyre. The linked copies inherit just one baked mesh set."""
    b = width * 0.5
    razor = tag == "razorrim_wheels"
    smooth = tag in ("skate_casters", "gyro_monowheel", "comp_hover_wheels")
    wall = r * (0.70 if smooth or razor else 0.57)
    outer = r * (0.94 if not smooth else 0.99)
    lathe(
        (0, 0, 0),
        [
            (wall, -b * 0.84),
            (r * 0.79, -b),
            (outer * 0.96, -b * 0.83),
            (outer, -b * 0.56),
            (outer, b * 0.56),
            (outer * 0.96, b * 0.83),
            (r * 0.79, b),
            (wall, b * 0.84),
        ],
        rubber,
        0,
        28,
    )
    if smooth:
        for s in (-1, 1):
            ring((s * b * 0.39, 0, 0), r * 0.976, r * 0.021, graphite, 0, 24)
    else:
        teeth = 13 if tag == "junk_wheels" else 18
        for i in range(teeth):
            a = tau * i / teeth
            plate(
                (0, -0.946 * r * sin(a), 0.946 * r * cos(a)),
                (width * 0.94, r * 0.205, r * 0.113),
                rubber,
                0,
                0.015,
                2,
                rot=(a, 0, (-1) ** i * 0.23),
            )
    for s in (-1, 1):
        sleeve((s * 0.829 * b, 0, 0), wall * 0.74, wall * 1.06, 0.292 * b, accent, 0, 24, 0)
    cyl((0, 0, 0), wall * 0.83, b * 1.65, graphite, 0, 0, 24)
    rim = glow if smooth or razor else paint
    ring((b * 0.94, 0, 0), wall * 0.91, r * 0.041, rim, 0, 24)
    n = 5 if razor else (4 + variant if tag == "cartwheel_bogies" else 6)
    for i in range(n):
        a = tau * i / n
        plate(
            (b * 0.896, wall * 0.462 * cos(a), wall * 0.462 * sin(a)),
            (0.036, wall * 0.747, r * 0.118),
            trim if variant != 1 else copper,
            0,
            rot=(a + 0.16, 0, 0),
        )
        cyl((b * 1.04, wall * 0.669 * cos(a), wall * 0.669 * sin(a)), r * 0.06, 0.014, brass, 0, 0, 6)
    k.dial((b * 1.035, 0, 0), r * 0.305, 0, 1, smooth, 0, paint if variant == 0 else graphite)
    if razor:
        for i in range(14):
            a = tau * i / 14
            p = [
                (r * l * cos(a + t), r * l * sin(a + t))
                for l, t in [(0.65, 0), (0.679, 0.386), (0.906, 0.35), (0.94, 0.16), (0.755, 0.18)]
            ]
            prism((b * 1.24, 0, 0), p, 0.021, trim, 0.002, 0)
        sleeve((b * 1.25, 0, 0), 0.54 * r, 0.711 * r, 0.036, black, 0, 32, 0.003)
        ring((b * 1.39, 0, 0), 0.576 * r, 0.009, glow, 0, 28)
    if tag == "gyro_monowheel":
        k.dial((-b * 0.982, 0, 0), r * 0.527, 0, -1, True, 8)
        sleeve((-b * 0.924, 0, 0), r * 0.51, r * 0.67, 0.081, paint, 0, 32)
        for i in range(17):
            a = tau * i / 17
            plate(
                (0, -0.993 * r * sin(a), 0.993 * r * cos(a)),
                (width * 0.36, 0.021, 0.009),
                accent,
                0,
                rot=(a, 0, 0),
            )


def wheels(p):
    tag = p["id"]
    deck(0.60)
    if tag == "gyro_monowheel":
        # The gyro sits in the belly, rotating between two ring stators.
        axle = joint("AxleCentre", (0, 0, 0.368))
        mount(axle)
        mount(joint("Tyre368Centre", parent=axle))
        tire(0.368, 0.348, tag)
        mount()
        for s in (-1, 1):
            arc((s * 0.292, 0, 0.365), 0.24, 0.328, -0.511, pi + 0.511, 0.078, black, 0, 25, 0.004)
            arc((s * 0.334, 0, 0.365), 0.254, 0.276, -0.447, pi + 0.447, 0.016, glow, 0, 25, 0)
            k.ram((s * 0.305, 0.222, 0.194), (s * 0.392, -0.039, 0.538), 0.047, paint)
            k.ram((s * 0.305, -0.222, 0.194), (s * 0.392, 0.039, 0.538), 0.047, ivory)
            k.dial((s * 0.376, 0, 0.362), 0.186, 0, s, True, 6)
        return
    count, r, x, span, width = {
        "junk_wheels": (2, 0.248, 0.58, 0.345, 0.186),
        "cartwheel_bogies": (3, 0.205, 0.613, 0.442, 0.212),
        "skate_casters": (4, 0.137, 0.513, 0.442, 0.109),
        "razorrim_wheels": (2, 0.307, 0.622, 0.379, 0.217),
        "comp_hover_wheels": (2, 0.208, 0.594, 0.338, 0.188),
    }[tag]
    for s, code in SIDES:
        plate((s * (x - 0.181), 0, 0.358), (0.189, span * 2 + 0.164, 0.188), black, 0.011, 0.041, 0)
        if tag == "skate_casters":
            plate((s * x, 0, 0.335), (0.176, 1.155, 0.145), ivory, 0.012, 0.054, 0)
            k.marker((s * (x + 0.091), 0, 0.335), "SK / 8", 0.239, 0, s)
            for y in (-0.375, 0.375):
                k.ram((s * x, y, 0.264), (s * 0.36, y * 0.55, 0.552), 0.037, paint)
        elif tag == "junk_wheels":
            for i in range(3):
                arc(
                    (s * (x - 0.119), 0, 0.751),
                    0.367 + i * 0.021,
                    0.385 + i * 0.021,
                    pi + 1,
                    2 * pi - 1,
                    0.156,
                    graphite,
                    0,
                    9,
                    0.002,
                )
            plate((s * (x - 0.056), 0, 0.43), (0.112, 0.375, 0.093), ivory, 0.006, 0.027, 0)
            k.hazard((s * (x + 0.002), 0, 0.431), 0.304, 0.066, 6, 0, s)
            for f in (-1, 1):
                bolt(s * x, f * 0.164, 0.431, 0, s, 0.009)
        elif tag == "comp_hover_wheels":
            plate((s * x, 0, 0.459), (0.216, 0.983, 0.157), paint, 0.011, 0.057, 0)
            k.vent((s * (x + 0.11), 0, 0.463), 0.666, 0.1, 3, 0, s, hot=True)
        else:
            k.ram((s * (x - 0.217), 0.31, 0.494), (s * (x - 0.173), -0.246, 0.252), 0.035, accent)
    # Every carrier pivots at its axle. Front and rear steer independently.
    first = None
    for i in range(count):
        y = span * (1 - 2 * i / (count - 1))
        code = "R" + str(i)
        if i > 0 and tag != "cartwheel_bogies":
            k.replicate(first, "R0", code, (x, y, r))
            k.replicate(first, "R0", "L" + str(i), (-x, y, r), pi)
            continue
        axle = joint("Axle" + code, (x, y, r))
        if i == 0:
            first = axle
        mount(axle)
        cyl((-0.141, 0, 0), r * 0.233, 0.224, accent, 0, 0.002, 14)
        k.ram((-0.176, 0, 0), (-0.212, 0.018, 0.525 - r), r * 0.124, graphite)
        if tag in ("cartwheel_bogies", "razorrim_wheels"):
            arc(
                (0, 0, 0), r + 0.013, r + 0.043, 0.765, pi - 0.765, width * 1.12, ivory if i != 1 else paint, 0, 11
            )
            arc(
                (width * 0.55, 0, 0),
                r + 0.028,
                r + 0.062,
                0.964,
                pi - 0.964,
                0.017,
                paint if i != 1 else graphite,
                0,
                7,
                0.001,
            )
            for t in (0.982, pi - 0.982):
                bolt(width * 0.597, (r + 0.048) * cos(t), (r + 0.048) * sin(t), 0, 1, 0.009)
        if tag == "junk_wheels":
            k.spring((-0.143, 0.044, 0.048), (-0.143, 0.044, 0.235), 0.043, 0.009, 4, copper)
        mount(joint("Tyre%03d%s" % (round(r * 1000), code), parent=axle))
        tire(r, width, tag, i)
        mount()
        k.replicate(axle, code, "L" + str(i), (-x, y, r), pi)


def shoe_pose(dist, run, r):
    """Clockwise belt in the YZ plane, starting above the rear sprocket."""
    if dist < 2 * run:
        return dist - run, r, 0.0
    dist -= 2 * run
    if dist < pi * r:
        t = dist / r
        return run + r * sin(t), r * cos(t), -t
    dist -= pi * r
    if dist < 2 * run:
        return run - dist, -r, -pi
    t = pi + (dist - 2 * run) / r
    return -run + r * sin(t), r * cos(t), -t


def treads(p):
    tag = p["id"]
    run, r, width, pads = {
        "mudcrawler_treads": (0.426, 0.212, 0.265, 26),
        "heavy_treads": (0.461, 0.241, 0.337, 28),
        "smelter_treads": (0.409, 0.225, 0.326, 26),
        "bulldozer_tracks": (0.522, 0.253, 0.39, 30),
        "comp_mini_treads": (0.328, 0.183, 0.224, 22),
    }[tag]
    deck(0.70)
    x = 0.509 + width * 0.32
    h = r + 0.029
    for s, code in SIDES:
        bogie = joint("Bogie" + code, (s * x, 0, h))
        mount(bogie)
        # Backing rubber bridges the gaps between individual steel shoes.
        plate((0, 0, 0), (width * 0.881, 2 * run, 2 * r - 0.047), rubber, 0.01, 0.036, 0)
        for e in (-1, 1):
            cyl((0, e * run, 0), r - 0.022, width * 0.895, rubber, 0, 0.003, 24)
            strut((s * -0.13, e * run * 0.765, 0), (-s * 0.332, e * 0.238, 0.58 - h), 0.07, graphite)
        surface = s * (width * 0.439)
        plate((surface, 0, 0.017), (0.032, run * 2 + 0.151, r * 1.316), black, 0.008, 0.069, 0)
        # A single small surface is linked around each belt. Its position
        # and rotation are driven by the very same path in RobotAnim.
        total = 4 * run + tau * r
        spacing = total / pads
        shoe = joint("Shoe" + code + "00", (0, -run, r), bogie)
        mount(shoe)
        plate((0, 0, 0), (width, spacing * 0.876, 0.052), graphite, 0.003, 0.017, 2)
        plate((0, 0, 0.025), (width * 0.874, spacing * 0.296, 0.009), accent, 0, 0.004, 2)
        cyl((0, -spacing * 0.410, -0.006), 0.013, width * 1.026, accent, 0, 0, 8)
        if tag in ("smelter_treads", "bulldozer_tracks"):
            plate(
                (s * width * 0.385, 0.01, 0.022),
                (width * 0.187, 0.033, 0.014),
                copper if tag == "smelter_treads" else trim,
                0,
            )
        for i in range(1, pads):
            y, z, ang = shoe_pose(i * spacing, run, r)
            k.replicate(shoe, code + "00", code + f"{i:02d}", (0, y, z), (ang, 0, 0))
        mount(bogie)
        for i in range(4):
            y = (i / 1.5 - 1) * run
            wheel_r = r * (0.711 if i in (0, 3) else 0.481)
            z = 0 if i in (0, 3) else -r * 0.375
            wh = joint("Roll%03d%s%d" % (round(wheel_r * 1000), code, i), (surface, y, z), bogie)
            mount(wh)
            cyl((0, 0, 0), wheel_r, 0.046, graphite, 0, 0.003, 20)
            sleeve((s * 0.019, 0, 0), wheel_r * 0.74, wheel_r * 0.925, 0.024, trim, 0, 20, 0.001)
            cyl((s * 0.021, 0, 0), wheel_r * 0.666, 0.027, brass if i == 3 else accent, 0, 0.002, 12)
            for j in range(6):
                a = j * tau / 6
                cyl(
                    (s * 0.036, wheel_r * 0.47 * cos(a), wheel_r * 0.47 * sin(a)),
                    wheel_r * 0.11,
                    0.012,
                    graphite,
                    0,
                    0,
                    7,
                )
            cyl((s * 0.04, 0, 0), wheel_r * 0.221, 0.023, trim, 0, 0.002, 8)
            mount(bogie)
        # Spring pack, armoured skirts and replaceable cooling fins.
        shell = 1.92 * run + 0.183
        z = r + 0.088
        plate((0, 0, z), (width * 1.084, shell, 0.096), graphite, 0.011, 0.049, 2)
        k.ram((s * 0.014, run * 0.73, z + 0.05), (-s * 0.296, run * 0.42, 0.674 - h), 0.037, black)
        if tag in ("mudcrawler_treads", "comp_mini_treads"):
            for i in range(4):
                y = (i / 3 - 0.5) * run * 1.75
                k.ram((s * width * 0.56, y - 0.081, z - 0.04), (s * width * 0.58, y + 0.071, 0.071), 0.023, paint)
            plate((0, 0, z + 0.057), (width, 0.942 * shell, 0.073), ivory, 0.007, 0.019, 0)
            k.hazard((surface * 1.22, 0, z + 0.049), shell * 0.66, 0.052, 9, 0, s)
        elif tag == "smelter_treads":
            for i in range(-3, 4):
                y = i * 0.143
                plate((s * 0.066, y, z - 0.05), (width * 0.85, 0.136, 0.28), black, 0.008, 0.027, 0)
                plate((s * 0.202, y, z - 0.043), (0.061, 0.129, 0.231), copper, 0.004, 0.023, 0)
                plate((s * 0.237, y, z - 0.037), (0.015, 0.027, 0.125), glow, 0.002, 0.008, 0)
                bolt(s * 0.232, y, z + 0.047, 0, s, 0.013)
        else:
            for i in range(-1, 2):
                plate(
                    (0, i * shell * 0.31, z + 0.072), (width * 1.096, shell * 0.294, 0.134), ivory, 0.009, 0.025, 2
                )
                plate(
                    (s * width * 0.531, i * shell * 0.318, z - 0.064),
                    (0.064, shell * 0.281, 0.23),
                    paint if i else black,
                    0.008,
                    0.041,
                    0,
                )
                for e in (-1, 1):
                    bolt(
                        s * (width * 0.531 + 0.033), i * shell * 0.318 + e * shell * 0.093, z + 0.012, 0, s, 0.014
                    )
                if not i:
                    k.vent((s * (width * 0.531 + 0.033), 0, z - 0.079), 0.221, 0.112, 4, 0, s, hot=True)
                elif tag == "bulldozer_tracks":
                    k.hazard((s * (width * 0.531 + 0.033), i * shell * 0.318, z - 0.091), 0.236, 0.089, 5, 0, s)
        mount()
    if tag == "bulldozer_tracks":
        # Replaceable angled blade, cutting teeth and a pair of lifting rams.
        plate((0, 0.846, 0.242), (1.539, 0.105, 0.375), paint, 0.011, 0.063, rot=(0.229, 0, 0))
        plate((0, 0.932, 0.089), (1.557, 0.099, 0.087), accent, 0.009, 0.016)
        for i in range(-5, 6):
            plate((i * 0.138, 0.983, 0.071), (0.094, 0.131, 0.042), trim, 0.004, 0.014, 2)
            bolt(i * 0.138, 0.982, 0.104, r=0.013)
        for s in (-1, 1):
            k.ram((s * 0.376, 0.357, 0.53), (s * 0.442, 0.85, 0.192), 0.059, black)
            k.hazard((s * 0.464, 0.876, 0.312), 0.462, 0.111, 7)
        k.marker((0, 0.898, 0.232), "M / 40", 0.288)


def spider(p):
    tag = p["id"]
    # Pair count, stance spread, knee rise, fore/aft sweep and tibia depth.
    pairs, width, rise, sweep, thick = {
        "creeper_crawlers": (3, 0.451, 0.09, 0.30, 0.104),
        "tick_rig": (3, 0.405, 0.195, 0.24, 0.153),
        "centipede_rig": (4, 0.376, 0.06, 0.21, 0.101),
        "huntsman_stalker": (3, 0.653, 0.015, 0.372, 0.109),
        "mantis_stalkers": (2, 0.575, 0.248, 0.31, 0.141),
    }[tag]
    deck(0.90)
    mount(joint("Backbone"))
    plate((0, 0, 0.648), (0.687, 1.006, 0.186), graphite, 0.019, 0.103, 2)
    for i in range(pairs):
        y = (i / (pairs - 1) - 0.5) * 0.871
        plate((0, y, 0.681), (0.767, 0.877 / pairs, 0.215), ivory if i % 2 == 0 else paint, 0.011, 0.055, 2)
        plate((0, y, 0.565), (0.465, 0.59 / pairs, 0.024), black, 0.005, 0.026, 2)
        if tag == "centipede_rig":
            for s in (-1, 1):
                k.flare((s * 0.29, y - 0.19, 0.426), (s * 0.22, y, 0.648), 0.071, trim)
    mount()
    for s, code in SIDES:
        for i in range(pairs):
            slot = code + str(i)
            f = i / (pairs - 1) * 2 - 1
            y = f * 0.433
            hip = joint("Claw" + slot, (s * 0.355, y, 0.674))
            mount(hip)
            x = s * width * (1.04 - 0.215 * abs(f))
            dy = sweep * f
            knee = (x * 0.767, dy * 0.543, rise)
            ankle = (x, dy, -0.584)
            cyl((0, 0, 0), 0.111, 0.226, graphite, 2, 0.002, 14)
            cyl((0, 0, 0.115), 0.085, 0.024, trim, 2, 0.001, 12)
            k.ram((0, 0, 0), knee, 0.067 if thick < 0.12 else 0.081, paint)
            # Service loop runs across the knee with a bend allowance.
            hose(
                [
                    (0, 0, 0.043),
                    (s * 0.071, dy * 0.35, rise + 0.093),
                    (x * 0.703, dy * 0.49, rise + 0.085),
                    (x * 0.87, dy * 0.78, rise - 0.153),
                ],
                0.013,
                copper if i != 1 else red,
            )
            cyl(knee, thick * 0.812, thick * 1.65, graphite, 0, 0.003, 16)
            k.dial(
                k.offset(knee, 0, s * thick * 0.79),
                thick * 0.712,
                0,
                s,
                tag not in ("creeper_crawlers", "centipede_rig"),
                0,
            )
            # A tapering shin, swept and rotated to face the joint's local toe.
            strut(knee, ankle, thick * 0.384, trim)
            if tag == "creeper_crawlers":
                k.ram(k.offset(knee, 1, 0.065), k.offset(ankle, 1, 0.041), 0.036, black)
                for t in (0.34, 0.63):
                    c = tuple(a + t * (b - a) for a, b in zip(knee, ankle))
                    cyl(c, 0.081, 0.064, paint if t < 0.5 else brass, 2, 0.002, 8)
            elif tag == "mantis_stalkers":
                blade = [
                    (-0.095, 0.028),
                    (0.098, 0.057),
                    (0.132, -0.15),
                    (0.083, -0.379),
                    (-0.106, -0.651),
                    (-0.029, -0.18),
                ]
                prism(k.offset(knee, 0, s * 0.11), [(u * f, z) for u, z in blade], 0.083, trim, 0.006, 0)
                prism(
                    k.offset(knee, 0, s * 0.158),
                    [(u * f * 0.738, z * 0.77) for u, z in blade],
                    0.021,
                    paint,
                    0.002,
                    0,
                )
                for j in range(3):
                    k.flare(
                        (x * 0.965, dy * 0.51 - f * (0.155 + j * 0.073), rise - 0.14 - 0.146 * j),
                        (x * 0.927, dy * 0.51 - 0.022 * f, rise - 0.05 - 0.124 * j),
                        0.041,
                        brass,
                    )
            else:
                v = k.Vector(ankle) - k.Vector(knee)
                mid = k.Vector(knee) + v * 0.42
                d = thick
                shap = [
                    (-0.75 * d, -0.195),
                    (0.018, -0.313),
                    (0.64 * d, -0.13),
                    (d, 0.142),
                    (0.44 * d, 0.218),
                    (-0.76 * d, 0.14),
                ]
                case = prism(mid, shap, d * 1.155, ivory, 0.007, 0)
                case.rotation_euler = (-v).to_track_quat("Z", "Y").to_euler()
                if tag == "tick_rig":
                    plate(k.offset(mid, 0, s * 0.085), (0.067, 0.165, 0.226), paint, 0.008, 0.047, 0)
                    bolt(mid.x + s * 0.124, mid.y, mid.z, 0, s, 0.026)
                elif tag == "huntsman_stalker":
                    k.flare((x * 1.14, dy, -0.506), k.offset(knee, 0, s * 0.054), 0.084, black)
                    strut(k.offset(knee, 0, s * 0.092), k.offset(ankle, 0, s * 0.039), 0.014, glow)
            mount(joint("Pad" + slot, ankle, hip))
            cyl((0, 0, -0.036), 0.068, 0.104, graphite, 2, 0.002, 8)
            cyl((0, 0, -0.076), 0.084, 0.028, rubber, 2, 0.002, 8)
            if tag != "centipede_rig":
                for sign in (-1, 1):
                    k.flare((s * 0.144, sign * 0.084, -0.087), (0, sign * 0.039, -0.016), 0.034, accent)
            mount()


def quad(p):
    tag = p["id"]
    heavy = tag == "colossus_walker"
    titan = tag == "titan_stride"
    deck(1.0)
    for s, code in SIDES:
        for i, f in enumerate((-1, 1)):
            key = code + str(i)
            hip = joint("Paw" + key, (s * 0.435, f * 0.36, 0.866))
            mount(hip)
            spread = 0.118 if heavy else 0.073
            width = 0.379 if heavy or titan else 0.327
            y = f * (0.139 if titan else 0.077)
            ankle = (s * spread, y, -0.763)
            cyl((0, 0, 0), 0.124, 0.367, graphite, 0, 0.004, 16)
            k.dial((s * 0.191, 0, 0), 0.127, 0, s, titan, 5)
            k.ram((0, 0, 0), ankle, 0.113, black)
            for sign in (-1, 1):
                k.ram(
                    (s * 0.099, sign * 0.105, -0.012),
                    (s * spread + 0.115 * s, y + 0.088 * sign, -0.654),
                    0.037,
                    brass if heavy else graphite,
                )
            x = s * spread * 0.763
            if heavy:
                # Octagonal buttresses and fluted central capitals.
                cyl((x, y, -0.456), 0.203, 0.507, black, 2, 0.007, 8)
                for a in range(8):
                    t = tau * (a + 0.5) / 8
                    plate(
                        (x + 0.19 * cos(t), y + 0.19 * sin(t), -0.438),
                        (0.054, 0.114, 0.465),
                        ivory,
                        0.006,
                        0.019,
                        0,
                        rot=(0, 0, t),
                    )
                    plate(
                        (x + 0.219 * cos(t), y + 0.219 * sin(t), -0.427),
                        (0.016, 0.021, 0.301),
                        glow,
                        0,
                        0.005,
                        0,
                        rot=(0, 0, t),
                    )
                for z in (-0.212, -0.659):
                    cyl((x, y, z), 0.24, 0.077, trim, 2, 0.005, 8)
            elif titan:
                for j in range(3):
                    z = -0.213 - j * 0.152
                    plate(
                        (x, y, z),
                        (0.441 - j * 0.029, 0.459, 0.18),
                        ivory if j % 2 == 0 else paint,
                        0.016,
                        0.064,
                        2,
                    )
                    plate((x, y + f * 0.231, z), (0.22, 0.009, 0.029), glow, 0.002, 0.011)
                    k.flare((s * 0.488, y - f * 0.098, z + 0.098), (s * 0.214, y, z), 0.07, trim)
                k.dial((s * 0.274, y, -0.376), 0.138, 0, s, True, 6, graphite)
            else:
                plate((s * 0.064, y, -0.282), (0.341, 0.324, 0.348), ivory, 0.015, 0.079, 0)
                plate((s * 0.077, y, -0.525), (0.265, 0.227, 0.235), paint, 0.009, 0.043, 0)
                k.vent((s * 0.236, y, -0.285), 0.241, 0.174, 4, 0, s, hot=True)
                k.spring(
                    (s * 0.181, y - 0.119 * f, -0.661), (s * 0.125, y - 0.118 * f, -0.314), 0.051, 0.012, 5, brass
                )
                k.hazard((s * 0.073, y + 0.167 * f, -0.273), 0.24, 0.09, 4, 1, f)
            mount(joint("Pad" + key, ankle, hip))
            plate((0, 0, 0.017), (width, 0.428, 0.168), black, 0.011, 0.057, 2)
            plate((0, 0, -0.081), (width + 0.032, 0.46, 0.044), rubber, 0.004, 0.048, 2)
            for j in (-1, 1):
                plate(
                    (j * width * 0.25, 0.166 * f, -0.012),
                    (width * 0.423, 0.227, 0.131),
                    trim if titan else accent,
                    0.007,
                    0.033,
                    0,
                )
                bolt(j * width * 0.25, 0.277 * f, -0.006, 1, f, 0.018)
            mount()


def turbine(pos, r, side=-1, vane=6):
    """A ceramic bell with a recessed corona, internal vanes and a hot throat."""
    x, y, z = pos
    lathe(
        pos,
        [
            (r * 0.48, -0.1),
            (r, -0.083),
            (r * 0.83, 0.046),
            (r * 0.57, 0.121),
            (r * 0.31, 0.094),
            (r * 0.38, -0.063),
        ],
        graphite,
        2,
        24,
    )
    cyl((x, y, z + 0.084), r * 0.729, 0.104, paint, 2, 0.004, 16)
    sleeve((x, y, z - 0.05), r * 0.74, r * 1.035, 0.082, ivory, 2, 20, 0.003)
    ring((x, y, z - 0.102), r * 0.884, r * 0.067, glow, 2, 24)
    cyl((x, y, z - 0.094), r * 0.444, 0.026, light, 2, 0, 16)
    for i in range(vane):
        a = tau * i / vane
        plate(
            (x + r * 0.896 * cos(a), y + r * 0.896 * sin(a), z + 0.021),
            (0.025, 0.069, 0.116),
            trim,
            0.002,
            0.008,
            0,
            rot=(0, 0, a),
        )
    ring((x, y, z + 0.069), r * 0.735, 0.012, brass, 2, 20)


def plume(pos, r, h, n):
    previous = k.w.pivot
    mount(joint("Jet" + str(n), pos))
    lathe((0, 0, 0), [(r, 0), (r * 0.62, -h * 0.49), (0.007, -h), (0.009, -h * 0.23)], glow, 2, 14)
    mount(previous)


def hover(p):
    tag = p["id"]
    deck(0.75)
    mount(joint("Float"))
    plate((0, 0, 0.534), (0.798, 0.886, 0.19), black, 0.017, 0.151, 2)
    if tag == "skimmer_skirt":
        # Flexible bellows captured between two rigid flanges.
        for i in range(5):
            z = 0.284 + i * 0.055
            w = 1.48 - 0.068 * i
            plate((0, 0, z), (w, w * 0.848, 0.076), rubber, 0.016, 0.222, 2)
        plate((0, 0, 0.521), (1.376, 1.203, 0.132), ivory, 0.012, 0.21, 2)
        plate((0, 0, 0.246), (1.461, 1.244, 0.059), paint, 0.008, 0.235, 2)
        for s in (-1, 1):
            for i in range(-2, 3):
                plate(
                    (s * 0.712, 0.141 * i, 0.387),
                    (0.055, 0.05, 0.245),
                    accent,
                    0.003,
                    0.014,
                    0,
                    rot=(0, -0.193 * s, 0),
                )
            k.vent((s * 0.693, 0, 0.52), 0.646, 0.102, 3, 0, s, hot=True)
            plate((0, s * 0.621, 0.324), (0.728, 0.034, 0.037), glow, 0.003, 0.012)
        turbine((0, 0, 0.302), 0.465)
        plume((0, 0, 0.211), 0.318, 0.13, 0)
    elif tag == "wisp_tripod":
        for i in range(3):
            a = tau * i / 3 + pi / 2
            x, y = 0.647 * cos(a), 0.647 * sin(a)
            k.ram((x * 0.372, y * 0.372, 0.493), (x, y, 0.422), 0.079, ivory)
            lathe(
                (x, y, 0.391),
                [
                    (0.052, -0.201),
                    (0.143, -0.158),
                    (0.196, -0.063),
                    (0.196, 0.038),
                    (0.119, 0.154),
                    (0.049, 0.168),
                ],
                glass,
                2,
                24,
            )
            for z, r in ((0.321, 0.194), (0.383, 0.209), (0.432, 0.201)):
                ring((x, y, z), r, 0.012, glow if z != 0.383 else trim, 2, 24)
            cyl((x, y, 0.53), 0.168, 0.087, paint, 2, 0.003, 12)
            k.dial((x, y, 0.569), 0.123, 2, 1, False, 0, graphite)
            plume((x, y, 0.23), 0.069, 0.126, i)
    elif tag == "drift_lifter":
        lathe(
            (0, 0, 0.439),
            [(0.398, -0.107), (0.667, -0.109), (0.802, -0.043), (0.747, 0.04), (0.502, 0.169), (0.357, 0.08)],
            ivory,
            2,
            40,
        )
        for r, z, m in ((0.79, 0.391, trim), (0.761, 0.365, glow), (0.623, 0.521, brass)):
            ring((0, 0, z), r, 0.014, m, 2, 40)
        for i in range(4):
            a = tau * i / 4 + pi * 0.25
            x, y = 0.548 * cos(a), 0.548 * sin(a)
            turbine((x, y, 0.373), 0.208)
            plume((x, y, 0.271), 0.122, 0.168, i)
        for i in range(12):
            a = tau * i / 12
            plate(
                (0.682 * cos(a), 0.682 * sin(a), 0.484),
                (0.209, 0.087, 0.047),
                paint,
                0.005,
                0.017,
                2,
                rot=(0, 0.521, a),
            )
    elif tag in ("maglev_sled", "phantom_skids"):
        for s in (-1, 1):
            x = s * 0.546
            for y in (-0.296, 0.296):
                k.ram((s * 0.207, y, 0.514), (x, y, 0.435), 0.069, graphite)
            if tag == "maglev_sled":
                for i in range(-3, 4):
                    pos = (x, i * 0.187, 0.367 + 0.011 * i * i)
                    plate(pos, (0.38, 0.175, 0.215), ivory, 0.014, 0.058)
                    plate((x + s * 0.181, pos[1], pos[2]), (0.075, 0.118, 0.167), paint, 0.008, 0.027, 0)
                    plate((x + s * 0.219, pos[1], pos[2]), (0.009, 0.027, 0.128), glow, 0.001, 0.005, 0)
                    sleeve((x, pos[1], pos[2] - 0.091), 0.068, 0.107, 0.107, brass, 2, 12, 0.002)
                plate((x, 0, 0.542), (0.195, 1.348, 0.072), black, 0.009, 0.074, 2)
                for i in range(-3, 4):
                    plate(
                        (x, i * 0.111, 0.581),
                        (0.152, 0.049, 0.015),
                        brass if i else glow,
                        0.003,
                        0.008,
                        2,
                        rot=(0, 0, s * 0.306),
                    )
            else:
                profile = [
                    (-0.93, 0.516),
                    (-0.487, 0.286),
                    (0.47, 0.277),
                    (0.96, 0.374),
                    (0.452, 0.558),
                    (-0.609, 0.603),
                ]
                prism((x, 0, 0), profile, 0.322, ivory, 0.016, 0)
                for d, m in ((0.162, paint), (0.174, black), (0.191, glow)):
                    v = 1.14 - (d - 0.122) * 7
                    prism(
                        (x + s * d, 0, 0),
                        [(y * v, 0.413 + (z - 0.41) * v) for y, z in profile],
                        0.017,
                        m,
                        0.003,
                        0,
                    )
                turbine((x, -0.264, 0.415), 0.186)
                plume((x, -0.264, 0.309), 0.108, 0.174, s + 1)
                k.fins((x + s * 0.098, -0.432, 0.543), 0.327, 0.222, -0.271, 0.043, 4, 0, s, brass)
    else:
        # An induction cage with intersecting precession rings. The
        # tilted ring assembly turns around its own vertical bearing.
        for i in range(6):
            a = tau * i / 6
            k.ram((0.35 * cos(a), 0.35 * sin(a), 0.559), (0.653 * cos(a), 0.653 * sin(a), 0.332), 0.039, trim)
        sleeve((0, 0, 0.39), 0.544, 0.631, 0.104, ivory, 2, 40, 0.006)
        ring((0, 0, 0.345), 0.637, 0.017, glow, 2, 48)
        turbine((0, 0, 0.383), 0.398)
        plume((0, 0, 0.27), 0.249, 0.158, 0)
        mount(joint("RotorZCage", (0, 0, 0.386)))
        for i in (-1, 1):
            ring((0, 0, 0), 0.766, 0.021, glow, 2, 48).rotation_euler.x = i * 0.169
            ring((0, 0, 0), 0.733, 0.015, trim, 2, 48).rotation_euler.x = i * 0.169
        for i in range(12):
            a = tau * i / 12
            arc((0, 0, 0), 0.669, 0.704, a, a + 0.362, 0.055, paint, 2, 4, 0.003)
            k.flare((0.881 * cos(a), 0.881 * sin(a), 0.02), (0.693 * cos(a), 0.693 * sin(a), 0.016), 0.048, trim)
    mount()


def jets(p):
    tag = p["id"]
    deck(0.90)
    for s, code in SIDES:
        x = s * 0.532
        plate((x, 0, 0.615), (0.291, 1.009, 0.266), ivory, 0.015, 0.067, 0)
        k.vent((s * 0.681, 0.026, 0.615), 0.607, 0.157, 4, 0, s, hot=True)
        if tag == "kick_jets":
            for f in (-1, 1):
                pos = (s * 0.514, f * 0.396, 0.417)
                turbine(pos, 0.218)
                plume((pos[0], pos[1], 0.313), 0.102, 0.201, code + str(f))
                k.ram((s * 0.419, 0.264 * f, 0.836), (s * 0.604, f * 0.435, 0.426), 0.051, paint)
                hose(
                    [
                        (x, 0.096 * f, 0.662),
                        (s * 0.715, 0.211 * f, 0.712),
                        (s * 0.747, 0.368 * f, 0.547),
                        (s * 0.644, 0.396 * f, 0.455),
                    ],
                    0.023,
                    copper,
                )
            plate((s * 0.736, 0, 0.251), (0.084, 1.112, 0.096), graphite, 0.009, 0.027, 0)
        elif tag == "grasshopper_jacks":
            k.dial((s * 0.65, -0.421, 0.573), 0.148, 0, s, True, 5)
            k.ram((x, -0.426, 0.642), (x, 0.318, 0.083), 0.061, black)
            k.spring((x, -0.362, 0.585), (x, 0.29, 0.098), 0.087, 0.014, 10, brass)
            k.ram((s * 0.714, -0.436, 0.583), (s * 0.733, 0.238, 0.121), 0.039, paint)
            plate((x, 0.318, 0.074), (0.324, 0.471, 0.103), graphite, 0.011, 0.042, 0)
            k.flare((x, -0.663, 0.073), (x, 0.265, 0.126), 0.071, trim)
            turbine((x, -0.334, 0.422), 0.176)
        else:
            turbine((x, -0.078, 0.428), 0.256)
            plume((x, -0.078, 0.324), 0.145, 0.224, code)
            k.dial((x + s * 0.166, 0.052, 0.596), 0.139, 0, s, True, 7)
            for j in range(5):
                # Swept, overlapping vector vanes with hot inner edges.
                y = -0.51 + j * 0.186
                blade = [(0.019, 0.049), (0.345, -0.24), (0.328, -0.291), (0.14, -0.264), (-0.027, -0.066)]
                point = (x + s * 0.115, y, 0.614 - 0.013 * j)
                prism(point, [(s * u, z) for u, z in blade], 0.122, trim, 0.006, 1, rot=(0.27, 0, 0))
                prism(
                    (x + s * 0.115, y, 0.614 - 0.013 * j),
                    [(s * u * 0.92, z - 0.021) for u, z in blade],
                    0.128,
                    paint,
                    0.004,
                    1,
                    rot=(0.27, 0, 0),
                )
                strut((s * 0.761, y, 0.482), (s * 0.958, y + 0.042, 0.312), 0.012, glow)
    if tag == "grasshopper_jacks":
        turbine((0, 0, 0.476), 0.318)
        plume((0, 0, 0.375), 0.202, 0.247, 0)


def build(p):
    {
        "legs": biped,
        "wheels": wheels,
        "treads": treads,
        "spider": spider,
        "quad": quad,
        "hover": hover,
        "jets": jets,
    }[p["type"]](p)
