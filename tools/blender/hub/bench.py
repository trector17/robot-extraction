"""Scrapline bench 07. Blender 4.3+, NumPy and Pillow. One unit is a metre."""

import argparse
import sys
import tempfile
from collections import defaultdict
from itertools import pairwise
from math import cos, pi, sin
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix
from mathutils import Vector as V
from PIL import Image, ImageDraw, ImageFont

X, Y, Z = V((1, 0, 0)), V((0, 1, 0)), V((0, 0, 1))
UP = Matrix.Identity(3)
ROOT = Path(__file__).resolve().parents[3]
parser = argparse.ArgumentParser()
parser.add_argument("--output", required=True, type=Path)
output = parser.parse_args(sys.argv[sys.argv.index("--") + 1 :]).output.resolve()
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"
materials = {}
tmp = tempfile.TemporaryDirectory()
rng = np.random.default_rng(73)


def pixels(mat, im, name, data=False):
    path = Path(tmp.name) / (name + ".png")
    im.save(path)
    image = bpy.data.images.load(str(path))
    image.filepath = str(path)
    if data:
        image.colorspace_settings.name = "Non-Color"
    image.pack()
    image.filepath = "//" + path.name
    node = mat.node_tree.nodes.new("ShaderNodeTexImage")
    node.image = image
    node.location = (-870, -340 if data else 210)
    return node.outputs["Color"]


def noise(n, size=512):
    a = rng.random((n, n), dtype=np.float32)
    # A periodic height field avoids a bright seam at the edge of every tile.
    u = np.arange(size) * n / size
    i = u.astype(int)
    f = u - i
    f = f * f * (3 - 2 * f)
    grid = a[:, i] * (1 - f) + a[:, (i + 1) % n] * f
    return grid[i, :] * (1 - f[:, None]) + grid[(i + 1) % n, :] * f[:, None]


def material(name, rgb, metal=0.0, rough=0.56, wear=0, emissive=0):
    mat = bpy.data.materials.new("Bay07_" + name)
    materials[name] = mat
    mat.use_nodes = True
    tree = mat.node_tree
    b = tree.nodes["Principled BSDF"].inputs
    rgba = [(x / 255) ** 2.2 for x in rgb] + [1]
    mat.diffuse_color = rgba
    b["Base Color"].default_value = rgba
    b["Metallic"].default_value = metal
    b["Roughness"].default_value = rough
    if emissive:
        b["Emission Color"].default_value = rgba
        b["Emission Strength"].default_value = emissive
    if wear:
        cloud = noise(7) * 0.56 + noise(36) * 0.27 + noise(101) * 0.17
        grain = noise(512)
        values = 0.59 + 0.72 * cloud + 0.22 * (grain - 0.5)
        scratches = Image.new("L", (512, 512))
        pen = ImageDraw.Draw(scratches)
        for _ in range(270):
            x, y = rng.random(2) * 512
            length = rng.exponential(12)
            angle = rng.random() * pi
            pen.line((x, y, x + length * cos(angle), y + length * sin(angle)), fill=int(rng.uniform(60, 190)))
        score = np.asarray(scratches) / 255
        pits = np.clip(
            ((noise(99) * 0.32 + noise(53) * 0.29 + cloud * 0.23 + grain * 0.16) - (0.76 - 0.056 * wear)) * 47
            + score,
            0,
            1,
        )
        color = values[:, :, None] * rgb
        chips = np.where((grain + cloud > 1.02)[:, :, None], (109, 70, 54), (151, 148, 137))
        color = color * (1 - pits[:, :, None]) + chips * pits[:, :, None] * (0.36 + grain[:, :, None] * 0.65)
        base = Image.fromarray(np.clip(color, 0, 255).astype("uint8"))
        tree.links.new(pixels(mat, base, name), b["Base Color"])
        orm = np.stack(
            (
                np.ones_like(values),
                rough + 0.17 * (grain - 0.5) + 0.25 * (cloud - 0.5) + 0.04 * pits,
                metal * (1 - pits) + 0.68 * pits,
            ),
            axis=-1,
        )
        separate = tree.nodes.new("ShaderNodeSeparateColor")
        separate.location = (-390, -320)
        tree.links.new(
            pixels(mat, Image.fromarray((np.clip(orm, 0, 1) * 255).astype("uint8")), name + "_orm", True),
            separate.inputs[0],
        )
        tree.links.new(separate.outputs[1], b["Roughness"])
        tree.links.new(separate.outputs[2], b["Metallic"])
    return mat


