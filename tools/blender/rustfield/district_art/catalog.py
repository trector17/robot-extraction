"""Six Rustfield machines, in metres. Mounting face looks toward Blender -Y."""

from math import cos, pi, sin, tau

from workshop import FRONT, V, X, Y, Z, dial_axis, rx, ry, rz

yard = True

# All six machines can share the same surface and print sheets at runtime.
plates = {
    "town": ("RT  /  04", "RUST TOWN    |    POWER DISTRIBUTION", "honey"),
    "line": ("6.6 kV", "LIVE CIRCUIT     /     HIGH VOLTAGE", "red"),
    "breaker": ("BKR   4", "DISCONNECT BEFORE SERVICE", "ice"),
    "power": ("GRID  ONLINE", "", "ice", True),
    "pike": ("PIKE   /   W2", "MUNICIPAL     |     FILTER HOUSE", "ice"),
    "flush": ("BACKWASH", "", "honey"),
    "feed": ("INTAKE   >>", "", "ivory"),
    "clean": ("OUT    12 L/S", "", "ice", True),
    "redline": ("REDLINE", "PERIMETER    /    INSPECTION", "red", True),
    "gate": ("R   07", "", "white"),
    "halt": ("STOP    HERE", "", "red", True),
    "access": ("PRESENT   ID", "SECURITY ACCESS     /     KEEP CLEAR", "white"),
    "scrap": ("S H    /    12", "SCRAP HILLS   |   RECOVERY UNIT", "honey"),
    "limit": ("8.5   TON", "", "white"),
    "winch": ("STAND CLEAR", "HIGH TENSION     /     REWIND", "red"),
    "pull": ("LINE   OUT", "", "honey"),
    "crusher": ("CH   /   09", "CRUSHER HEAP    |    REDUCTION", "honey"),
    "cut": ("SHEAR     2", "", "white"),
    "hand": ("KEEP OUT", "ROTATING BLADES    /   DANGER", "red"),
    "shear": ("LOCK  OUT", "", "red", True),
    "vault": ("VAULT WORKS", "TYPE V     |    RESTRICTED AREA", "ice", True),
    "seal": ("SEALED", "", "red", True),
    "airlock": ("V   15", "", "ivory"),
    "wheel": ("ROTATE TO LOCK", "MANUAL CONTROL    /    90 DEG CW", "honey"),
    "yard": ("RUSTFIELD", "", "ivory"),
    "serial": ("RF    0305", "ASSET NUMBER      /      SERVICE  40 H", "alloy"),
    "warning": ("CAUTION", "", "honey"),
    "service": ("SERVICE", "", "ice"),
}


def foot(k, w, d, paint="yellow", stripe="hazard", top=0.25):
    """Two runners with open fork sockets, riveted top plate and corner protectors."""
    k.group("Lifting shoes")
    height = top - 0.07
    for x in (-w * 0.37, 0, w * 0.37):
        width = w * 0.184
        k.box("iron", (x, 0, height * 0.5), (width, d - 0.04, height), 0.025)
        if k.mid:
            for s in (-1, 1):
                k.box(
                    "rust",
                    (x, s * (d / 2 - 0.018), height * 0.54),
                    (width * 0.73, 0.014, height * 0.69),
                    0.006,
                )
                k.box("black", (x, s * (d / 2 - 0.007), height * 0.54), (width * 0.66, 0.012, height * 0.54))
    k.box("steel", (0, 0, top - 0.055), (w - 0.025, d - 0.025, 0.09), 0.03)
    k.box("iron", (0, 0, top - 0.018), (w, d, 0.036), 0.009)
    for sign in (-1, 1):
        for s in (-1, 1):
            x = sign * w * 0.39
            y = s * (d / 2 - 0.036)
            k.box(paint, (x, y, top - 0.058), (0.218 * w, 0.108, 0.123), 0.014)
            k.mark(stripe, (x, y + s * 0.055, top - 0.056), 0.192 * w, 0.087, s * Y)
            for i in (-1, 1):
                k.screw((x + i * w * 0.101, y + s * 0.054, top - 0.056), s * Y, 0.016)
        k.box("rust", (sign * (w * 0.5 - 0.058), 0, top - 0.075), (0.098, d - 0.19, 0.137), 0.017)
        if k.near:
            for i in range(6):
                k.screw((sign * (w * 0.5 - 0.058), (0.5 - i * 0.2) * (d - 0.34), top), Z, 0.027)
    k.mark("yard", (0, -d / 2 - 0.003, top - 0.024), 0.62, 0.055)


def flange(k, p, axis, r, coat="steel", count=24):
    k.disc(coat, p, axis, r * 1.62, r * 0.62, count, 0.009)
    if k.mid:
        k.disc("rubber", V(p) + axis * r * 0.31, axis, r * 1.4, r * 0.10, count)
        k.disc(coat, V(p) + axis * r * 0.52, axis, r * 1.58, r * 0.32, count, 0.006)
        k.bolt_circle(V(p) + axis * r * 0.68, axis, r * 1.29, 8, r * 0.145)
        k.bolt_circle(V(p) - axis * r * 0.31, -axis, r * 1.29, 8, r * 0.145, "bronze")


def vent(k, p, w, h, normal=FRONT, slats=7):
    """Backed louver with condensate lip."""
    p = V(p)
    u = Z.cross(normal)
    k.plate("mesh" if k.mid else "cooler", p, w, h, normal)
    if k.mid:
        for i in range(slats):
            centre = p + normal * 0.064 + Z * h * ((i + 0.5) / slats - 0.5)
            k.beam("steel", centre - u * w * 0.485, centre + u * w * 0.485, h * 0.275 / slats, 0.078, 0.006)
        for side in (-1, 1):
            k.beam(
                "iron",
                p + u * w * side * 0.506 - Z * h * 0.5 + normal * 0.04,
                p + u * w * side * 0.506 + Z * h * 0.5 + normal * 0.04,
                0.041,
                0.087,
                0.008,
            )


def glass_level(k, p, length):
    x, y, z = p
    k.box("black", p, (0.136, 0.1, length + 0.065), 0.02)
    k.box("glass", (x, y - 0.052, z), (0.079, 0.02, length), 0.006)
    k.mark("lamp_ice", (x, y - 0.064, z - length * 0.16), 0.044, length * 0.65)
    if k.mid:
        for i in range(7):
            k.box(
                "ivory",
                (x + 0.031, y - 0.067, z + length * (i / 7 - 0.39)),
                (0.06 if i % 3 == 0 else 0.03, 0.006, 0.009),
            )
        for s in (-1, 1):
            k.box("bronze", (x, y - 0.02, z + s * length / 2), (0.158, 0.144, 0.065), 0.011)


def beacon(k, p, r, color="honey"):
    p = V(p)
    k.disc("black", p + Z * r * 0.29, Z, r * 1.25, r * 0.7, 24, 0.018)
    k.disc("red" if color == "red" else "orange", p + Z * r * 1.34, Z, r, r * 1.74, 24, r * 0.28)
    k.disc("iron", p + Z * r * 2.2, Z, r * 0.79, r * 0.14, 24)
    n = k.n(12)
    for i in range(n):
        normal = rz(tau * i / n) @ X
        k.mark(
            "lamp_" + color, p + Z * r * 1.32 + normal * (r + 0.002), 2 * r * sin(pi / n), r * 1.23, normal
        )
    if k.near:
        for i in range(4):
            d = rz(i * pi * 0.5) @ X
            k.rod("steel", p + d * r * 1.1, p + d * r * 1.1 + Z * r * 2.26, r * 0.064, 7)
        k.ring("steel", p + Z * r * 2.26, Z, r * 1.09, r * 0.093, 24, 6)


