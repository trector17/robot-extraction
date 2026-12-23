"""Twin boom, telescopic drives and a trunnion-mounted cylindrical reader."""

from math import atan2, cos, degrees, pi, radians, sin

import pod_cycle as cycle
from grid_mesh import I, V, X, Y, Z, turn
from pod_finish import (
    FRAME,
    BLUE,
    WHITE,
    STEEL,
    GOLD,
    BRASS,
    HOSE,
    RUBBER,
    LENS,
    ICE,
)
from pod_seat import SIDES, body, fastener, trim

RADIUS = 0.24


def collar(m, p, side, r, cap=BRASS):
    # A stepped bearing, bolted retaining plate and hexagonal socket.
    axis = side * X
    m.disk(p, axis, r, r * 0.86, FRAME, 24)
    m.disk(p + axis * r * 0.43, axis, r * 0.86, r * 0.19, STEEL, 24)
    m.disk(p + axis * r * 0.54, axis, r * 0.54, r * 0.17, cap, 16)
    if not m.lod:
        m.disk(p + axis * r * 0.62, axis, r * 0.248, r * 0.058, RUBBER, 6)
        for i in range(5):
            a = i * 2 * pi / 5
            fastener(m, p + axis * r * 0.535 + (Z * cos(a) + Y * sin(a)) * 0.703 * r, axis, r * 0.078)


def ram(m, side):
    base = cycle.JACK + X * side * 0.277
    end = cycle.PIN + X * side * 0.277
    axis = (end - base).normalized()
    m.joint = "Barrel"
    trim(m, base, base + axis * 0.251, 0.036, BLUE)
    m.disk(base + axis * 0.146, axis, 0.037, 0.127, GOLD, 14)
    m.disk(base + axis * 0.251, axis, 0.039, 0.036, STEEL)
    m.disk(base + axis * 0.268, axis, 0.031, 0.017, RUBBER)
    collar(m, base, side, 0.049)
    if m.lod < 2:
        for k in range(4):
            m.disk(base + axis * (0.071 + k * 0.046), axis, 0.038, 0.006, FRAME)
        p = base + X * 0.033 * side
        m.tube(
            [
                p + axis * 0.051,
                p + axis * 0.074 + X * 0.012 * side,
                p + axis * 0.198 + X * 0.012 * side,
                p + axis * 0.219,
            ],
            0.007,
            STEEL,
            6,
        )
    m.joint = "Rod"
    trim(m, end, end - axis * 0.268, 0.021, STEEL)
    m.disk(end - axis * 0.039, axis, 0.032, 0.039, BRASS)
    collar(m, end, side, 0.042, GOLD)


def swing(m):
    a, b = cycle.HINGE, cycle.GIMBAL
    m.joint = "Mount"
    m.disk(a, X, 0.074, 0.493, STEEL, 24)
    m.disk(a, X, 0.094, 0.271, BLUE, 24)
    for s in SIDES:
        m.joint = "Boom"
        offset = X * s * 0.209
        slope = b - a
        basis = turn(degrees(atan2(-slope.z, -slope.y)))
        center = (a + b) * 0.5 + offset
        # Two longitudinal flanges and an inset web, with a bolt through
        # both flanges where the hydraulic clevis lands.
        body(m, center, (0.112, 0.405, 0.076), BLUE, 0.037, 0.008, basis @ turn(y=90))
        for h in (0.045, -0.045):
            m.box(center + basis @ Z * h, (0.082, 0.397, 0.025), FRAME, 0.007, basis)
        if m.lod < 2:
            m.box(center + X * s * 0.039, (0.011, 0.324, 0.061), STEEL, 0.006, basis)
            m.box(center + X * s * 0.044, (0.009, 0.286, 0.045), BLUE, 0.005, basis)
            m.box(center + X * s * 0.049 + basis @ Y * 0.069, (0.006, 0.111, 0.018), GOLD, 0, basis)
        m.disk(cycle.PIN + X * s * 0.243, X, 0.031, 0.095, BRASS)
        collar(m, a + offset, s, 0.091)
        collar(m, b + offset, s, 0.071)
        ram(m, s)
        if m.lod == 2:
            continue
        # A shrouded umbilical attached at either end with a free loop.
        # Mid-span weights distribute the bend as the boom rises.
        p = a + X * s * 0.137
        path = [
            p + V(v)
            for v in [
                (0, 0.139, 0.142),
                (0, 0.056, 0.148),
                (0, -0.063, 0.189),
                (0, -0.133, 0.171),
                (0, -0.181, 0.111),
                (0, -0.21, 0.033),
                (0, -0.247, 0.004),
            ]
        ]
        weights = [0, 0, 0.16, 0.38, 0.71, 0.96, 1]

        def flex(i):
            if weights[i] == 0:
                return "Mount"
            if weights[i] == 1:
                return "Boom"
            return {"Mount": 1 - weights[i], "Boom": weights[i]}

        m.tube(path, 0.02, RUBBER, 10, group=flex)
        if not m.lod:
            m.tube([q - X * s * 0.028 for q in path], 0.011, HOSE, 8, group=flex)
        m.joint = "Mount"
        m.disk(path[1], Y, 0.031, 0.052, BRASS)
        m.joint = "Boom"
        m.disk(path[-1], Z, 0.029, 0.059, STEEL)


