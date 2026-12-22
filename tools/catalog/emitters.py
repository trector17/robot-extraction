"""Coherent optics, ion chambers, ignition nozzles and induction coils."""

from math import cos, pi, sin, tau

import armory as a
import kit as k
from armory import SIDES
from make_core import globe, meter, tank
from workshop import (
    accent,
    arc,
    black,
    bolt,
    brass,
    ceramic,
    copper,
    cyl,
    glass,
    glow,
    graphite,
    hose,
    ivory,
    joint,
    light,
    mount,
    paint,
    plate,
    prism,
    red,
    ring,
    rubber,
    sleeve,
    strut,
    trim,
)


def build(p, end):
    tag = p["id"]
    model = p["model"]
    y = end[1]
    if model in {"laser", "beam_cutter"}:
        laser(tag, y)
    elif model == "focus_beam":
        reflector(tag, y)
    elif model == "prism":
        prism_gun(tag, y)
    elif model == "plasma":
        plasma(tag, y)
    elif model == "tesla":
        coil(tag, y)
    elif model == "flamer":
        ignition(tag, y, end[2])
    else:
        raise KeyError(tag)


def aperture(y, r, x=0, z=0, n=6):
    """Optical outlet at the measured FX point, inside a ceramic bezel."""
    for d, w, h, m in (
        (0.691, 1.074, 0.617, black),
        (0.341, 1, 0.331, trim),
        (0.273, 0.843, 0.321, graphite),
        (0.104, 0.704, 0.103, glass),
        (0.046, 0.277, 0.035, glow),
        (0.026, 0.108, 0.051, light),
    ):
        cyl((x, y - d * r, z), r * w, r * h, m, 1, 0.002 if r * w > 0.043 else 0, 24)
    for rad, t, m in ((0.612, 0.054, glow), (0.486, 0.028, trim), (0.372, 0.033, glow)):
        ring((x, y - r * 0.046, z), r * rad, r * t, m, 1, 24)
    for i in range(n):
        u = tau * i / n
        bolt(x + r * 0.914 * cos(u), y - 0.171 * r, z + r * 0.914 * sin(u), r=0.051 * r)


def busbar(x, start, end, z, mat=copper):
    """Paired feed lines, return connections and visibly insulated cables."""
    for s in SIDES:
        middle = (start + end) * 0.5
        hose(
            [
                (s * x * 0.731, start - 0.03, z + 0.031),
                (s * x, start + 0.058, z),
                (s * x * 1.12, middle, z - 0.043),
                (s * x, end - 0.078, z),
                (s * x * 0.749, end, z + 0.039),
            ],
            0.017,
            mat,
        )
        for t in (-1, 1):
            cyl((s * x * 1.109, middle + 0.038 * t, z - 0.04), 0.026, 0.026, graphite, 1, 0.002, 12)


def radiators(y, d, r, count, material=accent):
    for i in range(count):
        t = y + ((i + 0.5) / count - 0.5) * d
        plate((0, t, 0), (r * 2, 0.45 * d / count, r * 1.66), material if i % 4 else paint, 0.004, r * 0.269)
        plate((0, t, r * 0.833), (r * 0.716, 0.61 * d / count, 0.016), glow, 0.002, 0.003, 2)


