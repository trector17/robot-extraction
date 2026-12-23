"""Station 05 fixed components. Local coordinates in metres, up Z, front -Y."""

from math import cos, pi, sin

import pod_cycle as cycle
from grid_mesh import I, V, X, Y, Z, turn
from pod_finish import FRAME, BLUE, WHITE, STEEL, BRASS, GOLD, HOSE, RUBBER, VINYL, PIPING, ICE, WARM

SIDES = (-1, 1)
MONITOR = V((-0.743, 0.268, 1.433))
PANEL = turn(-6, z=19)
UP = turn(-90)


def cut(c, size, chamfer):
    """Octagonal section with predictable flats for closing the end caps."""
    x, y = size[0] / 2, size[1] / 2
    a = min(chamfer, min(x, y) * 0.87)
    return [
        c + V((u, v, 0))
        for u, v in [
            (x, -y + a),
            (x, y - a),
            (x - a, y),
            (-x + a, y),
            (-x, y - a),
            (-x, -y + a),
            (-x + a, -y),
            (x - a, -y),
        ]
    ]


def body(m, p, size, shade, chamfer=0.034, edge=0.006, basis=I):
    w, d, h = size
    e = min(edge, min(size) * 0.36)
    sections = [(-h / 2, 0), (h / 2, 0)]
    if not m.lod:
        sections = [(-h / 2, e), (-h / 2 + e, 0), (h / 2 - e, 0), (h / 2, e)]
    rings = []
    for z, b in sections:
        ring = cut(Z * z, (w - 2 * b, d - 2 * b), chamfer - b * 0.54)
        rings.append([V(p) + basis @ q for q in ring])
    m.shell(rings, shade, False)


def cushion(m, c, size, basis, seam=True):
    """Tensioned vinyl bolster with rolled borders and raised welt."""
    w, d, h = size
    if m.lod == 2:
        m.box(c, size, VINYL, basis=basis)
        return
    n = 24 if not m.lod else 12

    def edge(angle, height, factor):
        x, y = cos(angle), sin(angle)

        def round_corner(v):
            return v * max(1e-8, abs(v)) ** (-0.48)

        offset = V((round_corner(x) * factor * w, round_corner(y) * factor * d, height * h)) * 0.5
        return V(c) + basis @ offset

    profile = [(-1, 0.86), (-0.58, 1), (0.45, 1), (0.69, 0.981), (0.92, 0.849), (1, 0.608)]
    if m.lod:
        profile = [(-1, 0.95), (0.64, 1), (1, 0.78)]
    rings = [[edge(i * 2 * pi / n, a, b) for i in range(n)] for a, b in profile]
    m.shell(rings, VINYL)
    if seam and not m.lod:
        m.tube(rings[3] + [rings[3][0]], 0.0026, PIPING, 5, ref=basis @ Z)


def fastener(m, p, axis, r=0.009):
    if m.lod:
        return
    m.disk(p, axis, r, 0.006, STEEL, 8)
    m.disk(V(p) + axis * 0.003, axis, r * 0.52, 0.001, RUBBER, 6)


def trim(m, a, b, r, mat):
    a, b = V(a), V(b)
    m.disk((a + b) / 2, b - a, r, (b - a).length, mat, 10)


