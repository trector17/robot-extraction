"""Manufacturing details shared by the catalog. +Y faces forward and Z is up."""

from math import cos, sin, tau

import workshop as w
from mathutils import Vector

# The builder can repaint the three enamel finishes independently. The tier
# is conveyed by the construction, the metal accents and the energy source.
# primary, secondary, trim, glass/lens, radiance, metallic edge
PALETTES = (
    ("785743", "BD6B32", "403B38", "654127", "FFD377", "AB8371"),
    ("D0C6AB", "E78929", "424D56", "14384C", "38E2FF", "BCCAD8"),
    ("D3DADF", "277C9B", "304051", "143852", "4ADAFF", "D5E5EE"),
    ("456B9B", "DDE4E2", "242F45", "142E63", "49BCFF", "C0E1FA"),
    ("382F55", "8B5CC9", "241F35", "301759", "CD69FF", "DBC9FF"),
    ("322F35", "DC8F28", "483432", "592513", "FF9B1D", "FFC75E"),
    ("291F2C", "A02D43", "361B2C", "681827", "FF254B", "E09C79"),
)
# Unit markings for the service branches, kept underneath the tier trim.
UNITS = {
    "hydraulic": "EE8E27",
    "optics": "2C989F",
    "thermal": "C44321",
    "slagborn": "C35332",
    "signal": "18938C",
    "tesla": "437DCB",
    "scavenger": "DF9533",
    "ion": "258FBA",
}
COLORS = {
    "brawler_hull": ("CECAC0", "E87B1C"),
    "walker_legs": ("CECAC0", "E87B1C"),
    "ore_drum": ("AD5D34", "D8B262"),
    "skimmer_skirt": ("BDDEE0", "328393"),
    "turtle_dome": ("6B8A78", "C9C3A2"),
    "kiln_hull": ("E2D4B8", "B14B2C"),
    "junk_frame": ("836348", "AC6A3E"),
    "conductor_frame": ("253F57", "CB864F"),
    "slag_bulwark": ("434852", "D65D32"),
    "slag_walkers": ("595A5D", "DF6829"),
    "smelter_treads": ("554A46", "B64F24"),
    "razorrim_wheels": ("4A3B47", "D05654"),
    "nightglass_hull": ("211E3A", "494775"),
    "thornback": ("413833", "C56527"),
    "phantom_skids": ("353A47", "CA993A"),
    "aurora_glide": ("23323B", "A42B43"),
    "comp_shell_tinker": ("DBD2B7", "EF8E19"),
    "comp_shell_hound": ("545F70", "D3DADE"),
}
ORIGINAL = w.STOCK.copy()
COPIES = []


def begin(p):
    """Set this part's named material slots before creating any geometry."""
    COPIES.clear()
    w.STOCK.update(ORIGINAL)
    tier = p["tier"]
    base, alt, dark, lens, energy, edge = PALETTES[tier]
    if tier in (1, 2, 3):
        alt = UNITS.get(p.get("family"), alt)
    base, alt = COLORS.get(p["id"], (base, alt))
    if p.get("dmg_type") == "energy" and tier < 4:
        energy = "52E5FF"
    if (p.get("family") in {"thermal", "slagborn"} or p.get("model") == "flamer") and tier < 4:
        energy = "FF6B20"
    if p["slot"] == "chip":
        base = ("754B33", "285343", "21454C", "1F4056", "302950", "373440", "471D35")[tier]
    if p["slot"] == "core":
        # Keep each power source's existing energy colour even across refits.
        if p.get("color"):
            energy = "".join(f"{int(255*v+.5):02X}" for v in p["color"])
        energy = {
            "rattle_battery": "9EF64D",
            "bellows_core": "82E1FF",
            "ouroboros_core": "59FF9A",
            "signal_heart": "74FFE0",
            "thunder_dynamo": "BA7FFF",
            "tin_can_reactor": "FFB14D",
            "eclipse_engine": "FF5027",
            "abyss_reactor": "FF7332",
        }.get(p["id"], energy)
    if p["id"] == "aurora_glide":
        energy = "62FFC2"
    for key, rgb in [
        (w.ivory, base),
        (w.paint, alt),
        (w.black, dark),
        (w.glass, lens),
        (w.glow, energy),
        (w.trim, edge),
    ]:
        label, _, metal, rough, emission = ORIGINAL[key]
        if p["slot"] == "head" and key == w.glow:
            emission = 1.14
        if key in (w.ivory, w.paint, w.black):
            rough = (0.71, 0.46, 0.40, 0.34, 0.32, 0.29, 0.31)[tier]
        w.STOCK[key] = (label, rgb, metal, rough, emission)


