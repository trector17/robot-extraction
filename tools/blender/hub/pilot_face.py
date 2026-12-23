"""Pilot portrait. Coordinates in a millimetre facial chart, +Y towards the viewer."""

from math import cos, exp, pi, radians, sin, sqrt

import numpy as np
from mathutils import Vector as V

from grid_mesh import X, Y, Z

UNIT = 0.001045
ORIGIN = V((0, -0.028, 1.674))
# Primary sections of the skull from chin to crown, with the chin projecting
# ahead of the angle of the jaw. The eye line is height zero.
HEAD = [
    (-119, 9, 77, 63),
    (-117, 18, 83, 42),
    (-111, 32, 91, 18),
    (-103, 45, 94, -4),
    (-95, 53, 94, -21),
    (-86, 59, 91, -42),
    (-74, 66, 92, -65),
    (-63, 70, 93, -83),
    (-51, 72, 91, -94),
    (-41, 74, 91, -103),
    (-25, 79, 91, -110),
    (-13, 81, 91, -113),
    (2, 80, 91, -114),
    (16, 80, 94, -114),
    (29, 81, 96, -112),
    (42, 82, 96, -108),
    (56, 83, 94, -102),
    (74, 80, 87, -94),
    (92, 73, 71, -78),
    (107, 59, 53, -63),
    (119, 37, 30, -44),
    (125, 18, 12, -26),
    (127, 5, -3, -11),
]
NOSE = [
    (-54, 0, 9),
    (-49, 4, 8),
    (-46, 12, 8),
    (-42, 18.5, 10),
    (-37, 23.2, 11.1),
    (-32, 24.8, 11),
    (-25, 22.2, 9.7),
    (-14, 17, 8.6),
    (-4, 13, 8.4),
    (6, 7, 8.9),
    (18, 2, 9),
    (26, 0, 11),
]
SKIN, LASH, HAIR, LOCK, SCLERA, IRIS, PUPIL, SPARK, MOUTH = range(13, 22)
# Eye axis lies behind the outward slope of the orbit. Rotation about this
# point moves both the irises and the lids on a spherical cap.
EYE_X, EYE_D, EYE_RADIUS = 23.5, 54.1, 34.4
UPPER, LOWER = radians(24), radians(-16)


def pos(x, d, z):
    return ORIGIN + V((x, -d, z)) * UNIT


def blend(low, high, val):
    t = min(1, max(0, (val - low) / (high - low)))
    return t * t * (3 - 2 * t)


def spline(rows, t):
    """Cubic Hermite interpolation with centripetal detail around nose and jaw."""
    if t <= rows[0][0]:
        return rows[0][1:]
    if t >= rows[-1][0]:
        return rows[-1][1:]
    i = next(i for i, pt in enumerate(rows) if pt[0] > t)
    a, b, c, d = rows[max(0, i - 2)], rows[i - 1], rows[i], rows[min(i + 1, len(rows) - 1)]
    h = c[0] - b[0]
    u = (t - b[0]) / h
    return [
        b[j] * (1 + 2 * u) * (1 - u) ** 2
        + c[j] * u * u * (3 - 2 * u)
        + (c[j] - a[j]) * h / (c[0] - a[0]) * u * (1 - u) ** 2
        + (d[j] - b[j]) * h / (d[0] - b[0]) * u * u * (u - 1)
        for j in range(1, len(b))
    ]


def bump(x, z, w, h):
    return exp(-((x / w) ** 2 + (z / h) ** 2))


def seam(x):
    u = x / 28.0
    return -66.2 + 2.5 * u * u + 0.66 * u - 0.56 * cos(2.6 * pi * u)


