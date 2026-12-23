"""Free-standing Pilot Bay battery service post and insulated current test point."""

import argparse
import sys
from math import cos, pi, sin
from pathlib import Path

import bpy
import numpy as np
from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, str(Path(__file__).parent))
from grid_mesh import Mesh, V, X, Y, Z, dye, rgb, turn
from grid_motion import TEST_LOOP

ROOT = Path(__file__).resolve().parents[3]
# Relative to the mechanic's stationary service stance.
POST = V((-1.22, -0.055, 0))
TEST = TEST_LOOP - POST
TEAL, DARK, EDGE, GOLD, CABLE, RED, BLACK, BRASS, IVORY, GLOW, LABEL, SCOPE = range(12)
SWATCHES = (
    # name, base, roughness, metallic
    ("Enamel", "21616a", 0.47, 0.35),
    ("Frame", "27393f", 0.47, 0.68),
    ("Steel", "9eaca9", 0.39, 0.84),
    ("Ochre", "ec9c27", 0.46, 0.24),
    ("Insulation", "cd4a20", 0.68, 0.07),
    ("Isolator", "be3421", 0.43, 0.14),
    ("Nitrile", "131b1f", 0.74, 0.04),
    ("Brass", "c5904b", 0.36, 0.78),
    ("Porcelain", "e8e3cb", 0.46, 0.08),
    ("Indicator", "6fe7d3", 0.26, 0.06),
    ("Markings", "193133", 0.6, 0.08),
    ("Monitor", "145057", 0.25, 0.08),
)


def labels(screen):
    """Two packed atlases. Coordinates measured downwards from top left."""
    pale, gold, mint, night = "#f9eccd", "#ffad39", "#6af7d6", "#182f34"
    im = Image.new("RGB", (1024, 1024), night)
    draw = ImageDraw.Draw(im)

    def line(x, y, text, px, color=pale, bold=False):
        file = "BarlowCondensed-Black.ttf" if bold else "BarlowCondensed-SemiBold.ttf"
        font = ImageFont.truetype(str(ROOT / "art/barlow" / file), px)
        draw.text((x, y), text, fill=color, font=font, anchor="lm")

    if screen:
        draw.rectangle((0, 0, 1024, 1024), fill="#05222e")
        line(38, 67, "CELL BANK  /  04", 71, mint)
        line(704, 67, "ONLINE", 71, mint, True)
        draw.line((34, 129, 988, 129), fill="#418488", width=4)
        line(40, 232, "48.2", 202, pale, True)
        line(447, 271, "V", 94, gold, True)
        for i in range(8):
            draw.rounded_rectangle(
                (579 + i * 51, 177, 621 + i * 51, 302), radius=5, fill=mint if i < 6 else "#205362"
            )
        for x in range(46, 975, 48):
            draw.line((x, 369, x, 760), "#1c5363", 2)
        for y in range(371, 762, 48):
            draw.line((46, y, 976, y), "#1c5363", 2)
        for i, color in enumerate((gold, mint)):
            coords = []
            for u in range(927):
                phase = 2 * pi * u / 313
                coords.extend([u + 46, 560 + 121 * sin(phase + i * 1.8) + 14 * sin(phase * 3.0)])
            draw.line(coords, color, 7)
        line(39, 869, "LOAD   12.4 A", 74, pale)
        line(616, 869, "TEMP   32 C", 74, mint)
        draw.line((41, 943, 981, 943), "#418488", 5)
        for i in range(33):
            draw.line((42 + i * 29, 957, 42 + i * 29, 987 if i % 4 == 0 else 974), pale, 4)
        return im

    draw.rectangle((0, 0, 191, 178), fill=gold)
    line(25, 78, "04", 154, night, True)
    line(224, 80, "CHARGE POST", 123, pale, True)
    for x in (873, 937):
        draw.polygon([(x - 41, 140), (x + 9, 36), (x + 45, 36), (x - 5, 140)], gold)
    draw.rectangle((0, 193, 1023, 337), fill=gold)
    line(30, 258, "CURRENT TEST", 116, night, True)
    draw.polygon([(883, 246), (935, 246), (935, 216), (991, 266), (935, 311), (935, 280), (883, 280)], night)
    line(21, 422, "OUTPUT   |   48 V", 93)
    line(650, 423, "ISOLATE", 87, gold)
    draw.rectangle((0, 506, 1023, 648), fill=pale)
    line(18, 567, "SERVICE LOCK", 97, night, True)
    for i in range(49):
        x = 628 + i * 7
        draw.line((x, 531, x, 615), night, 1 + (i * 37) % 5)
    draw.rectangle((0, 664, 1023, 784), fill=gold)
    for x in range(-128, 1024, 128):
        draw.polygon([(x, 783), (x + 86, 664), (x + 150, 664), (x + 64, 783)], night)
    draw.rectangle((0, 804, 1023, 1023), fill="#e8dfbf")
    draw.polygon([(24, 992), (128, 824), (232, 992)], night)
    draw.polygon([(141, 847), (95, 926), (130, 926), (111, 976), (172, 902), (134, 902)], gold)
    line(264, 847, "HIGH CURRENT", 90, night, True)
    line(268, 953, "DISCONNECT BEFORE SERVICE", 62, night)
    return im