def laser(tag, y):
    if tag == "seam_cutter":
        a.block(0.364, 0.257, 0.212, 0.014, paint)
        cyl((0, 0.668, 0), 0.091, 0.348, graphite, 1, 0.006, 12)
        radiators(0.654, 0.287, 0.116, 6)
        for s in SIDES:
            x = s * 0.125
            # Mirrored rollers guard the short torch tip on either side.
            plate((x, 0.732, -0.011), (0.038, 0.524, 0.127), ivory, 0.006, 0.032, 0)
            k.dial((s * 0.147, 0.933, -0.014), 0.081, 0, s, False, 6)
            k.ram((s * 0.139, 0.342, -0.06), (s * 0.147, 0.857, -0.057), 0.022, brass)
            hose(
                [(x, 0.532, 0.079), (x, 0.611, 0.127), (s * 0.039, 0.84, 0.113), (s * 0.038, 0.934, 0.055)],
                0.011,
                copper,
            )
        aperture(y, 0.085, 0, 0, 5)
        a.pipe(0, 0.782, 0.928, 0, 0.076, 0.2, brass)
        k.dial((0, 0.349, 0.13), 0.066, 2, 1, True, 5)
        return
    needle = tag == "comp_needle_laser"
    zapper = tag == "comp_arc_zapper"
    width = 0.222 if needle else 0.308
    a.block(0.439, width, 0.237, 0, ivory, True)
    cyl((0, 0.909, 0), 0.044 if needle else 0.072, 0.836, glass, 1, 0.002, 18)
    if needle:
        a.scope(0.41, 0.216, 0.051, 0.327)
        radiators(0.71, 0.261, 0.115, 8, graphite)
        for i in range(5):
            sleeve((0, 0.856 + 0.09 * i, 0), 0.038, 0.063, 0.021, trim if i % 2 else glow, 1, 12, 0)
        for s in SIDES:
            k.ram((s * 0.081, 0.586, -0.066), (s * 0.041, 1.308, -0.021), 0.017, brass)
        aperture(y, 0.071)
    elif zapper:
        a.drum(0.373, -0.107, 0.122, 0.221, paint)
        for s in SIDES:
            x = 0.119 * s
            strut((x, 0.536, 0), (x, 1.146, 0), 0.026, trim)
            k.spring((x, 0.604, 0), (x, 1.093, 0), 0.039, 0.008, 10)
            k.flare((s * 0.061, 1.369, 0), (x, 1.123, 0), 0.047, brass, 6)
            hose(
                [(x, 1.171, 0), (s * 0.074, 1.221, 0.041), (0.082 * s, 1.291, 0.028), (0.034 * s, 1.316, 0.022)],
                0.006,
                glow,
                False,
            )
        for t in (0.65, 0.832, 1.022, 1.211):
            ring((0, t, 0), 0.074, 0.009, glow, 1, 20)
        aperture(y, 0.092)
    else:
        # Rectangular heat sinks, a ceramic barrel and rear sight.
        a.rail(0.429, 0.149, 0.427, 6)
        a.scope(0.396, 0.232, 0.054, 0.264, False)
        radiators(0.762, 0.347, 0.169, 7)
        busbar(0.179, 0.443, 1.084, -0.065)
        for s in SIDES:
            plate((s * 0.107, 0.969, 0.021), (0.051, 0.713, 0.137), paint, 0.008, 0.054, 0)
            plate((s * 0.135, 1.088, 0.034), (0.017, 0.368, 0.029), glow, 0.003, 0.009, 0)
            bolt(s * 0.134, 1.293, 0.041, 0, s, 0.012)
        for t in (0.963, 1.231):
            ring((0, t, 0), 0.111, 0.014, trim, 1, 20)
        sleeve((0, 1.123, 0), 0.067, 0.089, 0.314, glow, 1, 16, 0)
        aperture(y, 0.141, 0, 0, 8)


