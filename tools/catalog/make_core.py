"""Rear-mounted power packs. Sockets face +Y, service access faces -Y."""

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
)

SIDES = (-1, 1)


def shoe(width=0.581, h=0.571):
    """Two quick-disconnects and mounting rails on the robot-facing side."""
    plate((0, 0.162, 0), (width, 0.152, h), black, 0.011, 0.059)
    for s in SIDES:
        x = s * (width * 0.44)
        plate((x, 0.112, 0), (0.063, 0.149, h * 0.951), accent, 0.007, 0.023)
        for t in SIDES:
            bolt(x, 0.036, t * h * 0.348, 1, -1, 0.014)
        cyl((s * width * 0.225, 0.238, -0.055), 0.077, 0.02, graphite, 1, 0.002, 12)
        ring((s * width * 0.225, 0.244, -0.055), 0.047, 0.008, brass, 1, 16)
        plate((s * width * 0.226, 0.239, 0.139), (0.103, 0.019, 0.062), rubber, 0.004, 0.011)
        for i in range(4):
            cyl((s * width * 0.226 + (i - 1.5) * 0.021, 0.252, 0.139), 0.007, 0.015, copper, 1, 0, 8)


def meter(x, y, z, r, redline=False):
    """An analogue dial, etched ticks and a pressure needle under a bezel."""
    cyl((x, y, z), r, 0.055, rubber, 1, 0.004, 24)
    ring((x, y - 0.026, z), r * 0.884, 0.009, brass, 1, 24)
    cyl((x, y - 0.027, z), r * 0.799, 0.007, ceramic, 1, 0.001, 24)
    for i in range(11):
        a = pi * ((i / 10) * 1.44 - 0.22)
        strut(
            (x + 0.59 * r * cos(a), y - 0.032, z + 0.59 * r * sin(a)),
            (x + 0.724 * r * cos(a), y - 0.032, z + 0.724 * r * sin(a)),
            r * 0.034,
            red if i < 3 else graphite,
            5,
        )
    a = 0.196 if redline else 1.797
    strut((x, y - 0.036, z), (x + 0.654 * r * cos(a), y - 0.036, z + 0.654 * r * sin(a)), r * 0.054, red, 6)
    cyl((x, y - 0.038, z), r * 0.14, 0.011, graphite, 1, 0, 8)


def turbine(pos, r, n=8):
    x, y, z = pos
    cyl((x, y + 0.023, z), r, 0.04, black, 1, 0.003, 28)
    sleeve((x, y - 0.004, z), r * 0.85, r, 0.063, trim, 1, 32, 0.003)
    ring((x, y - 0.031, z), r * 0.853, r * 0.026, glow, 1, 32)
    for i in range(6):
        t = tau * i / 6
        bolt(x + r * 0.939 * cos(t), y - 0.035, z + r * 0.939 * sin(t), 1, -1, r * 0.041)
    k.fan((x, y - 0.016, z), r * 0.834, 1, -1, n)


def tank(x, y, z, r, h, coat, stack=0):
    cyl((x, y, z), r, h * 0.91, coat, 2, 0.006, 24)
    for s in SIDES:
        for val, at, d, m in [
            (1.032, 0.404, 0.089, black),
            (0.871, 0.455, 0.076, trim),
            (0.654, 0.494, 0.054, graphite),
        ]:
            cyl((x, y, z + s * at * h), r * val, h * d, m, 2, 0.003, 20)
        ring((x, y, z + s * 0.365 * h), r, 0.008, copper, 2, 24)
    if stack:
        for j in range(stack):
            cyl((x, y, z + (0.648 * h) * ((j + 0.5) / stack - 0.5)), r * 1.012, h * 0.326 / stack, glow, 2, 0, 24)


def lead(x, y, z, side, color):
    """Rubber grommet, cable lug and bowed return lead."""
    cyl((x, y, z), 0.043, 0.055, rubber, 2, 0.003, 16)
    cyl((x, y, z + 0.024), 0.032, 0.03, copper, 2, 0.002, 12)
    hose(
        [
            (x, y, z + 0.03),
            (x + side * 0.035, y - 0.015, z + 0.097),
            (x + side * 0.091, y + 0.087, z + 0.064),
            (x * 0.91, 0.166, z - 0.093),
        ],
        0.017,
        color,
    )
    cyl((x * 0.91, 0.166, z - 0.094), 0.045, 0.052, accent, 2, 0.003, 12)