def paint(color, index):
    """Tileable, mottled powder coat with a scattering of chipped edges."""
    rng = np.random.default_rng(800 + index)
    size = 512
    y, x = np.mgrid[0:size, 0:size]
    cloudy = np.zeros((size, size))
    for i in range(14):
        angle = (rng.integers(-24, 24) * x + rng.integers(1, 23) * y) * pi / 256
        cloudy += np.sin(angle + rng.uniform(0, 6)) * 0.024
    grain = rng.normal(0, 0.054, (size, size))
    data = (1 + cloudy + grain)[:, :, None] * (np.array(rgb(color)) ** (1 / 2.2))
    for _ in range(420):
        x0, y0 = rng.integers(0, size, 2)
        t = np.arange(rng.integers(2, 29))
        t = t[rng.random(len(t)) > 0.19]
        a = rng.uniform(0, 2 * pi)
        u, v = (x0 + t * cos(a)).astype(int) % size, (y0 + t * sin(a)).astype(int) % size
        tint = rng.choice([0.14, 0.65])
        data[v, u] = data[v, u] * 0.55 + 0.45 * tint
    return Image.fromarray(np.uint8(255 * np.clip(data, 0, 1)))


def materials():
    result = []
    for i, (name, color, rough, metal) in enumerate(SWATCHES):
        m = bpy.data.materials.new("Post04_" + name)
        m.use_nodes = True
        m.diffuse_color = (*rgb(color), 1)
        tree = m.node_tree
        inputs = tree.nodes["Principled BSDF"].inputs
        inputs["Base Color"].default_value = m.diffuse_color
        inputs["Roughness"].default_value = rough
        inputs["Metallic"].default_value = metal
        if i == GLOW:
            inputs["Emission Color"].default_value = m.diffuse_color
            inputs["Emission Strength"].default_value = 1.9
        if i in (TEAL, DARK, EDGE, GOLD, LABEL, SCOPE):
            im = labels(i == SCOPE) if i in (LABEL, SCOPE) else paint(color, i)
            image = bpy.data.images.new(m.name, width=im.width, height=im.height, alpha=False)
            pixels = np.asarray(im.convert("RGBA"), np.float32)[::-1] / 255
            image.pixels.foreach_set(pixels.ravel())
            image.update()
            image.pack()
            node = tree.nodes.new("ShaderNodeTexImage")
            node.image = image
            node.location = (-470, 250)
            tree.links.new(node.outputs[0], inputs["Base Color"])
            if i == SCOPE:
                tree.links.new(node.outputs[0], inputs["Emission Color"])
                inputs["Emission Strength"].default_value = 1.55
        result.append(m)
    return result