def bushing(k, p, height, bells, coat):
    """Shed bells and compression collar on a porcelain cable termination."""
    p = V(p)
    r = 0.132 if bells > 4 else 0.11
    k.disc("rust", p + Z * 0.043, Z, r * 1.22, 0.119, 24, 0.012)
    if k.mid:
        k.bolt_circle(p + Z * 0.105, Z, r * 0.99, 6, 0.016)
        k.disc("bronze", p + Z * 0.137, Z, r * 0.68, 0.13, 16, 0.01)
    pitch = (height - 0.195) / bells
    profile = [(0, r * 0.44)]
    for i in range(bells if k.mid else 3):
        a = 0.132 + i * pitch
        if k.mid:
            profile.extend([(a, r), (a + 0.021, r), (a + pitch * 0.79, r * 0.48)])
        else:
            a = 0.112 + i * (height - 0.192) / 3
            profile.extend([(a, r), (a + 0.046, r * 0.5)])
    profile.append((height - 0.04, r * 0.42))
    k.mill(coat, p, Z, profile, 18)
    k.disc("bronze", p + Z * (height - 0.054), Z, 0.076, 0.115, 12, 0.01)
    k.disc("steel", p + Z * height, Z, 0.073, 0.039, 6)


def town_substation(k):
    foot(k, 4.21, 2.42)
    k.group("Oil tank")
    centre = -0.39
    k.box("blue", (centre, 0.06, 1.192), (2.65, 1.22, 1.82), 0.105)
    for z in (0.306, 2.038):
        k.box("iron", (centre, 0.06, z), (2.88, 1.42, 0.123), 0.034)
        k.box("rust", (centre, 0.06, z + 0.037), (2.884, 1.431, 0.034), 0.01)
    k.box("blue", (centre, 0.06, 2.144), (2.81, 1.39, 0.142), 0.049)
    k.box("ivory", (centre, 0.06, 1.738), (2.66, 1.235, 0.146), 0.018)
    for x in (-1.631, 0.85):
        k.box("yellow", (x, 0.075, 2.295), (0.14, 0.31, 0.239), 0.049)
        if k.mid:
            k.disc("black", (x, 0.075, 2.317), X, 0.056, 0.142, 21)
        k.box("blue", (x, 0.035, 1.189), (0.14, 1.365, 1.631), 0.022)
        for z in (0.479, 1.854):
            k.screw((x, -0.648, z), r=0.029)
    for side in (-1, 1):
        k.group("Radiator bank")
        y = 0.04 + side * 0.859
        for z in (0.557, 1.61):
            k.disc("iron", (centre, y, z), X, 0.094, 2.34, 20, 0.025)
            for x in (-1.41, 0.63):
                k.disc("rust", (x, y - side * 0.172, z), Y, 0.079, 0.365, 14)
        if k.mid:
            for i in range(15):
                x = centre + 0.146 * (i - 7)
                k.box("blue", (x, y, 1.09), (0.079, 0.382, 1.235), 0.032)
                k.box("steel", (x, y + side * 0.187, 1.09), (0.072, 0.02, 1.113), 0.007)
                if k.near:
                    k.box("iron", (x, y + side * 0.2, 1.09), (0.026, 0.013, 1.053), 0.004)
            for z in (0.805, 1.374):
                k.box("rust", (centre, y + side * 0.202, z), (2.18, 0.038, 0.064), 0.012)
                for i in range(5):
                    k.screw((centre + (i - 2) * 0.51, y + side * 0.221, z), Y * side, 0.02)
        else:
            k.box("blue", (centre, y, 1.09), (2.162, 0.35, 1.234))
            k.mark("cooler", (centre, y + side * 0.18, 1.09), 2.15, 1.171, Y * side)
    k.plate("town", (centre, -1.072, 1.418), 1.54, 0.43, trim="yellow")
    k.plate("line", (centre, -1.079, 0.777), 1.04, 0.266)
    k.plate("service", (centre, 1.109, 1.1), 1.21, 0.312, Y)
    if k.mid:
        k.group("Oil conservator")
        k.disc("steel", (-1.88, 0.06, 1.13), Z, 0.185, 1.36, 24, 0.055)
        for z in (0.58, 1.69):
            k.disc("rust", (-1.88, 0.06, z), Z, 0.206, 0.095, 20)
            k.rod("iron", (-1.67, 0.06, z), (-1.97, 0.06, z), 0.092)
        k.hose(
            "bronze",
            [(-1.88, 0.06, 1.74), (-1.88, 0.06, 1.945), (-1.77, 0.06, 2.009), (-1.58, 0.06, 2.016)],
            0.044,
        )
        glass_level(k, (-1.888, -0.136, 1.111), 0.782)
        k.dial((-1.89, -0.181, 1.656), 0.134, 0.43)
    k.group("Three phase bus")
    for j, x in enumerate((-1.163, -0.39, 0.383)):
        bushing(k, (x, 0.338, 2.198), 0.91, 6, "ivory")
        bushing(k, (x, -0.293, 2.198), 0.551, 3, "glass")
        band = ("red", "yellow", "teal")[j]
        k.disc(band, (x, 0.338, 3.034), Z, 0.084, 0.054, 16, 0.005)
        k.hose(
            "rubber",
            [
                (x, 0.338, 3.108),
                (x, 0.337, 3.236),
                (x - 0.045, 0.12, 3.277),
                (x + 0.048, -0.197, 3.13),
                (x, -0.302, 2.86),
                (x, -0.293, 2.742),
            ],
            0.034,
            12,
            6,
        )
        if k.mid:
            k.hose(
                "iron",
                [
                    (x, 0.391, 3.075),
                    (x, 0.645, 2.85),
                    (x, 0.896, 2.38),
                    (x, 1.083, 2.109),
                    (x + 0.153, 1.113, 1.895),
                    (x + 0.253, 0.67, 1.578),
                ],
                0.036,
                10,
                5,
            )
            k.disc(band, (x, -0.293, 2.718), Z, 0.078, 0.036, 16)
        for side in (-1, 1):
            for delta in (-0.23, 0.23):
                k.screw((x + delta, side * 0.624 + 0.06, 2.214), Z, 0.029)
    k.group("Disconnect cabinet")
    k.box("iron", (1.564, -0.073, 1.132), (0.936, 1.245, 1.724), 0.078)
    k.box("blue", (1.564, -0.085, 1.128), (0.88, 1.228, 1.628), 0.05)
    k.box("yellow", (1.564, -0.713, 1.146), (0.846, 0.119, 1.563), 0.044)
    k.box("blue", (1.564, -0.105, 2.067), (1.051, 1.438, 0.167), 0.043)
    k.box("steel", (1.564, -0.156, 2.015), (1.065, 1.426, 0.031), 0.01)
    k.plate("breaker", (1.564, -0.771, 1.784), 0.735, 0.195)
    k.plate("power", (1.564, -0.771, 1.027), 0.661, 0.133)
    k.box("iron", (1.553, -0.8, 1.391), (0.722, 0.082, 0.436), 0.026)
    for i, angle in enumerate((-0.64, 0.25, 0.55)):
        x = 1.344 + 0.211 * i
        if k.mid:
            k.dial((x, -0.861, 1.446), 0.096, angle)
        k.bulb(("ice", "honey", "red")[i], (x, -0.846, 1.251), 0.036)
    vent(k, (1.557, -0.774, 0.609), 0.59, 0.314, slats=5)
    vent(k, (2.033, -0.03, 1.481), 0.803, 0.604, X)
    k.plate("line", (2.035, -0.11, 0.891), 0.87, 0.25, X)
    beacon(k, (1.823, -0.454, 2.146), 0.11, "honey")
    if k.mid:
        k.handle((1.893, -0.764, 0.671), 0.342, 0.111, 0.024, True)
        for z in (0.476, 1.242, 1.735):
            k.disc("iron", (1.122, -0.758, z), Z, 0.041, 0.175, 16)
        for y in (-0.22, 0.23):
            k.hose(
                "rubber",
                [
                    (0.809, y, 2.202),
                    (0.844, y, 2.412),
                    (1.082, y, 2.569),
                    (1.451, y, 2.418),
                    (1.541, y, 2.14),
                ],
                0.064,
                11,
                5,
            )
            for x in (0.806, 1.545):
                k.disc("bronze", (x, y, 2.212), Z, 0.094, 0.143, 8)
        for y in (0.82, 1.023):
            k.hose(
                "rubber",
                [
                    (1.74, 0.505, 1.841),
                    (1.693, y, 1.755),
                    (1.42, y, 0.652),
                    (0.964, y, 0.52),
                    (0.83, 0.535, 0.577),
                ],
                0.048,
            )
        k.plate("serial", (1.569, 0.552, 1.203), 0.648, 0.18, Y)