def front(x, z):
    """Front surface depth. Shape the superciliary arch, zygomatic plane,
    nose, philtrum, lip rolls and the small depression above the chin."""
    w, f, b = spline(HEAD, z)
    r = min(1, abs(x) / w)
    power = 2 + 0.34 * blend(94, 54, z) * blend(-117, -89, z)
    y = (b + f) / 2 + (f - b) / 2 * max(0, 1 - r**power) ** (1 / power)
    a = abs(x)
    delta = 5.8 * bump(a - 41, z + 24, 25, 14) - 2.4 * bump(a - 34, z, 24, 14)
    delta += 6.1 * bump(a - 33, z - 16, 28, 10) - 2.8 * bump(a - 56, z + 56, 18, 17)
    delta += 3.8 * bump(a - 14, z + 61, 24, 17) + 1.1 * bump(a - 5, z + 52, 3, 7)
    delta -= 2.8 * bump(a, z + 86, 21, 6) - 2.6 * bump(a, z + 101, 25, 9)
    if -54 < z < 26:
        height, width = spline(NOSE, z)
        delta += height * exp(-((x / width) ** 2))
        delta += 12.7 * bump(a - 13, z + 38.2, 5.5, 6.65) - 1.5 * bump(a - 16, z + 44, 3, 5)
        delta -= 2.0 * bump(a - 9, z + 42.1, 3.8, 2.1)
    h = z - seam(x)
    delta += blend(30, 12, a) * (5.0 * bump(0, h - 3.7, 1, 3.6) + 5.0 * bump(0, h + 4.4, 1, 4.5))
    delta -= 2.3 * bump(a - 27, h, 3.3, 3.2)
    delta -= 1.7 * bump(a - (21 - 0.4 * (z + 49)), z + 51, 3.6, 12)
    y += delta * blend(1, 0.80, r)
    if 9 < a < 62 and -21 < z < 22:
        socket = blend(9, 18, a) * blend(58, 49, a) * blend(-13, -6, z) * blend(13, 8, z)
        y -= socket * max(0, y - sphere(a, z) + 1.5)
    return y


def sphere(x, z):
    return EYE_D + sqrt(max(0, EYE_RADIUS**2 - (abs(x) - EYE_X) ** 2 - z * z))


def complexion():
    """Continuous painted colour for the face and eyelids. Soft, restrained
    changes in hue and value replace separate makeup and beard meshes."""
    n = 1024
    rng = np.random.default_rng(241)
    z, x = np.mgrid[-133 : 133 : complex(n), -105 : 105 : complex(n)]
    a = np.abs(x)
    base = np.empty((n, n, 4), np.float32)
    base[:] = (207, 147, 108, 255)
    color = base[:, :, :3]

    def tint(x0, z0, w, h, values):
        t = np.exp(-(((a - x0) / w) ** 2 + ((z - z0) / h) ** 2))
        color[:] += t[:, :, None] * values

    tint(0, 36, 62, 60, (8, 6, 4))
    tint(59, -72, 29, 38, (-15, -14, -9))
    tint(45, -29, 22, 12, (14, -10, 1))
    tint(33, 0, 24, 14, (-35, -40, -32))
    tint(33, -10, 18, 3, (-9, -11, -6))
    tint(26, -16, 25, 6, (6, 5, 2))
    tint(12, -42, 8, 5, (-30, -34, -26))
    tint(0, -33, 10, 9, (22, 1, 3))
    tint(0, -48, 9, 3, (-29, -29, -19))
    tint(0, -25, 3, 15, (9, 7, 5))
    tint(0, -86, 31, 5, (-14, -10, -7))
    tint(0, -102, 20, 13, (9, 5, 2))
    tint(27, -64, 4, 4, (-42, -35, -26))
    # Short dark beard around the jaw, keeping the lower lip and cheeks clean.
    hair = np.clip(((-z + 0.87 * np.maximum(a - 19, 0)) - 80) / 18, 0, 1)
    hair += 0.67 * np.exp(-(((z + 57) / 5.6) ** 2) - ((a - 14) / 13) ** 2)
    grain = rng.normal(0, 1, (n, n))
    color[:] += hair[:, :, None] * (np.array([-38, -26, -15]) + grain[:, :, None] * 10.8)
    h = z - (-66.2 + 2.5 * (x / 28) ** 2 + 0.66 * x / 28 - 0.56 * np.cos(2.6 * pi * x / 28))
    border = np.clip(1 - (a / 28) ** 1.7, 0, 1)
    bow = (5.7 + 2 * np.exp(-(((a - 6) / 4.3) ** 2))) * border
    delta = np.where(h > 0, h - bow, -h - 8.6 * border)
    lipstick = np.clip(0.5 - 0.32 * delta, 0, 1) * np.clip((28 - a) / 4, 0, 1)
    red = np.where((h > 0)[:, :, None], np.array([158, 76, 62]), np.array([192, 103, 84]))
    color[:] = color * (1 - lipstick[:, :, None]) + red * lipstick[:, :, None]
    tint(1, -70, 11, 1.9, (19, 12, 8))
    color[:] += grain[:, :, None] * 2.1
    for _ in range(115):
        px, pz = rng.integers(263, 760), rng.integers(376, 458)
        color[pz : pz + 2, px : px + 3] *= rng.uniform(0.68, 0.92)
    return np.clip(base / 255, 0, 1)