def replicate(src, source_suffix, new_suffix, position, rotation=0):
    """Place a second copy after joining, sharing its expensive meshes."""
    COPIES.append((src, source_suffix, new_suffix, position, rotation))


def link_instances():
    def link(src, parent, old, new):
        node = src.copy()
        w.scene.collection.objects.link(node)
        node.name = src.name.removesuffix(old) + new
        node.parent = parent
        for child in src.children:
            link(child, node, old, new)
        return node

    for src, old, new, pos, angle in COPIES:
        node = link(src, src.parent, old, new)
        node.location = pos
        if isinstance(angle, tuple):
            node.rotation_euler = angle
        else:
            node.rotation_euler.z = angle


def offset(point, axis, d):
    v = list(point)
    v[axis] += d
    return v


def radial(pos, axis, angle, radius, d=0):
    return Vector(pos) + Vector(w.principal(radius * cos(angle), radius * sin(angle), d, axis))


def dial(pos, r, axis=1, side=1, emitting=False, fasteners=0, cover=None):
    """Shoulder bearing or optical aperture. pos is the back seating surface."""
    coat = w.paint if cover is None else cover
    for radius, depth, at, mat in [
        (1, 0.16, 0.05, w.rubber),
        (0.9, 0.15, 0.16, w.accent),
        (0.73, 0.105, 0.23, coat),
        (0.51, 0.045, 0.292, w.glass if emitting else w.graphite),
    ]:
        w.cyl(offset(pos, axis, at * r * side), radius * r, depth * r, mat, axis, min(0.002, r * 0.02), 20)
    w.ring(offset(pos, axis, 0.316 * r * side), 0.615 * r, 0.046 * r, w.glow if emitting else w.trim, axis, 24)
    if emitting:
        w.cyl(offset(pos, axis, 0.322 * r * side), 0.333 * r, 0.04 * r, w.glow, axis, 0, 24)
        w.cyl(offset(pos, axis, 0.356 * r * side), 0.203 * r, 0.04 * r, w.light, axis, 0, 16)
    else:
        w.cyl(offset(pos, axis, 0.331 * r * side), 0.30 * r, 0.075 * r, w.trim, axis, 0.001, 8)
        w.cyl(offset(pos, axis, 0.375 * r * side), 0.148 * r, 0.026 * r, w.rubber, axis, 0, 6)
    for i in range(fasteners):
        p = radial(pos, axis, tau * i / fasteners, 0.807 * r, 0.245 * r * side)
        w.bolt(*p, axis, side, 0.068 * r)


def vent(pos, width, height, count=5, axis=1, side=1, trim=w.accent, hot=False):
    """Recess with horizontal pressed slats. Faces all six cardinal directions."""

    def slab(d, depth, m, width, height, cut, z=0):
        centre = offset(offset(pos, axis, d * side), w.planes[axis][1], z)
        w.plate(centre, w.principal(width, height, depth, axis), m, min(0.003, depth * 0.2), cut, axis)

    t = min(width, height)
    slab(0.001, 0.018, w.graphite, width, height, t * 0.16)
    slab(0.011, 0.009, w.rubber, width - 0.015, height - 0.015, t * 0.10)
    for i in range(count):
        at = ((i + 0.5) / count - 0.5) * height * 0.85
        slab(0.019, 0.013, w.glow if hot and i % 3 == 0 else trim, width * 0.84, 0.38 * height / count, 0.003, at)