models = {"town_substation": (town_substation, None, 0)}


def pike_filter(k):
    foot(k, 4.38, 2.37, "teal", "dash")
    k.group("Service bridge")
    k.box("iron", (0, 0.732, 1.406), (3.47, 0.14, 0.153), 0.021)
    for x in (-1.552, 1.552):
        k.box("steel", (x, 0.756, 1.266), (0.143, 0.132, 2.081), 0.024)
        k.beam("iron", (x, 0.717, 0.941), (x, 0.18, 0.315), 0.11, 0.11, 0.014)
    # A and B vessels have a dished welded cap at both ends.
    for s in (-1, 1):
        k.group("Pressure vessel " + ("A" if s == -1 else "B"))
        x = s * 0.904
        y = 0.155
        p = V((x, y, 0))
        shape = [
            (0.382, 0.164),
            (0.448, 0.419),
            (0.573, 0.554),
            (0.746, 0.61),
            (2.435, 0.61),
            (2.607, 0.551),
            (2.721, 0.435),
            (2.792, 0.262),
            (2.816, 0.152),
        ]
        k.mill("teal", p, Z, shape, 40)
        k.disc("ivory", (x, y, 1.744), Z, 0.62, 0.375, 40, 0.013)
        k.disc("steel", (x, y, 2.812), Z, 0.208, 0.14, 24, 0.02)
        for z in (0.736, 2.403):
            k.disc("rust", (x, y, z), Z, 0.656, 0.112, 40, 0.014)
            if k.mid:
                for dz in (-0.05, 0.05):
                    k.ring("steel", (x, y, z + dz), Z, 0.654, 0.014, 40, 6)
                k.bolt_circle((x, y, z + 0.056), Z, 0.638, 14, 0.019, "bronze")
        for dx in (-0.356, 0.356):
            for dy in (-0.316, 0.316):
                k.box("iron", (x + dx, y + dy, 0.482), (0.147, 0.154, 0.465), 0.017)
                if k.mid:
                    k.box("rust", (x + dx, y + dy, 0.291), (0.236, 0.253, 0.082), 0.016)
        flange(k, (x, y, 2.887), Z, 0.133, "rust")
        k.rod("teal", (x, y, 2.81), (x, y, 3.04), 0.123)
        k.box("iron", (x, -0.482, 1.767), (0.675, 0.233, 0.712), 0.045)
        k.dial((x, -0.618, 1.842), 0.281, s * 0.949)
        k.plate("feed" if s == -1 else "clean", (x, -0.604, 1.494), 0.629, 0.119)
        if k.mid:
            glass_level(k, (x + s * 0.482, -0.264, 1.62), 1.253)
            k.disc("steel", (x, 0.735, 1.694), Y, 0.256, 0.209, 24, 0.023)
            k.bolt_circle((x, 0.84, 1.694), Y, 0.201, 8, 0.028, "iron")
            k.plate("serial", (x, 0.84, 1.687), 0.384, 0.097, Y)
            for z in (1.46, 2.046):
                for dx in (-0.301, 0.301):
                    k.screw((x + dx, -0.602, z), r=0.019, finish="bronze")
        k.group("Riser")
        x = s * 1.826
        k.rod("teal", (x, 0.15, 0.637), (x, 0.15, 2.481), 0.142, 24)
        for z in (0.943, 2.164):
            flange(k, (x, 0.15, z), Z, 0.149, "iron")
        k.hose(
            "teal",
            [
                (x, 0.15, 2.39),
                (x, 0.15, 2.802),
                (x - s * 0.092, 0.15, 3.042),
                (x - s * 0.273, 0.15, 3.122),
                (s * 0.6, 0.15, 3.122),
            ],
            0.141,
            24,
            4,
        )
        k.hose(
            "teal",
            [
                (x, 0.15, 0.84),
                (x, 0.15, 0.606),
                (x, -0.006, 0.477),
                (x, -0.489, 0.471),
                (x, -0.755, 0.547),
                (x, -0.807, 0.814),
            ],
            0.143,
            22,
            5,
        )
        k.rod("ivory", (x, 0.151, 1.331), (x, 0.151, 1.803), 0.148, 24)
        k.rod("iron", (x, 0.15, 1.517), (x, -0.171, 1.517), 0.099)
        k.disc("bronze", (x, -0.161, 1.517), Y, 0.157, 0.086, 8)
        k.wheel((x, -0.246, 1.517), FRONT, 0.245)
        if k.mid:
            k.disc("steel", (x, -0.78, 0.701), Z, 0.17, 0.107, 20, 0.017)
            k.hose(
                "bronze",
                [
                    (x, 0.15, 2.52),
                    (x + s * 0.15, 0.18, 2.426),
                    (x + s * 0.208, 0.206, 1.988),
                    (x + s * 0.219, 0.21, 1.053),
                    (x + s * 0.182, 0.138, 0.714),
                    (x, 0.15, 0.618),
                ],
                0.031,
                10,
                5,
            )
            for z in (1.141, 1.921):
                k.box("steel", (x + s * 0.159, 0.18, z), (0.205, 0.144, 0.06), 0.012)
    k.group("Inlet and return headers")
    k.rod("teal", (-0.868, 0.15, 3.122), (0.868, 0.15, 3.122), 0.142, 24)
    for x in (-0.569, 0.51):
        flange(k, (x, 0.15, 3.122), X, 0.148, "rust")
    k.disc("ivory", (0, 0.15, 3.122), X, 0.151, 0.633, 24)
    k.disc("teal", (0, -0.809, 0.915), X, 0.156, 3.706, 28, 0.022)
    for x in (-1.427, -0.533, 0.493, 1.367):
        flange(k, (x, -0.809, 0.915), X, 0.147, "rust")
    for x in (-0.904, 0.904):
        k.rod("teal", (x, 0.117, 0.911), (x, -0.8, 0.912), 0.159, 20)
        k.disc("iron", (x, -0.809, 0.915), Y, 0.217, 0.353, 16, 0.017)
        k.rod("bronze", (x, -0.944, 0.915), (x, -1.11, 0.915), 0.06)
        k.wheel((x, -1.12, 0.915), FRONT, 0.286, spokes=6)
        k.box("iron", (x, -0.809, 0.479), (0.171, 0.228, 0.467), 0.02)
        k.box("rust", (x, -0.81, 0.715), (0.272, 0.23, 0.113), 0.021)
    k.plate("flush", (0, -0.957, 0.915), 0.732, 0.193)
    k.box("iron", (0, -0.493, 2.522), (1.776, 0.172, 0.563), 0.039)
    k.plate("pike", (0, -0.58, 2.528), 1.691, 0.461, trim="bronze")
    for x in (-0.742, 0.742):
        k.box("iron", (x, -0.373, 2.496), (0.106, 0.252, 0.324), 0.023)
        if k.mid:
            k.rod("bronze", (x * 0.544, -0.411, 2.51), (x * 0.544, -0.411, 2.162), 0.026)
            k.rod("bronze", (x * 0.544, -0.411, 2.163), (x * 0.963, -0.462, 2.072), 0.026)
    if k.mid:
        k.group("Wash water bypass")
        k.hose(
            "bronze",
            [
                (-1.64, 0.148, 3.125),
                (-1.641, 0.663, 3.07),
                (-1.606, 0.937, 2.88),
                (-1.604, 0.943, 2.214),
                (-1.419, 1.01, 2.07),
                (1.415, 1.01, 2.07),
                (1.609, 0.914, 2.231),
                (1.629, 0.889, 2.956),
                (1.641, 0.150, 3.122),
            ],
            0.056,
        )
        for x in (-1.32, 1.32):
            k.rod("iron", (x, 0.469, 2.075), (x, 1.057, 2.075), 0.081)
        k.plate("flush", (0, 1.06, 2.074), 0.709, 0.134, Y)