def iris_image():
    n = 256
    v, u = np.mgrid[-1 : 1 : complex(n), -1 : 1 : complex(n)]
    r, a = np.sqrt(u * u + v * v), np.arctan2(v, u)
    spokes = 0.09 * np.sin(41 * a + 2.2 * np.cos(63 * a + 3 * r)) + 0.045 * np.sin(177 * a)
    # Dark limbus, russet starburst, warm teal lower iris.
    values = np.empty((n, n, 4), np.float32)
    values[:] = (38, 26, 21, 255)
    bright = np.clip((0.96 - r) * 8, 0, 1) * (0.92 - 0.42 * v + spokes)
    values[:, :, :3] += bright[:, :, None] * np.array([48, 88, 72])
    values[:, :, :3] += np.exp(-(((r + 0.12 * spokes - 0.49) / 0.12) ** 2))[:, :, None] * np.array([66, 12, -4])
    values[r < 0.43, :3] = (19, 15, 14)
    return np.clip(values / 255, 0, 1)


def uv(x, z):
    return (0.5 + x / 210, 0.5 + z / 266)


def skin_patch(m, row, u, v):
    """Use a small planar island in the unpainted part of the complexion map.
    Point samples break texture derivatives under anisotropic filtering.
    """
    a, b, c = [m.vertices[i] for i in row[:3]]
    normal = (b - a).cross(c - a)
    axis = max(range(3), key=lambda i: abs(normal[i]))
    x, y = ((1, 2), (0, 2), (0, 1))[axis]
    center = sum((m.vertices[i] for i in row), V()) / len(row)
    offsets = [m.vertices[i] - center for i in row]
    return [(u + p[x], v + p[y]) for p in offsets]


def patch(m, rows, mat, reverse=False):
    for a, b in zip(rows, rows[1:]):
        for i in range(len(a) - 1):
            row = [a[i], a[i + 1], b[i + 1], b[i]]
            if reverse:
                row.reverse()
            m.face([p[0] for p in row], mat, True, [p[1] for p in row])


def smile(x, z):
    if not (-86 < z < -44):
        return "Head"
    t = 0.79 * bump(abs(x) - 25, z + 65, 12, 12)
    if t < 0.003:
        return "Head"
    return {"Head": 1 - t, ("Smile.L" if x > 0 else "Smile.R"): t}