def reflector(tag, y):
    if tag == "searchlight_focus":
        a.block(0.337, 0.34, 0.318, 0, paint, False)
        # Wide focus ring carried by a two-sided yoke.
        cyl((0, 0.527, 0), 0.214, 0.327, ivory, 1, 0.009, 24)
        for s in SIDES:
            plate((s * 0.211, 0.432, 0), (0.089, 0.539, 0.214), paint, 0.009, 0.052, 0)
            k.dial((s * 0.257, 0.484, 0.027), 0.109, 0, s, False, 7)
            k.ram((s * 0.193, 0.226, -0.143), (s * 0.254, 0.612, -0.121), 0.037, brass)
        aperture(y, 0.238, 0, 0, 10)
        mount(joint("DriveYIris", (0, 0.745, 0)))
        sleeve((0, 0, 0), 0.248, 0.276, 0.186, graphite, 1, 32, 0.004)
        for i in range(16):
            t = i * tau / 16
            arc((0, 0, 0), 0.266, 0.316, t - 0.112, t + 0.112, 0.203, trim if i % 2 else paint, 1, 4, 0.002)
            bolt(0.29 * cos(t), 0.101, 0.29 * sin(t), r=0.011)
        ring((0, 0.093, 0), 0.261, 0.008, glow, 1, 36)
        mount()
        return
    sun = tag == "sunspear"
    a.block(0.552 if sun else 0.441, 0.337, 0.303, 0, paint if sun else ivory, False)
    cyl((0, (y + 0.393) * 0.5, 0), 0.074, y - 0.536, black, 1, 0.003, 20)
    if sun:
        # Concentric solar collector, with separately rotating rays.
        a.clip(0.367, 0.19, 0.187, 0.184)
        a.scope(0.426, 0.262, 0.072, 0.411)
        a.jacket(0.822, 0, 0.191, 0.271, ivory, 7)
        for s in SIDES:
            k.ram((s * 0.137, 0.391, -0.072), (s * 0.184, 1.21, -0.103), 0.032, brass)
        cyl((0, 1.094, 0), 0.139, 0.323, paint, 1, 0.005, 20)
        for i in range(6):
            at = 1.399 + i * 0.054
            ring((0, at, 0), 0.078, 0.008, glow if i % 2 else brass, 1, 20)
        for t in (0.969, 1.281):
            sleeve((0, t, 0), 0.083, 0.186, 0.048, accent, 1, 24, 0.002)
        mount(joint("DriveYSol", (0, 1.164, 0)))
        sleeve((0, 0, 0), 0.115, 0.246, 0.108, graphite, 1, 32, 0.003)
        for r in (0.181, 0.232, 0.314):
            ring((0, 0.063, 0), r, 0.009, glow if r != 0.314 else brass, 1, 36)
        for i in range(16):
            t = i * tau / 16
            pts = [
                (r * cos(t + u), r * sin(t + u))
                for r, u in (
                    (0.217, 0),
                    (0.26, -0.068),
                    (0.43 if i % 2 else 0.369, 0.13),
                    (0.333, 0.141),
                    (0.218, 0.15),
                )
            ]
            prism((0, 0, 0), pts, 0.055, brass if i % 2 else trim, 0.003)
            bolt(0.207 * cos(t), 0.055, 0.207 * sin(t), r=0.009)
        mount()
        aperture(y, 0.113)
    else:
        radiators(0.591, 0.297, 0.151, 6)
        busbar(0.167, 0.362, 0.833, -0.086, red)
        for s in SIDES:
            k.dial((s * 0.183, 0.348, 0), 0.083, 0, s, True, 5)
        # A threaded rotating focus carriage encloses a shrinking lens train.
        mount(joint("DriveYFocus", (0, 0.951, 0)))
        for i in range(5):
            t = i * 0.128 - 0.202
            r = 0.219 - i * 0.024
            sleeve((0, t, 0), r * 0.754, r, 0.044, ivory if i % 2 else black, 1, 24, 0.002)
            ring((0, t + 0.022, 0), r * 0.884, 0.008, glow, 1, 28)
            for j in range(3):
                u = tau * j / 3 + 0.323 * i
                arc((0, t, 0), r * 0.949, r * 1.097, u - 0.163, u + 0.163, 0.077, paint, 1, 3, 0.002)
        for i in range(3):
            u = tau * i / 3
            strut((0.224 * cos(u), -0.219, 0.224 * sin(u)), (0.082 * cos(u), 0.384, 0.082 * sin(u)), 0.011, trim)
        mount()
        aperture(y, 0.114)


