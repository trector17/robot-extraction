"""Hub workshop and street assortment, in metres. Service side faces Blender -Y."""

from math import cos, pi, radians, sin, tau

from workshop import FRONT, ZERO, V, X, Y, Z, dial_axis, rx, ry, rz, smooth

yard = False

plates = {
    "truck": ("GREASE TRUCK", "MARKET STREET   /   HOT BOLTS", "honey", True),
    "bolts": ("HOT  BOLTS", "", "lemon", True),
    "menu": ("ORDER HERE", "HOT BOLTS     /     CRISPS    /    SODA", "white", True),
    "van": ("GT   412", "", "ivory"),
    "skewer": ("SPARK SKEWERS", "PIT GRILL    /    COAL FIRED", "honey", True),
    "stand": ("SKEWER STAND", "", "white", True),
    "grill": ("HOT   GRILL", "", "red", True),
    "cola": ("FIZZ", "", "ivory"),
    "arcade": ("SCRAP  RUN", "", "pink", True),
    "play": ("PRESS   START", "", "ice", True),
    "coins": ("1    TOKEN", "", "lemon", True),
    "hi": ("HI   08950", "", "green", True),
    "casino": ("LUCKY  BOLT", "", "lemon", True),
    "chips": ("CHIPS", "", "pink", True),
    "lucky": ("777", "", "lemon", True),
    "hoist": ("H - 06", "TRAVELLING  HOIST     /    4 TON", "honey"),
    "weight": ("4.0    T", "", "white"),
    "lift": ("STAND CLEAR", "OVERHEAD CRANE    /    KEEP AWAY", "red"),
    "clockface": ("SCRAPLINE", "", "white", True),
    "plaza": ("PLAZA", "", "honey", True),
    "sound": ("RING    PA", "LIVE EVENTS     /     CHANNEL A", "honey"),
    "amp": ("A   /   18", "", "ivory"),
    "live": ("LIVE", "", "red", True),
    "ring": ("THE  RING", "", "honey", True),
    "main": ("MAIN  EVENT", "", "red", True),
    "garage": ("WORKBENCH", "TOOLS   /   FIELD SERVICE", "ice", True),
    "tools": ("TOOLS", "", "honey"),
    "spares": ("PARTS", "", "white"),
    "rack": ("QUARTERMASTER", "FIELD SUPPLIES     /    STOCK", "honey", True),
    "med": ("MED", "", "ivory"),
    "box": ("SUPPLY", "", "ice"),
    "stock": ("QM   02", "", "white"),
    "tech": ("SCRAPLINE", "HUB SYSTEMS     /    MAINTENANCE", "ivory"),
    "dealer": ("ROLL   UP", "", "ice", True),
}


def band(k, paint, p, width, height, normal=FRONT):
    """Narrow underlit graphic with a dark fitted channel."""
    p = V(p)
    rot = rz(pi / 2 if normal == X else -pi / 2 if normal == -X else pi if normal == Y else 0)
    k.box("black", p + normal * 0.009, (width + 0.033, 0.018, height + 0.025), 0.006, rot)
    k.mark("lamp_" + paint, p + normal * 0.02, width, height, normal)


def bottle(k, p, coat, scale=1):
    p = V(p)
    k.mill(
        coat,
        p,
        Z,
        [(a * scale, r * scale) for a, r in ((0, 0.047), (0.13, 0.047), (0.176, 0.027), (0.191, 0.025))],
        16,
    )
    k.disc("ivory", p + Z * 0.192 * scale, Z, 0.031 * scale, 0.026 * scale, 12)
    k.disc(coat, p + Z * 0.216 * scale, Z, 0.012 * scale, 0.035 * scale, 10)
    if k.near:
        k.disc("ivory", p + Z * 0.083 * scale, Z, 0.048 * scale, 0.039 * scale, 16)


def cups(k, p, qty=4):
    p = V(p)
    k.mill("red", p, Z, [(0, 0.046), (0.139, 0.061)], 18)
    for i in range(qty if k.mid else 1):
        k.disc("ivory", p + Z * (0.134 + 0.015 * i), Z, 0.064, 0.013, 18)
    k.disc("black", p + Z * (0.141 + 0.015 * (qty - 1 if k.mid else 0)), Z, 0.056, 0.005, 18)
    if k.near:
        k.mark("cola", p - Y * 0.062 + Z * 0.072, 0.079, 0.037)


def grill(k, p, w, d):
    x, y, z = p
    k.box("iron", (x, y, z - 0.051), (w, d, 0.097), 0.016)
    k.box("rust", (x, y, z - 0.014), (w * 0.963, d * 0.914, 0.022), 0.004)
    k.mark("lamp_honey", (x, y, z - 0.002), w * 0.923, d * 0.907, Z, Y)
    if k.mid:
        for i in range(19 if k.near else 10):
            u = (i / (18 if k.near else 9) - 0.5) * w * 0.953
            k.box("black", (x + u, y, z + 0.011), (0.038 if k.near else 0.064, d * 0.965, 0.028), 0.006)
        for s in (-1, 1):
            k.box("steel", (x, y + s * d * 0.466, z + 0.016), (w, 0.038, 0.044), 0.008)


def fan(k, p, r, bone, seconds):
    p = V(p)
    k.disc("iron", p, FRONT, r * 1.11, 0.084, 40, 0.013)
    k.disc("black", p - Y * 0.046, FRONT, r, 0.027, 40)
    k.ring("steel", p - Y * 0.086, Y, r, 0.069 * r, 36, 6)
    if k.mid:
        for i in range(3):
            v = dial_axis(i * pi / 3) * r
            k.rod("iron", p - Y * 0.131 - v, p - Y * 0.131 + v, 0.026 * r, 7)
        k.bolt_circle(p - Y * 0.045, FRONT, r * 1.063, 8, 0.047 * r)
        k.ring("iron", p - Y * 0.134, Y, 0.669 * r, 0.021 * r, 32, 6)
    joint = p - Y * 0.091
    k.joint(bone, joint, lambda t: (ZERO, (0, t * tau / seconds, 0)))
    for i in range(5):
        a = i * tau / 5
        shape = [
            (p.x + r * (x * cos(a) + z * sin(a)), p.z + r * (z * cos(a) - x * sin(a)))
            for x, z in (
                (-0.058, 0.11),
                (0.044, 0.542),
                (0.173, 0.853),
                (0.477, 0.728),
                (0.362, 0.441),
                (0.094, 0.112),
            )
        ]
        k.prism("steel", shape, joint.y - 0.01, joint.y + 0.01, edge=0.004)
    k.disc("yellow", joint, Y, r * 0.194, 0.064, 20, 0.01)
    k.group("Chassis")


def tire(k, x, s):
    p = V((x, s * 0.903, 0.394))
    a = s * Y
    k.disc("rubber", p, a, 0.394, 0.245, 36, 0.042)
    k.disc("steel", p + a * 0.109, a, 0.225, 0.051, 32, 0.011)
    k.disc("iron", p + a * 0.14, a, 0.173, 0.018, 32)
    k.disc("teal", p + a * 0.141, a, 0.095, 0.05, 20, 0.017)
    if k.mid:
        # Half round mudguards clear the tyres and carry a thin steel reveal.
        for dr, wire, paint in ((0.437, 0.052, "black"), (0.471, 0.021, "steel")):
            arc = [p + a * 0.113 + dr * dial_axis(radians(i * 10 - 90)) for i in range(19)]
            k.hose(paint, arc, wire, 9, straight=True)
        k.ring("black", p + a * 0.114, Y, 0.312, 0.022, 36, 6)
        k.ring("ivory", p + a * 0.13, Y, 0.24, 0.015, 36, 6)
        k.bolt_circle(p + a * 0.15, a, 0.13, 6, 0.021)
        if k.near:
            for i in range(22):
                point = p + dial_axis(i * tau / 22) * 0.388
                k.box("black", point, (0.061, 0.169, 0.012), 0.003, ry(i * tau / 22))