def sign(m, center, w, h, section, material=LABEL, right=X):
    if m.lod:
        return
    x, y, r, b = section
    u0, u1, v0, v1 = x / 1024, r / 1024, 1 - b / 1024, 1 - y / 1024
    rect = [
        m.v(V(center) + 0.5 * w * s * right + 0.5 * h * t * Z) for s, t in ((-1, -1), (1, -1), (1, 1), (-1, 1))
    ]
    m.face(rect, material, uv=[(u0, v0), (u1, v0), (u1, v1), (u0, v1)])


def bolt(m, p, r=0.011, axis=Y):
    if not m.lod:
        m.disk(p, axis, 1.25 * r, 0.005, BLACK, 10)
        m.disk(p, axis, r, 0.015, EDGE, 6)


def cabinet(m):
    # Rolled base plate and isolated enclosure. Four external anchor bolts.
    m.box((0, 0, 0.044), (1.07, 0.69, 0.088), DARK, 0.025)
    m.box((0, 0, 0.106), (0.945, 0.562, 0.066), EDGE, 0.015)
    m.box((0, 0, 0.173), (0.85, 0.509, 0.106), BLACK, 0.008)
    m.box((0, 0, 1.051), (0.87, 0.466, 1.75), TEAL, 0.049)
    m.box((0, -0.241, 1.064), (0.747, 0.036, 1.657), DARK, 0.014)
    m.box((0, -0.260, 0.693), (0.708, 0.036, 0.829), TEAL, 0.014)
    m.box((0, -0.261, 1.443), (0.708, 0.036, 0.62), TEAL, 0.014)
    # Raised rolled top canopy, cooling fins and a hidden underlight.
    m.box((0, -0.041, 1.955), (0.995, 0.656, 0.148), DARK, 0.027)
    m.box((0, -0.027, 2.032), (1.01, 0.673, 0.049), GOLD, 0.018)
    m.box((0, -0.318, 1.878), (0.737, 0.034, 0.026), GLOW, 0.011)
    m.box((0, -0.292, 1.814), (0.739, 0.064, 0.121), BLACK, 0.008)
    sign(m, (0, -0.326, 1.814), 0.722, 0.115, (2, 2, 1022, 175))
    sign(m, (0, -0.288, 0.238), 0.715, 0.053, (1, 667, 1022, 780))
    if m.lod:
        m.box((-0.288, -0.327, 1.814), (0.132, 0.014, 0.107), GOLD)
        m.box((0, -0.327, 1.814), (0.376, 0.014, 0.039), IVORY)
    for side in (-1, 1):
        for pole in (-1, 1):
            bolt(m, (side * 0.483, pole * 0.259, 0.098), 0.023, Z)
        m.box((side * 0.391, -0.233, 1.024), (0.056, 0.113, 1.681), GOLD, 0.011)
        m.box((side * 0.39, -0.242, 0.29), (0.084, 0.117, 0.136), EDGE, 0.017)
        for v in (0.33, 1.104, 1.704, 1.948):
            bolt(m, (side * 0.391, -0.294, v), 0.012)
        if m.lod < 2:
            for s in (0.37, 0.936, 1.206, 1.636):
                m.disk((side * 0.344, -0.29, s), Z, 0.021, 0.12, EDGE, 10)
                m.disk((side * 0.344, -0.29, s), Z, 0.024, 0.04, DARK, 10)
            m.box((side * 0.437, +0.013, 0.563), (0.022, 0.314, 0.482), DARK, 0.009)
            for n in range(7):
                m.box((side * 0.451, +0.013, 0.401 + 0.051 * n), (0.021, 0.282, 0.021), TEAL, 0.006)
            m.box((side * 0.443, +0.013, 1.625), (0.025, 0.34, 0.248), DARK, 0.009)
            sign(m, (side * 0.458, 0.013, 1.668), 0.304, 0.071, (2, 806, 1022, 1022), right=side * Y)
            for i in range(3):
                m.box((side * 0.459, -0.093 + 0.102 * i, 1.558), (0.019, 0.068, 0.021), GLOW)
    # Louvered rear service access and carrying hoop.
    m.box((0, 0.238, 1.058), (0.73, 0.036, 1.456), DARK, 0.013)
    if m.lod < 2:
        for i in range(8):
            m.box((0, 0.271, 0.607 + 0.102 * i), (0.595, 0.052, 0.045), TEAL, 0.008, turn(x=-18))
        m.tube(
            [
                (-0.226, 0.22, 1.641),
                (-0.226, 0.325, 1.642),
                (-0.182, 0.352, 1.681),
                (0.182, 0.352, 1.681),
                (0.226, 0.325, 1.642),
                (0.226, 0.22, 1.641),
            ],
            0.024,
            EDGE,
        )


