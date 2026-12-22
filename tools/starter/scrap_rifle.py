"""SR-06. Reciprocating bolt, ported muzzle brake and removable magazine."""

from weapon_mount import coupling
from workshop import (
    accent,
    arc,
    black,
    bolt,
    brass,
    copper,
    cyl,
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
    rubber,
    sleeve,
    tau,
    trim,
)


def build():
    coupling("SR-06")
    joint("Muzzle", (0, 1.22, 0.03))
    # Receiver and separate upper rail.
    plate((0, 0.412, 0.027), (0.311, 0.584, 0.288), black, 0.011, 0.041)
    plate((0, 0.472, 0.147), (0.286, 0.514, 0.069), ivory, 0.006, 0.032, 2)
    plate((0, 0.43, 0.189), (0.135, 0.521, 0.031), graphite, 0.003, 0.01)
    for i in range(8):
        plate((0, 0.221 + i * 0.059, 0.207), (0.135, 0.029, 0.018), accent, 0.002)
    plate((0, 0.351, 0.235), (0.104, 0.157, 0.056), black, 0.005, 0.014)
    plate((0, 0.351, 0.275), (0.118, 0.13, 0.071), paint, 0.005, 0.021)
    for d in (-1, 1):
        plate((0, 0.351 + 0.069 * d, 0.276), (0.091, 0.022, 0.049), rubber, 0.003, 0.012)
        plate((0, 0.351 + 0.081 * d, 0.276), (0.061, 0.008, 0.022), glow, 0.002, 0.006)
    for side in (-1, 1):
        plate((side * 0.154, 0.41, 0.02), (0.026, 0.428, 0.183), ivory, 0.006, 0.037, 0)
        plate((side * 0.169, 0.434, 0.044), (0.012, 0.282, 0.076), rubber, 0.004, 0.017, 0)
        for y in (0.252, 0.577):
            bolt(side * 0.166, y, 0.075, 0, side, 0.01)
        for k in range(4):
            plate((side * 0.168, 0.295 + 0.034 * k, -0.022), (0.005, 0.016, 0.054), black, 0, rot=(0.34, 0, 0))
        plate((side * 0.171, 0.519, -0.023), (0.006, 0.104, 0.04), red, 0, 0.007, 0)
        # Exposed coolant tube protected by a lower stiffener.
        hose(
            [
                (side * 0.159, 0.109, -0.102),
                (side * 0.187, 0.218, -0.111),
                (side * 0.19, 0.459, -0.109),
                (side * 0.156, 0.614, -0.069),
            ],
            0.014,
            copper,
        )
        plate((side * 0.157, 0.4, -0.111), (0.026, 0.311, 0.044), black, 0.003, 0.009, 0)
    # A worn box magazine with a rolled base and inspection windows.
    plate((0, 0.397, -0.137), (0.228, 0.268, 0.104), accent, 0.008, 0.023, 2)
    prism((0, 0, 0), [(0.274, -0.159), (0.48, -0.159), (0.535, -0.388), (0.302, -0.413)], 0.174, black, 0.009, 0)
    plate((0, 0.419, -0.396), (0.204, 0.262, 0.048), paint, 0.006, 0.017, 2, rot=(0.106, 0, 0))
    for side in (-1, 1):
        for j in range(3):
            plate(
                (side * 0.087, 0.328 + j * 0.055, -0.281),
                (0.014, 0.024, 0.164),
                accent,
                0.002,
                0.009,
                0,
                rot=(0.16, 0, 0),
            )
    # Heat sink wrapped around a continuous, hollow bore.
    sleeve((0, 0.951, 0.03), 0.049, 0.077, 0.516, graphite, 1, 24, 0)
    cyl((0, 0.714, 0.03), 0.146, 0.138, graphite, 1, 0.003, 12)
    cyl((0, 0.74, 0.03), 0.149, 0.024, trim, 1, 0, 12)
    for i in range(6):
        cyl((0, 0.786 + 0.036 * i, 0.03), 0.102, 0.016, copper if i in (0, 5) else accent, 1, 0, 16)
    for j in range(4):
        a = pi / 4 + j * pi / 2
        arc((0, 0.854, 0.03), 0.105, 0.133, a - 0.49, a + 0.49, 0.254, paint, 1, 4, 0.004)
    for y in (0.758, 0.979):
        sleeve((0, y, 0.03), 0.074, 0.138, 0.027, black, 1, 16, 0)
    # Floating cage around the bore exposes real rectangular gas ports.
    for y, r, d, m in [
        (1.011, 0.114, 0.043, accent),
        (1.045, 0.123, 0.039, graphite),
        (1.123, 0.122, 0.015, accent),
        (1.189, 0.127, 0.05, graphite),
    ]:
        sleeve((0, y, 0.03), 0.067, r, d, m, 1, 16, 0.002)
    for k in range(8):
        a = tau * k / 8 + pi / 8
        arc((0, 1.122, 0.03), 0.085, 0.122, a - 0.131, a + 0.131, 0.142, graphite, 1, 2, 0.002)
    sleeve((0, 1.211, 0.03), 0.049, 0.096, 0.016, trim, 1, 24, 0)
    sleeve((0, 1.217, 0.03), 0.053, 0.081, 0.006, black, 1, 24, 0)
    # Bolt reciprocates independently; the bore and gameplay muzzle stay put.
    mount(joint("Bolt", (0, 0.484, 0.044)))
    for side in (-1, 1):
        plate((side * 0.178, 0, 0), (0.016, 0.137, 0.043), brass, 0.003, 0.008, 0)
        cyl((side * 0.199, 0.014, 0), 0.016, 0.047, graphite, 0, 0, 12)
        plate((side * 0.222, 0.011, 0), (0.02, 0.059, 0.045), trim, 0.002, 0.008, 0)