def battery(tag):
    if tag == "comp_micro_cell":
        shoe(0.39, 0.374)
        plate((0, -0.012, 0.006), (0.407, 0.265, 0.368), ivory, 0.014, 0.069)
        for s in SIDES:
            plate((s * 0.181, -0.038, 0.02), (0.087, 0.214, 0.277), paint, 0.008, 0.045, 0)
            k.dial((s * 0.226, -0.036, 0.025), 0.067, 0, s, False, 4)
            lead(0.082 * s, -0.009, 0.181, s, red if s > 0 else rubber)
        turbine((0, -0.156, 0.028), 0.129, 6)
        k.marker((0, -0.146, -0.133), "MICRO", 0.147, 1, -1)
        return
    shoe()
    if tag == "rattle_battery":
        plate((0, -0.05, -0.043), (0.716, 0.314, 0.452), ivory, 0.012, 0.026)
        for z, m in ((-0.25, black), (0.158, paint), (0.211, graphite)):
            plate((0, -0.047, z), (0.758, 0.344, 0.061), m, 0.009, 0.036, 2)
        for i in range(6):
            x = (i - 2.5) * 0.105
            cyl((x, -0.117, 0.249), 0.041, 0.032, black, 2, 0.003, 12)
            plate((x, -0.117, 0.266), (0.054, 0.016, 0.004), trim, 0.001)
            plate((x, -0.206, -0.089), (0.081, 0.031, 0.228), black, 0.005, 0.013)
            plate((x, -0.226, -0.101), (0.051, 0.012, 0.164), glass, 0.003, 0.008)
            for j in range(3):
                plate(
                    (x, -0.233, -0.156 + j * 0.054),
                    (0.042, 0.009, 0.029),
                    glow if j < 2 or i < 2 else accent,
                    0.001,
                    0.005,
                )
        for s in SIDES:
            # Crocodile clips, insulated handles and the jumper lead.
            x = s * 0.276
            m = rubber if s < 0 else red
            cyl((x, 0.057, 0.253), 0.042, 0.068, brass, 2, 0.003, 12)
            for t in SIDES:
                strut((x + t * 0.032, 0.057, 0.255), (x - t * 0.047, 0.042, 0.353), 0.014, trim)
                strut((x - t * 0.026, 0.043, 0.327), (x - t * 0.062, 0.032, 0.405), 0.017, m)
            cyl((x, 0.043, 0.295), 0.016, 0.047, brass, 1, 0, 10)
            hose(
                [
                    (x + s * 0.053, 0.037, 0.395),
                    (s * 0.407, -0.097, 0.305),
                    (s * 0.389, -0.212, -0.138),
                    (s * 0.329, -0.249, -0.255),
                    (s * 0.276, -0.055, -0.284),
                ],
                0.02,
                m,
            )
            stencil("+" if s > 0 else "-", (x, -0.212, 0.094), 0.107, m, "rear")
        k.marker((0, -0.212, 0.083), "24 V / Pb", 0.322, 1, -1)
        return
    if tag == "junk_cell":
        plate((0, -0.039, 0.004), (0.368, 0.326, 0.482), black, 0.015, 0.067)
        for s in SIDES:
            tank(s * 0.167, -0.062, 0.018, 0.153, 0.486, ivory if s > 0 else paint, 3 if s > 0 else 0)
            lead(s * 0.164, -0.061, 0.262, s, red if s > 0 else rubber)
            strut((s * 0.219, -0.213, -0.224), (s * 0.221, 0.034, -0.242), 0.038, graphite)
        for z in (-0.144, 0.158):
            plate((0, -0.203, z), (0.577, 0.054, 0.066), accent, 0.006, 0.015, rot=(0, 0.069, 0))
            for s in SIDES:
                bolt(0.242 * s, -0.232, z - 0.018 * s, 1, -1, 0.014)
        meter(-0.159, -0.204, 0.012, 0.089, True)
        k.hazard((0, -0.229, -0.146), 0.304, 0.063, 5, 1, -1)
    else:
        # A dented tinned-steel pressure vessel with a band clamp.
        cyl((0, -0.038, 0), 0.228, 0.562, ivory, 2, 0.012, 28)
        for i in range(7):
            ring((0, -0.038, (i - 3) * 0.087), 0.227, 0.011, accent, 2, 28)
        for z in (-0.252, 0.254):
            cyl((0, -0.038, z), 0.239, 0.053, paint, 2, 0.006, 24)
        for s in SIDES:
            tank(s * 0.235, -0.044, 0.007, 0.062, 0.354, brass, 3)
            lead(s * 0.09, -0.045, 0.276, s, red if s < 0 else rubber)
        plate((0, -0.248, 0), (0.291, 0.076, 0.242), black, 0.007, 0.036)
        k.vent((0, -0.288, 0.046), 0.212, 0.121, 4, 1, -1, brass, True)
        k.marker((0, -0.289, -0.068), "SN / 01", 0.205, 1, -1)
        for s in SIDES:
            bolt(s * 0.116, -0.287, -0.083, 1, -1, 0.012)
        k.dial((0, 0.031, 0.267), 0.067, 2, 1, False, 5)


def diesel():
    shoe(0.614, 0.57)
    plate((0, 0.012, -0.024), (0.607, 0.352, 0.515), graphite, 0.015, 0.067)
    for i in range(4):
        x = (i - 1.5) * 0.127
        plate((x, 0.015, 0.203), (0.119, 0.299, 0.166), ivory, 0.011, 0.036, 0)
        cyl((x, -0.057, 0.29), 0.037, 0.036, black, 2, 0.004, 12)
        hose([(x, -0.061, 0.302), (x, 0.038, 0.346), (x, 0.143, 0.281)], 0.011, red)
        hose(
            [(x, -0.127, 0.219), (x - 0.018, -0.209, 0.218), (x - 0.123, -0.243, 0.121), (-0.284, -0.185, 0.118)],
            0.027,
            accent,
        )
    for s in SIDES:
        x = 0.318 * s
        for z in (-0.238, -0.143, -0.056):
            plate((x, -0.037, z), (0.093, 0.277, 0.058), paint, 0.005, 0.025, 0)
        strut((x, -0.032, -0.055), (x, -0.031, 0.317), 0.055, graphite)
        sleeve((x, -0.03, 0.358), 0.042, 0.069, 0.143, accent, 2, 16, 0.004)
        ring((x, -0.03, 0.426), 0.063, 0.009, trim, 2, 16)
        k.ram((s * 0.24, 0.02, -0.199), (s * 0.295, -0.186, 0.006), 0.03, brass)
    turbine((0.047, -0.181, -0.074), 0.19, 7)
    meter(-0.206, -0.175, -0.01, 0.074)
    k.marker((-0.204, -0.17, -0.183), "D4", 0.115, 1, -1)


def build(p):
    tag = p["id"]
    if tag in ("junk_cell", "tin_can_reactor", "rattle_battery", "comp_micro_cell"):
        battery(tag)
    elif tag == "scrapheap_generator":
        diesel()
    elif tag in {"bellows_core", "furnace_heart", "slag_furnace", "molten_core", "crucible_heart"}:
        forge(tag)
    elif tag in {"reactor_core", "glacier_core", "ion_lattice", "twin_cell", "amethyst_coil", "dynamo_cell"}:
        cells(tag)
    elif tag in {"overclock_core", "redline_core", "signal_heart", "pulse_piston"}:
        booster(tag)
    elif tag in {"geode_core", "prism_heart", "thunder_dynamo", "stormheart"}:
        glassworks(tag)
    elif tag in {"eclipse_engine", "sunken_star", "ouroboros_core", "abyss_reactor"}:
        star(tag)
    else:
        raise KeyError(tag)