def controls(m):
    # Scope and its physical key bank.
    m.box((-0.101, -0.287, 1.509), (0.43, 0.066, 0.393), DARK, 0.014)
    m.box((-0.101, -0.318, 1.51), (0.389, 0.031, 0.352), BLACK, 0.011)
    sign(m, (-0.101, -0.335, 1.51), 0.365, 0.33, (2, 2, 1022, 1022), SCOPE)
    if m.lod:
        m.box((-0.101, -0.335, 1.51), (0.347, 0.013, 0.293), TEAL)
        for i in range(3 if m.lod == 1 else 1):
            m.box((-0.16 + i * 0.037, -0.344, 1.593 - i * 0.071), (0.19, 0.012, 0.022), GLOW)
    # Column of breakers, recessed screws and a guarded mushroom stop.
    m.box((0.220, -0.283, 1.512), (0.19, 0.067, 0.39), DARK, 0.012)
    if m.lod < 2:
        for i in range(3):
            x = 0.164 + i * 0.056
            m.box((x, -0.321, 1.609), (0.049, 0.034, 0.142), IVORY, 0.005)
            m.box((x, -0.343, 1.603), (0.036, 0.023, 0.082), BLACK, 0.003)
            m.box((x, -0.367, 1.619), (0.034, 0.033, 0.039), TEAL, 0.005, turn(x=15))
            bolt(m, (x, -0.341, 1.665), 0.006)
        for i in range(6):
            x = -0.264 + 0.061 * i
            m.box((x, -0.298, 1.247), (0.047, 0.046, 0.042), BLACK, 0.006)
            m.box((x, -0.325, 1.247), (0.036, 0.013, 0.02), GLOW if i < 4 else IVORY, 0.002)
    for y, r, d, mat in ((-0.326, 0.076, 0.025, GOLD), (-0.354, 0.044, 0.036, BLACK), (-0.38, 0.054, 0.035, RED)):
        m.disk((0.22, y, 1.42), Y, r, d, mat, 20)
    sign(m, (0.214, -0.283, 1.242), 0.211, 0.046, (646, 355, 1023, 482))
    sign(m, (0.009, -0.284, 1.176), 0.426, 0.057, (3, 195, 1021, 332))
    # Interlock, high-current terminals and front grille.
    m.box((0, -0.286, 0.923), (0.636, 0.035, 0.303), DARK, 0.009)
    for x in (-0.178, 0.178):
        for y, r, depth, material in (
            (-0.317, 0.118, 0.035, BLACK),
            (-0.337, 0.099, 0.02, EDGE),
            (-0.365, 0.085, 0.044, GOLD if x < 0 else TEAL),
        ):
            m.disk((x, y, 0.934), Y, r, depth, material, 24)
        if m.lod < 2:
            for i in range(6):
                a = 2 * pi * i / 6
                bolt(m, (x + 0.109 * cos(a), -0.339, 0.934 + 0.109 * sin(a)), 0.008)
    m.box((0.178, -0.413, 0.934), (0.047, 0.066, 0.191), BLACK, 0.013, turn(y=37))
    m.box((0.178, -0.45, 0.934), (0.024, 0.009, 0.111), IVORY, 0.002, turn(y=37))
    sign(m, (-0.163, -0.283, 0.738), 0.243, 0.050, (3, 354, 615, 493))
    m.box((0, -0.286, 0.493), (0.643, 0.039, 0.408), DARK, 0.01)
    for i in range(5 if m.lod == 2 else 9):
        m.box(
            (-0.087, -0.311, 0.36 + i * (0.069 if m.lod == 2 else 0.035)),
            (0.411, 0.038, 0.018),
            TEAL,
            0.005,
            turn(x=15),
        )
    sign(m, (0.217, -0.308, 0.639), 0.18, 0.036, (2, 508, 1022, 646))
    m.box((0.192, -0.331, 0.506), (0.071, 0.057, 0.112), EDGE, 0.007)
    m.box((0.192, -0.383, 0.463), (0.088, 0.046, 0.097), GOLD, 0.009)
    if m.lod < 2:
        m.tube(
            [
                (0.162, -0.38, 0.498),
                (0.162, -0.38, 0.541),
                (0.172, -0.38, 0.56),
                (0.207, -0.38, 0.56),
                (0.222, -0.38, 0.541),
                (0.222, -0.38, 0.498),
            ],
            0.008,
            EDGE,
        )
        m.disk((0.192, -0.41, 0.46), Y, 0.016, 0.011, BLACK)