def glass(m):
    """Slightly convex smoked lens with permanent rails and a rotating scan.

    A single smooth arc keeps the highlights coherent. The housing and the
    return around the inside close the shell behind the bright bezel.
    """
    m.joint = "Hood"
    n = (40, 16, 10)[m.lod]
    theta = radians(56)

    def ring(deg, radius, h):
        return cycle.LENS + V((sin(deg) * radius, -cos(deg) * radius, h))

    # A centreline, bevel and shallow inner return form the glass.
    sections = [(-0.073, -0.009), (-0.057, -0.003), (0, 0), (0.054, -0.003), (0.071, -0.008)]
    if m.lod:
        sections = [sections[0], sections[2], sections[-1]]
    prev = None
    for h, delta in sections:
        row = [m.v(ring((2 * i / n - 1) * theta, RADIUS + delta, h)) for i in range(n + 1)]
        if prev is not None:
            for i in range(n):
                uv = [(x / n, (y + 0.073) / 0.144) for x, y in [(i, last), (i + 1, last), (i + 1, h), (i, h)]]
                m.face([prev[i], prev[i + 1], row[i + 1], row[i]], LENS, True, uv)
        prev = row
        last = h
    for s in SIDES:
        edge = ring(s * theta, RADIUS - 0.008, 0)
        # Local -Y is the outward normal of the curved lens.
        basis = turn(z=s * 56)
        m.box(edge, (0.034, 0.045, 0.166), FRAME, 0.008, basis)
        m.box(edge - basis @ Y * 0.021, (0.021, 0.01, 0.111), STEEL, 0.004, basis)
        m.box(edge - basis @ Y * 0.027, (0.011, 0.005, 0.084), ICE, 0.002, basis)
        # Bullnose cheek guard attached to the articulated side plate.
        body(m, (s * 0.207, 0.215, 1.616), (0.118, 0.213, 0.056), BLUE, 0.029, 0.008, turn(9, y=s * 90))
        m.disk((s * 0.235, 0.21, 1.595), X, 0.047, 0.023, FRAME)
        m.disk((s * 0.248, 0.21, 1.595), X, 0.033, 0.009, BRASS)
        m.disk((s * 0.256, 0.21, 1.595), X, 0.019, 0.009, STEEL, 8)
        # Legible optical fiducials remain just outside the central scan area.
        if m.lod < 2:
            for k in range(5):
                a = s * (0.646 + k * 0.049)
                h = 0.018 if k % 2 == 0 else 0.009
                m.box(ring(a, 0.239, 0.033), (0.003, 0.003, h), ICE, 0, turn(z=degrees(a)))

    def arc(h, radius, width, shade, height=1):
        path = [ring(theta * (2 * i / n - 1), radius, h) for i in range(n + 1)]
        m.tube(path, width, shade, 8, (height, 1), ref=Z)

    arc(-0.076, 0.226, 0.018, FRAME, 0.69)
    arc(0.073, 0.222, 0.022, FRAME, 0.84)
    arc(-0.068, 0.241, 0.0048, ICE)
    arc(0.062, 0.241, 0.0048, ICE)
    if m.lod < 2:
        arc(-0.083, 0.232, 0.006, STEEL, 0.84)
        arc(0.084, 0.234, 0.008, STEEL, 0.77)
    # Follows the convex profile with a narrow, graded reflection.
    m.joint = "Sweep"
    path = [ring(0, RADIUS + d + 0.002, z) for z, d in sections]
    m.tube(path, 0.0021, ICE, 6)
    if not m.lod:
        m.tube([p - X * 0.0036 + Y * 0.001 for p in path], 0.001, STEEL, 5)
        for k in range(5):
            m.box((0, 0.076, 1.549 + k * 0.009), (0.006 if k != 2 else 0.02, 0.001, 0.0014), ICE, 0)
    m.joint = "Hood"