def lid(z, width, depth, coat=ivory):
    plate((0, -0.046, z), (width, depth, 0.083), coat, 0.009, 0.068, 2)
    plate((0, -0.048, z * 0.9), (width * 0.955, depth * 0.96, 0.066), rubber, 0.007, 0.063, 2)
    for s in SIDES:
        bolt(s * (width * 0.5 - 0.067), -0.046 - depth * 0.5, z, 1, -1, 0.012)


def forge(tag):
    shoe()
    if tag == "bellows_core":
        for z in (-0.251, 0.252):
            lid(z, 0.627, 0.394, paint)
        for i in range(8):
            z = (i - 3.5) * 0.056
            plate((0, -0.035, z), (0.543, 0.334, 0.074), rubber, 0.008, 0.072, 2)
            plate((0, -0.035, z), (0.574, 0.391, 0.036), graphite, 0.006, 0.11, 2)
        for s in SIDES:
            k.ram((s * 0.276, -0.23, -0.244), (s * 0.193, -0.237, 0.254), 0.033, brass)
            k.spring((s * 0.216, 0.08, -0.255), (s * 0.199, 0.024, 0.246), 0.059, 0.011, 7)
        turbine((0, -0.233, 0.011), 0.173, 7)
        k.marker((0, -0.248, -0.254), "PUMP / 2", 0.219, 1, -1)
        k.hazard((0, -0.248, 0.251), 0.261, 0.053, 6, 1, -1)
        return
    if tag in ("furnace_heart", "slag_furnace"):
        foundry = tag == "slag_furnace"
        plate((0, -0.028, -0.014), (0.581, 0.332, 0.509), ivory, 0.016, 0.062)
        lid(-0.235, 0.69, 0.416, black)
        if foundry:
            # An open slag hopper above vertical grates. Hot chute underneath.
            prism(
                (0, -0.012, 0.212),
                [(-0.269, -0.09), (0.269, -0.09), (0.381, 0.115), (-0.381, 0.115)],
                0.411,
                paint,
                0.013,
            )
            plate((0, -0.012, 0.33), (0.678, 0.344, 0.028), black, 0.004, 0.059, 2)
            plate((0, -0.012, 0.346), (0.601, 0.263, 0.014), glow, 0.001, 0.055, 2)
            for i in range(7):
                plate((0.083 * (i - 3), -0.014, 0.358), (0.025, 0.288, 0.028), accent, 0.004, 0.009, 2)
            k.hazard((0, -0.224, 0.235), 0.485, 0.091, 9, 1, -1)
            plate((0, -0.201, -0.041), (0.439, 0.049, 0.284), black, 0.008, 0.04)
            for i in range(-3, 4):
                plate((i * 0.053, -0.232, -0.044), (0.028, 0.015, 0.22), glow, 0.003, 0.013)
            plate((0, -0.236, -0.213), (0.451, 0.117, 0.073), trim, 0.006, 0.023)
            k.vent((0, -0.295, -0.212), 0.345, 0.049, 2, 1, -1, copper, True)
        else:
            lid(0.239, 0.588, 0.376, paint)
            # Stove door with a scalloped inspection port and lock dog.
            cyl((0, -0.204, 0), 0.215, 0.08, graphite, 1, 0.007, 28)
            cyl((0, -0.259, 0), 0.167, 0.014, glow, 1, 0, 32)
            ring((0, -0.28, 0), 0.166, 0.005, glow, 1, 32)
            sleeve((0, -0.262, 0), 0.165, 0.208, 0.033, paint, 1, 32, 0.003)
            for i in range(-3, 4):
                h = 0.343 * (1 - (i / 4) ** 2) ** 0.5
                plate((i * 0.044, -0.275, 0), (0.014, 0.018, h), graphite, 0.002)
            for i in range(8):
                t = tau * i / 8
                bolt(0.189 * cos(t), -0.279, 0.189 * sin(t), 1, -1, 0.011)
            k.marker((0, -0.237, 0.24), "HT / 36", 0.19, 1, -1)
            for z in (-0.107, 0.107):
                cyl((-0.204, -0.247, z), 0.035, 0.068, brass, 2, 0.003, 12)
            k.ram((0.176, -0.243, 0), (0.276, -0.246, 0.038), 0.023, brass)
        for s in SIDES:
            x = 0.301 * s
            if foundry:
                k.ram((x, -0.137, -0.21), (x, -0.118, 0.226), 0.039, graphite)
                hose(
                    [
                        (x, -0.178, -0.144),
                        (s * 0.373, -0.088, -0.054),
                        (s * 0.387, 0.079, 0.138),
                        (s * 0.294, 0.121, 0.238),
                    ],
                    0.021,
                    copper,
                )
            else:
                # Offset exhaust stacks.
                h = 0.365 if s > 0 else 0.259
                sleeve((x, -0.05, 0.5 * (h - 0.186)), 0.039, 0.068, h + 0.186, accent, 2, 16, 0.003)
                ring((x, -0.05, h), 0.061, 0.008, brass, 2, 16)
                for i in range(5):
                    cyl((x, -0.05, 0.061 * i - 0.121), 0.08, 0.033, black, 2, 0.002, 12)
                cyl((x, -0.05, h - 0.073), 0.043, 0.021, glow, 2, 0, 16)
        return
    crucible = tag == "crucible_heart"
    # A tilting pour vessel. The cauldron carries raised cooling ribs,
    # while the cast ceramic jar has a sealed thermal lid.
    n = 12 if crucible else 16
    r = 0.309 if crucible else 0.268
    lathe(
        (0, -0.061, 0),
        [
            (0.14, -0.306),
            (0.184, -0.289),
            (r * 0.924, -0.118),
            (r, 0.194),
            (r - 0.043, 0.246),
            (0.18, 0.292),
            (0.083, 0.225),
            (0.045, -0.273),
        ],
        black if crucible else ivory,
        2,
        n,
        0.007,
        False,
    )
    for z, width in ((-0.239, 0.221), (-0.141, r * 0.93), (0.177, r), (0.243, r - 0.025)):
        ring((0, -0.061, z), width, 0.016, brass if z > 0.2 else graphite, 2, 32)
    if crucible:
        sleeve((0, -0.061, 0.274), 0.214, 0.352, 0.075, paint, 2, 12, 0.007)
        cyl((0, -0.061, 0.308), 0.217, 0.018, glow, 2, 0.002, 24)
        ring((0, -0.061, 0.32), 0.158, 0.009, light, 2, 24)
        for i in range(12):
            a = tau * i / 12
            strut(
                (0.279 * cos(a), 0.279 * sin(a) - 0.061, -0.114),
                (0.321 * cos(a), 0.321 * sin(a) - 0.061, 0.24),
                0.029,
                trim,
                6,
            )
            k.flare(
                (0.42 * cos(a), 0.42 * sin(a) - 0.061, 0.441),
                (0.301 * cos(a), 0.301 * sin(a) - 0.061, 0.269),
                0.048,
                brass,
                5,
            )
        k.dial((0, -0.363, 0.009), 0.123, 1, -1, True, 7, paint)
    else:
        cyl((0, -0.061, 0.262), 0.215, 0.073, paint, 2, 0.005, 16)
        k.dial((0, -0.061, 0.292), 0.143, 2, 1, False, 8, black)
        meter(0, -0.321, 0.011, 0.097, True)
    for i in range(n):
        a = tau * (i + 0.5) / n
        dr = r * 0.965
        plate(
            (dr * cos(a), dr * sin(a) - 0.061, 0.021),
            (0.018, 0.071 if crucible else 0.05, 0.253),
            glass,
            0.003,
            0.015,
            0,
            rot=(0, 0.069, a),
        )
        plate(
            ((dr + 0.014) * cos(a), (dr + 0.014) * sin(a) - 0.061, 0.019),
            (0.013, 0.045 if crucible else 0.031, 0.221),
            glow,
            0.002,
            0.013,
            0,
            rot=(0, 0.069, a),
        )
    for s in SIDES:
        x = s * (r + 0.031)
        plate((x, 0.005, 0.023), (0.09, 0.241, 0.254), ivory, 0.008, 0.051, 0)
        k.dial((x + s * 0.044, -0.057, 0.044), 0.094, 0, s, True, 6, paint)
        k.ram((s * 0.149, 0.017, -0.263), (x, -0.053, 0.006), 0.039, graphite)
        hose([(x, 0.05, -0.024), (s * 0.383, 0.129, -0.221), (0.21 * s, 0.143, -0.293)], 0.025, copper)