def ram(a, b, r, outer=w.graphite, end=w.trim):
    """Piston with a wiper seal, steel rod and two pressed collars."""
    a, b = Vector(a), Vector(b)
    w.strut(a, b, r * 0.61, end, 14)
    w.strut(a, a.lerp(b, 0.58), r, outer, 14)
    for t, m in [(0.06, w.accent), (0.45, w.rubber), (0.55, w.trim), (0.88, outer)]:
        w.strut(a.lerp(b, t), a.lerp(b, t + 0.06), r * (1.09 if t < 0.6 else 0.84), m, 14)


def spring(a, b, r, wire, turns=6, mat=w.copper):
    a, b = Vector(a), Vector(b)
    orient = (b - a).to_track_quat("Z", "Y")
    n = turns * 12
    w.hose(
        [
            a.lerp(b, i / n) + orient @ Vector((r * cos(tau * i / 12), r * sin(tau * i / 12), 0))
            for i in range(n + 1)
        ],
        wire,
        mat,
        False,
    )


def hazard(pos, length, height, n=4, axis=1, side=1):
    """Individual diagonal enamel chevrons, seated against a dark backing."""
    w.plate(pos, w.principal(length, height, 0.007, axis), w.rubber, 0.001, 0.005, axis)
    cell = length / (n + 0.5)
    for i in range(n):
        x = (i - (n - 1) * 0.5) * cell
        c = Vector(pos) + Vector(w.principal(x, 0, 0.004 * side, axis))
        w.prism(
            c,
            [
                (-cell * 0.48, -height * 0.408),
                (-cell * 0.03, -height * 0.408),
                (cell * 0.48, height * 0.408),
                (cell * 0.03, height * 0.408),
            ],
            0.002,
            w.yellow,
            0,
            axis,
        )


def marker(pos, code, width, axis=1, side=1, lit=False):
    height = width * 0.27
    face = {0: ("other", "side"), 1: ("rear", "front"), 2: ("top", "top")}[axis][int(side > 0)]
    w.plate(pos, w.principal(width, height, 0.009, axis), w.graphite, 0.002, height * 0.13, axis)
    w.stencil(
        code,
        offset(pos, axis, side * 0.005),
        min(height * 1.04, width / (len(code) * 0.46)),
        w.glow if lit else w.ceramic,
        face,
    )


def flare(tip, base, r, m=w.trim, sides=5):
    a = Vector(tip)
    b = Vector(base)
    axis = (a - b).to_track_quat("Z", "Y")
    vertices = [b + axis @ Vector((r * cos(tau * k / sides), r * sin(tau * k / sides), 0)) for k in range(sides)]
    vertices.append(a)
    faces = [list(range(sides))] + [(k, (k + 1) % sides, sides) for k in range(sides)]
    w.obj(vertices, faces, (0, 0, 0), m, 0, "Point")


def fan(pos, r, axis=1, side=1, blades=7):
    """A separate impeller joint. Build a shroud around it on its parent."""
    node = w.joint("Rotor" + ("X", "Y", "Z")[axis], pos, w.pivot)
    w.mount(node)
    w.cyl((0, 0, 0), r * 0.32, 0.035, w.graphite, axis, 0.002, 16)
    w.cyl(w.principal(0, 0, 0.021 * side, axis), r * 0.16, 0.012, w.trim, axis, 0, 8)
    for i in range(blades):
        a = i * tau / blades
        coords = [
            (r * d * cos(a + phi), r * d * sin(a + phi))
            for d, phi in [(0.23, 0), (0.9, 0.12), (0.94, 0.44), (0.7, 0.49), (0.23, 0.3)]
        ]
        w.prism((0, 0, 0), coords, 0.015, w.accent if i else w.brass, 0.002, axis)
    w.mount(node.parent)
    return node


def fins(pos, width, h, sweep, depth, n, axis=1, side=1, mat=w.trim):
    """Stacked tapered vanes along the first in-plane direction."""
    u = width / n
    for k in range(n):
        x = (k - (n - 1) * 0.5) * u
        p = Vector(pos) + Vector(w.principal(x, 0, 0, axis))
        lift = 1 - 0.18 * abs(x / max(width, 0.01))
        w.prism(
            p,
            [(-u * 0.36, 0), (u * 0.36, 0), (sweep + u * 0.18, h * lift * 0.81), (sweep - u * 0.12, h * lift)],
            depth,
            mat,
            0.003,
            axis,
        )