def food_truck(k):
    k.group("Grease Truck")
    k.box("iron", (-0.175, 0, 0.506), (5.367, 1.778, 0.226), 0.049)
    for x in (-2.308, -1.025, 1.783):
        k.disc("iron", (x, 0, 0.397), Y, 0.089, 1.893, 16)
        for s in (-1, 1):
            tire(k, x, s)
    k.group("Cab")
    cab = [
        (-2.949, 0.649),
        (-1.669, 0.591),
        (-1.669, 1.959),
        (-2.588, 1.959),
        (-2.743, 1.839),
        (-2.945, 1.181),
    ]
    k.prism("yellow", cab, -0.953, 0.953, edge=0.066)
    for s in (-1, 1):
        y = 0.951 * s
        k.prism(
            "black",
            [(-2.805, 1.282), (-1.796, 1.282), (-1.796, 1.883), (-2.586, 1.883)],
            y - 0.024,
            y + 0.024,
            edge=0.02,
        )
        k.prism(
            "glass",
            [(-2.743, 1.326), (-1.842, 1.326), (-1.842, 1.839), (-2.544, 1.839)],
            y - 0.032,
            y + 0.032,
            edge=0.012,
        )
        k.box("teal", (-2.316, y, 1.021), (1.193, 0.057, 0.379), 0.021)
        k.plate("van", (-2.396, s * 0.981, 1.019), 0.625, 0.179, s * Y)
        k.box("alloy", (-1.877, s * 0.996, 1.146), (0.152, 0.041, 0.035), 0.007)
        if k.mid:
            k.box("steel", (-2.754, s * 0.918, 1.409), (0.147, 0.332, 0.033), 0.011)
            k.box("iron", (-2.754, s * 1.064, 1.469), (0.076, 0.109, 0.205), 0.024)
            k.box("alloy", (-2.708, s * 1.065, 1.482), (0.02, 0.079, 0.161), 0.005)
            k.box("iron", (-2.287, s * 0.984, 0.791), (1.062, 0.103, 0.109), 0.029)
    k.box("black", (-2.824, 0, 1.545), (0.076, 1.728, 0.664), 0.036, ry(0.288))
    k.box("glass", (-2.856, 0, 1.555), (0.039, 1.62, 0.564), 0.011, ry(0.288))
    k.box("teal", (-2.236, 0, 1.947), (1.136, 2.002, 0.109), 0.046)
    k.box("steel", (-2.915, 0, 0.524), (0.148, 2.04, 0.195), 0.027)
    k.box("iron", (-2.942, 0, 0.895), (0.056, 0.971, 0.434), 0.023)
    k.mark("cooler", (-2.974, 0, 0.895), 0.923, 0.381, -X)
    for s in (-1, 1):
        k.bulb("white", (-2.941, s * 0.711, 0.953), 0.112, -X)
        if k.mid:
            k.bulb("honey", (-2.937, s * 0.711, 0.721), 0.056, -X)
            k.rod("iron", (-2.953, s * 0.685, 1.291), (-2.82, s * 0.194, 1.654), 0.016)
    k.group("Serving box")
    k.box("teal", (0.398, 0, 0.958), (4.172, 2.026, 0.525), 0.075)
    k.box("yellow", (0.393, 0, 1.19), (4.183, 2.075, 0.152), 0.023)
    k.box("yellow", (0.379, 0.917, 1.902), (4.166, 0.229, 1.391), 0.037)
    k.box("ivory", (0.379, 0.791, 1.783), (3.974, 0.036, 1.083), 0.015)
    for x, w in ((-1.189, 0.981), (2.093, 0.771)):
        k.box("yellow", (x, -0.029, 1.88), (w, 2.012, 1.327), 0.045)
        k.box("ivory", (x, -1.021, 1.886), (w * 0.938, 0.058, 1.223), 0.018)
        k.box("teal", (x, -1.023, 1.31), (w, 0.067, 0.121), 0.013)
        k.box("steel", (x, -1.037, 2.464), (w, 0.061, 0.082), 0.01)
    k.box("teal", (0.39, 0, 2.565), (4.209, 2.099, 0.212), 0.051)
    k.box("ivory", (0.388, 0, 2.664), (4.041, 1.99, 0.06), 0.023)
    k.plate("truck", (0.375, -1.016, 0.958), 2.347, 0.413, trim="red")
    k.plate("truck", (0.375, 1.032, 1.73), 2.799, 0.615, Y)
    k.plate("bolts", (2.479, 0.029, 2.123), 1.668, 0.315, X)
    k.box("steel", (2.394, 0, 0.52), (0.131, 2.073, 0.143), 0.023)
    for s in (-1, 1):
        k.box("iron", (2.478, s * 0.694, 0.936), (0.03, 0.334, 0.178), 0.012)
        k.bulb("red", (2.492, s * 0.771, 0.944), 0.068, X)
        if k.mid:
            k.bulb("honey", (2.493, s * 0.616, 0.944), 0.058, X)
            k.box("teal", (2.452, s * 0.471, 1.646), (0.09, 0.772, 0.548), 0.014)
            k.mark("cooler", (2.502, s * 0.471, 1.648), 0.679, 0.478, X)
            k.box("ivory", (-1.613, s * 1.018, 1.615), (0.061, 0.045, 1.723), 0.01)
            k.mark("safety", (0.41, s * 1.041, 1.182), 2.791, 0.082, s * Y)
    k.group("Street awning")
    # Scalloped two-colour canvas on a projecting metal frame.
    for i in range(13):
        x = 0.502 + (i - 6) * 0.216
        color = "red" if i % 2 == 0 else "ivory"
        k.box(color, (x, -1.428, 2.502), (0.216, 0.924, 0.046), 0.009, rx(0.205))
        k.prism(
            color,
            [
                (x - 0.108, 2.421),
                (x + 0.108, 2.421),
                (x + 0.108, 2.307),
                (x + 0.067, 2.263),
                (x - 0.067, 2.263),
                (x - 0.108, 2.307),
            ],
            -1.893,
            -1.848,
            edge=0.006,
        )
    for x in (-0.718, 1.719):
        k.rod("steel", (x, -1.035, 1.859), (x, -1.779, 2.416), 0.024, 12)
        k.rod("bronze", (x, -1.033, 1.853), (x, -1.418, 2.157), 0.037, 12)
        k.box("iron", (x, -0.99, 1.818), (0.066, 0.179, 1.166), 0.012)
    k.box("steel", (0.508, -1.038, 2.425), (2.429, 0.169, 0.095), 0.011)
    band(k, "white", (0.511, -1.126, 2.419), 2.237, 0.046)
    k.mark("lamp_white", (0.508, -1.029, 2.375), 2.176, 0.105, -Z, Y)
    k.box("ivory", (0.5, -1.146, 1.234), (2.707, 0.30, 0.072), 0.016)
    k.box("alloy", (0.5, -1.271, 1.232), (2.696, 0.052, 0.078), 0.014)
    k.plate("menu", (2.095, -1.057, 2.161), 0.655, 0.218)
    k.plate("panel", (2.1, -1.056, 1.729), 0.626, 0.48)
    k.plate("bolts", (-1.18, -1.058, 1.512), 0.797, 0.179)
    fan(k, (-1.18, -1.052, 2.012), 0.318, "Extractor", 1.5)
    k.group("Short order kitchen")
    k.box("steel", (0.52, 0.473, 1.541), (2.448, 0.456, 0.602), 0.026)
    band(k, "honey", (0.52, 0.243, 1.771), 2.309, 0.077)
    for x in (-0.617, 1.627):
        band(k, "honey", (x, -1.049, 1.802), 0.044, 0.933)
    k.box("iron", (0.52, 0.531, 2.169), (2.418, 0.52, 0.088), 0.013)
    k.plate("bolts", (0.518, 0.27, 2.293), 1.791, 0.318)
    grill(k, (0.562, -0.563, 1.284), 1.118, 0.557)
    for i in range(4):
        x = 0.209 + i * 0.243
        k.disc("rust", (x, -0.605, 1.344), Z, 0.101, 0.07, 16, 0.009)
        k.disc("orange", (x, -0.605, 1.386), Z, 0.106, 0.043, 20, 0.012)
        if k.near:
            for a in (-0.034, 0.034):
                k.box("bronze", (x + a, -0.605, 1.409), (0.016, 0.139, 0.009), rot=rz(0.12))
    for x, c in ((-0.487, "red"), (-0.317, "yellow"), (-0.151, "teal")):
        bottle(k, (x, -1.193, 1.271), c, 1.224)
    cups(k, (1.395, -1.188, 1.273), 5)
    cups(k, (1.568, -1.186, 1.273), 3)
    if k.mid:
        for i in range(11):
            x = -0.438 + i * 0.19
            bottle(k, (x, 0.319, 1.85), ("red", "teal", "orange", "olive")[i % 4], 1.2)
        for x in (-0.762, 1.72):
            k.box("iron", (x, 0.339, 1.524), (0.45, 0.296, 0.53), 0.026)
            k.mark("mesh", (x, 0.187, 1.52), 0.341, 0.397)
            k.box("black", (x, -1.053, 1.058), (0.106, 0.112, 0.283), 0.019)
            k.beam("steel", (x, -1.069, 1.073), (x, -1.239, 1.205), 0.047, 0.067, 0.008)
        for i in range(8):
            k.bulb("honey", (-0.477 + i * 0.282, -1.251, 2.464), 0.043, -Z)
        k.handle((2.287, -1.051, 1.669), 0.448, 0.072, 0.024, True)


models = {"food_truck": (food_truck, "Food_Service", 6)}