models["pike_filter"] = (pike_filter, None, 0)


def redline_checkpoint(k):
    """Armoured Redline control room with a recessed reader and a barrier roller."""
    foot(k, 4.326, 2.513, "red", "safety")
    k.group("Guard booth")
    x = -0.327
    k.taper("iron", (x, 0.052, 0.833), (3.48, 2.19), (3.16, 1.869), 1.187, 0.051)
    k.box("black", (x, 0.055, 1.271), (3.205, 1.943, 0.256), 0.034)
    k.box("glass", (x, 0.055, 1.875), (3.063, 1.8, 1.193), 0.092)
    k.box("red", (x, 0.052, 2.552), (3.431, 2.1, 0.39), 0.042)
    k.taper("iron", (x, 0.028, 2.75), (3.593, 2.295), (3.377, 2.126), 0.138, 0.026)
    k.box("steel", (x, 0.028, 2.708), (3.619, 2.321, 0.042), 0.014)
    k.box("red", (x, -0.923, 2.469), (3.55, 0.494, 0.171), 0.033, rx(0.035))
    k.box("iron", (x, -1.145, 2.399), (3.475, 0.067, 0.058), 0.011)
    k.box("iron", (x, -0.99, 1.323), (3.406, 0.323, 0.106), 0.013)
    k.mark("safety", (x, -1.154, 1.325), 2.963, 0.078)
    # The armour strips taper toward the slit windows.
    for i in (-1, 1):
        for s in (-1, 1):
            xi = x + 1.465 * i
            k.prism(
                "red",
                [
                    (xi - 0.104, 1.303),
                    (xi + 0.104, 1.303),
                    (xi + 0.104 + i * 0.082, 2.499),
                    (xi - 0.104 + i * 0.082, 2.499),
                ],
                s * 0.82 - 0.173,
                s * 0.82 + 0.173,
                edge=0.023,
            )
            k.prism(
                "red",
                [
                    (xi - 0.147 - i * 0.041, 0.307),
                    (xi + 0.146 + i * 0.041, 0.307),
                    (xi + 0.13 - i * 0.061, 1.306),
                    (xi - 0.145 - i * 0.061, 1.306),
                ],
                s * 0.872 - 0.167,
                s * 0.872 + 0.167,
                edge=0.026,
            )
            if k.mid:
                k.box("iron", (xi + i * 0.04, s * 0.992, 1.835), (0.112, 0.052, 1.05), 0.009)
                for z in (1.447, 1.988, 2.292):
                    k.screw((xi + i * 0.04, s * 1.021, z), s * Y, 0.028)
        for j in (-1, 1):
            k.box("iron", (x + i * 0.55, 0.052 + j * 0.916, 1.879), (0.093, 0.116, 1.124), 0.019)
        k.box("ivory", (x, i * 0.953, 2.269), (3.061, 0.106, 0.128), 0.022)
        if k.mid:
            for z in (1.493, 1.636):
                k.rod("steel", (x - 1.464, i * 0.978, z), (x + 1.464, i * 0.978, z), 0.025, 12)
            k.box("black", (x + i * 1.55, 0, 1.829), (0.122, 0.077, 1.14), 0.018)
            for z in (1.566, 1.786, 2.017):
                k.box("steel", (x + i * 1.565, 0, z), (0.095, 1.731, 0.052), 0.013)
        for u in (-0.89, 0.89):
            k.box("red", (x + u, i * 0.972, 0.795), (1.01, 0.131, 0.9), 0.026, rx(i * 0.126))
            k.box("steel", (x + u, i * 1.034, 0.45), (1.03, 0.097, 0.128), 0.017)
            for du in (-0.438, 0.438):
                for z in (0.574, 1.145):
                    k.screw((x + u + du, i * (1.043 - (z - 0.798) * 0.124), z), i * Y, 0.025)
    k.group("Inspector window")
    for s in (-1, 1):
        k.box("iron", (x + s * 1.13, -0.957, 1.941), (0.453, 0.081, 0.478), 0.023)
        k.plate("mesh", (x + s * 1.13, -1, 1.937), 0.417, 0.423)
        k.box("black", (x + s * 1.13, -1.003, 1.657), (0.465, 0.139, 0.051), 0.01)
    k.box("red", (x, -0.994, 0.791), (0.802, 0.193, 0.946), 0.026)
    k.plate("halt", (x, -1.09, 0.988), 0.759, 0.225)
    vent(k, (x, -1.083, 0.6), 0.657, 0.276, slats=4)
    k.plate("gate", (x - 0.896, -1.056, 0.841), 0.782, 0.254)
    k.plate("access", (x + 0.896, -1.052, 0.828), 0.797, 0.267)
    k.plate("redline", (x, -1.167, 2.623), 1.819, 0.476, trim="red")
    k.plate("gate", (x, 1.106, 2.543), 1.236, 0.297, Y)
    if k.mid:
        k.box("black", (x, -1.178, 1.374), (1.061, 0.244, 0.067), 0.014)
        k.box("steel", (x, -1.194, 1.411), (1.091, 0.243, 0.035), 0.011)
        k.box("iron", (x, 0.981, 0.793), (0.851, 0.155, 0.941), 0.019)
        vent(k, (x, 1.062, 0.83), 0.728, 0.63, Y)
        for z in (0.562, 0.88, 1.174):
            k.box("red", (x - 1.655, 0.056, z), (0.117, 1.445, 0.289), 0.017)
        k.plate("safety", (x - 1.718, 0.04, 0.878), 1.331, 0.12, -X)
        for i in (-1, 1):
            k.box("black", (x + i * 1.228, -1.155, 2.496), (0.42, 0.084, 0.107), 0.018)
            k.mark("lamp_red", (x + i * 1.228, -1.199, 2.498), 0.339, 0.066)
    k.group("Traffic signal")
    k.box("iron", (1.719, -0.301, 1.659), (0.453, 0.739, 2.801), 0.064)
    k.box("red", (1.719, -0.315, 0.988), (0.62, 0.972, 1.458), 0.046)
    for z in (0.51, 1.395, 1.675):
        k.box("steel", (1.719, -0.288, z), (0.661, 1.05, 0.099), 0.02)
    k.box("black", (1.719, -0.646, 2.303), (0.625, 0.487, 1.274), 0.069)
    for i, color in enumerate(("red", "honey", "green")):
        z = 2.688 - i * 0.385
        k.disc("steel", (1.719, -0.869, z), FRONT, 0.182, 0.124, 28, 0.012)
        k.disc("red" if not i else "glass", (1.719, -0.932, z), FRONT, 0.152, 0.049, 28, 0.016)
        if not i:
            k.mark("lamp_red", (1.719, -0.96, z), 0.259, 0.259, round_face=32)
        if k.mid:
            k.ring("black", (1.719, -0.965, z), FRONT, 0.154, 0.018, 32, 6)
            k.box("red", (1.719, -0.967, z + 0.17), (0.473, 0.356, 0.044), 0.016, rx(0.105))
    k.plate("panel", (1.719, -0.809, 1.02), 0.382, 0.452)
    k.box("black", (1.721, -0.846, 0.726), (0.433, 0.174, 0.095), 0.013)
    k.mark("lamp_ice", (1.72, -0.935, 0.742), 0.34, 0.027)
    k.plate("danger", (2.034, -0.306, 0.915), 0.824, 0.372, X)
    k.group("Rooftop communications")
    k.box("red", (-1.319, 0.145, 2.898), (0.958, 1.144, 0.189), 0.038)
    for x2 in (-1.614, -1.287):
        k.disc("iron", (x2, 0.432, 3.026), Z, 0.096, 0.148, 16)
        k.disc("steel", (x2, 0.432, 3.245), Z, 0.022, 0.407 if x2 < -1.4 else 0.289, 12)
    for xx, yy, r in ((-1.437, -0.162, 0.151), (1.716, -0.324, 0.135)):
        beacon(k, (xx, yy, 2.991 if xx < 0 else 3.017), r, "red")
    k.box("iron", (0.411, 0.19, 2.947), (0.957, 1.093, 0.282), 0.04)
    k.mark("mesh", (0.411, 0.19, 3.09), 0.787, 0.916, Z, Y)
    if k.mid:
        for i in range(4):
            k.box("steel", (0.411, 0.191 + (i - 1.5) * 0.219, 3.106), (0.876, 0.029, 0.044), 0.006)
        k.hose(
            "rubber",
            [
                (0.863, 0.401, 2.889),
                (1.215, 0.402, 2.88),
                (1.47, 0.367, 2.729),
                (1.728, 0.128, 2.532),
                (1.728, 0.052, 2.373),
            ],
            0.049,
        )
        k.rod("steel", (1.25, 0.036, 0.846), (1.718, 0.037, 0.842), 0.135, 20)
        k.box("iron", (1.728, 0.598, 0.599), (0.581, 0.698, 0.682), 0.043)
        k.disc("red", (1.728, 0.911, 0.812), Y, 0.279, 0.246, 21, 0.042)
        k.disc("steel", (1.728, 1.056, 0.812), Y, 0.115, 0.112, 16, 0.024)