def deck(m):
    body(m, (0, 0.125, 0.084), (1.618, 2.423, 0.168), FRAME, 0.151, 0.019)
    body(m, (0, 0.125, 0.163), (1.575, 2.391, 0.036), BLUE, 0.148)
    body(m, (0, -1.35, 0.026), (1.295, 0.637, 0.052), STEEL, 0.094)
    body(m, (0, -1.355, 0.054), (1.263, 0.602, 0.015), FRAME, 0.081, 0.004)
    m.box((0, -1.089, 0.119), (1.255, 0.023, 0.055), RUBBER)
    m.badge("stripe", (0, -1.101, 0.119), 1.207, 0.044, I)
    m.box((0, -1.078, 0.159), (1.322, 0.012, 0.009), ICE)
    m.badge("title", (0, -1.345, 0.0621), 0.638, 0.128, UP)
    for s in SIDES:
        m.box((s * 0.624, 0.065, 0.178), (0.271, 1.898, 0.027), FRAME, 0.01)
        m.box((s * 0.747, 0.067, 0.188), (0.018, 1.813, 0.011), STEEL)
        m.box((s * 0.465, -1.35, 0.065), (0.114, 0.446, 0.008), GOLD)
        if m.lod < 2:
            for k in range(3):
                m.box((s * 0.465, -1.473 + k * 0.123, 0.07), (0.121, 0.04, 0.004), FRAME, 0, turn(z=26 * s))
            for y in [-0.824, 0.906]:
                m.disk((s * 0.664, y, 0.195), Z, 0.038, 0.014, RUBBER, 10)
                fastener(m, (s * 0.664, y, 0.203), Z, 0.023)
            for n in range(9):
                y = -0.672 + n * 0.169
                m.box((s * 0.603, y, 0.195), (0.146, 0.022, 0.009), RUBBER, 0, turn(z=12 * s))
            for j in range(4):
                m.box((0, -1.35 + s * (0.129 + j * 0.042), 0.064), (0.708, 0.019, 0.006), RUBBER, 0)
        for y in [-0.831, 0.903]:
            m.box((s * 0.805, y, 0.093), (0.022, 0.201, 0.088), STEEL, 0.007)
    # Swivel and lift column.
    m.loft(
        [
            (0.172, 0, 0.067, 0.275, 0.25),
            (0.224, 0, 0.067, 0.273, 0.248),
            (0.251, 0, 0.067, 0.222, 0.211),
            (0.335, 0, 0.067, 0.182, 0.18),
        ],
        BLUE,
        24,
    )
    for z, r, h, mat in [
        (0.335, 0.201, 0.047, RUBBER),
        (0.354, 0.194, 0.016, GOLD),
        (0.411, 0.154, 0.102, STEEL),
        (0.465, 0.195, 0.031, BRASS),
        (0.498, 0.25, 0.051, FRAME),
    ]:
        m.disk((0, 0.067, z), Z, r, h, mat, 24)
    body(m, (0, 0.097, 0.536), (0.719, 0.535, 0.089), BLUE, 0.083, 0.013)
    for s in SIDES:
        # Articulated, non-slip stirrup plates. The boot soles define zero.
        b = cycle.footrest(s)
        p = cycle.ankle(s) + b @ V((0, -0.045, -0.1259))

        def local(x, y, z):
            return p + b @ V((x, y, z))

        body(m, local(0, 0, -0.031), (0.227, 0.379, 0.042), STEEL, 0.021, 0.006, b)
        body(m, local(0, 0, -0.009), (0.209, 0.36, 0.014), RUBBER, 0.02, 0.004, b)
        m.box(local(0, -0.171, 0.006), (0.17, 0.014, 0.023), GOLD, 0.004, b)
        m.box(local(0, 0.16, 0.014), (0.176, 0.032, 0.055), FRAME, 0.006, b)
        m.box(local(s * 0.106, 0, -0.012), (0.018, 0.289, 0.052), BLUE, 0.005, b)
        m.disk(local(0, -0.081, -0.058), b @ X, 0.039, 0.257, FRAME)
        m.disk(local(s * 0.13, -0.081, -0.058), b @ X, 0.026, 0.008, BRASS)
        m.box((s * 0.208, -0.541, 0.209), (0.145, 0.136, 0.095), BLUE, 0.017)
        if m.lod < 2:
            for i in range(-3, 4):
                m.box(local(0, i * 0.043, -0.0025), (0.191, 0.023, 0.005), FRAME, 0, b)
            for i in SIDES:
                fastener(m, local(i * 0.085, -0.166, 0), b @ Z)
    # Flexible return hoses and connectors on the underside of the seat.
    if m.lod < 2:
        for s in SIDES:
            path = [
                (s * x, y, z)
                for x, y, z in [
                    (0.27, 0.923, 0.449),
                    (0.352, 0.814, 0.406),
                    (0.389, 0.62, 0.324),
                    (0.38, 0.295, 0.304),
                    (0.311, 0.133, 0.344),
                    (0.306, 0.092, 0.431),
                    (0.306, 0.092, 0.52),
                ]
            ]
            m.tube(path, 0.027, RUBBER, 10)
            m.disk(path[-1], Z, 0.044, 0.091, BRASS)
            m.disk((s * 0.306, 0.092, 0.459), Z, 0.034, 0.028, STEEL)
            if not m.lod:
                m.tube([V(v) + s * 0.038 * X for v in path], 0.012, HOSE, 8)