def lantern(k, p, color):
    p = V(p)
    profile = [
        (-0.186, 0.05),
        (-0.168, 0.12),
        (-0.092, 0.162),
        (0, 0.174),
        (0.092, 0.162),
        (0.168, 0.12),
        (0.186, 0.05),
    ]
    k.mill("red" if color == "red" else "orange", p, Z, profile, 20)
    n = k.n(20)
    for j in range(n):
        d = rz(tau * j / n) @ X
        k.mark("lamp_" + color, p + d * 0.17, 0.867 * sin(pi / n) * 0.34, 0.25, d)
    for s in (-1, 1):
        k.disc("iron", p + s * 0.182 * Z, Z, 0.072, 0.053, 16, 0.007)
        if k.mid:
            k.ring("bronze", p + s * 0.124 * Z, Z, 0.15, 0.011, 20, 6)
    if k.near:
        k.ring("bronze", p, Z, 0.174, 0.01, 20, 6)
        k.disc("red", p - Z * 0.242, Z, 0.022, 0.104, 12)


def skewer_stand(k):
    k.group("Service counter")
    k.box("iron", (0, -0.53, 0.547), (2.526, 0.614, 0.947), 0.034)
    k.box("red", (0, -0.541, 0.575), (2.474, 0.628, 0.804), 0.021)
    k.box("steel", (0, -0.546, 1.024), (2.715, 0.707, 0.072), 0.015)
    k.box("bronze", (0, -0.892, 0.961), (2.711, 0.069, 0.074), 0.012)
    k.box("iron", (0, -0.547, 0.081), (2.577, 0.644, 0.162), 0.019)
    k.plate("stand", (0, -0.857, 0.628), 1.689, 0.303, trim="bronze")
    k.plate("grill", (0, -0.861, 0.339), 0.732, 0.142)
    for s in (-1, 1):
        k.box("yellow", (s * 1.022, -0.873, 0.542), (0.289, 0.057, 0.666), 0.019)
        if k.mid:
            for j in range(5):
                k.box("rust", (s * 1.021, -0.9, 0.328 + j * 0.11), (0.222, 0.019, 0.036), 0.006)
        k.box("steel", (s * 1.051, 0.809, 0.504), (0.393, 0.368, 1.008), 0.028)
    k.group("Air and light")
    for s in (-1, 1):
        for y in (-0.899, 0.893):
            x = 1.282 * s
            k.disc("iron", (x, y, 1.252), Z, 0.054, 2.504, 16)
            k.disc("red", (x, y, 1.584), Z, 0.059, 1.251, 16)
            for z in (0.12, 1.018, 2.307):
                k.disc("bronze", (x, y, z), Z, 0.077, 0.144, 16, 0.012)
            if k.mid:
                k.beam("steel", (x, y, 1.971), (x, 0.471 * y, 2.432), 0.056, 0.047, 0.008)
        k.box("bronze", (s * 1.31, 0.031, 2.469), (0.09, 1.983, 0.132), 0.022)
        k.beam("yellow", (s * 1.278, -0.911, 2.363), (s * 0.883, -0.911, 2.43), 0.061, 0.061, 0.009)
        k.rod("iron", (s * 1.036, -0.818, 2.431), (s * 1.036, -0.818, 2.116), 0.018)
        lantern(k, (s * 1.036, -0.814, 1.933), "honey")
    k.taper("red", (0, 0, 2.561), (2.791, 2.054), (2.375, 1.74), 0.198, 0.015)
    k.box("iron", (0, 0.011, 2.443), (2.737, 2.011, 0.082), 0.014)
    k.box("bronze", (0, 0, 2.655), (2.39, 1.779, 0.055), 0.012)
    k.mark("lamp_white", (0, -0.257, 2.397), 1.878, 0.137, -Z, Y)
    k.box("red", (0, -0.934, 2.395), (2.508, 0.15, 0.473), 0.048)
    k.plate("skewer", (0, -1.009, 2.402), 2.272, 0.412, trim="bronze")
    if k.mid:
        for i in range(11):
            k.box("orange", ((i - 5) * 0.224, 0.014, 2.68), (0.026, 1.721, 0.03), 0.006)
        for s in (-1, 1):
            for j in range(4):
                k.bulb("honey", (s * 1.36, 0.66 - 0.379 * j, 2.453), 0.036, s * X)
    k.group("Warming shelf")
    k.box("iron", (0, 0.825, 1.024), (2.448, 0.354, 0.132), 0.024)
    k.box("teal", (0, 0.838, 0.675), (2.256, 0.324, 0.852), 0.029)
    k.box("black", (0, 0.919, 1.701), (2.389, 0.126, 0.574), 0.024)
    k.plate("menu", (0, 0.852, 1.791), 1.347, 0.318)
    k.plate("stand", (0, 0.983, 1.732), 1.833, 0.408, Y)
    k.box("alloy", (0, 0.816, 1.372), (2.444, 0.358, 0.064), 0.016)
    band(k, "honey", (0, 0.636, 1.375), 2.331, 0.039)
    for x in (-0.983, 0.983):
        k.box("iron", (x, 0.898, 1.699), (0.076, 0.132, 1.342), 0.009)
        k.plate("panel", (x, 0.834, 1.738), 0.343, 0.404)
    if k.mid:
        for i in range(9):
            bottle(k, ((i - 4) * 0.196, 0.748, 1.09), ("red", "teal", "olive")[i % 3], 1.165)
    k.group("Hot counter")
    grill(k, (0, -0.559, 1.062), 1.274, 0.529)
    for i, color in enumerate(("red", "yellow", "olive")):
        bottle(k, (-0.776 - 0.154 * i, -0.646, 1.063), color, 1.307)
    cups(k, (-0.962, -0.361, 1.062), 5)
    k.disc("steel", (0.948, -0.518, 1.205), Z, 0.208, 0.29, 28, 0.029)
    k.disc("iron", (0.948, -0.518, 1.355), Z, 0.227, 0.033, 28, 0.009)
    k.mill("alloy", (0.948, -0.518, 1.372), Z, [(0, 0.216), (0.048, 0.133), (0.055, 0.045)], 28)
    k.hose(
        "iron",
        [
            (0.877, -0.518, 1.414),
            (0.883, -0.518, 1.472),
            (0.905, -0.518, 1.484),
            (0.986, -0.518, 1.484),
            (1.012, -0.518, 1.47),
            (1.019, -0.518, 1.414),
        ],
        0.018,
        10,
        4,
    )
    if k.mid:
        for s in (-1, 1):
            k.box("iron", (0.948 + s * 0.21, -0.519, 1.265), (0.117, 0.086, 0.049), 0.012)
    k.group("Skewers")
    for i in (-2, -1, 0, 1, 2):
        x = i * 0.26
        p = V((x, -0.31, 1.151))
        if abs(i) == 1:

            def turn(t, side=i):
                phase = side * sin(t * tau / 3)
                lift = max(0, phase) ** 4
                return (0, lift * 0.05, lift * 0.095), (0, side * lift * pi, 0)

            k.joint("Turn_A" if i < 0 else "Turn_B", p, turn)
        else:
            k.group("Skewers")
        k.disc("alloy", (x, -0.542, 1.151), Y, 0.011, 0.583, 10)
        k.disc("bronze", p, Y, 0.026, 0.186, 12, 0.005)
        k.disc("iron", (x, -0.222, 1.151), Y, 0.031, 0.038, 12)
        for j, coat in enumerate(("rust", "olive", "orange", "red", "bronze")):
            y = -0.451 - j * 0.076
            k.box(coat, (x, y, 1.151), (0.098, 0.068, 0.092), 0.016, ry((i - j) * 0.241))
            if k.near and j % 2 == 0:
                k.box("iron", (x, y, 1.203), (0.067, 0.01, 0.007), 0.002)


models["skewer_stand"] = (skewer_stand, "Grill_Service", 6)