def cells(tag):
    shoe()
    if tag == "ion_lattice":
        plate((0, -0.033, 0), (0.623, 0.283, 0.583), ivory, 0.016, 0.084)
        plate((0, -0.171, 0), (0.572, 0.055, 0.54), graphite, 0.008, 0.053)
        # Interlocking rows of hexagonal charge cartridges. Stagger the
        # rows so the bridges can share their side walls.
        for i in range(-2, 3):
            n = 3 if i % 2 == 0 else 4
            x = 0.105 * i
            for j in range(n):
                z = 0.121 * (j - (n - 1) * 0.5)
                cyl((x, -0.214, z), 0.067, 0.089, trim, 1, 0.003, 6)
                cyl((x, -0.261, z), 0.053, 0.012, glass, 1, 0, 6)
                cyl((x, -0.272, z), 0.036, 0.017, glow, 1, 0, 6)
                k.flare((x, -0.305, z), (x, -0.28, z), 0.021, light, 6)
        for s in SIDES:
            k.ram((s * 0.303, -0.132, -0.182), (s * 0.303, -0.132, 0.201), 0.037, paint)
            lead(s * 0.201, -0.056, 0.281, s, copper)
        k.marker((0, -0.203, 0.239), "ION", 0.141, 1, -1)
    elif tag == "reactor_core":
        tank(0, -0.063, 0.014, 0.184, 0.612, glass, 8)
        for s in SIDES:
            plate((s * 0.217, -0.026, 0.011), (0.157, 0.326, 0.513), ivory, 0.014, 0.049)
            plate((s * 0.211, -0.188, 0.004), (0.111, 0.068, 0.452), paint, 0.007, 0.019)
            for z in (-0.176, 0.185):
                bolt(s * 0.214, -0.224, z, 1, -1, 0.013)
            k.vent((s * 0.218, -0.225, 0.011), 0.079, 0.225, 6, 1, -1, brass, True)
            k.ram((s * 0.284, 0.047, -0.219), (s * 0.302, 0.044, 0.218), 0.038)
            lead(s * 0.213, -0.036, 0.251, s, rubber)
        for z in (-0.221, 0.248):
            ring((0, -0.063, z), 0.194, 0.018, trim, 2, 24)
        k.dial((0, -0.064, 0.332), 0.099, 2, 1, True, 5)
        meter(0, -0.242, 0.033, 0.083)
    elif tag == "glacier_core":
        # Two recirculation pumps draw through a stacked fin radiator.
        for i in range(-5, 6):
            z = 0.049 * i
            plate((0, -0.019, z), (0.622, 0.319, 0.032), ivory if i % 2 else trim, 0.004, 0.061, 2)
        for s in SIDES:
            turbine((s * 0.156, -0.188, -0.036), 0.161, 9)
            for i in range(3):
                x = s * (0.061 + 0.097 * i)
                hose(
                    [(x, 0.157, 0.212), (x, 0.113, 0.314), (x, -0.116, 0.301), (x, -0.198, 0.175)],
                    0.029 if i != 1 else 0.037,
                    copper if i == 1 else glass,
                )
                cyl((x, -0.199, 0.199), 0.042, 0.075, paint, 2, 0.002, 14)
                ring((x, -0.198, 0.17), 0.04, 0.006, glow, 2, 16)
            plate((s * 0.309, -0.019, -0.009), (0.052, 0.192, 0.536), black, 0.008, 0.028, 0)
            k.dial((s * 0.335, -0.036, -0.037), 0.077, 0, s, True, 4, paint)
        k.marker((0, -0.183, -0.234), "CRYO", 0.187, 1, -1)
    elif tag == "twin_cell":
        for s in SIDES:
            x = 0.201 * s
            tank(x, -0.066, 0, 0.131, 0.568, glass, 6)
            for y in (-0.066, 0.01):
                k.ram((x + s * 0.141, y, -0.219), (x + s * 0.139, y, 0.244), 0.023, ivory)
            lead(x, -0.067, 0.296, s, red if s < 0 else rubber)
            for i in (-1, 1):
                plate((s * 0.101, -0.201, i * 0.146), (0.148, 0.067, 0.087), paint, 0.009, 0.021)
                bolt(s * 0.101, -0.237, i * 0.146, 1, -1, 0.012)
            k.dial((x, -0.197, 0), 0.079, 1, -1, True, 5)
        for z in (0.147, -0.147):
            plate((0, -0.059, z), (0.228, 0.299, 0.062), graphite, 0.004, 0.026, 2)
        # An insulating gap between the two discharge contacts.
        for i in (-1, 1):
            strut((i * 0.064, -0.119, 0.058 * i), (i * 0.028, -0.119, 0.04 * i), 0.028, brass)
        hose(
            [(-0.031, -0.119, -0.04), (0.006, -0.132, -0.017), (-0.022, -0.143, 0.004), (0.031, -0.119, 0.04)],
            0.007,
            light,
            False,
        )
    elif tag == "amethyst_coil":
        # Faceted quartz cylinder with exposed double helix winding.
        cyl((0, -0.057, 0.016), 0.182, 0.512, glass, 2, 0.004, 8)
        for i in range(8):
            a = i * tau / 8
            strut(
                (0.182 * cos(a), 0.182 * sin(a) - 0.057, -0.235),
                (0.182 * cos(a), 0.182 * sin(a) - 0.057, 0.246),
                0.012,
                glow,
                5,
            )
        for s in SIDES:
            k.spring(
                (0, -0.057, -0.211),
                (0, -0.057, 0.212),
                0.202 if s > 0 else 0.231,
                0.012,
                4 if s > 0 else 3,
                brass if s > 0 else trim,
            )
            z = 0.232 * s
            cyl((0, -0.057, z), 0.249, 0.071, black, 2, 0.006, 12)
            sleeve((0, -0.057, z), 0.24, 0.264, 0.044, paint, 2, 12, 0.003)
            k.flare((0, -0.057, s * (0.435 if s > 0 else 0.338)), (0, -0.057, 0.258 * s), 0.154, glass, 8)
            ring((0, -0.057, s * 0.268), 0.152, 0.009, glow, 2, 24)
            k.ram((s * 0.276, 0.048, -0.207), (s * 0.276, 0.048, 0.247), 0.049, ivory)
            k.dial((s * 0.251, -0.071, -0.176), 0.058, 0, s, True, 4)
            hose(
                [(s * 0.246, 0.037, 0.224), (s * 0.296, 0.016, 0.092), (s * 0.301, -0.023, -0.186)], 0.015, copper
            )
        k.marker((0, -0.324, 0.231), "QZ / 04", 0.164, 1, -1)
    else:
        # Copper winding on a spool, driven by a separate geared flywheel.
        for s in SIDES:
            x = s * 0.259
            cyl((x, -0.067, 0), 0.173, 0.043, ivory, 0, 0.004, 24)
            plate((x, 0.077, -0.004), (0.111, 0.218, 0.337), paint, 0.009, 0.039, 0)
            k.dial((s * 0.284, -0.071, 0), 0.103, 0, s, False, 7)
            lead(x, 0.038, 0.152, s, rubber if s < 0 else red)
        cyl((0, -0.067, 0), 0.12, 0.511, glass, 0, 0.002, 24)
        k.spring((-0.248, -0.067, 0), (0.248, -0.067, 0), 0.129, 0.013, 15)
        for i in (-1, 1):
            ring((i * 0.194, -0.067, 0), 0.131, 0.009, glow, 0, 28)
        plate((0, -0.116, -0.21), (0.585, 0.227, 0.106), black, 0.007, 0.026)
        k.hazard((0, -0.233, -0.214), 0.412, 0.069, 9, 1, -1)
        turbine((0, -0.206, 0.012), 0.097, 6)