def mast(m):
    # Industrial service spine. The upper and lower ports match the
    # actual Pilot Bay wall tray and conduit, supplied at staging time.
    body(m, (0, 0.992, 1.279), (0.389, 0.396, 2.229), FRAME, 0.061, 0.022)
    body(m, (0, 0.982, 0.371), (0.571, 0.551, 0.384), BLUE, 0.09, 0.024)
    body(m, (0, 0.956, 2.227), (0.46, 0.44, 0.413), BLUE, 0.06, 0.014)
    body(m, (0, 0.951, 2.425), (0.45, 0.424, 0.047), STEEL, 0.049)
    for i in (-1, 0, 1):
        for z in [0.35, 2.2]:
            m.disk((i * 0.07, 1.201, z), Y, 0.033, 0.078, BRASS, 8)
            m.disk((i * 0.07, 1.239, z), Y, 0.03, 0.042, RUBBER, 8)
    for s in SIDES:
        m.box((s * 0.194, 0.977, 1.303), (0.051, 0.214, 1.459), BLUE, 0.012)
        m.box((s * 0.201, 0.879, 1.266), (0.046, 0.026, 1.336), STEEL)
        if m.lod < 2:
            for i in range(8):
                m.box((s * 0.221, 0.996, 0.69 + 0.049 * i), (0.008, 0.116, 0.019), RUBBER, 0, turn(20))
            m.badge("plate", (s * 0.22, 1.006, 1.393), 0.134, 0.066, turn(z=s * 90))
        m.box((s * 0.246, 0.841, 1.708), (0.121, 0.176, 0.134), BLUE, 0.026)
        m.box((s * 0.167, 0.767, 1.918), (0.128, 0.235, 0.222), BLUE, 0.03)
        m.box((s * 0.214, 0.945, 2.235), (0.063, 0.186, 0.287), WHITE, 0.021)
        m.box((s * 0.247, 0.949, 2.345), (0.013, 0.144, 0.024), GOLD)
        if m.lod < 2:
            m.badge("bay", (s * 0.249, 0.945, 2.243), 0.152, 0.113, turn(z=s * 90))
            for k in range(3):
                m.box((s * 0.246, 0.945, 2.175 - 0.019 * k), (0.008, 0.09, 0.009), FRAME, 0)
        # Service loop tracking past the headrest into the back shell.
        path = [
            (s * x, y, z)
            for x, y, z in [
                (0.196, 0.92, 1.55),
                (0.299, 0.923, 1.55),
                (0.365, 0.893, 1.531),
                (0.413, 0.815, 1.412),
                (0.421, 0.73, 1.19),
                (0.413, 0.693, 1.09),
                (0.38, 0.602, 1.015),
                (0.26, 0.451, 0.96),
            ]
        ]
        m.tube(path, 0.031, RUBBER, 12)
        m.disk((s * 0.251, 0.921, 1.55), X, 0.046, 0.068, BRASS, 10)
        if m.lod < 2:
            m.tube([V(v) + X * s * 0.045 for v in path[1:]], 0.014, HOSE, 8)
            for k in [2, 4, 6]:
                v = V(path[k])
                tangent = V(path[k + 1]) - V(path[k - 1])
                m.disk(v + X * s * 0.011, tangent, 0.051, 0.028, STEEL, 10)
    # The illuminated status strip is mechanically paired with the
    # five lamps on the diagnostic arm, visible above the docked hood.
    body(m, (0, 0.735, 2.254), (0.328, 0.267, 0.027), FRAME, 0.021, 0.005, turn(90))
    m.badge("bay", (0, 0.721, 2.278), 0.203, 0.147, I)
    for k in range(5):
        p = V(((k - 2) * 0.042, 0.73, 2.16))
        m.box(p - Y * 0.009, (0.039, 0.003, 0.019), RUBBER, 0)
        m.joint = f"Level{k}"
        m.box(p, (0.034, 0.003, 0.013), ICE, 0)
    m.joint = "Mount"
    m.disk((0, 0.969, 2.477), Z, 0.113, 0.072, RUBBER)
    m.disk((0, 0.969, 2.539), Z, 0.082, 0.084, WARM)
    m.disk((0, 0.969, 2.591), Z, 0.091, 0.027, FRAME)
    if not m.lod:
        for i in range(6):
            a = i * pi / 3
            m.disk((0.084 * cos(a), 0.969 + 0.084 * sin(a), 2.54), Z, 0.005, 0.093, STEEL, 6)