def head(m):
    m.joint = "Head"
    # Denser rings between the nostrils and chin, with a separate set of
    # lower-frequency arcs across the back of the head.
    zset = [
        -119,
        -117,
        -114,
        -111,
        -106,
        -100,
        -95,
        -91,
        -87,
        -84,
        -81,
        -79,
        -77,
        -75,
        -73,
        -71,
        -69,
        -67,
        -66,
        -65,
        -63,
        -61,
        -59,
        -56,
        -54,
        -51,
        -49,
        -47,
        -45,
        -43,
        -42,
        -41,
        -39,
        -37,
        -35,
        -32,
        -29,
        -25,
        -22,
        -19,
        -16,
        -13,
        -10,
        -7,
        -4,
        0,
        4,
        8,
        12,
        15,
        18,
        22,
        26,
        30,
        35,
        40,
        46,
        52,
        60,
        67,
        75,
        83,
        91,
        99,
        107,
        114,
        119,
        123,
        126,
        127,
    ]
    if m.lod:
        zset = sorted(
            set(zset[:: (2 if m.lod == 1 else 4)] + [-119, -116, -86, -75, -68, -63, -46, -38, -30, 0, 127])
        )
    side = (34, 18, 11)[m.lod]
    back = (16, 9, 6)[m.lod]
    rings, rear, edge = [], [], []
    for z in zset:
        w, f, b = spline(HEAD, z)
        row = []
        for i in range(-side, side + 1):
            u = i / side
            x = w * u * (0.70 + 0.3 * abs(u))
            row.append((m.v(pos(x, front(x, z), z), smile(x, z)), uv(x, z)))
        # Same boundary vertices, with a separate cylindrical UV strip
        # running around the nape, well clear of the face paint.
        arc = [row[-1][0]]
        for i in range(1, back):
            a = i * pi / back
            arc.append(m.v(pos(w * cos(a), (f + b) / 2 - (f - b) / 2 * sin(a), z)))
        edge.append([i[0] for i in row] + arc[1:])
        arc.append(row[0][0])
        rear.append([(idx, (0.77 + 0.16 * i / back, 0.61 + z / 1650)) for i, idx in enumerate(arc)])
        rings.append(row)
    patch(m, rings, SKIN)
    patch(m, rear, SKIN)
    for row in [edge[0][::-1], edge[-1]]:
        m.face(row, SKIN, True, skin_patch(m, row, 0.74, 0.62))

    # Nostrils embedded in the underside of the modelled alae.
    if m.lod < 2:
        for s in (-1, 1):
            rows = []
            for k in (-1, 1):
                row = []
                for i in range(11):
                    t = i / 10
                    x = s * (6.4 + 8.4 * t)
                    z = -43.0 + 1.4 * t + k * 1.52 * sin(pi * t) ** 0.74
                    row.append((m.v(pos(x, front(x, z) + 0.48, z)), uv(x, z)))
                rows.append(row)
            patch(m, rows, MOUTH, s < 0)
    # Lip contact line. The rolls and philtrum are part of the continuous face.
    rows = []
    n = (32, 16, 10)[m.lod]
    for k in (-1, 1):
        row = []
        for i in range(n + 1):
            x = (i / n - 0.5) * 55
            z = seam(x) + k * (0.27 + 0.42 * sin(pi * i / n))
            row.append((m.v(pos(x, front(x, z) + 0.50 + 0.43 * m.lod, z), smile(x, z)), uv(x, z)))
        rows.append(row)
    patch(m, rows, MOUTH)


def eyelid_weight(z, closed, rho, angle):
    end_z = z * cos(angle) - sqrt(max(0, rho * rho - z * z)) * sin(angle)
    return max(0, min(1, (z - closed) / (z - end_z)))