def service_loop(m):
    # A U-shaped test loop on two porcelain stand-offs. The straight centre
    # section passes between the two jaws of the technician's meter.
    x, y, z = TEST
    m.box((0.452, y + 0.081, z), (0.067, 0.423, 0.155), DARK, 0.014)
    for side in (-1, 1):
        p = V((0.508, y + side * 0.134, z))
        m.disk(p, X, 0.048, 0.102, IVORY)
        m.disk(p + X * 0.062, X, 0.031, 0.029, BRASS)
        if m.lod == 0:
            for n in range(4):
                m.disk(p + X * (0.017 * n - 0.013), X, 0.055, 0.008, IVORY)
        m.disk((x, y + side * 0.081, z), Y, 0.019, 0.012, BLACK)
    path = [
        (0.572, y - 0.134, z),
        (x - 0.031, y - 0.134, z),
        (x - 0.009, y - 0.125, z),
        (x, y - 0.104, z),
        (x, y + 0.104, z),
        (x - 0.009, y + 0.125, z),
        (x - 0.031, y + 0.134, z),
        (0.572, y + 0.134, z),
    ]
    m.tube(path, 0.014, CABLE, 12, ref=Z)


def leads(m):
    # Coiled cable on a side spool, with a docked charge handle above it.
    for x, r, length, mat in (
        (-0.473, 0.138, 0.145, BLACK),
        (-0.57, 0.182, 0.04, EDGE),
        (-0.593, 0.108, 0.026, TEAL),
    ):
        m.disk((x, 0, 1.246), X, r, length, mat, 24)
    m.box((-0.509, 0, 1.676), (0.155, 0.173, 0.181), DARK, 0.012)
    m.tube(
        [(-0.552, 0, 1.673), (-0.615, 0, 1.673), (-0.688, 0, 1.661), (-0.739, 0, 1.616), (-0.757, 0, 1.526)],
        [0.068, 0.065, 0.05, 0.047, 0.037],
        GOLD,
        14,
    )
    m.tube([(-0.613, 0, 1.65), (-0.642, 0, 1.536), (-0.72, 0, 1.512), (-0.761, 0, 1.541)], 0.023, BLACK)
    m.disk((-0.757, 0, 1.508), Z, 0.042, 0.065, BLACK)
    turns = (3, 2, 1)[m.lod]
    for i in range(turns):
        x = -0.487 - i * 0.036
        path = []
        count = (12, 7, 5)[m.lod]
        for a in range(count + 1):
            t = pi * a / count
            path.append((x, 0.165 * cos(t), 1.257 + 0.165 * sin(t)))
        for a in range(count + 1):
            t = pi * a / count
            path.append((x - 0.047 - i * 0.013, -0.191 * cos(t), 0.526 + i * 0.089 - 0.191 * sin(t)))
        m.tube(path + [path[0]], 0.021, BLACK, 9)
    m.tube(
        [
            (-0.757, 0, 1.52),
            (-0.767, -0.006, 1.304),
            (-0.758, -0.052, 0.628),
            (-0.735, -0.08, 0.451),
            (-0.684, -0.102, 0.407),
            (-0.613, -0.173, 0.503),
            (-0.554, -0.171, 1.243),
        ],
        0.021,
        BLACK,
        10,
    )
    # Thick orange bank lead, strain reliefs and visible lay in the bend.
    m.disk((-0.178, -0.405, 0.934), Y, 0.068, 0.075, BLACK, 20)
    m.disk((-0.178, -0.443, 0.934), Y, 0.058, 0.04, EDGE, 16)
    m.tube(
        [(-0.178, -0.444, 0.934), (-0.178, -0.499, 0.932), (-0.178, -0.532, 0.895), (-0.177, -0.553, 0.83)],
        [0.057, 0.058, 0.051, 0.042],
        BLACK,
        14,
    )
    m.tube(
        [
            (-0.177, -0.553, 0.853),
            (-0.177, -0.558, 0.744),
            (-0.199, -0.558, 0.519),
            (-0.229, -0.547, 0.345),
            (-0.268, -0.53, 0.267),
            (-0.338, -0.508, 0.223),
            (-0.435, -0.456, 0.223),
            (-0.499, -0.374, 0.271),
            (-0.535, -0.269, 0.435),
            (-0.54, -0.185, 0.72),
            (-0.54, -0.178, 1.24),
        ],
        0.029,
        CABLE,
        14,
    )
    if not m.lod:
        for i in range(6):
            m.disk((-0.177, -0.556, 0.831 - 0.014 * i), Z, 0.039 - 0.001 * i, 0.009, BLACK, 12)
            m.disk((-0.757, -0.005, 1.48 - 0.013 * i), Z, 0.036 - 0.001 * i, 0.008, EDGE, 10)
        m.disk((-0.537, -0.186, 0.721), Z, 0.039, 0.069, GOLD, 14)
        m.box((-0.487, -0.174, 0.719), (0.079, 0.036, 0.037), EDGE)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--output", type=Path, required=True)
    output = ap.parse_args(sys.argv[sys.argv.index("--") + 1 :]).output.resolve()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    mats = materials()
    paint_dye = dye("Post04_Painted", 0.5, 0.25)
    steel_dye = dye("Post04_Hardware", 0.38, 0.74)
    colors = [m.diffuse_color[:] for m in mats]
    for lod, title in enumerate(("ASSET", "LOD1", "LOD2")):
        collection = bpy.data.collections.new(title)
        scene.collection.children.link(collection)
        m = Mesh(lod)
        cabinet(m)
        controls(m)
        service_loop(m)
        leads(m)
        slots = [
            1 if slot == GLOW else 2 if lod == 1 and slot in (DARK, EDGE, BRASS) else 0
            for slot in range(len(mats))
        ]
        chosen = [paint_dye, mats[GLOW], steel_dye] if lod == 1 else [paint_dye, mats[GLOW]]
        m.finish(
            "ChargePost_" + title,
            collection,
            mats if not lod else chosen,
            palette=colors,
            slots=slots if lod else None,
        )
        collection.hide_viewport = collection.hide_render = bool(lod)
    bpy.context.view_layer.update()
    output.parent.mkdir(parents=True, exist_ok=True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(output), compress=True)


if __name__ == "__main__":
    main()