def upholstery(m):
    body(m, (0, 0.092, 0.586), (0.685, 0.534, 0.053), FRAME, 0.071)
    cushion(m, (0.01, 0.068, 0.63), (0.567, 0.509, 0.116), turn(5))
    for s in SIDES:
        cushion(m, (s * 0.304, 0.095, 0.67), (0.078, 0.449, 0.166), turn(x=5, y=s * -8))
    # Slotted lumbar recess leaves room for the pilot's rear harness.
    b = turn(-18)
    p = V((0, 0.468, 1.099))

    def local(x, y, z):
        return p + b @ V((x, y, z))

    body(m, local(0, 0.089, -0.028), (0.631, 0.936, 0.102), FRAME, 0.049, 0.014, b @ turn(90))
    # The seat is tilted and its ribs face forward.
    for s in SIDES:
        m.box(local(s * 0.301, 0.05, -0.05), (0.045, 0.105, 0.819), BLUE, 0.019, b)
        m.box(local(s * 0.313, -0.007, -0.039), (0.018, 0.01, 0.663), ICE, 0.003, b)
        for i in range(3):
            cushion(m, local(s * 0.2, -0.042, -0.313 + i * 0.261), (0.169, 0.249, 0.176), b @ turn(90))
    # Cutout for the battery on the rear of the pilot harness.
    cushion(m, local(0, 0.023, -0.071), (0.238, 0.717, 0.077), b @ turn(90))
    body(m, (0, 0.501, 1.513), (0.392, 0.26, 0.075), BLUE, 0.046, 0.008, turn(79))
    cushion(m, (0, 0.48, 1.522), (0.364, 0.214, 0.098), turn(79))
    for s in SIDES:
        cushion(m, (s * 0.179, 0.412, 1.508), (0.064, 0.206, 0.136), turn(82, z=s * -20), False)


def armrests(m):
    for s in SIDES:
        x = s * 0.386
        # Bearing, upright and arm pad with wrist support.
        m.disk((x, 0.107, 0.559), X, 0.082, 0.154, FRAME, 20)
        m.disk((s * 0.467, 0.107, 0.559), X, 0.057, 0.016, BRASS)
        m.disk((s * 0.48, 0.107, 0.559), X, 0.039, 0.015, STEEL, 8)
        m.box((x, 0.097, 0.691), (0.088, 0.164, 0.313), BLUE, 0.026, turn(4))
        m.box((x - 0.048 * s, 0.099, 0.727), (0.012, 0.071, 0.188), STEEL)
        body(m, (x, 0.031, 0.853), (0.189, 0.602, 0.077), FRAME, 0.045, 0.011)
        cushion(m, (x, 0.12, 0.921), (0.171, 0.39, 0.103), turn(10.5))
        m.box((x + s * 0.09, 0.075, 0.856), (0.023, 0.349, 0.048), WHITE, 0.008)
        m.badge("side", (x + s * 0.102, 0.075, 0.856), 0.274, 0.039, turn(z=90 * s))
        path = [(x, 0.139, 0.817), (x, 0.199, 0.724), (x, 0.214, 0.636), (x, 0.202, 0.601), (x, 0.158, 0.579)]
        m.tube(path, 0.024, RUBBER, 9)
        if m.lod < 2:
            for k in range(4):
                m.box((x + s * 0.047, 0.064 + 0.028 * k, 0.718), (0.008, 0.011, 0.109), RUBBER, 0, turn(-8))
            m.tube([V(a) + X * 0.035 * s for a in path], 0.011, HOSE, 8)
        c = V((s * 0.38, -0.209, 0.9))
        body(m, c, (0.204, 0.284, 0.075), WHITE, 0.028, 0.009)
        body(m, c + 0.038 * Z, (0.183, 0.266, 0.024), FRAME, 0.023, 0.004)
        body(m, c + 0.05 * Z + Y * 0.052, (0.158, 0.104, 0.018), RUBBER, 0.022, 0.003)
        m.box(c + V((0, -0.143, 0.004)), (0.124, 0.005, 0.014), ICE)
        # Two separate controls, one compliant plunger and a ridged jog wheel.
        if s > 0:
            p = cycle.KEY
            m.disk(p - Z * 0.0193, Z, 0.026, 0.008, BRASS, 24)
            m.disk(p - Z * 0.0143, Z, 0.022, 0.004, ICE, 24)
            m.joint = "Input"
            m.disk(p - Z * 0.014, Z, 0.0184, 0.026, RUBBER, 24)
            m.disk(p - Z * 0.003, Z, 0.0175, 0.006, GOLD, 20)
            m.joint = "Mount"
            m.badge("button", (0.366, -0.29, 0.9505), 0.089, 0.028, UP)
            if m.lod < 2:
                for k in range(3):
                    m.box((0.43, -0.301 + k * 0.016, 0.955), (0.018, 0.008, 0.011), [ICE, ICE, WARM][k])
        else:
            m.disk((-0.365, -0.215, 0.95), Z, 0.045, 0.018, BRASS)
            m.disk((-0.365, -0.215, 0.959), Z, 0.04, 0.005, RUBBER)
            if not m.lod:
                for n in range(16):
                    a = pi * n / 8
                    m.disk((-0.365 + 0.04 * cos(a), -0.215 + 0.04 * sin(a), 0.958), Z, 0.003, 0.006, STEEL, 5)
            m.badge("escape", (-0.38, -0.29, 0.9505), 0.109, 0.025, UP)
        if not m.lod:
            for j in SIDES:
                fastener(m, (x + j * 0.06, -0.317, 0.95), Z, 0.006)
            for j in SIDES:
                for k in SIDES:
                    fastener(m, (s * 0.475, 0.106 + j * 0.035, 0.559 + k * 0.033), s * X, 0.006)