def prism_gun(tag, y):
    hot = tag == "molten_lance"
    a.block(0.512, 0.317, 0.293, 0, paint if hot else ivory)
    if hot:
        a.drum(0.406, -0.194, 0.139, 0.313, black)
        # Broad lance guard with liquid metal channeled into a tapered nib.
        sleeve((0, 0.756, 0), 0.154, 0.275, 0.136, black, 1, 10, 0.005)
        cyl((0, 0.71, 0), 0.164, 0.21, graphite, 1, 0.004, 12)
        for i in range(10):
            t = tau * i / 10
            arc((0, 0.749, 0), 0.214, 0.294, t + 0.072, t + 0.541, 0.16, brass, 1, 4, 0.003)
            bolt(0.254 * cos(t + 0.306), 0.831, 0.254 * sin(t + 0.306), r=0.014)
        for i in range(5):
            t = i * tau / 5
            tip = (0.029 * cos(t), y - 0.048, 0.029 * sin(t))
            root = (0.152 * cos(t), 0.772, 0.152 * sin(t))
            strut(root, tip, 0.023, glow, 7)
            k.flare(tip, (0.128 * cos(t + 0.46), 0.765, 0.128 * sin(t + 0.46)), 0.088, trim if i % 2 else paint, 5)
        k.flare((0, y, 0), (0, 0.708, 0), 0.099, glow, 6)
        busbar(0.185, 0.189, 0.821, 0.044, copper)
        for s in SIDES:
            plate((s * 0.083, 0.486, 0.184), (0.128, 0.147, 0.064), ivory, 0.006, 0.03, 2)
            k.dial((s * 0.081, 0.487, 0.214), 0.06, 2, 1, True, 3)
    else:
        # Three glass facets held apart by parallel focusing rods.
        for s in SIDES:
            plate((s * 0.16, 0.887, 0.011), (0.097, 0.659, 0.157), paint, 0.008, 0.041, 0)
            plate((s * 0.213, 0.917, 0.011), (0.016, 0.435, 0.062), glass, 0.003, 0.017, 0)
            plate((s * 0.222, 0.947, 0.011), (0.008, 0.369, 0.019), glow, 0.002, 0.005, 0)
            k.ram((s * 0.155, 0.614, -0.061), (s * 0.072, 1.31, -0.061), 0.02, trim)
        for t in (0.739, 1.218):
            sleeve((0, t, 0), 0.137, 0.191, 0.086, black, 1, 8, 0.004)
            ring((0, t + 0.046, 0), 0.169, 0.009, glow, 1, 24)
        k.flare((0, 1.327, 0), (0, 0.82, 0), 0.146, glass, 5)
        k.flare((0, 0.604, 0), (0, 0.819, 0), 0.146, paint, 5)
        for j in range(5):
            t = tau * j / 5
            strut((0.137 * cos(t), 0.818, 0.137 * sin(t)), (0, 1.359, 0), 0.008, glow)
        cyl((0, 1.303, 0), 0.081, 0.218, accent, 1, 0.004, 14)
        aperture(y, 0.096)
        a.scope(0.324, 0.245, 0.061, 0.294, False)


def plasma(tag, y):
    if tag == "flare_pistol":
        a.block(0.389, 0.259, 0.242, 0.007, ivory)
        a.clip(0.314, 0.143, 0.213, 0.134, -0.08)
        a.pipe(0, 0.455, y, 0, 0.113, 0.202)
        sleeve((0, 0.752, 0), 0.091, 0.147, 0.401, paint, 1, 12, 0.004)
        for s in SIDES:
            k.hazard((s * 0.148, 0.753, 0), 0.294, 0.066, 5, 0, s)
            bolt(s * 0.148, 0.592, 0, 0, s, 0.011)
        for i in range(3):
            sleeve((0, 0.973 + i * 0.058, 0), 0.102, 0.125, 0.035, brass if i == 1 else black, 1, 16, 0)
        ring((0, y - 0.011, 0), 0.124, 0.009, glow, 1, 24)
        plate((0, 0.325, 0.147), (0.091, 0.187, 0.061), graphite, 0.005, 0.011)
        k.dial((0, 0.421, 0.149), 0.039, 1, 1, True)
        return
    wisp = tag == "wisp_lobber"
    sun = tag == "sunflare_lobber"
    a.block(0.35, 0.311, 0.322, 0.018, paint if wisp else ivory, False)
    at = 0.781 if wisp else 0.853
    radius = 0.201 if wisp else 0.182
    globe((0, at, 0), radius, glass)
    a.drum(0.371, -0.141, 0.128, 0.284, black)
    for s in SIDES:
        x = s * (radius + 0.017)
        k.ram((s * 0.136, 0.427, 0.018), (x, at, 0.009), 0.042, brass)
        k.dial((x, at, 0), 0.074, 0, s, True, 4)
        hose([(s * 0.179, 0.293, 0.097), (s * 0.227, 0.529, 0.174), (x, at, 0.035)], 0.015, copper)
    if wisp:
        k.spring((0, 0.443, 0), (0, 0.663, 0), 0.129, 0.013, 5)
        cyl((0, 0.51, 0), 0.099, 0.287, graphite, 1, 0.003, 16)
        for s in SIDES:
            pts = [(0.533, -0.092), (0.941, -0.132), (1.079, -0.063), (0.819, -0.039), (0.564, 0.021)]
            prism((s * 0.146, 0, 0), pts, 0.067, ivory, 0.005, 0)
            strut((s * 0.141, 0.641, -0.101), (s * 0.143, 1.008, -0.086), 0.013, glow)
        k.dial((0, at + 0.185, 0), 0.094, 1, 1, True, 5, paint)
    elif sun:
        for s in SIDES:
            ring((0, at + 0.136 * s, 0), 0.141, 0.013, brass, 1, 28)
        cyl((0, 1.056, 0), 0.101, 0.173, graphite, 1, 0.002, 16)
        aperture(y, 0.127)
        radiators(0.557, 0.221, 0.182, 5)
    else:
        k.spring((0, 0.533, 0), (0, 0.724, 0), 0.113, 0.012, 5)
        cyl((0, 0.577, 0), 0.098, 0.303, graphite, 1, 0.003, 16)
        cyl((0, 1.07, 0), 0.129, 0.209, paint, 1, 0.003, 16)
        aperture(y, 0.151)
        for s in SIDES:
            k.ram((s * 0.148, 0.743, -0.119), (s * 0.111, 1.171, -0.03), 0.021, black)
    # The induction bands sit on a separate, energized drive.
    mount(joint("DriveYPlasma", (0, at, 0)))
    n = 12 if sun else (3 if wisp else 6)
    for i in range(n):
        t = tau * i / n
        r = radius + 0.009
        if sun:
            k.flare((0.267 * cos(t), 0, 0.267 * sin(t)), (0.15 * cos(t), 0, 0.15 * sin(t)), 0.039, brass, 5)
        path = [
            (r * cos(t + u * 0.486) * cos(u), r * sin(u), r * sin(t + u * 0.486) * cos(u))
            for u in [j * 0.239 for j in range(-5, 6)]
        ]
        hose(path, 0.007 if sun else 0.009, glow if i % 2 == 0 or wisp else trim, False)
    if wisp:
        ring((0, 0, 0), 0.222, 0.012, trim, 1, 32)
    mount()