def eye(m, s, suffix):
    # The opening is an almond cut between two independently skinned lids.
    # The lash edges meet along a single curve at full blink.
    steps = (20, 12, 8)[m.lod]
    m.joint = "Head"
    sclera = []
    for j in range((7, 5, 3)[m.lod]):
        row = []
        height = j / (6, 4, 2)[m.lod]
        for i in range(steps + 1):
            u = i / steps
            x = s * (17.5 + 34.2 * u)
            z = -1.46 + 2.18 * u + (0.55 + sin(pi * u) ** 0.68) * (-4.27 + 9.24 * height)
            row.append((m.v(pos(x, sphere(x, z), z)), uv(x, z)))
        sclera.append(row)
    patch(m, sclera, SCLERA, s < 0)
    # Textured limbus, iris and pupil on a cap just above the sclera.
    m.joint = "Gaze" + suffix
    iris = []
    n = (24, 12, 8)[m.lod]
    fractions = [0.04, 0.43, 0.69, 1.0] if not m.lod else [0.05, 0.5, 1.0]
    for r in fractions:
        row = []
        for j in range(n + 1):
            x = s * 33.6 + 7.26 * r * cos(j * 2 * pi / n)
            z = 0.6 + 7.16 * r * sin(j * 2 * pi / n)
            row.append(
                (
                    m.v(pos(x, sphere(x, z) + 0.32 + 0.25 * m.lod, z)),
                    (0.5 + 0.5 * r * cos(j * 2 * pi / n), 0.5 + 0.5 * r * sin(j * 2 * pi / n)),
                )
            )
        iris.append(row)
    m.face([p[0] for p in iris[0][:-1]], PUPIL, True)
    for i, rows in enumerate(zip(iris, iris[1:])):
        patch(m, rows, PUPIL if m.lod and i == 0 else IRIS, True)
    for dx, z, radius in [(-2.85, 3.4, 1.18), (3.46, -1.42, 0.63)]:
        if m.lod and dx > 0:
            continue
        x = s * 33.6 + dx
        m.disk(pos(x, sphere(x, z) + 0.51 + 0.25 * m.lod, z), Y, radius * UNIT, 0.00028, SPARK, 9)

    for upper in (True, False):
        sign = 1 if upper else -1
        lid = ("UpperLid" if upper else "LowerLid") + suffix
        falloff = [0, 0.047, 0.18, 0.34, 0.61, 0.85, 1.0] if not m.lod else [0, 0.19, 0.47, 0.80, 1.0]
        rows = []
        line = []
        for v in falloff:
            row = []
            for i in range(steps + 1):
                u = i / steps
                a = 17.25 + 34.78 * u
                x = s * (a + v * (14 * u - 6))
                f = sin(pi * u) ** 0.82
                closed = -1.46 + 2.18 * u - 0.83 * f
                opened = closed + (7.72 * (1.12 - 0.24 * u) if upper else -4.44) * f
                z = closed + (opened - closed) * (1 - v) + sign * 17 * v * sin(pi * u) ** 0.53
                y0 = sphere(x, z)
                near = y0 + 1.89 + 1.22 * sin(v * pi * 2.4)
                fade = blend(0.24, 0.83, v)
                depth = near * (1 - fade) + (front(x, z) - 0.4) * fade
                r = sqrt(EYE_RADIUS**2 - (a - EYE_X) ** 2) + 1.89
                strength = eyelid_weight(opened, closed - 0.18 * sign, r, UPPER if upper else LOWER)
                strength *= 1 - blend(0.04, 0.93, v)
                group = {"Head": 1 - strength, lid: strength} if strength > 0 else "Head"
                if v == 0:
                    line.append((pos(x, depth + 0.21, z), group, u))
                row.append((m.v(pos(x, depth, z), group), uv(x, z)))
            rows.append(row)
        patch(m, rows, SKIN, s * sign < 0)
        # A tapered lash line, slightly heavier toward the outer corners.
        outline = []
        for k in (-1, 1):
            row = []
            for p, g, u in line:
                width = (0.24 + (1.44 if upper else 0.35) * sin(pi * u) ** 0.6 * (0.61 + 0.71 * u)) * UNIT
                row.append((m.v(p + Z * (k * width / 2), g), (u, 0.5)))
            outline.append(row)
        patch(m, outline, LASH if upper else MOUTH, s < 0)

    # Feathered eyebrow plane above the sculpted orbital ridge.
    m.joint = "Brow" + suffix
    brow = []
    for j in range(4):
        row = []
        for i in range(steps + 1):
            u = i / steps
            x = s * (13 + 45 * u)
            z = 15 + 4.2 * sin(pi * u) - 1.6 * u + 1.7 * s * u
            z += (j / 3 - 0.5) * (1 + 6.6 * (1 - u**3.8)) * min(1, 0.65 + 4 * u)
            row.append((m.v(pos(x, front(x, z) + 0.9 + 0.88 * sin(pi * j / 3), z)), uv(x, z)))
        brow.append(row)
    patch(m, brow, LASH, s < 0)
    if m.lod == 0:
        for i in range(13):
            x = 15.2 + i * 2.8
            z = 15 + 4.2 * sin(pi * (x - 13) / 45) - 1.6 * (x - 13) / 45
            p0 = pos(s * x, front(x, z - 2.0) + 0.9, z - 2)
            p1 = pos(s * (x + 3.8), front(x + 3.8, z + 3.1) + 1.02, z + 3.1)
            m.tube([p0, p1], [0.00041, 0.00009], HAIR, 4)


