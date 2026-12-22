"""SV-01. The assembled optics, heat exchanger and shroud share a neck joint."""

from workshop import (
    accent,
    black,
    bolt,
    ceramic,
    cos,
    cyl,
    glass,
    glow,
    hose,
    light,
    paint,
    pi,
    plate,
    red,
    ring,
    rubber,
    sin,
    stencil,
    trim,
)


def build():
    # Neck-local, facing Blender +Y (Godot -Z). Center follows the stock Scrap Visor.
    plate((0, -0.008, 0.005), (0.483, 0.402, 0.305), black, 0.014, 0.064, n="Die-cast housing")
    plate((0, 0.120, 0.017), (0.507, 0.133, 0.278), paint, 0.01, 0.045, n="Face support")
    plate((0, 0.176, 0.022), (0.498, 0.095, 0.249), rubber, 0.007, 0.041, n="Face gasket")
    plate((0, 0.211, 0.022), (0.486, 0.042, 0.236), accent, 0.006, 0.036, n="Steel rim")
    plate((0, 0.226, 0.022), (0.473, 0.026, 0.219), black, 0.005, 0.035, n="Optical bench")
    # Layered hood with independent rolled lip, hatch and anti-skid lines
    plate((0, 0.037, 0.153), (0.551, 0.456, 0.043), rubber, 0.005, 0.04, 2, "Hood gasket")
    plate((0, 0.054, 0.179), (0.572, 0.467, 0.051), paint, 0.008, 0.048, 2, "Pressed sun hood")
    plate((0, 0.048, 0.203), (0.386, 0.366, 0.009), black, 0.003, 0.037, 2, "Seal")
    plate((0, 0.048, 0.209), (0.373, 0.353, 0.012), paint, 0.003, 0.032, 2, "Access panel")
    for side in [-1, 1]:
        for yy in [-0.088, 0.187]:
            bolt(side * 0.15, yy, 0.215, 2, 1, 0.007)
        plate((0.225 * side, 0.039, 0.209), (0.025, 0.27, 0.013), accent, 0.004, 0.008, 2, "Guard rail")
    for j in range(7):
        plate((0, -0.078 + j * 0.022, 0.216), (0.216, 0.012, 0.004), black, 0.001, 0.005, 2, "Louver")
        plate((0, -0.075 + j * 0.022, 0.219), (0.205, 0.006, 0.005), accent, 0.001, n="Louver edge")
    stencil("SCRAPLINE", (0.012, 0.16, 0.2155), 0.048, black, "top")
    stencil("SV  /  01", (-0.161, 0.28785, 0.18), 0.033, black)
    for i in range(4):
        plate(
            (0.133 + i * 0.024, 0.2878, 0.179),
            (0.014, 0.001, 0.033),
            black,
            0.0003,
            n="Caution",
            rot=(0, -0.35, 0),
        )
    # Twin focusing assemblies with knurled perimeter and stepped emitters
    for side in [-1, 1]:
        x = 0.119 * side
        z = 0.024
        for rad, y, depth, m, be in [
            (0.105, 0.24, 0.02, rubber, 0.004),
            (0.097, 0.248, 0.024, accent, 0.003),
            (0.089, 0.26, 0.019, black, 0.002),
            (0.078, 0.267, 0.018, trim, 0.002),
            (0.072, 0.274, 0.014, rubber, 0.002),
            (0.065, 0.279, 0.011, glass, 0.002),
            (0.054, 0.286, 0.006, black, 0.001),
            (0.043, 0.289, 0.004, glow, 0.001),
            (0.036, 0.291, 0.004, glass, 0.001),
            (0.025, 0.293, 0.005, glow, 0.001),
            (0.016, 0.296, 0.004, light, 0.001),
        ]:
            cyl((x, y, z), rad, depth, m, 1, min(0.0017, be), 32, "Optics")
        ring((x, 0.285, z), 0.060, 0.004, glow)
        ring((x, 0.282, z), 0.069, 0.0017, accent)
        for i in range(28):
            a = 2 * pi * i / 28
            plate(
                (x + 0.084 * sin(a), 0.269, z + 0.084 * cos(a)),
                (0.007, 0.003, 0.008),
                trim if i % 7 == 0 else accent,
                0.0006,
                n="Optic index",
                rot=(0, a, 0),
            )
        for i in [-1, 1]:
            bolt(side * 0.211, 0.239, 0.024 + 0.065 * i, r=0.006)
    plate((0, 0.242, 0.008), (0.024, 0.018, 0.098), accent, 0.004, 0.011, n="Bridge")
    for k in range(3):
        plate((0, 0.252, -0.011 + 0.016 * k), (0.012, 0.003, 0.005), rubber, 0.0007, n="Bridge slit")
    # Lower air intake
    plate((0, 0.182, -0.108), (0.427, 0.108, 0.079), black, 0.006, 0.021, n="Chin")
    plate((0, 0.225, -0.114), (0.406, 0.043, 0.059), paint, 0.004, 0.017, n="Chin guard")
    plate((0, 0.247, -0.112), (0.235, 0.007, 0.04), rubber, 0.002, 0.009, n="Air intake")
    for i in range(-7, 8):
        plate((i * 0.0145, 0.252, -0.112), (0.005, 0.008, 0.033), accent, 0.001, n="Grille", rot=(0, -0.15, 0))
    for side in [-1, 1]:
        bolt(side * 0.173, 0.246, -0.112, r=0.007)
        # Cheek shields, vibration isolation and trunnions
        plate((0.246 * side, 0.002, 0.002), (0.042, 0.373, 0.286), rubber, 0.007, 0.045, 0, "Isolator")
        plate((0.266 * side, 0.013, 0.011), (0.036, 0.359, 0.265), paint, 0.006, 0.042, 0, "Cheek")
        for i in range(4):
            plate(
                (0.284 * side, -0.111 + i * 0.023, 0.064),
                (0.006, 0.012, 0.080),
                black,
                0.002,
                0.005,
                0,
                "Cheek vent",
                (0.24, 0, 0),
            )
        for y, z0 in [(0.147, 0.101), (0.142, -0.083), (-0.117, -0.08), (-0.105, 0.118)]:
            bolt(0.284 * side, y, z0, 0, side, 0.0065)
        for radius, dx, depth, m in [
            (0.078, 0.283, 0.008, black),
            (0.068, 0.287, 0.012, accent),
            (0.057, 0.293, 0.008, rubber),
            (0.045, 0.296, 0.005, paint),
        ]:
            cyl((dx * side, 0.066, 0.023), radius, depth, m, 0, 0.0015, 24, "Pivot cap")
        for k in range(6):
            a = k * pi / 3
            bolt(side * 0.293, 0.066 + 0.062 * cos(a), 0.023 + 0.062 * sin(a), 0, side, 0.004)
        stencil("07", (side * 0.299, 0.066, 0.025), 0.064, black, "side" if side > 0 else "other")
        plate((0.2835 * side, -0.069, -0.046), (0.005, 0.12, 0.044), black, 0.001, 0.006, 0, "Badge")
        stencil("SV-01", (side * 0.2865, -0.069, -0.045), 0.036, ceramic, "side" if side > 0 else "other")
        hose(
            [
                (side * 0.26, 0.038, -0.088),
                (side * 0.263, -0.02, -0.137),
                (side * 0.26, -0.131, -0.13),
                (side * 0.20, -0.209, -0.082),
            ],
            0.011,
            rubber,
        )
        hose(
            [
                (side * 0.25, 0.033, -0.095),
                (side * 0.246, -0.024, -0.146),
                (side * 0.244, -0.137, -0.14),
                (side * 0.191, -0.213, -0.096),
            ],
            0.0055,
            red,
        )
    # Back is the most common gameplay silhouette.
    plate((0, -0.186, 0.015), (0.476, 0.085, 0.257), paint, 0.009, 0.046, n="Rear cowling")
    plate((0, -0.222, 0.016), (0.430, 0.032, 0.194), rubber, 0.005, 0.03, n="Service bay")
    plate((0, -0.237, 0.02), (0.403, 0.015, 0.169), accent, 0.003, 0.024, n="Radiator mount")
    plate((0, -0.245, 0.012), (0.323, 0.008, 0.108), black, 0.002, 0.015, n="Radiator")
    for i in range(7):
        plate((0, -0.252, -0.026 + i * 0.013), (0.286, 0.009, 0.005), accent, 0.001, n="Heat exchanger")
    for side in [-1, 1]:
        plate((side * 0.181, -0.246, 0.014), (0.016, 0.012, 0.092), glow, 0.002, 0.007, n="Running lamp")
        for z in [-0.055, 0.082]:
            bolt(side * 0.165, -0.244, z, 1, -1, 0.0055)
        plate((side * 0.157, -0.204, 0.132), (0.076, 0.048, 0.044), black, 0.005, 0.008, n="Hinge")
        cyl((side * 0.157, -0.223, 0.141), 0.018, 0.081, accent, 0, 0.002, 16, "Hinge pin")
    plate((0, -0.235, -0.095), (0.226, 0.019, 0.044), black, 0.002, 0.012, n="Rear placard")
    stencil("FOUNDRY    /    SV-01", (0, -0.245, -0.095), 0.026, ceramic, "rear")
    cyl((0, 0, -0.143), 0.139, 0.035, accent, 2, 0.003, 32, "Neck bearing")
    cyl((0, 0, -0.16), 0.113, 0.017, black, 2, 0.002, 32, "Neck bearing")