def arcade_cabinet(k):
    """Street cabinet. Wrist marks on the deck are shared with the game rig."""
    k.group("Coin op")
    wall = [
        (-0.277, 0.032),
        (0.34, 0.032),
        (0.34, 2.275),
        (0.189, 2.385),
        (-0.314, 2.385),
        (-0.357, 2.104),
        (-0.223, 2.01),
        (-0.261, 1.312),
        (-0.398, 1.194),
        (-0.398, 1.066),
        (-0.232, 0.924),
    ]
    for s in (-1, 1):
        x = 0.399 * s
        k.prism("plum", wall, x - 0.041, x + 0.041, axis=0, edge=0.019)
        k.plate("arcade", (x + s * 0.041, 0.033, 2.18), 0.535, 0.182, s * X, trim="blue")
        k.plate("safety", (x + s * 0.041, 0.088, 0.281), 0.428, 0.115, s * X)
        if k.mid:
            k.hose("teal", [(x + 0.029 * s, y, z) for y, z in wall[4:]], 0.017, 8, straight=True)
            k.disc("iron", (x + s * 0.033, 0.053, 1.537), s * X, 0.248, 0.041, 32, 0.006)
            k.ring("bronze", (x + s * 0.054, 0.053, 1.537), X, 0.219, 0.009, 32, 6)
            for z in (0.554, 0.694, 0.834):
                k.beam(
                    "blue", (x + s * 0.045, -0.124, z), (x + s * 0.045, 0.247, z + 0.153), 0.021, 0.057, 0.005
                )
            for i in range(7):
                k.screw((x + s * 0.04, 0.281, 0.207 + i * 0.329), s * X, 0.016)
            lightning = [
                (-0.116, 1.531),
                (0.027, 1.713),
                (0.133, 1.713),
                (0.061, 1.583),
                (0.169, 1.583),
                (-0.051, 1.364),
                (-0.016, 1.531),
            ]
            k.prism("yellow", lightning, x + s * 0.06 - 0.009, x + s * 0.06 + 0.009, axis=0, edge=0.003)
        k.box("blue", (x, -0.353, 2.154), (0.056, 0.04, 0.122), 0.008)
    k.box("iron", (0, 0.052, 0.062), (0.898, 0.671, 0.124), 0.026)
    k.box("black", (0, 0.056, 0.567), (0.782, 0.583, 1.003), 0.042)
    k.box("iron", (0, 0.255, 1.615), (0.762, 0.189, 1.388), 0.036)
    k.box("blue", (0, -0.23, 0.571), (0.705, 0.054, 0.841), 0.018)
    band(k, "ice", (0, -0.258, 0.871), 0.568, 0.023)
    k.box("black", (0, -0.28, 0.557), (0.344, 0.053, 0.502), 0.022)
    k.plate("coins", (0, -0.305, 0.714), 0.236, 0.079)
    for x in (-0.082, 0.082):
        k.box("steel", (x, -0.318, 0.593), (0.098, 0.029, 0.125), 0.011)
        k.box("rubber", (x, -0.334, 0.614), (0.015, 0.01, 0.068), 0.002)
        k.bulb("red", (x, -0.342, 0.521), 0.021)
    k.box("iron", (0, -0.333, 0.396), (0.198, 0.109, 0.082), 0.012)
    k.box("rubber", (0, -0.381, 0.42), (0.156, 0.02, 0.029))
    k.group("Cathode tube")
    k.box("iron", (0, -0.011, 1.658), (0.779, 0.395, 0.854), 0.052, rx(-0.022))
    k.box("black", (0, -0.214, 1.631), (0.708, 0.044, 0.709), 0.018)
    k.mark("screen", (0, -0.239, 1.631), 0.633, 0.633)
    k.box("plum", (0, -0.039, 2.227), (0.791, 0.581, 0.292), 0.028, rx(-0.062))
    k.plate("arcade", (0, -0.341, 2.228), 0.766, 0.197, trim="teal")
    k.box("iron", (0, -0.233, 2.042), (0.79, 0.226, 0.084), 0.016)
    k.plate("hi", (0, -0.345, 2.043), 0.33, 0.067)
    k.mark("panel", (0, 0.356, 0.952), 0.458, 0.382, Y)
    k.plate("cooler", (0, 0.351, 1.818), 0.522, 0.459, Y)
    if k.mid:
        for s in (-1, 1):
            k.mark("mesh", (s * 0.27, -0.347, 2.042), 0.156, 0.064)
            band(k, "ice", (s * 0.344, -0.235, 1.633), 0.012, 0.619)
    k.group("Deck")
    k.box("teal", (0, -0.214, 1.122), (0.821, 0.358, 0.155), 0.026)
    k.box("black", (0, -0.243, 1.12), (0.772, 0.284, 0.099), 0.017)
    k.plate("play", (0, -0.393, 1.113), 0.439, 0.097)
    for x in (0.074, 0.176, 0.278):
        k.disc("iron", (x, -0.293, 1.203), Z, 0.044, 0.021, 20, 0.007)
        if x != 0.176:
            k.disc("yellow" if x < 0.17 else "orange", (x, -0.293, 1.219), Z, 0.036, 0.019, 20, 0.006)
    k.disc("black", (-0.19, -0.293, 1.203), Z, 0.072, 0.029, 24, 0.006)
    k.disc("alloy", (-0.19, -0.293, 1.22), Z, 0.051, 0.024, 24, 0.005)
    k.joint(
        "Stick",
        (-0.19, -0.293, 1.219),
        lambda t: (ZERO, (0.055 * cos(t * tau / 3), 0.151 * sin(t * tau * 3 / 5), 0)),
    )
    # The polished ball is a surface of revolution, including at reduced detail.
    k.disc("steel", (-0.19, -0.293, 1.258), Z, 0.015, 0.098, 12)
    k.mill(
        "red",
        (-0.19, -0.293, 1.306),
        Z,
        [(0.052 * sin(i * pi / 16), 0.052 * cos(i * pi / 16)) for i in range(-7, 8)],
        20,
    )
    k.joint(
        "Fire", (0.176, -0.293, 1.213), lambda t: ((0, 0, -0.011 * (0.5 + 0.5 * sin(t * tau * 2)) ** 3), ZERO)
    )
    k.disc("red", (0.176, -0.293, 1.222), Z, 0.036, 0.027, 20, 0.007)
    # Linked credit light with a small moving trace independent of the printed screen.
    k.joint(
        "Runner",
        (0, -0.24, 1.395),
        lambda t: ((0.206 * sin(t * tau / 3), 0, 0.041 * (1 - cos(t * tau / 1.5))), ZERO),
    )
    k.mark("lamp_white", (0, -0.244, 1.456), 0.019, 0.023)
    k.mark("lamp_honey", (0, -0.244, 1.427), 0.045, 0.026)
    k.mark("lamp_red", (0, -0.244, 1.408), 0.08, 0.019)


models["arcade_cabinet"] = (arcade_cabinet, "Insert_Coin", 15)


def lift_height(t):
    t = t % 10
    return 1.152 * (smooth((t - 0.85) / 3.18) - smooth((t - 5.57) / 3.32))


def bridge_hoist(k):
    """Origin lies on the trolley rail. The reeved cables always meet the lower block."""
    k.group("Trolley")
    k.box("iron", (0, 0, -0.079), (2.109, 0.981, 0.158), 0.026)
    for s in (-1, 1):
        k.box("yellow", (s * 0.849, 0, -0.342), (0.402, 0.969, 0.661), 0.042)
        k.box("iron", (s * 0.849, 0, -0.627), (0.436, 0.996, 0.132), 0.018)
        k.mark("hazard", (s * 0.849, -0.492, -0.406), 0.328, 0.331)
        k.mark("hazard", (s * 0.849, 0.492, -0.406), 0.328, 0.331, Y)
        k.plate("mesh", (s * 1.051, 0, -0.36), 0.706, 0.302, s * X)
        k.box("iron", (0, s * 0.431, -0.141), (1.487, 0.193, 0.22), 0.026)
        k.plate("hoist" if s < 0 else "lift", (0, s * 0.508, -0.144), 0.925, 0.21, s * Y)
        if k.mid:
            for y in (-0.319, 0.319):
                k.screw((s * 0.904, y, -0.694), -Z, 0.031)
                k.bulb("honey", (s * 0.766, y, -0.696), 0.044, -Z)
            for x in (-0.59, 0.59):
                k.box("yellow", (x, s * 0.398, -0.393), (0.086, 0.073, 0.592), 0.013)
                k.screw((x, s * 0.436, -0.55), s * Y, 0.024)
                k.screw((x, s * 0.436, -0.335), s * Y, 0.024)
    k.box("steel", (0, 0.05, -0.828), (1.309, 0.527, 0.106), 0.022)
    k.box("black", (0, 0, -0.849), (0.647, 0.275, 0.104), 0.014)
    for x in (-0.589, 0.589):
        k.box("iron", (x, 0.029, -0.5), (0.158, 0.757, 0.651), 0.048)
        k.disc("rust", (x, 0.01, -0.491), X, 0.357, 0.214, 32, 0.027)
        k.disc("steel", (x, 0.005, -0.491), X, 0.271, 0.309, 32, 0.017)
    k.joint("Winding", (0, 0.003, -0.507), lambda t: (ZERO, (-2 * lift_height(t) / 0.226, 0, 0)))
    k.disc("iron", (0, 0.003, -0.507), X, 0.221, 1.169, 36, 0.014)
    for x in (-0.41, 0.41):
        k.disc("yellow", (x, 0.003, -0.507), X, 0.309, 0.049, 36, 0.009)
        k.box("red", (x, -0.297, -0.506), (0.053, 0.025, 0.082), 0.007)
    if k.mid:
        n = 24 if k.near else 12
        k.hose(
            "steel",
            [
                (
                    -0.365 + 0.734 * i / n / 19,
                    0.003 - 0.229 * cos(tau * i / n),
                    -0.507 + 0.229 * sin(tau * i / n),
                )
                for i in range(19 * n + 1)
            ],
            0.018,
            7,
            straight=True,
        )
    # Cable and lower pulley are separate bones. Scaling above the block
    # leaves the thickness of the ropes, cheeks and hook unchanged.
    mount = V((0, 0, -0.854))
    length = 1.708
    k.joint("Ropes", mount, lambda t: (ZERO, ZERO, (1, 1, 1 - lift_height(t) / length)))
    for s in (-1, 1):
        p = mount + X * s * 0.208
        k.rod("steel", p, p - Z * length, 0.027, 12)
        if k.near:
            for sign in (-1, 1):
                k.rod("iron", p + X * 0.016 * sign, p + X * 0.016 * sign - Z * length, 0.012, 8)
    p = mount - Z * length
    k.joint("Fall_block", p, lambda t: ((0, 0, lift_height(t)), ZERO))
    k.disc("black", p, Y, 0.226, 0.172, 36, 0.014)
    k.box("iron", p - Z * 0.168, (0.358, 0.279, 0.241), 0.034)
    for side in (-1, 1):
        y = side * 0.136
        shape = [
            (-0.265, p.z + 0.194),
            (0.265, p.z + 0.194),
            (0.265, p.z - 0.097),
            (0.121, p.z - 0.271),
            (-0.121, p.z - 0.271),
            (-0.265, p.z - 0.097),
        ]
        k.prism("yellow", shape, y - 0.043, y + 0.043, edge=0.017)
        k.mark("hazard", (0, y + side * 0.045, p.z + 0.107), 0.487, 0.117, side * Y)
        k.disc("iron", (0, y + side * 0.046, p.z - 0.066), side * Y, 0.117, 0.071, 24, 0.011)
        k.disc("steel", (0, y + side * 0.083, p.z - 0.066), side * Y, 0.075, 0.046, 6)
        for x in (-0.189, 0.189):
            k.screw((x, y + side * 0.043, p.z - 0.025), side * Y, 0.025)
    k.disc("steel", p - Z * 0.299, Z, 0.12, 0.169, 24, 0.009)
    swivel = p - Z * 0.341
    k.joint("Swivel", swivel, lambda t: (ZERO, (0, 0, 0.216 * sin(t * tau / 5))), "Fall_block")
    k.hook(swivel, 0.665, "orange")