def coil(tag, y):
    halo = tag == "ninefold_halo"
    tall = tag == "stormcaller_spindle"
    tempest = tag == "tempest_coil"
    a.block(0.359, 0.337, 0.302, 0, paint, False)
    for s in SIDES:
        tank(s * 0.147, 0.387, -0.071, 0.074, 0.312, black, 4)
        hose(
            [
                (s * 0.142, 0.362, 0.093),
                (s * 0.221, 0.461, 0.236),
                (s * 0.191, 0.611, 0.128),
                (s * 0.105, 0.691, 0.014),
            ],
            0.017,
            copper if s > 0 else rubber,
        )
    if halo:
        cyl((0, 0.813, 0), 0.092, 0.911, glass, 1, 0.003, 16)
        for i in range(4):
            at = 0.659 + i * 0.109
            ring((0, at, 0), 0.097, 0.009, glow, 1, 20)
        # The fork's orbit is carried by nine individual coil housings.
        for i in range(3):
            t = tau * i / 3 + pi * 0.5
            strut((0.106 * cos(t), 0.483, 0.106 * sin(t)), (0.247 * cos(t), 0.741, 0.247 * sin(t)), 0.021, brass)
        sleeve((0, 0.722, 0), 0.206, 0.274, 0.112, black, 1, 32, 0.004)
        aperture(y, 0.124)
        mount(joint("DriveYHalo", (0, 0.871, 0)))
        for i in range(9):
            u = tau * i / 9
            x, z = 0.257 * cos(u), 0.257 * sin(u)
            sleeve((x, 0, z), 0.041, 0.079, 0.189, paint, 1, 12, 0.002)
            for j in range(4):
                ring((x, j * 0.039 - 0.058, z), 0.081, 0.009, brass, 1, 14)
            ring((x, 0.097, z), 0.058, 0.009, glow, 1, 16)
            hose(
                [
                    (x, 0.097, z),
                    (x * 0.873, 0.184, z * 0.872),
                    (x * 0.623, 0.155, z * 0.668),
                    (x * 0.517, 0.278, z * 0.489),
                    (0.044 * cos(u), 0.368, 0.044 * sin(u)),
                ],
                0.005,
                light if i % 3 == 0 else glow,
                False,
            )
        mount()
        return
    r = 0.081 if tall else (0.154 if tempest else 0.123)
    count = 11 if tall else (8 if tempest else 5)
    cyl((0, 0.828, 0), r * 0.648, 0.769, glass, 1, 0.003, 18)
    for i in range(count):
        at = 0.551 + i * (0.464 / (count - 1))
        sleeve((0, at, 0), r * 0.593, r, 0.024, brass if i % 2 else accent, 1, 16, 0.002)
        ring((0, at + 0.014, 0), r * 0.934, 0.006, glow, 1, 18)
    for at in (0.534, 1.041):
        cyl((0, at, 0), r * 1.153, 0.053, black, 1, 0.003, 16)
    mount(joint("DriveYCoil", (0, 0.788, 0)))
    k.spring((0, -0.236, 0), (0, 0.243, 0), r * 1.051, 0.009 if tall else 0.013, 12 if tempest else 6, copper)
    for s in SIDES:
        strut((r * 1.079 * s, -0.238, 0), (r * 1.079 * s, 0.238, 0), 0.013, trim)
    mount()
    if tempest:
        globe((0, 1.195, 0), 0.131, glass)
        for i in range(7):
            t = tau * i / 7
            path = [
                (0.136 * cos(t) * cos(u), 1.195 + 0.136 * sin(u), 0.136 * sin(t) * cos(u))
                for u in [j * 0.314 for j in range(-4, 5)]
            ]
            hose(path, 0.008, glow if i % 2 else trim)
        ring((0, 1.195, 0), 0.151, 0.009, brass, 1, 24)
        cyl((0, y - 0.031, 0), 0.032, 0.054, light, 1, 0, 12)
    else:
        n = 3 if tall else 2
        for i in range(n):
            t = tau * i / n
            x = (0.116 if tall else 0.159) * cos(t)
            z = (0.116 if tall else 0.159) * sin(t)
            strut((x * 0.45, 0.953, z * 0.45), (x, 1.15, z), 0.025, graphite)
            k.flare((x * 0.389, y, z * 0.389), (x, 1.128, z), 0.038, trim, 6)
            hose(
                [
                    (x * 0.611, y - 0.115, z * 0.611),
                    (x * 0.252, y - 0.134, z * 0.219 + 0.029),
                    (x * 0.141, y - 0.042, z * 0.178 - 0.021),
                    (0, y, 0),
                ],
                0.006,
                glow,
                False,
            )
        cyl((0, 1.129, 0), 0.053, 0.144, accent, 1, 0.003, 12)
        aperture(1.234, 0.061, 0, 0, 4)


