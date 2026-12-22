"""BC-18. Replaceable cells, insulated busbars, shrouded cooling fan."""

from workshop import (
    accent,
    black,
    bolt,
    brass,
    ceramic,
    copper,
    cos,
    cyl,
    glass,
    glow,
    graphite,
    hose,
    ivory,
    joint,
    mount,
    paint,
    plate,
    prism,
    red,
    ring,
    rubber,
    sin,
    sleeve,
    stencil,
    strut,
    tau,
    trim,
)


def build():
    # Decks lock three vertical cylindrical cells into the docking shoe.
    plate((0, 0.164, 0.004), (0.646, 0.176, 0.612), black, 0.018, 0.079)
    plate((0, -0.006, 0.005), (0.336, 0.372, 0.641), graphite, 0.015, 0.058)
    for z in (-0.259, 0.267):
        plate((0, 0, z), (0.743, 0.432, 0.096), rubber, 0.011, 0.065, 2)
        plate((0, -0.013, z), (0.719, 0.452, 0.066), ivory, 0.009, 0.068, 2)
    for i in (-1, 0, 1):
        x = 0.228 * i
        cyl((x, -0.037, 0.004), 0.114, 0.49, accent, 2, 0.003, 24)
        cyl((x, -0.037, 0.004), 0.118, 0.388, glass, 2, 0, 24)
        for k in range(-3, 4):
            cyl((x, -0.037, 0.004 + k * 0.053), 0.12, 0.033, glow, 2, 0, 20)
        for z in (-0.188, 0.19):
            cyl((x, -0.037, z), 0.129, 0.051, graphite, 2, 0.004, 20)
            cyl((x, -0.037, z), 0.131, 0.014, copper, 2, 0, 20)
        cyl((x, -0.037, 0.31), 0.089, 0.046, black, 2, 0.003, 16)
        cyl((x, -0.037, 0.34), 0.055, 0.024, copper, 2, 0.002, 12)
        cyl((x, -0.037, 0.355), 0.034, 0.014, trim, 2, 0, 6)
    for side in (-1, 1):
        # Amber roll cage along the outer edge of each cell.
        x = 0.314 * side
        plate((x, -0.154, 0.007), (0.069, 0.092, 0.484), black, 0.008, 0.021, 2)
        plate((x, -0.195, 0.007), (0.064, 0.054, 0.454), paint, 0.007, 0.017)
        for z in (-0.173, 0.178):
            bolt(x, -0.222, z, 1, -1, 0.012)
        plate((side * 0.224, -0.168, -0.001), (0.096, 0.027, 0.35), graphite, 0.005, 0.025)
        plate((side * 0.224, -0.184, -0.001), (0.066, 0.013, 0.311), glass, 0.004, 0.016)
        for k in range(-3, 4):
            plate((side * 0.224, -0.194, 0.041 * k), (0.057, 0.012, 0.028), glow, 0.003, 0.006)
        for z in (-0.26, 0.269):
            bolt(0.265 * side, -0.239, z, 1, -1, 0.011)
        # Braided return and a vermilion high-current lead.
        hose(
            [
                (side * 0.23, -0.037, 0.352),
                (side * 0.282, -0.04, 0.4),
                (side * 0.342, 0.028, 0.381),
                (side * 0.323, 0.183, 0.301),
            ],
            0.02,
            red if side > 0 else rubber,
        )
        hose(
            [
                (side * 0.35, 0.064, 0.204),
                (side * 0.395, 0.046, 0.096),
                (side * 0.392, 0.066, -0.091),
                (side * 0.337, 0.071, -0.204),
            ],
            0.017,
            black,
        )
        hose(
            [
                (side * 0.32, 0.017, 0.217),
                (side * 0.377, -0.016, 0.121),
                (side * 0.372, -0.008, -0.11),
                (side * 0.32, 0.008, -0.211),
            ],
            0.011,
            copper,
        )
        hose(
            [
                (side * 0.227, -0.037, -0.253),
                (side * 0.217, -0.024, -0.338),
                (side * 0.152, 0.089, -0.38),
                (side * 0.084, 0.178, -0.287),
            ],
            0.025,
            rubber,
        )
        plate((side * 0.338, 0.098, 0), (0.06, 0.141, 0.286), paint, 0.008, 0.024, 0)
        for z in (-0.103, 0.103):
            bolt(side * 0.369, 0.098, z, 0, side, 0.012)
    hose([(0, -0.037, 0.344), (0.014, -0.006, 0.398), (0, 0.117, 0.421), (0, 0.199, 0.283)], 0.027, rubber)
    # Centre spine has the service label, fan and bright charge indicator.
    plate((0, -0.208, 0.01), (0.35, 0.118, 0.599), black, 0.013, 0.057)
    plate((0, -0.262, 0.012), (0.321, 0.054, 0.555), paint, 0.008, 0.048)
    plate((0, -0.289, 0.199), (0.252, 0.012, 0.074), graphite, 0.003, 0.015)
    stencil("BC   /   18", (0, -0.296, 0.198), 0.068, ceramic, "rear")
    plate((0, -0.292, -0.19), (0.246, 0.021, 0.055), rubber, 0.005, 0.012)
    for k in range(-2, 3):
        plate((0.043 * k, -0.304, -0.19), (0.032, 0.009, 0.033), glow, 0.002, 0.005)
    for side in (-1, 1):
        for z in (-0.122, 0.138):
            bolt(side * 0.123, -0.29, z, 1, -1, 0.01)
    cyl((0, -0.286, -0.006), 0.144, 0.023, rubber, 1, 0, 28)
    sleeve((0, -0.306, -0.006), 0.119, 0.143, 0.046, accent, 1, 32, 0.002)
    ring((0, -0.328, -0.006), 0.133, 0.005, copper, 1, 28)
    cyl((0, -0.342, -0.006), 0.051, 0.021, graphite, 1, 0.002, 16)
    cyl((0, -0.354, -0.006), 0.026, 0.014, brass, 1, 0, 8)
    for i in range(3):
        a = tau * i / 3
        strut((0, -0.335, -0.006), (0.14 * cos(a), -0.335, -0.006 + 0.14 * sin(a)), 0.007, graphite, 8)
    # Rotor is recessed behind an independently stationary safety grille.
    mount(joint("Fan", (0, -0.314, -0.006)))
    cyl((0, 0, 0), 0.043, 0.033, accent, 1, 0, 16)
    for k in range(8):
        a = tau * k / 8
        prism(
            (0, 0, 0),
            [(0.034, -0.007), (0.056, -0.029), (0.111, -0.025), (0.114, 0.015), (0.083, 0.028), (0.041, 0.017)],
            0.01,
            trim,
            0,
            1,
            rot=(0, a, 0),
        )