material("Teal", (40, 101, 107), 0.36, 0.42, 1)
material("Night", (47, 59, 66), 0.65, 0.41, 1)
material("Edge", (118, 129, 126), 0.83, 0.4, 2)
material("Steel", (155, 163, 160), 0.85, 0.34, 1)
material("Black", (28, 34, 37), 0.11, 0.79)
material("Orange", (194, 75, 31), 0.29, 0.42, 1)
material("Yellow", (241, 165, 47), 0.32, 0.48, 1)
material("Nickel", (209, 209, 190), 0.84, 0.29)
material("Brass", (199, 138, 74), 0.74, 0.34)
material("Indicator", (69, 223, 242), 0.0, 0.25, 0, 2.3)
material("Strip", (255, 223, 173), 0.0, 0.23, 0, 2.9)
material("Red", (195, 44, 18), 0.04, 0.37)


def atlas():
    im = Image.new("RGB", (1024, 1024), "#172529")
    d = ImageDraw.Draw(im)

    def label(x, y, txt, size, fill="#ffebc4", heavy=False):
        path = (
            ROOT / "art/barlow" / ("BarlowCondensed-Black.ttf" if heavy else "BarlowCondensed-SemiBold.ttf")
        )
        font = ImageFont.truetype(str(path), size)
        d.text((x, y), txt, fill=fill, font=font, anchor="lm")

    # A big shop number and the enamel strip across the luminaire.
    d.rectangle((0, 0, 1024, 124), fill="#20383d")
    d.rectangle((0, 0, 178, 124), fill="#edaa3e")
    label(37, 56, "07", 108, "#14252a", True)
    label(211, 57, "RELAY SERVICE", 84)
    for x in range(746, 975, 53):
        d.polygon([(x, 96), (x + 38, 25), (x + 66, 25), (x + 28, 96)], fill="#f5b142")
    # A service schematic, with bolt circle, cooling fins and voltage traces.
    d.rectangle((0, 132, 1024, 664), fill="#062534")
    for x in range(0, 1024, 28):
        d.line((x, 134, x, 664), fill="#123c48")
    for y in range(132, 664, 28):
        d.line((0, y, 1024, y), fill="#123c48")
    cyan = "#80f0e4"
    label(34, 180, "RF  /  DRIVE ASSEMBLY     +     027-A", 37, cyan)
    for radius in (36, 55, 101, 111, 143, 147):
        d.ellipse((245 - radius, 424 - radius, 245 + radius, 424 + radius), outline=cyan, width=3)
    for n in range(18):
        a = 2 * pi * n / 18
        x, y = 245 + 128 * sin(a), 424 + 128 * cos(a)
        d.ellipse((x - 6, y - 6, x + 6, y + 6), outline=cyan, width=2)
        d.line(
            (245 + 61 * sin(a), 424 + 61 * cos(a), 245 + 98 * sin(a + 0.3), 424 + 98 * cos(a + 0.3)),
            fill=cyan,
            width=6,
        )
    d.line((20, 424, 459, 424), fill=cyan, width=2)
    d.line((245, 230, 245, 612), fill=cyan, width=2)
    label(516, 299, "48.2 V", 86, "#ffbc4e", True)
    label(520, 395, "RESERVE     82%", 37, cyan)
    for n in range(18):
        x = 520 + 24 * n
        d.rectangle((x, 432, x + 18, 455), fill=cyan if n < 15 else "#27565e")
    d.line(
        [(520 + i, 544 + 21 * sin(0.04 * i) + 33 * cos(0.13 * i) * sin(0.05 * i)) for i in range(424)],
        fill="#ffc168",
        width=4,
    )
    label(521, 613, "TEST BENCH     /     LINK  OK", 29, cyan)
    # Smaller printed labels.
    for i, title in enumerate(("01  SOCKETS", "02  DRIVERS", "03  FITTINGS", "04  SPARES")):
        x = i * 256
        d.rectangle((x, 678, x + 255, 746), fill="#c6c5b3")
        label(x + 11, 708, title, 37, "#23343a", True)
    d.rectangle((0, 757, 514, 897), fill="#eca63e")
    label(23, 798, "ISOLATE POWER", 54, "#232528", True)
    label(24, 857, "BEFORE REMOVING PANEL", 39, "#232528")
    d.rectangle((530, 757, 1024, 897), fill="#2d3d42")
    label(555, 796, "SL   //   07-238", 58)
    for i in range(555, 988, 6):
        d.line((i, 845, i, 877), fill="#eee1c6", width=int(rng.integers(1, 6)))
    d.rectangle((0, 912, 1024, 1024), fill="#f4ab34")
    for x in range(-65, 1024, 116):
        d.polygon([(x, 1024), (x + 58, 1024), (x + 119, 912), (x + 61, 912)], fill="#191c1e")
    mat = material("Markings", (255, 255, 255), 0.16, 0.56)
    tex = pixels(mat, im, "bench_labels")
    mat.node_tree.links.new(tex, mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"])
    mat = material("Scope", (255, 255, 255))
    bs = mat.node_tree.nodes["Principled BSDF"]
    color = pixels(mat, im.crop((0, 132, 1024, 664)), "bench_screen")
    for key in ["Base Color", "Emission Color"]:
        mat.node_tree.links.new(color, bs.inputs[key])
    bs.inputs["Emission Strength"].default_value = 1.5


atlas()


def geo(m, pts, indices, bevel=0):
    if lod:
        bevel = 0
    verts, faces, colors = groups[(part, bevel)]
    for face in indices:
        faces.append(tuple(len(verts) + j for j in face))
        colors.append(m)
    verts.extend(pts)


def box(m, p, size, b=0, rot=UP):
    p, s = V(p), V(size) * 0.5
    vs = [p + rot @ V((i * s.x, j * s.y, k * s.z)) for k in (-1, 1) for j in (-1, 1) for i in (-1, 1)]
    geo(m, vs, [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (1, 3, 7, 5), (3, 2, 6, 7), (2, 0, 4, 6)], b)


def bar(m, a, b, width, depth=None, bevel=0):
    a, b = V(a), V(b)
    box(
        m,
        (a + b) / 2,
        (width, depth or width, (b - a).length),
        bevel,
        (b - a).to_track_quat("Z", "Y").to_matrix(),
    )


def shaft(m, a, b, r, n=16, end=None):
    a, b = V(a), V(b)
    n = max(6, n // 2**lod)
    basis = (b - a).to_track_quat("Z", "Y").to_matrix()
    end = r if end is None else end
    ring = [basis @ V((cos(i * 2 * pi / n), sin(i * 2 * pi / n), 0)) for i in range(n)]
    faces = [(i, (i + 1) % n, (i + 1) % n + n, i + n) for i in range(n)]
    faces.extend([tuple(reversed(range(n))), tuple(range(n, n * 2))])
    geo(m, [a + v * r for v in ring] + [b + v * end for v in ring], faces)


def cable(m, line, radius, segments=8):
    steps = 6 if not lod else 3
    sides = max(4, segments // (lod + 1))
    points = [V(p) for p in line]
    samples = []
    for i in range(len(points) - 1):
        a, b, c, d = points[max(0, i - 1)], points[i], points[i + 1], points[min(i + 2, len(points) - 1)]
        for j in range(steps):
            t = j / steps
            samples.append(
                (b * 2 + (c - a) * t + (a * 2 - b * 5 + c * 4 - d) * t * t + (-a + b * 3 - c * 3 + d) * t**3)
                * 0.5
            )
    samples.append(points[-1])
    vertices, faces = [], []
    normal = X.copy()
    for i, v in enumerate(samples):
        axis = (samples[min(len(samples) - 1, i + 1)] - samples[max(0, i - 1)]).normalized()
        if abs(normal.dot(axis)) > 0.99:
            normal = Z.copy() if abs(axis.dot(Z)) < 0.9 else Y.copy()
        side = axis.cross(normal).normalized()
        normal = side.cross(axis).normalized()
        for j in range(sides):
            a = j * 2 * pi / sides
            vertices.append(v + radius * (cos(a) * normal + sin(a) * side))
            if i:
                n0 = (i - 1) * sides
                n1 = n0 + sides
                k = (j + 1) % sides
                faces.append((n0 + j, n0 + k, n1 + k, n1 + j))
    geo(m, vertices, faces)


def plate(p, w, h, uv, side=False):
    r = Y if side else X
    decals.append(
        ([V(p) + r * (i * w / 2) + Z * (j * h / 2) for i, j in [(-1, -1), (1, -1), (1, 1), (-1, 1)]], uv)
    )


def screw(x, y, z, r=0.009):
    if lod == 0:
        shaft("Nickel", (x, y, z), (x, y - 0.007, z), r, 6)


def casing():
    global part
    part = "Frame"
    for s in (-1, 1):
        for y in (-0.328, 0.328):
            x = 1.056 * s
            box("Night", (x, y, 0.46), (0.094, 0.088, 0.84), 0.012)
            box("Black", (x, y, 0.028), (0.145, 0.137, 0.056), 0.014)
            box("Edge", (x, y, 0.085), (0.113, 0.108, 0.077), 0.008)
            box("Teal", (x, y, 0.4), (0.106, 0.097, 0.54), 0.008)
            if not lod:
                for z in (0.17, 0.65, 0.77):
                    screw(x, y - 0.052, z, 0.012)
        box("Night", (s * 1.056, 0, 0.187), (0.105, 0.72, 0.092), 0.008)
        box("Teal", (s * 1.056, 0.326, 1.426), (0.096, 0.093, 1.177), 0.011)
        box("Night", (s * 1.056, 0.326, 1.96), (0.112, 0.11, 0.166), 0.009)
    box("Night", (0, 0, 0.17), (2.14, 0.752, 0.072), 0.009)
    box("Night", (0, 0, 0.857), (2.278, 0.833, 0.119), 0.016)
    box("Edge", (0, 0, 0.928), (2.32, 0.875, 0.076), 0.016)
    box("Night", (0, 0.339, 0.52), (2.1, 0.044, 0.74))
    box("Black", (0, -0.02, 0.970), (1.42, 0.64, 0.01), 0.005)
    if lod < 2:
        for x in (-1.1, -0.66, 0.66, 1.1):
            screw(x, -0.416, 0.854)
        plate((0, -0.418, 0.853), 0.96, 0.066, (3, 915, 1021, 1021))
        for i in range(31):
            box("Steel", (-0.60 + 0.04 * i, -0.315, 0.9755), (0.002, 0.034 if i % 5 == 0 else 0.018, 0.001))
    part = "Tool drawers"
    box("Night", (-0.685, -0.03, 0.514), (0.65, 0.731, 0.651), 0.014)
    for i, h in enumerate((0.106, 0.116, 0.138, 0.19)):
        x = -0.685
        z = 0.807 - sum((0.106, 0.116, 0.138, 0.19)[:i]) - i * 0.012 - h / 2
        box("Orange", (x, -0.402, z), (0.614, 0.045, h), 0.008)
        box("Black", (x, -0.431, z + h * 0.28), (0.565, 0.036, 0.035), 0.005)
        if lod < 2:
            box("Steel", (x, -0.45, z + h * 0.28), (0.565, 0.012, 0.012), 0.003)
            plate((x - 0.18, -0.425, z - 0.018), 0.151, 0.039, (256 * i + 2, 680, 256 * i + 253, 744))
    part = "Inverter"
    box("Night", (0.729, -0.032, 0.504), (0.568, 0.7, 0.623), 0.016)
    box("Teal", (0.727, -0.383, 0.496), (0.535, 0.049, 0.564), 0.016)
    box("Teal", (1.045, -0.007, 0.502), (0.044, 0.58, 0.57), 0.01)
    box("Black", (0.73, -0.414, 0.664), (0.464, 0.025, 0.136), 0.008)
    for i in range(2):
        x = 0.595 + 0.112 * i
        shaft("Edge", (x, -0.427, 0.666), (x, -0.449, 0.666), 0.044, 18)
        shaft("Black", (x, -0.448, 0.666), (x, -0.464, 0.666), 0.032, 16)
        bar("Nickel", (x, -0.465, 0.663), (x + 0.012, -0.465, 0.697), 0.005)
    for i in range(3):
        box("Indicator" if i != 2 else "Yellow", (0.854, -0.431, 0.639 + i * 0.028), (0.072, 0.01, 0.011))
    if lod < 2:
        for i in range(7):
            box("Night", (0.852, -0.412, 0.31 + i * 0.031), (0.189, 0.03, 0.015), 0.003)
        plate((0.604, -0.408, 0.442), 0.218, 0.064, (2, 759, 511, 894))
        for x in (0.5, 0.95):
            for z in (0.25, 0.75):
                screw(x, -0.41, z)
        for x, m in ((0.548, "Red"), (0.648, "Black")):
            shaft("Night", (x, -0.406, 0.332), (x, -0.431, 0.332), 0.034)
            shaft(m, (x, -0.43, 0.332), (x, -0.47, 0.332), 0.023)
            port = x - 0.41
            shaft("Night", (port, -0.367, 0.344), (port, -0.416, 0.344), 0.033, 12)
            shaft(m, (port, -0.409, 0.344), (port, -0.444, 0.344), 0.022, 10)
            cable(
                m,
                [
                    (x, -0.467, 0.332),
                    (x, -0.51, 0.258),
                    (x - 0.141, -0.494, 0.14),
                    (x - 0.345, -0.476, 0.17),
                    (port, -0.466, 0.273),
                    (port, -0.443, 0.344),
                ],
                0.011,
            )
    for i in range(5):
        box("Night", (1.067, 0, 0.535 + i * 0.04), (0.025, 0.43, 0.024), 0.005)
    plate((1.068, 0, 0.4), 0.305, 0.09, (534, 761, 1021, 893), True)
    part = "Battery shelf"
    for x in (-0.18, 0.188):
        box("Black", (x, -0.038, 0.464), (0.32, 0.606, 0.504), 0.018)
        box("Teal", (x, -0.352, 0.464), (0.276, 0.034, 0.461), 0.012)
        box("Night", (x, -0.374, 0.487), (0.183, 0.019, 0.153), 0.008)
        for z in (0.3, 0.64):
            box("Edge", (x, -0.372, z), (0.314, 0.066, 0.028), 0.005)
        if lod < 2:
            for i in range(4):
                box(
                    "Indicator" if i < 3 else "Night",
                    (x - 0.053 + 0.036 * i, -0.385, 0.53),
                    (0.024, 0.01, 0.012),
                )
            shaft("Brass", (x, -0.382, 0.457), (x, -0.422, 0.457), 0.037, 6)


def panel():
    global part
    part = "Canopy"
    box("Night", (0, 0.344, 1.484), (2.072, 0.044, 1.02), 0.015)
    box("Teal", (0, 0.003, 2.04), (2.337, 0.772, 0.142), 0.019)
    box("Night", (0, 0.0, 1.964), (2.192, 0.664, 0.047), 0.007)
    box("Black", (0, -0.395, 2.036), (1.086, 0.03, 0.129), 0.012)
    plate((0, -0.411, 2.036), 1.03, 0.12, (3, 3, 1020, 122))
    for side in (-1, 1):
        box("Orange", (side * 1.13, 0.005, 2.02), (0.088, 0.797, 0.149), 0.014)
        bar("Teal", (side * 1.055, 0.316, 1.59), (side * 1.055, -0.234, 1.966), 0.08, 0.058, 0.009)
        box("Strip", (side * 0.498, -0.26, 1.932), (0.913, 0.08, 0.024), 0.009)
        box("Black", (side * 0.825, -0.385, 2.042), (0.41, 0.018, 0.062), 0.006)
        for x in range(8):
            box("Teal", (side * (0.65 + x * 0.05), -0.395, 2.043), (0.02, 0.014, 0.059), 0.002)
        for z in (1.063, 1.438, 1.902):
            screw(side * 1.055, 0.27, z, 0.014)
    part = "Tool wall"
    box("Edge", (-0.472, 0.295, 1.45), (1.021, 0.062, 0.846), 0.009)
    box("Night", (-0.472, 0.254, 1.456), (0.979, 0.023, 0.821), 0.004)
    if lod == 0:
        for x in range(23):
            for z in range(18):
                box("Black", (-0.926 + x * 0.041, 0.24, 1.1 + z * 0.042), (0.011, 0.005, 0.021))
    for z in (1.084, 1.442, 1.824):
        box("Black", (-0.48, 0.209, z), (0.982, 0.039, 0.039), 0.002)
        for x in (-0.937, -0.03):
            screw(x, 0.19, z)
    # Graduated open jaws, ring handles and the retaining hooks.
    for i in range(6):
        x = -0.88 + 0.118 * i
        r = 0.051 - 0.003 * i
        h = 0.33 - 0.029 * i
        z = 1.767
        box("Black", (x, 0.164, z - 0.135), (0.028, 0.078, 0.023), 0.004)
        if lod < 2:
            shaft("Steel", (x, 0.161, z - 0.01), (x, 0.161, z - h), r * 0.29, 8)
            shaft("Steel", (x, 0.17, z - h), (x, 0.149, z - h), r * 0.77, 12)
            shaft("Night", (x, 0.147, z - h), (x, 0.144, z - h), r * 0.44, 10)
            for s in (-1, 1):
                bar("Nickel", (x, 0.16, z - 0.039), (x + s * r * 0.76, 0.16, z + 0.008), 0.019, 0.02)
                bar(
                    "Nickel",
                    (x + s * r * 0.76, 0.16, z + 0.003),
                    (x + s * r * 0.76, 0.16, z + 0.046),
                    0.019,
                    0.02,
                )
        else:
            box("Steel", (x, 0.16, z - h / 2), (0.03, 0.02, h))
    # Screwdrivers, socket rail, glass fuses.
    for i in range(5):
        x = -0.879 + i * 0.094
        shaft("Orange" if i < 3 else "Yellow", (x, 0.15, 1.287), (x, 0.15, 1.402), 0.024, 12)
        shaft("Steel", (x, 0.15, 1.136), (x, 0.15, 1.291), 0.009, 8)
        shaft("Black", (x, 0.15, 1.29), (x, 0.15, 1.319), 0.025, 10)
    box("Night", (-0.691, 0.149, 1.27), (0.497, 0.098, 0.034), 0.004)
    for i in range(2):
        x = -0.32 + i * 0.19
        box("Teal", (x, 0.173, 1.214), (0.174, 0.128, 0.168), 0.008)
        box("Black", (x, 0.162, 1.292), (0.15, 0.094, 0.041), 0.004)
        plate((x, 0.108, 1.221), 0.117, 0.03, (256 * i + 1, 679, 256 * i + 254, 745))
        for j in range(3):
            shaft(
                "Brass" if i else "Steel",
                (x - 0.051 + j * 0.051, 0.164, 1.271),
                (x - 0.051 + j * 0.051, 0.164, 1.36 - 0.02 * j),
                0.021,
                8,
            )
    if lod < 2:
        # Hanging extension lead with a brass coupling.
        for j in range(3):
            cable(
                "Black",
                [
                    (
                        -0.139 + (0.082 + 0.008 * j) * cos(k * pi / 6),
                        0.144 - 0.013 * j,
                        1.61 + 0.168 * sin(k * pi / 6),
                    )
                    for k in range(13)
                ],
                0.011,
                7,
            )
        bar("Yellow", (-0.176, 0.137, 1.783), (-0.105, 0.137, 1.783), 0.046, 0.124, 0.006)
        cable(
            "Black",
            [(-0.148, 0.115, 1.776), (-0.215, 0.103, 1.708), (-0.146, 0.074, 1.542), (-0.125, 0.07, 1.413)],
            0.011,
        )
        shaft("Brass", (-0.125, 0.07, 1.429), (-0.125, 0.07, 1.355), 0.022, 8)
    part = "Scan terminal"
    box("Teal", (0.545, 0.276, 1.49), (0.859, 0.092, 0.847), 0.021)
    box("Black", (0.531, 0.19, 1.583), (0.817, 0.112, 0.476), 0.019)
    box("Night", (0.531, 0.131, 1.583), (0.792, 0.046, 0.464), 0.011)
    box("Black", (0.531, 0.104, 1.583), (0.740, 0.016, 0.402), 0.004)
    plate((0.531, 0.094, 1.583), 0.726, 0.374, None)
    box("Night", (0.534, 0.178, 1.225), (0.79, 0.093, 0.186), 0.011)
    for x in (0.23, 0.356):
        shaft("Black", (x, 0.143, 1.228), (x, 0.116, 1.228), 0.056, 16)
        shaft("Edge", (x, 0.116, 1.228), (x, 0.094, 1.228), 0.044, 12)
        shaft("Night", (x, 0.094, 1.228), (x, 0.085, 1.228), 0.03, 12)
        bar("Yellow", (x, 0.082, 1.228), (x + 0.018, 0.082, 1.256), 0.007)
    for x in range(4):
        for z in range(2):
            box(
                "Indicator" if (x + z) % 3 == 1 else "Teal",
                (0.482 + 0.055 * x, 0.12, 1.199 + 0.056 * z),
                (0.042, 0.039, 0.042),
                0.004,
            )
    box("Yellow", (0.816, 0.127, 1.23), (0.14, 0.034, 0.13), 0.007)
    shaft("Red", (0.816, 0.112, 1.23), (0.816, 0.058, 1.23), 0.05, 20)
    if lod < 2:
        for x in (0.155, 0.907):
            for z in (1.37, 1.79):
                screw(x, 0.107, z)
        for z in (1.22, 1.32, 1.42):
            cable(
                "Orange" if z == 1.32 else "Black",
                [
                    (0.937, 0.238, z),
                    (0.995, 0.157, z - 0.022),
                    (0.99, 0.029, z - 0.13),
                    (0.967, 0.091, 0.969),
                ],
                0.012,
            )
        # Twin external supply pipes and ceramic bushings on the exposed back.
        for n in range(2):
            x = 0.66 + n * 0.129
            shaft("Brass", (x, 0.392, 1.02), (x, 0.392, 1.945), 0.032)
            for z in (1.074, 1.885, 1.534):
                shaft("Night", (x, 0.392, z), (x, 0.392, z + 0.052), 0.052, 10)
        box("Night", (-0.352, 0.383, 1.486), (1.103, 0.111, 0.691), 0.017)
        for i in range(8):
            box("Teal", (-0.352, 0.44, 1.296 + 0.051 * i), (0.742, 0.044, 0.022), 0.003)


def tools():
    global part
    part = "Swivel vise"
    # Screw vise and sliding tommy bar.
    shaft("Night", (-0.733, -0.196, 0.967), (-0.733, -0.196, 1.019), 0.162, 32)
    shaft("Steel", (-0.733, -0.196, 1.016), (-0.733, -0.196, 1.039), 0.136, 32)
    box("Orange", (-0.752, -0.208, 1.106), (0.375, 0.161, 0.149), 0.026)
    for i, x in enumerate((-0.91, -0.638)):
        box("Orange", (x, -0.21, 1.188), (0.093, 0.214, 0.205), 0.014)
        box("Steel", (x + (0.034 if not i else -0.034), -0.21, 1.269), (0.048, 0.231, 0.067), 0.005)
    shaft("Night", (-0.848, -0.212, 1.165), (-0.489, -0.212, 1.165), 0.031, 16)
    shaft("Nickel", (-0.531, -0.212, 1.165), (-0.458, -0.212, 1.165), 0.042, 14)
    bar("Edge", (-0.477, -0.274, 1.046), (-0.477, -0.121, 1.34), 0.023)
    for y, z in ((-0.274, 1.046), (-0.121, 1.34)):
        shaft("Night", (-0.477, y, z - 0.012), (-0.477, y, z + 0.012), 0.022, 8)
    # A removed rotor on the anti-static mat.
    part = "Open drive"
    shaft("Night", (-0.05, -0.073, 0.975), (-0.05, -0.073, 1.008), 0.176, 32)
    shaft("Brass", (-0.05, -0.073, 1.008), (-0.05, -0.073, 1.088), 0.14, 32)
    shaft("Steel", (-0.05, -0.073, 1.088), (-0.05, -0.073, 1.112), 0.155, 32)
    shaft("Night", (-0.05, -0.073, 1.112), (-0.05, -0.073, 1.123), 0.088, 20)
    shaft("Nickel", (-0.05, -0.073, 1.123), (-0.05, -0.073, 1.206), 0.036, 16)
    if lod < 2:
        for i in range(18):
            a = i * 2 * pi / 18
            x, y = -0.05 + 0.14 * cos(a), -0.073 + 0.14 * sin(a)
            box("Night", (x, y, 1.049), (0.028, 0.016, 0.086), 0.002, Matrix.Rotation(a, 3, "Z"))
            if not i % 2:
                shaft("Black", (x, y, 1.112), (x, y, 1.118), 0.01, 6)
        for i in range(5):
            x = 0.219 + 0.05 * i
            shaft("Steel", (x, -0.219, 0.976), (x, -0.219, 1.016), 0.017, 10)
            shaft("Black", (x, -0.219, 1.013), (x, -0.219, 1.018), 0.01, 8)
        for y in (-0.128, -0.067):
            shaft("Yellow" if y < -0.1 else "Orange", (0.421, y, 0.998), (0.572, y, 0.998), 0.022, 14)
            shaft("Steel", (0.186, y, 0.998), (0.422, y, 0.998), 0.007, 8)
    part = "Inspection lamp"
    shaft("Black", (0.853, -0.044, 0.966), (0.853, -0.044, 1.02), 0.11, 20)
    # Offset pivots on a sprung arm. The shade clears the screen.
    pts = [(0.853, -0.044, 1.02), (0.959, -0.201, 1.319), (0.638, -0.277, 1.443)]
    for a, b in pairwise(pts):
        for i in (-1, 1):
            bar("Yellow", V(a) + Y * i * 0.025, V(b) + Y * i * 0.025, 0.028, 0.022, 0.004)
    for x, y, z in pts:
        shaft("Night", (x, y + 0.045, z), (x, y - 0.045, z), 0.04)
        screw(x, y - 0.046, z, 0.017)
    shaft("Night", (0.638, -0.277, 1.443), (0.599, -0.277, 1.359), 0.054)
    shaft("Yellow", (0.599, -0.277, 1.359), (0.536, -0.277, 1.276), 0.07, 24, 0.128)
    shaft("Black", (0.536, -0.277, 1.276), (0.531, -0.277, 1.269), 0.129, 24)
    shaft("Strip", (0.531, -0.277, 1.269), (0.526, -0.277, 1.263), 0.119, 24)
    if lod < 2:
        cable(
            "Black",
            [
                (0.638, -0.277, 1.443),
                (0.731, -0.227, 1.476),
                (0.948, -0.163, 1.37),
                (1.014, -0.092, 1.354),
                (0.862, -0.004, 1.021),
            ],
            0.009,
        )
        # Power leads, secured to cleats on the side of the bench.
        for i in range(3):
            cable(
                "Black" if i else "Orange",
                [
                    (1.12 + i * 0.018, -0.271, 0.755),
                    (1.216 + i * 0.013, -0.29, 0.705),
                    (1.225 + i * 0.013, -0.206, 0.311 + i * 0.034),
                    (1.196 + i * 0.018, 0.018, 0.185 + i * 0.034),
                    (1.183 + i * 0.018, 0.201, 0.293 + i * 0.04),
                    (1.173 + i * 0.021, 0.224, 0.676),
                    (1.131 + i * 0.018, 0.228, 0.768),
                ],
                0.016,
            )
        for y in (-0.27, 0.23):
            shaft("Steel", (1.04, y, 0.77), (1.214, y, 0.77), 0.02)
            shaft("Yellow", (1.203, y, 0.77), (1.239, y, 0.77), 0.037, 8)
    else:
        box("Yellow", (1.165, -0.27, 0.77), (0.183, 0.058, 0.074))


def finish():
    for (name, r), (verts, faces, mats) in groups.items():
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(verts, [], faces)
        obj = bpy.data.objects.new(name, mesh)
        collection.objects.link(obj)
        keys = list(dict.fromkeys(mats))
        for key in keys:
            mesh.materials.append(materials[key])
        for poly, mat in zip(mesh.polygons, mats):
            poly.material_index = keys.index(mat)
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        if r:
            bevel_edges = [edge for edge in bm.edges if edge.is_manifold and edge.calc_face_angle(0) > 0.74]
            bmesh.ops.bevel(
                bm, geom=bevel_edges, offset=r, segments=2, affect="EDGES", clamp_overlap=True, profile=0.5
            )
        for edge in bm.edges:
            edge.smooth = edge.calc_face_angle(0) < 0.82
        bm.to_mesh(mesh)
        bm.free()
        uv = mesh.uv_layers.new(name="UVMap")
        for face in mesh.polygons:
            face.use_smooth = True
            axis = max(range(3), key=lambda i: abs(face.normal[i]))
            for j in face.loop_indices:
                v = mesh.vertices[mesh.loops[j].vertex_index].co
                uv.data[j].uv = (
                    v[1 if axis == 0 else 0] * 1.28 + 0.36,
                    v[1 if axis == 2 else 2] * 1.28 + 0.15,
                )
        bpy.context.view_layer.objects.active = obj
        weighted = obj.modifiers.new("Area normals", "WEIGHTED_NORMAL")
        weighted.keep_sharp = True
        bpy.ops.object.modifier_apply(modifier=weighted.name)
    mesh = bpy.data.meshes.new("Enamel and phosphor")
    mesh.from_pydata(
        [p for pts, rect in decals for p in pts],
        [],
        [tuple(range(i * 4, i * 4 + 4)) for i in range(len(decals))],
    )
    mesh.materials.append(materials["Markings"])
    mesh.materials.append(materials["Scope"])
    uv = mesh.uv_layers.new(name="UVMap")
    for poly, (_, rect) in zip(mesh.polygons, decals):
        if rect is None:
            poly.material_index = 1
        a, b, c, d = rect or (0, 0, 1024, 1024)
        for j, (u, v) in zip(poly.loop_indices, ((a, d), (c, d), (c, b), (a, b))):
            uv.data[j].uv = (u / 1024, 1 - v / 1024)
    collection.objects.link(bpy.data.objects.new(mesh.name, mesh))


for lod, name in enumerate(["ASSET", "LOD1", "LOD2"]):
    collection = bpy.data.collections.new(name)
    scene.collection.children.link(collection)
    groups = defaultdict(lambda: ([], [], []))
    decals = []
    casing()
    panel()
    tools()
    finish()
    collection.hide_render = collection.hide_viewport = bool(lod)
    print(name, sum(len(o.data.loop_triangles) for o in collection.objects), "triangles")
output.parent.mkdir(parents=True, exist_ok=True)
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str(output), compress=True)
tmp.cleanup()