def globe(pos, r, m=glass, segments=28):
    # Closed meridian with a small internal return. Tuck the poles into the
    # end bearings rather than stacking degenerate triangles at the tips.
    lathe(pos, [(r * cos(t), r * sin(t)) for t in [-1.546 + i * 3.092 / 14 for i in range(15)]], m, 2, segments)


def booster(tag):
    shoe()
    if tag == "signal_heart":
        plate((0, 0.037, 0.018), (0.561, 0.128, 0.503), ivory, 0.018, 0.056)
        # Patch-panel amplifier and concave microwave dish.
        lathe(
            (0, -0.061, 0.036),
            [
                (0.051, 0.059),
                (0.177, 0.03),
                (0.304, -0.067),
                (0.312, -0.101),
                (0.246, -0.064),
                (0.117, -0.011),
                (0.061, -0.01),
            ],
            accent,
            1,
            32,
        )
        ring((0, -0.157, 0.036), 0.309, 0.015, paint, 1, 32)
        for i in range(8):
            a = i * tau / 8
            hose(
                [
                    (r * cos(a), y, 0.036 + r * sin(a))
                    for r, y in ((0.061, -0.077), (0.191, -0.102), (0.3, -0.154))
                ],
                0.009,
                copper,
            )
            if i % 2:
                strut(
                    (0.255 * cos(a), -0.128, 0.036 + 0.255 * sin(a)),
                    (0.034 * cos(a), -0.292, 0.036 + 0.034 * sin(a)),
                    0.009,
                    trim,
                )
            bolt(0.308 * cos(a), -0.17, 0.036 + 0.308 * sin(a), 1, -1, 0.01)
            arc((0, -0.154, 0.036), 0.272, 0.284, a + 0.05, a + 0.646, 0.015, glow, 1, 7, 0)
        cyl((0, -0.287, 0.036), 0.067, 0.144, black, 1, 0.004, 16)
        k.dial((0, -0.358, 0.036), 0.058, 1, -1, True, 4)
        for s in SIDES:
            x = s * 0.274
            k.ram((x, 0.029, -0.221), (x, 0.024, 0.326 + 0.086 * s), 0.026, brass)
            k.dial((x, -0.038, -0.208), 0.056, 1, -1, False, 4)
        k.marker((0, -0.024, -0.214), "RELAY", 0.194, 1, -1)
    elif tag == "pulse_piston":
        globe((0, -0.065, 0.016), 0.207)
        for s in SIDES:
            x = 0.26 * s
            plate((x, 0.031, 0.009), (0.146, 0.205, 0.546), ivory, 0.011, 0.036)
            k.ram((x, -0.117, -0.246), (x, -0.117, 0.279), 0.073, brass)
            for z in (-0.256, 0.256):
                plate((x, -0.095, z), (0.187, 0.267, 0.092), paint, 0.006, 0.028, 2)
                k.dial((x, -0.228, z), 0.042, 1, -1, False, 0)
                strut((x, -0.09, z), (0.118 * s, -0.062, 0.741 * z), 0.029, trim)
            hose(
                [(x, -0.151, 0.093), (0.366 * s, -0.187, 0.067), (0.371 * s, -0.221, -0.083), (x, -0.198, -0.176)],
                0.018,
                rubber,
            )
            ring((0, -0.065, 0.016 + s * 0.089), 0.188, 0.011, glow, 2, 32)
        ring((0, -0.065, 0.016), 0.21, 0.017, paint, 2, 32)
        k.dial((0, -0.263, 0.016), 0.081, 1, -1, True, 6)
        k.spring((-0.181, 0.014, -0.259), (0.181, 0.014, -0.259), 0.041, 0.009, 9)
    elif tag == "overclock_core":
        # Cast turbo snail and braided oil line.
        cyl((-0.044, -0.023, 0.003), 0.243, 0.287, ivory, 1, 0.006, 28)
        turret = (-0.044, -0.204, 0.003)
        turbine(turret, 0.21, 11)
        for i in range(16):
            a = i * tau / 16
            r = 0.237 + 0.037 * i / 16
            arc(
                (-0.044, -0.087, 0.003),
                r - 0.053,
                r + 0.042,
                a,
                a + 0.419,
                0.169,
                paint if i % 4 else trim,
                1,
                4,
                0.004,
            )
        plate((0.174, -0.063, -0.186), (0.333, 0.252, 0.174), ivory, 0.011, 0.053)
        sleeve((0.31, -0.063, -0.186), 0.074, 0.103, 0.103, trim, 0, 24, 0.004)
        plate((0.223, -0.08, 0.188), (0.198, 0.208, 0.229), paint, 0.012, 0.039)
        meter(0.223, -0.2, 0.213, 0.081, True)
        for i in range(3):
            hose(
                [
                    (-0.268, 0.038, 0.086),
                    (-0.205 + 0.017 * i, -0.081, 0.33),
                    (0.038, -0.082 + 0.05 * i, 0.353),
                    (0.184, -0.127 + 0.047 * i, 0.258),
                ],
                0.015,
                copper if i == 1 else rubber,
            )
        k.hazard((0.261, -0.194, -0.183), 0.115, 0.076, 3, 1, -1)
    else:
        # Shrouded redline tachometer surrounded by a big rev counter.
        plate((0, -0.01, 0.015), (0.621, 0.318, 0.571), black, 0.016, 0.117)
        for s in SIDES:
            tank(0.294 * s, -0.062, 0.013, 0.074, 0.444, paint, 4)
            lead(s * 0.236, -0.032, 0.254, s, red if s < 0 else rubber)
        cyl((0, -0.18, 0.061), 0.226, 0.111, ivory, 1, 0.009, 28)
        r = 0.219
        for i in range(20):
            t = -0.244 * pi + i * pi * 1.49 / 20
            arc((0, -0.239, 0.061), r - 0.047, r, t, t + 0.194, 0.023, glow if i < 5 else accent, 1, 3, 0.001)
        meter(0, -0.223, 0.061, 0.164, True)
        k.vent((0, -0.173, -0.189), 0.351, 0.102, 3, 1, -1, trim, True)
        k.marker((0, -0.193, -0.102), "MAX", 0.124, 1, -1)