def reader(m):
    m.joint = "Hood"
    m.disk(cycle.GIMBAL, X, 0.042, 0.477, STEEL)
    # Rolled composite shell over the optical array.
    levels = [
        (1.744, 0, 0.28, 0.205, 0.182),
        (1.752, 0, 0.28, 0.214, 0.194),
        (1.79, 0, 0.287, 0.216, 0.192),
        (1.848, 0, 0.293, 0.195, 0.168),
        (1.881, 0, 0.306, 0.136, 0.119),
        (1.894, 0, 0.313, 0.089, 0.086),
    ]
    m.loft(levels if not m.lod else levels[::2] + levels[-1:], WHITE, 32, 0.715)
    m.loft([(1.731, 0, 0.276, 0.209, 0.185), (1.745, 0, 0.276, 0.214, 0.195)], RUBBER, 30, 0.71)
    body(m, (0, 0.286, 1.879), (0.136, 0.248, 0.042), BLUE, 0.037, 0.008, turn(5))
    m.box((0, 0.191, 1.897), (0.077, 0.043, 0.009), GOLD, 0.004, turn(5))
    if m.lod < 2:
        for i in range(5):
            m.box((0, 0.24 + i * 0.027, 1.897 + i * 0.0023), (0.093, 0.014, 0.017), RUBBER, 0.003, turn(5))
    # Visor hangs from a double lip over the brow rather than intersecting
    # the forehead. The hollow behind it clears the pilot's insulated cans.
    body(m, (0, 0.121, 1.707), (0.388, 0.089, 0.093), BLUE, 0.041, 0.008)
    body(m, (0, 0.117, 1.661), (0.359, 0.1, 0.034), FRAME, 0.041, 0.008)
    m.badge("warning", (0, 0.0758, 1.713), 0.268, 0.034, I)
    for s in SIDES:
        p = V((s * 0.202, 0.256, 1.711))
        body(m, p, (0.173, 0.299, 0.058), WHITE, 0.043, 0.013, turn(0, s * 90, 0))
        body(m, p + X * s * 0.028, (0.137, 0.26, 0.019), BLUE, 0.039, 0.004, turn(0, s * 90, 0))
        m.box((s * 0.228, 0.309, 1.713), (0.021, 0.056, 0.115), GOLD, 0.008, turn(-18))
        m.disk((s * 0.209, 0.347, 1.716), X, 0.057, 0.06, FRAME)
        m.disk((s * 0.247, 0.347, 1.716), X, 0.043, 0.019, STEEL)
        m.disk((s * 0.26, 0.347, 1.716), X, 0.03, 0.018, BLUE)
        m.disk((s * 0.272, 0.347, 1.716), X, 0.014, 0.011, ICE)
        if not m.lod:
            for j in range(4):
                m.box((s * 0.239, 0.162 + j * 0.024, 1.724), (0.013, 0.012, 0.043), FRAME, 0.002, turn(-22))
            for y in (0.166, 0.29):
                fastener(m, (s * 0.241, y, 1.665), X * s)
            path = [
                (s * x, y, z)
                for x, y, z in [
                    (0.199, 0.342, 1.799),
                    (0.205, 0.427, 1.8),
                    (0.227, 0.447, 1.759),
                    (0.227, 0.441, 1.692),
                    (0.219, 0.404, 1.646),
                    (0.211, 0.301, 1.599),
                    (0.211, 0.246, 1.597),
                ]
            ]
            m.tube(path, 0.014, HOSE, 8)
            m.disk((s * 0.209, 0.28, 1.604), Y, 0.022, 0.033, BRASS)
    glass(m)