models["bridge_hoist"] = (bridge_hoist, "Hoist_Travel", 10)


def station_clock(k):
    """Two dials for the opposing approaches, clamped around the existing lamppost."""
    k.group("Pole clamp")
    for z in (0.091, 1.701):
        k.sleeve("iron", (0, 0, z), Z, 0.207, 0.091, 0.176, 32)
        for side in (-1, 1):
            k.disc("bronze", (side * 0.162, 0, z), Y, 0.063, 0.326, 16, 0.009)
            for s in (-1, 1):
                k.screw((side * 0.162, s * 0.163, z), s * Y, 0.033)
        if k.mid:
            for dz in (-0.071, 0.071):
                k.ring("bronze", (0, 0, z + dz), Z, 0.204, 0.012, 28, 6)
    p = V((0, 0, 0.908))
    # Fixed dial hands indicate 10:10. The second hand makes one full turn
    # each minute, independent of district playback and camera distance.
    for s in (-1, 1):
        k.group("Dial A" if s < 0 else "Dial B")
        a = Y * s
        q = p + a * 0.104
        k.disc("teal", q + a * 0.084, a, 0.708, 0.168, 64, 0.028)
        k.disc("iron", q + a * 0.162, a, 0.699, 0.102, 64, 0.019)
        k.sleeve("bronze", q + a * 0.211, a, 0.738, 0.598, 0.139, 72)
        k.mark("clock", q + a * 0.219, 1.219, 1.219, a, Z, 64)
        k.sleeve("alloy", q + a * 0.246, a, 0.622, 0.581, 0.034, 64)
        k.ring("bronze", q + a * 0.278, Y, 0.711, 0.029, 64, 6)
        if k.mid:
            k.ring("iron", q + a * 0.28, Y, 0.641, 0.016, 64, 6)
            k.bolt_circle(q + a * 0.281, a, 0.671, 12, 0.021, "alloy")
            for j in range(12):
                u = dial_axis(j * pi / 6)
                k.box("iron", q + a * 0.09 + u * 0.714, (0.079, 0.17, 0.087), 0.016, ry(j * pi / 6))
                k.bulb("honey", q + a * 0.275 + u * 0.666, 0.014, a)
        for idx, (angle, r, length, coat) in enumerate(
            ((-54, 0.043, 0.306, "ivory"), (60, 0.027, 0.431, "yellow"))
        ):
            direction = dial_axis(radians(-s * angle))
            y = s * (0.338 + 0.027 * idx)
            hub = V((0, y, p.z))
            k.beam(coat, hub - direction * 0.061, hub + direction * length, r, 0.014, 0.003)
            k.disc("bronze", hub, a, 0.052 - idx * 0.006, 0.039, 21, 0.006)
        k.disc("iron", p + a * 0.398, a, 0.04, 0.065, 16)
        k.box("teal", (0, s * 0.255, 1.673), (0.82, 0.204, 0.195), 0.051)
        k.plate("clockface", (0, s * 0.36, 1.684), 0.749, 0.142, a, trim="bronze")
        k.box("teal", (0, s * 0.267, 0.118), (0.636, 0.206, 0.197), 0.034)
        k.plate("plaza", (0, s * 0.373, 0.115), 0.568, 0.137, a, trim="bronze")
        for side in (-1, 1):
            k.box("iron", (side * 0.743, s * 0.121, 0.907), (0.102, 0.316, 0.339), 0.039)
            k.disc("bronze", (side * 0.772, s * 0.134, 0.903), X, 0.087, 0.075, 20, 0.014)
        k.joint(
            "Tick_A" if s < 0 else "Tick_B",
            p + a * 0.395,
            lambda t, sign=s: (ZERO, (0, -sign * (t // 1 + smooth((t % 1) * 5)) * tau / 60, 0)),
        )
        # The initial 24-second angle keeps the bright red pointer clear
        # of both other hands in the neutral pose.
        u = dial_axis(-s * 24 * pi / 30)
        pin = p + a * 0.398
        k.beam("red", pin - u * 0.101, pin + u * 0.522, 0.016, 0.013, 0.003)
        k.disc("red", pin - u * 0.102, a, 0.029, 0.016, 16, 0.003)
        k.disc("yellow", pin, a, 0.037, 0.057, 20, 0.006)


models["station_clock"] = (station_clock, "Clockwork", 60)


def bolt_symbol(k, p, r, coat="yellow"):
    x, y, z = p
    outline = [
        (-0.572, -0.096),
        (-0.151, 0.963),
        (0.613, 0.963),
        (0.124, 0.181),
        (0.605, 0.181),
        (-0.417, -1.016),
        (-0.166, -0.096),
    ]
    k.prism(coat, [(x + u * r, z + v * r) for u, v in outline], y - 0.019, y + 0.019, edge=0.009)


def casino_portal(k):
    """Art Deco trim for the Lucky Bolt. The centre opening and sign stay the host's."""
    k.group("Portal")
    for s in (-1, 1):
        x = s * 2.76
        k.box("plum", (x, -0.061, 2.006), (1.273, 0.122, 4.012), 0.046)
        k.box("black", (x, -0.119, 2.089), (1.036, 0.096, 3.503), 0.026)
        for i in range(3):
            w = 1.389 - i * 0.121
            k.box("bronze" if i != 1 else "iron", (x, -0.131, 0.107 + i * 0.169), (w, 0.262, 0.177), 0.026)
            k.box("bronze" if i != 1 else "iron", (x, -0.128, 3.762 - i * 0.148), (w, 0.256, 0.151), 0.019)
        for side in (-1, 1):
            k.box("bronze", (x + side * 0.497, -0.171, 1.997), (0.084, 0.105, 3.014), 0.018)
            band(k, "pink", (x + side * 0.503, -0.227, 2.005), 0.048, 2.83)
            if k.mid:
                for j in range(9):
                    k.bulb("honey", (x + side * 0.346, -0.183, 0.69 + j * 0.326), 0.051)
        k.box("plum", (x, -0.163, 2.001), (0.523, 0.084, 2.893), 0.036)
        for j in (-1, 1):
            for delta in (-0.165, 0, 0.165):
                h = 0.626 if not delta else 0.43
                k.box("bronze", (x + delta, -0.23, 2 + j * 0.974), (0.085, 0.064, h), 0.016)
                band(k, "honey", (x + delta, -0.266, 2 + j * 0.974), 0.036, h * 0.895)
        centre = V((x, -0.221, 2.0))
        k.box("bronze", centre, (0.821, 0.104, 0.821), 0.041, ry(pi / 4))
        k.box("plum", centre - Y * 0.049, (0.67, 0.073, 0.67), 0.026, ry(pi / 4))
        k.plate("lucky", (x, -0.303, 2), 0.649, 0.292, trim="black")
        k.box("plum", (s * 2.762, -0.072, 4.02), (1.418, 0.142, 0.616), 0.021)
    k.group("Light canopy")
    outline = [
        (-3.437, 3.708),
        (3.437, 3.708),
        (3.437, 4.152),
        (2.949, 4.43),
        (1.027, 4.43),
        (0.511, 5.004),
        (-0.511, 5.004),
        (-1.027, 4.43),
        (-2.949, 4.43),
        (-3.437, 4.152),
    ]
    k.prism("black", outline, -0.141, -0.001, edge=0.026)
    k.box("bronze", (0, -0.157, 3.779), (6.856, 0.107, 0.169), 0.027)
    band(k, "pink", (0, -0.212, 3.77), 6.654, 0.054)
    for s in (-1, 1):
        for i in range(3):
            reach = 3.185 - 0.386 * i
            z = 4.018 + i * 0.208
            k.box("bronze", ((reach + 0.373) * s / 2, -0.158, z), (reach - 0.373, 0.115, 0.181), 0.031)
            band(k, ("honey", "pink", "honey")[i], ((reach + 0.425) * s / 2, -0.218, z), reach - 0.545, 0.061)
        for j in range(3):
            x = s * (1.189 + j * 0.569)
            z = 4.552 - j * 0.032
            k.box("plum", (x, -0.107, z), (0.368, 0.206, 0.368), 0.027, ry(pi / 4))
            k.box("bronze", (x, -0.217, z), (0.245, 0.064, 0.245), 0.014, ry(pi / 4))
            k.bulb("honey", (x, -0.254, z), 0.101)
        if k.mid:
            for j in range(9):
                k.bulb("pink", (s * (0.874 + j * 0.296), -0.174, 3.906), 0.042)
    k.group("Lucky bolt")
    p = V((0, -0.112, 4.555))
    k.disc("bronze", p, Y, 0.808, 0.197, 64, 0.023)
    k.disc("plum", p - Y * 0.093, Y, 0.725, 0.069, 64, 0.011)
    k.disc("black", p - Y * 0.126, Y, 0.569, 0.044, 60, 0.012)
    k.ring("bronze", p - Y * 0.157, Y, 0.559, 0.026, 56, 7)
    bolt_symbol(k, p - Y * 0.189, 0.453)
    for i in range(8):
        v = dial_axis(i * pi / 4)
        k.bulb("pink", p + v * 0.753 - Y * 0.103, 0.032)
    k.joint("Chaser", p, lambda t: (ZERO, (0, t * tau / 10, 0)))
    for i in range(20 if k.mid else 12):
        a = i * tau / (20 if k.mid else 12)
        k.bulb(
            "lemon" if i % 5 == 0 else "honey",
            p + dial_axis(a) * 0.644 - Y * 0.157,
            0.054 if i % 5 == 0 else 0.036,
        )


models["casino_portal"] = (casino_portal, "Lucky_Bolt", 10)


def speaker_stack(k):
    k.group("Tour cases")
    for z, h in ((0.563, 1.019), (1.574, 0.923)):
        k.box("iron", (0, 0.046, z), (1.014, 0.756, h), 0.046)
        k.box("black", (0, -0.297, z), (0.946, 0.157, h - 0.099), 0.034)
        for s in (-1, 1):
            k.box("steel", (s * 0.472, 0.057, z), (0.081, 0.805, h - 0.054), 0.021)
            k.box("iron", (s * 0.497, 0.057, z), (0.045, 0.662, h - 0.123), 0.016)
            k.box("black", (s * 0.516, 0.062, z), (0.025, 0.279, 0.247), 0.009)
            if k.mid:
                k.box("alloy", (s * 0.529, 0.062, z), (0.038, 0.237, 0.041), 0.009)
            for dz in (-1, 1):
                for y in (-0.307, 0.387):
                    corner = (s * 0.48, y, z + dz * (h / 2 - 0.063))
                    k.box("steel", corner, (0.124, 0.155, 0.126), 0.027)
                    for dx in (-1, 1):
                        k.screw((s * 0.48 + dx * 0.024, y - 0.078, corner[2]), r=0.012)
            if k.mid:
                k.plate("amp", (s * 0.515, 0.049, z + 0.272), 0.337, 0.089, s * X)
        for dz in (-1, 1):
            k.box("yellow", (0, -0.345, z + dz * (h / 2 - 0.056)), (0.874, 0.082, 0.051), 0.009)
    for x in (-0.364, 0.364):
        for y in (-0.265, 0.306):
            k.disc("rubber", (x, y, 0.041), Z, 0.081, 0.082, 16, 0.014)
    k.box("iron", (0, 0.036, 2.14), (0.932, 0.677, 0.212), 0.021)
    k.box("black", (0, -0.309, 2.137), (0.876, 0.028, 0.15), 0.008)
    k.plate("live", (0, -0.324, 2.139), 0.247, 0.091)
    k.plate("sound", (0, 0.428, 0.889), 0.637, 0.162, Y)
    k.plate("mesh", (0, 0.432, 1.541), 0.494, 0.391, Y)
    if k.mid:
        for i in (-1, 1):
            for j in range(6):
                x = i * (0.177 + j * 0.042)
                k.mark(
                    "lamp_" + ("red" if j > 4 else "green" if j < 3 else "honey"),
                    (x, -0.327, 2.12),
                    0.028,
                    0.034 + 0.048 * (j % 3) / 2,
                )
    k.group("Horn")
    k.box("iron", (0, -0.379, 1.864), (0.799, 0.081, 0.122), 0.014)
    k.mark("mesh", (0, -0.422, 1.865), 0.733, 0.094)
    for z, r, channel in ((0.559, 0.396, "Bass"), (1.477, 0.286, "Mid")):
        k.group("Baffle")
        p = V((0, -0.367, z))
        k.disc("steel", p, Y, r * 1.051, 0.053, 52, 0.013)
        k.ring("rubber", p - Y * 0.025, Y, r * 0.894, r * 0.115, 52, 8)
        k.ring("bronze", p - Y * 0.033, Y, r * 1.024, r * 0.022, 52, 6)
        k.bolt_circle(p - Y * 0.027, FRONT, r * 1.013, 12, 0.012, "iron")

        def excursion(t, rate=2 if channel == "Bass" else 4):
            beat = (0.5 - 0.5 * cos(t * tau * rate)) ** 4
            pulse = beat * (0.741 + 0.257 * cos(t * pi * 2))
            return (0, -0.018 * pulse, 0), ZERO

        k.joint(channel, p, excursion)
        k.mill(
            "black",
            p,
            FRONT,
            [(0.019, 0.885 * r), (0.058, 0.861 * r), (0.027, 0.465 * r), (0.029, 0.329 * r)],
            44,
        )
        k.mill(
            "iron",
            p,
            FRONT,
            [(0.029, 0.395 * r), (0.061, 0.34 * r), (0.089, 0.204 * r), (0.093, 0.078 * r)],
            36,
        )
        k.ring("teal", p - Y * 0.045, Y, r * 0.409, 0.008, 36, 6)
        k.mark("lamp_honey", p - Y * 0.095, 0.09, 0.021)
    k.group("Service")
    if k.mid:
        for s in (-1, 1):
            k.plate("panel", (s * 0.337, 0.429, 0.58), 0.172, 0.264, Y)
            for z in (1.203, 1.681):
                k.box("steel", (s * 0.381, 0.427, z), (0.077, 0.056, 0.146), 0.014)
        k.hose(
            "rubber",
            [
                (0.289, 0.328, 2.166),
                (0.411, 0.459, 2.089),
                (0.437, 0.47, 1.619),
                (0.396, 0.471, 1.239),
                (0.344, 0.423, 1.225),
            ],
            0.021,
        )


models["speaker_stack"] = (speaker_stack, "Sound_Check", 4)


def spanner(k, p, length, angle, coat="alloy"):
    """Ring end and forked open end, measured tip to tip."""
    p = V(p)
    rot = ry(angle)
    tip = p + rot @ Z * length * 0.421
    end = p - rot @ Z * length * 0.424
    k.box(coat, (end + tip) * 0.5, (0.094 * length, 0.048 * length, (tip - end).length), 0.014 * length, rot)
    k.sleeve(coat, end, Y, 0.084 * length, 0.046 * length, 0.067 * length, 18)
    if k.mid:
        k.box(
            "iron",
            p - Y * length * 0.024,
            (0.038 * length, 0.015 * length, 0.664 * length),
            0.004 * length,
            rot,
        )
        k.sleeve("bronze", end, Y, 0.074 * length, 0.046 * length, 0.071 * length, 18)
    jaw = [
        (-0.047, -0.059),
        (-0.089, -0.024),
        (-0.107, 0.044),
        (-0.062, 0.096),
        (-0.052, 0.009),
        (0.041, -0.009),
        (0.072, 0.068),
        (0.103, 0.007),
        (0.076, -0.057),
        (0.041, -0.074),
    ]
    coords = [tip + rot @ V((u, 0, v)) * length for u, v in jaw]
    k.prism(
        coat, [(q.x, q.z) for q in coords], p.y - 0.033 * length, p.y + 0.033 * length, edge=0.006 * length
    )


def ring_emblem(k):
    """A retired brawler's mask over the crossed tools of the pit crew."""
    k.group("Badge")
    p = V((0, -0.093, 1.822))
    k.disc("black", p, Y, 1.54, 0.178, 64, 0.032)
    k.disc("red", p - Y * 0.073, Y, 1.46, 0.081, 64, 0.019)
    k.disc("iron", p - Y * 0.119, Y, 1.361, 0.066, 64, 0.013)
    k.ring("bronze", p - Y * 0.141, Y, 1.44, 0.066, 64, 8)
    k.bolt_circle(p - Y * 0.191, FRONT, 1.408, 24, 0.029)
    if k.mid:
        for i in range(20):
            d = dial_axis(i * pi / 10)
            k.box("yellow", p - Y * 0.157 + 1.262 * d, (0.198, 0.041, 0.047), 0.008, ry(i * pi / 10))
    for s in (-1, 1):
        spanner(k, p - Y * 0.194, 3.923, s * pi * 0.25, "steel")
    k.group("Championship mask")
    face = [
        (-0.483, 1.185),
        (0.483, 1.185),
        (0.945, 1.746),
        (0.881, 2.386),
        (0.539, 2.726),
        (-0.539, 2.726),
        (-0.881, 2.386),
        (-0.945, 1.746),
    ]
    k.prism("black", face, -0.419, -0.277, edge=0.05)
    k.prism(
        "orange",
        [
            (-0.891, 2.141),
            (-0.841, 2.439),
            (-0.487, 2.738),
            (0.487, 2.738),
            (0.841, 2.439),
            (0.891, 2.141),
            (0.423, 2.322),
            (0, 2.183),
            (-0.423, 2.322),
        ],
        -0.501,
        -0.368,
        edge=0.027,
    )
    k.prism(
        "steel",
        [(-0.145, 2.739), (0.145, 2.739), (0.227, 2.412), (0, 2.19), (-0.227, 2.412)],
        -0.539,
        -0.442,
        edge=0.021,
    )
    k.prism(
        "iron",
        [(-0.787, 1.843), (-0.476, 1.138), (0.476, 1.138), (0.787, 1.843), (0, 1.687)],
        -0.499,
        -0.363,
        edge=0.043,
    )
    for s in (-1, 1):
        k.prism(
            "yellow",
            [
                (s * x, z)
                for x, z in (
                    (0.773, 1.962),
                    (0.974, 1.755),
                    (0.569, 1.088),
                    (0.273, 1.088),
                    (0.431, 1.357),
                    (0.64, 1.472),
                )
            ],
            -0.533,
            -0.373,
            edge=0.026,
        )
        k.prism(
            "bronze",
            [
                (s * x, z)
                for x, z in (
                    (0.033, 2.119),
                    (0.663, 2.355),
                    (0.902, 2.172),
                    (0.74, 2.061),
                    (0.426, 2.091),
                    (0.124, 1.924),
                )
            ],
            -0.565,
            -0.439,
            edge=0.019,
        )
        k.disc("black", (s * 0.911, -0.361, 1.998), Y, 0.249, 0.152, 28, 0.021)
        k.disc("red", (s * 0.911, -0.449, 1.998), Y, 0.203, 0.127, 24, 0.018)
        k.disc("steel", (s * 0.911, -0.529, 1.998), Y, 0.103, 0.071, 8, 0.009)
        k.bolt_circle((s * 0.911, -0.516, 1.998), FRONT, 0.154, 6, 0.019, "iron")
        if k.mid:
            k.screw((s * 0.713, -0.54, 1.666), r=0.048)
            k.screw((s * 0.459, -0.54, 1.251), r=0.048)
    for i in range(-3, 4):
        k.box("black", (i * 0.101, -0.503, 1.462), (0.071, 0.048, 0.357 - 0.039 * abs(i)), 0.018)
        if k.mid:
            k.box("steel", (i * 0.101, -0.53, 1.464), (0.035, 0.025, 0.311 - 0.039 * abs(i)), 0.008)
    k.disc("bronze", (0, -0.547, 2.508), Y, 0.12, 0.053, 8)
    k.screw((0, -0.581, 2.508), r=0.052, finish="iron")
    for s in (-1, 1):
        k.box("iron", (s * 0.407, -0.438, 1.959), (0.524, 0.046, 0.156), 0.03, ry(-s * 0.318))
        k.mark("lamp_honey", (s * 0.407, -0.466, 1.959), 0.422, 0.098, FRONT, ry(-s * 0.318) @ Z)
    k.joint(
        "Optics",
        (0, -0.478, 1.939),
        lambda t: (
            (0.097 * (smooth((t - 1) / 0.4) - 2 * smooth((t - 1.9) / 0.5) + smooth((t - 3.02) / 0.29)), 0, 0),
            ZERO,
        ),
    )
    for s in (-1, 1):
        k.box("black", (s * 0.398, -0.474, 1.951), (0.113, 0.018, 0.121), 0.011)
        k.mark("lamp_red", (s * 0.398, -0.488, 1.951), 0.057, 0.078)
    k.group("Enamel scroll")
    k.prism(
        "red",
        [(-1.309, 0.416), (-1.309, 0.729), (0, 0.934), (1.309, 0.729), (1.309, 0.416), (0, 0.267)],
        -0.466,
        -0.229,
        edge=0.03,
    )
    k.plate("ring", (0, -0.482, 0.681), 1.954, 0.418, trim="bronze")
    k.plate("main", (0, -0.471, 0.294), 1.304, 0.248, trim="iron")
    for s in (-1, 1):
        k.bulb("honey", (s * 1.166, -0.477, 0.604), 0.089)


models["ring_emblem"] = (ring_emblem, "Main_Event", 5)


def parts_case(k):
    """Shallow peg wall above the base workbench. Depth includes every handle."""
    k.group("Tool chest")
    k.box("teal", (0, -0.038, 0.87), (2.77, 0.076, 1.716), 0.032)
    k.box("iron", (0, -0.078, 0.942), (2.597, 0.039, 1.383), 0.011)
    for i in (-1, 0, 1):
        k.mark("mesh", (i * 0.851, -0.099, 0.92), 0.842, 1.223)
    k.box("black", (0, -0.113, 1.626), (2.728, 0.192, 0.177), 0.022)
    k.box("bronze", (0, -0.113, 1.704), (2.753, 0.192, 0.055), 0.016)
    k.plate("garage", (0, -0.203, 1.615), 0.71, 0.144)
    k.mark("lamp_white", (0, -0.151, 1.534), 2.523, 0.086, -Z, Y)
    k.mark("dash", (-0.867, -0.211, 1.622), 0.851, 0.063)
    k.mark("dash", (0.867, -0.211, 1.622), 0.851, 0.063)
    for x in (-1.313, 1.313):
        k.box("iron", (x, -0.124, 0.853), (0.088, 0.138, 1.581), 0.021)
        for i in range(6):
            k.screw((x, -0.196, 0.36 + i * 0.219), r=0.021)
    k.box("black", (0, -0.098, 0.153), (2.771, 0.19, 0.306), 0.027)
    k.box("steel", (0, -0.102, 0.305), (2.783, 0.203, 0.044), 0.007)
    for i in range(7):
        x = (i - 3) * 0.38
        k.box(
            ("blue", "teal", "red", "orange", "teal", "yellow", "blue")[i],
            (x, -0.186, 0.167),
            (0.366, 0.043, 0.227),
            0.014,
        )
        k.box("iron", (x, -0.213, 0.184), (0.162, 0.019, 0.04), 0.005)
        if k.mid:
            k.box("alloy", (x, -0.22, 0.145), (0.109, 0.007, 0.025))
    k.group("Spanners")
    k.plate("tools", (-0.747, -0.106, 1.423), 0.643, 0.137)
    for j in range(4):
        h = 0.741 - 0.082 * j
        x = -1.086 + j * 0.223
        z = 1.298 - h * 0.5
        spanner(k, (x, -0.158, z), h, -0.103)
        if k.mid:
            for dx in (-0.045, 0.043):
                k.rod("bronze", (x + dx - 0.033, -0.091, 1.197), (x + dx - 0.033, -0.186, 1.197), 0.016, 10)
        k.disc("iron", (x, -0.134, 0.463), Y, 0.077, 0.059, 24, 0.007)
        k.sleeve("alloy", (x, -0.184, 0.463), Y, 0.063, 0.042, 0.048, 20)
    k.group("Cordless driver")
    k.prism(
        "black",
        [(-0.207, 0.752), (0.076, 0.752), (0.135, 1.204), (-0.089, 1.184)],
        -0.201,
        -0.132,
        edge=0.017,
    )
    k.box("yellow", (-0.041, -0.155, 1.191), (0.464, 0.123, 0.223), 0.044)
    k.box("iron", (-0.096, -0.159, 0.718), (0.334, 0.136, 0.127), 0.023)
    k.mark("hazard", (-0.091, -0.229, 0.714), 0.29, 0.077)
    k.box("red", (0.134, -0.156, 1.037), (0.069, 0.101, 0.091), 0.014)
    k.disc("black", (0.211, -0.165, 1.193), X, 0.063, 0.12, 16, 0.006)
    k.mill("alloy", (0.273, -0.165, 1.193), X, [(-0.015, 0.046), (0.054, 0.044), (0.089, 0.016)], 16)
    k.rod("steel", (0.36, -0.165, 1.193), (0.442, -0.165, 1.193), 0.013)
    if k.mid:
        for j in range(4):
            k.box("iron", (-0.208 + 0.046 * j, -0.217, 1.183), (0.024, 0.01, 0.116), 0.003, ry(0.217))
        k.box("teal", (-0.037, -0.141, 0.856), (0.104, 0.131, 0.293), 0.009, ry(0.235))
        k.disc("steel", (0.124, -0.219, 1.197), Y, 0.053, 0.012, 20)
        for x in (-0.246, 0.161):
            k.box("bronze", (x, -0.159, 1.054), (0.044, 0.112, 0.061), 0.006)
    k.group("Leads and probes")
    k.plate("spares", (0.872, -0.107, 1.411), 0.468, 0.126)
    for i in range(3 if k.mid else 1):
        k.ring(
            ("orange", "black", "bronze")[i],
            (0.831, -0.134 - i * 0.031, 1.032),
            Y,
            0.24 - 0.034 * i,
            0.024,
            40,
            7,
        )
    k.hose(
        "orange",
        [
            (1.049, -0.15, 1.085),
            (1.153, -0.154, 0.953),
            (1.126, -0.157, 0.654),
            (0.872, -0.157, 0.531),
            (0.716, -0.166, 0.637),
        ],
        0.019,
    )
    k.rod("black", (0.715, -0.166, 0.637), (0.594, -0.178, 0.721), 0.034)
    k.disc("steel", (0.831, -0.153, 1.267), Y, 0.056, 0.132, 16, 0.012)
    k.plate("panel", (0.419, -0.119, 0.67), 0.236, 0.352)
    for x in (-0.147, 0, 0.147):
        k.bulb("green" if x < 0 else "honey", (x, -0.138, 0.471), 0.039)


models["parts_case"] = (parts_case, None, 0)


def vendor_rack(k):
    """The Quartermaster's existing recall tags, sealed cases and cutters."""
    k.group("Window display")
    k.box("iron", (0, 0, 0.051), (0.944, 0.612, 0.102), 0.019)
    k.box("olive", (0, 0.221, 0.573), (0.855, 0.101, 1.051), 0.027)
    for s in (-1, 1):
        k.box("black", (s * 0.427, 0.019, 0.529), (0.049, 0.497, 1.026), 0.011)
        k.box("olive", (s * 0.424, -0.213, 0.534), (0.054, 0.062, 1.038), 0.009)
        for z in (0.146, 0.578, 0.974):
            k.screw((s * 0.424, -0.244, z), r=0.015)
        if k.mid:
            k.plate("stock", (s * 0.451, -0.005, 0.881), 0.293, 0.086, s * X)
    k.box("iron", (0, 0, 0.496), (0.881, 0.522, 0.048), 0.008)
    k.box("yellow", (0, -0.249, 0.503), (0.879, 0.029, 0.045), 0.007)
    k.box("olive", (0, 0.018, 1.029), (0.936, 0.568, 0.181), 0.035)
    k.plate("rack", (0, -0.264, 1.027), 0.778, 0.166, trim="bronze")
    k.mark("lamp_white", (0, -0.149, 0.936), 0.701, 0.064, -Z, Y)
    k.group("Sealed supplies")
    for i in (-1, 1):
        x = i * 0.195
        coat = "olive" if i < 0 else "teal"
        k.box(coat, (x, -0.027, 0.251), (0.36, 0.363, 0.294), 0.02)
        k.box("iron", (x, -0.029, 0.349), (0.365, 0.372, 0.037), 0.007)
        k.box(coat, (x, -0.031, 0.394), (0.367, 0.374, 0.061), 0.011)
        k.plate("box" if i < 0 else "stock", (x, -0.211, 0.259), 0.228, 0.064, trim="black")
        for side in (-1, 1):
            k.box("steel", (x + side * 0.139, -0.219, 0.358), (0.047, 0.031, 0.086), 0.008)
        if k.mid:
            k.box("rubber", (x, -0.027, 0.438), (0.196, 0.041, 0.024), 0.005)
            for dz in (-1, 1):
                k.box("iron", (x + dz * 0.149, -0.212, 0.198), (0.022, 0.024, 0.141), 0.004)
    k.group("Recall tags")
    for i in range(3):
        x = -0.321 + 0.116 * i
        k.box("black", (x, 0.104, 0.783), (0.082, 0.132, 0.237), 0.009)
        k.disc("steel", (x, 0.027, 0.869), Y, 0.016, 0.094, 12)
        k.ring("bronze", (x, -0.009, 0.837), Y, 0.034, 0.009, 18, 6)
        k.box("yellow", (x, -0.011, 0.725), (0.096, 0.03, 0.155), 0.012)
        k.box("iron", (x, -0.031, 0.719), (0.068, 0.017, 0.088), 0.006)
        k.mark("lamp_ice", (x, -0.042, 0.741), 0.052, 0.024)
        if k.mid:
            for n in range(3):
                k.box("alloy", (x, -0.042, 0.714 - 0.012 * n), (0.051, 0.003, 0.004))
    k.box("iron", (-0.207, -0.151, 0.561), (0.326, 0.095, 0.073), 0.009)
    k.mark("dash", (-0.205, -0.201, 0.563), 0.259, 0.041)
    k.group("Cutters")
    for i in range(2):
        x = 0.102 + 0.193 * i
        k.disc("alloy", (x, 0.045, 0.793), Y, 0.038, 0.25, 16)
        for side in (-1, 1):
            k.beam(
                "steel",
                (x + side * 0.069, -0.111, 0.542),
                (x - side * 0.014, -0.111, 0.807),
                0.027,
                0.035,
                0.006,
            )
            k.beam(
                "red",
                (x + side * 0.069, -0.111, 0.551),
                (x + side * 0.041, -0.111, 0.672),
                0.038,
                0.049,
                0.009,
            )
            k.prism(
                "steel",
                [
                    (x + u * side, z)
                    for u, z in (
                        (0, 0.768),
                        (0.059, 0.838),
                        (0.025, 0.908),
                        (0.012, 0.86),
                        (0.017, 0.842),
                        (-0.012, 0.811),
                    )
                ],
                -0.137,
                -0.084,
                edge=0.003,
            )
        k.disc("iron", (x, -0.135, 0.785), Y, 0.035, 0.063, 14, 0.006)
        k.screw((x, -0.168, 0.785), r=0.019)
    k.mark("hazard", (0, -0.308, 0.056), 0.756, 0.039)


models["vendor_rack"] = (vendor_rack, None, 0)

# Blender (min XYZ, max XYZ). Mounting points are intentionally asymmetric.
bounds = {
    "food_truck": ((-3.0, -1.91, 0), (2.53, 1.13, 2.7)),
    "skewer_stand": ((-1.4, -1.05, 0), (1.4, 1.05, 2.7)),
    "arcade_cabinet": ((-0.475, -0.416, 0), (0.475, 0.39, 2.42)),
    "bridge_hoist": ((-1.1, -0.55, -3.6), (1.1, 0.55, 0)),
    "station_clock": ((-0.825, -0.45, 0), (0.825, 0.45, 1.8)),
    "casino_portal": ((-3.5, -0.35, 0), (3.5, 0, 5.4)),
    "speaker_stack": ((-0.55, -0.5, 0), (0.55, 0.5, 2.3)),
    "ring_emblem": ((-1.75, -0.65, 0), (1.75, 0, 3.55)),
    "parts_case": ((-1.4, -0.23, 0), (1.4, 0, 1.75)),
    "vendor_rack": ((-0.475, -0.31, 0), (0.475, 0.31, 1.14)),
}