models["redline_checkpoint"] = (redline_checkpoint, None, 0)


def sprocket(k, p, axis, r, h, teeth, coat):
    """Machined gear blank, keyed hub, relief and radial teeth."""
    p = V(p)
    u = Z.cross(axis)
    k.disc(coat, p, axis, r * 0.93, h, 36, 0.016)
    k.disc("iron", p + axis * 0.43 * h, axis, r * 0.754, 0.39 * h, 36, 0.014)
    k.disc("bronze", p + axis * 0.54 * h, axis, r * 0.312, h * 0.724, 24, 0.012)
    k.disc("steel", p + axis * 0.936 * h, axis, r * 0.174, h * 0.348, 8, 0.011)
    if k.mid:
        for i in range(teeth):
            a = i * tau / teeth
            d = Z * cos(a) + u * sin(a)
            k.beam(coat, p + d * r * 0.892, p + d * r * 1.054, h, r * 2.96 / teeth, 0.011)
        for j in range(6):
            a = j * pi / 3
            d = Z * cos(a) + u * sin(a)
            k.beam(
                coat,
                p + axis * 0.593 * h + d * r * 0.256,
                p + axis * 0.593 * h + d * r * 0.824,
                h * 0.406,
                r * 0.132,
                0.009,
            )
            k.screw(p + axis * 0.802 * h + d * r * 0.632, axis, r * 0.042)
        k.bolt_circle(p + axis * 0.89 * h, axis, r * 0.234, 6, r * 0.034, "iron")