def scalp(theta, h, volume=1):
    w, f, b = spline(HEAD, h)
    x = w * sin(theta)
    d = front(x, h) if cos(theta) >= 0 else (f + b) / 2 + (f - b) / 2 * cos(theta)
    return pos(x * volume, d * volume, h)


def chestnut():
    # Lock-wise UVs keep the strands running from root to tip, with pale
    # sun-bleached ridges and a much darker underside.
    v, u = np.mgrid[0:1:256j, 0:1:512j]
    streak = u * 2 * pi + 0.029 * np.sin(9 * v + 4 * u) + 0.011 * np.sin(14 * v - 17 * u)
    a = np.zeros((256, 512, 4), np.float32)
    a[:, :, 3] = 1
    light = np.clip(
        0.58
        + 0.39 * np.cos(streak)
        + 0.13 * np.sin(streak * 11)
        + 0.09 * np.sin(streak * 30 + 2 * v)
        + 0.12 * np.cos(streak * 82),
        0,
        1.5,
    )
    light *= np.clip((v + 0.3) * 2, 0, 1)
    a[:, :, :3] = (np.array([33, 19, 15]) + light[:, :, None] * np.array([43, 22, 15])) / 255
    return a


def smooth_path(path, divisions=2):
    keys = [(i, *p) for i, p in enumerate(path)]
    return [spline(keys, i / divisions) for i in range(divisions * (len(path) - 1) + 1)]


def strand(m, path, width, height):
    """One swept lock. A flattened oval tapers towards the tip and uses
    a separate UV strip for the fine lacquered ridges."""
    if not m.lod:
        path = smooth_path(path)
    elif m.lod == 2:
        path = path[:-1:2] + path[-1:]
    points = [pos(*p) for p in path]
    rings = []
    npts = (10, 7, 5)[m.lod]
    for i, p in enumerate(points):
        t = i / (len(points) - 1)
        along = (points[min(i + 1, len(points) - 1)] - points[max(0, i - 1)]).normalized()
        side = along.cross((p - pos(0, -6, 14)).normalized()).normalized()
        n = side.cross(along).normalized()
        taper = (0.115 + 0.885 * sin(pi * t) ** 0.78) * (1 - 0.91 * t**4)
        ring = []
        for k in range(npts + 1):
            a = 2 * pi * k / npts
            plane = cos(a) * (1 + 0.09 * cos(3 * a + 3 * t))
            q = p + UNIT * taper * (width * sin(a) * side + height * plane * n)
            ring.append((m.v(q), (k / npts, t)))
        rings.append(ring)
    patch(m, rings, LOCK)
    m.face([p[0] for p in rings[0][:-1]][::-1], HAIR)
    m.face([p[0] for p in rings[-1][:-1]], HAIR)