def ignition(tag, y, z):
    cinder = tag == "cinder_hose"
    kiln = tag == "kiln_mother"
    boiler = tag == "boilermaker"
    a.block(0.357, 0.309, 0.27, z, paint if boiler or kiln else ivory, False)
    r = 0.076 if cinder else 0.112
    a.pipe(0, 0.409, y, z, r, 0.289, black)
    if cinder:
        # Repurposed garden hose reel, exposed feed line and pilot flame.
        a.drum(0.427, -0.131, 0.144, 0.297, paint, True)
        k.spring((-0.118, 0.433, -0.125), (0.118, 0.433, -0.125), 0.161, 0.015, 6, red)
        hose(
            [(0.112, 0.438, -0.289), (0.194, 0.617, -0.242), (0.191, 0.893, -0.086), (0.063, 1.019, -0.017)],
            0.022,
            red,
        )
        for i in range(4):
            sleeve((0, 0.609 + 0.079 * i, z), 0.062, 0.103, 0.047, brass if i % 2 else graphite, 1, 14, 0.002)
        a.brake(0, y, z, 0.124, 5, 0.196, paint)
        strut((-0.113, 0.281, -0.082), (-0.085, y - 0.024, -0.081), 0.012, trim)
        k.flare((-0.056, y + 0.043, -0.071), (-0.085, y - 0.057, -0.079), 0.019, glow, 6)
        return
    if boiler:
        tank(0, 0.368, 0.069, 0.166, 0.546, brass)
        meter(0, 0.214, 0.245, 0.084, True)
        for s in SIDES:
            x = 0.177 * s
            k.ram((x, 0.289, -0.141), (x, 0.289, 0.296), 0.036, graphite)
            hose(
                [(x, 0.279, 0.264), (s * 0.226, 0.451, 0.28), (s * 0.194, 0.629, 0.142), (s * 0.13, 0.851, 0.073)],
                0.022,
                copper,
            )
        cyl((0, 0.369, 0.354), 0.079, 0.056, graphite, 2, 0.004, 16)
        ring((0, 0.369, 0.417), 0.086, 0.012, red, 2, 20)
        for i in range(3):
            t = tau * i / 3
            strut((0, 0.369, 0.395), (0.087 * cos(t), 0.369 + 0.087 * sin(t), 0.417), 0.009, red)
        for j in range(5):
            sleeve((0, 0.579 + 0.068 * j, z), 0.095, 0.154, 0.034, accent if j % 2 else brass, 1, 16, 0.002)
    else:
        for s in SIDES:
            x = 0.158 * s
            tank(x, 0.384, -0.094, 0.103 if kiln else 0.089, 0.487, ivory if kiln else red, 2 if kiln else 0)
            hose(
                [(x, 0.342, -0.331), (x, 0.574, -0.32), (x, 0.777, -0.19), (s * 0.132, 0.941, -0.064)],
                0.021,
                red if s == 1 else rubber,
            )
            k.ram((x, 0.316, 0.125), (x, 0.71, 0.11), 0.027, brass)
        if not kiln:
            busbar(0.186, 0.314, 0.882, 0.134)
            a.jacket(0.717, z, 0.169, 0.368, ivory, 8)
            k.dial((0, 0.304, 0.144), 0.069, 2, 1, True, 4)
        else:
            # Refractory tiles interlock in staggered rows. The brass jaw
            # encloses a hot spinning atomizer at the mouth.
            for i in range(3):
                for j in range(8):
                    t = tau * (j + 0.5 * (i % 2)) / 8
                    arc(
                        (0, 0.567 + i * 0.103, 0),
                        0.106,
                        0.187,
                        t + 0.033,
                        t + 0.74,
                        0.099,
                        paint if (i + j) % 3 else graphite,
                        1,
                        3,
                        0.004,
                    )
            for s in SIDES:
                shell = [
                    (0.624, 0.071),
                    (0.813, 0.229),
                    (0.977, 0.196),
                    (1.057, 0.127),
                    (1.238, 0.12),
                    (1.186, 0.051),
                    (0.997, 0.036),
                    (0.821, -0.119),
                    (0.682, -0.113),
                ]
                prism((s * 0.133, 0, 0), shell, 0.08, brass, 0.005, 0)
                k.dial((s * 0.17, 0.902, 0.115), 0.062, 0, s, True, 5)
                k.flare((s * 0.193, 0.611, 0.354), (s * 0.137, 0.841, 0.164), 0.067, trim, 5)
                k.flare((s * 0.136, 1.164, -0.084), (s * 0.135, 1.149, 0.086), 0.043, ceramic, 5)
                k.flare((s * 0.173, 1.076, 0.011), (s * 0.162, 1.103, -0.132), 0.035, brass, 5)
                k.ram((s * 0.121, 0.679, -0.101), (s * 0.173, 1.204, -0.141), 0.044, paint)
                for i in range(3):
                    k.flare(
                        (s * 0.212, 0.943 - i * 0.091, -0.182), (s * 0.154, 0.966 - i * 0.091, -0.044), 0.042, trim
                    )
    # Stator remains fixed, slotted rotary nozzle cycles on the shot.
    mount(joint("DriveYNozzle", (0, y - 0.122, z)))
    for t in (-0.083, 0.082):
        sleeve((0, t, 0), 0.106, 0.151, 0.041, graphite if t < 0 else trim, 1, 24, 0.002)
    for i in range(8):
        u = tau * i / 8
        arc((0, 0, 0), 0.116, 0.146, u - 0.182, u + 0.182, 0.151, brass if boiler else black, 1, 3, 0.002)
        strut(
            (0.121 * cos(u + 0.348), -0.089, 0.121 * sin(u + 0.348)),
            (0.121 * cos(u + 0.348), 0.079, 0.121 * sin(u + 0.348)),
            0.009,
            glow,
        )
    ring((0, 0.109, 0), 0.106, 0.009, glow, 1, 24)
    mount()
