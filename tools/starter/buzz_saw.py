"""BS-14. Carbide rip teeth around an open-web cutter. Blade axis is X."""

from weapon_mount import coupling
from workshop import (
    accent,
    arc,
    black,
    bolt,
    ceramic,
    copper,
    cos,
    cyl,
    graphite,
    hose,
    ivory,
    joint,
    mount,
    paint,
    pi,
    plate,
    prism,
    red,
    rubber,
    sin,
    sleeve,
    stencil,
    strut,
    tau,
    trim,
)


def cutting_disk():
    mount(joint("Blade", (0, 0.85, 0)))
    cyl((0, 0, 0), 0.21, 0.043, graphite, 0, 0.002, 32)
    sleeve((0, 0, 0), 0.323, 0.455, 0.036, accent, 0, 56, 0.002)
    for side in (-1, 1):
        sleeve((0.019 * side, 0, 0), 0.368, 0.411, 0.004, trim, 0, 48, 0)
        sleeve((0.019 * side, 0, 0), 0.349, 0.355, 0.005, graphite, 0, 48, 0)
        sleeve((0.022 * side, 0, 0), 0.174, 0.201, 0.006, copper, 0, 32, 0)
    # Swept vanes and through-holes keep the blade legible as it spins.
    for i in range(8):
        a = i * pi / 4
        prism(
            (0, 0, 0),
            [(0.167, -0.091), (0.191, 0.059), (0.344, 0.034), (0.368, -0.092), (0.261, -0.039)],
            0.039,
            accent,
            0.002,
            0,
            rot=(a, 0, 0),
        )
        for side in (-1, 1):
            cyl((side * 0.021, 0.31 * cos(a), 0.31 * sin(a)), 0.017, 0.005, graphite, 0, 0, 10)
    for i in range(20):
        a = tau * i / 20
        # Long gullets with a cutting edge tipped in brighter steel.
        tooth = [
            (0.43, -0.076),
            (0.488, -0.038),
            (0.542, 0.058),
            (0.535, 0.084),
            (0.48, 0.036),
            (0.446, 0.062),
            (0.418, 0.02),
        ]
        prism((0, 0, 0), tooth, 0.041, trim, 0.002, 0, rot=(a, 0, 0))
        tip = [(0.494, 0.043), (0.534, 0.033), (0.552, 0.067), (0.553, 0.097)]
        prism((0, 0, 0), tip, 0.056, ceramic, 0.002, 0, rot=(a, 0, 0))
        for side in (-1, 1):
            cyl((0.021 * side, 0.421 * cos(a), 0.421 * sin(a)), 0.011, 0.005, graphite, 0, 0, 8)


def build():
    coupling("BS-14")
    joint("Muzzle", (0, 0.9, 0))
    plate((0, 0.248, 0), (0.321, 0.177, 0.297), black, 0.009, 0.032)
    cyl((0, 0.85, 0), 0.109, 0.312, graphite, 0, 0, 24)
    # A rolled half guard sits clear of the swept volume of the teeth.
    center = (0, 0.85, 0)
    arc(center, 0.571, 0.601, 0.922, 3.581, 0.175, black, 0, 29)
    arc(center, 0.597, 0.618, 0.95, 3.55, 0.153, paint, 0, 29)
    for side in (-1, 1):
        x = 0.091 * side
        arc((x, 0.85, 0), 0.447, 0.615, 0.965, 3.559, 0.035, paint, 0, 28)
        arc((0.108 * side, 0.85, 0), 0.441, 0.472, 0.967, 3.559, 0.015, graphite, 0, 28, 0)
        arc((0.108 * side, 0.85, 0), 0.582, 0.607, 0.973, 3.526, 0.016, ivory, 0, 28, 0)
        for a in (1.083, 1.99, 2.52, 3.391):
            bolt(0.111 * side, 0.85 + 0.528 * cos(a), 0.528 * sin(a), 0, side, 0.016)
        for k in range(6):
            a = 1.24 + k * 0.107
            prism(
                (0.111 * side, 0.85, 0),
                [(0.48, -0.03), (0.48, 0.003), (0.581, 0.021), (0.581, -0.012)],
                0.004,
                black,
                0,
                0,
                rot=(a, 0, 0),
            )
        # Front and back straps plus mounting screws on the motor plates.
        brace = [
            (0.141, 0.086),
            (0.182, 0.154),
            (0.342, 0.133),
            (0.688, 0.071),
            (0.806, 0.128),
            (0.863, 0.098),
            (0.856, -0.108),
            (0.418, -0.113),
            (0.292, -0.153),
            (0.16, -0.143),
        ]
        prism((side * 0.134, 0, 0), brace, 0.064, black, 0.009, 0)
        prism(
            (side * 0.169, 0, 0),
            [(0.228, 0.09), (0.642, 0.036), (0.744, -0.069), (0.282, -0.08)],
            0.02,
            ivory,
            0.005,
            0,
        )
        plate((side * 0.18, 0.454, -0.013), (0.004, 0.227, 0.053), graphite, 0, 0.012, 0)
        stencil("DANGER", (side * 0.184, 0.454, -0.013), 0.053, ceramic, "side" if side > 0 else "other")
        for y in (0.27, 0.61):
            bolt(side * 0.179, y, -0.018, 0, side, 0.014)
        # Brake caliper and external hose up to the shield.
        strut((side * 0.124, 0.456, 0.082), (side * 0.124, 0.635, 0.409), 0.035, accent)
        strut((side * 0.125, 0.493, 0.154), (side * 0.125, 0.587, 0.31), 0.046, rubber)
        plate((side * 0.123, 0.631, 0.421), (0.047, 0.144, 0.112), black, 0.006, 0.019, 0, rot=(0.431, 0, 0))
        hose(
            [
                (side * 0.137, 0.242, 0.097),
                (side * 0.149, 0.341, 0.252),
                (side * 0.152, 0.53, 0.37),
                (side * 0.142, 0.636, 0.44),
            ],
            0.018,
            red,
        )
        hose(
            [
                (side * 0.145, 0.217, -0.109),
                (side * 0.16, 0.331, -0.19),
                (side * 0.145, 0.674, -0.15),
                (side * 0.138, 0.829, -0.076),
            ],
            0.021,
            rubber,
        )
        for x, r, d, m in [
            (0.144, 0.156, 0.071, black),
            (0.184, 0.139, 0.05, accent),
            (0.207, 0.107, 0.028, rubber),
            (0.224, 0.081, 0.027, paint),
            (0.241, 0.043, 0.017, graphite),
        ]:
            cyl((x * side, 0.85, 0), r, d, m, 0, 0.002, 20 if r > 0.06 else 8)
        for i in range(6):
            a = tau * i / 6
            bolt(side * 0.209, 0.85 + 0.121 * cos(a), 0.121 * sin(a), 0, side, 0.011)
        cyl((0.254 * side, 0.85, 0), 0.027, 0.015, trim, 0, 0, 6)
    cutting_disk()