def glassworks(tag):
    shoe(0.548, 0.524)
    lid(-0.236, 0.652, 0.376)
    if tag == "thunder_dynamo":
        # Capacitors step up towards the lighter spark gap and top load.
        for i in range(5):
            r = 0.217 - 0.025 * i
            z = -0.148 + 0.089 * i
            cyl((0, -0.054, z), r, 0.103, glass, 2, 0.006, 20)
            ring((0, -0.054, z), r, 0.018, copper, 2, 28)
            ring((0, -0.054, z + 0.029), r * 0.963, 0.008, glow, 2, 24)
            cyl((0, -0.054, z - 0.041), r + 0.016, 0.022, paint if i % 2 else graphite, 2, 0.003, 18)
        globe((0, -0.054, 0.292), 0.127, trim)
        ring((0, -0.054, 0.292), 0.128, 0.009, glow, 2, 32)
        for s in SIDES:
            x = 0.254 * s
            k.ram((x, -0.073, -0.236), (x, -0.071, 0.217), 0.044, brass)
            k.spring((x, -0.073, -0.139), (x, -0.071, 0.081), 0.045, 0.008, 7)
            hose(
                [
                    (x, -0.071, 0.188),
                    (0.219 * s, -0.062, 0.273),
                    (0.201 * s, -0.09, 0.249),
                    (0.18 * s, -0.082, 0.302),
                    (0.114 * s, -0.061, 0.334),
                ],
                0.006,
                light,
                False,
            )
            k.dial((x, -0.107, -0.178), 0.056, 1, -1, True)
        k.marker((0, -0.241, -0.236), "AC / 04", 0.212, 1, -1)
        return
    if tag == "stormheart":
        # Lightning filaments branch across the outside of the glass.
        globe((0, -0.067, 0.035), 0.275)
        for i in range(9):
            a = i * tau / 9
            path = []
            for j in range(9):
                t = -1.33 + j * 0.315
                u = a + 0.118 * sin(1.81 * i + j * 2.21)
                path.append((0.281 * cos(u) * cos(t), -0.067 + 0.281 * sin(u) * cos(t), 0.035 + 0.281 * sin(t)))
            hose(path, 0.006, light if i % 3 == 1 else glow, False)
            if i % 3 == 0:
                x, y, z = path[3]
                hose(
                    [(x, y, z), (x + 0.029, y - 0.016, z - 0.054), (x + 0.046, y - 0.013, z - 0.041)],
                    0.004,
                    glow,
                    False,
                )
        ring((0, -0.067, 0.035), 0.282, 0.013, brass, 2, 36)
        ring((0, -0.067, 0.035), 0.288, 0.015, trim, 0, 36)
        cyl((0, -0.067, 0.317), 0.121, 0.061, paint, 2, 0.004, 16)
        k.dial((0, -0.067, 0.344), 0.091, 2, 1, True, 5)
        for s in SIDES:
            k.ram((0.252 * s, -0.083, -0.24), (0.299 * s, -0.061, 0.099), 0.034, brass)
            k.dial((0.272 * s, -0.063, 0.036), 0.068, 0, s, False, 5)
            strut((0.25 * s, -0.026, 0.143), (0.075 * s, -0.064, 0.321), 0.013, copper)
        k.marker((0, -0.239, -0.234), "HV / 05", 0.209, 1, -1)
        return
    if tag == "geode_core":
        # Crystal shards grow out of fractured rock. Each crystal has a
        # shaded central section and contrasting bevel facets at both ends.
        for i, (x, y, z, r) in enumerate(
            [
                (0, -0.063, 0.396, 0.114),
                (-0.231, -0.161, 0.247, 0.076),
                (0.233, -0.108, 0.32, 0.082),
                (-0.054, -0.234, 0.223, 0.07),
                (0.149, -0.263, 0.124, 0.069),
                (-0.329, -0.071, 0.104, 0.068),
                (0.327, -0.143, 0.037, 0.052),
                (-0.198, -0.285, 0.026, 0.062),
            ]
        ):
            root = (x * 0.47, -0.053, -0.216)
            shoulder = (x * 0.91, y - 0.01, z - r * 1.31)
            strut(root, shoulder, r, glass if i % 3 != 2 else paint, 6)
            k.flare((x, y, z), shoulder, r, glow if i % 3 == 1 else trim, 6)
            strut(
                (root[0], root[1] - r * 0.82, root[2]),
                (shoulder[0], shoulder[1] - r * 0.82, shoulder[2]),
                r * 0.187,
                glow,
                4,
            )
        for i in range(9):
            a = tau * i / 9
            k.flare(
                (0.294 * cos(a), -0.034 + 0.214 * sin(a), -0.034 + 0.048 * sin(i * 3.684)),
                (0.196 * cos(a), -0.045 + 0.119 * sin(a), -0.209),
                0.089,
                graphite if i % 2 else ivory,
                5,
            )
        k.dial((0, -0.228, -0.217), 0.072, 1, -1, True, 5, paint)
        for s in SIDES:
            # Impact locks on the outer shards, with brace cylinders.
            k.ram((0.214 * s, -0.19, -0.233), (0.301 * s, -0.13, 0.084), 0.036, brass)
            plate((0.284 * s, -0.116, 0.055), (0.088, 0.12, 0.064), paint, 0.005, 0.024, 2, rot=(0, 0.261 * s, 0))
            k.dial((0.286 * s, -0.169, 0.051), 0.044, 1, -1, False, 4)
            k.dial((0.238 * s, -0.207, -0.185), 0.049, 1, -1, True, 3)
            hose(
                [
                    (0.225 * s, -0.168, -0.225),
                    (0.325 * s, -0.156, -0.167),
                    (0.344 * s, -0.126, 0.014),
                    (0.302 * s, -0.123, 0.044),
                ],
                0.013,
                copper,
            )
            for i in range(3):
                a = (0.242 + 0.43 * i) * s - pi * 0.5
                arc(
                    (0, -0.053, -0.135),
                    0.251,
                    0.267,
                    a - 0.167,
                    a + 0.167,
                    0.07,
                    brass if i != 1 else trim,
                    2,
                    3,
                    0.002,
                )
    else:
        # Three-axis levitation cradle. The suspended prism tumbles on its
        # own shaft, leaving clear air between its corners and the frame.
        for s in SIDES:
            k.ram((0.241 * s, -0.061, -0.24), (0.298 * s, -0.071, 0.196), 0.04, brass)
            k.dial((0.257 * s, -0.061, 0.04), 0.081, 0, s, True, 6, paint)
        sleeve((0, -0.063, 0.037), 0.251, 0.276, 0.069, paint, 1, 8, 0.004)
        ring((0, -0.063, 0.037), 0.231, 0.009, glow, 1, 32)
        for i in range(8):
            t = (i + 0.5) * tau / 8
            bolt(0.244 * cos(t), -0.098, 0.037 + 0.244 * sin(t), 1, -1, 0.011)
        mount(joint("RotorZPrism", (0, -0.063, 0.037)))
        for s in SIDES:
            k.flare((0, 0, 0.205 * s), (0, 0, 0.006 * s), 0.161, glass if s < 0 else paint, 5)
            for i in range(5):
                a = tau * i / 5
                strut(
                    (0.161 * cos(a), 0.161 * sin(a), s * 0.006),
                    (0, 0, 0.205 * s),
                    0.008,
                    glow if s > 0 else trim,
                    6,
                )
        cyl((0, 0, 0), 0.171, 0.024, glow, 2, 0, 5)
        mount()