def lamp(index):
    return MONITOR + PANEL @ V((-0.14 + index * 0.07, -0.039, -0.159))


def monitor(m):
    # Rigid stand, cable glands and dimensional trim around the screen.
    a = V((-0.212, 0.875, 1.425))
    b = V((-0.691, 0.76, 1.559))
    c = MONITOR + PANEL @ Y * 0.074
    for start, end in [(a, b), (b, c)]:
        trim(m, start, end, 0.038, FRAME)
        trim(m, start.lerp(end, 0.12), end.lerp(start, 0.12), 0.042, STEEL)
    m.disk(b, Z, 0.067, 0.15, FRAME)
    m.disk(b + 0.074 * Z, Z, 0.055, 0.024, BRASS)
    m.disk(c, PANEL @ Y, 0.092, 0.082, FRAME)
    if m.lod < 2:
        m.tube(
            [a, a - X * 0.2 - Z * 0.054, b - Z * 0.104, c + Y * 0.074 - Z * 0.114, c - Z * 0.056], 0.019, RUBBER
        )

    def position(x, y, z):
        return MONITOR + PANEL @ V((x, y, z))

    body(m, MONITOR, (0.555, 0.382, 0.092), FRAME, 0.031, 0.009, PANEL @ UP)
    body(m, position(0, -0.042, 0.021), (0.526, 0.313, 0.022), STEEL, 0.02, 0.004, PANEL @ UP)
    body(m, position(0, -0.055, 0.021), (0.51, 0.298, 0.012), BLUE, 0.016, 0.002, PANEL @ UP)
    m.badge("live", position(0, -0.0615, 0.021), 0.477, 0.268, PANEL)
    for s in SIDES:
        m.box(position(s * 0.263, -0.029, -0.021), (0.039, 0.055, 0.206), GOLD, 0.009, PANEL)
        if not m.lod:
            for n in range(3):
                m.box(position(s * 0.263, -0.058, -0.02 + n * 0.023), (0.019, 0.005, 0.009), FRAME, 0, PANEL)
            fastener(m, position(s * 0.225, -0.046, -0.156), PANEL @ -Y)
    for k in range(5):
        p = lamp(k)
        m.box(p - PANEL @ Y * 0.008, (0.061, 0.004, 0.022), RUBBER, 0.001, PANEL)
        m.joint = f"Level{k}"
        m.box(p, (0.055, 0.004, 0.013), ICE, 0.001, PANEL)
    m.joint = "Mount"