def crop(m):
    m.joint = "Head"
    rings = []
    n = (52, 30, 18)[m.lod]
    for t in ([0, 0.04, 0.16, 0.31, 0.5, 0.67, 0.8, 0.92, 0.982, 1] if not m.lod else [0, 0.18, 0.44, 0.8, 1]):
        row = []
        for j in range(n):
            a = j * 2 * pi / n
            base = -67 + 80 * blend(-0.8, 0.16, cos(a)) + 52 * blend(0.55, 0.88, cos(a))
            base += 4 * sin(a * 3.0) - 3 * cos(a * 6.0) + 9 * bump(cos(a) + 0.72, 0, 0.18, 1)
            z = base + (126.7 - base) * t
            p = scalp(a, z, 1.026 + 0.068 * sin(t * pi))
            p.z += UNIT * (t**3 * 7 + 4 * sin(pi * t))
            row.append(p)
        rings.append(row)
    m.shell(rings, HAIR, caps=False)
    m.face([m.v(p) for p in rings[-1]], HAIR, True)
    # Crown brushed up from a deep right part, winding back toward the nape.
    for k in range(4 if m.lod < 2 else 2):
        r = k / (3 if m.lod < 2 else 1)
        strand(
            m,
            [
                (-65, 45 - 63 * r, 63),
                (-62, 40 - 71 * r, 102),
                (-34, 29 - 83 * r, 128 - 7 * r),
                (3, 10 - 92 * r, 133 - 15 * r),
                (36, -21 - 77 * r, 127 - 31 * r),
                (55, -54 - 44 * r, 103 - 36 * r),
                (56, -83 - 14 * r, 66 - 35 * r),
                (55, -99 + 6 * r, 26 - 15 * r),
            ],
            25,
            16 - 3 * r,
        )
    # Shorter backcombed sections meet the nape just behind the headset.
    for k in (-1, 0, 1):
        strand(
            m,
            [
                (18 * k - 33, -43, 91),
                (28 * k - 30, -67, 108),
                (34 * k - 21, -91, 93),
                (37 * k - 8, -110 + 8 * abs(k), 65),
                (34 * k + 10, -115 + 6 * abs(k), 37),
                (35 * k + 16, -113 + 9 * abs(k), 10),
            ],
            22,
            11,
        )
    if m.lod < 2:
        for s in (-1, 1):
            strand(
                m,
                [
                    (s * 27, -41, 80),
                    (s * 52, -66, 90),
                    (s * 65, -87, 74),
                    (s * 59, -100, 56),
                    (s * 49, -109, 32),
                    (s * 46, -104, 16),
                ],
                15,
                10,
            )
        strand(m, [(-54, -36, 65), (-70, -52, 85), (-72, -75, 74), (-63, -96, 43), (-60, -98, 24)], 16, 8)
    # Layers curl in different directions. Preserve the brow silhouette,
    # an open forehead and two loose strands on the long side of the part.
    strand(
        m,
        [
            (-61, 63, 57),
            (-65, 70, 86),
            (-49, 73, 113),
            (-12, 72, 129),
            (30, 60, 130),
            (66, 34, 106),
            (84, -4, 69),
            (88, -22, 39),
        ],
        23,
        15,
    )
    strand(
        m,
        [
            (-54, 70, 51),
            (-59, 80, 80),
            (-38, 91, 102),
            (-6, 93, 111),
            (26, 85, 114),
            (59, 62, 101),
            (79, 24, 78),
            (86, -14, 36),
        ],
        17,
        14,
    )
    strand(
        m,
        [
            (-54, 73, 51),
            (-45, 83, 70),
            (-26, 96, 83),
            (-3, 102, 89),
            (25, 101, 93),
            (50, 85, 88),
            (72, 56, 65),
            (81, 36, 40),
        ],
        14.6,
        12,
    )
    strand(m, [(-43, 83, 66), (-24, 94, 76), (2, 102, 76), (29, 103, 74), (52, 87, 65), (63, 74, 40)], 8, 6)
    strand(m, [(-60, 53, 48), (-76, 50, 75), (-88, 23, 70), (-91, 0, 49), (-85, -26, 25)], 16, 10)
    if m.lod < 2:
        # Narrow temples and two swept locks along either side of the band.
        for s in (-1, 1):
            strand(
                m,
                [(s * 51, 53, 51), (s * 70, 59, 59), (s * 86, 34, 61), (s * 91, -7, 43), (s * 88, -36, 24)],
                16,
                7,
            )
            strand(
                m, [(s * 54, 56, 35), (s * 71, 51, 42), (s * 85, 34, 41), (s * 88, 19, 29), (s * 82, 9, 11)], 11, 4
            )
            strand(
                m,
                [
                    (s * 42, 39, 76),
                    (s * 68, 16, 103),
                    (s * 86, -17, 90),
                    (s * 86, -45, 66),
                    (s * 78, -71, 45),
                    (s * 71, -81, 20),
                ],
                18,
                8,
            )
            strand(
                m,
                [
                    (s * 51, 13, 61),
                    (s * 83, -2, 66),
                    (s * 91, -36, 59),
                    (s * 83, -65, 47),
                    (s * 68, -87, 36),
                    (s * 59, -96, 22),
                ],
                12,
                8,
            )
            strand(m, [(s * 46, 58, 35), (s * 67, 63, 43), (s * 78, 49, 21), (s * 78, 34, -5)], 10, 5)
        strand(m, [(-26, 77, 72), (-14, 95, 69), (-2, 103, 66), (12, 105, 57), (16, 101, 43)], 4, 3)
    if not m.lod:
        strand(
            m, [(-59, 68, 60), (-52, 93, 94), (-26, 101, 108), (7, 100, 109), (41, 86, 113), (58, 76, 114)], 7, 5
        )
        strand(m, [(-28, 86, 62), (-9, 99, 82), (13, 108, 83), (38, 105, 77), (54, 90, 57), (54, 85, 49)], 8, 5)
        strand(m, [(-76, 56, 34), (-84, 47, 66), (-88, 19, 84), (-85, -8, 81)], 7, 4)
        strand(m, [(-47, 88, 52), (-48, 92, 69), (-28, 103, 80), (-3, 110, 82), (29, 107, 90)], 5, 4)


