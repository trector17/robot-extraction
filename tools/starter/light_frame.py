"""LF-07. Clamshell over an exposed ladder frame with full-width trunnions."""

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
    pi,
    plate,
    prism,
    red,
    ring,
    rubber,
    sin,
    stencil,
    strut,
    yellow,
)


def build():
    # A narrower waist leaves the steering and suspension links visible.
    prism(
        (0, 0, 0),
        [
            (-0.335, -0.444),
            (0.335, -0.444),
            (0.532, -0.213),
            (0.532, 0.291),
            (0.406, 0.433),
            (-0.406, 0.433),
            (-0.532, 0.291),
            (-0.532, -0.213),
        ],
        0.807,
        black,
        0.028,
    )
    plate((0, 0, -0.424), (0.81, 0.735, 0.117), rubber, 0.018, 0.104, 2)
    cyl((0, 0, -0.477), 0.363, 0.057, accent, 2, 0.005, 24)
    plate((0, 0.024, 0.414), (1.02, 0.827, 0.088), ivory, 0.017, 0.133, 2)
    plate((0, -0.281, 0.459), (0.776, 0.284, 0.04), black, 0.008, 0.054, 2)
    plate((0, -0.281, 0.478), (0.719, 0.252, 0.023), ivory, 0.006, 0.046, 2)
    for r, z, d, m in [
        (0.285, 0.446, 0.052, rubber),
        (0.242, 0.47, 0.041, accent),
        (0.207, 0.489, 0.032, black),
        (0.166, 0.499, 0.027, brass),
    ]:
        cyl((0, 0.12, z), r, d, m, 2, 0.002, 32)
    # Wrapped central apron, inset radiator and recessed number panel.
    plate((0, 0.401, 0.055), (0.927, 0.142, 0.752), rubber, 0.023, 0.108)
    plate((0, 0.465, 0.187), (0.759, 0.07, 0.495), ivory, 0.013, 0.071)
    plate((0, 0.504, 0.068), (0.615, 0.037, 0.241), graphite, 0.009, 0.043)
    plate((0, 0.525, 0.068), (0.565, 0.022, 0.209), rubber, 0.006, 0.036)
    for i in range(-3, 4):
        plate((i * 0.067, 0.538, 0.064), (0.011, 0.007, 0.181), accent, 0)
    for k in range(4):
        plate((0, 0.548, -0.006 + k * 0.047), (0.502, 0.024, 0.019), accent, 0.003, 0.007, 1, rot=(0.22, 0, 0))
    # The field IFF ring nests in a machined recess in the centre.
    for r, y, d, m in [
        (0.142, 0.51, 0.049, black),
        (0.119, 0.539, 0.027, accent),
        (0.099, 0.553, 0.021, graphite),
        (0.079, 0.563, 0.014, glass),
    ]:
        cyl((0, y, 0.298), r, d, m, 1, 0.002, 28)
    ring((0, 0.568, 0.298), 0.071, 0.005, brass, seg=24)
    for k in range(6):
        a = k * pi / 3
        bolt(0.128 * cos(a), 0.535, 0.298 + 0.128 * sin(a), r=0.009)
    # Amber front bumper; centre reserved for the player's own hull number.
    plate((0, 0.457, -0.194), (0.886, 0.148, 0.265), black, 0.014, 0.073)
    plate((0, 0.519, -0.196), (0.836, 0.085, 0.23), paint, 0.013, 0.063)
    plate((0, 0.562, -0.196), (0.429, 0.023, 0.161), graphite, 0.005, 0.033)
    plate((0, 0.575, -0.196), (0.404, 0.009, 0.137), rubber, 0.002, 0.025)
    plate((0, 0.337, -0.358), (0.561, 0.089, 0.109), accent, 0.01, 0.034)
    for i in range(-4, 5):
        plate((0.053 * i, 0.389, -0.357), (0.032, 0.014, 0.065), rubber, 0.002, 0.011)
    for side in (-1, 1):
        # Split cheek plates, angled rub rails and armoured shoulders.
        p = [
            (0.258, 0.389),
            (0.389, 0.425),
            (0.527, 0.315),
            (0.55, 0.056),
            (0.476, -0.194),
            (0.357, -0.157),
            (0.314, -0.015),
            (0.342, 0.193),
        ]
        prism((0, 0.431, 0), [(side * x, z) for x, z in p], 0.137, ivory, 0.013)
        p = [
            (0.354, 0.31),
            (0.397, 0.33),
            (0.472, 0.268),
            (0.48, 0.067),
            (0.44, -0.066),
            (0.382, -0.05),
            (0.389, 0.19),
        ]
        prism((0, 0.502, 0), [(side * x, z) for x, z in p], 0.025, paint, 0.006)
        for z in (0.247, -0.008):
            bolt(side * 0.423, 0.515, z, r=0.016)
        plate((side * 0.237, 0.514, 0.296), (0.129, 0.037, 0.067), black, 0.007, 0.016)
        plate((side * 0.237, 0.534, 0.296), (0.103, 0.015, 0.034), glow, 0.004, 0.009)
        for j in (-1, 0, 1):
            plate(
                (side * (0.30 + j * 0.044), 0.562, -0.196),
                (0.025, 0.003, 0.124),
                rubber,
                0,
                rot=(0, -0.31 * side, 0),
            )
        for z in (-0.26, -0.132):
            bolt(side * 0.226, 0.561, z, r=0.011)
        # Hardened bearing and cross-shaft mate with both legacy and new arms.
        cyl((side * 0.547, 0.001, 0.017), 0.234, 0.171, graphite, 0, 0.004, 24)
        cyl((side * 0.633, 0, 0), 0.171, 0.101, accent, 0, 0.004, 18)
        cyl((side * 0.694, 0, 0), 0.151, 0.083, rubber, 0, 0, 20)
        ring((side * 0.674, 0, 0), 0.139, 0.018, copper, 0, 20)
        plate((side * 0.517, -0.211, 0.113), (0.144, 0.391, 0.516), black, 0.014, 0.065, 0)
        # The sloped pauldron is a folded, tapered shell, furthest out at
        # the top. Its outboard face doubles as an emblem mounting plate.
        p = [
            (0.416, 0.196),
            (0.448, 0.392),
            (0.522, 0.479),
            (0.715, 0.49),
            (0.811, 0.392),
            (0.811, 0.215),
            (0.762, 0.171),
            (0.592, 0.225),
        ]
        prism((0, -0.013, 0), [(side * x, z) for x, z in p], 0.636, rubber, 0.013)
        p = [
            (0.432, 0.297),
            (0.478, 0.432),
            (0.539, 0.501),
            (0.721, 0.512),
            (0.844, 0.402),
            (0.844, 0.214),
            (0.782, 0.176),
            (0.736, 0.215),
            (0.706, 0.29),
        ]
        prism((0, -0.013, 0), [(side * x, z) for x, z in p], 0.683, ivory, 0.014)
        plate((side * 0.632, -0.015, 0.51), (0.169, 0.572, 0.021), paint, 0.005, 0.033, 2)
        for i in (-1, 1):
            bolt(side * 0.633, i * 0.229, 0.521, 2, 1, 0.012)
        # Fore and aft ventilation slots, rubber bump strips.
        for facing in (-1, 1):
            y = -0.013 + 0.343 * facing
            plate((side * 0.639, y, 0.39), (0.252, 0.012, 0.088), black, 0.003, 0.019)
            for i in range(-2, 3):
                plate(
                    (side * (0.64 + i * 0.041), y + 0.008 * facing, 0.389),
                    (0.014, 0.009, 0.061),
                    accent,
                    0.002,
                    rot=(0, side * 0.28, 0),
                )
            bolt(side * 0.791, y, 0.289, 1, facing, 0.013)
        plate((side * 0.844, -0.015, 0.308), (0.025, 0.536, 0.201), black, 0.007, 0.039, 0)
        plate((side * 0.858, -0.015, 0.308), (0.018, 0.504, 0.175), paint, 0.005, 0.032, 0)
        bolt(side * 0.867, -0.224, 0.308, 0, side, 0.011)
        plate((side * 0.868, 0.088, 0.308), (0.004, 0.036, 0.168), rubber, 0)
        stencil("LF-07", (side * 0.869, 0.162, 0.309), 0.05, black, "side" if side > 0 else "other")
        # Behind the Battery Core, the cooling system continues across
        # the back. The two lamp sockets sit outboard of the pack.
        plate((side * 0.443, -0.401, 0.006), (0.208, 0.15, 0.657), ivory, 0.013, 0.049)
        plate((side * 0.451, -0.481, -0.049), (0.145, 0.026, 0.291), black, 0.005, 0.03)
        for i in range(6):
            plate(
                (side * 0.454, -0.501, -0.151 + i * 0.04), (0.118, 0.023, 0.014), accent, 0.003, rot=(-0.18, 0, 0)
            )
        for r, y, m in [(0.093, -0.482, black), (0.076, -0.502, accent), (0.061, -0.519, glass)]:
            cyl((side * 0.451, y, 0.219), r, 0.025, m, 1, 0.002, 20)
        hose(
            [
                (side * 0.456, -0.474, -0.25),
                (side * 0.415, -0.541, -0.324),
                (side * 0.319, -0.57, -0.35),
                (side * 0.259, -0.478, -0.283),
            ],
            0.026,
            rubber,
        )
        hose(
            [
                (side * 0.487, -0.464, -0.259),
                (side * 0.432, -0.551, -0.344),
                (side * 0.306, -0.58, -0.375),
                (side * 0.222, -0.475, -0.308),
            ],
            0.009,
            red,
        )
        for z in (-0.248, 0.324):
            bolt(side * 0.475, -0.476, z, 1, -1, 0.014)
        for x in (0.166, 0.311):
            bolt(side * x, -0.33, 0.49, 2, 1, 0.01)
    plate((0, -0.42, 0.026), (0.68, 0.121, 0.681), graphite, 0.015, 0.094)
    plate((0, -0.494, 0.005), (0.619, 0.063, 0.521), black, 0.007, 0.052)
    # Flexible whip with a short vermilion insulator.
    x, y = -0.433, -0.303
    for z, d, r, m in [
        (0.46, 0.09, 0.045, black),
        (0.52, 0.064, 0.027, accent),
        (0.56, 0.041, 0.024, rubber),
        (0.59, 0.029, 0.019, red),
    ]:
        cyl((x, y, z), r, d, m, 2, 0, 12)
    strut((x, y, 0.599), (x - 0.026, y - 0.048, 0.936), 0.008, graphite)
    strut((x - 0.026, y - 0.048, 0.936), (x - 0.029, y - 0.054, 0.982), 0.013, red)

    # Fitted below the grille. The paint shop can replace the factory tag.
    mount(joint("FactoryTag"))
    stencil("LF  /  07", (0, 0.581, -0.196), 0.137, ceramic)
    for side in (-1, 1):
        plate((side * 0.156, 0.581, -0.196), (0.008, 0.001, 0.071), yellow, 0)