def scrap_winch(k):
    foot(k, 4.076, 2.707, "orange")
    k.group("Spool")
    centre = V((-0.203, 0.089, 1.124))
    k.disc("rust", centre, X, 0.549, 1.954, 48, 0.04)
    k.disc("iron", centre, X, 0.594, 1.938, 48, 0.018)
    k.disc("steel", centre, X, 0.15, 2.673, 20)
    if k.mid:
        # One continuous heavy cable has a lead across the drum.
        loops = 21
        n = 40 if k.near else 18
        path = [
            centre + V((0.944 - 1.874 * i / (n * loops), -0.597 * cos(i * tau / n), 0.597 * sin(i * tau / n)))
            for i in range(n * loops + 1)
        ]
        k.hose("steel", path, 0.043, 9, straight=True)
    for s in (-1, 1):
        p = centre + X * s * 1.001
        k.disc("orange", p, X, 0.774, 0.114, 48, 0.02)
        k.disc("black", p + X * s * 0.049, X, 0.633, 0.059, 40)
        if k.mid:
            k.ring("alloy", p - X * s * 0.051, X, 0.748, 0.025, 48, 6)
        k.bolt_circle(p + X * s * 0.057, s * X, 0.704, 14, 0.031, "iron")
        k.group("Bearing towers")
        x = centre.x + s * 1.158
        k.prism(
            "iron",
            [
                (-0.969, 0.284),
                (1.011, 0.284),
                (0.436, 1.311),
                (0.264, 1.423),
                (-0.133, 1.423),
                (-0.357, 1.204),
            ],
            x - 0.074,
            x + 0.074,
            axis=0,
            edge=0.034,
        )
        k.disc("orange", (x, 0.089, 1.124), X, 0.299, 0.237, 32, 0.026)
        k.box("orange", (x, 0.021, 0.358), (0.34, 2.074, 0.177), 0.034)
        if k.mid:
            for y in (-0.75, 0.83):
                k.beam(
                    "orange", (x + s * 0.062, y, 0.408), (x + s * 0.062, 0.089, 1.124), 0.138, 0.087, 0.018
                )
                k.screw((x + s * 0.119, y, 0.444), Z, 0.03)
    k.group("Planetary reduction drive")
    for x, h, r, coat in (
        (1.213, 0.39, 0.466, "steel"),
        (1.262, 0.262, 0.499, "rust"),
        (1.509, 0.511, 0.429, "teal"),
    ):
        k.disc(coat, (x, 0.089, 1.124), X, r, h, 32, 0.026)
    k.box("iron", (1.457, 0.089, 0.519), (0.67, 0.648, 0.487), 0.035)
    k.box("teal", (1.459, 0.089, 1.611), (0.469, 0.395, 0.287), 0.025)
    k.plate("limit", (1.461, -0.108, 1.631), 0.446, 0.131)
    if k.mid:
        for i in range(18):
            v = rx(i * tau / 18) @ Z
            k.box(
                "iron", V((1.593, 0.089, 1.124)) + 0.433 * v, (0.424, 0.041, 0.092), 0.008, rx(i * tau / 18)
            )
    sprocket(k, (1.811, 0.089, 1.124), X, 0.491, 0.165, 21, "orange")
    sprocket(k, (-1.571, 0.089, 1.124), -X, 0.586, 0.178, 24, "yellow")
    k.group("Cable rollers")
    k.disc("alloy", (-0.211, -0.88, 0.768), X, 0.086, 2.354, 20, 0.018)
    k.disc("black", (-0.211, -0.88, 1.048), X, 0.099, 2.354, 20, 0.018)
    for x in (-1.325, 0.901):
        k.box("iron", (x, -0.91, 0.686), (0.152, 0.359, 0.88), 0.022)
        k.disc("orange", (x, -1.102, 0.95), Z, 0.086, 0.444, 20, 0.015)
    k.rod("steel", (-0.923, -0.398, 1.031), (-0.957, -0.829, 0.908), 0.042)
    k.box("orange", (-0.205, -1.07, 0.47), (2.434, 0.213, 0.332), 0.033)
    k.plate("scrap", (-0.205, -1.179, 0.479), 1.314, 0.304)
    for x in (-1.13, 0.72):
        k.mark("hazard", (x, -1.179, 0.468), 0.437, 0.23)
    k.group("Rope picker")
    k.box("orange", (-1.764, 0.694, 1.441), (0.299, 0.409, 2.429), 0.037)
    k.beam("iron", (-1.771, -0.367, 0.293), (-1.771, 0.684, 1.688), 0.177, 0.153, 0.015)
    k.beam("orange", (-1.77, 0.68, 2.496), (-0.923, -0.874, 2.766), 0.238, 0.284, 0.026)
    k.beam("steel", (-1.771, 0.694, 1.969), (-1.389, 0.054, 2.53), 0.113, 0.103, 0.013)
    k.box("iron", (-1.76, 0.693, 2.544), (0.412, 0.452, 0.328), 0.041)
    k.rod("steel", (-1.562, -0.333, 1.136), (-1.693, 0.723, 2.551), 0.039)
    k.rod("steel", (-1.697, 0.724, 2.569), (-0.961, -0.783, 2.844), 0.039)
    for x in (-1.079, -0.837):
        k.box("orange", (x, -0.855, 2.747), (0.068, 0.515, 0.366), 0.026)
        k.disc("steel", (x, -0.863, 2.734), X, 0.079, 0.151, 8, 0.012)
    k.disc("black", (-0.955, -0.863, 2.735), X, 0.228, 0.183, 32, 0.028)
    k.rod("steel", (-0.956, -1.063, 2.767), (-0.956, -1.063, 2.142), 0.039)
    k.rod("steel", (-0.957, -0.846, 0.923), (-0.956, -1.059, 1.579), 0.039)
    k.box("iron", (-0.956, -1.063, 2.094), (0.32, 0.22, 0.261), 0.043)
    k.mark("hazard", (-0.956, -1.175, 2.102), 0.281, 0.151)
    k.hook((-0.956, -1.059, 1.994), 0.553)
    if k.mid:
        k.group("Hand control")
        k.box("iron", (1.581, -0.905, 0.681), (0.514, 0.432, 0.884), 0.028)
        k.box("yellow", (1.58, -0.99, 1.129), (0.573, 0.512, 0.239), 0.034, rx(0.28))
        k.plate("winch", (1.578, -1.124, 0.804), 0.488, 0.157)
        k.plate("pull", (1.579, -1.124, 0.552), 0.397, 0.127)
        for s in (-1, 1):
            x = 1.582 + 0.148 * s
            k.disc("iron", (x, -1.018, 1.295), Z, 0.063, 0.201, 12)
            k.disc("red" if s == -1 else "teal", (x, -1.018, 1.418), Z, 0.081, 0.172, 16, 0.026)
        k.hose(
            "rubber",
            [
                (1.47, -0.707, 0.865),
                (1.219, -0.581, 0.792),
                (1.197, -0.474, 0.511),
                (1.359, -0.266, 0.413),
                (1.42, -0.18, 0.571),
            ],
            0.047,
        )
        k.hose(
            "bronze",
            [
                (1.451, 0.22, 1.698),
                (1.45, 0.63, 1.514),
                (1.296, 0.739, 0.657),
                (1.329, 0.481, 0.438),
                (1.626, 0.332, 0.487),
            ],
            0.036,
        )


models["scrap_winch"] = (scrap_winch, None, 0)