def star(tag):
    """Backlit annular reactors. The support yoke remains fixed to the body."""
    shoe(0.556, 0.526)
    for s in SIDES:
        x = 0.288 * s
        plate((x, 0.013, 0.015), (0.092, 0.218, 0.382), ivory, 0.011, 0.041, 0)
        k.dial((x + s * 0.044, -0.025, 0.016), 0.103, 0, s, True, 5)
        k.ram((s * 0.155, 0.043, -0.22), (x, -0.019, -0.148), 0.036, brass)
        hose(
            [
                (s * 0.202, 0.101, 0.176),
                (s * 0.325, 0.063, 0.284),
                (s * 0.392, -0.053, 0.18),
                (s * 0.342, -0.021, 0.052),
            ],
            0.018,
            copper,
        )
    if tag == "sunken_star":
        globe((0, -0.087, 0.021), 0.103, glow)
        # A water-worn brass diving cage holds a spiked radial star.
        for i in range(8):
            t = i * tau / 8
            k.flare(
                (0.194 * cos(t), -0.086, 0.021 + 0.194 * sin(t)),
                (0.054 * cos(t), -0.086, 0.021 + 0.054 * sin(t)),
                0.044,
                light if i % 2 else brass,
                4,
            )
        for r, m in ((0.275, black), (0.294, brass)):
            ring((0, -0.087, 0.021), r, 0.014, m, 1, 36)
        for i in range(8):
            t = (i + 0.5) * tau / 8
            k.dial((0.288 * cos(t), -0.096, 0.021 + 0.288 * sin(t)), 0.042, 1, -1, i % 2 == 0, 0, paint)
        mount(joint("RotorZGyro", (0, -0.087, 0.021)))
        sleeve((0, 0, 0), 0.224, 0.242, 0.033, trim, 0, 32, 0.002)
        ring((0, 0, 0), 0.251, 0.009, glow, 0, 32)
        for s in SIDES:
            cyl((0, 0, s * 0.251), 0.037, 0.057, brass, 2, 0.003, 12)
        mount()
    elif tag == "ouroboros_core":
        globe((0, -0.067, 0.01), 0.141, glass)
        for i in range(6):
            t = i * tau / 6
            k.flare((0.19 * cos(t), -0.201, 0.01 + 0.19 * sin(t)), (0, -0.213, 0.01), 0.047, glow, 4)
        k.dial((0, -0.216, 0.01), 0.068, 1, -1, True, 4)
        # Overlapping articulated scales lead to a mechanical jaw. The
        # head points down and grips the first, thinnest link in its teeth.
        ring((0, -0.103, 0.01), 0.258, 0.043, graphite, 1, 36)
        for i in range(21):
            t = i * tau / 23
            w = 0.041 + 0.033 * i / 20
            arc(
                (0, -0.13, 0.01), 0.255 - w, 0.255 + w, t, t + 0.219, 0.107, paint if i % 3 else ivory, 1, 4, 0.003
            )
            bolt(0.25 * cos(t + 0.11), -0.184, 0.01 + 0.25 * sin(t + 0.11), 1, -1, 0.013)
            arc((0, -0.127, 0.01), 0.249 + w, 0.261 + w, t + 0.048, t + 0.18, 0.125, brass, 1, 3, 0.003)
        prism(
            (0.217, -0.154, -0.09),
            [(-0.084, -0.059), (0.044, -0.11), (0.119, -0.011), (0.066, 0.135), (-0.024, 0.092)],
            0.139,
            paint,
            0.008,
        )
        k.dial((0.259, -0.226, -0.102), 0.041, 1, -1, True)
        for x in (0.213, 0.29):
            k.flare((x, -0.227, 0.085), (x, -0.209, -0.043), 0.024, ceramic, 5)
    else:
        eclipse = tag == "eclipse_engine"
        sleeve((0, -0.058, 0.011), 0.254, 0.32, 0.165, black, 1, 36, 0.007)
        globe((0, -0.103, 0.01), 0.159 if eclipse else 0.099, rubber)
        for j in range(3):
            r = (0.169 if eclipse else 0.115) + j * 0.032
            ring((0, -0.156 + j * 0.012, 0.01), r, 0.008, glow if j != 1 else brass, 1, 40)
        # Fix the service panel. Only the segmented accretion disc spins.
        k.marker((0, -0.147, -0.266), "SOL / 6" if eclipse else "VOID / 5", 0.188, 1, -1)
        for i in range(12):
            t = tau * i / 12
            arc(
                (0, -0.073, 0.011),
                0.298,
                0.335,
                t + 0.059,
                t + 0.428,
                0.189,
                paint if i % 3 else ivory,
                1,
                6,
                0.004,
            )
            bolt(0.312 * cos(t + 0.246), -0.168, 0.011 + 0.312 * sin(t + 0.246), 1, -1, 0.013)
            if eclipse:
                k.flare(
                    ((0.465 if i % 2 else 0.407) * cos(t), -0.056, 0.011 + (0.465 if i % 2 else 0.407) * sin(t)),
                    (0.313 * cos(t), -0.061, 0.011 + 0.313 * sin(t)),
                    0.029,
                    brass,
                    6,
                )
        if eclipse:
            for s in SIDES:
                t = pi if s < 0 else 0
                arc((0, -0.21, 0.011), 0.348, 0.378, t - 0.434, t + 0.434, 0.05, brass, 1, 8, 0.004)
                arc((0, -0.238, 0.011), 0.353, 0.368, t - 0.304, t + 0.304, 0.009, glow, 1, 8, 0)
                strut((s * 0.354, -0.206, 0.011), (s * 0.322, -0.081, 0.011), 0.027, black)
            arc((0, -0.248, 0.013), 0.114, 0.127, 0.147, pi - 0.324, 0.022, brass, 1, 22, 0.002)
            arc((0, -0.261, 0.013), 0.116, 0.122, 0.213, pi - 0.449, 0.01, glow, 1, 22, 0)
        mount(joint("RotorYDisc", (0, -0.181, 0.01)))
        for i in range(9 if eclipse else 6):
            t = tau * i / (9 if eclipse else 6)
            if eclipse:
                pts = [
                    (r * cos(t + a), r * sin(t + a))
                    for r, a in ((0.179, 0), (0.251, 0.15), (0.294, 0.351), (0.224, 0.239), (0.19, 0.289))
                ]
                prism((0, 0, 0), pts, 0.019, glow, 0.002, 1)
            else:
                hose(
                    [
                        (r * cos(t + a), 0.015 * sin(a * 4), r * sin(t + a))
                        for r, a in ((0.108, 0), (0.164, 0.29), (0.216, 0.416), (0.245, 0.715), (0.26, 1.012))
                    ],
                    0.012,
                    glow,
                )
                arc((0, 0, 0), 0.26, 0.273, t + 0.324, t + 0.793, 0.021, brass, 1, 8, 0.002)
        mount()
