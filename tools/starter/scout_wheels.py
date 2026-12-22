"""SW-04. Four interchangeable steering knuckles on a telescoping subframe."""

from workshop import (
    accent,
    arc,
    black,
    bolt,
    brass,
    copper,
    cos,
    cyl,
    graphite,
    hose,
    ivory,
    joint,
    lathe,
    mount,
    paint,
    pi,
    plate,
    prism,
    ring,
    rubber,
    sin,
    sleeve,
    strut,
    tau,
    trim,
)


def tire():
    # Rounded sidewalls, rolled bead, open centre for the hub.
    lathe(
        (0, 0, 0),
        [
            (0.14, -0.1),
            (0.178, -0.127),
            (0.22, -0.123),
            (0.255, -0.111),
            (0.274, -0.086),
            (0.276, 0.086),
            (0.255, 0.111),
            (0.22, 0.123),
            (0.178, 0.127),
            (0.14, 0.1),
        ],
        rubber,
        0,
        32,
    )
    # Staggered chevron blocks. A single polygon per half forms the cut at
    # the centre line and the wrapped return onto the outside shoulder.
    for i in range(21):
        a = tau * i / 21
        for side in (-1, 1):
            angle = a + side * 0.026
            pt = [
                (x * side, y)
                for x, y in [
                    (0.001, 0.018),
                    (0.078, -0.025),
                    (0.11, -0.021),
                    (0.118, 0.019),
                    (0.089, 0.027),
                    (0.02, 0.062),
                    (0.001, 0.058),
                ]
            ]
            prism((0, -0.275 * sin(angle), 0.275 * cos(angle)), pt, 0.05, rubber, 0, 2, rot=(angle, 0, 0))
            if side > 0:
                plate(
                    (0.114, -0.235 * sin(angle), 0.235 * cos(angle)),
                    (0.032, 0.039, 0.072),
                    rubber,
                    0,
                    0.009,
                    0,
                    rot=(angle, 0, 0),
                )
    # Outer sidewall ribs and bead lock.
    ring((0.124, 0, 0), 0.198, 0.004, graphite, 0, 28)
    cyl((0, 0, 0), 0.147, 0.203, graphite, 0, 0, 24)
    sleeve((0.101, 0, 0), 0.129, 0.162, 0.035, accent, 0, 28, 0)
    sleeve((0.123, 0, 0), 0.136, 0.158, 0.022, paint, 0, 28, 0)
    cyl((0.097, 0, 0), 0.105, 0.033, rubber, 0, 0, 20)
    for i in range(8):
        a = tau * i / 8
        plate((0.121, 0.102 * cos(a), 0.102 * sin(a)), (0.031, 0.078, 0.032), accent, 0, rot=(a, 0, 0))
        cyl((0.137, 0.146 * cos(a), 0.146 * sin(a)), 0.009, 0.009, trim, 0, 0, 6)
    cyl((0.119, 0, 0), 0.085, 0.057, black, 0, 0, 16)
    cyl((0.15, 0, 0), 0.052, 0.033, accent, 0, 0, 8)
    cyl((0.168, 0, 0), 0.034, 0.014, paint, 0, 0, 8)
    for i in range(6):
        a = tau * i / 6
        cyl((0.149, 0.068 * cos(a), 0.068 * sin(a)), 0.011, 0.014, brass, 0, 0, 6)


def corner():
    # The front right is the master. The other corners link to its geometry.
    axle = joint("AxleFR", (0.627, 0.394, 0.301))
    mount(axle)
    cyl((-0.161, 0, 0), 0.075, 0.149, accent, 0, 0, 12)
    for side in (-1, 1):
        strut((-0.327, side * 0.122, 0.067), (-0.177, side * 0.047, -0.026), 0.026, graphite)
    # Coilover with a chrome piston.
    x = -0.204
    cyl((x, 0, 0.166), 0.023, 0.28, trim, 2, 0, 12)
    for z in (0.068, 0.244):
        cyl((x, 0, z), 0.055, 0.036, black, 2, 0, 12)
    hose(
        [(x + 0.043 * cos(i * pi / 4), 0.043 * sin(i * pi / 4), 0.076 + i * 0.0037) for i in range(45)],
        0.008,
        copper,
        False,
    )
    plate((-0.151, 0, 0.274), (0.183, 0.167, 0.064), accent, 0.005, 0.022, 2)
    # Wheel skirt only covers the top. Keep 14 mm of daylight above tread.
    arc((0, 0, 0), 0.318, 0.346, 0.79, pi - 0.79, 0.291, black, 0, 10, 0.002)
    arc((0, 0, 0), 0.343, 0.367, 0.83, pi - 0.83, 0.275, ivory, 0, 10, 0.002)
    arc((0.146, 0, 0), 0.317, 0.36, 0.875, pi - 0.875, 0.025, paint, 0, 9, 0)
    for a in (1.04, pi - 1.04):
        bolt(0.158, 0.339 * cos(a), 0.339 * sin(a), 0, 1, 0.012)
    mount(joint("WheelFR", parent=axle))
    tire()


def build():
    mount(joint("Subframe"))
    plate((0, 0, 0.459), (0.767, 1.054, 0.207), black, 0.017, 0.091, 2)
    plate((0, 0, 0.567), (0.854, 0.953, 0.084), accent, 0.013, 0.087, 2)
    plate((0, 0, 0.356), (0.487, 0.895, 0.204), rubber, 0.013, 0.074, 2)
    for side in (-1, 1):
        y = side * 0.394
        cyl((0, y, 0.301), 0.054, 1.04, accent, 0, 0, 16)
        cyl((0, y, 0.301), 0.113, 0.34, graphite, 0, 0, 12)
        for x in (-0.314, 0.314):
            plate((x, y, 0.356), (0.127, 0.187, 0.224), black, 0.011, 0.043, 0)
            plate((x, side * 0.509, 0.42), (0.126, 0.103, 0.116), paint, 0.007, 0.026)
            bolt(x, side * 0.562, 0.42, 1, side, 0.022)
        plate((0, side * 0.512, 0.455), (0.489, 0.061, 0.125), black, 0.007, 0.026)
        for i in range(-4, 5):
            plate((i * 0.044, side * 0.544, 0.457), (0.019, 0.007, 0.079), accent, 0, rot=(0, 0.19, 0))
        plate((0, side * 0.498, 0.314), (0.246, 0.097, 0.126), accent, 0.009, 0.037)
        for i in (-1, 1):
            bolt(i * 0.077, side * 0.547, 0.31, 1, side, 0.014)
    corner()