def crusher_rolls(k):
    """Recirculating jaw crusher with a cutaway in the feed guard."""
    foot(k, 4.192, 2.69, "yellow")
    k.group("Chute")
    for s in (-1, 1):
        x = s * 1.391
        k.box("iron", (x, 0, 0.581), (0.417, 1.931, 0.711), 0.047)
        k.box("yellow", (x, -0.838, 0.776), (0.336, 0.48, 1.105), 0.032)
        k.box("steel", (x, 0, 0.355), (0.609, 2.291, 0.188), 0.022)
        k.beam("steel", (x + s * 0.23, -1.014, 0.348), (x + s * 0.23, 0.392, 0.883), 0.172, 0.162, 0.026)
        k.box("yellow", (x, -0.016, 1.631), (0.224, 1.824, 1.704), 0.057)
        k.box("black", (x, -0.908, 1.674), (0.266, 0.137, 1.652), 0.021)
        for z in (1.074, 1.955):
            k.box("rust", (x, -0.992, z), (0.362, 0.174, 0.243), 0.016)
            k.screw((x, -1.079, z), r=0.057)
        k.plate("danger", (x, -0.978, 1.513), 0.157, 0.411)
    k.box("black", (0, 0.588, 0.973), (2.514, 0.307, 1.315), 0.03)
    k.box("iron", (0, 0.76, 1.585), (2.857, 0.291, 1.726), 0.04)
    k.box("steel", (0, -0.437, 0.551), (2.383, 1.717, 0.132), 0.018, rx(0.188))
    k.box("iron", (0, -1.215, 0.438), (2.418, 0.19, 0.133), 0.018)
    k.mark("hazard", (0, -1.313, 0.44), 2.311, 0.085)
    if k.mid:
        for i in range(13):
            k.box("iron", ((i - 6) * 0.173, -0.439, 0.618), (0.038, 1.689, 0.04), 0.007, rx(0.188))
    k.group("Counter rotating rotors")
    for j in range(2):
        z = 1.065 + 0.913 * j
        y = -0.256 + 0.051 * j
        k.disc("rust", (0, y, z), X, 0.319, 2.758, 40, 0.022)
        k.disc("black", (0, y, z), X, 0.333, 2.575, 36, 0.021)
        for i in range(9):
            x = (i - 4) * 0.275 + 0.068 * (1 - 2 * j)
            k.disc("steel", (x, y, z), X, 0.419, 0.12, 28, 0.012)
            if k.near:
                k.disc("rust", (x - 0.098, y, z), X, 0.354, 0.061, 24, 0.008)
            n = 7 if k.mid else 4
            for tooth in range(n):
                a = (tooth / n + 0.028 * i + j * 0.084) * tau
                # Each row is offset half a blade pitch to clear the opposing teeth.
                tab = [
                    (y + u * cos(a) - v * sin(a), z + v * cos(a) + u * sin(a))
                    for u, v in ((-0.157, 0.358), (0.145, 0.358), (0.14, 0.53), (0.046, 0.517))
                ]
                k.prism(
                    "alloy" if (i + tooth) % 3 else "steel", tab, x - 0.058, x + 0.058, axis=0, edge=0.009
                )
        for s in (-1, 1):
            k.disc("iron", (s * 1.502, y, z), X, 0.425, 0.236, 32, 0.017)
            k.disc("rust", (s * 1.641, y, z), X, 0.299, 0.232, 32, 0.016)
            sprocket(k, (s * 1.735, y, z), s * X, 0.458, 0.194, 18, "orange" if j else "steel")
    k.group("Infeed")
    for s in (-1, 1):
        x = 1.534 * s
        k.prism(
            "yellow",
            [(1.271 * s, 2.291), (1.517 * s, 2.311), (1.954 * s, 3.198), (1.767 * s, 3.224)],
            -0.789,
            1.055,
            edge=0.023,
        )
        k.box("rust", (s * 1.741, 0.117, 2.791), (0.128, 2.055, 1.153), 0.013, ry(s * 0.439))
        k.box("iron", (s * 1.887, 0.089, 3.214), (0.217, 2.248, 0.167), 0.023)
        k.box("orange", (s * 1.551, 0.584, 1.538), (0.297, 0.601, 1.716), 0.027)
        k.beam("steel", (s * 1.563, 0.623, 2.305), (s * 1.869, 0.63, 3.225), 0.131, 0.169, 0.016)
        if k.mid:
            k.beam("steel", (s * 1.312, -0.863, 2.223), (s * 1.789, -1.037, 3.21), 0.137, 0.154, 0.011)
            for z in (1.097, 1.441, 1.788, 2.134):
                k.screw((s * 1.702, 0.574, z), s * X, 0.048)
            k.rod("rubber", (x, 0.585, 2.051), (x, 0.9, 2.411), 0.081)
    k.prism(
        "iron", [(-1.459, 2.231), (1.459, 2.231), (1.814, 3.257), (-1.814, 3.257)], 0.907, 1.123, edge=0.025
    )
    k.prism(
        "yellow",
        [(-1.447, 2.301), (1.447, 2.301), (1.795, 2.897), (-1.795, 2.897)],
        -1.076,
        -0.806,
        edge=0.024,
    )
    k.box("black", (0, -0.949, 2.333), (2.941, 0.234, 0.116), 0.013)
    k.box("steel", (0, -0.96, 2.922), (3.677, 0.272, 0.127), 0.013)
    k.box("yellow", (0, 1.048, 3.23), (3.97, 0.239, 0.163), 0.019)
    k.plate("crusher", (0, -1.076, 2.614), 1.757, 0.479)
    k.plate("hand", (0, 1.134, 2.71), 1.632, 0.392, Y)
    for s in (-1, 1):
        k.plate("hazard", (s * 1.24, -1.078, 2.622), 0.518, 0.353)
        if k.mid:
            k.bulb("red", (s * 1.648, -1.113, 2.915), 0.066)
            k.box("iron", (s * 1.22, 0.982, 1.565), (0.179, 0.186, 1.656), 0.024)
        if k.near:
            for z in (2.404, 2.818):
                k.screw((s * 1.426, -1.079, z), r=0.029)
    k.group("Drive service")
    k.disc("teal", (0, 1.02, 1.106), X, 0.326, 2.284, 28, 0.023)
    k.box("red", (0, 1.108, 1.764), (1.454, 0.27, 0.616), 0.041)
    k.plate("shear", (0, 1.248, 1.799), 1.168, 0.287, Y)
    if k.mid:
        for i in range(13):
            k.disc("iron", (-0.941 + 0.154 * i, 1.02, 1.105), X, 0.372, 0.041, 28)
        for s in (-1, 1):
            k.hose(
                "rubber",
                [
                    (s * 0.906, 1.049, 1.211),
                    (s * 0.917, 1.157, 1.619),
                    (s * 0.835, 1.156, 1.937),
                    (s * 0.451, 1.115, 2.096),
                    (s * 0.38, 1.113, 1.973),
                ],
                0.052,
            )
            k.rod("iron", (s * 1.025, 1.019, 1.115), (s * 1.364, 0.745, 1.129), 0.174, 20)
        k.plate("cut", (-1.505, -0.838, 0.643), 0.441, 0.152)


models["crusher_rolls"] = (crusher_rolls, None, 0)