def headset(m):
    from grid_mechanic import COAT, RUBBER, IRON, STEEL, WEB, LAMP, GLASS

    m.joint = "Head"
    # Padded occipital band leaves the swept crown visible.
    m.tube(
        [
            pos(x, d, z)
            for x, d, z in (
                (-96, -13, 1),
                (-98, -57, 4),
                (-79, -91, 14),
                (-43, -116, 29),
                (0, -121, 34),
                (43, -116, 29),
                (79, -91, 14),
                (98, -57, 4),
                (96, -13, 1),
            )
        ],
        0.009,
        RUBBER,
        10,
        (1.78, 0.83),
        Z,
    )
    for s in (-1, 1):
        p = pos(s * 84, -2, -13)

        def cushion(x, r, thick, color):
            q = p + s * X * x
            stop = X * thick * 0.5
            m.tube(
                [q - stop, q - stop * 0.69, q + stop * 0.69, q + stop],
                [r * 0.91, r, r, r * 0.86],
                color,
                22 if not m.lod else 12,
                (1.18, 0.92),
                Z,
            )

        cushion(0.003, 0.047, 0.031, WEB)
        cushion(0.021, 0.049, 0.016, RUBBER)
        cushion(0.03, 0.044, 0.012, COAT)
        cushion(0.037, 0.040, 0.014, IRON)
        if m.lod < 2:
            m.disk(p + s * X * 0.046, X, 0.029, 0.006, RUBBER, 20)
            m.disk(p + s * X * 0.05, X, 0.023, 0.004, GLASS, 18)
            m.tube(
                [
                    p + V((s * 0.039, -0.031, 0.02)),
                    p + V((s * 0.033, -0.025, 0.048)),
                    p + V((s * 0.02, -0.006, 0.06)),
                    p + V((s * 0.027, 0.021, 0.052)),
                    p + V((s * 0.038, 0.031, 0.017)),
                ],
                0.0048,
                STEEL,
                8,
            )
        if not m.lod:
            for j in (-1, 1):
                m.disk(p + V((s * 0.043, j * 0.031, 0.017)), X, 0.006, 0.006, RUBBER, 10)
                m.disk(p + V((s * 0.047, j * 0.031, 0.017)), X, 0.0038, 0.004, STEEL, 6)
            for k in range(3):
                m.box(p + V((s * 0.054, 0, 0.007 - 0.007 * k)), (0.003, 0.025 - 0.005 * k, 0.003), LAMP, 0.0007)
        else:
            m.box(p + V((s * 0.053, 0, 0)), (0.003, 0.026, 0.012), LAMP)
    m.disk(pos(119, 23, -34), X, 0.012, 0.016, IRON, 14)
    m.disk(pos(128, 23, -34), X, 0.007, 0.003, COAT, 10)
    m.tube(
        [
            pos(*p)
            for p in (
                (119, 24, -34),
                (118, 44, -46),
                (105, 71, -60),
                (84, 94, -68),
                (62, 108, -71),
                (44, 115, -72),
            )
        ],
        0.0033,
        IRON,
        9,
    )
    m.tube(
        [pos(*p) for p in ((62, 108, -71), (55, 111, -71), (42, 116, -72), (34, 117, -72), (30, 117, -72))],
        [0.006, 0.009, 0.009, 0.008, 0.004],
        RUBBER,
        12,
    )
    m.box(pos(51, 122, -71), (0.008, 0.003, 0.003), LAMP, 0.0008)