def vault_lock(k):
    """Decommissioned airlock. No opening or route is implied by the sealed centre."""
    k.group("Armored casing")
    outline = [
        (-2.167, 0.105),
        (2.167, 0.105),
        (2.167, 3.541),
        (1.586, 4.093),
        (-1.586, 4.093),
        (-2.167, 3.541),
    ]
    k.prism("iron", outline, -0.133, 0.653, edge=0.062)
    k.prism("blue", [(x * 0.98, z * 0.965 + 0.091) for x, z in outline], -0.213, -0.096, edge=0.025)
    k.prism("blue", [(x * 0.952, z * 0.924 + 0.176) for x, z in outline], 0.598, 0.739, edge=0.021)
    k.box("iron", (0, 0.041, 0.125), (4.803, 2.161, 0.25), 0.058)
    k.box("steel", (0, 0.042, 0.26), (4.785, 2.141, 0.085), 0.016)
    k.box("iron", (0, 0.189, 4.046), (3.495, 1.044, 0.215), 0.045)
    k.box("yellow", (0, -0.302, 4.112), (3.547, 0.303, 0.137), 0.025)
    for s in (-1, 1):
        k.prism(
            "iron",
            [(-0.818, 0.199), (1.013, 0.199), (0.599, 3.695), (-0.394, 3.695)],
            2.08 * s - 0.188,
            2.08 * s + 0.188,
            axis=0,
            edge=0.039,
        )
        k.box("yellow", (s * 2.072, -0.521, 1.911), (0.443, 0.276, 3.261), 0.044)
        k.box("black", (s * 2.072, -0.666, 1.887), (0.346, 0.113, 2.304), 0.035)
        k.box("iron", (s * 2.096, -0.564, 0.523), (0.514, 0.542, 0.454), 0.06)
        k.mark("hazard", (s * 2.096, -0.841, 0.534), 0.445, 0.273)
        k.beam("yellow", (s * 2.097, -0.532, 3.436), (s * 1.465, -0.532, 4.054), 0.273, 0.238, 0.025)
        k.box("steel", (s * 2.088, -0.532, 3.314), (0.467, 0.342, 0.157), 0.016)
        for z in (1.17, 2.62):
            k.box("steel", (s * 2.072, -0.73, z), (0.31, 0.123, 0.396), 0.021)
            k.mark("lamp_ice", (s * 2.072, -0.795, z), 0.143, 0.298)
        k.box("black", (s * 2.064, -0.728, 1.94), (0.32, 0.183, 0.586), 0.026)
        k.mark("panel" if s == 1 else "switches", (s * 2.064, -0.823, 1.944), 0.273, 0.487)
        if k.mid:
            for z in (1.481, 2.316, 3.091):
                k.box("rust", (s * 2.072, -0.699, z), (0.378, 0.159, 0.107), 0.012)
                for dx in (-0.129, 0.129):
                    k.screw((s * 2.072 + dx, -0.779, z), r=0.03)
            for z in (0.812, 1.691, 2.574, 3.403):
                k.box("steel", (s * 2.241, 0.113, z), (0.17, 0.858, 0.224), 0.029)
                k.screw((s * 2.326, -0.104, z), X * s, 0.06)
                k.screw((s * 2.326, 0.341, z), X * s, 0.06)
        k.box("iron", (s * 1.447, -0.226, 4.172), (0.428, 0.49, 0.167), 0.024)
        k.mark("lamp_red", (s * 1.447, -0.473, 4.183), 0.376, 0.089)
    k.group("Pressure seal")
    p = V((0, -0.231, 1.989))
    k.disc("black", p, FRONT, 1.816, 0.269, 72, 0.032)
    k.disc("steel", p - Y * 0.134, FRONT, 1.71, 0.172, 72, 0.02)
    k.disc("iron", p - Y * 0.226, FRONT, 1.485, 0.16, 72, 0.021)
    k.disc("blue", p - Y * 0.315, FRONT, 1.289, 0.074, 64, 0.021)
    k.disc("black", p - Y * 0.366, FRONT, 0.869, 0.222, 48, 0.024)
    k.disc("rust", p - Y * 0.483, FRONT, 0.767, 0.084, 48, 0.014)
    k.disc("iron", p - Y * 0.519, FRONT, 0.629, 0.145, 48, 0.025)
    if k.mid:
        k.ring("rust", p - Y * 0.241, Y, 1.533, 0.031, 72, 8)
        k.ring("alloy", p - Y * 0.312, Y, 1.394, 0.043, 72, 8)
        k.ring("steel", p - Y * 0.372, Y, 1.207, 0.019, 64, 6)
        k.ring("alloy", p - Y * 0.634, Y, 0.492, 0.026, 44, 8)
        k.sleeve("yellow", p - Y * 0.592, Y, 0.615, 0.55, 0.079, 48)
    k.bolt_circle(p - Y * 0.224, FRONT, 1.636, 48, 0.046, "iron")
    k.bolt_circle(p - Y * 0.526, FRONT, 0.698, 20, 0.034)
    k.group("Radial dogs")
    for i in range(10):
        angle = i * tau / 10
        d = dial_axis(angle)
        r = ry(angle)
        centre = p + 1.413 * d - Y * 0.413
        k.box("black", p + 1.17 * d - Y * 0.381, (0.254, 0.144, 0.877), 0.029, r)
        k.box("yellow", centre, (0.337, 0.162, 0.558), 0.034, r)
        k.box("steel", p + 0.984 * d - Y * 0.472, (0.133, 0.096, 0.437), 0.014, r)
        k.box("iron", centre - Y * 0.104, (0.21, 0.065, 0.248), 0.022, r)
        k.disc("bronze", centre - Y * 0.142, Y, 0.073, 0.048, 6)
        if k.mid:
            k.mark("danger", centre + d * 0.192 - Y * 0.084, 0.297, 0.089, FRONT, d)
            k.disc("iron", p + d * 1.121 - Y * 0.453, d, 0.109, 0.071, 16)
            k.rod("alloy", p + d * 0.779 - Y * 0.482, p + d * 1.123 - Y * 0.482, 0.074, 12)
            q = p + 1.039 * dial_axis(angle + pi / 10) - Y * 0.366
            k.mark("lamp_ice", q, 0.163, 0.038, FRONT, dial_axis(angle + pi / 10))
            k.bolt_circle(centre - Y * 0.169, FRONT, 0.053, 4, 0.009, "iron")
    k.group("Override")
    k.disc("steel", p - Y * 0.631, Y, 0.154, 0.256, 20, 0.012)
    k.wheel(p - Y * 0.772, FRONT, 0.397, "red", 6, 0.046)
    k.box("iron", (0, -0.804, 2.558), (0.615, 0.163, 0.209), 0.023)
    k.plate("seal", (0, -0.886, 2.558), 0.662, 0.165)
    k.plate("vault", (0, -0.696, 3.938), 2.227, 0.591, trim="iron")
    for s in (-1, 1):
        k.box("iron", (s * 0.806, -0.458, 3.959), (0.182, 0.465, 0.231), 0.021)
        k.box("yellow", (s * 1.896, 0.664, 1.986), (0.292, 0.223, 3.162), 0.032)
    k.group("Maintenance face")
    k.disc("iron", (0, 0.737, 2.011), Y, 1.639, 0.135, 48, 0.051)
    k.disc("steel", (0, 0.813, 2.011), Y, 1.42, 0.09, 48, 0.021)
    k.disc("black", (0, 0.859, 2.011), Y, 1.261, 0.117, 48, 0.018)
    k.plate("airlock", (0, 0.935, 2.247), 1.634, 0.525, Y)
    k.plate("wheel", (0, 0.935, 1.667), 1.142, 0.315, Y)
    if k.mid:
        k.bolt_circle((0, 0.859, 2.011), Y, 1.334, 24, 0.039, "iron")
        for s in (-1, 1):
            k.hose(
                "bronze",
                [
                    (s * 1.964, 0.784, 0.61),
                    (s * 1.695, 0.939, 0.58),
                    (s * 1.522, 0.978, 0.799),
                    (s * 1.521, 0.983, 3.283),
                    (s * 1.364, 0.946, 3.594),
                    (s * 0.704, 0.65, 3.722),
                ],
                0.061,
            )
            k.box("yellow", (s * 1.526, 0.961, 2.077), (0.221, 0.162, 0.651), 0.027)
            k.plate("hazard", (s * 1.526, 1.046, 2.077), 0.142, 0.398, Y)
        k.plate("serial", (1.9, 0.783, 2.144), 0.263, 0.086, Y)


models["vault_lock"] = (vault_lock, None, 0)

# Match the actual ground reservations. These bounds are checked on all tiers.
bounds = {
    "town_substation": ((-2.2, -1.3, 0), (2.2, 1.3, 3.45)),
    "pike_filter": ((-2.25, -1.3, 0), (2.25, 1.3, 3.5)),
    "redline_checkpoint": ((-2.225, -1.35, 0), (2.225, 1.35, 3.5)),
    "scrap_winch": ((-2.1, -1.425, 0), (2.1, 1.425, 3.05)),
    "crusher_rolls": ((-2.125, -1.425, 0), (2.125, 1.425, 3.45)),
    "vault_lock": ((-2.45, -1.175, 0), (2.45, 1.175, 4.4)),
}
